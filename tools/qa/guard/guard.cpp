// Emergency stop for the test system (local development only).
// A process of its own: it releases the keys and mouse buttons the test system
// may press, even when the game or its Lua scripts are frozen or gone.
// See docs/qa/architecture.hu.md.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <tlhelp32.h>

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <thread>

namespace {

// ---- decision logic (no Windows calls; --selftest) ---------------------------

constexpr double kHeartbeatMax = 1.0;  // seconds since the mod last wrote status.json
constexpr double kClientMax = 2.0;     // seconds since the client last wrote client.beat

struct Inputs {
    bool game_alive = false;
    double heartbeat_age = 1e9;
    double client_age = 1e9;
    bool bridge_enabled = false;
    bool stop_key = false;   // the user pressed numpad Delete since the last tick
    bool stop_file = false;
    bool arm_request = false;  // a new one
    double longest_hold = 0;   // of the keys sent as test input
    double max_hold = 10;
};

struct Guard {
    enum State { Waiting, Armed, Stopped };
    State state = Waiting;
    std::string reason = "not armed yet";
    // Set by the user's key. Only switching the test bridge off and on again in
    // the game's settings menu lifts it; the client cannot.
    bool user_latch = false;
    bool saw_off = false;

    // Returns true when everything has to be released now.
    bool tick(const Inputs& in) {
        if (in.stop_key) {
            user_latch = true;
            saw_off = false;
            state = Stopped;
            reason = "stopped by numpad Delete";
            return true;
        }
        if (user_latch && in.heartbeat_age <= kHeartbeatMax) {
            if (!in.bridge_enabled) saw_off = true;
            else if (saw_off) { user_latch = false; reason = "stop lifted, not armed"; }
        }
        if (in.stop_file) return stop("stop requested");
        if (state == Armed) {
            if (!in.game_alive) return stop("the game is not running");
            if (in.heartbeat_age > kHeartbeatMax) return stop("no heartbeat from the mod");
            if (!in.bridge_enabled) return stop("test bridge switched off");
            if (in.client_age > kClientMax) return stop("the test client is gone");
            if (in.longest_hold > in.max_hold) return stop("a key was held too long");
            return false;
        }
        if (in.arm_request && !user_latch && in.game_alive && in.heartbeat_age <= kHeartbeatMax &&
            in.bridge_enabled && in.client_age <= kClientMax) {
            state = Armed;
            reason = "armed";
        }
        return false;
    }

    bool stop(const char* why) {
        const bool was_armed = state == Armed;
        state = Stopped;
        reason = why;
        return was_armed || std::strcmp(why, "stop requested") == 0;
    }

