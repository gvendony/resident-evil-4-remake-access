-- Auto-walk to the selected target (config autowalk_key, default F8; again to
-- stop). An optional assist: it holds the game's own keys, W to walk forward
-- and the arrow keys (the game's camera keys) to steer, so Leon moves exactly
-- as with the keyboard. There is no route planner (the navigation mesh links
-- could not be read, see docs/game-api.md), so obstacles are avoided locally
-- with physics rays: it steers toward the target, and around anything closer
-- than CLEARANCE ahead, toward the most open direction.
-- Stops on arrival, when stuck, on menus, focus loss, the stop key or Ctrl.
local log = require("re4access.log")
local clock = require("re4access.clock")
local speech = require("re4access.speech")
local config = require("re4access.config")
local menu_reader = require("re4access.menu_reader")
local orientation = require("re4access.orientation")
local pathfind = require("re4access.pathfind")
local radar = require("re4access.radar")
local route = require("re4access.route")
local cart = require("re4access.cart")
local M = {}

local KEYS = { F8 = 0x77, F9 = 0x78, F10 = 0x79 }
local VK_W, VK_LEFT, VK_RIGHT, VK_CTRL = 0x57, 0x25, 0x27, 0x11
local VK_SHIFT = 0xA0
local RUN_ENEMY_RANGE = 15

-- A hot reload drops the walk state while its keys may still be held down:
-- let them go once when the module loads (a key-up for a key that is up does nothing).
if RE4ACCESS_AUTOWALK_ACTIVE then
    local n = re4access_speech
    if n and n.key_event then
        for _, k in ipairs({ VK_W, VK_LEFT, VK_RIGHT, 0x46, 0x45, 0xA0 }) do pcall(n.key_event, k, false) end
    end
    RE4ACCESS_AUTOWALK_ACTIVE = nil
end
local USER_KEYS = { 0xBC, 0xBE, 0x76, 0x4E, 0x23, 0x53, 0x41, 0x44 }  -- , . F7 N End S A D: the user takes over

local ARRIVE = 1.5          -- meters to the target
local CLEARANCE = 1.5       -- meters free needed to walk a direction (narrow passages are ~1.3 m off the walls)
local PROBE = 4.0           -- ray length
local PROBE_ANGLES = { -90, -60, -30, 0, 30, 60, 90 }
local PROBE_HEIGHTS = { 0.25, 0.5, 0.75, 1.0, 1.4 }
local STEER_DEADZONE = 6    -- degrees
local STUCK_SECONDS = 1.5   -- less than 0.3 m in this long counts as stuck

local walk = nil   -- running state
local was_down = false

local function native() return re4access_speech end

local function release(key)
    local n = native()
    if walk and walk.held[key] and n and n.key_event then n.key_event(key, false) end
    if walk then walk.held[key] = nil end
end

local function press(key)
    local n = native()
    if walk and not walk.held[key] and n and n.key_event then
        n.key_event(key, true)
        walk.held[key] = true
    end
end

local function stop(message)
    if walk == nil then return end
    for key in pairs(walk.held) do release(key) end
    if walk.tap and walk.tap.frames < 8 then
        local n = re4access_speech
        if n and n.key_event then n.key_event(walk.tap.key, false) end
    end
    for _, rq in ipairs(walk.rays or {}) do pcall(rq.result.release, rq.result) end
    log.info("autowalk stopped: " .. tostring(message))
    walk = nil
    RE4ACCESS_AUTOWALK_ACTIVE = nil
    if message then speech.say(message, true) end
end

function M.on_unload() stop(nil) end

local function enemy_near(p)
    local ok, near = pcall(function()
        for _, e in ipairs(require("re4access.enemies").live()) do
            local dx, dz = e.pos.x - p.x, e.pos.z - p.z
            if dx * dx + dz * dz < RUN_ENEMY_RANGE * RUN_ENEMY_RANGE then return true end
        end
        return false
    end)
    return ok and near
end

local function crouching()
    local ok, v = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_IsCrouch")
    end)
    return ok and v == true
end

