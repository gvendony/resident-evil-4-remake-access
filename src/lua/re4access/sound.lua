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
    -- Wall proximity (generated; the pitch and pan are set per play).
    wall_front  = { wave = "sine",  freq = 500,  ms = 70 },
    wall_side   = { wave = "click", freq = 350,  ms = 40 },
    -- Events. Each has a WAV in assets/sounds (CC0); these generated tones play without it.
    wall_bump   = { wave = "click", freq = 160,  ms = 120 },
    box_break   = { wave = "noise", freq = 400,  ms = 160 },
    trap        = { wave = "square", freq = 150, ms = 300 },
    parry       = { wave = "square", freq = 2200, ms = 90 },
    stun        = { wave = "sine",  freq = 1500, ms = 250 },
    downed      = { wave = "sine",  freq = 300,  ms = 400 },
    -- Things around (the beacons), one sound per kind.
    beacon_key    = { wave = "sine",  freq = 1568, ms = 120 },
    beacon_door   = { wave = "square", freq = 262, ms = 90 },
    beacon_item   = { wave = "sine",  freq = 1175, ms = 100 },
    beacon_ladder = { wave = "click", freq = 700,  ms = 60 },
    beacon_box    = { wave = "click", freq = 1300, ms = 35 },
    beacon_crate  = { wave = "click", freq = 450,  ms = 70 },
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

M.test = test

-- The sound guide: says what each sound means, then plays it (settings menu, Sound guide).
local GUIDE = {
    { "Enemy nearby", "enemy" }, { "Enemy hit", "hit" }, { "Enemy down", "kill" },
    { "Wall ahead, higher and faster when closer", "wall_front" }, { "Wall beside you", "wall_side" },
    { "Bumping into a wall", "wall_bump" }, { "Key item", "beacon_key" },
    { "Other item or document", "beacon_item" }, { "Door", "beacon_door" },
    { "Ladder or stairs", "beacon_ladder" }, { "Item in a box", "beacon_crate" }, { "Breakable box, higher when above your view", "beacon_box" },
    { "Box breaks", "box_break" },
}
function M.guide()
    if native() == nil then
        speech.say("Sound engine not loaded, restart the game after updating the plugin", true)
        return
    end
    speech.say("Sound guide. Each sound is named, then played", true)
    local t = 2.0
    for _, g in ipairs(GUIDE) do
        local name, cue = g[1], g[2]
        M.after(t, function() speech.say(name, true) end)
        M.after(t + 1.6, function() M.play(cue, { pan = 0 }) end)
        t = t + 2.8
    end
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
