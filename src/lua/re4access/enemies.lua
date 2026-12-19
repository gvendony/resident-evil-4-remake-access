-- Enemies: live ones from CharacterManager:get_EnemyContextList(), with
-- position and hit points (get_HitPoint():get_CurrentHitPoint(); 0 = dead).
-- Observed 2026-11-29 in the lodge: the killed villager stays in the list with 0 HP.
--
-- Sound cue (config enemy_cues, default on): every ENEMY_INTERVAL a low tone for
-- each live enemy within CUE_RANGE, panned toward it, louder when closer.
-- "Enemy close" is said once when one comes within WARN_RANGE.
-- 2026-12-01, the user: "the enemy cue lowers the volume of the other
-- sounds". In the village fight a dozen loud tones started together; their
-- sum went past full scale and the Windows output limiter turned the whole
-- mix down, game and screen reader included. Now only the MAX_CUES nearest
-- enemies sound, one after another (CUE_GAP apart), quieter, and their
-- level is config enemy_cue_volume (0..1, default 0.5).
local MAX_CUES, CUE_GAP = 3, 0.15
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local sound = require("re4access.sound")
local M = {}

local CUE_RANGE, WARN_RANGE, ENEMY_INTERVAL = 15, 5, 1.0
local next_cue = 0
local warned = {}

local function cm() return sdk.get_managed_singleton("chainsaw.CharacterManager") end

local function hp_of(ctx)
    local ok, v = pcall(function() return ctx:call("get_HitPoint"):call("get_CurrentHitPoint") end)
    if ok and type(v) == "number" then return v end
    return nil
end

