-- Path finding on the exported navigation meshes (data/nav), with places
-- checked in the game (hunter's lodge, chapter 1).
local S = {}

local CORRIDOR = { x = -177.5, y = 10.0, z = 71.5 }   -- lodge upper floor, east
local STUCK = { x = -193.9, y = 10.0, z = 70.8 }      -- where a run-time wall stops the player
local HERB = { x = -194.0, y = 11.1, z = 65.6 }       -- green herb in boxes behind it

function S.player_on_mesh_in_the_lodge(t)
    local pf = require("re4access.pathfind")
    t.eq(pf.on_mesh(CORRIDOR), true, "corridor on mesh")
    t.eq(pf.on_mesh({ x = 500, y = 0, z = 500 }), false, "far point")
end

function S.path_along_the_upper_corridor(t)
    local pf = require("re4access.pathfind")
    local path, len, beyond = pf.find(CORRIDOR, HERB)
    t.ok(path ~= nil, "path found: " .. tostring(len))
    -- 27.7 m through the triangle centres; pulled tight (2026-12-01) 22.3 m,
    -- the straight line is 17.6 m.
    t.near(len, 22.3, 1.0, "length")
    t.eq(beyond, 0, "target on this mesh")
    local last = path[#path]
    t.near(last.x, HERB.x, 0.01, "ends at the target x")
end

function S.block_removes_the_only_way_and_clear_restores_it(t)
    local pf = require("re4access.pathfind")
    local v0 = pf.version
    pf.block({ x = -193.5, y = 10.0, z = 69.9 }, 1.2)
    t.ok(pf.version > v0, "version changes")
    local path, why = pf.find(STUCK, HERB)
    t.eq(path, nil, "no path while blocked")
    t.eq(why, "no path", "reason")
    pf.clear_blocks()
    t.ok(pf.find(STUCK, HERB) ~= nil, "path after clearing")
end

function S.far_target_leads_to_the_area_edge(t)
    local pf = require("re4access.pathfind")
    local path, len, beyond = pf.find(CORRIDOR, { x = 300, y = 0, z = 300 })
    t.ok(path ~= nil, "path toward a far target")
    t.ok(beyond > 100, "beyond the mesh: " .. tostring(beyond))
end

function S.next_point_is_ahead(t)
    local pf = require("re4access.pathfind")
    local path = pf.find(CORRIDOR, HERB)
    local w = pf.next_point(path, CORRIDOR, 2.5)
    local d = math.sqrt((w.x - CORRIDOR.x) ^ 2 + (w.z - CORRIDOR.z) ^ 2)
    t.ok(d >= 1.2, "ahead of the player: " .. d)
end

-- Observed 2026-11-30: from the crucifix room the way to the herb goes north
-- through the doorway (z 76.2) before turning west; a cut corner aimed west
-- into the wall.
function S.next_point_goes_through_the_doorway(t)
    local pf = require("re4access.pathfind")
    local p = { x = -190.9, y = 10.0, z = 74.5 }
    local path = pf.find(p, HERB)
    t.ok(path ~= nil, "path")
    local w = pf.next_point(path, p, 2.5)
    t.ok(w.z >= 75.8, string.format("toward the doorway, got (%.1f, %.1f)", w.x, w.z))
end

function S.next_point_never_cuts_past_a_connection(t)
    local pf = require("re4access.pathfind")
    local p = { x = 0, y = 0, z = 0 }
    local path = {
        { x = 0, y = 0, z = 3 }, { x = 0, y = 0, z = 4, conn = true }, { x = 0, y = 0, z = 8 },
    }
    local w = pf.next_point(path, p, 2.5)
    t.eq(w.z, 4, "stops at the connection")
end

-- Smoothing (2026-12-01): the path is pulled tight through the triangles'
-- shared edges; every point between the ends lies on the mesh, and it has
-- turns where the corridor bends.
function S.smoothed_path_stays_on_the_mesh(t)
    local pf = require("re4access.pathfind")
    local p = { x = -190.9, y = 10.0, z = 74.5 }   -- crucifix room
    for _, pair in ipairs({ { CORRIDOR, HERB }, { p, HERB }, { HERB, CORRIDOR } }) do
        local path = pf.find(pair[1], pair[2])
        t.ok(path ~= nil, "path")
        local off, corners = 0, 0
        for k = 2, #path - 1 do
            if pf.on_triangle(path[k]) ~= true then off = off + 1 end
            if path[k].corner then corners = corners + 1 end
        end
        t.eq(off, 0, "points off the mesh")
        t.ok(corners >= 1, "turns: " .. corners)
    end
end

function S.points_are_at_most_a_step_apart(t)
    local pf = require("re4access.pathfind")
    local path = pf.find(CORRIDOR, HERB)
    for k = 2, #path do
        local d = math.sqrt((path[k].x - path[k - 1].x) ^ 2 + (path[k].z - path[k - 1].z) ^ 2)
        t.ok(d <= 1.51, string.format("gap %.2f at %d", d, k))
    end
end

-- A portal is the shared edge, its ends seen from the walking direction.
function S.portal_is_the_shared_edge_left_and_right(t)
    local pf = require("re4access.pathfind")
    local m = {
        v = { 0, 0, 0,  2, 0, 0,  0, 0, 2,  2, 0, 2 },
        t = { 0, 1, 2,  1, 3, 2 },
        x = { 0.67, 1.33 }, z = { 0.67, 1.33 },
    }
    local l, r = pf.portal(m, 1, 2)
    -- Shared edge (2,0,0)-(0,0,2).
    t.near(l.x + r.x, 2, 0.01, "ends of the shared edge")
    t.ok(l.x ~= r.x, "two ends")
    -- Walking back, left and right swap.
    local bl = pf.portal(m, 2, 1)
    t.near(bl.x, r.x, 0.01, "left back is right forward")
end

-- 2026-12-01 in the game: the first smoothing put a "turn" every 10-30 cm
-- on the way from the lodge corridor to the Crude Charm, so F7 said
-- "walk 1 meters" at every press. Turns must be real bends, apart.
function S.turns_to_the_crude_charm_are_few_and_apart(t)
    local pf = require("re4access.pathfind")
    local charm = { x = -186.6, y = 10.8, z = 77.1 }
    local path = pf.find({ x = -177.8, y = 10.0, z = 71.7 }, charm)
    t.ok(path ~= nil, "path")
    local turns, prev = {}, path[1]
    for k = 2, #path - 1 do
        if path[k].corner then
            local d = math.sqrt((path[k].x - prev.x) ^ 2 + (path[k].z - prev.z) ^ 2)
            turns[#turns + 1] = d
            prev = path[k]
        end
    end
    t.ok(#turns <= 8, "turns: " .. #turns)
    for i, d in ipairs(turns) do t.ok(d >= 0.5, string.format("turn %d only %.2f m after the last", i, d)) end
end

function S.next_point_stops_at_a_turn_and_passes_it_once_reached(t)
    local pf = require("re4access.pathfind")
    local path = {
        { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }, { x = 0, y = 0, z = 2, corner = true },
        { x = 1, y = 0, z = 2 }, { x = 2, y = 0, z = 2 }, { x = 3, y = 0, z = 2 }, { x = 4, y = 0, z = 2 },
    }
    local w = pf.next_point(path, { x = 0, y = 0, z = 0 }, 2.5)
    t.eq(w.z, 2, "the turn first")
    t.eq(w.x, 0, "not past it")
    w = pf.next_point(path, { x = 0, y = 0, z = 1.6 }, 2.5)
    t.ok(w.x >= 2, "after reaching the turn, along the next stretch: " .. w.x)
end

-- 2026-12-01: a block left at a doorway shut the player in a house; from
-- inside, away from it, every target was "no path".
function S.old_blocks_that_shut_the_player_in_are_cleared(t)
    local pf = require("re4access.pathfind")
    pf.clear_blocks()
    pf.block({ x = -193.5, y = 10.0, z = 69.9 }, 1.2)
    local from = { x = -194.0, y = 11.1, z = 65.6 }   -- herb side, 4 m from the block
    local path = pf.find(from, STUCK)
    t.ok(path ~= nil, "path found after clearing the old block")
    pf.block({ x = -193.5, y = 10.0, z = 69.9 }, 1.2)
    t.eq(pf.find(STUCK, HERB), nil, "still blocked right at the block")
    pf.clear_blocks()
end

return S
