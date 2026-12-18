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
--   * an empty magazine is reloaded (R) and the mod waits for the rounds to
--     come in; only if none come within RELOAD_TIMEOUT is the knife (Space
--     held, Right Shift slashes) used on enemies within reach;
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
local RELOAD_TIMEOUT = 4.0    -- seconds with no round coming in: no spare ammo
local RELOAD_SETTLE = 0.8     -- the count has stopped rising (shell by shell)
local DRY_RETRY = 10          -- seconds before an empty weapon is tried again
local FOREIGN_WINDOW = 1.0    -- damage this recent before a shot makes it uncertain
local was_down = false
local held = {}
local state = { target = nil, last_fire = 0, last_kick = 0, crouched = false, said = nil,
    raised_at = nil, steady_since = nil, reload = nil, dry = nil, hp_watch = nil, foreign = nil }
-- Shot statistics. The game gives no "this shot did this damage" event that
-- the mod knows, so a hit is inferred and only counted when the evidence
-- agrees: the target lost hit points within HIT_WAIT, a round left the weapon,
-- and nothing else was damaging it (the player's own attack, a kick, a grab,
-- damage just before the shot). A loss without that evidence is "uncertain".
-- An outside cause inside the same HIT_WAIT that leaves no such trace cannot
-- be told apart.
local stats = { shots = 0, hits = 0, uncertain = 0 }
local pending = {}   -- { ctx, hp, t, ammo, weapon, fired, dropped, other }
-- An enemy missed MISS_LIMIT times in a row is left alone for SKIP_TIME
-- seconds (2026-12-01: a villager standing still after the village fight
-- took two shots on the head line without a hit; something covered it).
local MISS_LIMIT, SKIP_TIME = 3, 30
local misses, skipped = {}, {}

local function key(vk, down)
    local n = re4access_speech
    if not (n and n.key_event) then return end
    if down and not held[vk] then held[vk] = true n.key_event(vk, true)
    elseif not down and held[vk] then held[vk] = nil n.key_event(vk, false) end
end

-- A press the game can see: down now, up a few frames later (down and up
-- in one frame can be missed).
local taps = {}   -- vk -> frames left
local function tap(vk)
    local n = re4access_speech
    if n and n.key_event and taps[vk] == nil then
        taps[vk] = 4
        n.key_event(vk, true)
    end
end

local function tap_up(vk)
    taps[vk] = nil
    local n = re4access_speech
    if n and n.key_event then pcall(n.key_event, vk, false) end
end

local function update_taps()
    for vk, f in pairs(taps) do
        if f <= 1 then tap_up(vk) else taps[vk] = f - 1 end
    end
end

-- Lets go of the keys held for aiming and the knife (normal play).
local function release_held()
    for vk in pairs(held) do pcall(key, vk, false) end
    state.raised_at, state.steady_since = nil, nil
end

-- Lets go of everything, a press still under way included. The mod sends no
-- mouse buttons here: the shot and the slash are Right Shift.
local function release_all()
    release_held()
    for vk in pairs(taps) do tap_up(vk) end
    state.reload = nil
end

local function mark_pending(why)
    for _, sh in ipairs(pending) do sh.other = sh.other or why end
end

-- The autopilot stops acting: switched off, focus lost, no player, an error,
-- a reload of the scripts.
local function stop()
    release_all()
    local aim = package.loaded["re4access.aim_assist"]
    -- The enemy it gave the aim assist must not keep turning the camera.
    if state.target and aim and aim.queue_size() == 1 and aim.in_queue(state.target) == 1 then
        aim.set_queue({})
    end
    state.target, state.hp_watch, state.foreign, state.dry = nil, nil, nil, nil
    -- Shots whose result can no longer be watched.
    stats.uncertain = stats.uncertain + #pending
    pending = {}
end

M.on_unload = stop

local function hp_of(ctx)
    local ok, v = pcall(function() return ctx:call("get_HitPoint"):call("get_CurrentHitPoint") end)
    if ok and type(v) == "number" then return v end
    return nil
end

local function player_attacks()
    local n = re4access_speech
    -- physical_key_down leaves out the mod's own presses.
    return (n and n.physical_key_down and n.physical_key_down(VK.RSHIFT)) or reframework:is_key_down(0x01)
end

-- Damage on the target while no shot of the mod is in the air.
local function watch_target(t)
    local ctx = state.target
    if ctx == nil then state.hp_watch = nil return end
    local v = hp_of(ctx)
    local w = state.hp_watch
    if #pending == 0 and w and w.ctx == ctx and v and v < w.v then state.foreign = { ctx = ctx, t = t } end
    state.hp_watch = v and { ctx = ctx, v = v } or nil
end

