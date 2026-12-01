-- The equipped weapon: announced when it changes ("SG-09 R, 10 loaded"),
-- and read by the status key (status.lua).
-- chainsaw.PlayerEquipment (a component on the player's head object
-- "ch0a0z0_head", observed 2026-11-30): getEquipWeaponItem() ->
-- chainsaw.WeaponItem with get_ItemId() (name through items.lua),
-- _CurrentAmmoCount (loaded) and <_DefaultWeaponDefine>k__BackingField._AmmoMax.
-- get_EquipWeaponID() is -1 while the weapon is not in hand.
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local items = require("re4access.items")
local M = {}

local equipment = nil
local next_find, next_poll = 0, 0
local last_key = nil

local function find_equipment()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local found = scene:call("findComponents(System.Type)", sdk.typeof("chainsaw.PlayerEquipment"))
    for i = 0, #found do
        if found[i] then return found[i] end
    end
    return nil
end

local function get_equipment()
    local now = clock.now()
    if equipment == nil and now >= next_find then
        next_find = now + 2
        local ok, e = pcall(find_equipment)
        equipment = ok and e or nil
    end
    return equipment
end

-- { name, loaded, capacity, id } of the weapon in the equipment, or nil.
function M.current()
    local pe = get_equipment()
    if pe == nil then return nil end
    local ok, w = pcall(function()
        local item = pe:call("getEquipWeaponItem")
        if item == nil then return nil end
        local id = item:call("get_ItemId")
        local r = { id = id, name = items.name(id) or "Weapon" }
        pcall(function() r.loaded = item:get_field("_CurrentAmmoCount") end)
        pcall(function() r.capacity = item:get_field("<_DefaultWeaponDefine>k__BackingField"):get_field("_AmmoMax") end)
        return r
    end)
    if not ok or w == nil then
        -- Stale after a death or a level load (the old component answers
        -- nil, observed after "Continue"): find it again.
        equipment = nil
        return nil
    end
    return w
end

-- The chainsaw.WeaponItem in hand as stored in the case, or nil.
-- getEquipWeaponItem returns a new copy on every call
-- (observed 2026-12-01: two calls, two addresses; writing the copy changed
-- nothing), so the stored item is taken from getEquipWeaponAccessor()
-- (chainsaw.CsInventoryItem), field <Item>k__BackingField.
function M.item()
    local pe = get_equipment()
    if pe == nil then return nil end
    local ok, item = pcall(function()
        return pe:call("getEquipWeaponAccessor"):get_field("<Item>k__BackingField")
    end)
    if ok and item ~= nil then return item end
    equipment = nil
    return nil
end

function M.describe(w)
    if w == nil then return nil end
    if w.loaded and w.capacity and w.capacity > 0 then
        return string.format("%s, %d loaded", w.name, w.loaded)
    end
    return w.name
end

function M.on_frame()
    if config.get("announce_weapon") == false then return end
    local now = clock.now()
    if now < next_poll then return end
    next_poll = now + 0.3
    local w = M.current()
    if w == nil then return end
    local key = tostring(w.id) .. ":" .. w.name
    if last_key ~= nil and key ~= last_key then
        speech.say(M.describe(w), true)
        log.info("weapon: " .. M.describe(w))
    end
    last_key = key
end

return M
