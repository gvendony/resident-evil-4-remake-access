-- Keys that control the mod's speech. NVDA does not see Ctrl while the game
-- has focus (reported by the user 2026-11-29), so the mod silences speech itself.
-- The key still reaches the game; only speech is stopped.
local speech = require("re4access.speech")
local config = require("re4access.config")
local M = {}

local KEYS = { Control = 0x11, Shift = 0x10, Escape = 0x1B, End = 0x23, Pause = 0x13 }

local vk = KEYS[config.get("stop_speech_key") or ""]
local was_down = false

function M.on_frame()
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() then speech.silence() end
    end
    was_down = down
end

return M
