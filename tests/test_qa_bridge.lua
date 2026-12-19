-- Test bridge (local development only): off by default, strict requests,
-- no repeated answers, nothing sent as input.
local mock = require("mock")
local S = {}

local REQ, RES, STATUS = "re4access_qa/request.json", "re4access_qa/response.json", "re4access_qa/status.json"

local function load(on)
    local b = require("re4access.qa.bridge")
    require("re4access.config").set("qa_enabled", on)
    require("re4access.config").set("qa_voice", "Noemi")   -- the shipped default is the screen reader; most tests use the voice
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
    require("re4access.config").set("qa_voice", "Noemi")   -- the default is the screen reader; these tests use the voice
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
    RE4ACCESS_LIST_OPEN = true
    t.eq(#mock.native_calls, 0, "nothing sent")
    t.ok(x.act(22, { action = "press", button = "down" }).ok, "arrows work in a menu")
    for i = 1, 5 do x.frame(22 + i * 0.1) end
    t.eq(next(down()), nil, "tap released")
end

-- The keys that choose in a menu cannot be pressed at all, and a client cannot
-- vouch for itself: no parameter, name or number makes them pass.
function S.menu_choosing_keys_cannot_be_sent(t)
    local x = ready()
    local cases = {
        { action = "press", button = "confirm" },
        { action = "press", button = "confirm", authorized = true },
        { action = "press", button = "interact" },
        { action = "press", button = "interact", authorized = true },
        { action = "press", button = "enter" }, { action = "press", button = "Enter" },
        { action = "press", button = "space" }, { action = "press", button = "f" },
        { action = "press", button = "map", authorized = true },
        { action = "press", button = 0x0D }, { action = "press", button = "0x0D" }, { action = "press", button = 13 },
        { action = "press", vk = 13 }, { action = "press" },
    }
    for i, p in ipairs(cases) do
        t.eq(x.act(2 + i * 0.2, p).error.code, "bad_params", "case " .. i)
    end
    RE4ACCESS_LIST_OPEN = true
    t.eq(x.act(10, { action = "press", button = "confirm", authorized = true }).error.code, "bad_params", "in a menu too")
    t.eq(#mock.native_calls, 0, "nothing was sent")
    local controller = require("re4access.qa.controller")
    t.eq(controller.PARAMS.press.authorized, nil, "no authorized parameter exists")
end

-- Requests built by hand, with wrong types or shapes, never reach the keys.
function S.malformed_actions_are_refused(t)
    local x = ready()
    local cases = {
        { action = "move", direction = { "forward" }, ms = 500 }, { action = "move", direction = true, ms = 500 },
        { action = "move", direction = "forward", ms = 500.5 }, { action = "move", direction = "forward", ms = "500" },
        { action = "move", direction = "forward", ms = -100 }, { action = "move", direction = "forward", ms = 0 },
        { action = "move", direction = "forward", ms = 500, run = "yes" },
        { action = "press", button = { "map" } }, { action = "press", button = true },
        { action = "look", degrees = "45" }, { action = "look", degrees = 0 }, { action = "look", degrees = 1000 },
        { action = "walk", seconds = 0 }, { action = "walk", seconds = 100 }, { action = "walk", seconds = 2.5 },
        { action = "select", kind = "Enemy", index = 1 }, { action = "select", kind = "Door", index = 0 },
        { action = "select", kind = "Door", index = 31 }, { action = "select", kind = {}, index = 1 },
        { action = { "move" } }, { action = 5 }, { action = "stop", extra = true },
        { action = "move", direction = "forward", ms = 500, vk = 0x0D },
    }
    for i, p in ipairs(cases) do
        t.eq(x.act(2 + i * 0.2, p).error.code, "bad_params", "case " .. i)
    end
    -- Not even an object.
    send({ id = 99, command = "act", params = "move" })
    x.frame(10)
    t.eq(response().error.code, "bad_params", "params not an object")
    send({ id = 100, command = "act" })
    x.frame(10.2)
    t.eq(response().error.code, "bad_params", "no params")
    send({ id = 101, command = "act", params = { "move", "forward" } })
    x.frame(10.4)
    t.eq(response().error.code, "bad_params", "a list")
    t.eq(#mock.native_calls, 0, "nothing was sent")
end

function S.a_failing_record_never_leaves_it_busy(t)
    local x = ready()
    t.ok(x.act(2, { action = "move", direction = "forward", ms = 500 }).ok, "started")
    require("re4access.qa.events").record = function() error("boom") end
    package.loaded["re4access.qa.controller"].abort("test")
    t.eq(next(down()), nil, "released")
    t.ok(x.act(3, { action = "press", button = "map" }).ok, "free for the next one")
end

local FEATURE_KEYS = { "auto_pickup", "aim_assist_head", "combat_autopilot" }

local function stored_file()
    return mock.json_decode(mock.files["re4access_config.json"])
end

function S.automatic_features_are_paused_and_given_back(t)
    local config = require("re4access.config")
    for _, k in ipairs(FEATURE_KEYS) do config.set(k, true) end
    config.set("sound_cues", true)
    mock.take_said()
    local x = ready()
    for _, k in ipairs(FEATURE_KEYS) do
        t.eq(config.get(k), false, k .. " paused")
        t.eq(config.stored(k), true, k .. " still the user's value")
        t.eq(stored_file()[k], true, k .. " never written to the file")
    end
    t.eq(config.get("sound_cues"), true, "other settings untouched")
    t.ok(mock.take_said():find("Paused during the test"), "announced")
    local snapshot = x.act(2, { action = "stop" })
    local r = require("re4access.qa.observer").snapshot()
    t.eq(r.mod.features.qte_auto, true, "the snapshot shows the user's setting")
    t.eq(#r.mod.paused_by_test, 3, "and what is paused")
    -- The settings menu shows the real values.
    RE4ACCESS_LIST_OPEN = true
    x.frame(3)
    t.eq(config.get("auto_pickup"), true, "menu open: the user's value")
    RE4ACCESS_LIST_OPEN = false
    x.frame(3.1)
    t.eq(config.get("auto_pickup"), false, "paused again")
    t.eq(mock.take_said(), "", "no second announcement")
    -- The guard stops: given back and said.
    x.guard = "stopped"
    x.frame(3.2)
    for _, k in ipairs(FEATURE_KEYS) do t.eq(config.get(k), true, k .. " back") end
    t.ok(mock.take_said():find("Automatic features are back"), "said")
end

function S.features_the_user_had_off_are_not_touched(t)
    local config = require("re4access.config")
    config.set("aim_assist_head", true)
    config.set("auto_pickup", false)
    local x = ready()
    t.eq(config.get("aim_assist_head"), false, "paused")
    t.eq(config.get("auto_pickup"), false, "was off")
    t.eq(#require("re4access.qa.controller").paused(), 1, "only the one that was on")
    x.b.on_unload()
    t.eq(config.get("aim_assist_head"), true, "given back at a script reload")
    t.eq(config.get("auto_pickup"), false, "still off")
end

function S.quick_time_events_are_never_paused(t)
    local config = require("re4access.config")
    config.set("qte_auto", true)
    ready()
    t.eq(config.get("qte_auto"), true, "the grab answer stays on")
end

function S.no_input_with_an_enemy_near_or_a_grab(t)
    require("re4access.config").set("auto_pickup", true)
    local x = ready()
    local cm = mock.singletons["chainsaw.CharacterManager"]
    local function enemy(z)
        return mock.obj({ methods = { get_Position = mock.vec(0, 0, z),
            get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = 50 } }) } })
    end
    cm.methods.get_EnemyContextList = mock.list({ enemy(30) })
    t.ok(x.act(2, { action = "press", button = "map" }).ok, "an enemy at 30 m: allowed")
    for i = 1, 6 do x.frame(2 + i * 0.1) end
    cm.methods.get_EnemyContextList = mock.list({ enemy(12) })
    x.frame(4)
    local r = x.act(5, { action = "move", direction = "forward", ms = 500 })
    t.eq(r.error.code, "refused", "an enemy at 12 m")
    t.eq(require("re4access.config").get("auto_pickup"), true, "the user's automatic features are back at once")
    t.ok(r.error.message:find("enemy"), "says why")
    -- It also stops what is already running.
    cm.methods.get_EnemyContextList = mock.list({})
    x.frame(6)
    x.frame(9.5)
    x.frame(10)
    t.ok(x.act(11, { action = "move", direction = "forward", ms = 3000 }).ok, "started")
    t.ok(down()[0x57], "held")
    cm.methods.get_EnemyContextList = mock.list({ enemy(10) })
    x.frame(12)
    t.eq(next(down()), nil, "released when an enemy comes")
    cm.methods.get_EnemyContextList = mock.list({})
    x.frame(13)
    package.loaded["re4access.qte"] = { grabbed = function() return true end }
    x.frame(14)
    t.eq(x.act(15, { action = "press", button = "map" }).error.code, "refused", "a grab")
end

function S.nothing_is_paused_without_a_session(t)
    local config = require("re4access.config")
    for _, k in ipairs(FEATURE_KEYS) do config.set(k, true) end
    local b = load(true)
    for i = 1, 5 do step(b) end
    for _, k in ipairs(FEATURE_KEYS) do t.eq(config.get(k), true, k .. " untouched") end
    require("re4access.config").set("qa_test_input", true)
    for i = 1, 5 do step(b) end
    for _, k in ipairs(FEATURE_KEYS) do t.eq(config.get(k), true, k .. " no guard, untouched") end
end

function S.a_lost_session_leaves_the_users_file_alone(t)
    local config = require("re4access.config")
    for _, k in ipairs(FEATURE_KEYS) do config.set(k, true) end
    ready()
    for _, k in ipairs(FEATURE_KEYS) do t.eq(config.get(k), false, k .. " paused") end
    -- A crash: the Lua state is gone, only the file remains.
    local file = stored_file()
    for _, k in ipairs(FEATURE_KEYS) do t.eq(file[k], true, k .. " in the file") end
    mock.reset_modules_keep_files()
    for _, k in ipairs(FEATURE_KEYS) do t.eq(require("re4access.config").get(k), true, k .. " after a restart") end
end

function S.listed_in_the_settings_menu(t)
    require("re4access.qa.bridge")
    local found
    for _, it in ipairs(require("re4access.settings_menu").items()) do
        if it.key == "qa_enabled" then found = it end
    end
    t.ok(found and found.default == false, "registered, off")
end

-- ---- shooting (the Test combat switch) ------------------------------------
-- Simulated: a mock game answers what the controller reads. It shows the
-- rules (what is allowed, what is released, what is recorded), not how a real
-- weapon behaves.

local RCTRL, RSHIFT = 0xA3, 0xA1

local function fight(distance)
    local x = ready()
    local hp, w = { 100 }, { id = 1, name = "SG-09 R", loaded = 10, capacity = 10 }
    local enemy = mock.obj({ methods = { get_Position = mock.vec(0, 0, distance or 6),
        get_HitPoint = mock.obj({ methods = { get_CurrentHitPoint = function() return hp[1] end } }) } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = mock.list({ enemy }),
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = function() return x.pos end,
            get_IsHolding = true } }) } })
    package.loaded["re4access.weapons"] = { current = function()
        return { id = w.id, name = w.name, loaded = w.loaded, capacity = w.capacity } end }
    require("re4access.config").set("qa_test_combat", true)
    local aim = require("re4access.aim_assist")
    x.hp, x.w, x.aim = hp, w, aim
    -- A frame with the aim assist reporting an offset (metres) from the head.
    function x.aimed(t, offset)
        aim.aim_error, aim.aim_error_t, aim.aim_blocked, aim.aim_offset, aim.aim_dist = 0.3, t, false, offset, 6
        x.frame(t)
    end
    x.frame(1.2)
    return x