-- Pure: press F at a climbing prompt now? Up and down moves are taken at once
-- when the target is on that level; anything else only when the walk stalls
-- (2026-12-19: at the windmill ladder the prompt flickered and the walk
-- crouched instead).
function M.should_climb(move, target_dy, stalled)
    if move == nil then return false end
    if move == "Climb Up" and target_dy > 1.5 then return true end
    if (move == "Drop Down" or move == "Climb Down") and target_dy < -1.5 then return true end
    return stalled == true
end

-- " Nearby: Windmill lever, 6 meters, ahead" when a lever or drive is near.
local function mechanism_hint(p)
    local it = package.loaded["re4access.interact"]
    if not (it and it.mechanism_near) then return nil end
    local m = it.mechanism_near(p, 20)
    if not m then return nil end
    local d, words = orientation.where(m.pos)
    return string.format("A %s is nearby, %d meters, %s. Open the U list", m.name:lower(),
        math.floor((d or m.d) + 0.5), words or "")
end

local function player_pos()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local ok, p = pcall(function() return cm:call("getPlayerContextRef()"):call("get_Position") end)
    if ok and p then return p end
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

-- One frame of pushing a road-blocking cart (cart.lua).
local function push_cart(p)
    local at = walk.push.at
    local dx, dz = at.x - p.x, at.z - p.z
    local want = wrap(view_yaw() - math.deg(math.atan(dx, dz)))
    local move = cart.step(walk.push, math.sqrt(dx * dx + dz * dz), want, clock.now())
    if move ~= "walk" then release(VK_W) end
    if move ~= "left" then release(VK_LEFT) end
    if move ~= "right" then release(VK_RIGHT) end
    if move ~= "hold" then release(0x46) end
    if move == "walk" then press(VK_W)
    elseif move == "left" then press(VK_LEFT)
    elseif move == "right" then press(VK_RIGHT)
    elseif move == "hold" then press(0x46)
    else
        walk.push = nil
        walk.samples, walk.anchor, walk.best, walk.way = nil, nil, nil, nil
        pathfind.clear_blocks()
        log.info("autowalk: cart push " .. move)
        if move == "fail" then speech.say("Could not face the cart", false) end
    end
end

