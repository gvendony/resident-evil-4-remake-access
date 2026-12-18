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
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local pc = cm and cm:call("getPlayerContextRef()")
    return pc and pc:call("get_HitPoint")   -- nil on the title screen
end

-- True when god mode itself set NoDeath, kept over a script reload. A NoDeath
-- the game had set on its own is left alone.
local function restore_no_death()
    if not RE4ACCESS_GODMODE_SET then return end
    local ok = pcall(function()
        hit_point():set_field(F("NoDeath"), false)
    end)
    if ok then RE4ACCESS_GODMODE_SET = nil end
end

M.on_unload = restore_no_death

-- The highest health seen on this player: bought upgrades raise it above
-- DefaultHitPoint, and health is never lowered.
local seen_hp, seen_max = nil, 0

local function heal(hp)
    local ok, no_death = pcall(hp.get_field, hp, F("NoDeath"))
    if ok and no_death == false then RE4ACCESS_GODMODE_SET = true end
    hp:set_field(F("NoDeath"), true)
    if hp ~= seen_hp then seen_hp, seen_max = hp, 0 end
    local cur = hp:get_field(F("CurrentHitPoint"))
    local def = hp:get_field(F("DefaultHitPoint"))
    if type(cur) ~= "number" then return end
    seen_max = math.max(seen_max, cur, type(def) == "number" and def or 0)
    if cur < seen_max then hp:set_field(F("CurrentHitPoint"), seen_max) end
end

local function number_from(fn)
    local ok, v = pcall(fn)
    if ok and type(v) == "number" then return v end
    return nil
end

-- Fills the magazine of the item in hand. Things without one (the knife) are
-- left alone; the count is only ever raised.
local function refill(item)
    -- WeaponItem.get_CurrentAmmoMax (with parts) / forceSetAmmoCount
    -- (observed 2026-12-01); the define's _AmmoMax as fallback.
    local cap = number_from(function() return item:call("get_CurrentAmmoMax") end)
    if not (cap and cap > 0) then
        cap = number_from(function()
            return item:get_field("<_DefaultWeaponDefine>k__BackingField"):get_field("_AmmoMax")
        end)
    end
    local function count() return number_from(function() return item:get_field("_CurrentAmmoCount") end) end
    local have = count()
    if not (cap and cap > 0 and have) or have >= cap then return end
    pcall(function() item:call("forceSetAmmoCount", cap) end)
    local now = count()
    if now and now < cap then item:set_field("_CurrentAmmoCount", cap) end
end

-- One pass: health to full, magazine to full.
function M.apply()
    local hp = hit_point()
    if hp == nil then return end
    heal(hp)
    local item = require("re4access.weapons").item()
    if item ~= nil then refill(item) end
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
            if not on then restore_no_death() end
            speech.say(on and "God mode on: infinite health and ammo" or "God mode off", true)
            log.info("god mode " .. tostring(on))
        end
        was_down = down
    end
    if not config.get("god_mode") then
        -- Switched off some other way (the config file): tidy up all the same.
        restore_no_death()
        return
    end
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
        desc = "Changes the game's rules: you cannot die, and the gun in your hand stays loaded. The knife can still break.",
        on_change = function(on) if not on then restore_no_death() end end })
end)

return M
