-- Thin wrapper around the native plugin (reframework/plugins/re4access_speech.dll).
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local M = {}

local native = re4access_speech
local warned = false
local last_text, last_time = nil, 0

local function available()
    if native == nil then
        native = re4access_speech
    end
    if native == nil and not warned then
        warned = true
        log.error("speech plugin not loaded: re4access_speech is missing")
    end
    return native ~= nil
end

function M.ready()
    return available() and native.is_ready()
end

function M.status()
    if not available() then return "plugin missing" end
    return native.status()
end

function M.screen_reader()
    if not available() then return nil end
    return native.screen_reader()
end

-- interrupt: true cancels anything still being spoken (navigation, new screen).
-- The same text within 0.15 s is dropped, so one change is not spoken twice
-- from two code paths, while a deliberate repeat still speaks.
function M.say(text, interrupt)
    if text == nil or text == "" then return end
    local now = clock.now()
    if text == last_text and now - last_time < 0.15 then return end
    last_text, last_time = text, now
    log.info("say" .. (interrupt and "!" or "") .. ": " .. text)
    if M.ready() then native.speak(text, interrupt and true or false) end
end

function M.silence()
    if M.ready() then native.silence() end
end

return M
