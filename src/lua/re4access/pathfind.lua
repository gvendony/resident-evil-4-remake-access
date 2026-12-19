-- Path finding on the levels' navigation meshes, read from the game files.
--
-- The meshes come from the PAK files (natives/stm/_chainsaw/appsystem/navigation/
-- aimap/loc*.ainvm.18), exported by tools/aimap_export and converted by
-- tools/aimap_export/to_nav.py into reframework/data/re4access_nav/<MapName>.json:
-- parallel arrays x, y, z (triangle centres) and n (neighbour triangles),
-- and the triangle corners v and t, used to smooth the paths (M.smooth).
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

-- The game's own navigation mesh, asked live (verified 2026-12-18 in the full
-- game, chapter 1: the NavigationSurface on the player's body answers
-- queryPathSync up to 100 m, 194 polygons, for the same goals as the exported
-- mesh). Technique after the RE4-Access mod by Mmaslo1: the path goes through
-- the middle of the edge each polygon shares with the next. Used only where the
-- exported meshes give no path (a map without data, player off the mesh).
local function live_surface()
    if type(sdk) ~= "table" then return nil end
    local ok, surf = pcall(function()
        local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
        local body = cm:call("getPlayerContextRef()"):call("get_BodyGameObject")
        return body:call("getComponent(System.Type)", sdk.typeof("via.navigation.NavigationSurface"))
    end)
    return ok and surf or nil
end

local function vkey(v) return string.format("%.2f,%.2f,%.2f", v.x, v.y, v.z) end

