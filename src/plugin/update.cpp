// Update support for the Lua updater (src/lua/re4access/updater.lua).
//   update_fetch(url[, file_name])  starts a download on a worker thread; with
//       a file name the body is saved to %TEMP%\RE4Access\<file_name>.
//       Returns false while another download runs.
//   update_poll()  nil while running or idle; else a table once:
//       { ok, status, body | path, sha256, error }
//   update_launch(installer_path)  starts a hidden PowerShell that waits for
//       this game process to exit, then runs the installer with /SILENT into
//       the game folder (the folder of the running executable). The installer
//       asks for administrator rights only then, after the game has closed.
#include <windows.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <wincrypt.h>

#include <mutex>
#include <string>
#include <thread>
#include <vector>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
}

namespace {

struct Result {
    bool ok = false;
    DWORD status = 0;
    std::string body, path, sha256, error;
};

std::mutex g_mutex;
bool g_running = false;
bool g_has_result = false;
Result g_result;

std::wstring widen(const std::string& s) {
    if (s.empty()) return {};
    const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n);
    return w;
}

std::string narrow(const std::wstring& w) {
    if (w.empty()) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), s.data(), n, nullptr, nullptr);
    return s;
}

std::string sha256_hex(const std::string& data) {
    BCRYPT_ALG_HANDLE alg = nullptr;
    BCRYPT_HASH_HANDLE hash = nullptr;
    unsigned char digest[32] = {};
    std::string out;
    if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) return out;
    if (BCryptCreateHash(alg, &hash, nullptr, 0, nullptr, 0, 0) == 0) {
        BCryptHashData(hash, (PUCHAR)data.data(), (ULONG)data.size(), 0);
        if (BCryptFinishHash(hash, digest, sizeof(digest), 0) == 0) {
            static const char* hex = "0123456789ABCDEF";
            for (unsigned char b : digest) { out += hex[b >> 4]; out += hex[b & 15]; }
        }
        BCryptDestroyHash(hash);
    }
    BCryptCloseAlgorithmProvider(alg, 0);
    return out;
}

std::wstring temp_dir() {
    wchar_t buf[MAX_PATH] = {};
    GetTempPathW(MAX_PATH, buf);
    std::wstring dir = std::wstring(buf) + L"RE4Access";
    CreateDirectoryW(dir.c_str(), nullptr);
    return dir;
}

// Plain HTTPS GET (WinHTTP follows GitHub's redirects to its download host).
Result http_get(const std::wstring& url) {
    Result r;
    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {}, path[2048] = {};
    uc.lpszHostName = host; uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path; uc.dwUrlPathLength = 2048;
    if (!WinHttpCrackUrl(url.c_str(), 0, 0, &uc) || uc.nScheme != INTERNET_SCHEME_HTTPS) {
        r.error = "bad url";
        return r;
    }
    HINTERNET s = WinHttpOpen(L"RE4Access-Updater", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!s) { r.error = "WinHttpOpen failed"; return r; }
    WinHttpSetTimeouts(s, 10000, 10000, 15000, 60000);
    HINTERNET c = WinHttpConnect(s, host, uc.nPort, 0);
    HINTERNET q = c ? WinHttpOpenRequest(c, L"GET", path, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE) : nullptr;
    const wchar_t* headers = L"Accept: application/vnd.github+json, application/octet-stream\r\n";
    if (q && WinHttpSendRequest(q, headers, (DWORD)-1L, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) && WinHttpReceiveResponse(q, nullptr)) {
        DWORD size = sizeof(r.status);
        WinHttpQueryHeaders(q, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &r.status, &size, WINHTTP_NO_HEADER_INDEX);
        DWORD avail = 0;
        while (WinHttpQueryDataAvailable(q, &avail) && avail > 0) {
            std::vector<char> buf(avail);
            DWORD got = 0;
            if (!WinHttpReadData(q, buf.data(), avail, &got) || got == 0) break;
            r.body.append(buf.data(), got);
            if (r.body.size() > 64u * 1024 * 1024) { r.error = "too large"; break; }
        }
        r.ok = r.error.empty() && r.status == 200;
        if (!r.ok && r.error.empty()) r.error = "HTTP " + std::to_string(r.status);
    } else {
        r.error = "request failed, error " + std::to_string(GetLastError());
    }
    if (q) WinHttpCloseHandle(q);
    if (c) WinHttpCloseHandle(c);
    WinHttpCloseHandle(s);
    return r;
}

void worker(std::wstring url, std::wstring file) {
    Result r = http_get(url);
    if (r.ok && !file.empty()) {
        r.sha256 = sha256_hex(r.body);
        std::wstring full = temp_dir() + L"\\" + file;
        HANDLE h = CreateFileW(full.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        DWORD written = 0;
        if (h == INVALID_HANDLE_VALUE || !WriteFile(h, r.body.data(), (DWORD)r.body.size(), &written, nullptr) || written != r.body.size()) {
            r.ok = false;
            r.error = "cannot write " + narrow(full);
        }
        if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
        r.path = narrow(full);
        r.body.clear();
    }
    std::lock_guard<std::mutex> lock(g_mutex);
    g_result = std::move(r);
    g_has_result = true;
    g_running = false;
}

int l_update_fetch(lua_State* L) {
    const char* url = luaL_checkstring(L, 1);
    const char* file = luaL_optstring(L, 2, "");
    std::string f = file;
    // A file name only: no folders, no "..".
    if (f.find_first_of("\\/:") != std::string::npos || f.find("..") != std::string::npos) {
        lua_pushboolean(L, 0);
        return 1;
    }
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        if (g_running) { lua_pushboolean(L, 0); return 1; }
        g_running = true;
        g_has_result = false;
    }
    std::thread(worker, widen(url), widen(f)).detach();
    lua_pushboolean(L, 1);
    return 1;
}

