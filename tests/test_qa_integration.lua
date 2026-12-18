-- The test system next to the normal mod (local development only): switched
-- off it records and sends nothing, switched on it changes no behavior, and
-- every session starts with test input off.
local mock = require("mock")
local S = {}

local function events()
    return require("re4access.qa.events")
end

function S.off_records_nothing_and_passes_through(t)
    local ev = events()
    ev.install()
    local log = require("re4access.log")
    local speech = require("re4access.speech")
    log.warn("something")
    speech.say("hello")
    t.eq(#ev.since(0).events, 0, "nothing recorded while the bridge is off")
    t.eq(RE4ACCESS_QA_EVENTS.seq, 0, "no numbers used")
end

function S.on_changes_no_behavior(t)
    local sound = require("re4access.sound")
    local before = sound.play("click")
    local ev = events()
    ev.install()
    require("re4access.config").set("qa_enabled", true)
    t.eq(sound.play("click"), before, "same return value as without the wrapper")
    t.eq(ev.since(0).events[1].type, "sound", "and it was noted")
end

function S.installing_twice_does_not_double_record(t)
    local ev = events()
    ev.install()
    ev.install()
    require("re4access.config").set("qa_enabled", true)
    require("re4access.log").warn("once")
    t.eq(#ev.since(0).events, 1, "one event")
end

function S.test_input_starts_off_each_session(t)
    require("re4access.config").set("qa_test_input", true)
    RE4ACCESS_QA_SESSION = nil
    package.loaded["re4access.qa.bridge"] = nil
    require("re4access.qa.bridge")
    t.eq(require("re4access.config").get("qa_test_input"), false, "off at the start of a session")
end

function S.reload_inside_a_session_keeps_the_choice(t)
    require("re4access.qa.bridge")
    require("re4access.config").set("qa_test_input", true)
    package.loaded["re4access.qa.bridge"] = nil
    require("re4access.qa.bridge")
    t.eq(require("re4access.config").get("qa_test_input"), true, "a script reset does not switch it off")
end

function S.nothing_is_sent_as_input_while_off(t)
    local b = require("re4access.qa.bridge")
    json.dump_file("re4access_qa/request.json", { protocol = 1, session = "s", id = 1, created = os.time(),
        command = "act", params = { action = "press", button = "cancel" } })
    mock.time = 1
    b.on_frame()
    t.eq(#mock.keys, 0, "no key")
    t.eq(mock.files["re4access_qa/response.json"], nil, "no answer")
end

function S.the_feature_list_loads_with_the_bridge(t)
    local list = require("re4access.features")
    local found = false
    for _, n in ipairs(list) do if n == "re4access.qa.bridge" then found = true end end
    t.ok(found, "bridge listed through local_features")
    t.ok(pcall(require, "re4access.qa.bridge"), "bridge loads")
end

return S
