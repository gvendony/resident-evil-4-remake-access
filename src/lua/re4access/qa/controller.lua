-- Test actions: a fixed list of bounded inputs, one at a time.
-- An action runs only while all of these hold, checked every frame: the Test
-- input setting is on (only the user can switch it), the guard program is
-- alive and armed, the game is in the foreground, and the user touches none of
-- the movement keys. Otherwise everything is released at once.
-- Local development only. See docs/qa/architecture.hu.md.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local events = require("re4access.qa.events")
local M = {}

local GUARD_FILE = "re4access_qa/guard.json"
local GUARD_SILENCE = 1.0     -- seconds without a new beat: the guard is gone
local TAP_FRAMES = 4
local MAX_MOVE_MS, MAX_WALK_S = 3000, 8

local MOVE = { forward = 0x57, back = 0x53, left = 0x41, right = 0x44 }
local VK_SHIFT = 0xA0
local BUTTONS = {
    interact = 0x46, confirm = 0x0D, cancel = 0x1B, up = 0x26, down = 0x28, left = 0x25, right = 0x27,
    inventory = 0x09, map = 0x56, reload = 0x52, crouch = 0x45, quickturn = 0x51,
}
local USER_KEYS = { 0x57, 0x41, 0x53, 0x44, 0x20, 0x1B, 0x25, 0x26, 0x27, 0x28 }
local TARGET_KINDS = { Objective = true, Door = true, Item = true, Object = true, Ladder = true,
    Document = true, Person = true }

local guard = { beat = nil, seen = -100, state = nil, reason = nil }
local job = nil       -- the running action
local next_id = 0

local function native() return re4access_speech end

local function send(vk, down)
    local n = native()
    if n and n.key_event then return n.key_event(vk, down) end
end

local function menu_open()
    local m = package.loaded["re4access.menu_reader"]
    return RE4ACCESS_LIST_OPEN == true or (m ~= nil and m.menu_active and m.menu_active()) == true
end

local function where()
    local ok, v = pcall(function()
        local p = sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
        return { x = p.x, y = p.y, z = p.z }
    end)
    return ok and v or nil
end

local function read_guard()
    local g = json.load_file(GUARD_FILE)
    if type(g) ~= "table" or g.beat == nil then return end
    -- The first beat read proves nothing: the file may be left over.
    if guard.beat ~= nil and g.beat ~= guard.beat then guard.seen = clock.now() end
    guard.beat, guard.reason = g.beat, g.reason
    local was = guard.state
    guard.state = g.state
    if g.state == "stopped" and was == "armed" then
        require("re4access.speech").say("Test input stopped", true)
        log.info("qa: guard stopped: " .. tostring(g.reason))
    end
end

local function guard_ready()
    return guard.state == "armed" and clock.now() - guard.seen <= GUARD_SILENCE
end

-- Why no input may be sent now, or nil.
function M.blocked()
    if config.get("qa_test_input") ~= true then return "test input is off in the settings menu" end
    if not guard_ready() then return "the guard is not armed" end
    local n = native()
    if not (n and n.is_foreground and n.is_foreground()) then return "the game is not in the foreground" end
    if n.physical_key_down then
        for _, k in ipairs(USER_KEYS) do
            if n.physical_key_down(k) then return "the user is at the keys" end
        end
    end
    return nil
end

local function release()
    if job == nil then return end
    for vk in pairs(job.held) do pcall(send, vk, false) end
    job.held = {}
    if job.kind == "look" then
        local camera = package.loaded["re4access.camera"]
        if camera and camera.cancel then camera.cancel() end
    elseif job.kind == "walk" then
        local walk = package.loaded["re4access.autowalk"]
        if walk and walk.active() then walk.on_unload() end
    end
end

local function finish(result, reason)
    if job == nil then return end
    release()
    local before, after, moved = job.before, where(), nil
    if before and after then
        moved = math.floor(math.sqrt((after.x - before.x) ^ 2 + (after.z - before.z) ^ 2) * 100 + 0.5) / 100
    end
    events.record({ type = "action", id = job.id, action = job.kind, result = result, reason = reason,
        moved = moved, menu_open = menu_open() })
    log.info(string.format("qa: action %d %s %s%s", job.id, job.kind, result, reason and (": " .. reason) or ""))
    job = nil
end

function M.abort(reason) finish("aborted", reason or "stopped") end