    const char* name() const { return state == Armed ? "armed" : state == Stopped ? "stopped" : "waiting"; }
};

// Numpad Delete from the real keyboard: VK_DECIMAL with NumLock on, a
// non-extended VK_DELETE with NumLock off (the Delete key proper is extended).
bool is_stop_key(DWORD vk, DWORD flags) {
    if (flags & LLKHF_INJECTED) return false;
    if (vk == VK_DECIMAL) return true;
    return vk == VK_DELETE && !(flags & LLKHF_EXTENDED);
}

int g_failures = 0;
void expect(bool ok, const char* what) {
    if (!ok) { std::printf("FAIL %s\n", what); ++g_failures; }
}

Inputs healthy() {
    Inputs in;
    in.game_alive = true;
    in.heartbeat_age = 0.1;
    in.client_age = 0.1;
    in.bridge_enabled = true;
    return in;
}

Guard armed() {
    Guard g;
    Inputs in = healthy();
    in.arm_request = true;
    g.tick(in);
    return g;
}

int selftest() {
    expect(armed().state == Guard::Armed, "arms when healthy");
    {
        Guard g;
        expect(!g.tick(healthy()) && g.state == Guard::Waiting, "no arming without a request");
        Inputs in = healthy();
        in.arm_request = true;
        in.heartbeat_age = 3;
        g.tick(in);
        expect(g.state == Guard::Waiting, "no arming without a heartbeat");
    }
    struct Case { const char* what; void (*change)(Inputs&); };
    const Case cases[] = {
        {"game gone", [](Inputs& i) { i.game_alive = false; }},
        {"mod frozen", [](Inputs& i) { i.heartbeat_age = 1.2; }},
        {"client gone", [](Inputs& i) { i.client_age = 2.5; }},
        {"bridge off", [](Inputs& i) { i.bridge_enabled = false; }},
        {"held too long", [](Inputs& i) { i.longest_hold = 11; }},
        {"stop file", [](Inputs& i) { i.stop_file = true; }},
        {"stop key", [](Inputs& i) { i.stop_key = true; }},
    };
    for (const Case& c : cases) {
        Guard g = armed();
        Inputs in = healthy();
        c.change(in);
        expect(g.tick(in) && g.state == Guard::Stopped, c.what);
        expect(!g.tick(healthy()) && g.state == Guard::Stopped, "stays stopped by itself");
    }
    {
        Guard g = armed();
        Inputs in = healthy();
        in.heartbeat_age = 5;
        g.tick(in);
        in = healthy();
        in.arm_request = true;
        g.tick(in);
        expect(g.state == Guard::Armed, "a new request re-arms after a fault");
    }
    {
        Guard g = armed();
        Inputs in = healthy();
        in.stop_key = true;
        g.tick(in);
        in = healthy();
        in.arm_request = true;
        g.tick(in);
        expect(g.state == Guard::Stopped, "the client cannot lift the user's stop");
        in = healthy();
        in.bridge_enabled = false;
        g.tick(in);
        g.tick(healthy());
        expect(!g.user_latch, "off and on in the game lifts it");
        in = healthy();
        in.arm_request = true;
        g.tick(in);
        expect(g.state == Guard::Armed, "then it arms");
    }
    expect(is_stop_key(VK_DECIMAL, 0), "numpad Delete, NumLock on");
    expect(is_stop_key(VK_DELETE, 0), "numpad Delete, NumLock off");
    expect(!is_stop_key(VK_DELETE, LLKHF_EXTENDED), "the Delete key is not it");
    expect(!is_stop_key(VK_DECIMAL, LLKHF_INJECTED), "an injected press is not the user");
    std::printf("guard selftest: %s\n", g_failures ? "FAILED" : "ok");
    return g_failures ? 1 : 0;
}

// ---- Windows side ------------------------------------------------------------

// Marks test input in dwExtraInfo; the mod's own presses do not carry it.
constexpr ULONG_PTR kTestInput = 0x52453451;

// Everything the test system may press.
const WORD kKeys[] = {'W', 'A', 'S', 'D', 'Q', 'E', 'R', 'F', 'G', 'C', 'I', 'M', 'N', 'T',
                      '1', '2', '3', '4', VK_SPACE, VK_RETURN, VK_ESCAPE, VK_TAB, VK_BACK,
                      VK_LSHIFT, VK_RSHIFT, VK_LCONTROL, VK_RCONTROL, VK_LEFT, VK_RIGHT,
                      VK_UP, VK_DOWN, VK_F7};   // F7: the mod's turn-toward-the-path key

bool is_test_key(DWORD vk) {
    for (WORD k : kKeys)
        if (k == vk) return true;
    return false;
}

std::atomic<bool> g_stop_key{false};
std::map<DWORD, ULONGLONG> g_held;  // test keys down -> since (hook thread = main thread)
bool g_dry_run = false;

LRESULT CALLBACK keyboard_hook(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        const auto* k = reinterpret_cast<KBDLLHOOKSTRUCT*>(lp);
        const bool down = wp == WM_KEYDOWN || wp == WM_SYSKEYDOWN;
        if (down && is_stop_key(k->vkCode, k->flags)) g_stop_key = true;
        // Any sent key the test system may use counts, the mod's own included.
        if ((k->flags & LLKHF_INJECTED) && (k->dwExtraInfo == kTestInput || is_test_key(k->vkCode))) {
            if (down) g_held.emplace(k->vkCode, GetTickCount64());
            else g_held.erase(k->vkCode);
        }
    }
    return CallNextHookEx(nullptr, code, wp, lp);
}

