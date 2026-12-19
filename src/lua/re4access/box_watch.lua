-- Experiment (debug_probe only): logs every wooden box (chainsaw.GmWoodBox)
-- that breaks, with its name, _BreakLevel and distance from the player, and
-- every shot the player fires with the box nearest to the crosshair, so that
-- the boxes that really break can be told from the ones that do not.
-- Changes nothing in the game.
local log = require("re4access.log")
local M = {}

local state = {}      -- gameobject address string -> { name, lvl }
local frame = 0

local function scene_boxes()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local found = scene:call("findComponents(System.Type)", sdk.typeof("chainsaw.GmWoodBox"))
    local out = {}
    -- Either a Lua-indexable array (0-based, # gives the last index) or a managed array.
    local okn, n = pcall(function() return #found end)
    if okn and type(n) == "number" then
        for i = 0, n do if found[i] then out[#out + 1] = found[i] end end
        return out
    end
    local ok, e = pcall(function() return found:get_elements() end)
    if ok and type(e) == "table" then for _, v in ipairs(e) do out[#out + 1] = v end end
    return out
end

function M.on_frame()
    frame = frame + 1
    if frame % 30 ~= 0 then return end
    if M.reported and not M.count_ok then M.reported = nil end   -- retry until boxes are found
    local ok, err = pcall(function()
        local p = sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
        local list = scene_boxes()
        if not M.reported then
            M.reported = true
            local lv = {}
            for _, b in ipairs(list) do local l = tostring(b:get_field("_BreakLevel")) lv[l] = (lv[l] or 0) + 1 end
            local parts = {}
            for l, n in pairs(lv) do parts[#parts + 1] = "level " .. l .. ": " .. n end
            table.sort(parts)
            M.count_ok = #list > 0
            log.info("box watch: tracking " .. #list .. " boxes (" .. table.concat(parts, ", ") .. ")")
        end
        for _, b in ipairs(list) do
            local go = b:call("get_GameObject")
            local key = tostring(go:get_address())
            local broken = b:call("get_IsBroken") == true
            local s = state[key]
            if not s then
                local lvl = b:get_field("_BreakLevel")
                s = { name = go:call("get_Name"), lvl = lvl, broken = broken }
                state[key] = s
            elseif broken and not s.broken then
                s.broken = true
                local pos = go:call("get_Transform"):call("get_Position")
                local d = math.sqrt((pos.x - p.x) ^ 2 + (pos.z - p.z) ^ 2)
                log.info(string.format("box watch: BROKE %s level %s, %.1f m from the player", s.name, tostring(s.lvl), d))
            end
        end
    end)
    if not ok and frame % 900 == 0 then log.warn("box watch: " .. tostring(err)) end
end

return M
