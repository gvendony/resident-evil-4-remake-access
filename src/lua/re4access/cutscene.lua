-- Skips a cutscene on demand (config skip_cutscene_key, default F2).
-- The cutscene pause overlay Gui_ui0510 (chainsaw.EventPauseSkipGuiBehavior)
-- offers "Skip Cutscene", but no keyboard key reached its hold gauge
-- (CurrHoldRate stayed 0, EventSkip has no key binding; observed 2026-11-29).
-- The key calls the behaviour's own exitEvent(), only when canSkip() is true.
local speech = require("re4access.speech")
local config = require("re4access.config")
local log = require("re4access.log")
local M = {}

local KEYS = { F2 = 0x71, F3 = 0x72, F4 = 0x73 }
local OVERLAY = "Gui_ui0510"
local overlay, last_overlay = nil, nil
local was_down = false

function M.on_gui_element(element, context)
    local go = element:call("get_GameObject")
    if go ~= nil and go:call("get_Name") == OVERLAY then overlay = element end
end

local function behaviour()
    local el = last_overlay
    if el == nil then return nil end
    local ok, b = pcall(function()
        return el:call("get_GameObject"):call("getComponent(System.Type)",
            sdk.typeof("chainsaw.EventPauseSkipGuiBehavior"))
    end)
    if ok then return b end
    return nil
end

local function skip()
    local b = behaviour()
    if b == nil then
        speech.say("No cutscene", true)
        return
    end
    local ok, can = pcall(b.call, b, "canSkip()")
    if not ok or not can then
        speech.say("This cutscene cannot be skipped", true)
        log.info("cutscene skip refused: canSkip=" .. tostring(can))
        return
    end
    -- exitEvent() alone returned true but the cutscene kept playing (observed).
    -- The overlay's OpenParam.OnExit action is what the event system gave it to
    -- end the cutscene; invoke that.
    local ok2, err = pcall(function()
        local param = b:get_field("_OpenParam")
        local on_exit = param and param:get_field("OnExit")
        if on_exit == nil then error("OnExit is nil") end
        on_exit:call("Invoke()")
    end)
    log.info("cutscene skip: OnExit invoke ok=" .. tostring(ok2) .. " " .. tostring(err))
    speech.say(ok2 and "Skipping cutscene" or "Skip failed", true)
end

function M.on_frame()
    last_overlay, overlay = overlay, nil
    local vk = KEYS[config.get("skip_cutscene_key") or ""]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() then skip() end
    end
    was_down = down
end

return M
