-- Experiment (debug_probe only): ask the game's own navigation mesh for a path
-- through the NavigationSurface that sits on the player's body GameObject, the
-- way the RE4-Access mod (Mmaslo1) does it. Logs whether the component exists,
-- whether queryPathSync answers, and how many polygon nodes come back, for goals
-- 8 m and 30 m away in four directions. Changes nothing in the game.
local log = require("re4access.log")
local M = {}

local frame, runs = 0, 0
local MAX_RUNS = 1

local function try(f)
    local ok, v = pcall(f)
    if ok then return v end
    return "ERR " .. tostring(v)
end

local function body_surface()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local ctx = cm:call("getPlayerContextRef()")
    local body = ctx:call("get_BodyGameObject")
    if not body then return nil, "no body" end
    local surf = body:call("getComponent(System.Type)", sdk.typeof("via.navigation.NavigationSurface"))
    return surf, body:call("get_Name")
end

local function query(surf, from, goal)
    local rep = sdk.create_instance("via.navigation.PathQueryReport", true)
    local ok, res = pcall(function()
        return surf:call("queryPathSync(via.vec3, via.vec3, via.navigation.PathQueryReport)",
            Vector3f.new(from.x, from.y, from.z), Vector3f.new(goal.x, goal.y, goal.z), rep)
    end)
    if not ok then return "ERR " .. tostring(res) end
    local pi = try(function() return rep:call("get_PathInfo") end)
    local n = try(function() return pi:call("getNodeCount()") end)
    return string.format("result=%s nodes=%s", tostring(res), tostring(n))
end

function M.on_frame()
    if runs >= MAX_RUNS then return end
    frame = frame + 1
    if frame % 180 ~= 0 then return end
    local ok, err = pcall(function()
        local surf, name = body_surface()
        local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
        local pos = cm:call("getPlayerContextRef()"):call("get_Position")
        runs = runs + 1
        if not surf then
            log.info(string.format("live nav probe: no NavigationSurface on the player body (%s)", tostring(name)))
            return
        end
        log.info(string.format("live nav probe: body=%s at (%.1f,%.1f,%.1f) surface found", tostring(name), pos.x, pos.y, pos.z))
        -- Goals that are surely on the mesh: points of the exported mesh's own
        -- path toward far targets in four directions, at 10 / 25 / 50 / 100 m
        -- along it. Compares the live answer with the exported mesh.
        local pf = require("re4access.pathfind")
        for _, dir in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local far = { x = pos.x + dir[1] * 200, y = pos.y, z = pos.z + dir[2] * 200 }
            local okp, path = pcall(pf.find, { x = pos.x, y = pos.y, z = pos.z }, far)
            if okp and path then
                local acc, prev, next_d = 0, path[1], { 10, 25, 50, 100 }
                for i = 2, #path do
                    acc = acc + math.sqrt((path[i].x - prev.x) ^ 2 + (path[i].z - prev.z) ^ 2)
                    prev = path[i]
                    if acc >= next_d[1] then
                        log.info(string.format("live nav probe: exported path (%d,%d) %d m, goal (%.1f,%.1f,%.1f): %s",
                            dir[1], dir[2], next_d[1], prev.x, prev.y, prev.z, query(surf, pos, prev)))
                        local lp, ll = pf.live_find({ x = pos.x, y = pos.y, z = pos.z }, prev)
                        local ep, el = pf.find_exported({ x = pos.x, y = pos.y, z = pos.z }, prev)
                        log.info(string.format("live nav probe:   live_find points=%s length=%s; exported points=%s length=%s",
                            lp and #lp or "nil", tostring(ll), ep and #ep or "nil", tostring(el)))
                        table.remove(next_d, 1)
                        if #next_d == 0 then break end
                    end
                end
            else
                log.info(string.format("live nav probe: no exported path (%d,%d)", dir[1], dir[2]))
            end
        end
    end)
    -- Failures (no player yet at the title screen) do not use up a run.
    if not ok and frame % 1800 == 0 then log.warn("live nav probe: " .. tostring(err)) end
end

return M
