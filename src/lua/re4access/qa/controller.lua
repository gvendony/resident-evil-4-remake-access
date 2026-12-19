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
local FOLLOW_TAP_S = 1.0   -- seconds between taps of the navigation key while following
local MAX_MOVE_MS, MAX_WALK_S, MAX_SHOOT_S = 3000, 8, 6
local VK_HOLD, VK_SHOT = 0xA3, 0xA1     -- Right Ctrl raises the weapon, Right Shift fires
local FOCUS, HIT_WAIT, SHOOT_RANGE = 0.6, 0.7, 25

local MOVE = { forward = 0x57, back = 0x53, left = 0x41, right = 0x44 }
local VK_SHIFT = 0xA0
local VK_INTERACT = 0x46     -- F, only through open_door (never through press: F also decides in menus)
local DOOR_RANGE, DOOR_PROMPT_S, DOOR_LOCKED_S = 3.0, 8.0, 30.0
local VK_ENTER = 0x0D       -- Enter, only through use_key (the key item list: select the key, then "Use")
local USE_KEY_RANGE, USE_KEY_HINT_S = 5.0, 25.0
local MENU_SPEECH_S = 30.0   -- an act takes several seconds to arm
local MENU_CONFIRM_FORBIDDEN = { "quit", "exit", "title", "load", "save", "delete", "erase", "new game", "continue", "restart", "retry", "yes", "reset" }
local USE_KEY_WAITS = { 1.2, 0.8, 0.8 }   -- seconds after F (the list opens), after the first Enter, after the second
local BUTTONS = {
    cancel = 0x1B, up = 0x26, down = 0x28, left = 0x25, right = 0x27,
    inventory = 0x09, map = 0x56, reload = 0x52, crouch = 0x45, quickturn = 0x51,
}
-- Not here on purpose: Enter and F. In a menu they choose (the game's Decide
-- keys are Space, F and Enter), which can sell, use or overwrite a save, and
-- the mod cannot always tell a menu from a prompt. A client cannot authorise
-- them: nothing the client sends proves that the user agreed.
-- The mod's own navigation keys, as the user has bound them (config names):
-- a letter or F1-F12. The test presses the key, so the binding is tested too.
local NAV_KEYS = { face = "target_face_key", follow = "target_face_key" }
local function nav_vk(which)
    local name = config.get(NAV_KEYS[which])
    if type(name) ~= "string" then return nil end
    if #name == 1 and name:match("%a") then return name:upper():byte() end
    local f = name:match("^F(%d+)$")
    if f and tonumber(f) >= 1 and tonumber(f) <= 12 then return 0x70 + tonumber(f) - 1 end
    return nil
end

local USER_KEYS = { 0x57, 0x41, 0x53, 0x44, 0x20, 0x1B, 0x25, 0x26, 0x27, 0x28 }
local ENEMY_BLOCK = 20     -- metres: no test input with an enemy this near
local TARGET_KINDS = { Objective = true, Door = true, Item = true, Object = true, Ladder = true,
    Document = true, Person = true }

