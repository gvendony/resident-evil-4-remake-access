// RE4 Access speech plugin for REFramework.
//
// Loads Tolk (screen reader abstraction, SAPI fallback) from the plugin's own
// folder and exposes a Lua table `re4access_speech` to REFramework scripts:
//   re4access_speech.speak(text [, interrupt])  -> true if queued
//   re4access_speech.speak_voice(text, voice [, interrupt]) -> true if queued
//        speaks with the installed SAPI voice whose id or name contains `voice`
//        (e.g. "Noemi"), beside the screen reader, so the two do not sound alike.
//        When no such voice exists the text goes to the screen reader instead.
//   re4access_speech.silence()
//   re4access_speech.is_ready()                 -> bool
//   re4access_speech.screen_reader()            -> name or nil
//   re4access_speech.status()                   -> human readable load status
//   re4access_speech.is_foreground()            -> game window has focus
//   re4access_speech.park_mouse()               -> move pointer to the window corner
//   re4access_speech.mouse_move(dx, dy)         -> relative mouse movement (camera)
//   re4access_speech.key_event(vk, down)        -> press / release a key (scan code)
//
// All Tolk calls happen on one worker thread, so the game thread never blocks
// on screen reader IPC.

#include <windows.h>
#include <objbase.h>
#include <sapi.h>
#include <algorithm>
#include <cwctype>

#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <string>
#include <thread>

extern "C" {
#include "lua.h"
#include "lauxlib.h"
}

#include <reframework/API.h>

void pathfind_init(const REFrameworkPluginInitializeParam* param);
void pathfind_register(lua_State* L);
void sound_register(lua_State* L);
void keycapture_register(lua_State* L);
void update_register(lua_State* L);
void sound_set_dir(const std::wstring& dir);

namespace {

using TolkLoadFn = void(__cdecl*)();
using TolkUnloadFn = void(__cdecl*)();
using TolkTrySapiFn = void(__cdecl*)(bool);
using TolkDetectFn = const wchar_t*(__cdecl*)();
using TolkOutputFn = bool(__cdecl*)(const wchar_t*, bool);
using TolkSilenceFn = bool(__cdecl*)();

const REFrameworkPluginFunctions* g_fn = nullptr;

struct Request {
    enum Kind { Speak, Silence, Quit, SpeakVoice } kind;
    std::wstring text;
    bool interrupt;
    std::wstring voice;
};

std::mutex g_mutex;
std::condition_variable g_cv;
std::deque<Request> g_queue;
std::thread g_worker;
std::atomic<bool> g_ready{false};
std::string g_status = "not started";
std::string g_reader;  // UTF-8 name of the detected screen reader

std::wstring utf8_to_wide(const char* s, size_t len) {
    if (len == 0) return {};
    int n = MultiByteToWideChar(CP_UTF8, 0, s, (int)len, nullptr, 0);
    std::wstring out(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s, (int)len, out.data(), n);
    return out;
}

std::string wide_to_utf8(const wchar_t* s) {
    if (s == nullptr) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, s, -1, nullptr, 0, nullptr, nullptr);
    if (n <= 1) return {};
    std::string out(n - 1, '\0');
    WideCharToMultiByte(CP_UTF8, 0, s, -1, out.data(), n, nullptr, nullptr);
    return out;
}

std::wstring plugin_dir() {
    HMODULE self = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       (LPCWSTR)&plugin_dir, &self);
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(self, path, MAX_PATH);
    std::wstring p = path;
    auto slash = p.find_last_of(L"\\/");
    return slash == std::wstring::npos ? L"." : p.substr(0, slash);
}

void set_status(const std::string& s, bool error) {
    {
        std::lock_guard lk{g_mutex};
        g_status = s;
    }
    if (g_fn != nullptr) {
        if (error) g_fn->log_error("[RE4Access] %s", s.c_str());
        else g_fn->log_info("[RE4Access] %s", s.c_str());
    }
}

// A second speech path for the test system's own status messages: SAPI with a chosen
// voice. Used on the worker thread only.
ISpVoice* g_alt = nullptr;
std::wstring g_alt_want, g_alt_failed;

std::wstring lower(std::wstring s) {
    std::transform(s.begin(), s.end(), s.begin(), [](wchar_t c) { return (wchar_t)std::towlower(c); });
    return s;
}

