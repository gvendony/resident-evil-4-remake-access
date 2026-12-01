-- In-game self test: once the player is in the game, checks that the game
-- types, singletons, fields and methods the mod reads still exist (a game
-- update can rename them), that the native plugin has every function, and
-- that the navigation data covers the player's position. The result goes
-- to the log ("selftest: ...") and to reframework/data/re4access_selftest.txt.
-- Runs again after each hot reload. Nothing is spoken unless a check fails.
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local speech = require("re4access.speech")
local M = {}

local done = false
local wait_until = nil

local TYPES = {
    "chainsaw.CharacterManager", "chainsaw.LevelMapDataManager", "chainsaw.FileManager",
    "chainsaw.ItemManager", "chainsaw.ItemMessageManager", "chainsaw.GmWoodBox", "chainsaw.GmWoodBoxBase",
    "chainsaw.DropItemContext", "chainsaw.LevelMapData.PointItem", "chainsaw.LevelMapData.PointFile",
    "chainsaw.GimmickManager", "chainsaw.MapManager", "via.gui.message",
}
local METHODS = {
    { "chainsaw.CharacterManager", "getPlayerContextRef" }, { "chainsaw.CharacterManager", "get_EnemyContextList" },
    { "chainsaw.FileManager", "getSingleFileData" }, { "chainsaw.FileManager", "IsOpenedFile" },
    { "chainsaw.ItemMessageManager", "getItemNameMsgId" }, { "chainsaw.GmWoodBoxBase", "get_IsBroken" },
    { "chainsaw.LevelMapData.PointFile", "get_DocID" }, { "chainsaw.LevelMapDataManager", "get_CurrentSection" },
    { "chainsaw.GimmickManager", "fireOnChangeNavi" },
}
local FIELDS = {
    { "chainsaw.LevelMapDataManager", "_PointItem" }, { "chainsaw.LevelMapDataManager", "_PointFile" },
    { "chainsaw.LevelMapDataManager", "_PointGate" }, { "chainsaw.LevelMapDataManager", "_PointGimmick" },
    { "chainsaw.DropItemContext", "_SaveCur" }, { "chainsaw.DropItemContext", "_SaveInit" },
}
local SINGLETONS = { "chainsaw.CharacterManager", "chainsaw.LevelMapDataManager", "chainsaw.FileManager", "chainsaw.ItemManager" }
local NATIVE = { "speak", "is_foreground", "mouse_move", "mouse_button", "key_event", "capture_keys", "poll_keys", "capture_info", "update_fetch", "update_poll", "update_launch" }

local function has_method(td, name)
    local t = td
    while t do
        for _, m in ipairs(t:get_methods()) do
            if m:get_name() == name then return true end
        end
        t = t:get_parent_type()
    end
    return false
end

local function has_field(td, name)
    local t = td
    while t do
        for _, f in ipairs(t:get_fields()) do
            if f:get_name() == name then return true end
        end
        t = t:get_parent_type()
    end
    return false
end

-- Runs the checks; returns the list of failures and the number of checks.
function M.run()
    local fails, n = {}, 0
    local function check(ok, what)
        n = n + 1
        if not ok then fails[#fails + 1] = what end
    end
    for _, name in ipairs(TYPES) do check(sdk.find_type_definition(name) ~= nil, "type " .. name) end
    for _, m in ipairs(METHODS) do
        local td = sdk.find_type_definition(m[1])
        check(td ~= nil and has_method(td, m[2]), "method " .. m[1] .. "." .. m[2])
    end
    for _, f in ipairs(FIELDS) do
        local td = sdk.find_type_definition(f[1])
        check(td ~= nil and has_field(td, f[2]), "field " .. f[1] .. "." .. f[2])
    end
    for _, name in ipairs(SINGLETONS) do check(sdk.get_managed_singleton(name) ~= nil, "singleton " .. name) end
    local native = re4access_speech
    for _, name in ipairs(NATIVE) do
        check(native ~= nil and native[name] ~= nil, "plugin function " .. name .. " (restart the game after a plugin update)")
    end
    -- Navigation data for the player's position.
    local okp, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    if okp and p then
        local okm, on = pcall(require("re4access.pathfind").on_mesh, { x = p.x, y = p.y, z = p.z })
        check(okm and on == true, string.format("navigation mesh at the player (%.1f, %.1f, %.1f)", p.x, p.y, p.z))
    end
    return fails, n
end

-- Discovery for features still being built: logs the game members whose
-- names match, so the next version can use the right ones ("discover: ...").
local DISCOVER = {
    { obj = "player", match = { "Weapon", "Equip", "HitPoint", "Health" } },
    { obj = "player_hp", match = { "HitPoint", "Max", "Default", "Rate" } },
    { type = "chainsaw.InventoryManager", match = { "Equip", "Weapon", "Current" } },
    { type = "chainsaw.EquipmentManager", match = { "Equip", "Weapon", "Current" } },
    { type = "chainsaw.WeaponManager", match = { "Equip", "Weapon", "Current" } },
}

local function members(td, words)
    local out, seen = {}, {}
    local t = td
    while t do
        for _, m in ipairs(t:get_methods()) do
            local n = m:get_name()
            for _, w in ipairs(words) do
                if n:find(w, 1, true) and not seen[n] then
                    seen[n] = true
                    out[#out + 1] = n .. "(" .. m:get_num_params() .. ")"
                    break
                end
            end
        end
        t = t:get_parent_type()
        if t and t:get_full_name():find("^System") then break end
    end
    return out
end

function M.discover()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local player = cm and cm:call("getPlayerContextRef()")
    for _, d in ipairs(DISCOVER) do
        pcall(function()
            local obj, td = nil, nil
            if d.obj == "player" then obj = player
            elseif d.obj == "player_hp" then obj = player and player:call("get_HitPoint")
            else
                td = sdk.find_type_definition(d.type)
                obj = sdk.get_managed_singleton(d.type)
            end
            td = td or (obj and obj:get_type_definition())
            if td == nil then
                log.info("discover: " .. tostring(d.obj or d.type) .. " not found")
                return
            end
            log.info("discover: " .. td:get_full_name() .. (obj and " (instance)" or "") .. ": " .. table.concat(members(td, d.match), " "))
        end)
    end
end

local function player_in_game()
    local ok, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    return ok and p ~= nil
end

function M.on_frame()
    if done then return end
    if not player_in_game() then return end
    -- Give the level a few seconds to settle after loading.
    local now = clock.now()
    if wait_until == nil then wait_until = now + 5 return end
    if now < wait_until then return end
    done = true
    local ok, fails, n = pcall(M.run)
    local lines = {}
    if not ok then
        lines[1] = "selftest: error " .. tostring(fails)
        log.error(lines[1])
    elseif #fails == 0 then
        lines[1] = string.format("selftest: PASS, %d checks", n)
        log.info(lines[1])
    else
        lines[1] = string.format("selftest: FAIL, %d of %d checks", #fails, n)
        log.warn(lines[1])
        for _, f in ipairs(fails) do
            lines[#lines + 1] = "  failed: " .. f
            log.warn("selftest failed: " .. f)
        end
        speech.say("Accessibility self test: " .. #fails .. " problems, see the log", false)
    end
    pcall(M.discover)
    pcall(fs.write, "re4access_selftest.txt", os.date("%Y-%m-%d %H:%M:%S") .. "\n" .. table.concat(lines, "\n") .. "\n")
end

return M
