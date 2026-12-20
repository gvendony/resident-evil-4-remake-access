-- Orientation: nearby doors, items, interactable objects, ladders and files,
-- spoken with distance and direction relative to the camera.
--   target_info_key (F3): speak the selected target
--   target_prev_key / target_next_key (F5 / F6): select the previous / next target by distance
--   target_face_key (F7): turn the camera toward the selected target
-- Sources (observed 2026-11-29): singleton chainsaw.LevelMapDataManager,
-- dictionaries _PointGate/_PointItem/_PointGimmick/_PointLadder/_PointFile of
-- List<Point>, each point with getPosition(); player position from
-- chainsaw.CharacterManager.getPlayerContextRef().get_Position().
local log = require("re4access.log")
local clock = require("re4access.clock")
local speech = require("re4access.speech")
local config = require("re4access.config")
local T = require("re4access.gui_text")
local camera = require("re4access.camera")
local sound = require("re4access.sound")
local menu_reader = require("re4access.menu_reader")
local instances = require("re4access.instances")
local pathfind = require("re4access.pathfind")
local on_mesh_cache = nil
local current_sections, room_only, player_room
local path_route = require("re4access.route")  -- recorded critical path (not the navmesh route below)
local M = {}

local KEYS = { F3 = 0x72, F4 = 0x73, F5 = 0x74, F6 = 0x75, F7 = 0x76, F8 = 0x77, PageUp = 0x21, PageDown = 0x22, X = 0x58, N = 0x4E, L = 0x4C, O = 0x4F, K = 0x4B }

local KINDS = {
    { field = "_PointGate", name = "Door" },
    { field = "_PointItem", name = "Item" },
    { field = "_PointGimmick", name = "Object" },
    { field = "_PointLadder", name = "Ladder" },
    { field = "_PointFile", name = "Document" },
}

local MAX_DISTANCE = 60      -- meters; farther points are not listed
local MAX_HEIGHT = 6         -- meters above or below the player
local REFRESH_FRAMES = 120   -- rebuild the point list every 2 s

