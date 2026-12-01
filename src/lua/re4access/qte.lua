-- Grab assist (config qte_auto, default on; the user chose 2026-11-29:
-- "by default the mod presses, but it can be switched"): while an enemy
-- holds the player, the mod presses the break-free key (Space) quickly for
-- them. The grab prompt is its own GUI, Gui_ui2191_Grab_N ("Space or
-- XButton2. Break Free. press repeatedly", observed 2026-11-30); a knife
-- escape offered during the grab takes the same key.
-- Why: a blind player hears the prompt late, and every grab in the woods
-- before the village ended in death.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local T = require("re4access.gui_text")
local M = {}

local VK_SPACE = 0x20
local drawn, last = {}, {}
local active = false
local frame = 0
local down = false

function M.on_gui_element(element, context)
    local go = T.safe(element, "get_GameObject")
    local name = go and T.safe(go, "get_Name")
    if name and name:find("^Gui_ui2191_Grab") then drawn[name] = true end
end

local function key(d)
    local n = re4access_speech
    if n and n.key_event then n.key_event(VK_SPACE, d) end
    down = d
end

function M.grabbed() return next(last) ~= nil end

function M.on_frame()
    frame = frame + 1
    -- Collected over a few frames: a GUI is not drawn on every frame.
    if frame % 4 == 0 then last, drawn = drawn, {} end
    local grabbed = next(last) ~= nil
    if config.get("qte_auto") == false then grabbed = false end
    if grabbed and not active then
        active = true
        speech.say("Grabbed, breaking free", true)
        log.info("qte: grab, pressing Space")
    elseif not grabbed and active then
        active = false
        if down then key(false) end
    end
    if active then
        -- About ten presses a second: down for 3 frames, up for 3.
        if frame % 3 == 0 then key(not down) end
    end
end

return M
