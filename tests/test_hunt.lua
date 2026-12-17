-- Sneaking up on a chosen enemy with N (2026-12-02): the aim assist must not turn the view
-- by itself then (it fought N and swung at an enemy behind a wall), but it still follows
-- the head once the weapon is raised. Without N's help (not hunting) it turns as before.
local mock = require("mock")
local S = {}

local function setup(holding)
    local head = mock.obj({ methods = { get_Position = mock.vec(10, 1.5, 0) } })
    local body_tr = mock.obj({ methods = { getJointByName = head } })
    local body = mock.obj({ methods = { get_Transform = body_tr } })
    local ctx = mock.obj({ type = "chainsaw.EnemyContext", methods = {
        get_Position = mock.vec(10, 0, 0), get_BodyGameObject = body,
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = 100 } }),
    } })
    local player = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0),
        get_IsHolding = holding, get_IsAiming = false } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({ ctx }), ["getPlayerContextRef()"] = player,
    } })
    -- The camera at the origin looks along +z (the enemy is 90 degrees to the side).
    local tr = mock.obj({ methods = { get_Position = mock.vec(0, 1.5, 0), get_AxisZ = mock.vec(0, 0, -1) } })
    local go = mock.obj({ methods = { get_Transform = tr } })
    mock.singletons["camera"] = mock.obj({ methods = { get_GameObject = go } })
    return ctx
end

local function moves()
    local n = 0
    for _, c in ipairs(mock.native_calls) do if c[1] == "mouse_move" then n = n + 1 end end
    return n
end

function S.not_hunting_the_view_turns_to_the_queued_enemy(t)
    local ctx = setup(false)
    local aim = require("re4access.aim_assist")
    aim.set_queue({ ctx })
    mock.time = 1
    aim.on_frame()
    t.ok(moves() > 0, "the view is turned toward the enemy")
end

function S.hunting_the_view_stays_until_the_weapon_is_raised(t)
    local ctx = setup(false)
    local aim = require("re4access.aim_assist")
    aim.set_queue({ ctx }, true)
    mock.time = 1
    for i = 1, 5 do mock.time = 1 + i * 0.1 aim.on_frame() end
    t.eq(moves(), 0, "no turning by itself while hunting")
    t.eq(aim.queue_size(), 1, "the enemy stays queued")
end

function S.hunting_with_the_weapon_raised_follows_the_head(t)
    local ctx = setup(true)
    local aim = require("re4access.aim_assist")
    aim.set_queue({ ctx }, true)
    mock.time = 1
    aim.on_frame()
    t.ok(moves() > 0, "aiming follows the head")
end

return S
