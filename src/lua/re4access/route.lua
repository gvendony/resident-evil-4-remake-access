-- Recorded routes: the mod's "critical path", like The Last of Us Part II's
-- navigation assistance (see docs/navigation_plan.md).
--
-- Route files: reframework/data/re4access_routes/<name>.json
--   { "name": "...", "points": [ { "x":..,"y":..,"z":.., "action": "Duck under the barbed wire" }, ... ] }
--   "action": the player must do something here (auto-walk stops, X names it).
--   "note": spoken once when the player passes nearby, nothing stops.
-- A route is active while the player is within ACTIVE_RANGE of one of its points.
--
-- Following (each optional):
--   face key (X): handled by orientation, which calls M.face() when a route is active
--   auto-walk (F8): autowalk asks M.next_walk_target() for the next point
--   guidance tone (config route_tone, toggle key F10): a beep panned toward the next point,
--     a lower tone when more than OFF_PATH meters from the route
-- Recording is done through the development remote control (remote.lua: rec ...).
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local sound = require("re4access.sound")
local M = {}

local DIR = "re4access_routes"
local ACTIVE_RANGE = 20   -- meters to the nearest route point
local OFF_PATH = 3.0      -- meters from the route line
local LOOKAHEAD = 2.5     -- next point at least this far ahead
local TONE_INTERVAL = 0.7 -- seconds between guidance beeps

local routes = {}         -- loaded route tables
local active = nil        -- { route, index (nearest point), dist }

local function player_pos()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local ok, p = pcall(function() return cm:call("getPlayerContextRef()"):call("get_Position") end)
    if ok and p then return { x = p.x, y = p.y, z = p.z } end
    return nil
end

local function view_yaw()
    local cam = sdk.get_primary_camera()
    local a = cam:call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
    local s = config.get("camera_axis_sign") or -1
    return math.deg(math.atan(a.x * s, a.z * s))
end

local function wrap(a)
    while a > 180 do a = a - 360 end
    while a < -180 do a = a + 360 end
    return a
end

-- Distance for matching the player to route points. Height counts double:
-- the lodge's ground floor lies right above the basement part of the route
-- (on the ground floor the player was matched to the basement, observed
-- 2026-11-30 in the full game).
local function dist2d(a, b)
    local dx, dz = a.x - b.x, a.z - b.z
    local dy = (a.y and b.y) and (a.y - b.y) * 2 or 0
    return math.sqrt(dx * dx + dz * dz + dy * dy)
end

-- Line of sight to route points ---------------------------------------
-- Straight-line distance ignores walls: in a side room the nearest point can
-- be on the porch behind the wall. Physics rays (async, read a few frames
-- later) mark points the player cannot see; those are skipped.
local radar = require("re4access.radar")
local EYE = 1.2          -- meters above the feet for both ends of the ray
local LOS_RANGE = 8.0    -- only points this close are checked
local LOS_MAX = 10       -- rays per batch
local LOS_INTERVAL = 0.25
local vis = {}           -- [route][index] = { ok, x, z } (player position when cast)
local batch = nil        -- { route, items = { { i, result, len } }, x, z, t }
local next_batch = 0

-- true / false when known for the player's current place, nil when unknown.
local function visible(r, i, p)
    local v = vis[r] and vis[r][i]
    if v and math.abs(v.x - p.x) + math.abs(v.z - p.z) < 1.0 then return v.ok end
    return nil
end

