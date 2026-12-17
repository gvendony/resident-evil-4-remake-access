// Keyboard capture for the mod's own lists (item tracker): while capture is
// on and the game window has focus, the chosen keys are taken away from the
// game (a low-level keyboard hook swallows them) and queued for Lua.
// The hook lives on its own thread with a message loop, as Windows requires.
//
// Lua (table re4access_speech):
//   capture_keys({vk, ...}) / capture_keys(nil)   start / stop capturing
//   poll_keys() -> { vk, ... }                    keys pressed since the last poll
#include <windows.h>

#include <atomic>
#include <mutex>
#include <set>
#include <thread>
#include <vector>

extern "C" {
#include "lua.h"
#include "lauxlib.h"
}

namespace {

std::mutex g_mx;
std::set<DWORD> g_keys;          // keys to capture; empty = off
std::vector<DWORD> g_queue;      // key-downs captured
std::atomic<bool> g_started{false};
std::atomic<bool> g_hooked{false};
std::atomic<DWORD> g_hook_error{0};
std::atomic<long> g_events{0};       // key events the hook saw
std::atomic<long> g_swallowed{0};    // of those, taken from the game
// Keys the user holds on the keyboard, not the mod's own SendInput presses:
// auto-walk holds W itself, so reframework's is_key_down(W) cannot tell
// when the user presses W to take over (2026-12-01: auto-walk kept going).
std::atomic<bool> g_physical[256];

bool foreground_is_us() {
    HWND fg = GetForegroundWindow();
    DWORD pid = 0;
    GetWindowThreadProcessId(fg, &pid);
    return fg != nullptr && pid == GetCurrentProcessId();
}

LRESULT CALLBACK hook_proc(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        auto* k = (KBDLLHOOKSTRUCT*)lp;
        ++g_events;
        // Keys the mod itself sends (SendInput) are injected: never swallowed.
        if (!(k->flags & LLKHF_INJECTED)) {
            if (k->vkCode < 256) {
                g_physical[k->vkCode] = (wp == WM_KEYDOWN || wp == WM_SYSKEYDOWN);
            }
            std::lock_guard lk{g_mx};
            if (!g_keys.empty() && g_keys.count(k->vkCode) && foreground_is_us()) {
                if (wp == WM_KEYDOWN || wp == WM_SYSKEYDOWN) g_queue.push_back(k->vkCode);
                ++g_swallowed;
                return 1;  // the game does not see it
            }
        }
    }
    return CallNextHookEx(nullptr, code, wp, lp);
}

void hook_thread() {
    HMODULE self = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       (LPCWSTR)&hook_proc, &self);
    HHOOK h = SetWindowsHookExW(WH_KEYBOARD_LL, hook_proc, self, 0);
    if (h) g_hooked = true; else g_hook_error = GetLastError();
    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    if (h) UnhookWindowsHookEx(h);
}

int l_capture_keys(lua_State* L) {
    std::lock_guard lk{g_mx};
    g_keys.clear();
    g_queue.clear();
    if (lua_istable(L, 1)) {
        const lua_Integer n = luaL_len(L, 1);
        for (lua_Integer i = 1; i <= n; ++i) {
            lua_geti(L, 1, i);
            g_keys.insert((DWORD)lua_tointeger(L, -1));
            lua_pop(L, 1);
        }
    }
    if (!g_keys.empty() && !g_started.exchange(true)) {
        std::thread(hook_thread).detach();
    }
    return 0;
}

int l_poll_keys(lua_State* L) {
    std::vector<DWORD> keys;
    {
        std::lock_guard lk{g_mx};
        keys.swap(g_queue);
    }
    lua_createtable(L, (int)keys.size(), 0);
    for (size_t i = 0; i < keys.size(); ++i) {
        lua_pushinteger(L, keys[i]);
        lua_seti(L, -2, (lua_Integer)i + 1);
    }
    return 1;
}

// physical_key_down(vk) -> true while the user holds the key (keys the mod
// sends do not count). The first call starts the hook; until it runs, false.
int l_physical_key_down(lua_State* L) {
    const lua_Integer vk = luaL_checkinteger(L, 1);
    if (!g_started.exchange(true)) std::thread(hook_thread).detach();
    lua_pushboolean(L, vk >= 0 && vk < 256 && g_physical[vk] ? 1 : 0);
    return 1;
}

// capture_info() -> { hooked, error, events, swallowed }
int l_capture_info(lua_State* L) {
    lua_createtable(L, 0, 4);
    lua_pushboolean(L, g_hooked ? 1 : 0); lua_setfield(L, -2, "hooked");
    lua_pushinteger(L, g_hook_error); lua_setfield(L, -2, "error");
    lua_pushinteger(L, g_events); lua_setfield(L, -2, "events");
    lua_pushinteger(L, g_swallowed); lua_setfield(L, -2, "swallowed");
    return 1;
}

}  // namespace

void keycapture_register(lua_State* L) {
    lua_pushcfunction(L, l_capture_keys);
    lua_setfield(L, -2, "capture_keys");
    lua_pushcfunction(L, l_poll_keys);
    lua_setfield(L, -2, "poll_keys");
    lua_pushcfunction(L, l_capture_info);
    lua_setfield(L, -2, "capture_info");
    lua_pushcfunction(L, l_physical_key_down);
    lua_setfield(L, -2, "physical_key_down");
}
