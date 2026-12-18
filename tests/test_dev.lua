-- Tests of the combat autopilot and god mode.
local mock = require("mock")
local S = {}

function S.combat_autopilot_aims_and_fires(t)
    local hp = { 100 }
    local e = mock.obj({ methods = { get_Position = mock.vec(0, 0, 6),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = function() return hp[1] end } }) } })
    local player = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsHolding = true, get_IsAiming = false, get_IsCrouch = false } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({ e }), ["getPlayerContextRef()"] = player } })
    local ammo = 5
    package.loaded["re4access.weapons"] = { current = function() return { id = 1, name = "SG-09 R", loaded = ammo, capacity = 10 } end }
    local aim = require("re4access.aim_assist")
    local c = require("re4access.combat")
    require("re4access.config").set("combat_autopilot", true)
    mock.time = 1
    c.on_frame()
    t.eq(aim.in_queue(e), 1, "nearest enemy targeted")
    t.contains(mock.take_said(), "Engaging enemy, 6 meters", "announced")
    local function pressed(vk)
        for _, k in ipairs(mock.native_calls) do if k[1] == "key_event" and k[2] == vk and k[3] then return true end end
        return false
    end
    t.ok(pressed(0xA3), "weapon readied (Right Ctrl)")
    -- 1 degree at 6 m is 10.5 cm: not close enough for a shot.
    aim.aim_error, aim.aim_error_t, aim.aim_blocked, aim.aim_offset, aim.aim_dist = 1.0, 2, false, 0.105, 6
    mock.time = 2
    c.on_frame()
    t.ok(not pressed(0xA1), "no shot 10 cm off the head")
    -- On the head, but just now: wait until the aim has been steady.
    aim.aim_offset, aim.aim_error_t = 0.05, 2.1
    mock.time = 2.1
    c.on_frame()
    t.ok(not pressed(0xA1), "no shot before the aim settles")
    aim.aim_error_t = 2.4
    mock.time = 2.4
    c.on_frame()
    t.ok(pressed(0xA1), "fired on a steady aim (Right Shift)")
    t.eq(select(1, c.stats()), 1, "shot counted")
    hp[1], ammo = 60, 4
    mock.time = 2.5
    c.on_frame()
    t.eq(select(2, c.stats()), 1, "hit counted from the hit point drop")
    require("re4access.config").set("combat_autopilot", false)
end

function S.god_mode_refills_health_and_ammo(t)
    local F = function(n) return "<" .. n .. ">k__BackingField" end
    local hp = mock.obj({ fields = { [F("DefaultHitPoint")] = 1000, [F("CurrentHitPoint")] = 120, [F("NoDeath")] = false } })
    local player = mock.obj({ methods = { get_HitPoint = hp } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = { ["getPlayerContextRef()"] = player } })
    local item = mock.obj({ fields = { _CurrentAmmoCount = 2,
        ["<_DefaultWeaponDefine>k__BackingField"] = mock.obj({ fields = { _AmmoMax = 10 } }) } })
    package.loaded["re4access.weapons"] = { item = function() return item end }
    package.loaded["re4access.godmode"] = nil
    local g = require("re4access.godmode")
    local config = require("re4access.config")
    mock.time = 10
    g.on_frame()
    t.eq(hp.fields[F("CurrentHitPoint")], 120, "off by default: nothing changed")
    config.set("god_mode", true)
    mock.time = 11
    g.on_frame()
    t.eq(hp.fields[F("CurrentHitPoint")], 1000, "health refilled")
    t.eq(hp.fields[F("NoDeath")], true, "cannot die")
    t.eq(item.fields._CurrentAmmoCount, 10, "magazine refilled")
    config.set("god_mode", false)
end

function S.combat_autopilot_skips_an_enemy_it_cannot_hit(t)
    local e = mock.obj({ methods = { get_Position = mock.vec(0, 0, 6),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = 100 } }) } })
    local player = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsHolding = true, get_IsAiming = false, get_IsCrouch = false } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({ e }), ["getPlayerContextRef()"] = player } })
    package.loaded["re4access.weapons"] = { current = function() return { name = "SG-09 R", loaded = 5, capacity = 10 } end }
    local aim = require("re4access.aim_assist")
    local c = require("re4access.combat")
    c.reset_stats()
    require("re4access.config").set("combat_autopilot", true)
    local tm = 100
    for _ = 1, 60 do
        tm = tm + 0.3
        mock.time = tm
        aim.aim_error, aim.aim_error_t, aim.aim_blocked, aim.aim_offset, aim.aim_dist = 0.3, tm, false, 0.03, 6
        c.on_frame()
    end
    local shots, hits = c.stats()
    t.eq(shots, 3, "stopped after three misses")
    t.eq(hits, 0, "no hits")
    t.contains(mock.take_said(), "Shots not hitting, skipping this enemy", "announced")
    require("re4access.config").set("combat_autopilot", false)
end

return S
