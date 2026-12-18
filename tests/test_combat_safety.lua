-- Combat autopilot and god mode: released input, honest hit counting, reload
-- waiting, different weapons.
-- EVERYTHING HERE IS SIMULATED: the game is a mock (tests/mock.lua) that
-- answers what the mod reads. These tests show that the mod's decisions follow
-- its rules; they say nothing about how a real weapon, enemy or reload
-- behaves. That needs the real game (docs/qa/architecture.hu.md, "Még nem
-- igazolt a játékban").
local mock = require("mock")
local S = {}

local VK = { RCTRL = 0xA3, RSHIFT = 0xA1, R = 0x52, SPACE = 0x20 }
local F = function(n) return "<" .. n .. ">k__BackingField" end

-- One enemy at 6 m (or z), a weapon the test changes, the autopilot on.
local function setup(z)
    local w = { id = 1, name = "SG-09 R", loaded = 5, capacity = 10 }
    local hp = { 100 }
    local e = mock.obj({ methods = { get_Position = mock.vec(0, 0, z or 6),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = function() return hp[1] end } }) } })
    local player = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsHolding = true,
        get_IsAiming = false, get_IsCrouch = false } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({ e }), ["getPlayerContextRef()"] = player } })
    package.loaded["re4access.weapons"] = { current = function()
        return { id = w.id, name = w.name, loaded = w.loaded, capacity = w.capacity } end }
    local aim = require("re4access.aim_assist")
    local c = require("re4access.combat")
    require("re4access.config").set("combat_autopilot", true)
    local function frame(t)
        mock.time = t
        aim.aim_error, aim.aim_error_t, aim.aim_blocked, aim.aim_offset, aim.aim_dist = 0.3, t, false, 0.03, 6
        c.on_frame()
    end
    return { c = c, w = w, hp = hp, frame = frame, aim = aim, enemy = e }
end

-- Keys the game still sees as down.
local function down()
    local s = {}
    for _, k in ipairs(mock.native_calls) do
        if k[1] == "key_event" then s[k[2]] = k[3] or nil end
    end
    return s
end

local function presses(vk)
    local n = 0
    for _, k in ipairs(mock.native_calls) do
        if k[1] == "key_event" and k[2] == vk and k[3] then n = n + 1 end
    end
    return n
end

-- Frames until the shot (Right Shift) has just been pressed; returns its time.
local function fire(x, t)
    local before = presses(VK.RSHIFT)
    repeat t = t + 0.1 x.frame(t) until presses(VK.RSHIFT) > before or t > 200
    return t
end

function S.nothing_stays_down(t)
    local stops = {
        disabled = function() require("re4access.config").set("combat_autopilot", false) end,
        focus_lost = function() re4access_speech.is_foreground = function() return false end end,
        no_player = function() mock.singletons["chainsaw.CharacterManager"].methods["getPlayerContextRef()"] = mock.NIL end,
        grabbed = function() package.loaded["re4access.qte"] = { grabbed = function() return true end } end,
        menu = function() RE4ACCESS_LIST_OPEN = true end,
        error = function() package.loaded["re4access.weapons"] = { current = function() error("boom") end } end,
    }
    for name, stop in pairs(stops) do
        mock.reset()
        local x = setup()
        local at = fire(x, 1)
        t.ok(down()[VK.RCTRL] and down()[VK.RSHIFT], name .. ": holding and tapping")
        stop()
        x.frame(at + 0.01)
        t.eq(next(down()), nil, name .. ": everything released")
    end
    mock.reset()
    local x = setup()
    fire(x, 1)
    x.c.on_unload()
    t.eq(next(down()), nil, "unload: everything released")
    t.eq(x.aim.queue_size(), 0, "unload: the camera is left alone")
end

function S.damage_without_a_shot_leaving_is_uncertain(t)
    local x = setup()
    local at = fire(x, 1)
    x.hp[1] = 60
    x.frame(at + 0.7)
    local shots, hits, uncertain = x.c.stats()
    t.eq(shots, 1, "shot")
    t.eq(hits, 0, "not confirmed")
    t.eq(uncertain, 1, "uncertain")
end

