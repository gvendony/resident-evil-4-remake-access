-- The mod's own lists: item tracker (X) and enemy target list (Y), with the
-- keyboard hook (capture_keys / poll_keys) and without it (edge detection).
local mock = require("mock")
local S = {}

local VK = { X = 0x58, Y = 0x59, Up = 0x26, Down = 0x28, Enter = 0x0D, Escape = 0x1B, Space = 0x20, Delete = 0x2E }

local function fake_orientation(points)
    local o = { target = nil }
    function o.points_of() return points end
    function o.describe(pt) return pt.name .. ", 5 meters, ahead" end
    function o.where(pos) return 5, "ahead", 0 end
    function o.set_target(pt) o.target = pt end
    function o.enemy_point(ctx) return { kind = "Enemy", context = ctx } end
    package.loaded["re4access.orientation"] = o
    return o
end

local function fake_autowalk()
    local a = { started = nil }
    function a.start_to(pt) a.started = pt return true end
    package.loaded["re4access.autowalk"] = a
    return a
end

-- Press a key: down for one frame, up for the next.
local function press(mod, vk, hooked)
    if hooked then
        mock.capture_queue[#mock.capture_queue + 1] = vk
        mod.on_frame()
    else
        mock.keys[vk] = true
        mod.on_frame()
        mock.keys[vk] = nil
        mod.on_frame()
    end
end

local POINTS = {
    { kind = "Item", name = "Green Herb", pos = mock.vec(1, 0, 1) },
    { kind = "Document", name = "Officer's Badge", pos = mock.vec(2, 0, 2) },
    { kind = "Object", name = "Object", pos = mock.vec(3, 0, 3) },
}

function S.tracker_opens_moves_and_goes(t)
    local o = fake_orientation(POINTS)
    local a = fake_autowalk()
    local tr = require("re4access.tracker")
    press(tr, VK.X)
    local said = mock.take_said()
    t.contains(said, "Items in this room, 3", "header")
    t.contains(said, "Green Herb, 5 meters, ahead, 1 of 3", "first entry")
    t.ok(mock.captured ~= nil, "keys captured while open")
    press(tr, VK.Down, true)
    t.contains(mock.take_said(), "document, Officer's Badge", "second entry")
    press(tr, VK.Up, true)
    press(tr, VK.Up, true)
    t.contains(mock.take_said(), "examine, Object, 5 meters, ahead, 3 of 3", "wraps to the last")
    press(tr, VK.Enter, true)
    t.eq(o.target, POINTS[3], "target set")
    t.eq(a.started, POINTS[3], "auto-walk started")
    t.eq(mock.captured, nil, "capture released")
    t.contains(mock.take_said(), "Going to Object", "going")
end

function S.tracker_works_without_the_hook(t)
    fake_orientation(POINTS)
    fake_autowalk()
    local tr = require("re4access.tracker")
    press(tr, VK.X)
    mock.take_said()
    press(tr, VK.Down)            -- seen by edge detection only
    t.contains(mock.take_said(), "2 of 3", "down without hook")
    press(tr, 0x08)
    t.contains(mock.take_said(), "Closed", "closed")
end

function S.tracker_key_pressed_once_is_not_doubled(t)
    fake_orientation(POINTS)
    fake_autowalk()
    local tr = require("re4access.tracker")
    press(tr, VK.X)
    mock.take_said()
    -- The hook queues Down and the same frame sees the key held.
    mock.capture_queue = { VK.Down }
    mock.keys[VK.Down] = true
    tr.on_frame()
    mock.keys[VK.Down] = nil
    tr.on_frame()
    t.contains(mock.take_said(), "2 of 3", "one step")
end

function S.tracker_empty_room(t)
    fake_orientation({})
    local tr = require("re4access.tracker")
    press(tr, VK.X)
    t.contains(mock.take_said(), "No items in this room")
    t.eq(mock.captured, nil, "nothing captured")
end

-- Enemies: CharacterManager.get_EnemyContextList with positions and HP.
local function enemy(x, z, hp)
    local e = mock.obj({ type = "chainsaw.EnemyContext", methods = {
        get_Position = mock.vec(x, 0, z),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = function() return hp[1] end } }),
    } })
    return e, hp
