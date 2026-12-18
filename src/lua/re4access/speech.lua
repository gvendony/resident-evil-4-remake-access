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

-- Speaks with a separate SAPI voice (installed voice whose id or name contains
-- `voice`, e.g. "Noemi"), so these messages sound unlike the screen reader. The
-- plugin falls back to the screen reader when the voice is missing; an old plugin
-- without speak_voice does the same here. It is logged as "voice:", not "say:",
-- so the test system does not mistake it for the mod's own speech.
function M.say_voice(text, voice, interrupt)
    if text == nil or text == "" then return end
    if voice == nil or voice == "" or not available() or native.speak_voice == nil then
        return M.say(text, interrupt)
    end
    log.info("voice" .. (interrupt and "!" or "") .. " (" .. voice .. "): " .. text)
    if M.ready() and not native.speak_voice(text, voice, interrupt and true or false) then
        M.say(text, interrupt)
    end
end

function M.silence()
    if M.ready() then native.silence() end
end

return M