local function los_frame(p, r, center)
    local t = clock.now()
    if batch then
        local done = true
        for _, it in ipairs(batch.items) do
            if it.result:call("get_Finished") ~= true then done = false end
        end
        if not done and t - batch.t < 0.5 then return end
        vis[batch.route] = vis[batch.route] or {}
        for _, it in ipairs(batch.items) do
            local ok, d = pcall(radar.hit_distance, it.result)
            local seen = not ok or d == nil or d >= it.len - 0.4
            vis[batch.route][it.i] = { ok = seen, x = batch.x, z = batch.z }
        end
        batch = nil
        return
    end
    if r == nil or t < next_batch then return end
    next_batch = t + LOS_INTERVAL
    local cand = {}
    for i = math.max(1, center - 6), math.min(#r.points, center + 14) do
        local d = dist2d(p, r.points[i])
        if d <= LOS_RANGE then cand[#cand + 1] = { i = i, d = d } end
    end
    table.sort(cand, function(a, b) return a.d < b.d end)
    local items = {}
    for k = 1, math.min(LOS_MAX, #cand) do
        local q = r.points[cand[k].i]
        local from = Vector3f.new(p.x, p.y + EYE, p.z)
        local to = Vector3f.new(q.x, q.y + EYE, q.z)
        local len = math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2 + (q.z - p.z) ^ 2)
        local ok, res = pcall(radar.start_ray, from, to)
        if ok and res then items[#items + 1] = { i = cand[k].i, result = res, len = len } end
    end
    if #items > 0 then batch = { route = r, items = items, x = p.x, z = p.z, t = t } end
end

-- Relative bearing to a point (positive = right; yaw grows to the left).
local function bearing(p, q)
    local ok, vy = pcall(view_yaw)
    if not ok then return nil end
    return wrap(vy - math.deg(math.atan(q.x - p.x, q.z - p.z)))
end

function M.load()
    routes = {}
    local ok, files = pcall(fs.glob, DIR .. "\\\\.*json")
    if not ok or type(files) ~= "table" then files = {} end
    for _, f in ipairs(files) do
        local okj, r = pcall(json.load_file, f)
        if okj and type(r) == "table" and type(r.points) == "table" and #r.points > 1 then
            r.file = f
            -- Progress survives a script reload (it is kept in a global).
            RE4ACCESS_ROUTE_REACHED = RE4ACCESS_ROUTE_REACHED or {}
            r.reached = RE4ACCESS_ROUTE_REACHED[f]
            routes[#routes + 1] = r
        end
    end
    log.info("routes: " .. #routes .. " loaded")
end

local function set_reached(r, i)
    r.reached, r.at_action = i, nil
    RE4ACCESS_ROUTE_REACHED = RE4ACCESS_ROUTE_REACHED or {}
    if r.file then RE4ACCESS_ROUTE_REACHED[r.file] = i end
end

-- Nearest point of any route; sets `active`.
-- Routes can pass the same place twice (out to a key and back), so while a
-- route is being followed only a window around the last position on it is
-- searched; the whole route only when the player is far from that window.
-- The window reaches far back so that on a detour the way in (earlier
-- points) wins over the way out at the same spot: equal distances keep the
-- lower index. Points before an action already reached are never used.
local WINDOW_BACK, WINDOW_AHEAD, WINDOW_RANGE = 12, 12, 5.0
local AT_ACTION = 1.5   -- meters: the player is at an action point
local LEFT_ACTION = 2.5 -- meters: after being at it, this far away = done
-- A route with "maps" (navigation map names) belongs to those levels only.
-- 2026-12-01: the chapter 1 route lists the demo's maps (AIMap_loc7x) and the
-- full game's (NavMesh_Loc40xx): its start is the same place in both. 0.1.1
-- listed only the demo's maps, which left the full game's start with no
-- guidance at all (the user, 2026-12-01: "nothing at the start to aim for to
-- get into the house").
function M.matches(r, names)
    if type(r.maps) ~= "table" then return true end
    for _, n in ipairs(names or {}) do
        for _, m in ipairs(r.maps) do
            if n == m then return true end
        end
    end
    return false
end

local function current_maps()
    local pf = package.loaded["re4access.pathfind"] or require("re4access.pathfind")
    local ok, names = pcall(pf.map_names)
    if ok and type(names) == "table" then return names end
    return {}
end

local function update_active(p)
    local names = current_maps()
    local here = {}
    for _, r in ipairs(routes) do
        if M.matches(r, names) then here[#here + 1] = r end
    end
    if active and not M.matches(active.route, names) then active = nil end
    if active then
        local r, best = active.route, nil
        -- Never go back before an action point already reached: on a detour
        -- (side room and back) the way back has the same points as the way in.
        local from = math.max(r.reached or 1, active.index - WINDOW_BACK)
        for i = from, math.min(#r.points, active.index + WINDOW_AHEAD) do
            local d = dist2d(p, r.points[i])
            if visible(r, i, p) ~= false and (best == nil or d < best.dist - 0.3) then best = { route = r, index = i, dist = d } end
            if r.points[i].action and i > (r.reached or 0) then
                if d <= AT_ACTION then
                    r.at_action = i
                elseif r.at_action == i and d >= LEFT_ACTION then
                    set_reached(r, i)
                end
            end
        end
        if best and best.dist <= WINDOW_RANGE then
            active = best
            return
        end
    end
    -- Points before the last action reached are not considered first: the
    -- route passes the basement twice (down, then back up), and the nearest
    -- point of the way down sent the player back to the curtain.
    local best = nil
    for _, r in ipairs(here) do
        for i, q in ipairs(r.points) do
          if i >= (r.reached or 1) then
            local d = dist2d(p, q)
            -- Close points only: a far one after the progress mark (the basement
            -- below the player) must not win over the place the player is.
            if d <= (r.reached and WINDOW_RANGE or ACTIVE_RANGE) and visible(r, i, p) ~= false and (best == nil or d < best.dist) then
                best = { route = r, index = i, dist = d }
            end
          end
        end
    end
    -- Nothing near after the last action reached (new game, earlier checkpoint):
    -- search the whole route and forget the progress.
    if best == nil then
        for _, r in ipairs(here) do
            for i, q in ipairs(r.points) do
                local d = dist2d(p, q)
                if d <= ACTIVE_RANGE and (best == nil or d < best.dist) then best = { route = r, index = i, dist = d } end
            end
        end
        if best and best.route.reached then set_reached(best.route, nil) end
    end
    active = best
end

function M.active() return active ~= nil end

-- Index of the next point to head for: the first point after the nearest one
-- that is at least LOOKAHEAD away, but not beyond the next action point.
-- Turn of the route at point i, in degrees (0 = straight on).
local function turn_at(r, i)
    local a, b, c = r.points[i - 1], r.points[i], r.points[i + 1]
    if a == nil or c == nil then return 0 end
    local h1 = math.deg(math.atan(b.x - a.x, b.z - a.z))
    local h2 = math.deg(math.atan(c.x - b.x, c.z - b.z))
    return math.abs(wrap(h2 - h1))
end

-- A corner (doorway, turn into a side room) is never skipped by the
-- lookahead: the straight line past it can go through a wall.
local CORNER = 45

local function next_index(p)
    local r = active.route
    local i = active.index
    while i < #r.points do
        local d = dist2d(p, r.points[i])
        if i > active.index and visible(r, i, p) == false then return i - 1 end
        -- An action point stays the target until it is done (left after being there).
        if r.points[i].action and i > (r.reached or 0) then return i end
        if d >= LOOKAHEAD then return i end
        if i > active.index and d > 1.0 and turn_at(r, i) >= CORNER then return i end
        i = i + 1
    end
    return #r.points
end

-- Next action point and its distance along the route from index i.
local function next_action(p, i)
    local r = active.route
    local d = dist2d(p, r.points[i])
    for j = i, #r.points do
        if j > i then d = d + dist2d(r.points[j - 1], r.points[j]) end
        if r.points[j].action and j > (r.reached or 0) then return r.points[j], d end
    end
    return nil, d
end

local last_face = nil  -- { i, t }: the action X last said "Here" for

-- X key: turn toward the next route point and say what comes next.
-- Bearing (degrees, positive = right) and distance to the next route point, for the
-- held navigation key. nil when no route is active.
function M.next_bearing()
    local p = player_pos()
    if p == nil or active == nil then return nil end
    local q = active.route.points[next_index(p)]
    if q == nil then return nil end
    return bearing(p, q), dist2d(p, q)
end

function M.face(camera)
    local p = player_pos()
    if p == nil or active == nil then return false end
    local i = next_index(p)
    local q = active.route.points[i]
    local here = q.action and i > (active.route.reached or 0) and dist2d(p, q) <= AT_ACTION
    -- X again at the same action within a few seconds: it is done (for
    -- example the item was taken before the mod could notice); go on.
    local t = clock.now()
    local prefix = ""
    if here and last_face and last_face.i == i and t - last_face.t < 5 then
        set_reached(active.route, i)
        last_face = nil
        prefix = "Done. "
        i = next_index(p)
        q = active.route.points[i]
        here = q.action and i > (active.route.reached or 0) and dist2d(p, q) <= AT_ACTION
    end
    last_face = here and { i = i, t = t } or nil
    local a = bearing(p, (here and q.look) and q.look or q)
    if a ~= nil and not (here and q.look == nil) then camera.turn_by(a) end
    local r = active.route
    local dbg = {}
    for k = math.max(1, active.index - 4), math.min(#r.points, active.index + 6) do
        local v = visible(r, k, p)
        dbg[#dbg + 1] = string.format("%d(%.1f,%.1f)%s%s", k, r.points[k].x, r.points[k].z,
            v == nil and "?" or (v and "+" or "-"), r.points[k].action and "A" or "")
    end
    log.info(string.format("route face: player (%.1f, %.1f) nearest %d next %d reached %s | %s",
        p.x, p.z, active.index, i, tostring(r.reached), table.concat(dbg, " ")))
    local act, d = next_action(p, i)
    if here then
        speech.say(prefix .. "Here: " .. q.action, true)
    elseif act then
        speech.say(prefix .. string.format("%s, %d meters", act.action, math.floor(d + 0.5)), true)
    else
        speech.say(prefix .. string.format("Path, %d meters to the end", math.floor(d + 0.5)), true)
    end
    return true
end

-- Screens that show an action was carried out: item obtained (Gui_ui3040,
-- "Hunter's Lodge Key", Close), file read (Gui_ui3220, "Crude Charm").
-- Opening the examine view also counts (observed 2026-11-29).
local DONE_SCREENS = { Gui_ui3040 = true, Gui_ui3220 = true }

local function check_done()
    if active == nil then return end
    local r = active.route
    if r.at_action == nil then return end
    local ls = RE4ACCESS_LAST_SCREEN
    local by_screen = ls and DONE_SCREENS[ls.name] and clock.now() - ls.t < 2.0
    if by_screen or RE4ACCESS_EXAMINING then
        log.info("route: action " .. r.at_action .. " done (" .. (by_screen and ls.name or "examine") .. ")")
        set_reached(r, r.at_action)
    end
end

-- The player goes on from the action point they stand at (F8 there): it is done.
function M.done_here()
    local p = player_pos()
    if p == nil or active == nil then return end
    local r = active.route
    if r.at_action and dist2d(p, r.points[r.at_action]) <= AT_ACTION then
        set_reached(r, r.at_action)
    end
end

-- Auto-walk: the next point to walk to; action = text when it is an action point.
function M.next_walk_target()
    local p = player_pos()
    if p == nil then return nil end
    update_active(p)
    if active == nil then return nil end
    local i = next_index(p)
    local q = active.route.points[i]
    return { name = "path", pos = { x = q.x, y = q.y, z = q.z }, action = q.action, last = i == #active.route.points }
end

-- Distance from the player to the route line near the nearest point.
local function off_path_distance(p)
    local r, i = active.route, active.index
    local best = dist2d(p, r.points[i])
    for _, j in ipairs({ i - 1, i }) do
        local a, b = r.points[j], r.points[j + 1]
        if a and b then
            local vx, vz = b.x - a.x, b.z - a.z
            local len2 = vx * vx + vz * vz
            if len2 > 0 then
                local t = math.max(0, math.min(1, ((p.x - a.x) * vx + (p.z - a.z) * vz) / len2))
                local cx, cz = a.x + vx * t, a.z + vz * t
                best = math.min(best, math.sqrt((p.x - cx) ^ 2 + (p.z - cz) ^ 2))
            end
        end
    end
    return best
end

-- Recording -------------------------------------------------------------
-- Kept in a global, so a script reload does not lose a recording in progress.
local function rec_get() return RE4ACCESS_ROUTE_REC end
local function rec_set(v) RE4ACCESS_ROUTE_REC = v end

function M.rec_start(name)
    rec_set({ name = name, points = {} })
    log.info("route recording started: " .. name)
end

function M.rec_point(action)
    local rec = rec_get()
    if rec == nil then return end
    local p = player_pos()
    if p == nil then return end
    local last = rec.points[#rec.points]
    if action == nil and last and dist2d(last, p) < 1.0 then return end
    rec.points[#rec.points + 1] = { x = math.floor(p.x * 100 + 0.5) / 100, y = math.floor(p.y * 100 + 0.5) / 100,
        z = math.floor(p.z * 100 + 0.5) / 100, action = action }
    log.info(string.format("route point %d (%.2f, %.2f)%s", #rec.points, p.x, p.z, action and (" action: " .. action) or ""))
end

function M.rec_stop()
    local rec = rec_get()
    if rec == nil then return end
    -- Saved outside the routes folder, so a raw recording is not loaded as a route.
    json.dump_file("re4access_recordings/" .. rec.name .. ".json", { name = rec.name, points = rec.points })
    log.info("route saved: " .. rec.name .. " with " .. #rec.points .. " points")
    rec_set(nil)
    M.load()
end

-- Frame ----------------------------------------------------------------------
local KEYS = { F10 = 0x79, F11 = 0x7A }
local was_down = false
local next_tone = 0
local last_refresh = 0

function M.on_frame()
    local t = clock.now()
    local p = nil
    if rec_get() and t - last_refresh > 0.25 then
        last_refresh = t
        M.rec_point(nil)  -- automatic points every meter while recording
    end
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    check_done()
    do
        local pp = player_pos()
        if pp then
            if active then
                pcall(los_frame, pp, active.route, active.index)
            elseif routes[1] then
                -- Not on a route yet: check around the nearest point of the first route.
                local bi, bd = nil, nil
                for i, q in ipairs(routes[1].points) do
                    local d = dist2d(pp, q)
                    if bd == nil or d < bd then bi, bd = i, d end
                end
                if bd and bd <= ACTIVE_RANGE then pcall(los_frame, pp, routes[1], bi) end
            end
        end
    end

    local vk = KEYS[config.get("route_tone_key") or ""]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg then
            local on = not config.get("route_tone")
            config.set("route_tone", on)
            speech.say(on and "Path tone on" or "Path tone off", true)
        end
        was_down = down
    end

    if t >= next_tone then
        next_tone = t + TONE_INTERVAL
        p = player_pos()
        if p == nil then return end
        update_active(p)
        -- Notes ("note" field): spoken once when the player comes near.
        if active and fg then
            -- Only notes at the current place on the route: a detour passes the
            -- same spot on the way in and out.
            local pts = active.route.points
            for i = math.max(1, active.index - 2), math.min(#pts, active.index + 2) do
                local q = pts[i]
                if q.note and not q.note_said and dist2d(p, q) < 2.5 then
                    q.note_said = true
                    speech.say(q.note, false)
                    sound.play("action", { volume = 0.5 })
                end
            end
        end
        if active and config.get("route_tone") and fg then
            local i = next_index(p)
            local q = active.route.points[i]
            local a = bearing(p, q)
            if a then
                local pan = math.max(-1, math.min(1, a / 90))
                if off_path_distance(p) > OFF_PATH then
                    sound.play("off_path", { pan = pan, volume = 0.5 })
                else
                    -- Higher pitch when the next point is straight ahead.
                    local freq = 660 + 440 * (1 - math.min(1, math.abs(a) / 90))
                    sound.play("path", { pan = pan, volume = 0.45, freq = freq })
                end
            end
        end
    end
end

M.load()

return M
