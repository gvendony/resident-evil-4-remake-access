-- Combat autopilot and god mode: released input, honest hit counting, reload
-- waiting, different weapons.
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

return S
