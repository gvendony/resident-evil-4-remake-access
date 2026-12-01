-- Experiment: path finding on the game's navigation mesh.
-- 1. Lists every Navigation / NavigationSurface component in the scene with its
--    MapName, and the components of the route marker object.
-- 2. Gives the mod-owned NavigationSurface each map name found and queries a
--    path from the player to the nearest door, logging the result.
-- Changes nothing on the player or on game objects.
local log = require("re4access.log")
local M = {}

local function try(f)
    local ok, v = pcall(f)
    if ok then return v end
    return "ERR " .. tostring(v)
end

local function vec(v)
    if type(v) ~= "userdata" then return tostring(v) end
    local ok, s = pcall(function() return string.format("(%.1f,%.1f,%.1f)", v.x, v.y, v.z) end)
    return ok and s or tostring(v)
end

local function scene()
    return sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
end

local function find_components(type_name)
    local found = try(function() return scene():call("findComponents(System.Type)", sdk.typeof(type_name)) end)
    local out = {}
    if type(found) ~= "userdata" then return out end
    local okn, n = pcall(function() return #found end)
    if okn then for i = 1, n do out[#out + 1] = found[i] end end
    return out
end

local function components_of(go)
    local out = {}
    local ok, arr = pcall(function() return go:call("get_Components"):get_elements() end)
    if ok then for _, c in ipairs(arr) do out[#out + 1] = c:get_type_definition():get_full_name() end end
    return table.concat(out, ", ")
end

local names, seen = {}, {}
for _, tn in ipairs({ "via.navigation.NavigationSurface", "via.navigation.Navigation",
                      "via.navigation.NavigationWaypoint", "via.navigation.NavigationVolumeSpace" }) do
    local list = find_components(tn)
    log.info("path probe: " .. #list .. " " .. tn)
    for i, c in ipairs(list) do
        local map = try(function() return c:call("get_MapName") end)
        local owner = try(function() return c:call("get_GameObject"):call("get_Name") end)
        if i <= 8 then log.info("path probe:   " .. tostring(owner) .. " map=" .. tostring(map)) end
        if type(map) == "string" and map ~= "" and not seen[map] then
            seen[map] = true
            names[#names + 1] = map
        end
    end
end

for _, am in ipairs(find_components("via.navigation.AIMap")) do
    local go = try(function() return am:call("get_GameObject") end)
    local owner = try(function() return go:call("get_Name") end)
    local pos = try(function() return go:call("get_Transform"):call("get_Position") end)
    log.info("path probe: AIMap owner " .. tostring(owner) .. " at " .. vec(pos) .. ": " .. components_of(go))
    -- Map names through the wrapped container, if it exposes them.
    local maps = try(function() return am:call("get_Maps") end)
    local count = try(function() return maps:call("get_Count") end)
    if type(count) == "number" then
        for i = 0, count - 1 do
            local m = try(function() return maps:call("get_Item", i) end)
            local desc = {}
            for _, getter in ipairs({ "get_Name", "get_MapName", "ToString()" }) do
                desc[#desc + 1] = getter .. "=" .. tostring(try(function() return m:call(getter) end))
            end
            log.info("path probe:   map " .. i .. " " .. tostring(m) .. " " .. table.concat(desc, " "))
            local mn = try(function() return m:call("get_MapName") end)
            if type(mn) == "string" and mn ~= "" and not seen[mn] then
                seen[mn] = true
                names[#names + 1] = mn
            end
        end
    end
end
log.info("path probe: map names found: " .. table.concat(names, ", "))

-- Try the mod-owned surface with each map name, one per 20 frames.
local surf = RE4ACCESS_NAV_SURFACE
if surf == nil then
    local go = try(function()
        return sdk.find_type_definition("via.GameObject"):get_method("create(System.String)"):call(nil, "RE4AccessNav")
    end)
    surf = try(function() return go:call("createComponent(System.Type)", sdk.typeof("via.navigation.NavigationSurface")) end)
    if type(surf) == "userdata" then RE4ACCESS_NAV_SURFACE = surf else surf = nil end
end

local frame, tried = 0, 0

function M.on_frame()
    if surf == nil or tried >= #names + 1 then return end
    frame = frame + 1
    if frame % 20 ~= 0 then return end
    tried = tried + 1
    local name = names[tried]
    if name then try(function() surf:call("set_MapName", name) end) end
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local from = try(function() return cm:call("getPlayerContextRef()"):call("get_Position") end)
    local to = Vector3f.new(-246.4, 7.3, 3.9)  -- nearest door at the demo start (observed)
    local report = try(function() return sdk.create_instance("via.navigation.PathQueryReport"):add_ref() end)
    local q = try(function()
        return surf:call("queryPathSync(via.vec3, via.vec3, via.navigation.PathQueryReport)", from, to, report)
    end)
    local info = try(function() return report:call("get_PathInfo") end)
    local count = try(function() return info:call("get_PathPointCount") end)
    local pts = {}
    if type(count) == "number" then
        for i = 0, math.min(count, 20) - 1 do
            pts[#pts + 1] = vec(try(function() return info:call("getPortalPos(System.UInt32)", i) end))
        end
    end
    log.info(string.format("path probe: map=%s from=%s query=%s points=%s %s",
        tostring(name), vec(from), tostring(q), tostring(count), table.concat(pts, " ")))
end

return M
