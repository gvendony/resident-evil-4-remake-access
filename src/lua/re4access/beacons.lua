-- Beacons (config beacon_cues, default on): short sounds from the interesting things
-- around, panned to the side they are on, so the surroundings can be heard.
-- Asked for 2026-12-02 by a playtester: doors, stairs, key items and the like need
-- stereo cues in a fast game. One sound per kind, so the kind can be told by ear:
--   key item (beacon_key), other item or document (beacon_item), door (beacon_door),
--   ladder or stairs (beacon_ladder), an item hidden in a box (beacon_crate).
-- Every BEACON_INTERVAL the nearest thing of each kind within beacon_range sounds,
-- at most MAX_PER_ROUND of them, one after another. Things behind are quieter.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local sound = require("re4access.sound")
local menu_reader = require("re4access.menu_reader")
local M = {}

local BEACON_INTERVAL = 2.0
local MAX_PER_ROUND, GAP = 3, 0.25
local MAX_HEIGHT = 3
local KINDS = { "Door", "Item", "Ladder", "Document" }

local function wrap(a)
    while a > 180 do a = a - 360 end
    while a < -180 do a = a + 360 end
    return a
end

-- Which beacon kind a map point is, or nil. toggles: { items, doors, ladders, crates }
-- (false switches a kind off).
function M.classify(pt, toggles)
    local name = (pt.name or ""):lower()
    if pt.kind == "Box" then
        return toggles.boxes ~= false and "beacon_box" or nil
    elseif pt.kind == "Door" then
        return toggles.doors ~= false and "beacon_door" or nil
    elseif pt.kind == "Ladder" then
        return toggles.ladders ~= false and "beacon_ladder" or nil
    elseif pt.kind == "Item" or pt.kind == "Document" then
        if name:find("in a box", 1, true) then
            return toggles.crates ~= false and "beacon_crate" or nil
        end
        if toggles.items == false then return nil end
        if pt.kind == "Item" and name:find("key", 1, true) then return "beacon_key" end
        return "beacon_item"
    end
    return nil
end