-- Automatic features that send keys or move the camera by themselves. While a
-- test session runs they are paused through a temporary hold on the setting
-- (config.hold: in memory only, the user's file is never written), announced
-- once, and given back when the session ends, the guard stops, the script
-- reloads or the user opens the mod's settings menu.
-- The automatic quick time events are NOT paused: they answer a grab or a
-- prompt the player could die in. A test never runs through one; it stops
-- instead (see enemy_near and grabbed in M.blocked).
local PAUSE = {
    { key = "auto_pickup", name = "auto pick up" },
    { key = "aim_assist_head", name = "head aim assist" },
    { key = "combat_autopilot", name = "combat autopilot" },
}
local THREAT_QUIET = 3.0
local threat_at = -100
local paused = nil       -- names of the features paused now, or nil
local announced = false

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

-- Distance of the nearest live enemy within ENEMY_BLOCK, or nil. Read at most
-- four times a second.
local enemy_cache = { t = -1, d = nil }
-- The user has switched on "Test combat": fights are allowed, with the
-- weapon raised and fired by the test (the combat autopilot stays off).
local function combat_on() return config.stored("qa_test_combat") == true end

local function enemy_near()
    local now = clock.now()
    if now - enemy_cache.t < 0.25 then return enemy_cache.d end
    enemy_cache.t, enemy_cache.d = now, nil
    pcall(function()
        local p = where()
        if p == nil then return end
        for _, e in ipairs(require("re4access.enemies").live()) do
            local d = math.sqrt((e.pos.x - p.x) ^ 2 + (e.pos.z - p.z) ^ 2)
            if d < ENEMY_BLOCK and (enemy_cache.d == nil or d < enemy_cache.d) then enemy_cache.d = d end
        end
    end)
    return enemy_cache.d
end

local function grabbed()
    local q = package.loaded["re4access.qte"]
    return q ~= nil and q.grabbed ~= nil and q.grabbed() == true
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
-- REFramework's own overlay takes keys the game needs (the arrows of the camera turn
-- among them, observed 2026-12-18 in the first autonomous session: W walked, the
-- turns never finished). While it is drawn no test input is sent.
local function reframework_ui()
    local ok, open = pcall(function() return reframework:is_drawing_ui() end)
    return ok and open == true
end

function M.blocked()
    if config.get("qa_test_input") ~= true then return "test input is off in the settings menu" end
    if not guard_ready() then return "the guard is not armed" end
    local d = not combat_on() and enemy_near()
    if d then return string.format("an enemy is %.0f m away", d) end
    if grabbed() then return "a grab or quick time event is happening" end
    local n = native()
    if not (n and n.is_foreground and n.is_foreground()) then return "the game is not in the foreground" end
    if reframework_ui() then return "the REFramework menu is open and takes keys: close it with Insert" end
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
    elseif job.kind == "shoot" and job.target then
        local aim = package.loaded["re4access.aim_assist"]
        -- Only the target this action set: a queue the user chose stays.
        if aim and aim.queue_size() == 1 and aim.in_queue(job.target) == 1 then aim.set_queue({}) end
    end
end

local function finish(result, reason)
    if job == nil then return end
    release()
    local before, after, moved = job.before, where(), nil
    if before and after then
        moved = math.floor(math.sqrt((after.x - before.x) ^ 2 + (after.z - before.z) ^ 2) * 100 + 0.5) / 100
    end
    -- Whatever fails below, the action ends: it must never stay "busy".
    local id, kind, extra = job.id, job.kind, job.extra
    job = nil
    pcall(function()
        local e = { type = "action", id = id, action = kind, result = result, reason = reason,
            moved = moved, menu_open = menu_open() }
        for k, v in pairs(extra or {}) do e[k] = v end
        events.record(e)
        log.info(string.format("qa: action %d %s %s%s", id, kind, result, reason and (": " .. reason) or ""))
    end)
    -- A tester following by ear must hear that input stopped, and why.
    if result ~= "done" then
        pcall(function()
            require("re4access.qa.status").announce("error",
                string.format("%s %s%s", kind, result, reason and (": " .. reason) or ""))
        end)
    end
end

function M.abort(reason) finish("aborted", reason or "stopped") end

-- Names of the features the test has paused (empty when none).
function M.paused() return paused or {} end

