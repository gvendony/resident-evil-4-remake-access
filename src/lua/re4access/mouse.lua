-- Keeps the mouse pointer from blocking keyboard menu navigation.
-- A pointer resting on a menu button keeps that button selected (observed on
-- Gui_ui0432), so the pointer is moved to the corner of the game window:
--   * automatically when the mod starts and when a menu opens (config mouse_park_auto)
--   * on demand with a key (config mouse_park_key, default "Home")
-- Only acts while the game window has focus.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local M = {}

-- Virtual-key codes for the key names allowed in the config file.
local KEYS = {
    Home = 0x24, End = 0x23, Insert = 0x2D, Delete = 0x2E, PageUp = 0x21, PageDown = 0x22,
    Pause = 0x13, ScrollLock = 0x91,
    F1 = 0x70, F2 = 0x71, F3 = 0x72, F4 = 0x73, F5 = 0x74, F6 = 0x75,
    F7 = 0x76, F8 = 0x77, F9 = 0x78, F10 = 0x79, F11 = 0x7A, F12 = 0x7B,
}

local key_name = config.get("mouse_park_key")
local vk = KEYS[key_name]
if key_name ~= nil and key_name ~= "" and vk == nil then
    log.warn("unknown mouse_park_key '" .. tostring(key_name) .. "', allowed: Home, End, Insert, Delete, PageUp, PageDown, Pause, ScrollLock, F1-F12")
end

local was_down = false

local function native()
    local n = re4access_speech
    if n == nil or n.park_mouse == nil then return nil end
    return n
end

-- GUIs drawn this frame (name -> via.gui.GUI component).
local drawn, last_drawn = {}, {}

function M.on_gui_element(element, context)
    local go = element:call("get_GameObject")
    if go ~= nil then drawn[go:call("get_Name")] = element end
end

-- Moving the pointer is not enough: each GUI's chainsaw.GuiMouseController keeps
-- isMouseFocusSelectItem = true until the window loses focus (observed
-- 2026-11-29 on Gui_ui0432), and while it is true the keyboard cannot move the
-- selection. Clears that flag on every drawn GUI. Returns how many were cleared.
local function clear_mouse_focus()
    local cleared = 0
    for name, element in pairs(last_drawn) do
        -- The detail search view (examining an object) selects its spot with
        -- the same mouse focus: clearing it made Space do nothing (2026-11-30).
        if name == "Gui_ui2230" then goto continue end
        local ok, comps = pcall(function()
            return element:call("get_GameObject"):call("get_Components"):get_elements()
        end)
        if ok and comps then
            for _, c in ipairs(comps) do
                local ok2, ctrl = pcall(c.get_field, c, "<GuiMouseCtrl>k__BackingField")
                if ok2 and ctrl ~= nil then
                    local ok3, flag = pcall(ctrl.get_field, ctrl, "isMouseFocusSelectItem")
                    if ok3 and flag == true then
                        pcall(ctrl.set_field, ctrl, "isMouseFocusSelectItem", false)
                        cleared = cleared + 1
                    end
                end
            end
        end
        ::continue::
    end
    return cleared
end

-- Moves the pointer aside and releases the menus' mouse focus. Returns true if
-- the pointer moved.
function M.park(reason)
    local n = native()
    if n == nil then return false end
    local ok, moved = pcall(n.park_mouse)
    if ok and moved then
        local cleared = clear_mouse_focus()
        log.info("mouse parked (" .. reason .. "), mouse focus cleared on " .. cleared .. " GUI")
        return true
    end
    return false
end

-- Called by menu_reader when a menu or dialog appears.
function M.on_menu_opened()
    if config.get("mouse_park_auto") then M.park("menu opened") end
end

local started = false
local frame_count = 0
local focus_logged = false

function M.on_frame()
    last_drawn, drawn = drawn, {}
    if not started and speech.ready() then
        started = true
        if config.get("mouse_park_auto") then M.park("start") end
    end
    -- The full game runs full screen and keeps the pointer in the middle of the
    -- screen, where it rests on a menu row (observed 2026-11-29 on Gui_ui0432:
    -- "Privacy Policy" stayed selected and the arrow keys did nothing). The
    -- menus' mouse focus is released every few frames, so the keyboard always
    -- moves the selection. Not while a mouse button is held (a real mouse user).
    frame_count = frame_count + 1
    if config.get("mouse_focus_release") ~= false and frame_count % 5 == 0 and not RE4ACCESS_EXAMINING
        and not reframework:is_key_down(0x01) and not reframework:is_key_down(0x02) then
        local n = clear_mouse_focus()
        if n > 0 and not focus_logged then
            focus_logged = true
            log.info("mouse focus released on " .. n .. " GUI (continuous)")
        end
    end
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = native()
        -- Home also jumps to the top of the mod's lists: not a park request then.
        if n and n.is_foreground() and not RE4ACCESS_LIST_OPEN then
            if M.park("key") then
                speech.say("Mouse moved aside", true)
            else
                speech.say("Mouse could not be moved", true)
            end
        end
    end
    was_down = down
end

return M
