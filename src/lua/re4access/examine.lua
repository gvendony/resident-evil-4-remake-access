-- Examine view (an object turned in the hand, e.g. the crucifix on the bed):
-- the game turns the object only by dragging with the mouse. Here the arrow
-- keys do it: the mod holds the left mouse button and moves the mouse.
-- Detected by the hint bar, which then shows Rotate and Zoom In/Out
-- (Dev1_Term_HUD_HowTo_Rotate_03, observed 2026-11-29).
-- On entering, the hints are read and the keys are named.
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local hints = require("re4access.hints")
local T = require("re4access.gui_text")
local M = {}

local VK = { Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28 }
local STEP = 12          -- mouse units per frame while an arrow is held
local active = false
local can_confirm = false  -- the hint bar shows Confirm: something to read is in view
local need_release = false
local dragging = false
local check_t = 0
local spot_shown = false

-- Detail search view (Gui_ui2230, chainsaw.DetailSearchGuiBehavior, observed
-- 2026-11-30 examining a document): its interact icon
-- main/c_interact/c_icon_move appears ("Space or F or Enter") while a spot
-- of the object that can be checked is under the view centre.
local function child(node, name)
    local c = node and T.safe(node, "get_Child")
    while c ~= nil do
        if T.safe(c, "get_Name") == name then return c end
        c = T.safe(c, "get_Next")
    end
    return nil
end

local function search_spot()
    local el = hints.drawn("Gui_ui2230")
    if el == nil then return nil end
    local node = T.safe(el, "get_View")
    for _, name in ipairs({ "main", "c_interact", "c_icon_move" }) do
        node = child(node, name)
        if node == nil or not T.shown(node) then return nil end
    end
    local icon = child(child(node, "c_icon"), "m_icon")
    return (icon and T.text_of(icon)) or "Space"
end

local function native()
    local n = re4access_speech
    if n and n.mouse_button and n.mouse_move then return n end
    return nil
end

local function release()
    local n = native()
    if dragging and n then n.mouse_button(config.get("examine_drag_button") or "left", false) end
    dragging = false
end

function M.active() return active end

M.on_unload = release

function M.on_frame()
    local t = clock.now()
    if t >= check_t then
        check_t = t + 0.2
        local bar = hints.bar_text() or ""
        local now = bar:find("Rotate") ~= nil and bar:find("Zoom") ~= nil
        if now ~= active then
            active = now
            RE4ACCESS_EXAMINING = now
            if now then
                log.info("examine: " .. bar)
                if native() then
                    speech.say("Examining. Arrow keys turn the object. " .. bar, true)
                else
                    speech.say("Examining. " .. bar .. ". Restart the game to turn objects with the arrow keys", true)
                end
            else
                release()
                can_confirm = false
            end
        end
        -- Turning the object until its writing faces the camera adds "Confirm"
        -- to the hint bar (observed with the crucifix): stop turning and say so.
        local confirm = active and bar:find("Confirm") ~= nil
        if confirm and not can_confirm then
            release()
            need_release = true  -- the held arrow must be let go before turning again
            speech.say("Something to read in view: press Space", true)
            log.info("examine: confirm available")
        end
        can_confirm = confirm
        local spot = search_spot()
        if spot and not spot_shown then
            release()
            need_release = true
            speech.say("Something to check here: press " .. spot, true)
            log.info("examine: search spot, " .. spot)
        end
        spot_shown = spot ~= nil
    end
    if not active then return end
    local n = native()
    if n == nil or not (n.is_foreground and n.is_foreground()) then
        release()
        return
    end
    local dx, dy = 0, 0
    if reframework:is_key_down(VK.Left) then dx = dx - STEP end
    if reframework:is_key_down(VK.Right) then dx = dx + STEP end
    if reframework:is_key_down(VK.Up) then dy = dy - STEP end
    if reframework:is_key_down(VK.Down) then dy = dy + STEP end
    if dx == 0 and dy == 0 then need_release = false end
    if need_release then dx, dy = 0, 0 end
    if dx == 0 and dy == 0 then
        release()
        return
    end
    if not dragging then
        n.mouse_button(config.get("examine_drag_button") or "left", true)
        dragging = true
    end
    n.mouse_move(dx, dy)
end

return M
