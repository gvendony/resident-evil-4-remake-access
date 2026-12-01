-- Debug: positions of navigation map nodes around the player, per map, so
-- their spacing and layout can be judged (are waypoints along the paths?).
local log = require("re4access.log")
local M = {}
local done = false

function M.on_frame()
    if done then return end
    local n = re4access_speech
    if n == nil or n.nav_nodes == nil then return end
    -- Wait for gameplay: the player context exists only in a level.
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local pc = cm and cm:call("getPlayerContextRef()")
    if pc == nil then return end
    done = true
    local ok, err = pcall(function()
        local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
        local p = cm:call("getPlayerContextRef()"):call("get_Position")
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
            sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local found = scene:call("findComponents(System.Type)", sdk.typeof("via.navigation.AIMap"))
        for i = 0, #found do
            local comp = found[i]
            local maps = comp and comp:call("get_Maps")
            local count = maps and maps:call("get_Count") or 0
            for j = 0, count - 1 do
                local m = maps:call("get_Item", j)
                local name = m:call("get_MapName")
                local list, total = n.nav_nodes(m:get_address(), p.x, p.y, p.z, 40, 400)
                if list == nil then
                    log.info("route probe: " .. tostring(name) .. ": " .. tostring(total))
                else
                    local pts = {}
                    for k = 1, math.min(#list, 40) do
                        pts[#pts + 1] = string.format("(%.1f,%.1f,%.1f)", list[k].x, list[k].y, list[k].z)
                    end
                    log.info(string.format("route probe: %s: %d of %s nodes within 40 m of (%.1f,%.1f): %s",
                        tostring(name), #list, tostring(total), p.x, p.z, table.concat(pts, " ")))
                end
            end
        end
    end)
    if not ok then log.warn("route probe: " .. tostring(err)) end
end

return M