-- { { ctx, pos = {x,y,z}, hp } } of live enemies.
function M.live()
    local out = {}
    local ok, list = pcall(function() return cm():call("get_EnemyContextList") end)
    if not ok or list == nil then return out end
    local n = list:call("get_Count") or 0
    for i = 0, n - 1 do
        local ctx = list:call("get_Item", i)
        local hp = ctx and hp_of(ctx)
        if ctx and (hp == nil or hp > 0) then
            local okp, p = pcall(ctx.call, ctx, "get_Position")
            if okp and p then out[#out + 1] = { ctx = ctx, pos = { x = p.x, y = p.y, z = p.z }, hp = hp } end
        end
    end
    return out
end

-- true when ctx is in the enemy list (for labelling characters).
function M.is_enemy(ctx)
    local ok, list = pcall(function() return cm():call("get_EnemyContextList") end)
    if not ok or list == nil then return false end
    for i = 0, (list:call("get_Count") or 0) - 1 do
        if list:call("get_Item", i) == ctx then return true end
    end
    return false
end

-- Line of sight (observed 2026-11-30: the target list offered an enemy on
-- the other side of the lodge's stone wall, and three shots hit the wall).
-- Every LOS_INTERVAL an async ray (radar.start_ray, bullet layer) goes from
-- the player's chest to 1 m short of each enemy within LOS_RANGE; a hit
-- before that means a wall in between. M.visible(ctx): true, false or nil (not known).
local LOS_RANGE, LOS_INTERVAL = 30, 0.3
local los = {}          -- tostring(ctx) -> true / false
local los_rays = nil    -- { { key, result, len } }
local los_next = 0

function M.visible(ctx)
    return los[tostring(ctx)]
end

local function update_los(pl)
    local radar = require("re4access.radar")
    if los_rays then
        for _, r in ipairs(los_rays) do
            if r.result:call("get_Finished") ~= true then return end
        end
        for _, r in ipairs(los_rays) do
            local d = radar.hit_distance(r.result)
            -- A hit in the last metre before the enemy (its own fence, a bush
            -- beside it) does not hide it.
            los[r.key] = (d == nil) or d >= r.len - 1.0
            pcall(r.result.release, r.result)
        end
        los_rays = nil
    end
    local t = clock.now()
    if t < los_next then return end
    los_next = t + LOS_INTERVAL
    -- Synchronous test (2026-12-19): a ray from head height to the enemy's head.
    -- Blocked when the first thing it hits is solid and not the enemy. The old test stopped 2.5 m short of the enemy, so a wall or door
    -- within that distance of it was never seen: upstairs in the lodge the
    -- autopilot shot 20 times at an enemy behind a wall. Falls back to the asynchronous rays below without physics.
    local okp = pcall(function()
        local radar = require("re4access.radar")
        for _, e in ipairs(M.live()) do
            local dx, dy, dz = e.pos.x - pl.x, e.pos.y - pl.y, e.pos.z - pl.z
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d <= LOS_RANGE and d > 1.5 then
                local from = Vector3f.new(pl.x, pl.y + 1.6, pl.z)
                local hd, name = radar.probe_ray(from, Vector3f.new(e.pos.x, e.pos.y + 1.6, e.pos.z))
                -- Anything solid before the enemy blocks the shot, props included:
                -- 2026-12-19 a fallen tree trunk ("OptimizedPropsRoot") 1.5 m ahead
                -- took every bullet while the autopilot kept firing. Characters
                -- (names "ch<digit>...") and the last half metre do not count
                -- (the enemy's own collider).
                local wall = hd ~= nil and hd < d - 0.5 and not (type(name) == "string" and name:find("^ch%d") ~= nil)
                los[tostring(e.ctx)] = not wall
            elseif d <= 1.5 then
                los[tostring(e.ctx)] = true
            else
                los[tostring(e.ctx)] = nil   -- too far to know
            end
        end
    end)
    if okp then return end
    local rays = {}
    for _, e in ipairs(M.live()) do
        local dx, dy, dz = e.pos.x - pl.x, e.pos.y - pl.y, e.pos.z - pl.z
        local d = math.sqrt(dx * dx + dy * dy + dz * dz)
        if d <= LOS_RANGE and d > 1.5 then
            -- Head height to head height (grass and low bushes counted as
            -- walls at chest height, 2026-11-30: enemies in the open were
            -- "behind a wall" until 1.5 m away), stopping 1.5 m short.
            local f = (d - 1.5) / d
            local from = Vector3f.new(pl.x, pl.y + 1.6, pl.z)
            local to = Vector3f.new(pl.x + dx * f, pl.y + 1.6 + dy * f, pl.z + dz * f)
            local okr, res = pcall(radar.start_ray, from, to)
            if okr and res then rays[#rays + 1] = { key = tostring(e.ctx), result = res, len = d - 1.5 } end
        elseif d <= 1.5 then
            los[tostring(e.ctx)] = true
        end
    end
    los_rays = #rays > 0 and rays or nil
end

function M.is_dead(ctx)
    local hp = hp_of(ctx)
    return hp ~= nil and hp <= 0
end

local function view_yaw()
    local a = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
    local s = config.get("camera_axis_sign") or -1
    return math.deg(math.atan(a.x * s, a.z * s))
end

local function wrap(a)
    while a > 180 do a = a - 360 end
    while a < -180 do a = a + 360 end
    return a
end

-- Hit cues (config hit_cues, default on; asked for by a playtester
-- 2026-12-01: "no hit indicator, an optional sound that tells whether I hit"):
-- a short click, panned toward the enemy, when its hit points drop, and a
-- low tone with "Enemy down" when they reach 0.
local HIT_INTERVAL = 0.05
local next_hit_check = 0
local hp_seen = {}

function M.check_hits(pl, vy)
    local ok, list = pcall(function() return cm():call("get_EnemyContextList") end)
    if not ok or list == nil then return end
    local now_seen = {}
    for i = 0, (list:call("get_Count") or 0) - 1 do
        local ctx = list:call("get_Item", i)
        local hp = ctx and hp_of(ctx)
        if hp then
            local key = tostring(ctx)
            now_seen[key] = hp
            local before = hp_seen[key]
            if before and hp < before then
                local pan = 0
                local okp, p = pcall(ctx.call, ctx, "get_Position")
                if okp and p and pl and vy then
                    local a = wrap(vy - math.deg(math.atan(p.x - pl.x, p.z - pl.z)))
                    pan = math.max(-1, math.min(1, a / 90))
                end
                if hp <= 0 then
                    sound.play("kill", { pan = pan, volume = 0.7 })
                    speech.say("Enemy down", false)
                    log.info("enemy down")
                else
                    sound.play("hit", { pan = pan, volume = 0.6 })
                end
            end
        end
    end
    hp_seen = now_seen
end

-- Tones for the enemies in near ({ d, dx, dz }): the MAX_CUES nearest, one
-- after another. Returns { delay, opts } in playing order.
function M.cue_plan(near, vy, level)
    table.sort(near, function(a, b) return a.d < b.d end)
    local out = {}
    for i = 1, math.min(MAX_CUES, #near) do
        local c = near[i]
        local a = wrap(vy - math.deg(math.atan(c.dx, c.dz)))
        local pan = math.max(-1, math.min(1, a / 90))
        -- Behind: a lower pitch, so front and back can be told apart.
        local freq = math.abs(a) > 90 and 140 or 200
        out[#out + 1] = { delay = (i - 1) * CUE_GAP,
            opts = { pan = pan, volume = level * (0.35 + 0.65 * (1 - c.d / CUE_RANGE)), freq = freq } }
    end
    return out
end

function M.on_frame()
    if config.get("hit_cues") ~= false and clock.now() >= next_hit_check then
        next_hit_check = clock.now() + HIT_INTERVAL
        pcall(function()
            local pl = cm():call("getPlayerContextRef()"):call("get_Position")
            local okv, vy = pcall(view_yaw)
            M.check_hits(pl and { x = pl.x, y = pl.y, z = pl.z }, okv and vy or nil)
        end)
    end
    pcall(function()
        local pl = cm():call("getPlayerContextRef()"):call("get_Position")
        if pl then update_los(pl) end
    end)
    if config.get("enemy_cues") == false then return end
    local t = clock.now()
    if t < next_cue then return end
    next_cue = t + ENEMY_INTERVAL
    local n = re4access_speech
    if not (n and n.is_foreground and n.is_foreground()) then return end
    local okp, pl = pcall(function() return cm():call("getPlayerContextRef()"):call("get_Position") end)
    if not okp or pl == nil then return end
    local okv, vy = pcall(view_yaw)
    if not okv then return end
    local near = {}
    for _, e in ipairs(M.live()) do
        local dx, dz = e.pos.x - pl.x, e.pos.z - pl.z
        local d = math.sqrt(dx * dx + dz * dz)
        if d <= CUE_RANGE and math.abs(e.pos.y - pl.y) < 3 then
            near[#near + 1] = { e = e, d = d, dx = dx, dz = dz }
        end
    end
    for _, cue in ipairs(M.cue_plan(near, vy, config.get("enemy_cue_volume") or 0.5)) do
        if cue.delay == 0 then sound.play("enemy", cue.opts)
        else sound.after(cue.delay, function() sound.play("enemy", cue.opts) end) end
    end
    for _, c in ipairs(near) do
        local e, d = c.e, c.d
        do
            local key = tostring(e.ctx)
            if d <= WARN_RANGE and not warned[key] then
                warned[key] = true
                speech.say("Enemy close", false)
                log.info(string.format("enemy close at %.1f m", d))
            elseif d > WARN_RANGE + 3 then
                warned[key] = nil
            end
        end
    end
end

return M