void send_key(WORD vk, bool down) {
    INPUT in{};
    in.type = INPUT_KEYBOARD;
    in.ki.wVk = vk;
    in.ki.wScan = (WORD)MapVirtualKeyW(vk, MAPVK_VK_TO_VSC);
    in.ki.dwFlags = KEYEVENTF_SCANCODE | (down ? 0 : KEYEVENTF_KEYUP);
    if ((vk >= VK_PRIOR && vk <= VK_DOWN) || vk == VK_INSERT || vk == VK_DELETE || vk == VK_RCONTROL ||
        vk == VK_RMENU)
        in.ki.dwFlags |= KEYEVENTF_EXTENDEDKEY;
    // Without a scan code (F24 in the probe) the virtual key itself is sent.
    if (in.ki.wScan == 0) in.ki.dwFlags &= ~KEYEVENTF_SCANCODE;
    in.ki.dwExtraInfo = kTestInput;
    SendInput(1, &in, sizeof(INPUT));
}

void log_line(const std::wstring& dir, const std::string& text) {
    std::printf("%s\n", text.c_str());
    std::fflush(stdout);
    if (dir.empty()) return;
    if (FILE* f = _wfopen((dir + L"\\guard.log").c_str(), L"ab")) {
        SYSTEMTIME t;
        GetLocalTime(&t);
        std::fprintf(f, "%02d:%02d:%02d %s\n", t.wHour, t.wMinute, t.wSecond, text.c_str());
        std::fclose(f);
    }
}

void release_all(const std::wstring& dir) {
    if (g_dry_run) {
        log_line(dir, "release all (dry run)");
    } else {
        for (WORD vk : kKeys) send_key(vk, false);
        for (const auto& held : std::map<DWORD, ULONGLONG>(g_held)) send_key((WORD)held.first, false);
        INPUT mouse[2]{};
        mouse[0].type = mouse[1].type = INPUT_MOUSE;
        mouse[0].mi.dwFlags = MOUSEEVENTF_LEFTUP;
        mouse[1].mi.dwFlags = MOUSEEVENTF_RIGHTUP;
        // A button that is not down gets no release: it could open a menu.
        if (GetAsyncKeyState(VK_LBUTTON) & 0x8000) SendInput(1, &mouse[0], sizeof(INPUT));
        if (GetAsyncKeyState(VK_RBUTTON) & 0x8000) SendInput(1, &mouse[1], sizeof(INPUT));
        log_line(dir, "released all");
    }
    g_held.clear();
}

// Seconds since the file was last written; very large when it is not there.
double age_of(const std::wstring& path) {
    WIN32_FILE_ATTRIBUTE_DATA a{};
    if (!GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &a)) return 1e9;
    FILETIME now;
    GetSystemTimeAsFileTime(&now);
    ULARGE_INTEGER n{{now.dwLowDateTime, now.dwHighDateTime}}, w{{a.ftLastWriteTime.dwLowDateTime, a.ftLastWriteTime.dwHighDateTime}};
    return n.QuadPart > w.QuadPart ? (n.QuadPart - w.QuadPart) / 1e7 : 0;
}

std::string read_small(const std::wstring& path) {
    std::string out;
    if (FILE* f = _wfopen(path.c_str(), L"rb")) {
        char buf[512];
        out.assign(buf, std::fread(buf, 1, sizeof(buf), f));
        std::fclose(f);
    }
    return out;
}

// "enabled": true in status.json; a half-written file keeps the last value.
bool read_enabled(const std::string& status, bool last) {
    const size_t at = status.find("\"enabled\"");
    if (at == std::string::npos) return last;
    const size_t v = status.find_first_not_of(" :\t\r\n", at + 9);
    if (v == std::string::npos) return last;
    if (status.compare(v, 4, "true") == 0) return true;
    if (status.compare(v, 5, "false") == 0) return false;
    return last;
}