function S.your_own_attack_makes_it_uncertain(t)
    local x = setup()
    local at = fire(x, 1)
    mock.physical[VK.RSHIFT] = true
    x.hp[1], x.w.loaded = 60, 4
    x.frame(at + 0.1)
    x.frame(at + 0.7)
    local _, hits, uncertain = x.c.stats()
    t.eq(hits, 0, "not confirmed")
    t.eq(uncertain, 1, "uncertain")
end

function S.damage_just_before_the_shot_makes_it_uncertain(t)
    local x = setup()
    x.frame(1)
    x.frame(1.3)
    x.frame(1.5)
    x.hp[1] = 90   -- something else hurts it
    local at = fire(x, 1.5)
    t.ok(at - 1.5 < 1.0, "fired soon after")
    x.hp[1], x.w.loaded = 60, 4
    x.frame(at + 0.1)
    x.frame(at + 0.7)
    local _, hits, uncertain = x.c.stats()
    t.eq(hits, 0, "not confirmed")
    t.eq(uncertain, 1, "uncertain")
end

function S.no_knife_until_the_reload_is_over(t)
    local x = setup(2)
    x.w.loaded = 0
    for i = 0, 30 do x.frame(1 + i * 0.1) end     -- 3 s of a long reload
    t.eq(presses(VK.R), 1, "one reload")
    t.eq(presses(VK.SPACE), 0, "no knife")
    t.eq(presses(VK.RSHIFT), 0, "no attack")
    x.w.loaded = 1                                 -- shell by shell
    x.frame(4.1)
    x.w.loaded = 2
    x.frame(4.5)
    t.eq(presses(VK.RCTRL), 0, "still loading")
    for i = 0, 10 do x.frame(5 + i * 0.1) end
    t.ok(down()[VK.RCTRL], "weapon raised once the count is steady")
    t.eq(presses(VK.SPACE), 0, "no knife at all")
end

function S.knife_only_when_no_rounds_come_in(t)
    local x = setup(2)
    x.w.loaded = 0
    for i = 0, 39 do x.frame(1 + i * 0.1) end
    t.eq(presses(VK.SPACE), 0, "waiting")
    for i = 40, 60 do x.frame(1 + i * 0.1) end
    t.ok(down()[VK.SPACE], "knife after the wait")
    t.eq(presses(VK.R), 1, "not pressed again at once")
end

local function god(item_spec, hp_fields)
    local hp = mock.obj({ fields = hp_fields or { [F("DefaultHitPoint")] = 1000,
        [F("CurrentHitPoint")] = 500, [F("NoDeath")] = false } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_HitPoint = hp } }) } })
    local item = item_spec and mock.obj(item_spec)
    package.loaded["re4access.weapons"] = { item = function() return item end }
    local g = require("re4access.godmode")
    require("re4access.config").set("god_mode", true)
    return g, hp, item
end

function S.god_mode_uses_the_upgraded_capacity(t)
    local g, _, item = god({ fields = { _CurrentAmmoCount = 3 }, methods = {
        get_CurrentAmmoMax = 15, forceSetAmmoCount = function(self, n) self.fields._CurrentAmmoCount = n end } })
    g.apply()
    t.eq(item.fields._CurrentAmmoCount, 15, "with parts")
end

function S.god_mode_with_things_without_a_magazine(t)
    local g, hp = god({})   -- a knife: no ammo fields, no methods
    g.apply()
    t.eq(hp.fields[F("CurrentHitPoint")], 1000, "health still refilled")
    mock.reset()
    g, hp = god(nil)
    g.apply()
    t.eq(hp.fields[F("CurrentHitPoint")], 1000, "empty hands")
end

function S.god_mode_never_lowers_health_or_ammo(t)
    local g, hp, item = god({ fields = { _CurrentAmmoCount = 20,
        ["<_DefaultWeaponDefine>k__BackingField"] = mock.obj({ fields = { _AmmoMax = 10 } }) } },
        { [F("DefaultHitPoint")] = 1000, [F("CurrentHitPoint")] = 1400, [F("NoDeath")] = false })
    g.apply()
    t.eq(hp.fields[F("CurrentHitPoint")], 1400, "bought health kept")
    hp.fields[F("CurrentHitPoint")] = 300
    g.apply()
    t.eq(hp.fields[F("CurrentHitPoint")], 1400, "refilled to it")
    t.eq(item.fields._CurrentAmmoCount, 20, "ammo not lowered")