bool open_voice(const std::wstring& want) {
    if (g_alt != nullptr && g_alt_want == want) return true;
    if (g_alt_failed == want) return false;
    if (g_alt != nullptr) { g_alt->Release(); g_alt = nullptr; }
    bool ok = false;
    ISpObjectTokenCategory* cat = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(SpObjectTokenCategory), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&cat)))) {
        IEnumSpObjectTokens* en = nullptr;
        if (SUCCEEDED(cat->SetId(SPCAT_VOICES, FALSE)) && SUCCEEDED(cat->EnumTokens(nullptr, nullptr, &en))) {
            ULONG n = 0;
            en->GetCount(&n);
            const std::wstring needle = lower(want);
            for (ULONG i = 0; i < n && !ok; ++i) {
                ISpObjectToken* tok = nullptr;
                if (FAILED(en->Item(i, &tok))) continue;
                LPWSTR id = nullptr;
                std::wstring hay;
                if (SUCCEEDED(tok->GetId(&id)) && id) { hay = id; CoTaskMemFree(id); }
                LPWSTR name = nullptr;
                if (SUCCEEDED(tok->GetStringValue(nullptr, &name)) && name) { hay += L" "; hay += name; CoTaskMemFree(name); }
                if (lower(hay).find(needle) != std::wstring::npos) {
                    ISpVoice* v = nullptr;
                    if (SUCCEEDED(CoCreateInstance(__uuidof(SpVoice), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&v)))) {
                        if (SUCCEEDED(v->SetVoice(tok))) { g_alt = v; g_alt_want = want; ok = true; }
                        else v->Release();
                    }
                }
                tok->Release();
            }
            en->Release();
        }
        cat->Release();
    }
    if (!ok) g_alt_failed = want;
    return ok;
}

void worker_main() {
    const std::wstring dir = plugin_dir();

    // Preload the screen reader client DLLs by full path, so Tolk's own
    // LoadLibrary by name finds them even though they are not in the exe folder.
    LoadLibraryW((dir + L"\\nvdaControllerClient64.dll").c_str());
    LoadLibraryW((dir + L"\\SAAPI64.dll").c_str());

    HMODULE tolk = LoadLibraryExW((dir + L"\\Tolk.dll").c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (tolk == nullptr) {
        set_status("Tolk.dll could not be loaded from the plugins folder, error " + std::to_string(GetLastError()), true);
        return;
    }

    auto load = (TolkLoadFn)GetProcAddress(tolk, "Tolk_Load");
    auto unload = (TolkUnloadFn)GetProcAddress(tolk, "Tolk_Unload");
    auto try_sapi = (TolkTrySapiFn)GetProcAddress(tolk, "Tolk_TrySAPI");
    auto detect = (TolkDetectFn)GetProcAddress(tolk, "Tolk_DetectScreenReader");
    auto output = (TolkOutputFn)GetProcAddress(tolk, "Tolk_Output");
    auto silence = (TolkSilenceFn)GetProcAddress(tolk, "Tolk_Silence");
    if (!load || !unload || !try_sapi || !detect || !output || !silence) {
        set_status("Tolk.dll is missing expected exports", true);
        return;
    }

    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    try_sapi(true);  // fall back to SAPI when no screen reader is running
    load();
    const std::string reader = wide_to_utf8(detect());
    {
        std::lock_guard lk{g_mutex};
        g_reader = reader;
    }
    set_status(reader.empty() ? "Tolk loaded, no screen reader detected" : "Tolk loaded, screen reader: " + reader, false);
    g_ready = true;

    for (;;) {
        Request req;
        {
            std::unique_lock lk{g_mutex};
            g_cv.wait(lk, [] { return !g_queue.empty(); });
            req = std::move(g_queue.front());
            g_queue.pop_front();
        }
        if (req.kind == Request::Quit) break;
        if (req.kind == Request::Silence) {
            silence();
        } else if (req.kind == Request::SpeakVoice && open_voice(req.voice)) {
            g_alt->Speak(req.text.c_str(),
                         SPF_ASYNC | SPF_IS_NOT_XML | (req.interrupt ? SPF_PURGEBEFORESPEAK : 0), nullptr);
        } else {
            // A screen reader can start or stop while the game runs.
            const std::string now = wide_to_utf8(detect());
            {
                std::lock_guard lk{g_mutex};
                g_reader = now;
            }
            if (!output(req.text.c_str(), req.interrupt) && g_fn != nullptr) {
                g_fn->log_warn("[RE4Access] Tolk_Output returned false");
            }
        }
    }

    g_ready = false;
    if (g_alt != nullptr) { g_alt->Release(); g_alt = nullptr; }
    unload();
    CoUninitialize();
}

void push(Request r) {
    {
        std::lock_guard lk{g_mutex};
        if ((r.kind == Request::Speak && r.interrupt) || r.kind == Request::Silence) {
            // Interrupting or silencing makes anything still queued stale
            // (the status voice keeps its own queue).
            g_queue.erase(std::remove_if(g_queue.begin(), g_queue.end(),
                                         [](const Request& q) { return q.kind != Request::SpeakVoice; }),
                          g_queue.end());
        }
        g_queue.push_back(std::move(r));
    }
    g_cv.notify_one();
}

int l_speak(lua_State* L) {
    size_t len = 0;
    const char* s = luaL_checklstring(L, 1, &len);
    const bool interrupt = lua_toboolean(L, 2) != 0;
    if (!g_ready) {
        lua_pushboolean(L, 0);
        return 1;
    }
    push({Request::Speak, utf8_to_wide(s, len), interrupt});
    lua_pushboolean(L, 1);
    return 1;
}

int l_speak_voice(lua_State* L) {
    size_t len = 0, vlen = 0;
    const char* s = luaL_checklstring(L, 1, &len);
    const char* v = luaL_checklstring(L, 2, &vlen);
    const bool interrupt = lua_toboolean(L, 3) != 0;
    if (!g_ready || vlen == 0) {
        lua_pushboolean(L, 0);
        return 1;
    }
    push({Request::SpeakVoice, utf8_to_wide(s, len), interrupt, utf8_to_wide(v, vlen)});
    lua_pushboolean(L, 1);
    return 1;
}

int l_silence(lua_State* L) {
    if (g_ready) push({Request::Silence, {}, false});
    return 0;
}

int l_is_ready(lua_State* L) {
    lua_pushboolean(L, g_ready ? 1 : 0);
    return 1;
}

int l_screen_reader(lua_State* L) {
    std::string r;
    {
        std::lock_guard lk{g_mutex};
        r = g_reader;
    }
    if (r.empty()) lua_pushnil(L);
    else lua_pushlstring(L, r.data(), r.size());
    return 1;
}

int l_status(lua_State* L) {
    std::string s;
    {
        std::lock_guard lk{g_mutex};
        s = g_status;
    }
    lua_pushlstring(L, s.data(), s.size());
    return 1;
}

// ---- Mouse parking --------------------------------------------------------
// A mouse pointer left over a menu button keeps that button selected and
// blocks keyboard navigation (observed 2026-11-29 on Gui_ui0432). These
// functions move the pointer to a corner of the game window.

struct FindWindowData {
    DWORD pid;
    HWND best;
    LONG best_area;
};

BOOL CALLBACK find_game_window(HWND hwnd, LPARAM lp) {
    auto* d = (FindWindowData*)lp;
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != d->pid || !IsWindowVisible(hwnd) || GetWindow(hwnd, GW_OWNER) != nullptr) return TRUE;
    RECT r{};
    GetClientRect(hwnd, &r);
    const LONG area = (r.right - r.left) * (r.bottom - r.top);
    if (area > d->best_area) {
        d->best = hwnd;
        d->best_area = area;
    }
    return TRUE;
}

