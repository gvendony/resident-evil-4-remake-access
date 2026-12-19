-- Obstacle radar (config radar_key, default F4): casts rays at waist height in
-- eight directions relative to the camera and says how far the nearest
-- obstacle is in each, so blocked straight lines can be walked around.
-- Uses the engine's via.physics.System.castRay with the player's own
-- collision filter, so rays stop at whatever stops Leon.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local menu_reader = require("re4access.menu_reader")
local M = {}

local KEYS = { F4 = 0x73, F8 = 0x77, F9 = 0x78 }
local RANGE = 15        -- meters
local HEIGHT = 1.0      -- above the player's feet
local START = 0.45      -- start outside the player's capsule

local DIRS = {
    { rel = 0, name = "ahead" }, { rel = 45, name = "ahead right" },
    { rel = 90, name = "right" }, { rel = 135, name = "behind right" },
    { rel = 180, name = "behind" }, { rel = -135, name = "behind left" },
    { rel = -90, name = "left" }, { rel = -45, name = "ahead left" },
}

local function player()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    return cm and cm:call("getPlayerContextRef()")
end

local function view_yaw()
    local cam = sdk.get_primary_camera()
    local a = cam:call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
    local s = config.get("camera_axis_sign") or -1
    return math.deg(math.atan(a.x * s, a.z * s))
end

-- Rays as in REFramework's re4_vr_crosshair.lua: castRayAsync, filter group 0,
-- every mask bit except the player's, layer Terrain (chainsaw.CollisionUtil.Layer
-- Terrain = 1). A synchronous castRay with the player's own filter hit nothing,
-- not even the ground (observed 2026-11-30).
local LAYER = 10  -- Bullet, as the VR crosshair uses; Terrain (1) hit nothing
local sys = sdk.get_native_singleton("via.physics.System")
local cast_async = sdk.find_type_definition("via.physics.System"):get_method(
    "castRayAsync(via.physics.CastRayQuery, via.physics.CastRayResult)")

local function start_ray(from, to, layer)
    local q = sdk.create_instance("via.physics.CastRayQuery")
    local r = sdk.create_instance("via.physics.CastRayResult")
    r:add_ref()
    q:call("setRay(via.vec3, via.vec3)", from, to)
    q:call("clearOptions")
    q:call("enableAllHits")
    q:call("enableNearSort")
    local fi = q:call("get_FilterInfo")
    fi:call("set_Group", 0)
    fi:call("set_MaskBits", 0xFFFFFFFF & ~1)  -- everything except the player
    fi:call("set_Layer", layer or LAYER)
    q:call("set_FilterInfo", fi)
    cast_async:call(sys, q, r)
    return r
end

-- Synchronous wall ray with the player's own CharacterController filter (group
-- 12, mask 788, layer 2; the RE4-Access mod's values). Verified 2026-12-18 in
-- the full game: it answers at once and sees the static walls and terrain that
-- really stop the player, not props. Returns a result that already looks
-- finished, so callers written for async rays work unchanged. Falls back to
-- the async ray when the synchronous call is not available or fails.
local cast_sync = sdk.find_type_definition("via.physics.System"):get_method(
    "castRay(via.physics.CastRayQuery, via.physics.CastRayResult)")
local sync_q, sync_r
local sync_step = "start"
local function sync_dist(from, to)
    sync_step = "create"
    if not sync_q then
        sync_q = sdk.create_instance("via.physics.CastRayQuery"):add_ref()
        sync_r = sdk.create_instance("via.physics.CastRayResult"):add_ref()
    end
    pcall(function() sync_r:call("clear") end)
    sync_step = "setRay"
    sync_q:call("setRay(via.vec3, via.vec3)", from, to)
    sync_q:call("clearOptions")
    sync_q:call("enableNearSort")
    local fi = sync_q:call("get_FilterInfo")
    fi:call("set_Group", 12)
    fi:call("set_MaskBits", 788)
    fi:call("set_Layer", 2)
    sync_q:call("set_FilterInfo", fi)
    sync_step = "cast"
    cast_sync:call(sys, sync_q, sync_r)
    sync_step = "read"
    if (sync_r:call("get_NumContactPoints") or 0) == 0 then return nil end
    local cp = sync_r:call("getContactPoint(System.UInt32)", 0)
    return cp and cp:get_field("Distance")
end

