-- The navigation key (N), modelled on The Last of Us Part II's navigation assistance:
-- a press turns the camera toward the way and sounds a tone from that side; held, it
-- keeps following; without a chosen target it leads to the game's objective.
local mock = require("mock")
local S = {}

local N = 0x4E
-- Far from every navigation mesh, so the way is the straight line.

local function setup()
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(5000, 0, 5000) } }),
        get_EnemyContextList = mock.list({}),
    } })
    -- The camera looks along +z (yaw 0).
    local transform = mock.obj({ methods = { get_AxisZ = mock.vec(0, 0, -1) } })
    local go = mock.obj({ methods = { get_Transform = transform } })
    mock.singletons["camera"] = mock.obj({ methods = { get_GameObject = go } })
    local turns, busy = {}, false
    package.loaded["re4access.camera"] = {
        turn_by = function(a)
            if math.abs(a) < 1 then return false end   -- as the real camera
            turns[#turns + 1] = a
            return true
        end,
        busy = function() return busy end,
        on_frame = function() end,
    }
    return turns, function(v) busy = v end
end

local function sounds()
    local out = {}
    mock.sound_log = out
    re4access_speech.sound_play = function(name, wave, freq, ms, vol, pan)
        out[#out + 1] = { name = name, freq = freq, pan = pan }
        return true
    end
    return out
end

local function press(o)
    mock.keys[N] = true
    o.on_frame()
    mock.keys[N] = nil
    o.on_frame()
end

function S.press_without_target_leads_to_the_objective(t)
    local turns = setup()
    local snd = sounds()
    local o = require("re4access.orientation")
    o._set_points({ { kind = "Objective", name = "Objective: Escape Route", pos = { x = 5000, y = 0, z = 5020 }, key = "o" } })
    press(o)
    t.eq(#turns, 0, "straight ahead needs no turn (under one degree)")
    t.contains(mock.take_said(), "Objective, 20 meters", "says the objective and its distance")
    t.eq(#snd, 1, "one tone")
    t.eq(snd[1].name, "path", "the path tone")
    t.near(snd[1].pan, 0, 1e-6, "ahead is centred")
end

function S.objective_to_the_side_turns_and_pans(t)
    local turns = setup()
    local snd = sounds()
    local o = require("re4access.orientation")
    o._set_points({ { kind = "Objective", name = "Objective: Escape Route", pos = { x = 5010, y = 0, z = 5000 }, key = "o" } })
    press(o)
    t.eq(#turns, 1, "the camera turns")
    t.near(math.abs(turns[1]), 90, 1, "a quarter turn")
    t.ok(math.abs(snd[1].pan) > 0.99, "the tone comes from that side")
end

function S.nothing_to_lead_to_says_so(t)
    setup()
    sounds()
    local o = require("re4access.orientation")
    o._set_points({})
    press(o)
    t.contains(mock.take_said(), "No target", "tells what to do")
end

-- A chosen enemy is followed with N (sneaking up on it); a dead one is dropped.
function S.selected_enemy_is_followed_and_dropped_when_dead(t)
    local turns = setup()
    sounds()
    local hp = 100
    local ctx = mock.obj({ type = "chainsaw.EnemyContext", methods = {
        get_Position = mock.vec(5010, 0, 5000),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = function() return hp end } }),
    } })
    local o = require("re4access.orientation")
    local pt = { kind = "Enemy", name = "Enemy", pos = { x = 5010, y = 0, z = 5000 }, key = "Enemy:1", context = ctx }
    o._set_points({ pt })
    t.eq(o.enemy_point(ctx), pt, "found by its context")
    o.set_target(pt)
    press(o)
    t.eq(#turns, 1, "turns toward the enemy")
    -- It walks to the other side; N follows its new place.
    ctx.methods.get_Position = mock.vec(4990, 0, 5000)
    mock.take_said()
    press(o)
    t.eq(#turns, 2, "turns again")
    t.ok(turns[1] * turns[2] < 0, "to the other side")
    hp = 0
    mock.take_said()
    press(o)
    t.contains(mock.take_said(), "Target down", "a dead target is dropped")
    t.eq(o.selected_target(), nil, "selection cleared")
end

-- 2026-12-02 in the lodge: at a door the bearing flipped by 60-120 degrees.
function S.at_a_door_the_key_says_so_and_stops_turning(t)
    local turns = setup()
    sounds()
    local o = require("re4access.orientation")
    local door = { kind = "Door", name = "Door", pos = { x = 5000.4, y = 0, z = 5002 }, key = "d" }
    o._set_points({ { kind = "Objective", name = "Objective: x", pos = { x = 5000, y = 0, z = 5002 }, key = "o" }, door })
    press(o)
    local said = mock.take_said()
    t.contains(said, "Door ahead, press F", "a press near a door says it")
    -- Held, right at the door (under a metre): no turning, said once.
    o._set_points({ { kind = "Objective", name = "Objective: x", pos = { x = 5000.3, y = 0, z = 5000 }, key = "o" },
        { kind = "Door", name = "Door", pos = { x = 5000.3, y = 0, z = 5000 }, key = "d" } })
    mock.keys[N] = true
    mock.time = 10
    o.on_frame()                 -- the press itself
    local before = #turns
    mock.take_said()
    mock.time = 10.6
    o.on_frame()
    mock.time = 11
    o.on_frame()
    t.eq(#turns, before, "no hold turn at the door")
    t.contains(mock.take_said(), "Door ahead, press F", "said while held")
    mock.keys[N] = nil
    o.on_frame()
end

function S.held_key_keeps_turning_and_stops_on_release(t)
    local turns, set_busy = setup()
    local snd = sounds()
    local o = require("re4access.orientation")
    o._set_points({ { kind = "Objective", name = "Objective: x", pos = { x = 5010, y = 0, z = 5000 }, key = "o" } })
    mock.keys[N] = true
    mock.time = 0
    o.on_frame()                 -- the press itself: one turn
    local after_press = #turns
    mock.time = 0.3
    o.on_frame()                 -- held, but not long enough yet
    t.eq(#turns, after_press, "a short hold is just a press")
    mock.time = 0.6
    o.on_frame()
    t.eq(#turns, after_press + 1, "held long enough: follows")
    set_busy(true)
    mock.time = 1.0
    o.on_frame()
    t.eq(#turns, after_press + 1, "no new turn while one is running")
    set_busy(false)
    mock.keys[N] = nil
    mock.time = 1.5
    o.on_frame()
    mock.time = 2.0
    o.on_frame()
    t.eq(#turns, after_press + 1, "released: stops")
end

return S