local function pause_features()
    if paused ~= nil then return end
    paused = {}
    for _, f in ipairs(PAUSE) do
        if config.stored(f.key) == true then
            config.hold("qa", f.key, false)
            paused[#paused + 1] = f.name
        end
    end
    if #paused > 0 then
        local text = table.concat(paused, ", ")
        log.info("qa: paused for the test: " .. text)
        events.record({ type = "qa_paused", features = paused })
        if not announced then
            announced = true
            require("re4access.speech").say("Test input on. Paused during the test: " .. text, true)
        end
    end
end

local function restore_features(quiet)
    if paused == nil then return end
    config.release("qa")
    local count = #paused
    paused = nil
    if count > 0 then
        log.info("qa: automatic features given back as the user set them")
        events.record({ type = "qa_restored" })
        if not quiet then require("re4access.speech").say("Test input off. Automatic features are back.", true) end
    end
    if not quiet then announced = false end
end

-- Everything the test changed, undone.
function M.on_unload()
    M.abort("scripts reloaded")
    restore_features(true)
end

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
        local vk = p.button == "face" and nav_vk("face") or BUTTONS[p.button]
        if vk == nil then return "that key is not bound in the mod's settings" end
        job.frames = TAP_FRAMES
        hold(vk)
    end,
    -- The mod's own navigation, used as a player uses it: the follow key held
    -- (the camera follows the path) and forward held. No auto walk.
    follow = function(p)
        if menu_open() then return "a menu is open" end
        local vk = nav_vk("follow")
        if vk == nil then return "the follow key is not bound in the mod's settings" end
        job.until_t = clock.now() + p.seconds
        -- The follow key is TAPPED about once a second, as a player does, so the
        -- character is turned toward the path again and again while forward is held.
        job.nav_vk, job.tap_left, job.next_tap = vk, TAP_FRAMES, clock.now() + FOLLOW_TAP_S
        hold(vk)
        hold(MOVE.forward)
    end,
    -- Opens the door the player stands at. F is also "Decide" in menus, so it is
    -- sent only here, with every condition below; press cannot send it.
    open_door = function()
        if menu_open() then return "a menu is open" end
        local target = require("re4access.orientation").selected_target()
        if target == nil or target.kind ~= "Door" or target.pos == nil then return "the selected target is not a door" end
        local pos = where()
        if pos == nil then return "no player" end
        local d = math.sqrt((target.pos.x - pos.x) ^ 2 + (target.pos.z - pos.z) ^ 2)
        if d > DOOR_RANGE then return string.format("the door is %.1f m away, more than %.0f m", d, DOOR_RANGE) end
        -- A lock is no reason to refuse: with the key in the bag, F opens the door.
        -- Without it F only opens the key item list, which the client closes with
        -- Escape. What the mod knows about the lock goes into the result.
        local okl, lock, needs = pcall(function() return require("re4access.interact").lock_near(target.pos, 2.5) end)
        local said_locked = false
        -- The game offered it: the mod read the prompt ("F or Enter") a moment ago.
        local prompted, now = false, clock.now()
        for i = #RE4ACCESS_QA_EVENTS.list, 1, -1 do
            local e = RE4ACCESS_QA_EVENTS.list[i]
            if now - e.t > DOOR_LOCKED_S then break end
            if e.type == "speech" and type(e.text) == "string" then
                if e.text:lower():find("locked", 1, true) then said_locked = true end
                if now - e.t <= DOOR_PROMPT_S and e.text:match("^F or Enter") then prompted = true end
            end
        end
        if not prompted then return "the game is not offering to open a door (no \"F or Enter\" prompt)" end
        job.extra = { door = target.name, distance = math.floor(d * 10 + 0.5) / 10,
            lock_data = (okl and lock) and (needs and tostring(needs) or true) or nil,
            said_locked = said_locked or nil }
        pcall(function() require("re4access.qa.status").announce("action", "opening the door") end)
        job.frames = TAP_FRAMES
        hold(VK_INTERACT)
    end,
    -- A door that takes a key from the bag: F opens the key item list, Enter selects the
    -- key, Enter again chooses "Use". The mod must have said so a moment ago ("press F, then
    -- Enter twice to use the ... Key"), a door must be the selected target, and the player
    -- must stand at it. Enter is sent nowhere else.
    use_key = function()
        if menu_open() then return "a menu is open" end
        local target = require("re4access.orientation").selected_target()
        if target == nil or target.kind ~= "Door" or target.pos == nil then return "the selected target is not a door" end
        local pos = where()
        if pos == nil then return "no player" end
        local d = math.sqrt((target.pos.x - pos.x) ^ 2 + (target.pos.z - pos.z) ^ 2)
        if d > USE_KEY_RANGE then return string.format("the door is %.1f m away, more than %.0f m", d, USE_KEY_RANGE) end
        local hinted, now = false, clock.now()
        for i = #RE4ACCESS_QA_EVENTS.list, 1, -1 do
            local e = RE4ACCESS_QA_EVENTS.list[i]
            if now - e.t > USE_KEY_HINT_S then break end
            if e.type == "speech" and type(e.text) == "string" and e.text:find("Enter", 1, true)
                and e.text:find("Key", 1, true) then hinted = true; break end
        end
        if not hinted then return "the mod did not say a key is used here (no \"press F, then Enter\" hint)" end
        job.extra = { door = target.name, distance = math.floor(d * 10 + 0.5) / 10 }
        pcall(function() require("re4access.qa.status").announce("action", "using the key on the door") end)
        job.seq, job.i, job.frames = { VK_INTERACT, VK_ENTER, VK_ENTER }, 1, TAP_FRAMES
        hold(VK_INTERACT)
    end,
    -- The route guide names a place where F does something that is part of the way on:
    -- "Here: Curtain in the basement: press F to push it aside". F is sent once, only when the
    -- mod said exactly that a moment ago and no menu is open. Items ("press F to pick it up")
    -- are not covered: the automatic pickup does that.
    interact_here = function()
        if menu_open() then return "a menu is open" end
        local hint, now = nil, clock.now()
        for i = #RE4ACCESS_QA_EVENTS.list, 1, -1 do
            local e = RE4ACCESS_QA_EVENTS.list[i]
            if now - e.t > DOOR_PROMPT_S then break end
            if e.type == "speech" and type(e.text) == "string" and e.text:match("^Here: ")
                and (e.text:find("press F to push", 1, true) or e.text:find("press F to open", 1, true)) then
                hint = e.text; break
            end
        end
        if hint == nil then return "the mod did not say that F does something here (no \"Here: ... press F to push/open\" line)" end
        job.extra = { hint = hint:sub(1, 120), cutscene = hint:find("cutscene follows", 1, true) ~= nil }
        pcall(function() require("re4access.qa.status").announce("action", "pressing F here") end)
        job.frames = TAP_FRAMES
        hold(VK_INTERACT)
    end,
    -- Enter in a menu, for settings such as the brightness. A menu must be open, and the item the
    -- mod has just spoken must contain the text the caller expects (so the caller knows what
    -- it confirms). Items that leave the game, load or erase are refused by name.
    menu_confirm = function(p)
        if not menu_open() then return "no menu is open" end
        local want = p.expect:lower()
        for _, bad in ipairs(MENU_CONFIRM_FORBIDDEN) do
            if want:find(bad, 1, true) then return "that menu item is not confirmed by the test: " .. bad end
        end
        local heard, now = nil, clock.now()
        for i = #RE4ACCESS_QA_EVENTS.list, 1, -1 do
            local e = RE4ACCESS_QA_EVENTS.list[i]
            if now - e.t > MENU_SPEECH_S then break end
            -- the test system's own announcements are not menu items
            if e.type == "speech" and type(e.text) == "string" and not e.text:match("^Test input")
                and not e.text:match("^%u%l+: ") then heard = e.text; break end
        end
        if heard == nil then return "the mod has not spoken a menu item lately" end
        local h = heard:lower()
        if not h:find(want, 1, true) then return "the item is \"" .. heard:sub(1, 60) .. "\", not what was expected" end
        for _, bad in ipairs(MENU_CONFIRM_FORBIDDEN) do
            if h:find(bad, 1, true) then return "that menu item is not confirmed by the test: " .. bad end
        end
        job.extra = { item = heard:sub(1, 80) }
        job.frames = TAP_FRAMES
        hold(VK_ENTER)
    end,
    shoot = function(p)
        if not combat_on() then return "test combat is off in the settings menu" end
        if menu_open() then return "a menu is open" end
        local w = require("re4access.weapons").current()
        if not (w and w.capacity and w.capacity > 0) then return "no gun in hand" end
        if not (w.loaded and w.loaded > 0) then return "the gun is empty" end
        local pos = where()
        if pos == nil then return "no player" end
        local enemies, best, best_d = require("re4access.enemies"), nil, nil
        for _, e in ipairs(enemies.live()) do
            local d = math.sqrt((e.pos.x - pos.x) ^ 2 + (e.pos.z - pos.z) ^ 2)
            if d <= SHOOT_RANGE and math.abs(e.pos.y - pos.y) < 3 and enemies.visible(e.ctx) ~= false
                and (best_d == nil or d < best_d) then best, best_d = e, d end
        end
        if best == nil then return "no enemy in sight within " .. SHOOT_RANGE .. " m" end
        -- The aim assist has one target list: the user's own choice is not replaced.
        if require("re4access.aim_assist").queue_size() > 0 then return "a target list is set; clear it first" end
        job.target, job.phase, job.t0 = best.ctx, "aim", clock.now()
        job.until_t = job.t0 + p.seconds
        job.offset, job.settle = p.offset or 0.10, p.settle or 0.25
        job.extra = { distance = math.floor(best_d * 10 + 0.5) / 10, weapon = w.name, ammo_before = w.loaded,
            offset_limit = job.offset, settle = job.settle, fired = false }
        hold(VK_HOLD)
        require("re4access.aim_assist").set_queue({ best.ctx })
    end,
    look = function(p)
        if menu_open() then return "a menu is open" end
        if not require("re4access.camera").turn_by(p.degrees) then return "the camera cannot turn now" end
        job.until_t = clock.now() + 6
    end,
    -- Levels the view (the mod's own camera_level): the camera can end up looking at the floor.
    level_view = function()
        if menu_open() then return "a menu is open" end
        if not require("re4access.camera").level_view() then return "the camera cannot be levelled now" end
        job.kind = "look"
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
    move = { direction = function(v) return type(v) == "string" and MOVE[v] ~= nil end, ms = function(v) return integer(v, 50, MAX_MOVE_MS) end,
        run = function(v) return type(v) == "boolean" end },
    press = { button = function(v) return type(v) == "string" and (BUTTONS[v] ~= nil or v == "face") end },
    follow = { seconds = function(v) return integer(v, 1, MAX_WALK_S) end },
    look = { degrees = function(v) return type(v) == "number" and math.abs(v) >= 1 and math.abs(v) <= 180 end },
    walk = { seconds = function(v) return integer(v, 1, MAX_WALK_S) end },
    select = { kind = function(v) return type(v) == "string" and TARGET_KINDS[v] == true end, index = function(v) return integer(v, 1, 30) end },
    shoot = { seconds = function(v) return integer(v, 1, MAX_SHOOT_S) end,
        offset = function(v) return type(v) == "number" and v >= 0.02 and v <= 0.5 end,
        settle = function(v) return type(v) == "number" and v >= 0.1 and v <= 1.0 end },
    open_door = {},
    use_key = {},
    interact_here = {},
    level_view = {},
    menu_confirm = { expect = function(v) return type(v) == "string" and #v >= 3 and #v <= 40 end },
    stop = {},
}
M.OPTIONAL = { run = true, offset = true, settle = true }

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

local function hp_of(ctx)
    local ok, v = pcall(function() return ctx:call("get_HitPoint"):call("get_CurrentHitPoint") end)
    if ok and type(v) == "number" then return v end
    return nil
end

local function loaded_now()
    local ok, w = pcall(function() return require("re4access.weapons").current() end)
    return ok and w and w.loaded or nil
end

-- Raise, wait for a steady aim on the head, fire once, look at what happened.
-- The thresholds are the caller's (offset in metres, settle in seconds): the
-- data it returns is what the aim can be calibrated with.
function M.shoot_step()
    local now = clock.now()
    local aim = require("re4access.aim_assist")
    local x = job.extra
    if menu_open() then return finish("aborted", "a menu opened") end
    if job.phase == "aim" then
        if not hp_of(job.target) then return finish("done", "the enemy is gone") end
        local fresh = aim.aim_error_t and now - aim.aim_error_t < 0.2 and not aim.aim_blocked
            and (aim.is_aiming == nil or aim.is_aiming())
        if fresh and aim.aim_offset and aim.aim_offset <= job.offset then
            job.steady = job.steady or now
        else
            job.steady = nil
        end
        if job.steady and now - job.steady >= job.settle and now - job.t0 >= FOCUS then
            x.offset_at_fire, x.aim_error_at_fire = aim.aim_offset, aim.aim_error
            x.distance_at_fire, x.hp_before = aim.aim_dist, hp_of(job.target)
            x.seconds_to_fire = math.floor((now - job.t0) * 100 + 0.5) / 100
            x.fired = true
            send(VK_SHOT, true)
            job.held[VK_SHOT] = true
            job.phase, job.frames, job.watch_until = "fired", TAP_FRAMES, now + HIT_WAIT
        elseif now >= job.until_t then
            x.best_offset = aim.aim_offset
            finish("done", "no steady aim in time")
        end
    elseif job.phase == "fired" then
        job.frames = job.frames - 1
        if job.frames == 0 then
            send(VK_SHOT, false)
            job.held[VK_SHOT] = nil
        end
        if now >= job.watch_until then
            local hp, ammo = hp_of(job.target), loaded_now()
            x.hp_after, x.ammo_after = hp, ammo
            local dropped = hp ~= nil and x.hp_before ~= nil and hp < x.hp_before
            local round = ammo ~= nil and x.ammo_before ~= nil and ammo < x.ammo_before
            -- The same evidence as the combat autopilot: damage and a round gone.
            x.outcome = (hp == nil and "uncertain, the enemy can no longer be read")
                or (dropped and round and "hit")
                or (dropped and "uncertain, no round seen leaving")
                or (round and "missed, no damage seen") or "uncertain, nothing seen"
            finish("done")
        end
    end
end

local function step()
    local why = M.blocked()
    -- A press of Escape or an arrow by the action itself is not the user.
    if why then return finish("aborted", why) end
    if job.kind == "press" or job.kind == "open_door" or job.kind == "interact_here" or job.kind == "menu_confirm" then
        job.frames = job.frames - 1
        if job.frames <= 0 then finish("done") end
    elseif job.kind == "use_key" then
        if job.frames and job.frames > 0 then
            job.frames = job.frames - 1
            if job.frames == 0 then
                for vk in pairs(job.held) do send(vk, false) end
                job.held = {}
                job.wait_until = clock.now() + USE_KEY_WAITS[job.i]
            end
        elseif clock.now() >= job.wait_until then
            job.i = job.i + 1
            if job.i > #job.seq then return finish("done") end
            job.frames = TAP_FRAMES
            hold(job.seq[job.i])
        end
    elseif job.kind == "move" then
        if menu_open() then return finish("aborted", "a menu opened") end
        if clock.now() >= job.until_t then finish("done") end
    elseif job.kind == "look" then
        if not require("re4access.camera").busy() then return finish("done") end
        if clock.now() >= job.until_t then finish("aborted", "the turn did not finish") end
    elseif job.kind == "walk" then
        if not require("re4access.autowalk").active() then return finish("done", "auto walk ended") end
        if clock.now() >= job.until_t then finish("done", "time limit") end
    elseif job.kind == "follow" then
        if menu_open() then return finish("aborted", "a menu opened") end
        if clock.now() >= job.until_t then return finish("done") end
        if job.tap_left and job.tap_left > 0 then
            job.tap_left = job.tap_left - 1
            if job.tap_left == 0 then
                job.held[job.nav_vk] = nil
                send(job.nav_vk, false)
            end
        elseif clock.now() >= job.next_tap then
            job.tap_left, job.next_tap = TAP_FRAMES, clock.now() + FOLLOW_TAP_S
            hold(job.nav_vk)
        end
    elseif job.kind == "shoot" then
        M.shoot_step()
    end
end

function M.on_frame()
    pcall(read_guard)
    -- With an enemy near or a grab the user needs the automatic features: they
    -- come back at once, and are paused again only after 3 quiet seconds.
    local now = clock.now()
    if (not combat_on() and enemy_near()) or grabbed() then threat_at = now end
    local session = config.stored("qa_test_input") == true and guard_ready() and now - threat_at > THREAT_QUIET
    if not session then
        pcall(restore_features, false)
    elseif RE4ACCESS_LIST_OPEN == true then
        pcall(restore_features, true)     -- the user is in the settings menu: their values show
    else
        pcall(pause_features)
    end
    if job == nil then return end
    local ok, err = pcall(step)
    if not ok then finish("aborted", tostring(err)) end
end

return M
