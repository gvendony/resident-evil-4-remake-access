-- Experiment (debug_probe only): synchronous physics rays with the player's own
-- CharacterController filter used by the RE4-Access mod (layer 2, mask 788,
-- group 12), compared with the filter the radar uses (group 0, every bit but
-- the player's, layer 10). Logs ground and wall hits around the player.
-- Changes nothing in the game.
local log = require("re4access.log")
local M = {}

local sys = sdk.get_native_singleton("via.physics.System")
local cast = sdk.find_type_definition("via.physics.System"):get_method(
    "castRay(via.physics.CastRayQuery, via.physics.CastRayResult)")
local q, r
local frame, runs = 0, 0

local function ray(a, b, group, mask, layer)
    if not q then
        q = sdk.create_instance("via.physics.CastRayQuery"):add_ref()
        r = sdk.create_instance("via.physics.CastRayResult"):add_ref()
    end
    pcall(function() r:call("clear") end)
    q:call("setRay(via.vec3, via.vec3)", Vector3f.new(a.x, a.y, a.z), Vector3f.new(b.x, b.y, b.z))
    q:call("clearOptions")
    q:call("enableNearSort")
    local fi = q:call("get_FilterInfo")
    fi:call("set_Group", group)
    fi:call("set_MaskBits", mask)
    fi:call("set_Layer", layer)
    q:call("set_FilterInfo", fi)
    cast:call(sys, q, r)
    if r:call("get_NumContactPoints") == 0 then return "miss" end
    local cp = r:call("getContactPoint(System.UInt32)", 0)
    local name = "?"
    pcall(function() name = r:call("getContactCollidable(System.UInt32)", 0):call("get_GameObject"):call("get_Name") end)
    return string.format("hit %.2f m (%s)", cp:get_field("Distance"), tostring(name))
end

function M.on_frame()
    if runs >= 1 then return end
    frame = frame + 1
    if frame % 180 ~= 0 then return end
    local ok, err = pcall(function()
        local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
        local p = cm:call("getPlayerContextRef()"):call("get_Position")
        runs = runs + 1
        local filters = {
            { "player filter (2/788/12)", 12, 788, 2 },
            { "radar filter (0/~1/10)", 0, 0xFFFFFFFF & ~1, 10 },
        }
        for _, f in ipairs(filters) do
            log.info(string.format("sync ray probe: %s at (%.1f,%.1f,%.1f)", f[1], p.x, p.y, p.z))
            log.info("sync ray probe:   ground " .. ray({ x = p.x, y = p.y + 1.8, z = p.z }, { x = p.x, y = p.y - 3, z = p.z }, f[2], f[3], f[4]))
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                for _, h in ipairs({ 0.55, 1.35 }) do
                    log.info(string.format("sync ray probe:   dir (%d,%d) height %.2f 6 m: %s", d[1], d[2], h,
                        ray({ x = p.x, y = p.y + h, z = p.z }, { x = p.x + d[1] * 6, y = p.y + h, z = p.z + d[2] * 6 }, f[2], f[3], f[4])))
                end
            end
        end
    end)
    if not ok and frame % 1800 == 0 then log.warn("sync ray probe: " .. tostring(err)) end
end

return M
