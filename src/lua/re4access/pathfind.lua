-- Path finding on the levels' navigation meshes, read from the game files.
--
-- The meshes come from the PAK files (natives/stm/_chainsaw/appsystem/navigation/
-- aimap/loc*.ainvm.18), exported by tools/aimap_export and converted by
-- tools/aimap_export/to_nav.py into reframework/data/re4access_nav/<MapName>.json:
-- parallel arrays x, y, z (triangle centres) and n (neighbour triangles).
-- In the running game the mesh links read as empty (observed in the demo), so
-- the files are used instead. Checked 2026-11-29: start of chapter 1 to the
-- hunter's lodge door, 130 triangles, 129 m. Map boundary nodes (index after
-- the triangles, listed in "c") join parts of the mesh: the lodge's upper
-- floor is reached through one (start to the upstairs door: 198 m).
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local M = {}

local DIR = "re4access_nav"
local MAX_EXPANSIONS = 20000
local SNAP = 4.0          -- metres from a point to the nearest triangle centre
local maps = nil          -- list of { name, x, y, z, n, count }

-- Navigation maps of the current level, by the names the game uses
-- (via.navigation.AIMap components -> get_Maps -> get_MapName, e.g.
-- "NavMesh_Loc4000"). Only those files are loaded: other locations share
-- the same coordinates.
local loaded = {}         -- name -> map table or false
local active_t, active_names = -100, {}
local names_warned = false