end

local function setup_enemies(list)
    local player = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsAiming = false } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list(list),
        ["getPlayerContextRef()"] = player,
    } })
end

function S.target_list_queues_in_the_chosen_order(t)
    local o = fake_orientation({})
    local e1, e2, e3 = enemy(0, 3, { 100 }), enemy(0, 6, { 100 }), enemy(0, 9, { 100 })
    setup_enemies({ e3, e1, e2 })
    local tl = require("re4access.target_list")
    local aim = require("re4access.aim_assist")
    press(tl, VK.Y)
    local said = mock.take_said()
    t.contains(said, "Enemies, 3", "header")
    t.contains(said, "Enemy 1, 5 meters, ahead, 1 of 3", "nearest first")
    press(tl, VK.Down, true)
    press(tl, VK.Down, true)          -- Enemy 3 (farthest)
    press(tl, VK.Space, true)
    t.contains(mock.take_said(), "Selected 1", "first pick")
    press(tl, VK.Up, true)
    press(tl, VK.Up, true)            -- Enemy 1
    press(tl, VK.Space, true)
    t.contains(mock.take_said(), "Selected 2", "second pick")
    press(tl, VK.Enter, true)
    t.contains(mock.take_said(), "2 targets set", "confirmed")
    t.eq(aim.queue_size(), 2, "queue size")
    t.eq(aim.in_queue(e3), 1, "farthest chosen first")
    t.eq(aim.in_queue(e1), 2, "then the nearest")
    t.ok(o.target and o.target.context == e3, "N now leads to the first chosen enemy (sneaking up)")
end

function S.target_list_enter_without_selection_takes_current(t)
    fake_orientation({})
    local e1 = enemy(0, 3, { 100 })
    setup_enemies({ e1 })
    local tl = require("re4access.target_list")
    local aim = require("re4access.aim_assist")
    press(tl, VK.Y)
    press(tl, VK.Enter, true)
    t.eq(aim.in_queue(e1), 1, "current entry queued")
    press(tl, VK.Y)
    t.contains(mock.take_said(), "1 targets queued, Delete clears them", "queue mentioned")
    press(tl, VK.Delete, true)
    t.eq(aim.queue_size(), 0, "cleared")
end

function S.target_list_ignores_dead_and_far(t)
    fake_orientation({})
    setup_enemies({ enemy(0, 3, { 0 }), enemy(0, 50, { 100 }) })
    local tl = require("re4access.target_list")
    press(tl, VK.Y)
    t.contains(mock.take_said(), "No enemies nearby")
end

function S.queue_moves_on_when_a_target_dies(t)
    fake_orientation({})
    local e1, hp1 = enemy(0, 3, { 100 })
    local e2 = enemy(0, 6, { 100 })
    setup_enemies({ e1, e2 })
    local aim = require("re4access.aim_assist")
    aim.set_queue({ e1, e2 })
    hp1[1] = 0
    mock.time = 1
    aim.on_frame()
    t.contains(mock.take_said(), "Target down. Next target, 1 left", "next")
    t.eq(aim.in_queue(e2), 1, "second is first now")
end

function S.box_target_reports_broken(t)
    local aim = require("re4access.aim_assist")
    local alive = true
    aim.set_queue({ { name = "Box", pos_fn = function() return mock.vec(0, 1, 2) end, alive_fn = function() return alive end } })
    mock.time = 1
    aim.on_frame()
    t.eq(aim.queue_size(), 1, "still there")
    alive = false
    mock.time = 2
    aim.on_frame()
    t.contains(mock.take_said(), "Box broken", "broken")
    t.eq(aim.queue_size(), 0, "queue empty")
end

return S
