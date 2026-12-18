-- Spoken and written status of a test run, so a blind tester can follow what the
-- test client does while the game stays in front. Local development only
-- (scripts/dev_only.txt does not list it: it is part of the test system).
--
-- It only speaks and writes. It sends no input and changes no game state. Speech
-- goes through speech.say (Tolk to NVDA, SAPI as the plugin's fallback), queued and
-- never interrupting, except when the tester asks for the status. Nothing here
-- depends on the game window having focus: the plugin's speech thread and the
-- file log work in the background.
--
-- The text comes from the test client, so it is shortened, stripped of control
-- characters and only ever spoken or written down. It is never run.
local config = require("re4access.config")
local speech = require("re4access.speech")
local events = require("re4access.qa.events")
local clock = require("re4access.clock")
local M = {}

local LOG_FILE = "re4access_qa/status_log.txt"
local MAX_TEXT, MAX_LINES, MAX_RESULTS = 140, 1000, 10
local ACTION_GAP = 4.0     -- seconds between two spoken action lines; the log keeps all of them

-- kind -> what is said before the text
M.KINDS = {
    started = "Test started. ",
    scenario = "Scenario: ",
    action = "Action: ",
    result = "Result: ",
    error = "Error: ",
    recovery = "Recovery: ",
    completed = "Test completed. ",
}
M.RESULTS = { pass = true, fail = true, not_run = true, not_verified = true, error = true, skipped = true }

-- Kept across hot reloads, like the event list.
RE4ACCESS_QA_STATUS = RE4ACCESS_QA_STATUS or { lines = {}, results = {}, counts = {}, running = false }
local store = RE4ACCESS_QA_STATUS
local last_action_spoken = -100

local function clean(text)
    text = tostring(text or ""):gsub("[%c]", " "):gsub("%s+", " ")
    text = text:match("^%s*(.-)%s*$")
    if #text > MAX_TEXT then text = text:sub(1, MAX_TEXT - 3) .. "..." end
    return text
end

local function write_line(kind, text)
    store.lines[#store.lines + 1] = os.date("%Y-%m-%d %H:%M:%S") .. " [" .. kind .. "] " .. text
    if #store.lines > MAX_LINES then table.remove(store.lines, 1) end
    pcall(fs.write, LOG_FILE, table.concat(store.lines, "\n") .. "\n")
end

local function counts_text()
    local c = store.counts
    local parts = {}
    for _, k in ipairs({ "pass", "fail", "error", "not_run", "not_verified", "skipped" }) do
        if (c[k] or 0) > 0 then parts[#parts + 1] = c[k] .. " " .. k:gsub("_", " ") end
    end
    return #parts > 0 and table.concat(parts, ", ") or "no results yet"
end

-- The messages use their own SAPI voice (config qa_voice, Noemi), so they are
-- never mistaken for the mod's speech through the screen reader.
-- Returns true when accepted. kind must be one of M.KINDS; result (for kind
-- "result") one of M.RESULTS.
function M.announce(kind, text, result)
    if M.KINDS[kind] == nil then return false, "unknown kind" end
    text = clean(text)
    if kind == "result" and not M.RESULTS[result] then return false, "unknown result" end
    if kind == "started" then
        store.running, store.counts, store.results = true, {}, {}
        store.scenario, store.action, store.started_at = nil, nil, os.time()
    elseif kind == "scenario" then
        store.scenario, store.action = text, nil
    elseif kind == "action" then
        store.action = text
    elseif kind == "result" then
        store.counts[result] = (store.counts[result] or 0) + 1
        store.results[#store.results + 1] = { scenario = store.scenario, result = result, text = text,
            time = os.date("%H:%M:%S") }
        if #store.results > MAX_RESULTS then table.remove(store.results, 1) end
    elseif kind == "error" then
        store.counts.errors = (store.counts.errors or 0) + 1
        store.last_error = text
    elseif kind == "completed" then
        store.running, store.scenario, store.action = false, nil, nil
    end
    local line = kind == "result" and (result:gsub("_", " ") .. ": " .. text) or text
    write_line(kind, line)
    pcall(events.record, { type = "status", kind = kind, text = line })
    if config.get("qa_announce") ~= false then
        local now = clock.now()
        if kind ~= "action" or now - last_action_spoken >= ACTION_GAP then
            if kind == "action" then last_action_spoken = now end
            local spoken = M.KINDS[kind] .. line
            if kind == "completed" then spoken = spoken .. " " .. counts_text() .. "." end
            speech.say_voice(spoken, config.get("qa_voice"), false)
        end
    end
    return true
end

-- What a tester hears on request.
function M.report()
    local parts = {}
    if store.running then
        parts[#parts + 1] = "A test is running."
        if store.scenario then parts[#parts + 1] = "Scenario: " .. store.scenario .. "." end
        if store.action then parts[#parts + 1] = "Action: " .. store.action .. "." end
    else
        parts[#parts + 1] = (#store.results > 0) and "No test is running." or "No test has run yet."
    end
    if #store.results > 0 then
        parts[#parts + 1] = "Results so far: " .. counts_text() .. "."
        local last = store.results[#store.results]
        parts[#parts + 1] = "Latest: " .. (last.scenario or "unnamed") .. ", " .. last.result:gsub("_", " ") .. "."
    end
    if store.last_error then parts[#parts + 1] = "Last error: " .. store.last_error .. "." end
    return table.concat(parts, " ")
end

function M.speak_report()
    speech.say_voice(M.report(), config.get("qa_voice"), true)
end

-- For the bridge command status_report.
function M.snapshot()
    local recent = {}
    for i = math.max(1, #store.lines - 9), #store.lines do recent[#recent + 1] = store.lines[i] end
    return { running = store.running == true, scenario = store.scenario, action = store.action,
        counts = store.counts, results = store.results, last_error = store.last_error,
        log_file = LOG_FILE, recent_log = recent, spoken = M.report() }
end

-- The tester's key: reads the status aloud. Edge detected; F-keys and letters only.
local down = false
local function vk_of(name)
    if type(name) ~= "string" then return nil end
    if #name == 1 and name:match("%a") then return name:upper():byte() end
    local f = tonumber(name:match("^F(%d+)$"))
    if f and f >= 1 and f <= 12 then return 0x70 + f - 1 end
    return nil
end

function M.on_frame()
    local vk = vk_of(config.get("qa_status_key"))
    if vk == nil then down = false return end
    local d = reframework:is_key_down(vk) == true
    if d and not down then M.speak_report() end
    down = d
end

pcall(function()
    local menu = require("re4access.settings_menu")
    menu.register({ category = "Other", key = "qa_announce", name = "Test announcements", kind = "bool", default = true,
        desc = "Local testing only: speaks what the test client does, in short messages: started, scenario, action, result, error, completed. The full list is also in the file status_log.txt in the re4access_qa data folder." })
    menu.register({ category = "Other", name = "Test status", kind = "action",
        desc = "Local testing only: says what the test is doing and the latest results. The same as the status key.",
        run = function() M.speak_report() end })
end)

return M