end

function S.god_mode_off_gives_back_no_death(t)
    local g, hp = god(nil)
    g.on_frame()
    t.eq(hp.fields[F("NoDeath")], true, "on")
    require("re4access.config").set("god_mode", false)
    g.on_frame()
    t.eq(hp.fields[F("NoDeath")], false, "off, however it was switched")
    mock.reset()
    g, hp = god(nil, { [F("DefaultHitPoint")] = 1000, [F("CurrentHitPoint")] = 1000, [F("NoDeath")] = true })
    g.apply()
    g.on_unload()
    t.eq(hp.fields[F("NoDeath")], true, "the game's own flag is left")
end

function S.god_mode_on_the_title_screen_is_quiet(t)
    local g = god(nil)
    mock.singletons["chainsaw.CharacterManager"].methods["getPlayerContextRef()"] = mock.NIL
    t.ok(pcall(g.apply), "no error")
end

-- ---- more weapons, reloads, hits and interruptions (simulated) ------------

-- Adds a second enemy at z; the first stays the nearest.
local function with_second_enemy(x, z)
    local hp2 = { 100 }
    local e2 = mock.obj({ methods = { get_Position = mock.vec(0, 0, z),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = function() return hp2[1] end } }) } })
    local cm = mock.singletons["chainsaw.CharacterManager"]
    cm.methods.get_EnemyContextList = mock.list({ x.enemy, e2 })
    return hp2
end

function S.a_hit_needs_damage_and_a_round_that_left(t)
    local x = setup()
    local at = fire(x, 1)
    x.hp[1], x.w.loaded = 60, 4
    x.frame(at + 0.1)
    local shots, hits, uncertain = x.c.stats()
    t.eq(shots, 1, "shot")
    t.eq(hits, 1, "confirmed: damage and a round gone")
    t.eq(uncertain, 0, "nothing uncertain")
end

function S.a_miss_is_a_miss_and_three_in_a_row_skip_the_enemy(t)
    local x = setup()
    mock.take_said()
    local seen = 0
    local function run(from, to)
        for i = from, to do
            x.frame(1 + i * 0.1)
            local shots = x.c.stats()
            if shots > seen then seen = shots x.w.loaded = x.w.loaded - 1 end   -- the round left, nothing was hurt
        end
    end
    run(0, 250)
    local shots, hits, uncertain = x.c.stats()
    t.eq(shots, 3, "three shots, then the enemy is left alone for the skip time")
    t.eq(hits, 0, "no hit counted")
    t.eq(uncertain, 0, "and not uncertain: nothing was seen to happen")
    t.ok(mock.take_said():find("Shots not hitting"), "said")
    run(251, 400)
    t.ok((x.c.stats()) > 3, "after the skip time it tries again")
end

function S.damage_on_another_enemy_is_not_a_hit(t)
    local x = setup()
    local hp2 = with_second_enemy(x, 12)
    local at = fire(x, 1)
    x.w.loaded = 4
    hp2[1] = 40                              -- the far one lost health, the target did not
    x.frame(at + 0.7)
    local _, hits, uncertain = x.c.stats()
    t.eq(hits, 0, "not counted")
    t.eq(uncertain, 0, "not even uncertain for the target")
end

function S.a_weapon_without_a_magazine_uses_the_knife_only_up_close(t)
    local x = setup(6)
    x.w.name, x.w.capacity, x.w.loaded = "Combat Knife", nil, nil
    for i = 0, 20 do x.frame(1 + i * 0.1) end
    t.eq(presses(VK.RSHIFT), 0, "no slash at 6 m")
    t.eq(presses(VK.R), 0, "no reload of a knife")
    t.ok(not down()[VK.RCTRL], "not raised")
    mock.singletons["chainsaw.CharacterManager"].methods.get_EnemyContextList = mock.list({ mock.obj({ methods = {
        get_Position = mock.vec(0, 0, 1.5),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = 100 } }) } }) })
    for i = 0, 20 do x.frame(4 + i * 0.1) end
    t.ok(presses(VK.RSHIFT) >= 1, "slash up close")
    t.eq(presses(VK.R), 0, "still no reload")
    t.eq((x.c.stats()), 0, "a slash is not a counted shot")