-- Pure: points { {kind, name, pos} }, player position p, view yaw vy (degrees),
-- range in metres. Returns the sounds of this round in playing order:
-- { cue, pan, volume, dist, delay }.
function M.plan(points, p, vy, range, toggles)
    local best = {}   -- cue -> { dist, rel }
    for _, pt in ipairs(points) do
        local cue = M.classify(pt, toggles or {})
        if cue and math.abs(pt.pos.y - p.y) <= MAX_HEIGHT then
            local dx, dz = pt.pos.x - p.x, pt.pos.z - p.z
            local d = math.sqrt(dx * dx + dz * dz)
            if d <= range and d > 0.3 and (best[cue] == nil or d < best[cue].dist) then
                best[cue] = { cue = cue, dist = d, dy = pt.pos.y - p.y, name = pt.name, pos = pt.pos, rel = wrap(vy - math.deg(math.atan(dx, dz))) }
            end
        end
    end
    local list = {}
    for _, b in pairs(best) do list[#list + 1] = b end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    local out = {}
    for i = 1, math.min(MAX_PER_ROUND, #list) do
        local b = list[i]
        local vol = 0.35 + 0.65 * (1 - b.dist / range)
        if math.abs(b.rel) > 100 then vol = vol * 0.6 end
        out[#out + 1] = { cue = b.cue, dist = b.dist, dy = b.dy, name = b.name, pos = b.pos, rel = b.rel, delay = (i - 1) * GAP,
                          pan = math.max(-1, math.min(1, b.rel / 90)) * math.min(1, b.dist / 2), volume = vol }
    end
    return out
end

local function view_yaw()
    local cam = sdk.get_primary_camera()
    local a = cam:call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
    local s = config.get("camera_axis_sign") or -1
    return math.deg(math.atan(a.x * s, a.z * s))
end

-- Degrees the point lies above (+) or below (-) the camera's line of sight.
function M.pitch_error(pos)
    local tr = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform")
    local cp, z = tr:call("get_Position"), tr:call("get_AxisZ")
    local s = config.get("camera_axis_sign") or -1
    local fy = math.deg(math.asin(math.max(-1, math.min(1, z.y * s))))
    local dx, dy, dz = pos.x - cp.x, pos.y - cp.y, pos.z - cp.z
    local len = math.sqrt(dx * dx + dy * dy + dz * dz)
    if len < 0.1 then return 0 end
    return math.deg(math.asin(dy / len)) - fy
end

-- nil on the title screen and while a level loads: there is no player then.
local function player_pos()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local pl = cm and cm:call("getPlayerContextRef()")
    return pl and pl:call("get_Position")
end

local next_round = 0

-- The breakable-box click sounds much more often than the other beacons (BOX_INTERVAL):
-- it is used for aiming, which needs quick feedback (asked for 2026-12-05). The box list is
-- found every BOX_REFRESH seconds (a scene search is expensive); each tick takes the nearest
-- still-intact box of the six nearest.
local BOX_INTERVAL, BOX_FAST, BOX_REFRESH = 0.3, 0.08, 1.5
local box_next, box_refresh_at, box_cache = 0, 0, {}

local function box_tick(t)
    if config.get("beacon_boxes") == false then return end
    if t < box_next then return end
    box_next = t + BOX_INTERVAL
    local n = re4access_speech
    if not (n and n.is_foreground and n.is_foreground()) then return end
    if RE4ACCESS_LIST_OPEN or menu_reader.menu_active() then return end
    local ok, err = pcall(function()
        local pp = player_pos()
        if pp == nil then box_cache, box_refresh_at = {}, 0 return end
        local ba = require("re4access.box_aim")
        if t >= box_refresh_at then
            box_refresh_at = t + BOX_REFRESH
            box_cache = {}
            for i, b in ipairs(ba.find_boxes(pp)) do
                if i > 6 then break end
                box_cache[#box_cache + 1] = b
            end
        end
        local best, best_d
        for _, b in ipairs(box_cache) do
            local dx, dz = b.pos.x - pp.x, b.pos.z - pp.z
            local d = math.sqrt(dx * dx + dz * dz)
            if (best_d == nil or d < best_d) and b.box:call("get_IsBroken") ~= true then best, best_d = b, d end
        end
        if best == nil then return end
        local range = tonumber(config.get("beacon_range")) or 10
        local plan = M.plan({ { kind = "Box", name = "Box", pos = best.pos } }, pp, view_yaw(), range, {})
        local s = plan[1]
        if s == nil then return end
        local level = tonumber(config.get("beacon_volume")) or 0.6
        local opts = { pan = s.pan, volume = s.volume * level }
        local okp, ep = pcall(M.pitch_error, best.pos)
        if okp and ep then opts.freq = 1000 * 2 ^ (math.max(-2, math.min(2, ep / 8))) end
        sound.play("beacon_box", opts)
        -- The crosshair is on the box (within a box's half width, 2 to 8 degrees): the
        -- clicks come fast, so the player knows to shoot.
        if okp and ep and s.rel then
            local tol = math.max(2, math.min(8, math.deg(math.atan(0.3 / math.max(s.dist, 0.5)))))
            -- Graded: the clicks speed up as the combined error (side and height) shrinks,
            -- fastest only when both fit.
            local e = math.sqrt(s.rel * s.rel + ep * ep) / tol
            box_next = t + math.max(BOX_FAST, math.min(BOX_INTERVAL, BOX_FAST + (e - 1) * 0.08))
        end
    end)
    if not ok then
        box_next = t + 10
        log.warn("box beacon: " .. tostring(err))
    end
end

function M.on_frame()
    if config.get("beacon_cues") == false or not config.get("sound_cues") then return end
    local t = clock.now()
    box_tick(t)
    if t < next_round then return end
    next_round = t + BEACON_INTERVAL
    local n = re4access_speech
    if not (n and n.is_foreground and n.is_foreground()) then return end
    if RE4ACCESS_LIST_OPEN or menu_reader.menu_active() then return end
    local ok, err = pcall(function()
        local range = tonumber(config.get("beacon_range")) or 10
        local pts = require("re4access.orientation").points_of(KINDS, range, false)
        local pp = player_pos()
        if pp == nil or #pts == 0 then return end
        local toggles = { items = config.get("beacon_items"), doors = config.get("beacon_doors"),
                          ladders = config.get("beacon_ladders"), crates = config.get("beacon_crates") }
        local level = tonumber(config.get("beacon_volume")) or 0.6
        for _, s in ipairs(M.plan(pts, pp, view_yaw(), range, toggles)) do
            if s.pos and clock.now() - (M.last_log or -99) > 1 then
                M.last_log = clock.now()
                log.info(string.format("beacon %s: %s at (%.2f, %.2f, %.2f), %.1f m, %.0f degrees right of the view",
                    s.cue, tostring(s.name), s.pos.x, s.pos.y, s.pos.z, s.dist, -(s.rel or 0)))
            end
            local opts = { pan = s.pan, volume = s.volume * level }
            -- A box sounds higher when it is above the crosshair, lower when below:
            -- 1000 Hz when level, every 8 degrees off moves the pitch by one octave
            -- (clamped to two octaves each way, 250 to 4000 Hz).
            if s.cue == "beacon_box" and s.pos then
                local okp, ep = pcall(M.pitch_error, s.pos)
                if okp and ep then
                    opts.freq = 1000 * 2 ^ (math.max(-2, math.min(2, ep / 8)))
                end
            end
            if s.delay <= 0 then sound.play(s.cue, opts)
            else sound.after(s.delay, function() sound.play(s.cue, opts) end) end
        end
    end)
    if not ok then
        next_round = t + 10
        log.warn("beacons: " .. tostring(err))
    end
end

return M
