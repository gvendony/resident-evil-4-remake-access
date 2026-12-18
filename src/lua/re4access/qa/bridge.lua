-- Test bridge: JSON request and response files in reframework/data/re4access_qa/.
-- Off until switched on in the settings menu (Other, Test bridge).
-- Local development only (scripts/dev_only.txt).
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local protocol = require("re4access.qa.protocol")
require("re4access.qa.events").install()
local controller = require("re4access.qa.controller")
local status = require("re4access.qa.status")
local M = {}

local DIR = "re4access_qa/"
-- status.json is also the guard's heartbeat (it allows 1 s of silence).
local POLL_SECONDS, STATUS_SECONDS = 0.1, 0.25

-- Kept across hot reloads, so a request is not answered twice.
RE4ACCESS_QA_SEEN = RE4ACCESS_QA_SEEN or {}
local seen = RE4ACCESS_QA_SEEN   -- { session, id }

local frame = 0
local next_poll, next_status = 0, 0
local last_raw = nil
local was_on = false
local function enabled() return config.get("qa_enabled") == true end

local function write_status(on)
    json.dump_file(DIR .. "status.json", { protocol = protocol.VERSION, enabled = on, time = os.time(),
        frame = frame, last_id = seen.id or 0 })
end

local function poll()
    local ok, raw = pcall(fs.read, DIR .. "request.json")
    if not ok or type(raw) ~= "string" or raw == "" or raw == last_raw then return end
    last_raw = raw
    if #raw > protocol.MAX_BYTES then
        log.warn("qa: request too large, ignored")
        return
    end
    local req = json.load_file(DIR .. "request.json")
    if not protocol.addressable(req) then
        log.warn("qa: unreadable request, ignored")
        return
    end
    if req.session == seen.session and req.id <= seen.id then return end
    if req.session ~= seen.session then log.info("qa: session " .. req.session) end
    seen.session, seen.id = req.session, req.id
    local res = protocol.handle(req, os.time(), { frame = frame })
    json.dump_file(DIR .. "response.json", res)
    if not res.ok then
        log.warn("qa: request " .. req.id .. " refused: " .. res.error.code .. " " .. res.error.message)
    elseif req.command ~= "ping" and req.command ~= "events" then
        log.info("qa: request " .. req.id .. " " .. req.command)
    end
end

function M.on_unload() controller.on_unload() end

-- Test input starts switched off in every game session.
if not RE4ACCESS_QA_SESSION then
    RE4ACCESS_QA_SESSION = true
    if config.get("qa_test_input") then config.set("qa_test_input", false) end
    if config.get("qa_test_combat") then config.set("qa_test_combat", false) end
end

function M.on_frame()
    frame = frame + 1
    if not enabled() then
        if was_on then
            was_on = false
            controller.abort("test bridge switched off")
            write_status(false)
            log.info("qa: test bridge off")
        end
        return
    end
    if not was_on then
        was_on, next_status, next_poll = true, 0, 0
        log.info("qa: test bridge on")
    end
    controller.on_frame()
    status.on_frame()
    local t = clock.now()
    if t >= next_status then
        next_status = t + STATUS_SECONDS
        write_status(true)
    end
    if t >= next_poll then
        next_poll = t + POLL_SECONDS
        poll()
    end
end

pcall(function()
    require("re4access.settings_menu").register({
        category = "Other", key = "qa_enabled", name = "Test bridge", kind = "bool", default = false,
        desc = "Local testing only: lets the test client on this computer ask the mod questions. It sends no input." })
end)

pcall(function()
    require("re4access.settings_menu").register({
        category = "Other", key = "qa_test_input", name = "Test input", kind = "bool", default = false,
        desc = "Local testing only: lets the test client press keys, while its guard program is armed. Numpad Delete stops it. Off again at the next game start.",
        on_change = function(on) if not on then controller.abort("test input switched off") end end })
end)

pcall(function()
    require("re4access.settings_menu").register({
        category = "Other", key = "qa_test_combat", name = "Test combat", kind = "bool", default = false,
        desc = "Local testing only: lets the test client fight, with enemies near. It raises the weapon, aims with the head aim assist and fires. Needs Test input. Off again at the next game start.",
        on_change = function(on) if not on then controller.abort("test combat switched off") end end })
end)

return M
