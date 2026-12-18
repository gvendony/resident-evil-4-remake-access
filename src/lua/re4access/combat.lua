-- Combat autopilot (rule-changing assist, off by default; toggle key config
-- combat_key, unbound by default; switched in the settings menu). Asked for 2026-11-30 after the woods fight before
-- the village could not be won with spoken cues alone. While on:
--   * the nearest enemy in sight within ENGAGE_RANGE is the target (enemies
--     behind walls are ignored);
--   * with several enemies about, the player crouches and waits for them to
--     come one at a time (engages only within WAIT_RANGE), as the user asked:
--     "take them one by one, sneaking, crouched, if possible";
--   * the weapon is readied (Right Ctrl held), the aim assist turns to the
--     head and a shot (Right Shift) goes off when the aim is on it;
--   * an empty magazine is reloaded (R); with no ammo at all, the knife
--     (Space held, Right Shift slashes) is used on enemies within reach;
--   * the game's action prompt (ACTION icon: kick a staggered enemy) is
--     answered with F.
-- Grabs are handled by qte.lua. Movement keys from the player stop nothing:
-- the player can walk away while the autopilot aims.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local enemies = require("re4access.enemies")
local M = {}

local KEYS = { B = 0x42 }
local VK = { RCTRL = 0xA3, RSHIFT = 0xA1, R = 0x52, F = 0x46, SPACE = 0x20, E = 0x45 }
local ENGAGE_RANGE, WAIT_RANGE, KNIFE_RANGE = 15, 8, 2.2
-- Firing (2026-12-01, the user asked how accurate the aim is): a shot goes
-- off only when the line of sight passes within FIRE_OFFSET metres of the
-- head (about half a head), has stayed there for SETTLE seconds (a steady
-- aim, not a sweep across the head), and the weapon has been raised for
-- FOCUS seconds (the reticle narrows while the aim is held still).
local FIRE_OFFSET = 0.10
local SETTLE = 0.25
local FOCUS = 0.6
local FIRE_GAP = 0.75         -- seconds between shots (handgun)
local HIT_WAIT = 0.6          -- seconds after a shot to look for a hit
local was_down = false
local held = {}
local state = { target = nil, last_fire = 0, last_reload = 0, last_kick = 0, crouched = false, said = nil,
    raised_at = nil, steady_since = nil }
-- Shot statistics: a shot is a hit when the target's hit points drop (or it
-- dies) within HIT_WAIT seconds.
local stats = { shots = 0, hits = 0 }
local pending = {}   -- { ctx, hp, t }
-- An enemy missed MISS_LIMIT times in a row is left alone for SKIP_TIME
-- seconds (2026-12-01: a villager standing still after the village fight
-- took two shots on the head line without a hit; something covered it).
local MISS_LIMIT, SKIP_TIME = 3, 30
local misses, skipped = {}, {}

local function key(vk, down)
    local n = re4access_speech
    if not (n and n.key_event) then return end
    if down and not held[vk] then n.key_event(vk, true) held[vk] = true
    elseif not down and held[vk] then n.key_event(vk, false) held[vk] = nil end
end

-- A press the game can see: down now, up a few frames later (down and up
-- in one frame can be missed).
local taps = {}   -- vk -> frames left
local function tap(vk)
    local n = re4access_speech
    if n and n.key_event and taps[vk] == nil then
        n.key_event(vk, true)
        taps[vk] = 4
    end
end

local function update_taps()
    local n = re4access_speech
    for vk, f in pairs(taps) do
        if f <= 1 then
            if n and n.key_event then n.key_event(vk, false) end
            taps[vk] = nil
        else
            taps[vk] = f - 1
        end
    end
end

local function release_all()
    for vk in pairs(held) do key(vk, false) end
    state.raised_at, state.steady_since = nil, nil
end

local function hp_of(ctx)
    local ok, v = pcall(function() return ctx:call("get_HitPoint"):call("get_CurrentHitPoint") end)
    if ok and type(v) == "number" then return v end
    return nil
end

local function check_hits(t)
    local i = 1
    while i <= #pending do
        local s = pending[i]
        local now = hp_of(s.ctx)
        local hit = now ~= nil and s.hp ~= nil and now < s.hp
        if hit or t - s.t >= HIT_WAIT then
            if hit then
                stats.hits = stats.hits + 1
                misses[s.ctx] = nil
            else
                misses[s.ctx] = (misses[s.ctx] or 0) + 1
                if misses[s.ctx] >= MISS_LIMIT then
                    misses[s.ctx] = nil
                    skipped[s.ctx] = t + SKIP_TIME
                    speech.say("Shots not hitting, skipping this enemy", false)
                    log.info("combat: target skipped after " .. MISS_LIMIT .. " misses")
                end
            end
            log.info(string.format("combat: shot %s at %.1f m, %.2f m off (%d of %d hit)",
                hit and "hit" or "missed", s.dist or 0, s.off or 0, stats.hits, stats.shots))
            table.remove(pending, i)
        else
            i = i + 1
        end
    end
end

function M.stats() return stats.shots, stats.hits end
function M.reset_stats() stats.shots, stats.hits, pending, misses, skipped = 0, 0, {}, {}, {} end

local function stats_line()
    if stats.shots == 0 then return nil end
    return string.format("%d shots, %d hits, %d percent", stats.shots, stats.hits,
        math.floor(stats.hits * 100 / stats.shots + 0.5))
end

local function player()
    return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()")
end

