-- Closes REFramework's own overlay menu if it is open shortly after start.
-- REFramework opens it at every start unless RememberMenuState is set, and
-- while it is open it can take the game's input (observed 2026-11-30: the
-- auto-walk could not move). Its default key, Insert, is also the NVDA key.
-- The menu key is read from re2_fw_config.txt via REFramework's own setting
-- name; the mod presses it once through the plugin.
local log = require("re4access.log")
local config = require("re4access.config")
local M = {}

local frames = 0
local done = false

function M.on_frame()
    if done or not config.get("close_reframework_menu") then return end
    frames = frames + 1
    if frames < 120 then return end  -- let REFramework finish starting
    local n = re4access_speech
    -- Wait until the game has focus: the key goes to the foreground window.
    if not (n and n.key_event and n.is_foreground and n.is_foreground()) then return end
    done = true
    local ok, open = pcall(function() return reframework:is_drawing_ui() end)
    if ok and open then
        local key = config.get("reframework_menu_key") or 110
        n.key_event(key, true)
        n.key_event(key, false)
        log.info("closed the REFramework menu (key " .. key .. ")")
    end
end

return M