local sync_failed = false
local sync_count = 0
local function wall_ray(from, to)
    if cast_sync ~= nil and not sync_failed then
        local ok, d = pcall(sync_dist, from, to)
        if not ok then
            -- The game can free the query objects (observed 2026-12-18: "not a
            -- managed object" at setRay); build them again and retry once.
            sync_q, sync_r = nil, nil
            ok, d = pcall(sync_dist, from, to)
        end
        if ok then
            sync_count = sync_count + 1
            if sync_count == 1 or sync_count % 20000 == 0 then
                log.info("radar: synchronous wall rays in use, " .. sync_count .. " so far")
            end
            return { sync = true, dist = d, call = function(_, name) if name == "get_Finished" then return true end end,
                     release = function() end }
        end
        sync_failed = true
        log.warn("radar: synchronous wall ray failed, using async rays (step " .. sync_step .. "): " .. tostring(d))
    end
    return start_ray(from, to)
end

-- Synchronous ray with the bullet filter (group 0, every bit but the player's,
-- layer 10: what a shot hits). Returns the first hit's distance, its GameObject
-- name and its parent's name, or nil when nothing is hit. Verified 2026-12-19:
-- a wooden box that can be shot answers with its own "Before" child; boxes that
-- are not solid there let the ray through to the wall behind them.
local probe_q, probe_r
local function probe_once(from, to)
    if not probe_q then
        probe_q = sdk.create_instance("via.physics.CastRayQuery"):add_ref()
        probe_r = sdk.create_instance("via.physics.CastRayResult"):add_ref()
    end
    pcall(function() probe_r:call("clear") end)
    probe_q:call("setRay(via.vec3, via.vec3)", from, to)
    probe_q:call("clearOptions")
    probe_q:call("enableNearSort")
    local fi = probe_q:call("get_FilterInfo")
    fi:call("set_Group", 0)
    fi:call("set_MaskBits", 0xFFFFFFFF & ~1)
    fi:call("set_Layer", LAYER)
    probe_q:call("set_FilterInfo", fi)
    cast_sync:call(sys, probe_q, probe_r)
    if (probe_r:call("get_NumContactPoints") or 0) == 0 then return nil end
    local cp = probe_r:call("getContactPoint(System.UInt32)", 0)
    local name, parent = "?", "-"
    pcall(function()
        local go = probe_r:call("getContactCollidable(System.UInt32)", 0):call("get_GameObject")
        name = go:call("get_Name")
        local pr = go:call("get_Transform"):call("get_Parent")
        if pr then parent = pr:call("get_GameObject"):call("get_Name") end
    end)
    return cp:get_field("Distance"), name, parent
end

function M.probe_ray(from, to)
    local ok, d, name, parent = pcall(probe_once, from, to)
    if not ok then
        probe_q, probe_r = nil, nil
        ok, d, name, parent = pcall(probe_once, from, to)
        if not ok then error(d) end
    end
    return d, name, parent
end

local function hit_distance(r)
    if type(r) == "table" and r.sync then return r.dist end
    local n = r:call("get_NumContactPoints") or 0
    if n == 0 then return nil end
    local cp = r:call("getContactPoint(System.UInt32)", 0)
    return cp and cp:get_field("Distance")
end

-- Shared with autowalk: start an async ray / read its hit distance.
M.start_ray = function(from, to) return start_ray(from, to) end
M.wall_ray = function(from, to) return wall_ray(from, to) end
M.hit_distance = function(r) return hit_distance(r) end

local pending = nil  -- { rays = { {dir, result} }, ground = result, frames }

local function scan()
    local pc = player()
    if pc == nil then speech.say("Player not found", true) return end
    local p = pc:call("get_Position")
    local vy = view_yaw()
    local rays = {}
    for _, d in ipairs(DIRS) do
        -- Yaw grows to the left, so a direction to the right has a smaller yaw.
        local a = math.rad(vy - d.rel)
        local dx, dz = math.sin(a), math.cos(a)
        for _, h in ipairs({ 0.25, 0.5, 0.75, HEIGHT, 1.4 }) do
            local from = Vector3f.new(p.x + dx * START, p.y + h, p.z + dz * START)
            local to = Vector3f.new(p.x + dx * RANGE, p.y + h, p.z + dz * RANGE)
            rays[#rays + 1] = { dir = d, result = start_ray(from, to) }
        end
    end
    local grounds = {}
    for _, layer in ipairs({ 1, 5, 10 }) do
        grounds[#grounds + 1] = { layer = layer,
            result = start_ray(Vector3f.new(p.x, p.y + 2, p.z), Vector3f.new(p.x, p.y - 3, p.z), layer) }
    end
    pending = { rays = rays, grounds = grounds, frames = 0 }
end

local function finish()
    local pd = pending
    pd.frames = pd.frames + 1
    for _, r in ipairs(pd.rays) do
        if r.result:call("get_Finished") ~= true then
            if pd.frames > 30 then
                pending = nil
                speech.say("Radar timed out", true)
                log.warn("radar: rays not finished after 30 frames")
            end
            return
        end
    end
    pending = nil
    local parts, raw = {}, {}
    local nearest, order = {}, {}
    for _, r in ipairs(pd.rays) do
        local dist = hit_distance(r.result)
        r.result:release()
        local name = r.dir.name
        if nearest[name] == nil then
            order[#order + 1] = name
            nearest[name] = false
        end
        if dist and (nearest[name] == false or dist + START < nearest[name]) then nearest[name] = dist + START end
    end
    for _, name in ipairs(order) do
        local total = nearest[name] or nil
        raw[#raw + 1] = name .. "=" .. tostring(total)
        if not total then
            parts[#parts + 1] = name .. " free"
        else
            parts[#parts + 1] = string.format("%s %d", name, math.floor(total + 0.5))
        end
    end
    local gs = {}
    for _, g in ipairs(pd.grounds) do
        gs[#gs + 1] = "layer " .. g.layer .. "=" .. tostring(g.result:call("get_Finished") and hit_distance(g.result))
        g.result:release()
    end
    log.info("radar: " .. table.concat(raw, ", ") .. " | ground rays: " .. table.concat(gs, ", ") .. " after " .. pd.frames .. " frames")
    speech.say(table.concat(parts, ", "), true)
end

local was_down = false

-- Direct trigger (used by the development remote control).
function M.trigger()
    local ok, err = pcall(scan)
    if not ok then log.warn("radar: " .. tostring(err)) end
end

function M.on_frame()
    if pending then
        local ok, err = pcall(finish)
        if not ok then
            pending = nil
            log.warn("radar finish: " .. tostring(err))
            speech.say("Radar failed", true)
        end
    end
    local vk = KEYS[config.get("radar_key") or ""]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() and not menu_reader.menu_active() then
            local ok, err = pcall(scan)
            if not ok then
                log.warn("radar: " .. tostring(err))
                speech.say("Radar failed", true)
            end
        end
    end
    was_down = down
end

return M
