-- Box aim (config box_aim_key, default C; "" turns it off): the camera turns
-- to the nearest unbroken wooden box (chainsaw.GmWoodBox) and, while the
-- player aims, follows it until it breaks; then the next box of the same
-- stack. Uses the aim assist's target queue (aim_assist.set_queue).
-- GmWoodBox (observed 2026-11-30, hunter's lodge, 164 in the scene): fields
-- _ObjBefore (whole box) and _ObjAfter (the pieces); GmWoodBoxBase.get_IsBroken().
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local orientation = require("re4access.orientation")
local aim = require("re4access.aim_assist")
local M = {}

local VK = { C = 0x43 }
local RANGE, MAX_HEIGHT, STACK = 10, 1.2, 1.5
-- Only boxes on the player's level and in sight: 2026-12-01 at the windmill
-- farm, C chose a "box" 2 m away but 2 m up, on a floor behind a wall, and
-- the shots could never reach it. A ray from head height to each box (stopping
-- RAY_SHORT before it) must not hit anything first.
local RAY_SHORT = 0.5
local checking = nil   -- { p, boxes, rays, frames } while the rays fly
local was_down = false
local last_press = -10    -- held C repeated the message many times a second (observed)

local function player_pos()
    local ok, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    if ok and p then return p end
    return nil
end

local function intact(box)
    return box:call("get_IsBroken") ~= true
end

local function box_pos(box)
    local p = box:call("get_GameObject"):call("get_Transform"):call("get_Position")
    return { x = p.x, y = p.y + 0.3, z = p.z }  -- a little above its base
end

function M.find_boxes(p) return M._find_boxes(p) end
local function find_boxes(p)
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local found = scene:call("findComponents(System.Type)", sdk.typeof("chainsaw.GmWoodBox"))
    local out = {}
    -- Sometimes a managed array that has no Lua length (seen 2026-12-18:
    -- "attempt to get length of a sol.REManagedObject*"): read its elements.
    local arr, last = found, nil
    local okn, n = pcall(function() return #found end)
    if okn and type(n) == "number" then
        last = n
    else
        local oke, e = pcall(function() return found:get_elements() end)
        if not (oke and type(e) == "table") then return out end
        arr = {}
        for i, v in ipairs(e) do arr[i - 1] = v end
        last = #e - 1
    end
    for i = 0, last do
        local box = arr[i]
        if box then
            local ok, pos = pcall(box_pos, box)
            local oki, ok_box = pcall(intact, box)
            if ok and oki and ok_box then
                local dx, dz = pos.x - p.x, pos.z - p.z
                local d = math.sqrt(dx * dx + dz * dz)
                if d <= RANGE and math.abs(pos.y - p.y) <= MAX_HEIGHT then
                    out[#out + 1] = { box = box, pos = pos, d = d }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    return out
end

local function entry(box)
    return {
        name = "Box",
        pos_fn = function() return box_pos(box) end,
        alive_fn = function()
            local alive = intact(box)
            -- A broken box may have been what blocked the way.
            if not alive then require("re4access.pathfind").clear_blocks() end
            return alive
        end,
    }
end

M._find_boxes = find_boxes
local choose   -- below

-- Start one ray per box; choose() runs when they are all back. Without rays
-- (no physics, tests) every box counts as in sight.
local function aim_at_box()
    local p = player_pos()
    if p == nil then return end
    local ok, boxes = pcall(find_boxes, p)
    if not ok then
        log.warn("box aim: " .. tostring(boxes))
        return speech.say("Boxes cannot be read", true)
    end
    if #boxes == 0 then return speech.say("No box nearby", true) end
    -- Which boxes can a shot really reach? A ray from head height through the
    -- box's centre must hit the box's own collider (a child of the box object)
    -- first. Verified 2026-12-19 in a house: of 14 nearby GmWoodBox, only the
    -- solid crate answered so; the others let the ray through to the wall
    -- behind them (not solid there), and shots at them did nothing. Without
    -- physics (tests) every box counts.
    local seen, rejected = {}, 0
    local okr = pcall(function()
        local radar = require("re4access.radar")
        for _, b in ipairs(boxes) do
            local from = { x = p.x, y = p.y + 1.4, z = p.z }
            local dx, dy, dz = b.pos.x - from.x, b.pos.y - from.y, b.pos.z - from.z
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            local mine = b.box:call("get_GameObject"):call("get_Name")
            local to = Vector3f.new(b.pos.x + dx / d, b.pos.y + dy / d, b.pos.z + dz / d)
            local hd, name, parent = radar.probe_ray(Vector3f.new(from.x, from.y, from.z), to)
            -- A box is up to ~1 m deep, so its own collider can be hit well before its centre.
            local own = hd ~= nil and (parent == mine or name == mine) and hd <= d + 1.0
            if own then seen[#seen + 1] = b else rejected = rejected + 1 end
        end
    end)
    if not okr then return choose(p, boxes) end
    log.info(string.format("box aim: %d boxes, %d solid and in reach, %d rejected", #boxes, #seen, rejected))
    if #seen == 0 then return speech.say("No box in reach. Boxes nearby are behind something, on another level, or not solid", true) end
    choose(p, seen)
end

local function check_rays() checking = nil end

choose = function(p, boxes)
    -- Many breakable props are GmWoodBox (jars, small crates on shelves).
    -- Boxes holding an item come first: those within STACK of an item point
    -- that lies "in a box" (orientation names it so).
    local first = boxes[1]
    -- Observed 2026-12-19 (one house, 163 boxes): only 2 had a rigid body, and the
    -- reachable one broke from pistol shots; 161 fixed ones (barrels, crates in
    -- the walls) did not break from shots or the knife. A box with a rigid body
    -- leads unless one holds an item.
    for _, b in ipairs(boxes) do
        local okr, rig = pcall(function()
            return b.box:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("via.dynamics.RigidBodySet")) ~= nil
        end)
        if okr and rig then first = b break end
    end
    local holders = {}
    for _, pt in ipairs(orientation.points_of({ "Item" }, RANGE + 2)) do
        if pt.name:find("in a box", 1, true) then holders[#holders + 1] = pt.pos end
    end
    for _, b in ipairs(boxes) do
        local found = false
        for _, h in ipairs(holders) do
            local dx, dz = b.pos.x - h.x, b.pos.z - h.z
            if dx * dx + dz * dz <= STACK * STACK then found = true break end
        end
        if found then first = b break end
    end
    -- The box chosen as `first` (the one holding the item whose beacon sounds)
    -- leads the queue; the others follow nearest to it first. Before, the queue
    -- followed the player's distance, so the camera turned to a neighbouring box
    -- (2026-12-05: "aims much further right than the beacon").
    local stack = {}
    for _, b in ipairs(boxes) do
        local dx, dz = b.pos.x - first.pos.x, b.pos.z - first.pos.z
        local dd = dx * dx + dz * dz
        if dd <= STACK * STACK then stack[#stack + 1] = { b = b, dd = dd } end
    end
    table.sort(stack, function(a, c) return a.dd < c.dd end)
    local queue = {}
    for _, e in ipairs(stack) do queue[#queue + 1] = entry(e.b.box) end
    for i, e in ipairs(stack) do
        if i <= 6 then
            local okv, vy = pcall(function() return require("re4access.orientation").where(e.b.pos) end)
            log.info(string.format("box aim: #%d at (%.2f, %.2f, %.2f), %.1f m from the player, %.1f m from the first%s",
                i, e.b.pos.x, e.b.pos.y, e.b.pos.z, e.b.d, math.sqrt(e.dd), okv and "" or ""))
        end
    end
    for _, h in ipairs(holders) do
        log.info(string.format("box aim: item box point (%.2f, %.2f, %.2f)", h.x, h.y, h.z))
    end
    aim.set_queue(queue)
    local d, words = orientation.where(first.pos)
    local extra = #queue > 1 and string.format(", %d boxes here", #queue) or ""
    -- Close enough for the knife (about 1.8 m): hold Space and slash;
    -- otherwise aim and shoot (or walk closer for the knife).
    local how = first.d <= 1.8
        and "Knife: hold Space, slash with Right Shift. Or aim with Right Control and shoot"
        or "Aim with Right Control, shoot with Right Shift. For the knife, walk closer and press C again"
    speech.say(string.format("Box, %d meters, %s%s. Turning to it. %s",
        math.floor((d or first.d) + 0.5), words, extra, how), true)
    log.info(string.format("box aim: %d boxes, nearest %.1f m", #queue, first.d))
end

function M.on_frame()
    if checking then
        local ok, err = pcall(check_rays)
        if not ok then checking = nil log.warn("box aim rays: " .. tostring(err)) end
    end
    local key = config.get("box_aim_key")
    if key == nil then key = "C" end
    local vk = VK[key]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() and clock.now() - last_press > 1 then
            last_press = clock.now()
            aim_at_box()
        end
    end
    was_down = down
end

return M