end

function S.every_gun_type_is_reloaded_by_the_same_rule(t)
    for _, gun in ipairs({ { "SG-09 R", 10 }, { "W-870", 6 }, { "SW M1903", 8 }, { "Killer7", 7 }, { "CQBR", 30 } }) do
        mock.reset()
        local x = setup(6)
        x.w.name, x.w.capacity, x.w.loaded, x.w.id = gun[1], gun[2], 0, #gun[1]
        for i = 0, 10 do x.frame(1 + i * 0.1) end
        t.eq(presses(VK.R), 1, gun[1] .. ": one reload")
        t.eq(presses(VK.RSHIFT), 0, gun[1] .. ": no shot while empty")
        x.w.loaded = gun[2]
        for i = 0, 30 do x.frame(2.5 + i * 0.1) end
        t.eq(presses(VK.R), 1, gun[1] .. ": not reloaded again")
        t.ok(down()[VK.RCTRL], gun[1] .. ": raised after the reload")
    end
end

function S.no_spare_ammo_means_a_knife_then_a_retry_later(t)
    local x = setup(2)
    x.w.loaded = 0
    for i = 0, 70 do x.frame(1 + i * 0.1) end          -- the reload times out
    t.eq(presses(VK.R), 1, "reloaded once")
    t.ok(down()[VK.SPACE], "knife in hand")
    for i = 71, 130 do x.frame(1 + i * 0.1) end         -- still inside the 10 s retry wait
    t.eq(presses(VK.R), 1, "no new reload during the wait")
    for i = 131, 200 do x.frame(1 + i * 0.1) end
    t.eq(presses(VK.R), 2, "tried again after the wait")
end

function S.a_reload_interrupted_by_a_menu_lets_go_and_does_not_knife(t)
    local x = setup(2)
    x.w.loaded = 0
    for i = 0, 10 do x.frame(1 + i * 0.1) end
    t.eq(presses(VK.R), 1, "reloading")
    RE4ACCESS_LIST_OPEN = true
    x.frame(2.2)
    t.eq(next(down()), nil, "nothing held in the menu")
    RE4ACCESS_LIST_OPEN = false
    for i = 0, 20 do x.frame(5 + i * 0.1) end
    t.eq(presses(VK.SPACE), 0, "no knife from a forgotten reload")
end

function S.a_reload_interrupted_by_a_grab_lets_go(t)
    local x = setup(2)
    x.w.loaded = 0
    for i = 0, 10 do x.frame(1 + i * 0.1) end
    package.loaded["re4access.qte"] = { grabbed = function() return true end }
    x.frame(2.2)
    t.eq(next(down()), nil, "nothing held while grabbed")
    t.eq(presses(VK.RSHIFT), 0, "no attack by the autopilot")
end

function S.changing_weapon_during_a_reload_starts_over(t)
    local x = setup(6)
    x.w.loaded = 0
    for i = 0, 10 do x.frame(1 + i * 0.1) end
    x.w.id, x.w.name, x.w.loaded, x.w.capacity = 99, "W-870", 6, 6
    for i = 0, 5 do x.frame(2.2 + i * 0.1) end
    t.eq(presses(VK.R), 1, "the first reload only")
    t.eq(presses(VK.SPACE), 0, "no knife")
    t.ok(down()[VK.RCTRL], "the new weapon is raised")
end

function S.the_enemy_dying_mid_shot_is_not_a_confirmed_miss(t)
    local x = setup()
    local at = fire(x, 1)
    mock.singletons["chainsaw.CharacterManager"].methods.get_EnemyContextList = mock.list({})
    x.hp[1] = nil                            -- a dead enemy's health can no longer be read
    x.w.loaded = 4
    x.frame(at + 0.7)
    local _, hits, uncertain = x.c.stats()
    t.eq(hits, 0, "no hit claimed")
    t.eq(uncertain, 1, "uncertain, the enemy is gone")
end

function S.god_mode_gives_back_what_it_set_when_scripts_reload(t)
    local g, hp = god(nil)
    g.on_frame()
    t.eq(hp.fields[F("NoDeath")], true, "on")
    g.on_unload()
    t.eq(hp.fields[F("NoDeath")], false, "off again after a reload")
end

return S