local function scene_map_names()
    local names = {}
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local found = scene:call("findComponents(System.Type)", sdk.typeof("via.navigation.AIMap"))
    -- Sometimes a managed array object rather than a Lua-indexable one.
    local arr = found
    if type(found) == "userdata" and found.get_elements then
        local ok, e = pcall(found.get_elements, found)
        if ok and e then arr = {} for i, v in ipairs(e) do arr[i - 1] = v end setmetatable(arr, { __len = function() return #e - 1 end }) end
    end
    for i = 0, #arr do
        local comp = arr[i]
        local list = comp and comp:call("get_Maps")
        if list then
            for j = 0, (list:call("get_Count") or 0) - 1 do
                local m = list:call("get_Item", j)
                local n = m and m:call("get_MapName")
                if type(n) == "string" then names[#names + 1] = n end
            end
        end
    end
    return names
end

local function load_maps()
    local now = clock.now()
    if now - active_t < 10 and maps then return end
    active_t = now
    local ok, names = pcall(scene_map_names)
    if not ok then
        if not names_warned then
            names_warned = true
            log.warn("pathfind: map names: " .. tostring(names))
        end
        names = {}
    end
    if #names == 0 then
        -- Names not readable: use the chapter 1 village maps (Loc40*).
        names = { "NavMesh_Loc4000", "NavMesh_Loc4010", "NavMesh_Loc4011" }
    end
    local key = table.concat(names, ",")
    if maps and key == active_names then return end
    active_names = key
    maps = {}
    for _, n in ipairs(names) do
        if loaded[n] == nil then
            local okj, m = pcall(json.load_file, DIR .. "/" .. n .. ".json")
            if okj and type(m) == "table" and type(m.x) == "table" then
                m.count = m.triangles or #m.x   -- nearest-point search: triangles only
                m.conn = {}
                for _, c in ipairs(m.c or {}) do m.conn[c + 1] = true end
                -- 4 m grid of triangle indices, for quick nearest lookups.
                m.grid = {}
                for i = 1, m.count do
                    local k = math.floor(m.x[i] / 4) .. ":" .. math.floor(m.z[i] / 4)
                    local cell = m.grid[k]
                    if cell == nil then cell = {} m.grid[k] = cell end
                    cell[#cell + 1] = i
                end
                loaded[n] = m
                log.info("pathfind: " .. n .. " " .. m.count .. " triangles")
            else
                loaded[n] = false
            end
        end
        if loaded[n] then maps[#maps + 1] = loaded[n] end
    end
    if #maps == 0 then log.warn("pathfind: no navigation data for maps: " .. key) end
end

-- Nearest triangle (1-based) to p over the loaded maps, with its map and
-- distance (height counts double: other floors). Looks in the 4 m grid cells
-- around p (SNAP is 4 m, so one ring of cells is enough).
local function nearest(p)
    local best_m, best_i, best_d = nil, nil, nil
    local cx, cz = math.floor(p.x / 4), math.floor(p.z / 4)
    for _, m in ipairs(maps) do
        local x, y, z = m.x, m.y, m.z
        for gx = cx - 1, cx + 1 do
            for gz = cz - 1, cz + 1 do
                local cell = m.grid[gx .. ":" .. gz]
                if cell then
                    for _, i in ipairs(cell) do
                        local dx, dy, dz = x[i] - p.x, (y[i] - p.y) * 2, z[i] - p.z
                        local d = dx * dx + dy * dy + dz * dz
                        if best_d == nil or d < best_d then best_m, best_i, best_d = m, i, d end
                    end
                end
            end
        end
    end
    return best_m, best_i, best_d and math.sqrt(best_d)
end

-- true when p is on (near) the current level's navigation mesh; nil when
-- there is no navigation data. The level map lists points of every location
-- (castle items share the village's coordinates), so this tells which ones
-- belong here.
function M.on_mesh(p)
    load_maps()
    if #maps == 0 then return nil end
    local _, i, d = nearest(p)
    return i ~= nil and d <= SNAP
end

-- Places the walker could not get through although the mesh goes there:
-- walls and gimmicks the game adds at run time (observed 2026-11-30: the
-- lodge's upper corridor, a "gm91_027" wall at (-193.3, 10.0, 70.2), 5 m
-- from a herb the mesh path led straight to). Paths avoid them for a while.
local BLOCK_SECONDS = 600
local blocks = {}         -- { x, y, z, r, t }
M.version = 0             -- changes when the blocks change (route caches)

function M.block(p, r)
    blocks[#blocks + 1] = { x = p.x, y = p.y, z = p.z, r = r or 1.2, t = clock.now() }
    M.version = M.version + 1
    log.info(string.format("pathfind: blocked (%.1f, %.1f, %.1f) r %.1f", p.x, p.y, p.z, r or 1.2))
end

-- Forget the blocks (something was cleared away, e.g. boxes broken).
function M.clear_blocks()
    if #blocks == 0 then return end
    blocks = {}
    M.version = M.version + 1
    log.info("pathfind: blocks cleared")
end

local function blocked(m, i)
    for _, b in ipairs(blocks) do
        local dx, dy, dz = m.x[i] - b.x, m.y[i] - b.y, m.z[i] - b.z
        if dx * dx + dz * dz < b.r * b.r and math.abs(dy) < 2 then return true end
    end
    return false
end

local function expire_blocks()
    local now, kept = clock.now(), {}
    for _, b in ipairs(blocks) do
        if now - b.t < BLOCK_SECONDS then kept[#kept + 1] = b end
    end
    if #kept ~= #blocks then blocks = kept; M.version = M.version + 1 end
end

-- Binary heap of { f, node }.
local function push(h, f, v)
    h[#h + 1] = { f, v }
    local i = #h
    while i > 1 do
        local p = i // 2
        if h[p][1] <= h[i][1] then break end
        h[p], h[i] = h[i], h[p]
        i = p
    end
end

local function pop(h)
    local top = h[1]
    local last = table.remove(h)
    if #h > 0 then
        h[1] = last
        local i = 1
        while true do
            local l, r, s = i * 2, i * 2 + 1, i
            if l <= #h and h[l][1] < h[s][1] then s = l end
            if r <= #h and h[r][1] < h[s][1] then s = r end
            if s == i then break end
            h[s], h[i] = h[i], h[s]
            i = s
        end
    end
    return top
end

local function dist(m, a, b)
    local dx, dy, dz = m.x[a] - m.x[b], m.y[a] - m.y[b], m.z[a] - m.z[b]
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local search   -- defined below M.find

local function far_from_blocks(p, r)
    for _, b in ipairs(blocks) do
        if (p.x - b.x) ^ 2 + (p.z - b.z) ^ 2 < r * r then return false end
    end
    return true
end

-- Path from a to b: list of points { x, y, z } (ending at b) and its length,
-- or nil and a reason.
function M.find(a, b)
    load_maps()
    local ma, ia, da = nearest(a)
    local mb, ib, db = nearest(b)
    if ia == nil then return nil, "no navigation data" end
    if da > SNAP then return nil, "player not on the navigation mesh" end
    local m = ma
    local beyond = 0   -- straight distance left after the mesh (target elsewhere)
    if ib == nil or db > SNAP or mb ~= ma then
        -- The target is not on the player's mesh (far away, another area):
        -- lead to the triangle of this mesh closest to it, the way out of the
        -- area toward the target, e.g. the next objective 476 m away.
        local best, best_d = nil, nil
        for i = 1, m.count do
            local dx, dz = m.x[i] - b.x, m.z[i] - b.z
            local d = dx * dx + dz * dz
            if best_d == nil or d < best_d then best, best_d = i, d end
        end
        ib = best
        beyond = math.sqrt(best_d)
        b = { x = m.x[ib], y = m.y[ib], z = m.z[ib] }
    end
    expire_blocks()
    local path, len, extra = search(m, ia, ib, b, #blocks > 0)
    if path == nil and len == "no path" and #blocks > 0 and far_from_blocks(a, 3) then
        -- The blocks shut every way out (2026-12-01: the doorway of a village
        -- house was blocked while the player went in for ammo; inside, every
        -- target answered "no path"). A block is a guess that a place is
        -- impassable: when the player has moved away from all of them (not
        -- just stuck at one), forget them and search again.
        log.info("pathfind: no path with " .. #blocks .. " blocks, clearing them")
        M.clear_blocks()
        path, len, extra = search(m, ia, ib, b, false)
    end
    if path == nil then return nil, len end
    return path, len, extra + beyond
end

-- A* over the triangles of mesh m from ia to ib (end point b); with
-- use_blocks, triangles under a block are skipped.
search = function(m, ia, ib, b, use_blocks)
    local beyond = 0
    local g, prev, closed = { [ia] = 0 }, {}, {}
    local heap = {}
    push(heap, dist(m, ia, ib), ia)
    local expanded = 0
    while #heap > 0 do
        local u = pop(heap)[2]
        if u == ib then
            local path, node = {}, u
            while node do
                -- conn: a connection between parts of the mesh (stairs, ladder, drop).
                table.insert(path, 1, { x = m.x[node], y = m.y[node], z = m.z[node], conn = m.conn[node] })
                node = prev[node]
            end
            path[#path + 1] = { x = b.x, y = b.y, z = b.z }
            -- beyond > 0: the path ends at the edge of this area, that much short of the target.
            return path, g[ib], beyond
        end
        if not closed[u] then
            closed[u] = true
            expanded = expanded + 1
            if expanded > MAX_EXPANSIONS then return nil, "search too long" end
            for _, v0 in ipairs(m.n[u]) do
                local v = v0 + 1
                if use_blocks and blocked(m, v) then goto next_v end
                local nd = g[u] + dist(m, u, v)
                if g[v] == nil or nd < g[v] then
                    g[v], prev[v] = nd, u
                    push(heap, nd + dist(m, v, ib), v)
                end
                ::next_v::
            end
        end
    end
    return nil, "no path"
end

-- Point to walk toward next. Measured along the path from the path point
-- nearest the player: the first point at least min_ahead metres on, then
-- further points while the path stays straight (within 15 degrees, and the
-- path no more than 10 % longer than the straight line). Corners are not cut:
-- in the lodge a cut corner led into the wall beside a doorway (2026-11-30).
-- Stairs, ladders and drops (conn) are never passed.
local function d2(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

function M.next_point(path, p, min_ahead)
    min_ahead = min_ahead or 2.5
    local ci, cd = 1, nil
    for i = 1, #path do
        local d = d2(path[i], p)
        if cd == nil or d < cd then ci, cd = i, d end
    end
    -- The nearest point is behind when the next one is closer to p than to it.
    if ci < #path and d2(path[ci + 1], p) < d2(path[ci + 1], path[ci]) then ci = ci + 1 end
    local i, acc = ci, d2(path[ci], p)
    while i < #path and acc < min_ahead do
        if path[i].conn then return path[i] end
        acc = acc + d2(path[i], path[i + 1])
        i = i + 1
    end
    local q = path[i]
    if q.conn then return q end
    local base = math.atan(q.x - p.x, q.z - p.z)
    local best, plen = q, acc
    for j = i + 1, #path do
        local r = path[j]
        if r.conn then return r end
        plen = plen + d2(path[j - 1], r)
        local a = math.atan(r.x - p.x, r.z - p.z)
        local diff = math.abs(math.atan(math.sin(a - base), math.cos(a - base)))
        if diff > math.rad(15) or plen > d2(r, p) * 1.1 + 0.3 then break end
        best = r
    end
    return best
end

function M.reload() maps, loaded, active_t = nil, {}, -100 end

-- Names of the current level's navigation maps (route.lua: routes made for
-- other levels stay off).
function M.map_names()
    load_maps()
    local out = {}
    if type(active_names) ~= "string" then return out end
    for n in active_names:gmatch("[^,]+") do out[#out + 1] = n end
    return out
end

return M
