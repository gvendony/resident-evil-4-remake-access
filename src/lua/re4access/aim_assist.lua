-- Head aim assist (rule-changing: off by default; config aim_assist_head,
-- toggle key config aim_assist_key, default J).
-- While the player aims (PlayerBaseContext.get_IsHolding: weapon raised), the camera is turned
-- toward the head joint ("Head") of the live enemy closest to the view centre,
-- and follows it. The camera is moved with relative mouse movement in a
-- closed loop (each frame: measure the angle left, move a part of it), so the
-- mouse sensitivity does not matter; the direction of each mouse axis is
-- learned from the first moves. A tick sounds when the crosshair is on the head.
-- Observed 2026-11-29 (recorded fight): every enemy body has a "Head" joint;
-- the camera looks along -AxisZ.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local sound = require("re4access.sound")
local enemies = require("re4access.enemies")
local M = {}

local KEYS = { J = 0x4A, K = 0x4B, L = 0x4C }
local ARROWS = { 0x25, 0x26, 0x27, 0x28 }
local MAX_ANGLE = 45      -- degrees from the view centre to pick a target
local MAX_DIST = 30
local ON_TARGET = 1.2     -- degrees
local was_down = false
local was_aiming = false
local target = nil        -- enemy context
local sign = { x = 1, y = 1 }

local gain = 6            -- mouse units per degree, adapted
local last_tick = 0
local manual_until = 0
-- Target queue chosen in the enemy list (target_list.lua, Y): enemy
-- contexts aimed at one after the other, each until it dies. While the queue
-- has entries the assist works whatever aim_assist_head says: the player
-- asked for it. Without aiming the camera turns to the target once; while
-- aiming it follows the head.
local queue = {}
local facing = false      -- the camera has been turned to queue[1] (not aiming)
local next_check = 0

local function wrap(a)
    while a > 180 do a = a - 360 end
    while a < -180 do a = a + 360 end
    return a
end

local function cam()
    local tr = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform")
    local p, z = tr:call("get_Position"), tr:call("get_AxisZ")
    local s = config.get("camera_axis_sign") or -1
    return p, { x = z.x * s, y = z.y * s, z = z.z * s }
end

local function angles(d)
    local len = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
    return math.deg(math.atan(d.x, d.z)), math.deg(math.asin(d.y / len))
end

-- ctx: an enemy context, or a point target { name, pos_fn, alive_fn }
-- (box_aim.lua: wooden boxes).
-- A point target is a plain table with pos_fn; enemy contexts are game objects.
local function is_point(ctx) return type(ctx) == "table" and rawget(ctx, "pos_fn") ~= nil end

local function head(ctx)
    if is_point(ctx) then
        local okp, p = pcall(ctx.pos_fn)
        return okp and p or nil
    end
    local ok, p = pcall(function()
        local tr = ctx:call("get_BodyGameObject"):call("get_Transform")
        return tr:call("getJointByName", "Head"):call("get_Position")
    end)
    if ok and p then return p end
    return nil
end

-- Yaw and pitch errors (degrees) from the view to the point; positive yaw = target to the right.
local function errors(cp, fwd, hp)
    local fy, fp = angles(fwd)
    local ty, tp = angles({ x = hp.x - cp.x, y = hp.y - cp.y, z = hp.z - cp.z })
    return wrap(fy - ty), tp - fp
end

-- The enemy closest to the view centre within MAX_ANGLE; if there is none,
-- the nearest one in sight within NEAR_DIST wherever it is (a blind player
-- cannot point the camera first: observed 2026-11-30, an attacker at 1 m
-- beside the player was never picked). Enemies behind a wall are skipped.
local NEAR_DIST = 12

local function pick(cp, fwd)
    local best, best_a = nil, nil
    local near, near_d = nil, nil
    for _, e in ipairs(enemies.live()) do
        local hp = head(e.ctx)
        if hp and enemies.visible(e.ctx) ~= false then
            local d = math.sqrt((hp.x - cp.x) ^ 2 + (hp.z - cp.z) ^ 2)
            local ey, ep = errors(cp, fwd, hp)
            local a = math.sqrt(ey * ey + ep * ep)
            if d <= MAX_DIST and a <= MAX_ANGLE and (best_a == nil or a < best_a) then best, best_a = e, a end
            if d <= NEAR_DIST and (near_d == nil or d < near_d) then near, near_d = e, d end
        end
    end
    return best or near
end

-- The weapon is raised: get_IsHolding (observed 2026-12-01: true while
-- Right Ctrl is held, with get_IsShootEnable). get_IsAiming is only true
-- for a moment while moving with the weapon raised, so the assist, which
-- used it, never saw an aim.
local function is_aiming()
    local ok, v = pcall(function()
        local pc = sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()")
        return pc:call("get_IsHolding") == true or pc:call("get_IsAiming") == true
    end)
    return ok and v == true
end
M.is_aiming = is_aiming

-- hunt: the first enemy is also the target of the navigation key (N), to be sneaked
-- up on. The camera then stays the player's (and N's) until the weapon is raised;
-- turning to the enemy by itself fought N, 2026-12-02: the view swung straight at
-- an enemy behind a wall while N led around it.
local hunt = false