local function check_hits(t)
    watch_target(t)
    local i = 1
    while i <= #pending do
        local s = pending[i]
        local now = hp_of(s.ctx)
        if now ~= nil and s.hp ~= nil and now < s.hp then s.dropped = true end
        local w = require("re4access.weapons").current()
        if w and w.id == s.weapon and w.loaded and s.ammo and w.loaded < s.ammo then s.fired = true end
        if player_attacks() then s.other = s.other or "your own attack" end
        if (s.dropped and s.fired) or t - s.t >= HIT_WAIT then
            local result
            if s.dropped and s.fired and not s.other then
                result = "hit"
                stats.hits = stats.hits + 1
                misses[s.ctx] = nil
            elseif s.dropped or now == nil then
                result = "uncertain (" .. (s.other or (now == nil and "enemy not readable")
                    or "no round seen leaving the weapon") .. ")"
                stats.uncertain = stats.uncertain + 1
            else
                result = "missed, no damage seen"
                misses[s.ctx] = (misses[s.ctx] or 0) + 1
                if misses[s.ctx] >= MISS_LIMIT then
                    misses[s.ctx] = nil
                    skipped[s.ctx] = t + SKIP_TIME
                    speech.say("Shots not hitting, skipping this enemy", false)
                    log.info("combat: target skipped after " .. MISS_LIMIT .. " misses")
                end
            end
            log.info(string.format("combat: shot %s at %.1f m, %.2f m off (%d of %d hit, %d uncertain)",
                result, s.dist or 0, s.off or 0, stats.hits, stats.shots, stats.uncertain))
            table.remove(pending, i)
        else
            i = i + 1
        end
    end
end

function M.stats() return stats.shots, stats.hits, stats.uncertain end
function M.reset_stats()
    stats.shots, stats.hits, stats.uncertain, pending, misses, skipped = 0, 0, 0, {}, {}, {}
end

local function stats_line()
    if stats.shots == 0 then return nil end
    return string.format("%d shots, %d confirmed hits, %d uncertain", stats.shots, stats.hits, stats.uncertain)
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
    if pc == nil then stop() return end   -- loading, cutscene
    local pos = pc:call("get_Position")
    if pos == nil then stop() return end
    local p = { x = pos.x, y = pos.y, z = pos.z }
    local t = clock.now()
    local aim = require("re4access.aim_assist")
    local qte = package.loaded["re4access.qte"]
    if qte and qte.grabbed() then
        mark_pending("a grab")
        release_all()
        return
    end
    -- No keys into a menu (the game's, or one of the mod's lists).
    local menu = package.loaded["re4access.menu_reader"]
    if RE4ACCESS_LIST_OPEN or (menu and menu.menu_active and menu.menu_active()) then
        release_all()
        return
    end

    -- Kick a staggered enemy when the game offers it.
    local icons = RE4ACCESS_ICONS or {}
    if icons.ACTION and t - icons.ACTION < 0.6 and t - state.last_kick > 1.2 then
        state.last_kick = t
        mark_pending("a kick")
        release_all()
        tap(VK.F)
        say_once("Kick")
        return
    end

    local list = in_sight(p)
    if #list == 0 then
        release_held()
        state.reload = nil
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
            release_held()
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
    local r = state.reload
    -- A reload not looked at for a moment (the fight paused) is forgotten.
    if r and t - r.seen > 0.5 then r, state.reload = nil, nil end
    if r then
        r.seen = t
        if w and w.id ~= r.id then
            state.reload = nil   -- another weapon taken in hand
        elseif w and w.loaded and w.loaded > 0 then
            -- Rounds are in; wait until the count stops rising.
            if w.loaded ~= r.count then r.count, r.since = w.loaded, t end
            if t - r.since < RELOAD_SETTLE then return end
            state.reload = nil
        elseif t - r.t < RELOAD_TIMEOUT then
            return
        else
            state.reload = nil
            state.dry = { id = r.id, t = t }
            log.info("combat: no rounds came in, using the knife")
        end
    end
    -- Weapon not known for a moment (after a continue): treat it as a loaded gun.
    local loaded = w and w.loaded or 1
    local melee = w ~= nil and (w.capacity == nil or w.capacity == 0)
    if not melee and loaded == 0 then
        local dry = state.dry
        if dry and dry.id == w.id and t - dry.t < DRY_RETRY then
            melee = true
        else
            release_held()
            state.reload = { id = w.id, t = t, seen = t, count = 0, since = t }
            tap(VK.R)
            return
        end
    elseif w and loaded > 0 then
        state.dry = nil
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
        local early = state.foreign and state.foreign.ctx == nearest.ctx and t - state.foreign.t < FOREIGN_WINDOW
        pending[#pending + 1] = { ctx = nearest.ctx, hp = hp_of(nearest.ctx), t = t, dist = aim.aim_dist, off = off,
            ammo = w and w.loaded, weapon = w and w.id, other = early and "it was already being hurt" or nil }
    end
end

local function on_frame()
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
            if not on then stop() end
            state.said = nil
            speech.say(on and "Combat autopilot on" or "Combat autopilot off", true)
            if on then M.reset_stats() elseif stats_line() then speech.say(stats_line(), false) end
        end
        was_down = down
    end
    if not config.get("combat_autopilot") or not fg then
        stop()
        return
    end
    check_hits(clock.now())
    step()
end

function M.on_frame()
    local ok, err = pcall(on_frame)
    if not ok then
        pcall(stop)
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
        on_change = function(on) if not on then stop() end end })
end)

return M
