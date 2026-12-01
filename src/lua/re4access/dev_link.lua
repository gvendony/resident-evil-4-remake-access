-- Development link: messages from the developer's assistant (Claude Code),
-- spoken in the game so the player does not have to switch windows.
-- The assistant writes reframework/data/re4access_msg.txt (scripts/say.ps1):
--   line 1: "say" or "ask" (ask = an answer is needed in the terminal)
--   following lines: the message text (UTF-8)
--   last line: "# <timestamp>" so that repeated messages count as new
-- Messages are spoken only while the game has focus; one that arrives while
-- it does not is spoken when the game comes back to the front.
-- Repeat key (config dev_link_repeat_key, default F12; F11 is the update key): the last message again.
-- Only loaded with config debug_probe on.
local log = require("re4access.log")
local config = require("re4access.config")
local speech = require("re4access.speech")
local sound = require("re4access.sound")
local M = {}

local FILE = "re4access_msg.txt"
local KEYS = { F11 = 0x7A, F12 = 0x7B }

local seen = nil
pcall(function() seen = fs.read(FILE) end)
local last_text = nil
local pending = nil   -- { text, ask } waiting for the game to have focus
local was_down = false

local function speak(msg)
    if msg.ask then
        sound.play("action", { volume = 0.6 })
        speech.say(msg.text .. ". Válasz kell, válts a terminálra.", true)
    else
        speech.say(msg.text, false)
    end
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()

    local ok, content = pcall(fs.read, FILE)
    if ok and content and content ~= seen then
        seen = content
        local kind, lines = nil, {}
        for line in content:gmatch("[^\r\n]+") do
            if kind == nil then
                kind = line:match("^%s*(%a+)") or "say"
            elseif line:sub(1, 1) ~= "#" then
                lines[#lines + 1] = line
            end
        end
        local text = table.concat(lines, " ")
        if text ~= "" then
            pending = { text = text, ask = kind == "ask" }
            last_text = pending
            log.info("dev link " .. kind .. ": " .. text)
        end
    end

    if pending and fg then
        speak(pending)
        pending = nil
    end

    local vk = KEYS[config.get("dev_link_repeat_key") or "F12"]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg then
            if last_text then speak(last_text) else speech.say("No message yet", true) end
        end
        was_down = down
    end
end

return M
