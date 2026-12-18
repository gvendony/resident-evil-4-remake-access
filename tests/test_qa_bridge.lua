-- Test bridge (local development only): off by default, strict requests,
-- no repeated answers, nothing sent as input.
local mock = require("mock")
local S = {}

local REQ, RES, STATUS = "re4access_qa/request.json", "re4access_qa/response.json", "re4access_qa/status.json"

local function load(on)
    local b = require("re4access.qa.bridge")
    require("re4access.config").set("qa_enabled", on)
    return b
end

local function send(fields)
    local req = { protocol = 1, session = "abc", id = 1, created = os.time(), command = "ping" }
    for k, v in pairs(fields or {}) do req[k] = v end
    json.dump_file(REQ, req)
end

local t_now = 0
local function step(b)
    t_now = t_now + 1
    mock.time = t_now
    b.on_frame()
end

local function response()
    if mock.files[RES] == nil then return nil end
    local r = mock.json_decode(mock.files[RES])
    mock.files[RES] = nil
    return r
end

function S.off_by_default(t)
    local b = require("re4access.qa.bridge")
    send()
    step(b)
    t.eq(mock.files[RES], nil, "no answer")
    t.eq(mock.files[STATUS], nil, "no status")
end

function S.ping_is_answered_once(t)
    local b = load(true)
    send()
    step(b)
    local r = response()
    t.ok(r and r.ok, "answered")
    t.eq(r.id, 1, "id")
    t.ok(r.result.pong, "pong")
    step(b)
    t.eq(response(), nil, "not answered twice")
    send({ id = 2 })
    step(b)
    t.eq(response().id, 2, "next id")
    send({ id = 1, command = "capabilities" })
    step(b)
    t.eq(response(), nil, "an older id is ignored")
    t.eq(#mock.native_calls, 0, "no input sent")
end

function S.not_answered_again_after_a_reload(t)
    local b = load(true)
    send()
    step(b)
    t.ok(response(), "answered")
    package.loaded["re4access.qa.bridge"] = nil
    b = require("re4access.qa.bridge")
    step(b)
    t.eq(response(), nil, "same request ignored")
end

function S.bad_requests_are_refused(t)
    local b = load(true)
    local cases = {
        { { command = "walk" }, "unknown_command" },
        { { command = "eval" }, "unknown_command" },
        { { protocol = 2 }, "bad_protocol" },
        { { created = os.time() - 60 }, "stale" },
        { { params = { code = "x" } }, "bad_params" },
        { { path = "x" }, "bad_request" },
    }
    for i, c in ipairs(cases) do
        local fields = c[1]
        fields.id = i
        send(fields)
        step(b)
        local r = response()
        t.ok(r and not r.ok, "refused " .. c[2])
        t.eq(r.error.code, c[2], "code")
    end
end

function S.unaddressable_and_oversized_are_ignored(t)
    local b = load(true)
    for _, f in ipairs({ { session = "../x" }, { id = 1.5 }, { id = 0 } }) do
        send(f)
        step(b)
        t.eq(response(), nil, "ignored")
    end
    send({ command = string.rep("a", 5000) })
    step(b)
    t.eq(response(), nil, "too large")
    mock.files[REQ] = "{"
    step(b)
    t.eq(response(), nil, "broken file")
end

function S.status_says_on_then_off(t)
    local b = load(true)
    step(b)
    t.eq(mock.json_decode(mock.files[STATUS]).enabled, true, "on")
    require("re4access.config").set("qa_enabled", false)
    step(b)
    t.eq(mock.json_decode(mock.files[STATUS]).enabled, false, "off")
end

function S.state_marks_what_it_knows(t)
    local b = load(true)
    send({ command = "state" })
    step(b)
    local r = response()
    t.ok(r and r.ok, "answered on the title screen")
    t.eq(r.result.game.state.value, "no_player", "state")
    t.eq(r.result.game.state.status, "estimated", "a guess is marked")
    t.eq(r.result.game.chapter.status, "unavailable", "no chapter")
    t.eq(r.result.player.status, "unavailable", "no player")
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({ mock.obj({ methods = { get_Position = mock.vec(0, 0, 3),
            get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = 50 } }) } }) }),
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsCrouch = true,
            get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = 800, get_DefaultHitPoint = 1000 } }) } }) } })
    send({ id = 2, command = "state" })
    step(b)
    r = response().result
    t.eq(r.player.health.value, 800, "health")
    t.eq(r.player.health.status, "confirmed", "read from the game")
    t.eq(r.player.health_max.status, "estimated", "maximum")
    t.eq(r.player.crouching.value, true, "crouch")
    t.eq(r.player.weapon_raised.status, "unavailable", "a getter that fails")
    t.eq(r.enemies.value[1].distance, 3, "enemy")
    t.eq(r.enemies.count, 1, "count")
    t.eq(r.targets.count, 0, "an empty list is still a count")
    t.eq(r.enemies.value[1].in_sight, "unknown", "no ray yet")
    t.eq(#mock.native_calls, 0, "no input sent")
end

-- Menu and chosen target, set up as in the mod's own tests (test_navkey.lua).
function S.state_in_a_menu_with_a_chosen_target(t)
    local b = load(true)
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({}),
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(5000, 0, 5000) } }) } })
    mock.singletons["camera"] = mock.obj({ methods = { get_GameObject = mock.obj({ methods = {
        get_Transform = mock.obj({ methods = { get_AxisZ = mock.vec(0, 0, -1) } }) } }) } })
    package.loaded["re4access.menu_reader"] = { menu_active = function() return true end }
    local o = require("re4access.orientation")
    local door = { kind = "Door", name = "Door", pos = { x = 5000, y = 0, z = 5010 }, key = "d" }
    o._set_points({ door })
    o.set_target(door)
    send({ command = "state" })
    step(b)
    local r = response().result
    t.eq(r.game.state.value, "menu", "in a menu")
    t.eq(r.interaction.menu_open.value, true, "menu open")
    t.eq(r.navigation.selected_target.value.name, "Door", "chosen target")
    t.eq(r.navigation.selected_target.value.distance, 10, "distance")
    t.eq(r.navigation.next_waypoint.status, "unavailable", "no navigation mesh there, so no waypoint")
    t.eq(r.targets.value[1].kind, "Door", "listed")
    t.eq(#mock.native_calls, 0, "no input sent")
end

function S.events_are_numbered(t)
    local b = load(true)
    require("re4access.speech").say("Door ahead", true)
    require("re4access.log").warn("something odd")
    require("re4access.sound").play("enemy", { pan = -0.5 })
    send({ command = "events" })
    step(b)
    local r = response().result
    local kinds = {}
    for _, e in ipairs(r.events) do kinds[e.type] = e end
    t.eq(kinds.speech.text, "Door ahead", "speech")
    t.eq(kinds.speech.evidence, "requested", "only asked for")
    t.eq(kinds.warn.text, "something odd", "warning")
    t.eq(kinds.sound.cue, "enemy", "sound")
    t.contains(mock.take_said(), "Door ahead", "speech still reaches the plugin")
    local last = r.last_seq
    require("re4access.speech").say("Ladder", false)
    send({ id = 2, command = "events", params = { since = last } })
    step(b)
    r = response().result
    t.eq(r.events[1].text, "Ladder", "only the new ones")
    send({ id = 3, command = "events", params = { since = -1 } })
    step(b)
    t.eq(response().error.code, "bad_params", "bad since")
end

function S.says_when_the_guard_stops_input(t)
    local b = load(true)
    json.dump_file("re4access_qa/guard.json", { state = "armed", reason = "armed", beat = 1 })
    step(b)
    mock.take_said()
    json.dump_file("re4access_qa/guard.json", { state = "stopped", reason = "no heartbeat from the mod", beat = 2 })
    step(b)
    step(b)
    local said = mock.take_said()
    t.eq(said, "Test input stopped", "said once")
end

-- A bridge with test input on, a fresh armed guard and a player.
local function ready()
    local b = load(true)
    require("re4access.config").set("qa_test_input", true)
    local pos = { x = 0, y = 0, z = 0 }
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = function() return pos end } }) } })
    local beat, id = 0, 0
    local x = { b = b, pos = pos, guard = "armed", alive = true }
    function x.frame(t)
        if x.alive then beat = beat + 1 end
        json.dump_file("re4access_qa/guard.json", { state = x.guard, reason = "r", beat = beat })
        mock.time = t
        b.on_frame()
    end
    function x.act(t, params)
        id = id + 1
        send({ id = id, command = "act", params = params })
        x.frame(t)
        return response()
    end
    x.frame(1)
    x.frame(1.1)
    return x