end

local function events_of(kind)
    local out = {}
    for _, e in ipairs(require("re4access.qa.events").since(0).events) do
        if e.type == "action" and e.action == kind then out[#out + 1] = e end
    end
    return out
end

function S.shooting_needs_test_combat(t)
    local x = ready()
    local r = x.act(2, { action = "shoot", seconds = 3 })
    t.eq(r.error.code, "refused", "off by default")
    t.ok(r.error.message:find("test combat"), "says why")
    t.eq(#mock.native_calls, 0, "nothing sent")
end

function S.test_combat_starts_off_each_session(t)
    require("re4access.config").set("qa_test_combat", true)
    RE4ACCESS_QA_SESSION = nil
    package.loaded["re4access.qa.bridge"] = nil
    require("re4access.qa.bridge")
    t.eq(require("re4access.config").get("qa_test_combat"), false, "off at the start of a session")
end

function S.a_hit_is_raise_steady_aim_fire_and_a_round_gone(t)
    local x = fight()
    local r = x.act(2, { action = "shoot", seconds = 5 })
    t.ok(r.ok, "accepted: " .. tostring(r.error and r.error.message))
    t.ok(down()[RCTRL], "the weapon is raised")
    t.eq(x.aim.queue_size(), 1, "the enemy is the aim target")
    local at = 2
    for i = 1, 12 do at = 2 + i * 0.1 x.aimed(at, 0.05) end       -- steady and focused
    t.ok(x.aim.aim_offset, "aim data given")
    local fired = false
    for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == RSHIFT and c[3] then fired = true end end
    t.ok(fired, "Right Shift pressed once the aim was steady")
    x.hp[1], x.w.loaded = 60, 9
    for i = 1, 12 do x.aimed(at + i * 0.1, 0.05) end
    t.eq(next(down()), nil, "all released at the end")
    t.eq(x.aim.queue_size(), 0, "the aim target removed")
    local e = events_of("shoot")[1]
    t.eq(e.result, "done", "done")
    t.eq(e.outcome, "hit", "damage and a round gone")
    t.eq(e.fired, true, "fired")
    t.eq(e.hp_before, 100, "health before")
    t.eq(e.hp_after, 60, "health after")
    t.eq(e.ammo_before, 10, "rounds before")
    t.eq(e.ammo_after, 9, "rounds after")
    t.eq(e.offset_limit, 0.10, "the limit asked for")
    t.eq(e.distance, 6, "distance")
end

function S.damage_without_a_round_gone_is_not_called_a_hit(t)
    local x = fight()
    x.act(2, { action = "shoot", seconds = 5 })
    for i = 1, 8 do x.aimed(2 + i * 0.1, 0.05) end   -- the shot goes at 2.6
    x.hp[1] = 60                                   -- something hurt it, the weapon count did not change
    for i = 9, 26 do x.aimed(2 + i * 0.1, 0.05) end
    t.eq(events_of("shoot")[1].outcome, "uncertain, no round seen leaving", "not a hit")
end

function S.a_miss_is_a_miss(t)
    local x = fight()
    x.act(2, { action = "shoot", seconds = 5 })
    for i = 1, 8 do x.aimed(2 + i * 0.1, 0.05) end
    x.w.loaded = 9                                  -- the round left, nothing was hurt
    for i = 9, 26 do x.aimed(2 + i * 0.1, 0.05) end
    t.eq(events_of("shoot")[1].outcome, "missed, no damage seen", "a miss")
end

function S.no_shot_without_a_steady_aim(t)
    local x = fight()
    x.act(2, { action = "shoot", seconds = 2, offset = 0.05 })
    for i = 1, 30 do x.aimed(2 + i * 0.1, 0.4) end   -- never closer than 0.4 m
    local e = events_of("shoot")[1]
    t.eq(e.fired, false, "not fired")
    t.eq(e.reason, "no steady aim in time", "says why")
    t.eq(e.best_offset, 0.4, "the best offset is reported")
    t.eq(next(down()), nil, "released")
    for _, c in ipairs(mock.native_calls) do t.ok(not (c[2] == RSHIFT and c[3]), "Right Shift never pressed") end
end

function S.shooting_is_refused_without_a_target_or_a_loaded_gun(t)
    local x = fight(40)
    t.eq(x.act(2, { action = "shoot", seconds = 3 }).error.message:find("no enemy") ~= nil, true, "out of range")
    mock.singletons["chainsaw.CharacterManager"].methods.get_EnemyContextList = mock.list({})
    t.eq(x.act(3, { action = "shoot", seconds = 3 }).error.code, "refused", "no enemy")
    mock.reset()
    x = fight()
    x.w.loaded = 0
    t.ok(x.act(2, { action = "shoot", seconds = 3 }).error.message:find("empty"), "an empty gun is not fired")
    mock.reset()
    x = fight()
    x.w.capacity = nil
    t.ok(x.act(2, { action = "shoot", seconds = 3 }).error.message:find("no gun"), "a knife is not a gun")
    t.eq(next(down()), nil, "nothing held after the refusals")
end

function S.anything_wrong_releases_a_shot_too(t)
    local cases = {
        guard_stops = function(x) x.guard = "stopped" end,
        guard_dies = function(x) x.alive = false end,
        focus = function() re4access_speech.is_foreground = function() return false end end,
        user_key = function() mock.physical[0x41] = true end,
        input_off = function() require("re4access.config").set("qa_test_input", false) end,
        combat_off = function() require("re4access.config").set("qa_test_combat", false) end,
        bridge_off = function() require("re4access.config").set("qa_enabled", false) end,
        menu = function() RE4ACCESS_LIST_OPEN = true end,
        stop_command = function(x) t.ok(x.act(3.1, { action = "stop" }).ok, "stop") end,
        reload = function(x) x.b.on_unload() end,
        a_grab = function() package.loaded["re4access.qte"] = { grabbed = function() return true end } end,
    }
    for name, break_it in pairs(cases) do
        mock.reset()
        local x = fight()
        t.ok(x.act(3, { action = "shoot", seconds = 6 }).ok, name .. ": started")
        t.ok(down()[RCTRL], name .. ": raised")
        break_it(x)
        for i = 1, 14 do x.frame(3 + i * 0.1) end     -- long enough for a dead guard to be noticed
        t.eq(next(down()), nil, name .. ": released")
        t.eq(x.aim.queue_size(), 0, name .. ": the aim target removed")
    end
end

function S.a_shot_in_the_air_is_released_when_things_go_wrong(t)
    local x = fight()
    x.act(2, { action = "shoot", seconds = 5 })
    for i = 1, 8 do x.aimed(2 + i * 0.1, 0.05) end    -- Right Shift is down now
    t.ok(down()[RSHIFT] or down()[RCTRL], "something is held")
    x.guard = "stopped"
    x.frame(3.5)
    t.eq(next(down()), nil, "Right Ctrl and Right Shift both up")
end

function S.the_users_target_list_is_not_replaced(t)
    local x = fight()
    local other = mock.obj({})
    x.aim.set_queue({ other })
    local r = x.act(2, { action = "shoot", seconds = 2 })
    t.eq(r.error.code, "refused", "refused")
    t.ok(r.error.message:find("target list"), "says why")
    t.eq(x.aim.queue_size(), 1, "the user's list is untouched")
    t.eq(next(down()), nil, "nothing raised")
end

function S.enemies_near_do_not_block_when_test_combat_is_on(t)
    local x = fight()
    t.ok(x.act(2, { action = "move", direction = "back", ms = 300 }).ok, "moving away from an enemy is allowed")
    require("re4access.config").set("qa_test_combat", false)
    x.frame(5)
    t.eq(x.act(6, { action = "move", direction = "back", ms = 300 }).error.code, "refused", "refused again with it off")
end

function S.a_grab_still_blocks_with_test_combat_on(t)
    local x = fight()
    package.loaded["re4access.qte"] = { grabbed = function() return true end }
    x.frame(2)
    t.eq(x.act(3, { action = "shoot", seconds = 3 }).error.code, "refused", "no shooting through a grab")
end

function S.shoot_values_are_checked(t)
    local x = fight()
    local bad = {
        { action = "shoot" }, { action = "shoot", seconds = 0 }, { action = "shoot", seconds = 7 },
        { action = "shoot", seconds = 2.5 }, { action = "shoot", seconds = "3" },
        { action = "shoot", seconds = 3, offset = 0.01 }, { action = "shoot", seconds = 3, offset = 1 },
        { action = "shoot", seconds = 3, offset = "0.1" }, { action = "shoot", seconds = 3, settle = 0 },
        { action = "shoot", seconds = 3, settle = 5 }, { action = "shoot", seconds = 3, fire = true },
        { action = "shoot", seconds = 3, button = "confirm" },
    }
    for i, p in ipairs(bad) do
        t.eq(x.act(2 + i * 0.2, p).error.code, "bad_params", "case " .. i)
    end
    t.eq(next(down()), nil, "nothing was pressed")
end

-- ---- the mod's own navigation keys ----------------------------------------

function S.face_presses_the_bound_key(t)
    local x = ready()
    t.ok(x.act(2, { action = "press", button = "face" }).ok, "accepted")
    t.ok(down()[0x4E], "N held (target_face_key)")
    for i = 1, 5 do x.frame(2 + i * 0.1) end
    t.eq(next(down()), nil, "tap released")
    require("re4access.config").set("target_face_key", "G")
    t.ok(x.act(4, { action = "press", button = "face" }).ok, "a rebound key")
    t.ok(down()[0x47], "G held: the binding is used, not a fixed key")
    for i = 1, 5 do x.frame(4 + i * 0.1) end
    require("re4access.config").set("target_face_key", "")
    t.eq(x.act(6, { action = "press", button = "face" }).error.code, "refused", "unbound: refused")
end

function S.follow_holds_the_follow_key_and_forward_then_lets_go(t)
    local x = ready()
    t.ok(x.act(2, { action = "follow", seconds = 3 }).ok, "accepted")
    t.ok(down()[0x4E] and down()[0x57], "N and W held")
    x.pos.z = 3
    x.frame(5.2)
    t.eq(next(down()), nil, "released")
    local e = results()[1]
    t.eq(e.result, "done", "done")
    t.eq(e.moved, 3, "how far")
    require("re4access.config").set("target_face_key", "")
    t.eq(x.act(7, { action = "follow", seconds = 3 }).error.code, "refused", "unbound: refused")
    t.eq(x.act(8, { action = "follow", seconds = 9 }).error.code, "bad_params", "at most 8 seconds")
end

function S.use_key_sends_f_enter_enter_only_with_the_hint_at_a_door(t)
    local x = ready()
    mock.said_target = nil
    local r = x.act(2, { action = "use_key" })
    t.ok(r.error, "refused without a door or a hint")
    t.eq(next(down()), nil, "nothing sent")
end

function S.level_view_asks_the_camera_to_level_and_ends_with_it(t)
    local x = ready()
    local asked = 0
    package.loaded["re4access.camera"] = { level_view = function() asked = asked + 1; return true end,
        busy = function() return asked > 0 and asked < 3 end, cancel = function() end }
    local r = x.act(2, { action = "level_view" })
    t.ok(r and r.ok, "accepted: " .. tostring(r and r.error and r.error.message))
    t.eq(asked, 1, "the camera was asked once")
    package.loaded["re4access.camera"].busy = function() return false end
    x.frame(2.5)
    t.eq(results()[1].result, "done", "done when the camera is no longer busy")
    package.loaded["re4access.camera"] = nil
end

function S.menu_confirm_needs_a_menu_and_the_item_the_caller_expects(t)
    local x = ready()
    local speech = require("re4access.speech")
    t.eq(x.act(2, { action = "menu_confirm", expect = "Brightness" }).error.code, "refused", "no menu open")
    package.loaded["re4access.menu_reader"] = { menu_active = function() return true end }
    t.eq(x.act(3, { action = "menu_confirm", expect = "Brightness" }).error.code, "refused", "nothing spoken")
    speech.say("OPTIONS, 3 of 7", true)
    t.eq(x.act(4, { action = "menu_confirm", expect = "Brightness" }).error.code, "refused", "a different item")
    t.eq(x.act(5, { action = "menu_confirm", expect = "quit" }).error.code, "refused", "a forbidden word")
    speech.say("QUIT TO TITLE, 6 of 7", true)
    t.eq(x.act(6, { action = "menu_confirm", expect = "quit to title" }).error.code, "refused", "quit is refused by name")
    t.eq(next(down()), nil, "nothing sent")
    speech.say("OPTIONS, 3 of 7", true)
    speech.say("Test input off. Automatic features are back.", true)
    speech.say("Action: waiting for the game", true)
    local r = x.act(7, { action = "menu_confirm", expect = "options" })
    t.ok(r and r.ok, "accepted: " .. tostring(r and r.error and r.error.message))
    t.ok(down()[0x0D], "Enter held")
    for i = 1, 6 do x.frame(7 + i * 0.1) end
    t.eq(next(down()), nil, "Enter released")
    package.loaded["re4access.menu_reader"] = nil
end

function S.follow_taps_the_follow_key_about_once_a_second(t)
    local x = ready()
    t.ok(x.act(2, { action = "follow", seconds = 6 }).ok, "accepted")
    local presses, last = 0, down()[0x4E]
    local time = 2
    for i = 1, 110 do
        time = time + 0.05
        x.frame(time)
        local now = down()[0x4E]
        if now and not last then presses = presses + 1 end
        last = now
    end
    t.ok(down()[0x57], "forward stays held")
    t.ok(presses >= 3 and presses <= 6, "N tapped again and again, not held: " .. presses)
end

function S.follow_is_released_whatever_goes_wrong(t)
    local cases = {
        guard_stops = function(x) x.guard = "stopped" end,
        guard_dies = function(x) x.alive = false end,
        focus = function() re4access_speech.is_foreground = function() return false end end,
        user_key = function() mock.physical[0x53] = true end,
        input_off = function() require("re4access.config").set("qa_test_input", false) end,
        menu = function() RE4ACCESS_LIST_OPEN = true end,
        stop_command = function(x) t.ok(x.act(3.1, { action = "stop" }).ok, "stop") end,
        reload = function(x) x.b.on_unload() end,
    }
    for name, break_it in pairs(cases) do
        mock.reset()
        local x = ready()
        t.ok(x.act(3, { action = "follow", seconds = 6 }).ok, name .. ": started")
        t.ok(down()[0x4E], name .. ": N held")
        break_it(x)
        for i = 1, 14 do x.frame(3 + i * 0.1) end
        t.eq(next(down()), nil, name .. ": released")
    end
end

-- ---- spoken status and the status log ---------------------------------------

local rid = 100
local function ask(b, command, params)
    rid = rid + 1
    send({ session = "status", id = rid, command = command, params = params })
    step(b)
    return response()
end

local function say_count() return #mock.said_voice end

function S.announce_speaks_queued_and_writes_a_timestamped_log(t)
    local b = load(true)
    local before = say_count()
    local r = ask(b, "announce", { kind = "started", text = "regression run" })
    t.ok(r.ok and r.result.announced, "accepted")
    t.eq(mock.said_voice[before + 1].text, "Test started. regression run", "short and meaningful")
    t.eq(mock.said_voice[before + 1].interrupt, false, "it queues, it does not cut other speech")
    local log = mock.files["re4access_qa/status_log.txt"]
    t.ok(log and log:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d %[started%] regression run"), "timestamped line")
    t.eq(#mock.native_calls, 0, "no input sent")
end

function S.announce_is_validated_and_cleaned(t)
    local b = load(true)
    t.eq(ask(b, "announce", { kind = "shell", text = "x" }).error.code, "bad_params", "unknown kind")
    t.eq(ask(b, "announce", { kind = "result", text = "x", result = "great" }).error.code, "bad_params", "unknown result")
    t.eq(ask(b, "announce", { kind = "scenario", text = 5 }).error.code, "bad_params", "text must be a string")
    t.eq(ask(b, "announce", { kind = "scenario", text = string.rep("a", 401) }).error.code, "bad_params", "far too long")
    local r = ask(b, "announce", { kind = "result", text = "x" })
    t.ok(r.ok and r.result.announced == false, "a result needs its verdict")
    local before = say_count()
    ask(b, "announce", { kind = "error", text = "line\none\0 " .. string.rep("b", 200) })
    local said = mock.said_voice[before + 1].text
    t.ok(not said:find("[%c]"), "no control characters")
    t.ok(#said <= 160, "shortened")
    t.eq(#mock.native_calls, 0, "no input sent")
end

function S.action_lines_are_rate_limited_but_always_logged(t)
    local b = load(true)
    ask(b, "announce", { kind = "started", text = "run" })
    local before = say_count()
    ask(b, "announce", { kind = "action", text = "walking to the door" })
    ask(b, "announce", { kind = "action", text = "turning" })
    t.eq(say_count() - before, 1, "one spoken action line within the gap")
    local log = mock.files["re4access_qa/status_log.txt"]
    t.ok(log:find("walking to the door", 1, true) and log:find("turning", 1, true), "both logged")
    ask(b, "announce", { kind = "result", text = "worked", result = "pass" })
    ask(b, "announce", { kind = "result", text = "broke", result = "fail" })
    t.eq(say_count() - before, 3, "results are never dropped")
end

function S.status_can_be_asked_for_and_read_aloud(t)
    local b = load(true)
    ask(b, "announce", { kind = "started", text = "run" })
    ask(b, "announce", { kind = "scenario", text = "NAV-001 turn toward target" })
    ask(b, "announce", { kind = "result", text = "turned 43 degrees", result = "pass" })
    ask(b, "announce", { kind = "scenario", text = "COMBAT-001 weapon" })
    ask(b, "announce", { kind = "error", text = "weapon unreadable" })
    local r = ask(b, "status_report")
    t.ok(r.ok and r.result.running, "running")
    t.eq(r.result.scenario, "COMBAT-001 weapon", "current scenario")
    t.eq(r.result.counts.pass, 1, "pass counted")
    t.eq(r.result.results[1].result, "pass", "latest results kept")
    t.ok(r.result.spoken:find("Last error: weapon unreadable", 1, true), "the error is in the report")
    local before = say_count()
    mock.keys[0x79] = true            -- F10
    step(b)
    mock.keys[0x79] = nil
    t.eq(say_count() - before, 1, "the key reads the status")
    t.eq(mock.said_voice[before + 1].interrupt, true, "asked for, so it may interrupt")
    t.ok(mock.said_voice[before + 1].text:find("A test is running", 1, true), "what it says")
    ask(b, "announce", { kind = "completed", text = "all done" })
    t.ok(mock.said_voice[#mock.said_voice].text:find("1 pass", 1, true), "completion says the totals")
    t.eq(ask(b, "status_report").result.running, false, "no longer running")
end

function S.announcements_can_be_turned_off_but_the_log_stays(t)
    local b = load(true)
    require("re4access.config").set("qa_announce", false)
    local before = say_count()
    ask(b, "announce", { kind = "scenario", text = "quiet one" })
    t.eq(say_count(), before, "silent")
    t.ok(mock.files["re4access_qa/status_log.txt"]:find("quiet one", 1, true), "still logged")
    require("re4access.config").set("qa_announce", true)
end

function S.nothing_is_announced_or_keyed_while_the_bridge_is_off(t)
    local b = load(false)
    local before = say_count()
    send({ id = 900, command = "announce", params = { kind = "started", text = "x" } })
    step(b)
    mock.keys[0x79] = true
    step(b)
    mock.keys[0x79] = nil
    t.eq(say_count(), before, "silent")
    t.eq(mock.files[RES], nil, "no answer")
end

function S.a_stopped_action_is_announced_as_an_error(t)
    local x = ready()
    local before = say_count()
    local r = x.act(2, { action = "follow", seconds = 3 })
    t.ok(r and r.ok, "started: " .. tostring(r and r.error and r.error.message))
    x.b.on_unload()
    local heard = false
    for i = before + 1, say_count() do
        if mock.said_voice[i].text:find("Error: follow aborted", 1, true) then heard = true end
    end
    t.ok(heard, "the tester hears that it stopped")
end

function S.status_uses_its_own_voice_and_leaves_the_screen_reader_alone(t)
    local b = load(true)
    local plain, voiced = #mock.said, #mock.said_voice
    ask(b, "announce", { kind = "scenario", text = "voice check" })
    t.eq(#mock.said, plain, "the screen reader speech is untouched")
    t.eq(#mock.said_voice, voiced + 1, "spoken with the status voice")
    t.eq(mock.said_voice[#mock.said_voice].voice, "Noemi", "the voice that was set")
    t.eq(mock.said_voice[#mock.said_voice].interrupt, false, "queued")
    local logged = require("re4access.log")
    t.ok(not table.concat(RE4ACCESS_LOG_BUFFER, "\n"):find("say: Scenario: voice check", 1, true),
        "not logged as the mod's own speech")
end

function S.status_voice_can_be_changed_or_given_up(t)
    local b = load(true)
    local config = require("re4access.config")
    config.set("qa_voice", "Szabolcs")
    ask(b, "announce", { kind = "scenario", text = "other voice" })
    t.eq(mock.said_voice[#mock.said_voice].voice, "Szabolcs", "a chosen voice")
    config.set("qa_voice", "")
    local plain = #mock.said
    ask(b, "announce", { kind = "scenario", text = "no voice" })
    t.eq(#mock.said, plain + 1, "an empty voice means the screen reader")
    config.set("qa_voice", "Noemi")
end

function S.a_missing_voice_falls_back_to_the_screen_reader(t)
    local b = load(true)
    local original = re4access_speech.speak_voice
    re4access_speech.speak_voice = function() return false end
    local plain = #mock.said
    ask(b, "announce", { kind = "error", text = "voice missing" })
    t.eq(#mock.said, plain + 1, "nothing is lost")
    re4access_speech.speak_voice = nil          -- an old plugin without the function
    ask(b, "announce", { kind = "error", text = "old plugin" })
    t.eq(#mock.said, plain + 2, "an old plugin works too")
    re4access_speech.speak_voice = original
end

-- ---- open_door: the one place F is sent -----------------------------------

local function door_scene(x, kind, z)
    local o = require("re4access.orientation")
    local pt = { kind = kind or "Door", name = "Door", pos = { x = 0, y = 0, z = z or 2 }, key = "d" }
    o._set_points({ pt })
    o.set_target(pt)
end

local function door_ready(kind, z)
    local x = ready()
    door_scene(x, kind, z)
    return x
end

function S.open_door_presses_f_once_when_the_game_offers_it(t)
    local x = door_ready()
    require("re4access.speech").say("F or Enter.", true)
    local r = x.act(2, { action = "open_door" })
    t.ok(r and r.ok, "accepted: " .. tostring(r and r.error and r.error.message))
    t.ok(down()[0x46], "F held")
    for i = 1, 6 do x.frame(2 + i * 0.1) end
    t.eq(next(down()), nil, "F released")
    local e = results()[1]
    t.eq(e.result, "done", "done")
    t.eq(e.door, "Door", "which door is in the log")
    t.eq(e.distance, 2, "how far")
    local heard = false
    for _, v in ipairs(mock.said_voice) do if v.text:find("opening the door", 1, true) then heard = true end end
    t.ok(heard, "announced to the tester")
end

function S.open_door_is_refused_without_the_prompt_or_when_it_is_old(t)
    local x = door_ready()
    t.eq(x.act(2, { action = "open_door" }).error.code, "refused", "no prompt")
    t.eq(next(down()), nil, "nothing sent")
    require("re4access.speech").say("F or Enter.", true)
    t.eq(x.act(14, { action = "open_door" }).error.code, "refused", "a prompt from 12 seconds ago")
    t.eq(next(down()), nil, "nothing sent")
end

function S.use_key_taps_f_then_enter_twice_with_the_hint_at_a_door(t)
    local x = door_ready()
    require("re4access.speech").say("Plank door: press F, then Enter twice to use the Hunter's Lodge Key.", true)
    local r = x.act(2, { action = "use_key" })
    t.ok(r and r.ok, "accepted: " .. tostring(r and r.error and r.error.message))
    local order, last, time = {}, {}, 2
    for i = 1, 120 do
        time = time + 0.05
        x.frame(time)
        for _, vk in ipairs({ 0x46, 0x0D }) do
            local now = down()[vk]
            if now and not last[vk] then order[#order + 1] = vk end
            last[vk] = now
        end
        if results()[1] then break end
    end
    t.eq(table.concat(order, ","), "70,13,13", "F, Enter, Enter")
    t.eq(next(down()), nil, "all released")
    t.eq(results()[1].result, "done", "done")
end

function S.use_key_is_refused_without_the_hint_or_with_an_old_one(t)
    local x = door_ready()
    t.eq(x.act(2, { action = "use_key" }).error.code, "refused", "no hint")
    require("re4access.speech").say("Plank door: press F, then Enter twice to use the Hunter's Lodge Key.", true)
    t.eq(x.act(40, { action = "use_key" }).error.code, "refused", "a hint from 38 seconds ago")
    t.eq(next(down()), nil, "nothing sent")
end

function S.interact_here_presses_f_only_on_the_curtain_hint(t)
    local x = door_ready()
    t.eq(x.act(2, { action = "interact_here" }).error.code, "refused", "no hint")
    require("re4access.speech").say("Document on the table here: press F to pick it up, 3 meters", true)
    t.eq(x.act(3, { action = "interact_here" }).error.code, "refused", "a pickup is not covered")
    t.eq(next(down()), nil, "nothing sent")
    require("re4access.speech").say("Here: Curtain in the basement: press F to push it aside. A cutscene follows", true)
    local r = x.act(4, { action = "interact_here" })
    t.ok(r and r.ok, "accepted: " .. tostring(r and r.error and r.error.message))
    t.ok(down()[0x46], "F held")
    for i = 1, 6 do x.frame(4 + i * 0.1) end
    t.eq(next(down()), nil, "F released")
    local e = results()[1]
    t.eq(e.result, "done", "done")
    t.eq(e.cutscene, true, "the result says a cutscene follows")
end

function S.open_door_tries_a_locked_door_and_reports_the_lock(t)
    -- The key may be in the bag: the game then opens the door. The result says what
    -- the mod knew about the lock, so the client can tell what happened.
    local x = door_ready()
    require("re4access.speech").say("F or Enter.", true)
    package.loaded["re4access.interact"] = { lock_near = function() return true, "Old Key" end }
    local r = x.act(2, { action = "open_door" })
    t.ok(r.ok, "F is tried")
    t.ok(down()[0x46], "F sent")
    for i = 1, 6 do x.frame(2 + i * 0.1) end
    t.eq(results()[1].lock_data, "Old Key", "the lock data is in the result")
    package.loaded["re4access.interact"] = { lock_near = function() return false end }
    mock.reset()
    x = door_ready()
    require("re4access.speech").say("Locked door with planks here. Its key is in the room to the north", false)
    mock.time = 12
    require("re4access.speech").say("F or Enter.", true)
    r = x.act(13, { action = "open_door" })
    t.ok(r.ok, "tried after the spoken warning too")
    for i = 1, 6 do x.frame(13 + i * 0.1) end
    t.eq(results()[1].said_locked, true, "the warning is in the result")
    t.eq(results()[1].lock_data, nil, "no lock data")
    package.loaded["re4access.interact"] = nil
end

function S.no_input_while_the_reframework_menu_is_open(t)
    local x = ready()
    mock.drawing_ui = true
    local r = x.act(2, { action = "follow", seconds = 3 })
    t.ok(r.error and r.error.message:find("REFramework menu", 1, true), "refused with the reason")
    t.eq(next(down()), nil, "nothing sent")
    send({ session = "other", id = 1, command = "state" })
    x.frame(3)
    t.eq(response().result.interaction.reframework_menu_open.value, true, "the state tells")
    x.frame(4)
    mock.drawing_ui = false
    local r2 = x.act(5, { action = "follow", seconds = 3 })
    t.ok(r2 and r2.ok, "accepted once the menu is closed: " .. tostring(r2 and r2.error and r2.error.message))
    for i = 1, 4 do x.frame(5 + i) end
    mock.drawing_ui = true
    local ok2 = x.act(11, { action = "follow", seconds = 3 })
    t.ok(ok2.error, "refused again")
    mock.drawing_ui = nil
end

function S.open_door_needs_a_door_close_by(t)
    local x = door_ready("Item", 2)
    require("re4access.speech").say("F or Enter.", true)
    t.ok(x.act(2, { action = "open_door" }).error.message:find("not a door", 1, true), "an item is not a door")
    door_scene(x, "Door", 10)
    t.ok(x.act(3, { action = "open_door" }).error.message:find("away", 1, true), "too far")
    t.eq(next(down()), nil, "nothing sent")
end

function S.open_door_obeys_every_general_restriction(t)
    local cases = {
        menu = function() RE4ACCESS_LIST_OPEN = true end,
        guard = function(x) x.guard = "stopped" end,
        input_off = function() require("re4access.config").set("qa_test_input", false) end,
        focus = function() re4access_speech.is_foreground = function() return false end end,
    }
    for name, break_it in pairs(cases) do
        mock.reset()
        local x = door_ready()
        require("re4access.speech").say("F or Enter.", true)
        break_it(x)
        local r = x.act(2, { action = "open_door" })
        t.ok(r.error and r.error.code == "refused", name .. ": refused")
        t.eq(next(down()), nil, name .. ": nothing sent")
    end
end

function S.f_still_cannot_be_pressed_any_other_way(t)
    local x = door_ready()
    require("re4access.speech").say("F or Enter.", true)
    for i, b in ipairs({ "interact", "confirm", "f", "F", "decide" }) do
        t.eq(x.act(2 + i, { action = "press", button = b }).error.code, "bad_params", b .. " is not a button")
    end
    t.eq(next(down()), nil, "nothing sent")
end

return S
