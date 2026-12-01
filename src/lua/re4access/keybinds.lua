-- Keyboard bindings of the game's commands (chainsaw.KeyBindCommandType), so
-- hints and icons can name the actual key ("Escape: Back").
--
-- chainsaw.KeyBindManager is not a managed singleton (observed 2026-11-29), so
-- its instance is captured when the game itself calls one of its lookup
-- methods. Hooks cannot be removed, so they are installed once per game
-- session and the captured instance is kept in a global across hot reloads.
local log = require("re4access.log")
local M = {}

local MANAGER = "chainsaw.KeyBindManager"
local td = sdk.find_type_definition(MANAGER)

local function capture(args)
    local ok, obj = pcall(sdk.to_managed_object, args[2])
    if ok and obj ~= nil and RE4ACCESS_KEYBIND_MANAGER == nil then
        RE4ACCESS_KEYBIND_MANAGER = obj
        log.info("keybinds: manager captured")
    end
end

if td ~= nil and not RE4ACCESS_KEYBIND_HOOKED then
    RE4ACCESS_KEYBIND_HOOKED = true
    for _, sig in ipairs({
        "getCurrentBindingKey(System.UInt32)",
        "getCurrentBindingKeys(chainsaw.KeyBindCommandType)",
        "getCurrentKeyBindSettings(chainsaw.KeyBindCommandType)",
        "getCurrentKeyBindSettings()",
        "getCommandHashs(System.String)",
    }) do
        local m = td:get_method(sig)
        if m then
            local ok, err = pcall(sdk.hook, m, capture, function(retval) return retval end)
            if not ok then log.warn("keybinds: hook " .. sig .. " failed: " .. tostring(err)) end
        end
    end
end

-- Enum name -> value for KeyBindCommandType, value -> name for via.hid.KeyboardKey.
local commands, key_names = nil, nil
local names_by_id = nil

local function load_enums()
    commands, key_names = {}, {}
    local ct = sdk.find_type_definition("chainsaw.KeyBindCommandType")
    if ct then
        for _, f in ipairs(ct:get_fields()) do
            if f:is_static() then
                local ok, v = pcall(f.get_data, f, nil)
                if ok and type(v) == "number" then commands[f:get_name():lower()] = v end
            end
        end
    end
    local kt = sdk.find_type_definition("via.hid.KeyboardKey")
    if kt then
        for _, f in ipairs(kt:get_fields()) do
            if f:is_static() then
                local ok, v = pcall(f.get_data, f, nil)
                if ok and type(v) == "number" and key_names[v] == nil then key_names[v] = f:get_name() end
            end
        end
    end
end

-- Spoken names for via.hid.KeyboardKey enum names that are not plain letters.
local SPOKEN = {
    Return = "Enter", Escape = "Escape", Space = "Space", Back = "Backspace", Tab = "Tab",
    LShift = "Left Shift", RShift = "Right Shift", LControl = "Left Ctrl", RControl = "Right Ctrl",
    LMenu = "Left Alt", RMenu = "Right Alt", Up = "Up Arrow", Down = "Down Arrow",
    Left = "Left Arrow", Right = "Right Arrow", Prior = "Page Up", Next = "Page Down",
}

local function spoken_key(name)
    if SPOKEN[name] then return SPOKEN[name] end
    local d = name:match("^Alpha(%d)$") or name:match("^D(%d)$")
    if d then return d end
    return name
end

-- Enum name of a command id (debug reports).
function M.command_name(id)
    if commands == nil then load_enums() end
    if names_by_id == nil then
        names_by_id = {}
        local ct = sdk.find_type_definition("chainsaw.KeyBindCommandType")
        if ct then
            for _, f in ipairs(ct:get_fields()) do
                if f:is_static() then
                    local ok, v = pcall(f.get_data, f, nil)
                    if ok and type(v) == "number" then names_by_id[v] = f:get_name() end
                end
            end
        end
    end
    return names_by_id[id]
end

function M.ready()
    return RE4ACCESS_KEYBIND_MANAGER ~= nil
end

-- Icon tags whose name differs from the command (observed in hint texts).
-- ESCAPE_KNIFE (grab: escape with the knife) and PARRY are the knife key.
-- Tested 2026-12-01 in a village fight: with Space alone pressed during a
-- grab, the knife came out and the grab ended within two seconds. (0.1.3
-- named the Shot key after a playtester's report; that was wrong.)
local ALIASES = { evskip = "eventskip", pause = "openmenu", opensubmenu = "opensubmenu",
    escapeknife = "meleehold", parry = "meleehold" }

-- Command id for an icon tag or command name: "QUICK_TURN-FIX" -> QuickTurn.
function M.command_for(tag)
    if commands == nil then load_enums() end
    local name = tag:gsub("%-%u+$", ""):gsub("^UI_", ""):gsub("_", ""):lower()
    return commands[ALIASES[name] or name]
end

-- Spoken key names bound to a command id, e.g. "Space" or "E or Enter"; nil if unknown.
function M.keys_for(command)
    local mgr = RE4ACCESS_KEYBIND_MANAGER
    if mgr == nil or command == nil then return nil end
    if key_names == nil then load_enums() end
    local ok, list = pcall(function()
        return mgr:call("getCurrentBindingKeys(chainsaw.KeyBindCommandType)", command)
    end)
    if not ok or list == nil then return nil end
    local names, seen = {}, {}
    local count = list:call("get_Count") or 0
    for i = 0, count - 1 do
        local okk, k = pcall(list.call, list, "get_Item", i)
        if okk and type(k) == "userdata" then
            local okv, v = pcall(function() return k:get_field("value__") end)
            k = okv and v or nil
        end
        if okk and k ~= nil and k ~= 0 then
            local n = spoken_key(key_names[k] or tostring(k))
            if not seen[n] then
                seen[n] = true
                names[#names + 1] = n
            end
        end
    end
    if #names == 0 then return nil end
    return table.concat(names, " or ")
end

-- Key for an icon tag, or nil.
function M.key_for_icon(tag)
    return M.keys_for(M.command_for(tag))
end

return M