local function elements(obj)
    if obj == nil then return {} end
    local ok, e = pcall(function() return obj:get_elements() end)
    if ok and type(e) == "table" then return e end
    local okl, out = pcall(function()
        local items = obj:get_field("_items")
        local size = obj:get_field("_size") or 0
        local arr = items:get_elements()
        local r = {}
        for i = 1, math.min(size, #arr) do r[i] = arr[i] end
        return r
    end)
    return okl and out or {}
end

-- { key, value } of a System.Collections.Generic.Dictionary.
local function dict_entries(d)
    local out = {}
    if d == nil then return out end
    local ok, arr = pcall(function() return d:get_field("_entries"):get_elements() end)
    if not ok then return out end
    local count = d:get_field("_count") or 0
    for i = 1, math.min(count, #arr) do
        local okv, v = pcall(arr[i].get_field, arr[i], "value")
        local okk, k = pcall(arr[i].get_field, arr[i], "key")
        if okv and v ~= nil then out[#out + 1] = { key = okk and k or nil, value = v } end
    end
    return out
end

local function dict_values(d)
    local out = {}
    if d == nil then return out end
    local ok, arr = pcall(function() return d:get_field("_entries"):get_elements() end)
    if not ok then return out end
    local count = d:get_field("_count") or 0
    for i = 1, math.min(count, #arr) do
        local okv, v = pcall(arr[i].get_field, arr[i], "value")
        if okv and v ~= nil then out[#out + 1] = v end
    end
    return out
end

local function player_position()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local ok, p = pcall(function() return cm:call("getPlayerContextRef()"):call("get_Position") end)
    if ok and p then return p end
    return nil
end

-- Item names: chainsaw.ItemMessageManager.getItemNameMsgId(ItemID) -> message guid.
local function item_name(point)
    local ok, name = pcall(function()
        local ctx = point:get_field("Context")
        local id = ctx:call("getItemID()")
        if type(id) == "userdata" then id = id:get_field("value__") end
        -- ItemManager.<ItemMessageManager> (items.lua), observed 2026-11-29.
        local text = require("re4access.items").name(id)
        if text == nil then error("no name for item id " .. tostring(id)) end
        return text
    end)
    if ok then return name end
    if not M.item_error_logged then
        M.item_error_logged = true
        log.warn("item name: " .. tostring(name))
    end
    return nil
end

local function point_name(kind, point, at)
    if kind.field == "_PointItem" then
        local s = item_name(point)
        -- An item with a relation lies in a breakable wooden box (GmWoodBox):
        -- observed 2026-11-30, the lodge's Green Herb, object
        -- "DropItem_<green herb>in<low chest>" inside three gm55_54x boxes.
        local okr, rel = pcall(function()
            return point:get_field("Context"):get_field("<Static>k__BackingField"):get_field("HasRelation")
        end)
        if s and okr and rel == true then
            -- Not every relation is a wooden box: the Antique Pipe sits in a
            -- village wayshrine opened with the Old Wayshrine Key (2026-12-01);
            -- "C aims at the box" sent the player shooting at it.
            local it = package.loaded["re4access.interact"]
            local pos = at
            if it and it.lock_near and pos then
                local locked, needs = it.lock_near({ x = pos.x, y = pos.y, z = pos.z }, 1.5)
                if locked then return s .. ", locked: needs " .. (needs or "a key item") end
            end
            return s .. ", in a box: C aims at the box"
        end
        if s then return s end
    end
    if kind.field == "_PointFile" then
        local ok, id = pcall(point.call, point, "get_DocID")
        local s = ok and require("re4access.items").document_title(id) or nil
        if s then return T.clean(s) or s end
    end
    if kind.field == "_PointGimmick" then
        local ok, g = pcall(point.call, point, "getMessage()")
        local s = ok and T.clean(T.message(g)) or nil
        if s then return s end
    end
    return kind.name
end

local points = {}       -- { name, pos, kind }
local last_refresh = -1000
local frame = 0
local selected = nil    -- the selected point (table from points), kept by identity key
local refresh_pos       -- defined below; used by nearby()

-- Target categories, switched with Page Up / Page Down (config category_prev_key,
-- category_next_key); F5 / F6 step within the current one.
local CATEGORIES = {
    { kind = "Objective", name = "Objectives" },
    { kind = "Door", name = "Doors" }, { kind = "Item", name = "Items" },
    { kind = "Object", name = "Objects" }, { kind = "Ladder", name = "Ladders" },
    { kind = "Document", name = "Documents" }, { kind = "Person", name = "People" },
    { kind = "Enemy", name = "Enemies" },
}
local category = 2   -- Doors

-- Debug: log the nearest points of every kind with coordinates.
function M.debug_nearest(n)
    local p = player_position()
    if p == nil then return end
    local list = {}
    for _, pt in ipairs(points) do
        local d = math.sqrt((pt.pos.x - p.x) ^ 2 + (pt.pos.z - p.z) ^ 2)
        list[#list + 1] = { pt = pt, d = d }
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    local out = {}
    for i = 1, math.min(n or 8, #list) do
        local e = list[i]
        out[#out + 1] = string.format("%s %.0fm (%.1f, %.1f, %.1f)", e.pt.name, e.d, e.pt.pos.x, e.pt.pos.y, e.pt.pos.z)
    end
    log.info("nearest: " .. table.concat(out, "; "))
end

-- The selected target ({ name, pos = {x, y, z}, key }) or nil; used by autowalk.
function M.selected_target() return selected end
-- true after the player chose a target (F5/F6/O): X and F8 go to it, not along the route.
function M.target_mode_on() return M.target_mode == true and selected ~= nil end
local warned = false

local function refresh()
    local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
    if lm == nil then return end
    local list = {}
    local taken_items = {}   -- { name, pos } of items picked up
    for _, kind in ipairs(KINDS) do
        for _, entry in ipairs(dict_entries(lm:get_field(kind.field))) do
            local group, section = entry.value, nil
            local group_key = entry.key
            if type(entry.key) == "number" then section = entry.key // 100 end
            for _, point in ipairs(elements(group)) do
                local ok, pos = pcall(point.call, point, "getPosition()")
                -- Documents the player already has are left out.
                local doc_id = nil
                if kind.field == "_PointFile" then
                    local okd, d = pcall(point.call, point, "get_DocID")
                    doc_id = okd and d or nil
                    if doc_id and require("re4access.items").document_taken(doc_id) then ok = false end
                end
                -- Items picked up: the context's current save data has Count 0
                -- (initially 1; observed 2026-11-30 with the Hunter's Lodge Key,
                -- Attr then 513). isDeleted does not tell.
                if ok and kind.field == "_PointItem" then
                    local okc, taken = pcall(function()
                        local ctx = point:get_field("Context")
                        local cur = ctx:get_field("_SaveCur")
                        local init = ctx:get_field("_SaveInit")
                        return cur:get_field("Count") == 0 and (init:get_field("Count") or 0) > 0
                    end)
                    if okc and taken then
                        ok = false
                        if pos then taken_items[#taken_items + 1] = { name = point_name(kind, point), pos = pos } end
                    end
                end
                if ok and pos ~= nil then
                    list[#list + 1] = {
                        doc_id = doc_id,
                        kind = kind.name, name = point_name(kind, point, pos),
                        pos = { x = pos.x, y = pos.y, z = pos.z },
                        key = kind.field .. string.format(":%.1f:%.1f:%.1f", pos.x, pos.y, pos.z),
                        section = section,
                        group = group_key,
                    }
                end
            end
        end
    end
    -- The map can list one item twice a few metres apart (two places it may
    -- lie; observed: two Hunter's Lodge Keys 2.6 m apart, only one with save
    -- data). When one is picked up, the other goes too.
    if #taken_items > 0 then
        local kept = {}
        for _, pt in ipairs(list) do
            local drop = false
            if pt.kind == "Item" then
                for _, t in ipairs(taken_items) do
                    local dx, dy, dz = pt.pos.x - t.pos.x, pt.pos.y - t.pos.y, pt.pos.z - t.pos.z
                    if t.name == pt.name and dx * dx + dy * dy + dz * dz < 25 then drop = true break end
                end
            end
            if not drop then kept[#kept + 1] = pt end
        end
        list = kept
    end
    -- People: every character in chainsaw.CharacterManager's CharacterContextDB
    -- except the player (the police escorts are not in the DollNpc list).
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local player_ctx = cm:call("getPlayerContextRef()")
    local okdb, db = pcall(cm.call, cm, "get_CharacterContextDB")
    local names = {}
    if okdb and db then
        for _, ctx in ipairs(dict_values(db)) do
            if ctx ~= player_ctx then
                local okp, pos = pcall(function() return ctx:call("get_Position") end)
                local body = ctx:call("get_BodyGameObject")
                local id = body and body:call("get_Name")
                if okp and pos and id then
                    names[#names + 1] = id
                    -- Enemies: in the enemy context list (the type name does not tell);
                    -- dead ones are left out.
                    local E = require("re4access.enemies")
                    local enemy = E.is_enemy(ctx)
                    local label = enemy and "Enemy" or "Person"
                    if not (enemy and E.is_dead(ctx)) then list[#list + 1] = {
                        kind = label, name = label,
                        pos = { x = pos.x, y = pos.y, z = pos.z },
                        key = label .. ":" .. tostring(id),
                        context = ctx,
                    } end
                end
            end
        end
    end
    if not M.db_logged then
        M.db_logged = true
        local n = okdb and db and #dict_values(db) or -1
        log.info("orientation: character DB entries " .. tostring(n) .. " (ok=" .. tostring(okdb) .. ")")
    end
    if #names > 0 and table.concat(names, ",") ~= M.last_people then
        M.last_people = table.concat(names, ",")
        log.info("orientation: characters " .. M.last_people)
    end
    -- The game's objective markers (map icons): MapManager._IconBehavior.
    -- IconObjectiveHandler.IdentifiersList -> MapObjectiveIcon.get_identifier()
    -- -> StatementMapObjective: get_InGameObjectivePos, get_MsgID (name, e.g.
    -- "Escape Route"), get_Enable. Observed 2026-11-30.
    pcall(function()
        local mm = sdk.get_managed_singleton("chainsaw.MapManager")
        local lst = mm:get_field("_IconBehavior"):get_field("IconObjectiveHandler"):get_field("IdentifiersList")
        local items = lst:get_field("_items"):get_elements()
        for i = 1, lst:get_field("_size") do
            local st = items[i]:call("get_identifier")
            if st and st:call("get_Enable") ~= false then
                local op = st:call("get_InGameObjectivePos")
                local nm = T.clean(T.message(st:call("get_MsgID"))) or "Objective"
                list[#list + 1] = {
                    kind = "Objective", name = "Objective: " .. nm,
                    pos = { x = op.x, y = op.y, z = op.z },
                    key = "Objective:" .. tostring(st:call("get_ObjectiveUniqueKey")),
                    context = false,   -- not a map point: no mesh or room filter
                }
            end
        end
    end)
    -- The level map holds points of every location (castle items share the
    -- village's coordinates): keep only map points on this level's
    -- navigation mesh (cached per point). People and enemies always stay.
    on_mesh_cache = on_mesh_cache or {}
    local kept = {}
    for _, pt in ipairs(list) do
        if pt.context ~= nil then
            kept[#kept + 1] = pt
        else
            local v = on_mesh_cache[pt.key]
            if v == nil then
                local ok, r = pcall(pathfind.on_mesh, pt.pos)
                v = (not ok) or r ~= false   -- unknown counts as present
                on_mesh_cache[pt.key] = v
            end
            if v then kept[#kept + 1] = pt end
        end
    end
    if #kept ~= #list and #kept ~= M.last_kept then
        M.last_kept = #kept
        log.info(string.format("orientation: %d of %d map points on this level's mesh", #kept, #list))
    end
    list = kept
    points = list
    last_refresh = frame
    -- Debug summary of what is in range, logged when it changes.
    local p = player_position()
    if p then
        local near = {}
        for _, pt in ipairs(list) do
            local dx, dz = pt.pos.x - p.x, pt.pos.z - p.z
            local d = math.sqrt(dx * dx + dz * dz)
            if d <= MAX_DISTANCE * 2 then
                near[#near + 1] = string.format("%s %.0fm dy%.0f", pt.name, d, pt.pos.y - p.y)
            end
        end
        local line = #list .. " points; within " .. (MAX_DISTANCE * 2) .. " m: " .. table.concat(near, "; ")
        if line ~= M.last_summary then
            M.last_summary = line
            log.info("orientation: " .. line)
        end
    end
end

-- Camera view direction on the ground plane; nil if unknown.
-- config camera_axis_sign: 1 if the camera looks along its +Z axis, -1 if along -Z.
local function view_yaw()
    local cam = sdk.get_primary_camera()
    if cam == nil then return nil end
    local ok, a = pcall(function() return cam:call("get_GameObject"):call("get_Transform"):call("get_AxisZ") end)
    if not ok or a == nil then return nil end
    local s = config.get("camera_axis_sign") or -1
    return math.deg(math.atan(a.x * s, a.z * s))
end

local function wrap(a)
    while a > 180 do a = a - 360 end
    while a < -180 do a = a + 360 end
    return a
end

-- Bearing to a point relative to the view: 0 ahead, positive to the right.
local function relative(p, pos)
    local dx, dz = pos.x - p.x, pos.z - p.z
    local dist = math.sqrt(dx * dx + dz * dz)
    local vy = view_yaw()
    if vy == nil then return dist, nil end
    local yaw_to = math.deg(math.atan(dx, dz))
    -- Yaw measured this way grows when the camera turns left (observed: a
    -- 115-degree left turn moved it from -92.9 to 22.1), so a target to the
    -- right has a smaller yaw than the view.
    return dist, wrap(vy - yaw_to), yaw_to
end

local function direction_words(a)
    if a == nil then return "direction unknown" end
    local d = math.abs(a)
    local side = a < 0 and "left" or "right"
    if d < 12 then return "ahead"
    elseif d < 35 then return "ahead slightly " .. side
    elseif d < 65 then return "ahead " .. side
    elseif d < 115 then return side
    elseif d < 155 then return "behind " .. side
    else return "behind" end
end

-- Walking route to a point on the navigation mesh, cached while the player
-- stays near where it was computed.
local route_cache = nil

local function route(pt, p)
    local c = route_cache
    if c and c.key == pt.key and c.version == pathfind.version then
        local dx, dz = p.x - c.from.x, p.z - c.from.z
        -- A target that moves (an enemy) needs a new route once it has moved 2 m.
        local tx, tz = pt.pos.x - c.to.x, pt.pos.z - c.to.z
        if dx * dx + dz * dz < 4 and tx * tx + tz * tz < 4 then return c.path, c.len, c.beyond end
    end
    local ok, path, len, beyond = pcall(pathfind.find, { x = p.x, y = p.y, z = p.z }, pt.pos)
    if not ok then
        log.warn("route: " .. tostring(path))
        path, len = nil, nil
    elseif path == nil then
        log.info("route to " .. tostring(pt.key) .. ": " .. tostring(len))  -- len holds the reason
        len = nil
    end
    route_cache = { key = pt.key, version = pathfind.version, from = { x = p.x, z = p.z }, to = { x = pt.pos.x, z = pt.pos.z },
                    path = path, len = len, beyond = beyond or 0 }
    return path, len, beyond or 0
end

-- Next point to walk toward: the next turn of the route, or the target itself.
local function next_waypoint(pt, p)
    local path = route(pt, p)
    if path == nil then return nil end
    return pathfind.next_point(path, p, 2.5)
end

-- For auto-walk: the next point toward pt along the mesh, and whether the
-- path ends at the edge of this area (target elsewhere).
function M.waypoint_for(pt, p)
    local path, _, beyond = route(pt, p)
    if path == nil then return nil end
    local w = pathfind.next_point(path, p, 2.5)
    local last = path[#path]
    local at_end = w == last
    return w, at_end and (beyond or 0) > 10
end

-- People move: read their current position.
function refresh_pos(pt)
    if pt.context then
        local ok, pos = pcall(function() return pt.context:call("get_Position") end)
        if ok and pos then pt.pos = { x = pos.x, y = pos.y, z = pos.z } end
    end
end

local function describe(pt)
    refresh_pos(pt)
    local p = player_position()
    if p == nil then return "Position unknown" end
    local dist, a = relative(p, pt.pos)
    local dy = pt.pos.y - p.y
    local height = ""
    if dy > 2 then height = ", above" elseif dy < -2 then height = ", below" end
    local line = string.format("%s, %d meters, %s%s", pt.name, math.floor(dist + 0.5), direction_words(a), height)
    local path, len, beyond = route(pt, p)
    if path and beyond and beyond > 10 then
        -- Target outside this area: the walk leads to the area's edge toward it.
        local w = pathfind.next_point(path, p, 2.5)
        local wd, wa = relative(p, w)
        line = line .. string.format(", outside this area: path %d meters toward it, next: %s, %d meters",
            math.floor(len + 0.5), direction_words(wa), math.floor(wd + 0.5))
    elseif path and len and len > dist * 1.15 + 2 then
        -- The straight line is blocked: describe the walk instead.
        local w = pathfind.next_point(path, p, 2.5)
        local wd, wa = relative(p, w)
        line = line .. string.format(", path %d meters, next: %s, %d meters",
            math.floor(len + 0.5), direction_words(wa), math.floor(wd + 0.5))
    elseif path == nil and route_cache and route_cache.key == pt.key then
        line = line .. ", no path found"
    end
    return line
end

-- For the item tracker: map points of the given kinds on this level, nearest
-- first, within max_dist metres (whole area, not limited to the room).
-- room: only map points of the player's room (player_room) on the
-- player's floor (within 3 m of height).
function M.points_of(kinds, max_dist, room)
    local p = player_position()
    if p == nil then return {} end
    local want = {}
    for _, k in ipairs(kinds) do want[k] = true end
    local here = room and player_room(p) or nil
    local out = {}
    for _, pt in ipairs(points) do
        if want[pt.kind] and (not room or (pt.group == here and math.abs(pt.pos.y - p.y) <= 3)) then
            local dx, dz = pt.pos.x - p.x, pt.pos.z - p.z
            local d = math.sqrt(dx * dx + dz * dz)
            if d <= (max_dist or 80) then out[#out + 1] = { pt = pt, d = d } end
        end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    local list = {}
    for i, e in ipairs(out) do list[i] = e.pt end
    return list
end

function M.describe(pt) return describe(pt) end

-- The current objective's text, as the objective HUD has it (Gui_ui2170,
-- chainsaw.PurposeGuiBehavior.<CurrGuiPurposeItem>.<Message>, a message
-- guid; observed 2026-11-30, MainPurposeID 1101). nil when unknown.
function M.objective_text()
    local ok, text = pcall(function()
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
            sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local go = scene:call("findGameObject(System.String)", "Gui_ui2170")
        for _, c in ipairs(go:call("get_Components"):get_elements()) do
            if c:get_type_definition():get_full_name() == "chainsaw.PurposeGuiBehavior" then
                local item = c:get_field("<CurrGuiPurposeItem>k__BackingField")
                return T.clean(T.message(item:get_field("<Message>k__BackingField")))
            end
        end
        return nil
    end)
    return ok and text or nil
end

-- Name of the nearest map point (door, item, object, document, ladder)
-- within max_dist of pos, or nil (interact.lua names interaction points).
function M.name_near(pos, max_dist)
    local best, best_d = nil, nil
    for _, pt in ipairs(points) do
        if pt.kind ~= "Person" and pt.kind ~= "Enemy" and pt.kind ~= "Objective" then
            local dx, dy, dz = pt.pos.x - pos.x, pt.pos.y - pos.y, pt.pos.z - pos.z
            local d = math.sqrt(dx * dx + dz * dz)
            if d <= max_dist and math.abs(dy) < 2.5 and (best_d == nil or d < best_d) then
                best, best_d = pt, d
            end
        end
    end
    return best and best.name or nil
end

-- Replaces the point list (tests).
function M._set_points(list) points = list end

-- Rebuilds the point list now (tests; the game does it every REFRESH_FRAMES).
function M.refresh_now() refresh() end

-- Straight distance and direction words ("ahead left") from the player to pos.
function M.where(pos)
    local p = player_position()
    if p == nil then return nil, "direction unknown" end
    local d, a = relative(p, pos)
    return d, direction_words(a), pos.y - p.y
end

-- Make pt the selected target (target mode: N and F8 go to it).
function M.set_target(pt)
    selected = pt
    M.target_mode = true
end

-- The map point of an enemy context (so the navigation key can lead to it), or nil.
function M.enemy_point(ctx)
    for _, pt in ipairs(points) do
        if pt.kind == "Enemy" and pt.context == ctx then return pt end
    end
    return nil
end

-- Points near the player, nearest first.
local function nearby()
    local p = player_position()
    if p == nil then return {} end
    local out = {}
    local want_kind = CATEGORIES[category].kind
    local room = room_only() and player_room(p) or nil
    for _, pt in ipairs(points) do
        if pt.kind ~= want_kind then goto skip end
        -- Room scope: map points of the player's room only (people and
        -- enemies are not tied to one).
        if room and pt.group and pt.group ~= room then goto skip end
        refresh_pos(pt)
        local dx, dy, dz = pt.pos.x - p.x, pt.pos.y - p.y, pt.pos.z - p.z
        local d = math.sqrt(dx * dx + dz * dz)
        if pt.kind == "Objective" or (d <= MAX_DISTANCE and math.abs(dy) <= MAX_HEIGHT) then
            out[#out + 1] = { pt = pt, d = d }
        end
        ::skip::
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    local list = {}
    for i, e in ipairs(out) do list[i] = e.pt end
    return list
end

-- The player's current map sections (LevelMapDataManager.get_CurrentSection:
-- Section objects with ID, e.g. 40510 in the hunter's lodge). Map point groups
-- are keyed by section ID * 100 + n (4051000, 4051001...). Observed 2026-11-30.
current_sections = function()
    local set, any = {}, false
    pcall(function()
        local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
        for _, sec in ipairs(lm:call("get_CurrentSection"):get_elements()) do
            local id = sec:get_field("ID")
            if type(id) == "number" and id >= 0 then set[id] = true any = true end
        end
    end)
    return any and set or nil
end

-- The player's room: a map section is split into point groups keyed
-- section * 100 + n; in the hunter's lodge (section 40510) 4051001 is the
-- ground floor, 4051000 upstairs, 4051002 the basement (observed 2026-11-30).
-- The room is the group of the nearest map point of the current section on
-- the player's floor (height counts four times).
player_room = function(p)
    local here = current_sections()
    local best, best_d = nil, nil
    for _, pt in ipairs(points) do
        if pt.group and pt.section and (here == nil or here[pt.section]) then
            local dx, dy, dz = pt.pos.x - p.x, (pt.pos.y - p.y) * 4, pt.pos.z - p.z
            local d = dx * dx + dy * dy + dz * dz
            if best_d == nil or d < best_d then best, best_d = pt.group, d end
        end
    end
    return best
end

-- Scope of the target lists: "room" (the current map section) or "all".
room_only = function() return (config.get("target_scope") or "room") == "room" end

local function select_step(step)
    local list = nearby()
    if #list == 0 then
        speech.say("No " .. CATEGORIES[category].name:lower() .. (room_only() and " in this room; L shows the whole area" or " nearby"), true)
        return
    end
    local idx = 0
    if selected then
        for i, pt in ipairs(list) do if pt.key == selected.key then idx = i end end
    end
    idx = idx + step
    if idx < 1 then idx = #list elseif idx > #list then idx = 1 end
    selected = list[idx]
    M.target_mode = true
    speech.say(describe(selected) .. string.format(", %d of %d", idx, #list), true)
    local p = player_position()
    local _, a, yaw_to = relative(p, selected.pos)
    log.info(string.format("target %s at (%.1f, %.1f, %.1f), player (%.1f, %.1f, %.1f), view yaw %s, bearing %s, rel %s",
        selected.name, selected.pos.x, selected.pos.y, selected.pos.z, p.x, p.y, p.z,
        tostring(view_yaw()), tostring(yaw_to), tostring(a)))
end

local down = {}
local function pressed(name)
    local vk = KEYS[config.get(name) or ""]
    if vk == nil then return false end
    local d = reframework:is_key_down(vk)
    local edge = d and not down[name]
    down[name] = d
    -- A list or the settings menu has the keys (2026-12-19: Page Up in the
    -- menu also switched the finder's category, whose speech cut off the menu's).
    return edge and not RE4ACCESS_LIST_OPEN
end

-- Like pressed(), with a default key when the config has none.
local function pressed_default(name, default)
    local vk = KEYS[config.get(name) or default]
    if vk == nil then return false end
    local d = reframework:is_key_down(vk)
    local edge = d and not down[name]
    down[name] = d
    -- A list or the settings menu has the keys (2026-12-19: Page Up in the
    -- menu also switched the finder's category, whose speech cut off the menu's).
    return edge and not RE4ACCESS_LIST_OPEN
end

-- Blocked detection: a movement key is held but the player does not move.
-- Measured over time (0.6 s, at least 0.15 m), not per frame: at 144 Hz a
-- normal walk moves about 1 cm per frame.
local MOVE_KEYS = { 0x57, 0x41, 0x53, 0x44 }  -- W A S D (the game's default bindings)
local stuck = { said = false }

local function check_blocked()
    local moving = false
    for _, vk in ipairs(MOVE_KEYS) do
        if reframework:is_key_down(vk) then moving = true end
    end
    local p = player_position()
    -- No "Blocked" while an object is examined (WASD do nothing there).
    if not moving or p == nil or RE4ACCESS_EXAMINING then
        stuck.since, stuck.said = nil, false
        return
    end
    local t = clock.now()
    if stuck.since == nil then
        stuck.since, stuck.x, stuck.z = t, p.x, p.z
        return
    end
    local moved = math.sqrt((p.x - stuck.x) ^ 2 + (p.z - stuck.z) ^ 2)
    if moved >= 0.15 then
        stuck.since, stuck.x, stuck.z, stuck.said = t, p.x, p.z, false
    elseif t - stuck.since >= 0.6 and not stuck.said then
        stuck.said = true
        -- Never interrupts (it cut off X's description and other messages),
        -- at most every 4 s, and not while auto-walk runs (it handles walls).
        local t2 = clock.now()
        local aw = package.loaded["re4access.autowalk"]
        if (aw and aw.active and aw.active()) or t2 - (stuck.last_said or -10) < 4 then return end
        stuck.last_said = t2
        local gw = package.loaded["re4access.gate_watch"]
        local locked = gw and gw.check()
        speech.say(locked or "Blocked", locked ~= nil)
        log.info(string.format("blocked at (%.1f, %.1f, %.1f)", p.x, p.y, p.z))
    end
end

function M.on_frame()
    frame = frame + 1
    if frame - last_refresh >= REFRESH_FRAMES then
        local ok, err = pcall(refresh)
        if not ok and not warned then
            warned = true
            log.error("orientation refresh: " .. tostring(err))
        end
    end
    local n = re4access_speech
    if n == nil or not n.is_foreground or not n.is_foreground() or menu_reader.menu_active() then
        down = {}
        return
    end
    if config.get("announce_blocked") then check_blocked() end
    local function switch_category(step)
        category = (category - 1 + step) % #CATEGORIES + 1
        selected = nil
        local n = #nearby()
        speech.say(string.format("%s, %d", CATEGORIES[category].name, n), true)
    end
    if pressed("category_next_key") then switch_category(1) end
    -- L: target lists of this room only, or of the whole area.
    if pressed_default("target_scope_key", "L") then
        local all = room_only()
        config.set("target_scope", all and "all" or "room")
        selected = nil
        speech.say(all and "Whole area" or "This room only", true)
    end
    if pressed("category_prev_key") then switch_category(-1) end
    -- O: the current objective as the target (N turns to it, F8 walks there).
    if pressed_default("objective_key", "O") then
        category = 1
        selected = nil
        local list = nearby()
        local text = M.objective_text()
        local lead = text and ("Objective: " .. text .. ". ") or ""
        if #list == 0 then
            speech.say(lead .. "No objective marker", true)
        else
            selected = list[1]
            M.target_mode = true
            speech.say(lead .. describe(selected) .. ". N turns to it, F8 walks there", true)
        end
    end
    -- K: back to the recorded route (leaves target mode).
    if pressed_default("route_mode_key", "K") then
        M.target_mode = false
        speech.say("Following the recorded path", true)
    end
    if pressed("target_next_key") then select_step(1) end
    if pressed("target_prev_key") then select_step(-1) end
    if pressed("target_info_key") then
        if selected == nil then
            select_step(1)
        else
            speech.say(describe(selected), true)
            local p = player_position()
            local _, a, yaw_to = relative(p, selected.pos)
            log.info(string.format("info %s player (%.1f, %.1f, %.1f) view yaw %s bearing %s rel %s",
                selected.name, p.x, p.y, p.z, tostring(view_yaw()), tostring(yaw_to), tostring(a)))
        end
    end
    -- Navigation assistance, as in The Last of Us Part II (asked for 2026-12-02):
    --   a press: the camera turns toward the next point of the way, a tone sounds from
    --   that direction, and the distance is said. The target is the selected one, else
    --   the recorded route, else the game's own objective.
    --   held: the camera keeps following the way, with a tone that rises and centres
    --   as it lines up; letting go stops it.
    local face = pressed("target_face_key")
    local face2 = pressed("target_face_key2")
    if face or face2 then
        M.face_now()
    end
    M.face_hold()
end

-- The target the navigation key leads to: the selected one, else the game's nearest
-- objective marker.
local function guide_target(p)
    if selected and selected.kind == "Enemy" then
        -- A hunted enemy: follow where it is now; when it is dead, drop it.
        local E = require("re4access.enemies")
        if selected.context and E.is_dead(selected.context) then
            selected = nil
            M.target_mode = false
            speech.say("Target down", true)
            return nil
        end
        refresh_pos(selected)
    end
    if selected then return selected end
    local best, bd
    for _, pt in ipairs(points) do
        if pt.kind == "Objective" then
            local dx, dz = pt.pos.x - p.x, pt.pos.z - p.z
            local d = dx * dx + dz * dz
            if bd == nil or d < bd then best, bd = pt, d end
        end
    end
    return best
end

-- Bearing (degrees right of the view), distance, and the point the bearing is to.
local function guide_bearing()
    local p = player_position()
    if p == nil then return nil end
    if path_route.active() and not (M.target_mode and selected) then
        local a, d = path_route.next_bearing()
        if a then return a, d, "route" end
    end
    local target = guide_target(p)
    if target == nil then return nil, nil, nil, "none" end
    local w = next_waypoint(target, p)
    local dist, a = relative(p, w or target.pos)
    if a == nil then return nil, nil, nil, "camera" end
    return a, dist, target, w and (math.abs(w.x - target.pos.x) > 0.5 or math.abs(w.z - target.pos.z) > 0.5), w or target.pos
end

-- A door at pos that the game offers an action for (open it with F). Next to a door
-- the way's next point lies behind it and the bearing flips (observed 2026-12-02 in
-- the lodge), so the navigation key says "Door ahead" there instead.
local function door_at(pos)
    if pos == nil then return false end
    local name = M.name_near(pos, 1.6)
    if name == nil or not (name == "Door" or name == "Gate" or name:lower():find("door", 1, true)) then return false end
    local it = package.loaded["re4access.interact"]
    if it and it.action_near then return it.action_near(pos, 2.5) end
    return true
end

local function nav_tone(a, centred)
    if config.get("nav_tone") == false then return end
    local off = math.min(math.abs(a), 90)
    local freq = 520 + 680 * (1 - off / 90)
    sound.play(centred and "on_target" or "path", { pan = math.max(-1, math.min(1, a / 90)),
        freq = freq, volume = 0.7 })
end

-- One press.
function M.face_now()
    if path_route.active() and not (M.target_mode and selected) then
        local a = path_route.next_bearing()
        if a then nav_tone(a, false) end
        path_route.face(camera)
        return
    end
    local a, dist, target, via, wp = guide_bearing()
    if a == nil then
        if via == "camera" then speech.say("Camera not found", true)
        else speech.say("No target. O takes the objective, F5 and F6 choose another", true) end
        return
    end
    camera.turn_by(a)
    nav_tone(a, false)
    local objective = (selected == nil) and "objective" or nil
    if via then
        speech.say(string.format("%s, walk %d meters", objective and "Path to the objective" or ("Path to " .. target.name),
            math.floor(dist + 0.5)), true)
    else
        speech.say((objective and "Objective" or target.name) .. string.format(", %d meters", math.floor(dist + 0.5)), true)
    end
    if dist <= 3 and door_at(wp) then speech.say("Door ahead, press F", false) end
end

-- Held key: the camera follows the way.
local held_since, next_hold, door_said = nil, 0, -100
function M.face_hold()
    if config.get("nav_hold") == false then return end
    local down_now = false
    for _, name in ipairs({ "target_face_key", "target_face_key2" }) do
        local vk = KEYS[config.get(name) or ""]
        if vk and reframework:is_key_down(vk) then down_now = true end
    end
    local t = clock.now()
    if not down_now then held_since = nil return end
    held_since = held_since or t
    if t - held_since < 0.45 or t < next_hold then return end
    next_hold = t + 0.3
    local a, dist, wp = nil, nil, nil
    if path_route.active() and not (M.target_mode and selected) then
        a = path_route.next_bearing()
    else
        local _
        a, dist, _, _, wp = guide_bearing()
    end
    if a == nil then return end
    -- Standing at the next point (a door): no more turning, the bearing is noise there.
    if dist and dist < 1.0 then
        nav_tone(0, true)
        if t - door_said > 6 and door_at(wp) then
            door_said = t
            speech.say("Door ahead, press F", true)
        end
        return
    end
    if math.abs(a) > 4 then
        if not camera.busy() then camera.turn_by(a) end
        nav_tone(a, false)
    else
        nav_tone(0, true)
    end
end

return M
