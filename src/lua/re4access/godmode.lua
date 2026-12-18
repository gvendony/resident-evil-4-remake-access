-- God mode (config god_mode, off by default; toggle key
-- config god_mode_key, unbound by default). Asked for 2026-12-01: "the mod has to
-- practise to aim well: make a god mode with infinite health and ammo for
-- testing, and refine the aiming and the fighting".
-- While on: the player's chainsaw.HitPoint gets <NoDeath> set and its
-- current hit points put back to the maximum, and the weapon in hand gets
-- its magazine refilled (forceSetAmmoCount(get_CurrentAmmoMax())), so fights can be
-- repeated as long as the aim needs.
-- HitPoint fields (observed 2026-12-01): <DefaultHitPoint>, <CurrentHitPoint>,
-- <Invincible>, <NoDamage>, <NoDeath>, <Immortal> (k__BackingField each).
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local M = {}

local KEYS = { ["0"] = 0x30, F11 = 0x7A, F12 = 0x7B }
local F = function(n) return "<" .. n .. ">k__BackingField" end
local was_down = false
local next_apply = 0
local last_error = nil

local function hit_point()
    return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_HitPoint")
end

local function set_no_death(on)
    pcall(function() hit_point():set_field(F("NoDeath"), on) end)
end

-- One pass: health to full, magazine to full.
function M.apply()
    local hp = hit_point()
    if hp == nil then return end
    hp:set_field(F("NoDeath"), true)
    local max = hp:get_field(F("DefaultHitPoint"))
    if type(max) == "number" and max > 0 and hp:get_field(F("CurrentHitPoint")) ~= max then
        hp:set_field(F("CurrentHitPoint"), max)
    end
    local item = require("re4access.weapons").item()
    if item ~= nil then
        -- WeaponItem.get_CurrentAmmoMax (with parts) / forceSetAmmoCount
        -- (observed 2026-12-01); the define's _AmmoMax and the field as fallback.
        local okc, cap = pcall(item.call, item, "get_CurrentAmmoMax")
        if not (okc and type(cap) == "number" and cap > 0) then
            local def = item:get_field("<_DefaultWeaponDefine>k__BackingField")
            cap = def and def:get_field("_AmmoMax")
        end
        if type(cap) == "number" and cap > 0 and item:get_field("_CurrentAmmoCount") ~= cap then
            local okf = pcall(item.call, item, "forceSetAmmoCount", cap)
            if not okf or item:get_field("_CurrentAmmoCount") ~= cap then item:set_field("_CurrentAmmoCount", cap) end
        end
    end
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    local vk = KEYS[config.get("god_mode_key") or ""]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg then
            local on = not config.get("god_mode")
            config.set("god_mode", on)
            if not on then set_no_death(false) end
            speech.say(on and "God mode on: infinite health and ammo" or "God mode off", true)
            log.info("god mode " .. tostring(on))
        end
        was_down = down
    end
    if not config.get("god_mode") then return end
    local t = clock.now()
    if t < next_apply then return end
    next_apply = t + 0.1
    local ok, err = pcall(M.apply)
    if not ok and tostring(err) ~= last_error then
        last_error = tostring(err)
        log.warn("god mode: " .. last_error)
    end
end

-- Its entry in the settings menu.
pcall(function()
    require("re4access.settings_menu").register({
        category = "Other", key = "god_mode", name = "God mode", kind = "bool", default = false,
        desc = "Changes the game's rules: you cannot die and the weapon in your hand never runs out of ammunition.",
        on_change = function(on) if not on then set_no_death(false) end end })
end)

return M