function M.live_find(a, b)
    local surf = live_surface()
    if not surf then return nil, "no live navigation" end
    local ok, pts = pcall(function()
        local rep = sdk.create_instance("via.navigation.PathQueryReport", true)
        local res = surf:call("queryPathSync(via.vec3, via.vec3, via.navigation.PathQueryReport)",
            Vector3f.new(a.x, a.y, a.z), Vector3f.new(b.x, b.y, b.z), rep)
        if not res then return nil end
        local pi = rep:call("get_PathInfo")
        local n = pi:call("getNodeCount()")
        if not n or n == 0 then return nil end
        local nodes = {}
        for i = 0, n - 1 do nodes[#nodes + 1] = pi:call("getNode(System.Int32)", i) end
        local function verts(node)
            local out = {}
            for k = 0, node:call("getGlobalVertexCount") - 1 do
                local v = node:call("getGlobalVertex", k)
                out[#out + 1] = { x = v.x, y = v.y, z = v.z }
            end
            return out
        end
        local out = { { x = a.x, y = a.y, z = a.z } }
        local prev = verts(nodes[1])
        for i = 1, #nodes - 1 do
            local nxt = verts(nodes[i + 1])
            local seen, shared = {}, {}
            for _, v in ipairs(prev) do seen[vkey(v)] = v end
            for _, v in ipairs(nxt) do if seen[vkey(v)] then shared[#shared + 1] = v end end
            if #shared >= 2 then
                local p, q = shared[1], shared[2]
                out[#out + 1] = { x = (p.x + q.x) / 2, y = (p.y + q.y) / 2, z = (p.z + q.z) / 2 }
            else
                local c = nodes[i + 1]:call("get_Pos")
                out[#out + 1] = { x = c.x, y = c.y, z = c.z }
            end
            prev = nxt
        end
        -- The query snaps both ends to the nearest floor in 2D: the last mesh
        -- point must be on the target's floor, the first on the player's.
        if math.abs(out[#out].y - b.y) > 1.5 then return nil end
        if #out >= 2 and math.abs(out[2].y - a.y) > 1.5 then return nil end
        out[#out + 1] = { x = b.x, y = b.y, z = b.z }
        return out
    end)
    if not ok or not pts then return nil, "no live path" end
    local len = 0
    for i = 2, #pts do len = len + math.sqrt((pts[i].x - pts[i - 1].x) ^ 2 + (pts[i].z - pts[i - 1].z) ^ 2) end
    return pts, len, 0
end

-- Path from a to b: list of points { x, y, z } (ending at b) and its length,
-- or nil and a reason.
-- Pure: the candidate stepping stones toward a faraway target, best first.
-- maps: loaded maps ({ x, y, z, count }); the player at a; the target b; only
-- points between MIN_HOP and MAX_HOP metres from the player and at least GAIN
-- metres closer to the target than limit (the distance to b of what the exported
-- path reaches). At most `count` points, spread out (no two within 12 m).
-- Observed 2026-12-19: the game's own query worked to about 40 m from the player in
-- the village (live paths 42-72 m long) and failed beyond, the navigation mesh not
-- being streamed that far.
local MIN_HOP, MAX_HOP, GAIN = 12, 40, 15
function M.hop_candidates(maps_, a, b, limit, count)
    local pool = {}
    for _, m in ipairs(maps_) do
        for i = 1, m.count do
            local dxa, dza = m.x[i] - a.x, m.z[i] - a.z
            local da = math.sqrt(dxa * dxa + dza * dza)
            if da >= MIN_HOP and da <= MAX_HOP then
                local dx, dz = m.x[i] - b.x, m.z[i] - b.z
                local db = math.sqrt(dx * dx + dz * dz)
                if db < limit - GAIN then pool[#pool + 1] = { x = m.x[i], y = m.y[i], z = m.z[i], d = db } end
            end
        end
    end
    table.sort(pool, function(p, q) return p.d < q.d end)
    local out = {}
    for _, c in ipairs(pool) do
        local far = true
        for _, o in ipairs(out) do
            if (o.x - c.x) ^ 2 + (o.z - c.z) ^ 2 < 144 then far = false break end
        end
        if far then out[#out + 1] = c end
        if #out >= count then break end
    end
    return out
end

local hop_fail_t = -100

function M.find(a, b)
    local path, len, beyond = M.find_exported(a, b)
    if path == nil and len ~= "no path" then
        -- No exported data here, or the player is off the mesh: ask the game.
        local lp, ll, lb = M.live_find(a, b)
        if lp then return lp, ll, lb end
    end
    if path and (beyond or 0) > 10 and clock.now() - hop_fail_t > 4 then
        -- The exported mesh ends at the area's edge, but that edge may be a dead end
        -- (2026-12-19: a pocket at the village's east side, 262 m from the objective,
        -- was the nearest point to it while the real way out was elsewhere). The
        -- game's own query knows the real connections up to about 100 m: try stepping
        -- stones in the other loaded meshes that are closer to the target.
        local ok, res = pcall(function()
            local end_pt = path[#path]
            local limit = math.sqrt((end_pt.x - b.x) ^ 2 + (end_pt.z - b.z) ^ 2)
            local list = {}
            for _, m in ipairs(maps or {}) do list[#list + 1] = m end
            local cands = M.hop_candidates(list, a, b, limit, 8)
            for _, c in ipairs(cands) do
                local lp, ll = M.live_find(a, { x = c.x, y = c.y, z = c.z })
                if lp then
                    log.info(string.format("pathfind: live hop to (%.0f, %.0f), %.0f m, %.0f m from the target", c.x, c.z, ll, c.d))
                    return { lp, ll, c.d }
                end
            end
            return nil
        end)
        if ok and res then return res[1], res[2], res[3] end
        if not ok then log.warn("pathfind: live hop: " .. tostring(res)) end
        hop_fail_t = clock.now()
    end
    return path, len, beyond
end

function M.find_exported(a, b)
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
    local nodes, len = search(m, ia, ib, #blocks > 0)
    if nodes == nil and len == "no path" and #blocks > 0 and far_from_blocks(a, 3) then
        -- The blocks shut every way out (2026-12-01: the doorway of a village
        -- house was blocked while the player went in for ammo; inside, every
        -- target answered "no path"). A block is a guess that a place is
        -- impassable: when the player has moved away from all of them (not
        -- just stuck at one), forget them and search again.
        log.info("pathfind: no path with " .. #blocks .. " blocks, clearing them")
        M.clear_blocks()
        nodes, len = search(m, ia, ib, false)
    end
    if nodes == nil then return nil, len end
    local path
    if m.v and m.t then
        path = M.smooth(m, nodes, a, b)
        len = M.length(path)
    else
        -- Old files without triangle corners: the triangle centres.
        path = {}
        for k, node in ipairs(nodes) do
            -- conn: a connection between parts of the mesh (stairs, ladder, drop).
            path[k] = { x = m.x[node], y = m.y[node], z = m.z[node], conn = m.conn[node] }
        end
        path[#path + 1] = { x = b.x, y = b.y, z = b.z }
    end
    -- beyond > 0: the path ends at the edge of this area, that much short of the target.
    return path, len, beyond
end

-- Path smoothing (2026-12-01). A path through triangle centres zigzags and
-- turns at the middle of a triangle, so the walker cut corners into door
-- frames and furniture. Instead the path is pulled tight through the shared
-- edges (portals) of the triangles A* chose, the "simple stupid funnel"
-- algorithm; its turns are at mesh corners (wall ends, door frames), and each
-- turn is then moved AGENT_RADIUS to the outside of the bend, where that stays
-- on the mesh. Turn points are marked corner = true; next_point never aims
-- past one.
-- First try (narrowing every portal at both ends) failed in the game
-- (2026-12-01, lodge to the Crude Charm): the mesh's triangles are small, most
-- portal ends lie in the open floor, short portals shrank to points, and the
-- path got a "turn" every 10-30 cm.
M.AGENT_RADIUS = 0.35     -- metres a turn is moved away from the corner
local STEP = 1.0          -- metres between points on the straight stretches
local MIN_TURN = math.rad(8)   -- smaller bends are not turns

local function vert(m, k)
    local o = k * 3
    return { x = m.v[o + 1], y = m.v[o + 2], z = m.v[o + 3] }
end

-- > 0: c lies left of the line a -> b (seen from above, x and z).
local function cross(a, b, c)
    return (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
end

-- Same point seen from above (portals list a mesh corner as separate tables).
local function same(a, b)
    return (a.x - b.x) ^ 2 + (a.z - b.z) ^ 2 < 1e-6
end

-- The edge triangle u shares with triangle v (1-based), as left and right
-- ends seen walking from u to v; nil when they share no edge.
function M.portal(m, u, v)
    local su, shared = {}, {}
    for k = 0, 2 do su[m.t[(u - 1) * 3 + k + 1]] = true end
    for k = 0, 2 do
        local vi = m.t[(v - 1) * 3 + k + 1]
        if su[vi] then shared[#shared + 1] = vi end
    end
    if #shared ~= 2 then return nil end
    local p, q = vert(m, shared[1]), vert(m, shared[2])
    local cu = { x = m.x[u], z = m.z[u] }
    local cv = { x = m.x[v], z = m.z[v] }
    if cross(cu, cv, p) < cross(cu, cv, q) then return q, p end
    return p, q
end

-- Funnel through the portals of the triangles tris (1-based, in order)
-- from s to e: the turn points and e, not s.
local function funnel(m, tris, s, e)
    local portals = { { s, s } }
    for k = 1, #tris - 1 do
        local l, rt = M.portal(m, tris[k], tris[k + 1])
        if l == nil then
            local c = { x = m.x[tris[k + 1]], y = m.y[tris[k + 1]], z = m.z[tris[k + 1]] }
            l, rt = c, c
        end
        portals[#portals + 1] = { l, rt }
    end
    portals[#portals + 1] = { e, e }
    local out = {}
    local apex, left, right = s, s, s
    local ai, li, ri = 1, 1, 1
    local i = 2
    while i <= #portals do
        local pl, pr = portals[i][1], portals[i][2]
        local restart = false
        -- Right side: the new right end narrows the funnel.
        if cross(apex, right, pr) >= 0 then
            if same(apex, right) or cross(apex, left, pr) < 0 then
                right, ri = pr, i
            else
                -- Crossed over the left side: its end is a turn.
                out[#out + 1] = { x = left.x, y = left.y, z = left.z, corner = true }
                apex, ai = left, li
                left, right, li, ri = apex, apex, ai, ai
                i = ai + 1
                restart = true
            end
        end
        if not restart and cross(apex, left, pl) <= 0 then
            if same(apex, left) or cross(apex, right, pl) > 0 then
                left, li = pl, i
            else
                out[#out + 1] = { x = right.x, y = right.y, z = right.z, corner = true }
                apex, ai = right, ri
                left, right, li, ri = apex, apex, ai, ai
                i = ai + 1
                restart = true
            end
        end
        if not restart then i = i + 1 end
    end
    -- The last turn may be the end itself: drop it.
    local last = out[#out]
    if last and same(last, e) then out[#out] = nil end
    out[#out + 1] = { x = e.x, y = e.y, z = e.z }
    return out
end

-- true when p lies inside a triangle of mesh m (seen from above) within 2 m
-- of its height. Triangles are listed in the grid by centre; a large one
-- reaches 2 cells out.
local function inside(m, p)
    local cx, cz = math.floor(p.x / 4), math.floor(p.z / 4)
    for gx = cx - 2, cx + 2 do
        for gz = cz - 2, cz + 2 do
            for _, i in ipairs(m.grid[gx .. ":" .. gz] or {}) do
                local o = (i - 1) * 3
                local a, b, c = vert(m, m.t[o + 1]), vert(m, m.t[o + 2]), vert(m, m.t[o + 3])
                local s1, s2, s3 = cross(a, b, p), cross(b, c, p), cross(c, a, p)
                local eps = 1e-3
                local ins = (s1 >= -eps and s2 >= -eps and s3 >= -eps) or (s1 <= eps and s2 <= eps and s3 <= eps)
                if ins and math.abs(m.y[i] - p.y) < 2 then return true end
            end
        end
    end
    return false
end

local function unit(dx, dz)
    local l = math.sqrt(dx * dx + dz * dz)
    if l < 1e-6 then return 0, 0 end
    return dx / l, dz / l
end

-- true when the straight line a -> b stays on mesh m (points every 0.25 m;
-- the ends themselves are not checked: the player or a target on a shelf
-- may be just off it).
local function seg_inside(m, a, b)
    local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
    local n = math.ceil(math.sqrt(dx * dx + dz * dz) / 0.25)
    for k = 1, n - 1 do
        local f = k / n
        if not inside(m, { x = a.x + dx * f, y = a.y + dy * f, z = a.z + dz * f }) then return false end
    end
    return true
end

-- Turns of a funnel run (pts: s, turns..., e). The funnel stays inside the
-- triangles A* chose, which zigzag; a turn is dropped when the straight
-- line past it stays on the mesh, and so are bends under MIN_TURN. The
-- others move r to the outside of the bend (away from the corner the path
-- wraps), or half that, or stay, whichever keeps both sides on the mesh.
local function ease_turns(m, pts, r)
    local direct = { pts[1] }
    local i = 1
    while i < #pts do
        local j = #pts
        while j > i + 1 and not seg_inside(m, pts[i], pts[j]) do j = j - 1 end
        direct[#direct + 1] = pts[j]
        i = j
    end
    local kept = { direct[1] }
    for k = 2, #direct - 1 do
        local p, c, n = kept[#kept], direct[k], direct[k + 1]
        local ax, az = unit(c.x - p.x, c.z - p.z)
        local bx, bz = unit(n.x - c.x, n.z - c.z)
        local turn = math.abs(math.atan(ax * bz - az * bx, ax * bx + az * bz))
        if turn >= MIN_TURN then kept[#kept + 1] = c end
    end
    kept[#kept + 1] = direct[#direct]
    for k = 2, #kept - 1 do
        local p, c, n = kept[k - 1], kept[k], kept[k + 1]
        local ax, az = unit(c.x - p.x, c.z - p.z)
        local bx, bz = unit(n.x - c.x, n.z - c.z)
        local ox, oz = unit(ax - bx, az - bz)
        for _, f in ipairs({ 1, 0.5 }) do
            local q = { x = c.x + ox * r * f, y = c.y, z = c.z + oz * r * f, corner = true }
            if inside(m, q) and seg_inside(m, p, q) and seg_inside(m, q, n) then
                kept[k] = q
                break
            end
        end
    end
    return kept
end

local function add_points(path, from, to)
    local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
    local d = math.sqrt(dx * dx + dz * dz)
    local n = math.floor(d / STEP)
    for k = 1, n do
        local f = k * STEP / d
        if d - k * STEP < STEP * 0.5 then break end
        path[#path + 1] = { x = from.x + dx * f, y = from.y + dy * f, z = from.z + dz * f }
    end
    path[#path + 1] = to
end

-- Smoothed path from a to b over the A* nodes (1-based): a, then points
-- every STEP metres, the turns (corner) and the mesh connections (conn,
-- stairs, ladders, drops), which split the funnel.
function M.smooth(m, nodes, a, b)
    local r = M.AGENT_RADIUS
    local start = { x = a.x, y = a.y, z = a.z }
    local path = { start }
    local run, from = {}, start
    local function flush(to)
        if #run == 0 then add_points(path, from, to) return end
        local pts = { from }
        for _, q in ipairs(funnel(m, run, from, to)) do pts[#pts + 1] = q end
        pts = ease_turns(m, pts, r)
        for k = 2, #pts do add_points(path, pts[k - 1], pts[k]) end
    end
    -- A start or target off the mesh (an item in boxes, on a shelf; the
    -- player against furniture): the smoothed part runs between the nearest
    -- triangles' centres, and a straight piece joins it. Otherwise the last
    -- line went straight at the target, through the wall in front of the
    -- lodge's herb (2026-12-01).
    local first, last = nodes[1], nodes[#nodes]
    if not inside(m, a) and first <= m.count and not m.conn[first] then
        from = { x = m.x[first], y = m.y[first], z = m.z[first] }
        add_points(path, start, from)
    end
    local goal = { x = b.x, y = b.y, z = b.z }
    local off_end = not inside(m, goal) and last <= m.count and not m.conn[last]
    for _, node in ipairs(nodes) do
        if m.conn[node] or node > m.count then
            local c = { x = m.x[node], y = m.y[node], z = m.z[node], conn = true }
            flush(c)
            run, from = {}, c
        else
            run[#run + 1] = node
        end
    end
    if off_end then
        local c = { x = m.x[last], y = m.y[last], z = m.z[last] }
        flush(c)
        add_points(path, c, goal)
    else
        flush(goal)
    end
    return path
end

function M.length(path)
    local len = 0
    for k = 2, #path do
        local p, q = path[k - 1], path[k]
        len = len + math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2 + (q.z - p.z) ^ 2)
    end
    return len
end

-- A* over the triangles of mesh m from ia to ib: the node list (1-based) and
-- its length over the centres; with use_blocks, triangles under a block are
-- skipped.
search = function(m, ia, ib, use_blocks)
    local g, prev, closed = { [ia] = 0 }, {}, {}
    local heap = {}
    push(heap, dist(m, ia, ib), ia)
    local expanded = 0
    while #heap > 0 do
        local u = pop(heap)[2]
        if u == ib then
            local nodes, node = {}, u
            while node do
                table.insert(nodes, 1, node)
                node = prev[node]
            end
            return nodes, g[ib]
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
local CORNER_REACHED = 0.8   -- metres: a turn this close counts as passed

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
        -- A turn of the smoothed path is walked to, not past; one the player
        -- has reached (CORNER_REACHED) is done.
        if path[i].corner and d2(path[i], p) > CORNER_REACHED then return path[i] end
        acc = acc + d2(path[i], path[i + 1])
        i = i + 1
    end
    local q = path[i]
    if q.conn or q.corner then return q end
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
        if r.corner then break end
    end
    return best
end

-- true when p (x, z) lies inside a triangle of the current mesh within 2 m
-- of its height; nil without corner data. Checks that a smoothed path stays
-- on the walkable surface.
function M.on_triangle(p)
    load_maps()
    local any = false
    for _, m in ipairs(maps) do
        if m.v and m.t then
            any = true
            if inside(m, p) then return true end
        end
    end
    if not any then return nil end
    return false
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
