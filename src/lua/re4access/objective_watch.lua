-- Says it when a new objective appears (config objective_announce, default on).
-- Asked for 2026-12-19: after the village fight the game said "Head for the lake",
-- "Map Updated", "Open Map" - the map holds the new destination, and a blind player
-- cannot read it. This watches the objective text (Gui_ui2170) and the objective
-- map markers (orientation.lua) and speaks the new one with distance and direction.
-- O (orientation.lua) still repeats the current objective on request.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local speech = require("re4access.speech")
local M = {}

local CHECK_EVERY = 1.0
local SETTLE = 1.5        -- text and marker arrive a moment apart: wait for both

local last_check = -10
local seen            -- signature of the objective we have announced
local pending, pending_since

-- Pure: the signature of an objective, from its text and marker keys/positions.
function M.signature(text, markers)
    local parts = { text or "" }
    for _, m in ipairs(markers or {}) do
        parts[#parts + 1] = string.format("%s@%d,%d", tostring(m.key), math.floor((m.pos.x or 0) + 0.5), math.floor((m.pos.z or 0) + 0.5))
    end
    return table.concat(parts, "|")
end

-- Pure: the sentence to speak.
function M.sentence(text, described)
    local out = {}
    if text and text ~= "" then out[#out + 1] = "New objective: " .. text .. "." end
    if described and described ~= "" then out[#out + 1] = described .. "." end
    if #out == 0 then return nil end
    if not (text and text ~= "") then out[1] = "New objective marker: " .. out[1] end
    return table.concat(out, " ")
end

function M.on_frame()
    if config.get("objective_announce") == false then return end
    local now = clock.now()
    if now - last_check < CHECK_EVERY then return end
    last_check = now
    local orientation = require("re4access.orientation")
    local ok, err = pcall(function()
        local text = orientation.objective_text()
        local markers = orientation.points_of({ "Objective" }, 100000, false)
        local sig = M.signature(text, markers)
        if text == nil and #markers == 0 then return end   -- nothing shown yet (title, loading)
        if seen == nil then
            seen = sig                                     -- the objective we start with is not new
            return
        end
        if sig == seen then pending = nil return end
        if sig ~= pending then pending, pending_since = sig, now return end
        if now - pending_since < SETTLE then return end
        seen, pending = sig, nil
        local described = markers[1] and orientation.describe(markers[1]) or nil
        local line = M.sentence(text, described)
        if line then
            log.info("objective: " .. line)
            speech.say(line, true)
        end
    end)
    if not ok then log.warn("objective_watch: " .. tostring(err)) end
end

return M