bool process_alive(const std::wstring& name, DWORD pid) {
    if (pid != 0) {
        HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, pid);
        if (h == nullptr) return false;
        const bool alive = WaitForSingleObject(h, 0) == WAIT_TIMEOUT;
        CloseHandle(h);
        return alive;
    }
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W e{};
    e.dwSize = sizeof(e);
    bool found = false;
    for (BOOL ok = Process32FirstW(snap, &e); ok && !found; ok = Process32NextW(snap, &e))
        found = _wcsicmp(e.szExeFile, name.c_str()) == 0;
    CloseHandle(snap);
    return found;
}

void write_state(const std::wstring& dir, const Guard& g) {
    const std::wstring tmp = dir + L"\\guard.tmp";
    if (FILE* f = _wfopen(tmp.c_str(), L"wb")) {
        std::fprintf(f, "{\"state\": \"%s\", \"reason\": \"%s\", \"user_stop\": %s, \"pid\": %lu, \"beat\": %llu}\n",
                     g.name(), g.reason.c_str(), g.user_latch ? "true" : "false", GetCurrentProcessId(),
                     GetTickCount64());
        std::fclose(f);
        MoveFileExW(tmp.c_str(), (dir + L"\\guard.json").c_str(), MOVEFILE_REPLACE_EXISTING);
    }
}

void pump(DWORD ms) {
    const ULONGLONG end = GetTickCount64() + ms;
    for (;;) {
        MSG msg;
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
        const ULONGLONG now = GetTickCount64();
        if (now >= end) return;
        MsgWaitForMultipleObjects(0, nullptr, FALSE, (DWORD)(end - now), QS_ALLINPUT);
    }
}

