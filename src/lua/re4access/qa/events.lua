-- Numbered record of what the mod said, played and warned about, for the test
-- bridge. Wraps log.info/warn/error and sound.play/loop; the wrapped modules
-- behave as before. Records only while the bridge is switched on.
local log = require("re4access.log")
local sound = require("re4access.sound")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local M = {}

local MAX_KEPT, MAX_PER_ANSWER = 500, 100

-- Kept across hot reloads, so sequence numbers go on.
RE4ACCESS_QA_EVENTS = RE4ACCESS_QA_EVENTS or { seq = 0, list = {} }
local store = RE4ACCESS_QA_EVENTS

local function add(event)
    if config.get("qa_enabled") ~= true then return end
    store.seq = store.seq + 1
    event.seq, event.t = store.seq, clock.now()
    store.list[#store.list + 1] = event
    if #store.list > MAX_KEPT then table.remove(store.list, 1) end
end

-- speech.say writes "say: text" (or "say!:" when it interrupts) for every text
-- it passes on. That is evidence the mod asked for speech, not that it was heard.
local function from_log(level, msg)
    msg = tostring(msg)
    if level == "info" then
        local bang, text = msg:match("^say(!?): (.*)$")
        if text then
            local ok, ready = pcall(speech.ready)
            add({ type = "speech", text = text, interrupt = bang == "!", evidence = "requested",
                plugin_ready = ok and ready == true })
        end
    else
        add({ type = level, text = msg })
    end
end

-- For the test system's own events (action results).
M.record = add

function M.install()
    if M.installed then return end
    M.installed = true
    for _, level in ipairs({ "info", "warn", "error" }) do
        local original = log[level]
        log[level] = function(msg)
            original(msg)
            pcall(from_log, level, msg)
        end
    end
    for _, kind in ipairs({ "play", "loop" }) do
        local original = sound[kind]
        sound[kind] = function(a, b, c)
            local result = original(a, b, c)
            local cue, opts = a, b
            if kind == "loop" then cue, opts = b, c end
            pcall(add, { type = "sound", cue = tostring(cue), loop = kind == "loop", pan = opts and opts.pan,
                volume = opts and opts.volume, freq = opts and opts.freq, played = result and true or false })
            return result
        end
    end
end

-- Events after number `since`, oldest first, at most MAX_PER_ANSWER.
function M.since(since)
    local out = {}
    for _, e in ipairs(store.list) do
        if e.seq > since then
            out[#out + 1] = e
            if #out >= MAX_PER_ANSWER then break end
        end
    end
    local oldest = store.list[1] and store.list[1].seq or store.seq + 1
    return { events = out, last_seq = store.seq, lost = math.max(0, oldest - since - 1),
        more = #out > 0 and out[#out].seq < store.seq }
end

return M
