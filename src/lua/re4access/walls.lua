-- Wall sounds (config wall_cues, default on). Asked for 2026-12-02 by a playtester:
-- holding Shift mutes the screen reader, so "Blocked" is not heard while running.
-- While the player moves, short rays go out at two heights in eight directions
-- (relative to the camera). The wall in the way, within wall_cue_range:
--   a tone that gets higher and faster the closer it is, panned to where the wall is;
--   a soft click on a side that has a wall closer than SIDE_RANGE (a corridor);
--   a thud (wall_bump) when a movement key is held and the player does not move.
-- Standing still is silent, so there is no constant noise.
-- The rays are the radar's (castRayAsync); results arrive a frame later.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local sound = require("re4access.sound")
local menu_reader = require("re4access.menu_reader")
local M = {}

local INTERVAL = 0.2        -- seconds between ray batches
local HEIGHTS = { 0.4, 1.1 }
local START = 0.35          -- start outside the player's capsule
local SIDE_RANGE = 1.0
local FRONT_CONE = 50       -- degrees around the movement direction that count as "in the way"
local MIN_SPEED = 0.5       -- m/s: below this the player counts as standing
local BUMP_DIST = 0.8
local DIRS = { 0, 45, 90, 135, 180, -135, -90, -45 }   -- degrees to the right of the view
M.DIRS = DIRS

local function norm(a)
    a = (a + 180) % 360 - 180
    return a
end

-- Pure planning, tested without the game. dists: { [rel_degrees] = metres or nil }
-- (distance from the player's centre), move_rel: movement direction in degrees
-- to the right of the view (nil when standing), range: metres.
-- Returns a list of { kind = "front" | "side", rel, dist, pan, freq, volume, interval }.
function M.plan(dists, move_rel, range)
    local out = {}
    if move_rel == nil then return out end
    local front_best
    for _, rel in ipairs(DIRS) do
        local d = dists[rel]
        if d then
            local off = math.abs(norm(rel - move_rel))
            if off <= FRONT_CONE and d <= range then
                if front_best == nil or d < front_best.dist then
                    front_best = { kind = "front", rel = rel, dist = d }
                end
            elseif off > FRONT_CONE and off <= 130 and d <= SIDE_RANGE then
                out[#out + 1] = { kind = "side", rel = rel, dist = d,
                                  interval = 0.5, volume = 0.35 }
            end
        end
    end
    if front_best then
        local close = 1 - math.min(1, front_best.dist / range)   -- 0 far .. 1 touching
        front_best.freq = 400 + close * 900
        front_best.interval = 0.6 - close * 0.48                  -- 0.6 s .. 0.12 s
        front_best.volume = 0.45 + close * 0.4
        out[#out + 1] = front_best
    end
    for _, c in ipairs(out) do
        -- The wall in the way sounds from where the player is heading, not from the
        -- ray that happened to be shortest (that one jumped between 0, 45 and 90
        -- degrees and pulled the sound to the front when walking sideways; reported
        -- 2026-12-02). A wall beside the player sounds from its own side.
        local a = c.kind == "front" and move_rel or c.rel
        local pan = math.sin(math.rad(a)) * 1.3
        c.pan = math.max(-1, math.min(1, pan))
    end
    return out
end

-- Rays ---------------------------------------------------------------------
local radar = nil
local function rays()
    if radar == nil then
        local ok, r = pcall(require, "re4access.radar")
        if ok then radar = r end
    end
    return radar
end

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

local WASD = { 0x57, 0x41, 0x53, 0x44 }
local function key_held()
    for _, vk in ipairs(WASD) do
        if reframework:is_key_down(vk) then return true end
    end
    return false
end

local next_batch = 0
local pending = nil     -- { rays = { {rel, result} }, frames, move_rel, speed, held }
local last_pos, last_t = nil, nil
local last_played = {}  -- kind/rel -> time
local last_bump = -10

local function range()
    return tonumber(config.get("wall_cue_range")) or 2.0
end

local function play(c, t)
    local key = c.kind .. c.rel
    if (last_played[key] or -10) + c.interval > t then return end
    last_played[key] = t
    local vol = (c.volume or 0.6) * (tonumber(config.get("wall_cue_volume")) or 0.6)
    if c.kind == "front" then
        sound.play("wall_front", { pan = c.pan, freq = c.freq, volume = vol })
    else
        sound.play("wall_side", { pan = c.pan, volume = vol })
    end
end

local function start_batch(p, vy, move_rel, speed, held)
    local r = rays()
    if r == nil or r.start_ray == nil then return end
    local list = {}
    for _, rel in ipairs(DIRS) do
        local a = math.rad(vy - rel)
        local dx, dz = math.sin(a), math.cos(a)
        for _, h in ipairs(HEIGHTS) do
            local from = Vector3f.new(p.x + dx * START, p.y + h, p.z + dz * START)
            local to = Vector3f.new(p.x + dx * (range() + START), p.y + h, p.z + dz * (range() + START))
            list[#list + 1] = { rel = rel, result = r.start_ray(from, to) }
        end
    end
    pending = { rays = list, frames = 0, move_rel = move_rel, speed = speed, held = held }
end

local function finish(t)
    local pd = pending
    pd.frames = pd.frames + 1
    for _, r in ipairs(pd.rays) do
        if r.result:call("get_Finished") ~= true then
            if pd.frames > 12 then
                for _, q in ipairs(pd.rays) do pcall(q.result.release, q.result) end
                pending = nil
            end
            return
        end
    end
    pending = nil
    local rd = rays()
    local dists = {}
    for _, r in ipairs(pd.rays) do
        local d = rd.hit_distance(r.result)
        r.result:release()
        if d then
            d = d + START
            if dists[r.rel] == nil or d < dists[r.rel] then dists[r.rel] = d end
        end
    end
    -- A thud when pressing into a wall and not moving.
    if pd.held and pd.speed < 0.25 and t - last_bump > 0.7 then
        local nearest
        for _, d in pairs(dists) do if nearest == nil or d < nearest then nearest = d end end
        if nearest and nearest < BUMP_DIST then
            last_bump = t
            sound.play("wall_bump", { volume = 0.8 })
        end
    end
    for _, c in ipairs(M.plan(dists, pd.move_rel, range())) do play(c, t) end
end

function M.on_frame()
    if config.get("wall_cues") == false or not config.get("sound_cues") then return end
    local n = re4access_speech
    if not (n and n.is_foreground and n.is_foreground()) then return end
    if RE4ACCESS_LIST_OPEN or menu_reader.menu_active() then return end
    local t = clock.now()
    if pending then
        local ok, err = pcall(finish, t)
        if not ok then
            pending = nil
            log.warn("walls: " .. tostring(err))
        end
        return
    end
    if t < next_batch then return end
    next_batch = t + INTERVAL
    local ok, err = pcall(function()
        local pc = player()
        if pc == nil then last_pos = nil return end
        local p = pc:call("get_Position")
        local vy = view_yaw()
        local speed, move_rel = 0, nil
        if last_pos and last_t and t - last_t > 0.01 then
            local dx, dz = p.x - last_pos.x, p.z - last_pos.z
            local len = math.sqrt(dx * dx + dz * dz)
            speed = len / (t - last_t)
            if speed >= MIN_SPEED and speed < 20 then
                move_rel = norm(vy - math.deg(math.atan(dx, dz)))
            end
        end
        last_pos, last_t = { x = p.x, z = p.z }, t
        local held = key_held()
        if move_rel or held then start_batch(p, vy, move_rel, speed, held) end
    end)
    if not ok then log.warn("walls: " .. tostring(err)) end
end

return M