-- Start rays around the view direction; results arrive next frame.
local function probe(p, vy)
    local rays = {}
    for _, rel in ipairs(PROBE_ANGLES) do
        local a = math.rad(vy - rel)  -- yaw grows to the left
        local dx, dz = math.sin(a), math.cos(a)
        -- Several heights: rails of a wooden fence slipped between two probe
        -- heights (observed at a fence the walk could not pass).
        for _, h in ipairs(PROBE_HEIGHTS) do
            local from = Vector3f.new(p.x + dx * 0.45, p.y + h, p.z + dz * 0.45)
            local to = Vector3f.new(p.x + dx * PROBE, p.y + h, p.z + dz * PROBE)
            rays[#rays + 1] = { rel = rel, result = radar.wall_ray(from, to) }
        end
    end
    return rays
end

-- Clearance per probe angle, or nil while rays are still running.
local function read_probe(rays)
    local out = {}
    for _, rq in ipairs(rays) do
        if rq.result:call("get_Finished") ~= true then return nil end
    end
    for _, rq in ipairs(rays) do
        local d = radar.hit_distance(rq.result)
        local c = d and (d + 0.45) or PROBE
        out[rq.rel] = math.min(out[rq.rel] or PROBE, c)
        rq.result:release()
    end
    return out
end

-- Steering angle relative to the view (positive right): the open probe
-- direction closest to the target's bearing, so the walk follows a wall until
-- the way to the target opens. Ties keep the side chosen before, to avoid
-- swinging between left and right.
local function choose(clear, want)
    local best, best_cost = nil, 1e9
    for _, rel in ipairs(PROBE_ANGLES) do
        if clear[rel] >= CLEARANCE then
            local cost = math.abs(wrap(rel - want))
            if walk.side and ((rel < 0) ~= (walk.side < 0)) then cost = cost + 10 end
            if cost < best_cost then best, best_cost = rel, cost end
        end
    end
    if best == nil then
        -- Boxed in within the probes: turn hard to the side with more room.
        best = (clear[90] or 0) >= (clear[-90] or 0) and 90 or -90
    end
    -- Head straight for the target only when the probes on both sides of its
    -- bearing are open (observed: rounding to the bearing walked into a wall
    -- 0.9 m away while the probe 22 degrees off was open).
    local lo, hi = nil, nil
    for _, rel in ipairs(PROBE_ANGLES) do
        if rel <= want and (lo == nil or rel > lo) then lo = rel end
        if rel >= want and (hi == nil or rel < hi) then hi = rel end
    end
    if lo and hi and clear[lo] >= CLEARANCE and clear[hi] >= CLEARANCE then best = want end
    if best ~= 0 then walk.side = best end
    return best
end

-- Walk to a given point (used by the development remote control and, later,
-- by route guidance). target = { name, pos = { x, y, z } }
function M.start_to(target)
    local n = native()
    if n == nil or n.key_event == nil then return false end
    if walk then stop(nil) end
    walk = { target = target, held = {}, frames = 0, last_pos = nil, still = 0, unstick = 0, steer = 0 }
    RE4ACCESS_AUTOWALK_ACTIVE = true
    log.info(string.format("autowalk start to %s (%.1f, %.1f)", target.name, target.pos.x, target.pos.z))
    return true
end

function M.active() return walk ~= nil end

local function start()
    -- On a recorded route: follow it to the next action point.
    if route.active() and not orientation.target_mode_on() then
        route.done_here()  -- F8 at an action point: go on to the next one
        local t = route.next_walk_target()
        if t then
            M.start_to(t)
            walk.on_route = true
            speech.say("Following the path", true)
            return
        end
    end
    local target = orientation.selected_target()
    if target == nil then
        speech.say("Select a target first with F6", true)
        return
    end
    local n = native()
    if n == nil or n.key_event == nil then
        speech.say("Plugin without key control", true)
        return
    end
    walk = { target = target, held = {}, frames = 0, last_pos = nil, still = 0, unstick = 0, steer = 0 }
    RE4ACCESS_AUTOWALK_ACTIVE = true
    speech.say("Walking to " .. target.name, true)
    log.info("autowalk start to " .. target.name)
end

local function step()
    walk.frames = walk.frames + 1
    -- A key tap in progress (F at a door): hold it a few frames, then let go.
    if walk.tap then
        local n = re4access_speech
        if walk.tap.frames == 8 and n and n.key_event then n.key_event(walk.tap.key, true) end
        walk.tap.frames = walk.tap.frames - 1
        if walk.tap.frames <= 0 then
            if n and n.key_event then n.key_event(walk.tap.key, false) end
            walk.tap = nil
            walk.samples = nil
        end
        return
    end
    local p = player_pos()
    if p == nil then return stop("Position unknown") end
    if walk.push then return push_cart(p) end
    local t = walk.target.pos
    local dx, dz = t.x - p.x, t.z - p.z
    local dist = math.sqrt(dx * dx + dz * dz)
    -- Same radius as ARRIVE: a smaller one let the generic "Arrived" stop fire first.
    if walk.on_route and dist <= ARRIVE then
        -- Reached a route point: stop at actions and at the end, else go on.
        if walk.target.action then
            -- At an action: stop, turn to its object and say what to do (as X does).
            stop(nil)
            route.face(require("re4access.camera"))
            return
        end
        if walk.target.last then return stop("End of path") end
        local t = route.next_walk_target()
        if t == nil then return stop("Path lost") end
        walk.target, walk.samples = t, nil
        return
    end
    if dist <= ARRIVE then return stop("Arrived at " .. walk.target.name) end
    -- A chosen target (not the route): walk along the navigation mesh path,
    -- toward its next turn, instead of straight at the target.
    if not walk.on_route then
        local okw, w, edge = pcall(orientation.waypoint_for, walk.target, p)
        if okw and w then
            local wx, wz = w.x - p.x, w.z - p.z
            local wd = math.sqrt(wx * wx + wz * wz)
            if edge and wd <= ARRIVE then
                return stop(string.format("Edge of this area. %s is %d meters further",
                    walk.target.name, math.floor(dist + 0.5)))
            end
            dx, dz = wx, wz
            walk.way = { x = p.x + wx / math.max(wd, 0.01) * math.min(1.5, wd), y = p.y, z = p.z + wz / math.max(wd, 0.01) * math.min(1.5, wd) }
        elseif okw and w == nil and walk.blocks then
            local hint = mechanism_hint(p)
            return stop("The way to " .. walk.target.name .. " is blocked. " ..
                (hint or "It may open later, or be reached from another side"))
        end
    end

    -- Crouched to pass something: stand up again 3 m further on.
    if walk.crouched_at and math.sqrt((p.x - walk.crouched_at.x) ^ 2 + (p.z - walk.crouched_at.z) ^ 2) > 3 then
        walk.crouched_at = nil
        walk.crouch_tried = false
        if crouching() then
            walk.tap = { key = 0x45, frames = 8 }
            speech.say("Standing", false)
            return
        end
    end

    -- Progress check over time, not per frame: at 144 Hz a normal walk moves
    -- about 1 cm per frame (observed false "stuck" with a per-frame limit).
    walk.samples = walk.samples or {}
    table.insert(walk.samples, { t = clock.now(), x = p.x, z = p.z })
    while #walk.samples > 1 and clock.now() - walk.samples[1].t > STUCK_SECONDS do table.remove(walk.samples, 1) end
    local first = walk.samples[1]
    local moved = math.sqrt((p.x - first.x) ^ 2 + (p.z - first.z) ^ 2)
    -- A second, longer check that nothing resets: 6 s without getting 0.5 m
    -- anywhere is stuck, whatever the steering does (observed 2026-11-30:
    -- turning in place and short pushes alternated at a closed door for
    -- minutes, and the short check never filled).
    local now = clock.now()
    -- A fence, window, ladder or ledge: the game offers "Vault Over",
    -- "Climb Up" or "Drop Down".
    local ap = package.loaded["re4access.action_prompt"]
    local move = ap and ap.traversal()
    if move then
        walk.move_seen = now
        local stalled = false
        for _, s in ipairs(walk.samples) do
            if now - s.t >= 0.7 then stalled = (p.x - s.x) ^ 2 + (p.z - s.z) ^ 2 < 0.04 end
        end
        local c = walk.climbed
        if (c == nil or now - c.t > 3) and M.should_climb(move, (walk.target.pos.y or p.y) - p.y, stalled) then
            walk.climbed = { t = now }
            walk.tap = { key = 0x46, frames = 8 }   -- F: Interact
            walk.samples, walk.anchor, walk.best = nil, nil, nil
            speech.say(move, false)
            log.info("autowalk: " .. move .. ", pressing F")
            return
        end
    end
    walk.anchor = walk.anchor or { x = p.x, z = p.z, t = now }
    local hard = false
    if math.sqrt((p.x - walk.anchor.x) ^ 2 + (p.z - walk.anchor.z) ^ 2) > 0.5 then
        walk.anchor = { x = p.x, z = p.z, t = now }
    elseif now - walk.anchor.t > 6 then
        walk.anchor.t = now
        hard = true
    end
    -- And no closer to the target for 8 s, even while wiggling about (at a
    -- fallen tree the steering moved the player back and forth by a metre
    -- for minutes, 2026-11-30, and neither check above fired).
    if walk.best == nil or dist < walk.best - 0.5 then
        walk.best, walk.best_t = dist, now
    elseif now - walk.best_t > 8 then
        walk.best_t = now
        hard = true
    end
    if hard or (now - first.t >= STUCK_SECONDS * 0.9 and moved < 0.3) then
        walk.samples = nil
        walk.turning, walk.turn_started = nil, nil
        -- A cart across the road: push it, once a walk.
        local at = not walk.cart_tried and cart.find(p)
        if at then
            walk.cart_tried = true
            for key in pairs(walk.held) do release(key) end
            speech.say("A cart blocks the way, pushing it", true)
            log.info(string.format("autowalk: pushing the cart at (%.1f, %.1f)", at.x, at.z))
            if crouching() then
                walk.crouched_at = nil
                walk.tap = { key = 0x45, frames = 8 }   -- E: stand up first
            end
            walk.push = { at = at }
            return
        end
        -- A closed door in the way (observed 2026-11-30: the lodge's crucifix
        -- room door had swung shut): press F once per door before anything else.
        local okd, doors = pcall(orientation.points_of, { "Door" }, 2.5)
        if okd and doors and doors[1] then
            walk.doors_tried = walk.doors_tried or {}
            local door = doors[1]
            -- F was tried and the door is still in the way: locked.
            local gw = package.loaded["re4access.gate_watch"]
            local locked = walk.doors_tried[door.key or door.name] and gw and gw.check()
            if locked then return stop(locked) end
            if not walk.doors_tried[door.key or door.name] then
                walk.doors_tried[door.key or door.name] = true
                -- Only where the game offers an action: a map "Gate" point at
                -- the windmill farm was a fence that does not open from that
                -- side (2026-12-01); pressing F there said "Opening the door"
                -- and nothing happened.
                local it = package.loaded["re4access.interact"]
                if it and it.action_near and not it.action_near(door.pos, 2.5) then
                    log.info("autowalk: stuck by a door without an action")
                    local hint = mechanism_hint(p)
                    if hint then return stop("Closed gate. " .. hint) end
                    speech.say("Closed gate, it does not open from this side", false)
                else
                    walk.tap = { key = 0x46, frames = 8 }   -- F: Interact
                    speech.say("Opening the door", false)
                    log.info("autowalk: stuck by a door, pressing F")
                    return
                end
            end
        end
        -- Something low in the way (fallen tree, barbed wire: the game shows
        -- "E: Crouch / Stand", observed 2026-11-30 on the way to the lake):
        -- crouch once and try again; stand up again after a few metres.
        local climbing = walk.move_seen and now - walk.move_seen < 5
        if not walk.crouch_tried and not climbing and not crouching() then
            walk.crouch_tried = true
            walk.crouched_at = { x = p.x, z = p.z }
            release(VK_SHIFT)   -- running stands the player up again
            walk.tap = { key = 0x45, frames = 8 }   -- E: Crouch
            speech.say("Crouching to pass", false)
            log.info("autowalk: stuck, crouching")
            return
        end
        walk.unstick = walk.unstick + 1
        -- Following the mesh path but not moving: something the mesh does not
        -- know stands in the way. Mark it and plan around it.
        if not walk.on_route and walk.way and walk.unstick % 2 == 0 and (walk.blocks or 0) < 4 then
            walk.blocks = (walk.blocks or 0) + 1
            pathfind.block(walk.way, 1.2)
            walk.unstick, walk.way = 0, nil
            speech.say("Blocked here, trying another way", false)
        end
        if walk.unstick > 6 then return stop("Stuck. Press N, then walk with W; F4 tells the free directions") end
        -- Turn away for a moment: force a 90 degree steer to the more open side.
        walk.force = { frames = 40, dir = walk.unstick % 2 == 1 and 90 or -90 }
        log.info("autowalk: no progress, unstick " .. walk.unstick .. (hard and " (long)" or ""))
    end

    local vy = view_yaw()
    local want = wrap(vy - math.deg(math.atan(dx, dz)))  -- target bearing, positive right

    -- Obstacle probes every few frames.
    if walk.rays then
        local clear = read_probe(walk.rays)
        if clear then
            walk.rays = nil
            walk.steer = choose(clear, want)
            local t = clock.now()
            if walk.last_debug == nil or t - walk.last_debug >= 1 then
                walk.last_debug = t
                local c = {}
                for _, rel in ipairs(PROBE_ANGLES) do c[#c + 1] = string.format("%d:%.1f", rel, clear[rel]) end
                log.info(string.format("autowalk: pos (%.1f, %.1f) dist %.1f view %.0f want %.0f steer %.0f clear %s",
                    p.x, p.z, dist, vy, want, walk.steer, table.concat(c, " ")))
            end
        end
    elseif walk.frames % 4 == 0 then
        walk.rays = probe(p, vy)
    end

    local steer = walk.steer
    -- Target behind: turn in place, always the same way until it is ahead.
    -- (Near 180 degrees the free side flipped every probe and the camera
    -- swung back and forth at the foot of the basement stairs.)
    if math.abs(want) > 70 then
        walk.turning = walk.turning or (want > 0 and 1 or -1)
    elseif math.abs(want) < 35 then
        walk.turning, walk.turn_started = nil, nil
    end
    if walk.turning and not walk.force then
        release(VK_W)
        if walk.turning > 0 then release(VK_LEFT); press(VK_RIGHT) else release(VK_RIGHT); press(VK_LEFT) end
        -- Turning in place is not being stuck, for a while. Observed
        -- 2026-11-30 at a closed lodge door: the turn never finished and,
        -- with the progress samples cleared every frame, nothing else ran.
        walk.turn_started = walk.turn_started or clock.now()
        if clock.now() - walk.turn_started < 3 then
            walk.samples = nil
        else
            walk.turning, walk.turn_started = nil, nil
            walk.force = { frames = 30, dir = 0 }   -- walk straight on for a moment
        end
        return
    end
    if walk.force then
        steer = walk.force.dir
        walk.force.frames = walk.force.frames - 1
        if walk.force.frames <= 0 then walk.force = nil end
    end

    press(VK_W)
    -- Run (Left Shift) while an enemy is within RUN_ENEMY_RANGE and the
    -- target is not close (config autowalk_run, default on): getting away
    -- was the only way through the woods with low health and no ammo
    -- (2026-11-30). Walking again once they are behind.
    if config.get("autowalk_run") ~= false and dist > 4 and not walk.crouched_at and enemy_near(p) then
        press(VK_SHIFT)
    else
        release(VK_SHIFT)
    end
    if steer > STEER_DEADZONE then
        release(VK_LEFT); press(VK_RIGHT)
    elseif steer < -STEER_DEADZONE then
        release(VK_RIGHT); press(VK_LEFT)
    else
        release(VK_LEFT); release(VK_RIGHT)
    end

    -- Distance update every 10 m.
    local tens = math.floor(dist / 10)
    if walk.tens and tens < walk.tens then speech.say(string.format("%d meters", math.floor(dist + 0.5)), false) end
    walk.tens = tens
end

-- W and Shift as the user presses them on the keyboard (the plugin's
-- physical_key_down; is_key_down also sees the W auto-walk holds itself).
-- 2026-12-01: the user pressed W to take over and auto-walk kept running.
local TAKEOVER_KEYS = { 0x57, 0xA0, 0xA1 }   -- W, left Shift, right Shift

function M.user_took_over()
    if reframework:is_key_down(VK_CTRL) then return true end
    for _, k in ipairs(USER_KEYS) do
        if reframework:is_key_down(k) then return true end
    end
    local n = native()
    if n and n.physical_key_down then
        for _, k in ipairs(TAKEOVER_KEYS) do
            if n.physical_key_down(k) then return true end
        end
    end
    return false
end

local up_since = nil
local UP_NEEDED = 0.25

function M.on_frame()
    local n = native()
    local foreground = n and n.is_foreground and n.is_foreground()
    if walk and (not foreground or menu_reader.menu_active()) then stop(nil) end

    local vk = KEYS[config.get("autowalk_key") or ""]
    if vk then
        local down = reframework:is_key_down(vk)
        local now = clock.now()
        -- Observed 2026-12-19: one physical F8 press started the walk and stopped it
        -- again at once (several times in the same second): the key reads as released
        -- for a frame or two while it is held (key repeat). A new press counts only
        -- after the key has been up for UP_NEEDED seconds.
        if not down then
            up_since = up_since or now
        else
            if not was_down and foreground and (up_since == nil or now - up_since >= UP_NEEDED) then
                if walk then stop("Stopped") else start() end
            end
            up_since = nil
        end
        was_down = down
    end

    if walk then
        if M.user_took_over() then return stop("Stopped") end
        local ok, err = pcall(step)
        if not ok then
            log.warn("autowalk: " .. tostring(err))
            stop("Auto walk failed")
        end
    end
end

return M
