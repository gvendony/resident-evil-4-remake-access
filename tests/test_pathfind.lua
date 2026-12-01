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
    t.near(len, 27.7, 1.0, "length")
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
