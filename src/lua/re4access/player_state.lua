-- Speaks changes of the player's stance: "Crouching" / "Standing".
-- Source: chainsaw.PlayerBaseContext.get_IsCrouch() on
-- CharacterManager:getPlayerContextRef() (observed 2026-11-29).
local speech = require("re4access.speech")
local M = {}

local was_crouch = nil

local function is_crouch()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    if cm == nil then return nil end
    local ok, v = pcall(function() return cm:call("getPlayerContextRef()"):call("get_IsCrouch") end)
    if ok and type(v) == "boolean" then return v end
    return nil
end

function M.on_frame()
    local c = is_crouch()
    if c == nil then
        was_crouch = nil  -- no player (menus, loading): no announcement on return
        return
    end
    if was_crouch ~= nil and c ~= was_crouch then
        speech.say(c and "Crouching" or "Standing", true)
    end
    was_crouch = c
end

return M
