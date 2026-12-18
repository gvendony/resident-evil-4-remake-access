-- Grab assist (config qte_auto, default on; the user chose 2026-11-29:
-- "by default the mod presses, but it can be switched"): while an enemy
-- holds the player, the mod presses the break-free key (Space) quickly for
-- them. The grab prompt is its own GUI, Gui_ui2191_Grab_N ("Space or
-- XButton2. Break Free. press repeatedly", observed 2026-11-30); a knife
-- escape offered during the grab takes the same key.
-- Why: a blind player hears the prompt late, and every grab in the woods
-- before the village ended in death.
-- 2026-12-01, a playtester: the assist did not start at the first grab, and
-- the knife escape took repeated left clicks (Shot). Now any GUI named
-- *Grab* counts, a knife escape prompt (icon ESCAPE_KNIFE, as recorded by
-- gui_text) does too, and while it is shown Right Shift (Shot) is pressed
-- along with Space. Tested 2026-12-01: Space alone does the knife escape;
-- Right Shift is kept as a harmless extra.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local T = require("re4access.gui_text")
local M = {}

local VK_SPACE = 0x20
local VK_RSHIFT = 0xA1     -- Shot (with the left mouse button)
-- Key pressed during a knife escape prompt (config qte_knife_key: "RShift"
-- or "Space"; Space means Space alone, for comparing the two).
local KNIFE_KEYS = { RShift = VK_RSHIFT, Space = VK_SPACE }
local knife_logged = false
local KNIFE_WINDOW = 1.5  -- seconds a knife escape prompt counts after it was read
local drawn, last = {}, {}
local active = false
local frame = 0
local down = false
local shift_down = false

function M.on_gui_element(element, context)
    local go = T.safe(element, "get_GameObject")
    local name = go and T.safe(go, "get_Name")
    if name and name:find("^Gui_ui%d+_?Grab") then drawn[name] = true end
end

local function send(vk, d)
    local n = re4access_speech
    if n and n.key_event then n.key_event(vk, d) end
end

local function key(d)
    send(VK_SPACE, d)
    down = d
end

local function shift(d)
    send(VK_RSHIFT, d)
    shift_down = d
end

-- A knife escape prompt was read within KNIFE_WINDOW.
local function knife_prompt()
    -- Not in a menu: a tutorial or file may show the same icon.
    local mr = package.loaded["re4access.menu_reader"]
    if mr and mr.menu_active and mr.menu_active() then return false end
    local seen = RE4ACCESS_ICONS and RE4ACCESS_ICONS["ESCAPE_KNIFE"]
    return seen ~= nil and require("re4access.clock").now() - seen <= KNIFE_WINDOW
end

function M.grabbed() return next(last) ~= nil end

function M.on_unload()
    if down then key(false) end
    if shift_down then shift(false) end
    active = false
end

function M.on_frame()
    frame = frame + 1
    -- Collected over a few frames: a GUI is not drawn on every frame.
    if frame % 4 == 0 then last, drawn = drawn, {} end
    local knife = knife_prompt()
    local grabbed = next(last) ~= nil or knife
    if config.get("qte_auto") == false then grabbed, knife = false, false end
    if grabbed and not active then
        active = true
        speech.say("Grabbed, breaking free", true)
        log.info("qte: grab, pressing Space")
    elseif not grabbed and active then
        active = false
        if down then key(false) end
        if shift_down then shift(false) end
        knife_logged = false
        log.info("qte: free")
    end
    if active then
        -- About ten presses a second: down for 3 frames, up for 3.
        if frame % 3 == 0 then
            key(not down)
            local kk = config.get("qte_knife_key") or "RShift"
            if knife and KNIFE_KEYS[kk] == VK_RSHIFT then
                if not knife_logged then log.info("qte: knife escape, pressing Right Shift") knife_logged = true end
                shift(down)
            elseif shift_down then
                shift(false)
            end
        end
    end
end

return M