HWND game_window() {
    FindWindowData d{GetCurrentProcessId(), nullptr, 0};
    EnumWindows(find_game_window, (LPARAM)&d);
    return d.best;
}

bool game_is_foreground() {
    HWND fg = GetForegroundWindow();
    DWORD pid = 0;
    GetWindowThreadProcessId(fg, &pid);
    return fg != nullptr && pid == GetCurrentProcessId();
}

// re4access_speech.is_foreground() -> bool
int l_is_foreground(lua_State* L) {
    lua_pushboolean(L, game_is_foreground() ? 1 : 0);
    return 1;
}

// re4access_speech.park_mouse() -> true if the pointer was moved.
// Only acts while the game window has focus, so it never grabs the pointer
// from another application.
int l_park_mouse(lua_State* L) {
    bool moved = false;
    HWND hwnd = game_window();
    if (hwnd != nullptr && game_is_foreground()) {
        POINT p{2, 2};  // top-left corner of the client area, away from menu items
        ClientToScreen(hwnd, &p);
        moved = SetCursorPos(p.x, p.y) != 0;
    }
    lua_pushboolean(L, moved ? 1 : 0);
    return 1;
}

// re4access_speech.mouse_move(dx, dy) -> true if sent.
// Relative mouse movement through SendInput, so the game's own camera control
// turns exactly as with a real mouse. Only while the game window has focus.
int l_mouse_move(lua_State* L) {
    const int dx = (int)luaL_checkinteger(L, 1);
    const int dy = (int)luaL_optinteger(L, 2, 0);
    bool sent = false;
    if (game_is_foreground() && (dx != 0 || dy != 0)) {
        INPUT in{};
        in.type = INPUT_MOUSE;
        in.mi.dx = dx;
        in.mi.dy = dy;
        in.mi.dwFlags = MOUSEEVENTF_MOVE;
        sent = SendInput(1, &in, sizeof(INPUT)) == 1;
    }
    lua_pushboolean(L, sent ? 1 : 0);
    return 1;
}