function M.set_queue(list, hunting)
    queue = {}
    for _, ctx in ipairs(list or {}) do queue[#queue + 1] = ctx end
    facing, target = false, nil
    hunt = hunting == true
end

function M.queue_size() return #queue end

function M.in_queue(ctx)
    for i, c in ipairs(queue) do if c == ctx then return i end end
    return nil
end

-- Drop dead or vanished enemies from the front of the queue and say so.
local kind_done = nil   -- name of a point target just finished ("Box")

local function prune(t)
    if #queue == 0 or t < next_check then return end
    next_check = t + 0.25
    local dropped = false
    kind_done = nil
    while #queue > 0 do
        local ctx = queue[1]
        if is_point(ctx) then
            local oka, alive = pcall(ctx.alive_fn)
            if oka and alive then break end
            kind_done = ctx.name or "Target"
        elseif enemies.is_enemy(ctx) and not enemies.is_dead(ctx) then break end
        table.remove(queue, 1)
        dropped = true
    end
    if not dropped then return end
    facing, target = false, nil
    local what = kind_done and (kind_done .. " broken") or "Target down"
    if #queue == 0 then
        speech.say(what .. (kind_done and "" or ". All targets down"), true)
        log.info("aim queue: all down")
    else
        speech.say(string.format("%s. Next target, %d left", what, #queue), true)
        log.info("aim queue: next, " .. #queue .. " left")
    end
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    local vk = KEYS[config.get("aim_assist_key") or "J"]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg then
            local on = not config.get("aim_assist_head")
            config.set("aim_assist_head", on)
            speech.say(on and "Head aim assist on" or "Head aim assist off", true)
        end
        was_down = down
    end
    local t = clock.now()
    prune(t)
    local queued = #queue > 0
    if not (queued or config.get("aim_assist_head")) or not fg or n.mouse_move == nil then
        was_aiming, target = false, nil
        return
    end
    local aiming = is_aiming()
    -- A box target: holding the knife (MeleeHold, Space) counts as aiming,
    -- so the view stays on the box for the slash.
    if not aiming and queued and is_point(queue[1]) and reframework:is_key_down(0x20) then aiming = true end
    if not aiming and not (queued and not facing and not hunt) then
        was_aiming = false
        if not queued then target = nil end
        return
    end
    -- The player turns the camera by hand: leave it to them for a moment.
    for _, a in ipairs(ARROWS) do
        if reframework:is_key_down(a) then manual_until = t + 0.6 end
    end
    if t < manual_until then return end
    local ok, cp, fwd = pcall(cam)
    if not ok then return end
    if queued then
        if target == nil or target.ctx ~= queue[1] then target = { ctx = queue[1] } end
    elseif not was_aiming or target == nil or enemies.is_dead(target.ctx) then
        target = pick(cp, fwd)
        if target and not was_aiming then
            local d = math.sqrt((target.pos.x - cp.x) ^ 2 + (target.pos.z - cp.z) ^ 2)
            log.info(string.format("aim assist: target at %.1f m", d))
        end
    end
    was_aiming = aiming
    if target == nil then return end
    local hp = head(target.ctx)
    if hp == nil then target = nil return end
    local ey, ep = errors(cp, fwd, hp)
    -- Mouse directions are fixed: +x turns right (as camera.lua's snap
    -- turns), -y looks up. Learning them from the error (earlier versions)
    -- flipped the sign many times a second on a moving enemy (2026-11-30)
    -- and the aim never settled.
    -- An enemy behind a wall: say so once instead of the on-target tick.
    local blocked = target.ctx and not is_point(target.ctx) and enemies.visible(target.ctx) == false
    if blocked and aiming and target.wall_said ~= true then
        target.wall_said = true
        speech.say("Target behind a wall, do not shoot", true)
    elseif not blocked then
        target.wall_said = nil
    end
    -- How far off the aim is now, and the target, for other modules.
    -- aim_offset: how far (metres) the line of sight passes from the head at
    -- its distance; a better measure than the angle (2.5 degrees is a head
    -- width at 5 m but more than two at 10 m).
    M.aim_error, M.aim_error_t, M.aim_blocked = math.sqrt(ey * ey + ep * ep), t, blocked
    local hd = math.sqrt((hp.x - cp.x) ^ 2 + (hp.y - cp.y) ^ 2 + (hp.z - cp.z) ^ 2)
    M.aim_dist, M.aim_offset = hd, hd * math.tan(math.rad(M.aim_error))
    if math.abs(ey) <= ON_TARGET and math.abs(ep) <= ON_TARGET then
        if blocked then return end
        if not aiming then
            facing = true
            speech.say("Facing target. Aim to shoot", false)
            return
        end
        if t - last_tick > 0.4 then
            if t - last_tick > 3 then
                log.info(string.format("aim assist: on target (%s) yaw %.2f pitch %.2f, %.1f m, camera (%.2f, %.2f, %.2f) point (%.2f, %.2f, %.2f)",
                    is_point(target.ctx) and "point" or "enemy", ey, ep, M.aim_dist or 0, cp.x, cp.y, cp.z, hp.x, hp.y, hp.z))
            end
            last_tick = t
            sound.play("on_target", { volume = 0.5 })
        end
        return
    end
    local dx = math.max(-160, math.min(160, ey * gain * 0.5)) * sign.x
    local dy = math.max(-80, math.min(80, ep * gain * 0.5)) * sign.y
    dx = dx > 0 and math.ceil(dx) or math.floor(dx)
    dy = dy > 0 and math.ceil(dy) or math.floor(dy)
    n.mouse_move(dx, -dy)
end

return M