end

local function down()
    local s = {}
    for _, k in ipairs(mock.native_calls) do
        if k[1] == "key_event" then s[k[2]] = k[3] or nil end
    end
    return s
end

local function results()
    local out = {}
    for _, e in ipairs(require("re4access.qa.events").since(0).events) do
        if e.type == "action" then out[#out + 1] = e end
    end
    return out
end

function S.move_holds_for_its_time_only(t)
    local x = ready()
    local r = x.act(2, { action = "move", direction = "forward", ms = 500, run = true })
    t.ok(r.ok, "accepted: " .. tostring(r.error and r.error.message))
    t.ok(down()[0x57] and down()[0xA0], "W and Shift held")
    t.eq(x.act(2.2, { action = "press", button = "map" }).error.code, "busy", "one at a time")
    x.pos.z = 2
    x.frame(2.6)
    t.eq(next(down()), nil, "released")
    local done = results()[1]
    t.eq(done.result, "done", "result")
    t.eq(done.moved, 2, "how far")
end

function S.anything_wrong_releases_at_once(t)
    local cases = {
        guard_stops = function(x) x.guard = "stopped" end,
        guard_dies = function(x) x.alive = false end,
        focus = function() re4access_speech.is_foreground = function() return false end end,
        user_key = function() mock.physical[0x53] = true end,
        setting_off = function() require("re4access.config").set("qa_test_input", false) end,
        bridge_off = function() require("re4access.config").set("qa_enabled", false) end,
        menu = function() RE4ACCESS_LIST_OPEN = true end,
        stop_command = function(x) t.ok(x.act(2.1, { action = "stop" }).ok, "stop") end,
        reload = function(x) x.b.on_unload() end,
    }
    for name, break_it in pairs(cases) do
        mock.reset()
        local x = ready()
        x.act(2, { action = "move", direction = "left", ms = 3000 })
        t.ok(down()[0x41], name .. ": held")
        break_it(x)
        x.frame(3.3)
        t.eq(next(down()), nil, name .. ": released")
    end
end

function S.no_input_unless_allowed(t)
    local x = ready()
    require("re4access.config").set("qa_test_input", false)
    local r = x.act(2, { action = "move", direction = "forward", ms = 500 })
    t.eq(r.error.code, "refused", "setting off")
    require("re4access.config").set("qa_test_input", true)
    x.guard = "waiting"
    x.frame(2.5)
    t.eq(x.act(3, { action = "press", button = "map" }).error.code, "refused", "guard not armed")
    x.guard, x.alive = "armed", false
    x.frame(5)
    t.eq(x.act(6, { action = "press", button = "map" }).error.code, "refused", "a stale guard file")
    t.eq(#mock.native_calls, 0, "nothing sent")
end

function S.only_listed_actions_and_values(t)
    local x = ready()
    local bad = {
        { action = "eval" }, { action = "move", direction = "up", ms = 500 },
        { action = "move", direction = "forward", ms = 60000 }, { action = "move", direction = "forward" },
        { action = "press", button = "f4" }, { action = "press", button = "map", extra = 1 },
    }
    for i, p in ipairs(bad) do
        t.eq(x.act(2 + i, p).error.code, "bad_params", "case " .. i)
    end
    t.eq(x.act(20, { action = "press", button = "confirm" }).error.code, "refused", "confirm needs leave")
    RE4ACCESS_LIST_OPEN = true
    t.eq(x.act(21, { action = "press", button = "interact" }).error.code, "refused", "no F in a menu")
    t.eq(#mock.native_calls, 0, "nothing sent")
    t.ok(x.act(22, { action = "press", button = "down" }).ok, "arrows work in a menu")
    for i = 1, 5 do x.frame(22 + i * 0.1) end
    t.eq(next(down()), nil, "tap released")
end

function S.listed_in_the_settings_menu(t)
    require("re4access.qa.bridge")
    local found
    for _, it in ipairs(require("re4access.settings_menu").items()) do
        if it.key == "qa_enabled" then found = it end
    end
    t.ok(found and found.default == false, "registered, off")
end

return S