// Real input, without the game: presses F24 (bound to nothing) as test input,
// lets the lease run out and checks that the key is up again.
int probe() {
    HHOOK hook = SetWindowsHookExW(WH_KEYBOARD_LL, keyboard_hook, GetModuleHandleW(nullptr), 0);
    if (hook == nullptr) { std::printf("probe: no keyboard hook\n"); return 1; }
    Guard g = armed();
    send_key(VK_F24, true);
    pump(100);
    const bool went_down = (GetAsyncKeyState(VK_F24) & 0x8000) != 0 && g_held.count(VK_F24) == 1;
    bool released = false;
    for (int i = 0; i < 40 && !released; ++i) {
        pump(50);
        Inputs in = healthy();
        in.max_hold = 0.5;
        in.longest_hold = g_held.empty() ? 0 : (GetTickCount64() - g_held.begin()->second) / 1000.0;
        if (g.tick(in)) { release_all(L""); released = true; }
    }
    pump(100);
    const bool up = (GetAsyncKeyState(VK_F24) & 0x8000) == 0;
    send_key(VK_F24, false);
    UnhookWindowsHookEx(hook);
    std::printf("guard probe: seen down %d, lease ran out %d, up again %d\n", went_down, released, up);
    return went_down && released && up ? 0 : 1;
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
    std::wstring dir, game = L"re4.exe";
    DWORD pid = 0;
    double max_hold = 10, run_seconds = 0;
    bool quiet = false;
    for (int i = 1; i < argc; ++i) {
        const std::wstring a = argv[i];
        const bool more = i + 1 < argc;
        if (a == L"--selftest") return selftest();
        else if (a == L"--probe") return probe();
        else if (a == L"--dry-run") g_dry_run = true;
        else if (a == L"--quiet") quiet = true;
        else if (a == L"--dir" && more) dir = argv[++i];
        else if (a == L"--game" && more) game = argv[++i];
        else if (a == L"--pid" && more) pid = (DWORD)_wtoi(argv[++i]);
        else if (a == L"--max-hold" && more) max_hold = _wtof(argv[++i]);
        else if (a == L"--run-seconds" && more) run_seconds = _wtof(argv[++i]);
        else { std::printf("unknown argument\n"); return 2; }
    }
    if (dir.empty()) { std::printf("--dir is required\n"); return 2; }
    HANDLE one = CreateMutexW(nullptr, TRUE, (g_dry_run ? L"re4access_guard_dry" : L"re4access_guard"));
    if (one == nullptr || GetLastError() == ERROR_ALREADY_EXISTS) { std::printf("already running\n"); return 3; }

    HHOOK hook = SetWindowsHookExW(WH_KEYBOARD_LL, keyboard_hook, GetModuleHandleW(nullptr), 0);
    if (hook == nullptr) { log_line(dir, "no keyboard hook, not starting"); return 1; }

    Guard g;
    // The user's stop survives a restart of the guard.
    g.user_latch = GetFileAttributesW((dir + L"\\user_stop").c_str()) != INVALID_FILE_ATTRIBUTES;
    if (g.user_latch) { g.state = Guard::Stopped; g.reason = "stopped by numpad Delete"; }
    std::string seen_arm = read_small(dir + L"\\arm.txt");  // an old request does not arm
    DeleteFileW((dir + L"\\stop.txt").c_str());
    bool enabled = false;
    std::string last_line;
    const ULONGLONG start = GetTickCount64();
    ULONGLONG rehook = start;
    log_line(dir, g_dry_run ? "guard started (dry run)" : "guard started");

    while (run_seconds <= 0 || (GetTickCount64() - start) / 1000.0 < run_seconds) {
        pump(50);
        // The hook installed last is asked first: a screen reader started later
        // must not be able to swallow the stop key before it is seen here.
        if (GetTickCount64() - rehook > 3000) {
            if (HHOOK fresh = SetWindowsHookExW(WH_KEYBOARD_LL, keyboard_hook, GetModuleHandleW(nullptr), 0)) {
                UnhookWindowsHookEx(hook);
                hook = fresh;
            }
            rehook = GetTickCount64();
        }
        // Holds are timed from the arming at the earliest.
        if (g.state != Guard::Armed)
            for (auto& held : g_held) held.second = GetTickCount64();
        Inputs in;
        in.game_alive = process_alive(game, pid);
        in.heartbeat_age = age_of(dir + L"\\status.json");
        in.client_age = age_of(dir + L"\\client.beat");
        enabled = read_enabled(read_small(dir + L"\\status.json"), enabled);
        in.bridge_enabled = enabled;
        in.stop_key = g_stop_key.exchange(false);
        in.stop_file = DeleteFileW((dir + L"\\stop.txt").c_str()) != 0;
        const std::string arm = read_small(dir + L"\\arm.txt");
        in.arm_request = !arm.empty() && arm != seen_arm;
        if (in.arm_request) seen_arm = arm;
        for (const auto& held : g_held)
            in.longest_hold = (std::max)(in.longest_hold, (GetTickCount64() - held.second) / 1000.0);
        in.max_hold = max_hold;

        const bool latched = g.user_latch;
        const bool release = g.tick(in);
        if (release) {
            // Which sent keys the guard still believed were down, and for how long.
            for (const auto& held : g_held)
                log_line(dir, "was down: key " + std::to_string(held.first) + " for " +
                                  std::to_string((GetTickCount64() - held.second) / 1000.0) + " s");
            release_all(dir);
        }
        if (g.user_latch != latched) {
            if (g.user_latch) {
                if (FILE* f = _wfopen((dir + L"\\user_stop").c_str(), L"wb")) std::fclose(f);
            } else {
                DeleteFileW((dir + L"\\user_stop").c_str());
            }
        }
        const std::string line = std::string(g.name()) + ": " + g.reason;
        if (line != last_line) {
            last_line = line;
            log_line(dir, line);
        }
        if (release && !quiet) std::thread([] { Beep(440, 180); Beep(330, 260); }).detach();
        write_state(dir, g);
    }
    UnhookWindowsHookEx(hook);
    CloseHandle(one);
    return 0;
}