int l_update_poll(lua_State* L) {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (!g_has_result) { lua_pushnil(L); return 1; }
    g_has_result = false;
    lua_createtable(L, 0, 6);
    lua_pushboolean(L, g_result.ok ? 1 : 0); lua_setfield(L, -2, "ok");
    lua_pushinteger(L, g_result.status); lua_setfield(L, -2, "status");
    lua_pushlstring(L, g_result.body.data(), g_result.body.size()); lua_setfield(L, -2, "body");
    lua_pushlstring(L, g_result.path.data(), g_result.path.size()); lua_setfield(L, -2, "path");
    lua_pushlstring(L, g_result.sha256.data(), g_result.sha256.size()); lua_setfield(L, -2, "sha256");
    lua_pushlstring(L, g_result.error.data(), g_result.error.size()); lua_setfield(L, -2, "error");
    g_result = Result{};
    return 1;
}

// PowerShell single-quoted string.
std::wstring ps_quote(const std::wstring& s) {
    std::wstring out = L"'";
    for (wchar_t ch : s) { out += ch; if (ch == L'\'') out += L'\''; }
    return out + L"'";
}

// -EncodedCommand: UTF-16LE in Base64, so no quoting problems.
std::wstring encode_ps(const std::wstring& script) {
    const BYTE* bytes = reinterpret_cast<const BYTE*>(script.data());
    DWORD len = (DWORD)(script.size() * sizeof(wchar_t)), out_len = 0;
    CryptBinaryToStringW(bytes, len, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr, &out_len);
    std::wstring b64(out_len, L'\0');
    CryptBinaryToStringW(bytes, len, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, b64.data(), &out_len);
    b64.resize(out_len);
    return b64;
}

int l_update_launch(lua_State* L) {
    const std::wstring installer = widen(luaL_checkstring(L, 1));
    // Only an installer the updater itself saved.
    const std::wstring dir = temp_dir() + L"\\";
    if (installer.compare(0, dir.size(), dir) != 0 || GetFileAttributesW(installer.c_str()) == INVALID_FILE_ATTRIBUTES) {
        lua_pushboolean(L, 0);
        return 1;
    }
    wchar_t exe[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, exe, MAX_PATH);
    std::wstring game = exe;
    game = game.substr(0, game.find_last_of(L'\\'));
    const std::wstring args = L"/SILENT /SUPPRESSMSGBOXES /NORESTART /DIR=\"" + game + L"\"";
    // Each step is written to %TEMP%\RE4Access\update.log.
    const std::wstring log = ps_quote(temp_dir() + L"\\update.log");
    const std::wstring script =
        L"$log = " + log + L"; "
        L"Set-Content $log ((Get-Date -Format o) + ' waiting for the game, process " + std::to_wstring(GetCurrentProcessId()) + L"'); "
        L"Wait-Process -Id " + std::to_wstring(GetCurrentProcessId()) + L" -ErrorAction SilentlyContinue; "
        L"Start-Sleep -Seconds 2; "
        L"Add-Content $log ((Get-Date -Format o) + ' starting the installer'); "
        L"try { $p = Start-Process -FilePath " + ps_quote(installer) + L" -ArgumentList " + ps_quote(args) + L" -PassThru -Wait -ErrorAction Stop; "
        L"Add-Content $log ((Get-Date -Format o) + ' installer exit code ' + $p.ExitCode) } "
        L"catch { Add-Content $log ((Get-Date -Format o) + ' failed: ' + $_) }";
    // 2026-12-01: started plainly, the waiting PowerShell did not outlive the
    // game (nothing was installed after it closed; the same command run from
    // outside worked). A process in the game's job object ends with the job.
    // So inside a job, a short-lived PowerShell hands the waiting script to
    // WMI (Win32_Process.Create), whose processes are outside the job.
    BOOL in_job = FALSE;
    IsProcessInJob(GetCurrentProcess(), nullptr, &in_job);
    const std::wstring waiter = L"powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " + encode_ps(script);
    std::wstring cmd = waiter;
    if (in_job) {
        const std::wstring handoff =
            L"$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = " + ps_quote(waiter) + L" }; "
            L"if ($r.ReturnValue -ne 0) { Add-Content " + log + L" ((Get-Date -Format o) + ' WMI start failed: ' + $r.ReturnValue) }";
        cmd = L"powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " + encode_ps(handoff);
    }
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi{};
    const BOOL ok = CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP, nullptr, nullptr, &si, &pi);
    if (ok) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
    lua_pushboolean(L, ok ? 1 : 0);
    std::string info = std::string("in job: ") + (in_job ? "yes, handed to WMI" : "no");
    if (!ok) info += ", CreateProcess error " + std::to_string(GetLastError());
    lua_pushlstring(L, info.data(), info.size());
    return 2;
}

}  // namespace

void update_register(lua_State* L) {
    lua_pushcfunction(L, l_update_fetch);
    lua_setfield(L, -2, "update_fetch");
    lua_pushcfunction(L, l_update_poll);
    lua_setfield(L, -2, "update_poll");
    lua_pushcfunction(L, l_update_launch);
    lua_setfield(L, -2, "update_launch");
}
