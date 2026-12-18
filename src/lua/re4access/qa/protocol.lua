-- Test bridge protocol: request validation and the command allowlist.
-- Local development only (scripts/dev_only.txt). See docs/qa/architecture.hu.md.
-- The command "act" is the only one that can send input; controller.lua decides.
local M = {}

M.VERSION = 1
M.MAX_AGE = 10       -- seconds a request stays valid
M.MAX_BYTES = 4096

local FIELDS = { protocol = true, session = true, id = true, created = true, command = true, params = true }

-- name -> function(ctx, params) returning the result table. ctx: { frame }.
M.COMMANDS = {
    ping = function(ctx) return { pong = true, frame = ctx.frame } end,
    state = function() return require("re4access.qa.observer").snapshot() end,
    events = function(_, params) return require("re4access.qa.events").since(params.since or 0) end,
    capabilities = function()
        local names = {}
        for name in pairs(M.COMMANDS) do names[#names + 1] = name end
        table.sort(names)
        local controller = require("re4access.qa.controller")
        local actions = {}
        for name in pairs(controller.PARAMS) do actions[#actions + 1] = name end
        table.sort(actions)
        return { mod_version = require("re4access.version"), commands = names, actions = actions,
            blocked = controller.blocked() }
    end,
    -- Speech and a log line, nothing else: it sends no input and changes no game state.
    announce = function(_, params)
        local ok, err = require("re4access.qa.status").announce(params.kind, params.text, params.result)
        if not ok then return { announced = false, reason = err } end
        return { announced = true }
    end,
    status_report = function() return require("re4access.qa.status").snapshot() end,
    act = function(_, params)
        local p = {}
        for k, v in pairs(params) do if k ~= "action" then p[k] = v end end
        return require("re4access.qa.controller").request(params.action, p)
    end,
}

-- true when the request can be answered at all (it names a session and an id).
function M.addressable(req)
    return type(req) == "table"
        and type(req.session) == "string" and #req.session <= 64 and req.session:match("^[%w_%-]+$") ~= nil
        and math.type(req.id) == "integer" and req.id > 0
end

-- Allowed parameters of a command; a command not listed takes none.
local PARAMS = {
    announce = {
        kind = function(v) return type(v) == "string" and require("re4access.qa.status").KINDS[v] ~= nil end,
        text = function(v) return type(v) == "string" and #v <= 400 end,
        result = function(v) return type(v) == "string" and require("re4access.qa.status").RESULTS[v] == true end,
    },
    events = { since = function(v) return math.type(v) == "integer" and v >= 0 end },
}

-- nil when the request is valid, else code, message.
function M.validate(req, now)
    for k in pairs(req) do
        if not FIELDS[k] then return "bad_request", "unknown field " .. tostring(k) end
    end
    if req.protocol ~= M.VERSION then return "bad_protocol", "expected " .. M.VERSION end
    if type(req.created) ~= "number" then return "bad_request", "created missing" end
    if math.abs(now - req.created) > M.MAX_AGE then return "stale", "request too old" end
    if type(req.command) ~= "string" or M.COMMANDS[req.command] == nil then
        return "unknown_command", tostring(req.command):sub(1, 40)
    end
    if req.command == "act" then return M.validate_action(req.params) end
    if req.params ~= nil then
        if type(req.params) ~= "table" then return "bad_params", "not an object" end
        for k, v in pairs(req.params) do
            local check = PARAMS[req.command] and PARAMS[req.command][k]
            if not (check and check(v)) then return "bad_params", tostring(k):sub(1, 40) end
        end
    end
    return nil
end

function M.validate_action(params)
    local controller = require("re4access.qa.controller")
    local checks = type(params) == "table" and controller.PARAMS[params.action]
    if not checks then return "bad_params", "unknown action" end
    for k, v in pairs(params) do
        if k ~= "action" and not (checks[k] and checks[k](v)) then return "bad_params", tostring(k):sub(1, 40) end
    end
    for k in pairs(checks) do
        if params[k] == nil and not controller.OPTIONAL[k] then return "bad_params", k .. " missing" end
    end
    return nil
end

function M.response(req, ok, body)
    local r = { protocol = M.VERSION, session = req.session, id = req.id, ok = ok }
    if ok then r.result = body else r.error = body end
    return r
end

-- The response to an addressable request.
function M.handle(req, now, ctx)
    local code, message = M.validate(req, now)
    if code then return M.response(req, false, { code = code, message = message }) end
    local ok, result, refusal, why = pcall(M.COMMANDS[req.command], ctx, req.params or {})
    if not ok then return M.response(req, false, { code = "internal", message = tostring(result) }) end
    if refusal then return M.response(req, false, { code = refusal, message = why }) end
    return M.response(req, true, result)
end

return M