// re4access_speech.mouse_button("left" | "right", down) -> true if sent.
// Used to drag examined objects round (the game rotates them with a mouse
// drag only). Only while the game window has focus; a release always goes out.
int l_mouse_button(lua_State* L) {
    const std::string which = luaL_checkstring(L, 1);
    const bool down = lua_toboolean(L, 2) != 0;
    bool sent = false;
    if (game_is_foreground() || !down) {
        INPUT in{};
        in.type = INPUT_MOUSE;
        if (which == "right") {
            in.mi.dwFlags = down ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_RIGHTUP;
        } else {
            in.mi.dwFlags = down ? MOUSEEVENTF_LEFTDOWN : MOUSEEVENTF_LEFTUP;
        }
        sent = SendInput(1, &in, sizeof(INPUT)) == 1;
    }
    lua_pushboolean(L, sent ? 1 : 0);
    return 1;
}

// re4access_speech.key_event(vk, down) -> true if sent.
// Presses or releases a key through SendInput with its scan code, so the game
// sees it like a real key (camera turning on the arrow keys, which the game
// binds to its camera by default). Only while the game window has focus.
int l_key_event(lua_State* L) {
    const int vk = (int)luaL_checkinteger(L, 1);
    const bool down = lua_toboolean(L, 2) != 0;
    bool sent = false;
    if (game_is_foreground() || !down) {
        INPUT in{};
        in.type = INPUT_KEYBOARD;
        in.ki.wVk = (WORD)vk;
        in.ki.wScan = (WORD)MapVirtualKeyW((UINT)vk, MAPVK_VK_TO_VSC);
        in.ki.dwFlags = KEYEVENTF_SCANCODE | (down ? 0 : KEYEVENTF_KEYUP);
        // Arrows, Home, End, Insert, Delete, Page Up/Down, right Ctrl and right Alt
        // are extended keys (without the flag right Ctrl arrives as left Ctrl).
        if ((vk >= VK_PRIOR && vk <= VK_DOWN) || vk == VK_INSERT || vk == VK_DELETE ||
            vk == VK_RCONTROL || vk == VK_RMENU) {
            in.ki.dwFlags |= KEYEVENTF_EXTENDEDKEY;
        }
        sent = SendInput(1, &in, sizeof(INPUT)) == 1;
    }
    lua_pushboolean(L, sent ? 1 : 0);
    return 1;
}

// Only the Lua C API calls below touch the host's state. No tables are created
// from here except through lua_createtable, which is safe with the same Lua
// version (5.4.3) that REFramework is built with.
void on_lua_state_created(lua_State* L) {
    g_fn->lock_lua();
    lua_createtable(L, 0, 20);
    lua_pushcfunction(L, l_speak);
    lua_setfield(L, -2, "speak");
    lua_pushcfunction(L, l_silence);
    lua_setfield(L, -2, "silence");
    lua_pushcfunction(L, l_speak_voice);
    lua_setfield(L, -2, "speak_voice");
    lua_pushcfunction(L, l_is_ready);
    lua_setfield(L, -2, "is_ready");
    lua_pushcfunction(L, l_screen_reader);
    lua_setfield(L, -2, "screen_reader");
    lua_pushcfunction(L, l_status);
    lua_setfield(L, -2, "status");
    lua_pushcfunction(L, l_is_foreground);
    lua_setfield(L, -2, "is_foreground");
    lua_pushcfunction(L, l_park_mouse);
    lua_setfield(L, -2, "park_mouse");
    lua_pushcfunction(L, l_mouse_move);
    lua_setfield(L, -2, "mouse_move");
    lua_pushcfunction(L, l_key_event);
    lua_setfield(L, -2, "key_event");
    lua_pushcfunction(L, l_mouse_button);
    lua_setfield(L, -2, "mouse_button");
    pathfind_register(L);
    sound_register(L);
    keycapture_register(L);
    update_register(L);
    lua_setglobal(L, "re4access_speech");
    g_fn->unlock_lua();
}

void on_lua_state_destroyed(lua_State*) {}

}  // namespace

extern "C" __declspec(dllexport) void reframework_plugin_required_version(REFrameworkPluginVersion* version) {
    version->major = REFRAMEWORK_PLUGIN_VERSION_MAJOR;
    version->minor = REFRAMEWORK_PLUGIN_VERSION_MINOR;
    version->patch = REFRAMEWORK_PLUGIN_VERSION_PATCH;
}

extern "C" __declspec(dllexport) bool reframework_plugin_initialize(const REFrameworkPluginInitializeParam* param) {
    g_fn = param->functions;
    pathfind_init(param);
    sound_set_dir(plugin_dir() + L"\\..\\data\\re4access_sounds");
    g_fn->on_lua_state_created(on_lua_state_created);
    g_fn->on_lua_state_destroyed(on_lua_state_destroyed);
    set_status("starting", false);
    g_worker = std::thread(worker_main);
    g_worker.detach();  // lives for the whole process; Tolk is unloaded at exit by the OS
    return true;
}
