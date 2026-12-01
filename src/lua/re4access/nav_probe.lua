-- Debug probe for orientation: player position, map points and the game's
-- navigation target. Writes to re4access_objects.txt and the log. Runs once
-- at load (hot reload runs it again).
local log = require("re4access.log")
local OD = require("re4access.object_dump")
local M = {}

local function vec(v)
    if v == nil then return "nil" end
    local ok, s = pcall(function() return string.format("(%.2f, %.2f, %.2f)", v.x, v.y, v.z) end)
    return ok and s or tostring(v)
end

local function elements(obj)
    if obj == nil then return {} end
    local ok, e = pcall(function() return obj:get_elements() end)
    if ok and type(e) == "table" then return e end
    local items = obj:get_field("_items")
    local size = obj:get_field("_size") or 0
    local ok2, arr = pcall(function() return items:get_elements() end)
    if not ok2 then return {} end
    local out = {}
    for i = 1, math.min(size, #arr) do out[i] = arr[i] end
    return out
end

-- Dictionary<K, List<V>> -> { key, list } pairs
local function dict_entries(d)
    local out = {}
    if d == nil then return out end
    local entries = d:get_field("_entries")
    local count = d:get_field("_count") or 0
    local ok, arr = pcall(function() return entries:get_elements() end)
    if not ok then return out end
    for i = 1, math.min(count, #arr) do
        local e = arr[i]
        local okk, k = pcall(e.get_field, e, "key")
        local okv, v = pcall(e.get_field, e, "value")
        if okk and okv then out[#out + 1] = { key = k, value = v } end
    end
    return out
end

local function run()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local player = cm and cm:call("getPlayerContextRef()")
    local pos = player and player:call("get_Position")
    log.info("nav probe: player position " .. vec(pos))

    local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
    if lm == nil then log.warn("nav probe: no LevelMapDataManager"); return end
    local cur = lm:get_field("<CurrentSection>k__BackingField")
    OD.dump("nav CurrentSection", cur, 2)
    for _, kind in ipairs({ "_PointGate", "_PointItem", "_PointGimmick", "_PointLadder", "_PointFile", "_PointText" }) do
        local entries = dict_entries(lm:get_field(kind))
        local keys = {}
        for i, e in ipairs(entries) do
            local list = elements(e.value)
            keys[#keys + 1] = tostring(e.key) .. ":" .. #list
            if i <= 2 and #list > 0 then OD.dump("nav " .. kind .. " key " .. tostring(e.key) .. " first", list[1], 2) end
        end
        log.info("nav probe: " .. kind .. " keys " .. table.concat(keys, " "))
    end
end

local ok, err = pcall(run)
if not ok then log.error("nav probe: " .. tostring(err)) end

-- The game's navigation target (GimmickManager.fireOnChangeNavi(GameObject)).
if not RE4ACCESS_NAVI_HOOKED then
    RE4ACCESS_NAVI_HOOKED = true
    local td = sdk.find_type_definition("chainsaw.GimmickManager")
    local m = td and td:get_method("fireOnChangeNavi(via.GameObject)")
    if m then
        sdk.hook(m, function(args)
            local okg, go = pcall(sdk.to_managed_object, args[3])
            RE4ACCESS_NAVI_TARGET = okg and go or nil
            local name = RE4ACCESS_NAVI_TARGET and RE4ACCESS_NAVI_TARGET:call("get_Name")
            local p = RE4ACCESS_NAVI_TARGET and RE4ACCESS_NAVI_TARGET:call("get_Transform"):call("get_Position")
            log.info("navi target changed: " .. tostring(name) .. " at " .. vec(p))
        end, function(r) return r end)
    end
end

return M