local function hold(vk)
    job.held[vk] = true
    send(vk, true)
end

-- Each starter returns nil, or why it cannot start.
local START = {
    move = function(p)
        if menu_open() then return "a menu is open" end
        job.until_t = clock.now() + p.ms / 1000
        hold(MOVE[p.direction])
        if p.run then hold(VK_SHIFT) end
    end,
    press = function(p)
        local menu = menu_open()
        -- Choosing in a menu can sell, use or overwrite a save.
        if p.button == "confirm" and p.authorized ~= true then return "confirm needs authorized = true" end
        if p.button == "interact" and menu then return "interact is not pressed in a menu" end
        job.frames = TAP_FRAMES
        hold(BUTTONS[p.button])
    end,
    look = function(p)
        if menu_open() then return "a menu is open" end
        if not require("re4access.camera").turn_by(p.degrees) then return "the camera cannot turn now" end
        job.until_t = clock.now() + 6
    end,
    walk = function(p)
        if menu_open() then return "a menu is open" end
        local target = require("re4access.orientation").selected_target()
        if target == nil then return "no target selected" end
        if not require("re4access.autowalk").start_to(target) then return "auto walk cannot start" end
        job.until_t = clock.now() + p.seconds
    end,
}

local function integer(v, lo, hi) return math.type(v) == "integer" and v >= lo and v <= hi end

-- kind -> { param -> check }, every parameter required unless listed in OPTIONAL.
M.PARAMS = {
    move = { direction = function(v) return MOVE[v] ~= nil end, ms = function(v) return integer(v, 50, MAX_MOVE_MS) end,
        run = function(v) return type(v) == "boolean" end },
    press = { button = function(v) return BUTTONS[v] ~= nil end,
        authorized = function(v) return type(v) == "boolean" end },
    look = { degrees = function(v) return type(v) == "number" and math.abs(v) >= 1 and math.abs(v) <= 180 end },
    walk = { seconds = function(v) return integer(v, 1, MAX_WALK_S) end },
    select = { kind = function(v) return TARGET_KINDS[v] == true end, index = function(v) return integer(v, 1, 30) end },
    stop = {},
}
M.OPTIONAL = { run = true, authorized = true }

-- Returns result, or nil, code, message.
function M.request(kind, p)
    if kind == "stop" then
        local was = job ~= nil
        M.abort("stop command")
        return { stopped = was }
    end
    if kind == "select" then
        -- Sends nothing: only marks which map point the walk leads to.
        if config.get("qa_test_input") ~= true then return nil, "refused", "test input is off in the settings menu" end
        local o = require("re4access.orientation")
        local pt = o.points_of({ p.kind }, 120)[p.index]
        if pt == nil then return nil, "refused", "no such target" end
        o.set_target(pt)
        log.info("qa: target selected: " .. pt.name)
        return { name = pt.name, kind = pt.kind }
    end
    if job then return nil, "busy", "action " .. job.id .. " is still running" end
    local why = M.blocked()
    if why then return nil, "refused", why end
    next_id = next_id + 1
    job = { id = next_id, kind = kind, held = {}, before = where() }
    local ok, problem = pcall(START[kind], p)
    if not ok then
        M.abort("error")
        return nil, "internal", tostring(problem)
    end
    if problem then
        release()
        job = nil
        return nil, "refused", problem
    end
    log.info("qa: action " .. next_id .. " " .. kind .. " started")
    return { action_id = next_id }
end

local function step()
    local why = M.blocked()
    -- A press of Escape or an arrow by the action itself is not the user.
    if why then return finish("aborted", why) end
    if job.kind == "press" then
        job.frames = job.frames - 1
        if job.frames <= 0 then finish("done") end
    elseif job.kind == "move" then
        if menu_open() then return finish("aborted", "a menu opened") end
        if clock.now() >= job.until_t then finish("done") end
    elseif job.kind == "look" then
        if not require("re4access.camera").busy() then return finish("done") end
        if clock.now() >= job.until_t then finish("aborted", "the turn did not finish") end
    elseif job.kind == "walk" then
        if not require("re4access.autowalk").active() then return finish("done", "auto walk ended") end
        if clock.now() >= job.until_t then finish("done", "time limit") end
    end
end

function M.on_frame()
    pcall(read_guard)
    if job == nil then return end
    local ok, err = pcall(step)
    if not ok then finish("aborted", tostring(err)) end
end

return M