-- Enemies in sight within ENGAGE_RANGE, nearest first: { ctx, d }.
local function in_sight(p)
    local out = {}
    for _, e in ipairs(enemies.live()) do
        local dx, dz = e.pos.x - p.x, e.pos.z - p.z
        local d = math.sqrt(dx * dx + dz * dz)
        local skip = skipped[e.ctx] and clock.now() < skipped[e.ctx]
        if d <= ENGAGE_RANGE and math.abs(e.pos.y - p.y) < 3 and enemies.visible(e.ctx) ~= false and not skip then
            out[#out + 1] = { ctx = e.ctx, d = d }
        end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    return out
end

local function say_once(msg)
    if state.said ~= msg then
        state.said = msg
        speech.say(msg, false)
    end
end

local function step()
    local pc = player()
    if pc == nil then release_all() return end   -- loading, cutscene
    local pos = pc:call("get_Position")
    if pos == nil then release_all() return end
    local p = { x = pos.x, y = pos.y, z = pos.z }
    local t = clock.now()
    local aim = require("re4access.aim_assist")
    local qte = package.loaded["re4access.qte"]
    if qte and qte.grabbed() then release_all() return end

    -- Kick a staggered enemy when the game offers it.
    local icons = RE4ACCESS_ICONS or {}
    if icons.ACTION and t - icons.ACTION < 0.6 and t - state.last_kick > 1.2 then
        state.last_kick = t
        release_all()
        tap(VK.F)
        say_once("Kick")
        return
    end

    local list = in_sight(p)
    if #list == 0 then
        release_all()
        state.target = nil
        if state.crouched then
            state.crouched = false
            if pc:call("get_IsCrouch") then tap(VK.E) end
        end
        if state.said ~= nil and state.said ~= "Clear" and #pending == 0 then
            local sl = stats_line()
            say_once("Clear")
            if sl then speech.say(sl, false) end
        end
        return
    end
    local nearest = list[1]
    -- Several enemies: crouch and let the nearest come within WAIT_RANGE.
    if #list >= 2 and nearest.d > WAIT_RANGE then
        if not state.crouched and not pc:call("get_IsCrouch") then
            release_all()
            tap(VK.E)
            state.crouched = true
            say_once(string.format("%d enemies, crouching, waiting for them one by one", #list))
        end
        key(VK.RCTRL, false)
        return
    end
    if state.target ~= nearest.ctx then
        state.target = nearest.ctx
        aim.set_queue({ nearest.ctx })
        say_once(string.format("Engaging enemy, %d meters", math.floor(nearest.d + 0.5)))
    end

    local w = require("re4access.weapons").current()
    -- Weapon not known for a moment (after a continue): treat it as a loaded gun.
    local loaded = w and w.loaded or 1
    local melee = w ~= nil and (w.capacity == nil or w.capacity == 0)
    if not melee and loaded == 0 then
        -- Empty: reload once; if nothing comes in, use the knife.
        if t - state.last_reload > 2.5 then
            state.last_reload = t
            key(VK.RCTRL, false)
            tap(VK.R)
            return
        end
        if t - state.last_reload < 1.5 then return end
        melee = true
    end
    if melee then
        key(VK.RCTRL, false)
        if nearest.d <= KNIFE_RANGE then
            key(VK.SPACE, true)
            if t - state.last_fire > 0.6 then
                state.last_fire = t
                tap(VK.RSHIFT)
                say_once("Knife")
            end
        else
            key(VK.SPACE, false)
        end
        return
    end
    key(VK.SPACE, false)
    key(VK.RCTRL, true)
    if state.raised_at == nil then state.raised_at = t end
    -- Fire on a steady aim within FIRE_OFFSET of the head, fresh this frame.
    local off = aim.aim_offset
    -- Only with the weapon raised: Right Shift without it slashes.
    local fresh = aim.aim_error_t and t - aim.aim_error_t < 0.2 and not aim.aim_blocked
        and (aim.is_aiming == nil or aim.is_aiming())
    if fresh and off and off <= FIRE_OFFSET then
        if state.steady_since == nil then state.steady_since = t end
    else
        state.steady_since = nil
    end
    if state.steady_since and t - state.steady_since >= SETTLE and t - state.raised_at >= FOCUS
        and t - state.last_fire > FIRE_GAP then
        state.last_fire = t
        tap(VK.RSHIFT)
        stats.shots = stats.shots + 1
        pending[#pending + 1] = { ctx = nearest.ctx, hp = hp_of(nearest.ctx), t = t, dist = aim.aim_dist, off = off }
    end
end

function M.on_frame()
    update_taps()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    local k = config.get("combat_key")
    if k == nil then k = "" end
    local vk = KEYS[k]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg then
            local on = not config.get("combat_autopilot")
            config.set("combat_autopilot", on)
            if not on then release_all() end
            state.said = nil
            speech.say(on and "Combat autopilot on" or "Combat autopilot off", true)
            if on then M.reset_stats() elseif stats_line() then speech.say(stats_line(), false) end
        end
        was_down = down
    end
    if not config.get("combat_autopilot") or not fg then
        if next(held) then release_all() end
        return
    end
    pcall(check_hits, clock.now())
    local ok, err = pcall(step)
    if not ok then
        release_all()
        -- Each different error once: a failing frame repeats it 60 times a second.
        if tostring(err) ~= state.last_error then
            state.last_error = tostring(err)
            log.warn("combat: " .. tostring(err))
        end
    end
end

-- Its entry in the settings menu.
pcall(function()
    require("re4access.settings_menu").register({
        category = "Fighting", key = "combat_autopilot", name = "Combat autopilot", kind = "bool", default = false,
        desc = "Changes the game's rules: the mod fights for you. It aims, shoots, reloads and uses the knife by itself.",
        on_change = function(on) if not on then release_all() end end })
end)

return M
