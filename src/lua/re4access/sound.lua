-- Sound cues on top of the plugin's XAudio2 engine.
-- Each cue has a generated default (wave, frequency, length); a WAV file
-- reframework/data/re4access_sounds/<cue>.wav replaces it.
--   sound.play(cue, { pan = -1..1, volume = 0..1, freq = Hz })
--   sound.loop(id, cue, opts) / sound.update(id, opts) / sound.stop(id)
--   sound.after(seconds, fn)  run fn later (simple scheduler for sequences)
-- Test key (config sound_test_key, default F9): left, centre and right tones.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local speech = require("re4access.speech")
local M = {}

-- Default cue sounds. freq in Hz, ms length.
M.CUES = {
    test        = { wave = "sine",  freq = 660,  ms = 180 },
    obstacle    = { wave = "click", freq = 300,  ms = 60 },
    interact    = { wave = "sine",  freq = 1320, ms = 120 },
    ledge       = { wave = "square", freq = 220, ms = 160 },
    enemy       = { wave = "sine",  freq = 180,  ms = 140 },
    on_target   = { wave = "sine",  freq = 1760, ms = 50 },
    path        = { wave = "sine",  freq = 880,  ms = 70 },
    off_path    = { wave = "sine",  freq = 440,  ms = 90 },
    action      = { wave = "sine",  freq = 990,  ms = 200 },
    hit         = { wave = "square", freq = 1200, ms = 45 },
    kill        = { wave = "sine",  freq = 520,  ms = 260 },
}

local function native()
    local n = re4access_speech
    if n == nil or n.sound_play == nil then return nil end
    return n
end

local function master()
    return config.get("sound_volume") or 0.8
end

function M.play(cue, opts)
    local n = native()
    if n == nil or not config.get("sound_cues") then return false end
    opts = opts or {}
    local c = M.CUES[cue] or M.CUES.test
    return n.sound_play(cue, c.wave, opts.freq or c.freq, opts.ms or c.ms,
        (opts.volume or 0.7) * master(), opts.pan or 0)
end

function M.loop(id, cue, opts)
    local n = native()
    if n == nil or not config.get("sound_cues") then return false end
    opts = opts or {}
    local c = M.CUES[cue] or M.CUES.test
    return n.sound_loop(id, cue, c.wave, opts.freq or c.freq, opts.ms or c.ms,
        (opts.volume or 0.5) * master(), opts.pan or 0)
end

function M.update(id, opts)
    local n = native()
    if n == nil then return false end
    opts = opts or {}
    return n.sound_update(id, (opts.volume or 0.5) * master(), opts.pan or 0, opts.pitch or 1)
end

function M.stop(id)
    local n = native()
    if n then n.sound_stop(id) end
end

local scheduled = {}

function M.after(seconds, fn)
    scheduled[#scheduled + 1] = { t = clock.now() + seconds, fn = fn }
end

local KEYS = { F9 = 0x78, F10 = 0x79, F11 = 0x7A }
local was_down = false

local function test()
    local n = native()
    if n == nil then
        speech.say("Sound engine not loaded, restart the game after updating the plugin", true)
        return
    end
    log.info("sound: " .. tostring(n.sound_status()))
    speech.say("Sound test: left, centre, right", true)
    M.after(1.6, function() M.play("test", { pan = -1 }) end)
    M.after(2.2, function() M.play("test", { pan = 0 }) end)
    M.after(2.8, function() M.play("test", { pan = 1 }) end)
end

function M.on_frame()
    if #scheduled > 0 then
        local t = clock.now()
        for i = #scheduled, 1, -1 do
            if t >= scheduled[i].t then
                local job = table.remove(scheduled, i)
                pcall(job.fn)
            end
        end
    end
    local vk = KEYS[config.get("sound_test_key") or ""]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() then test() end
    end
    was_down = down
end

return M
