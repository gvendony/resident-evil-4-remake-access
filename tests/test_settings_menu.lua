-- The settings menu (Backspace in gameplay): opening, moving, changing, the
-- explanations, and the defaults table covering every entry.
local mock = require("mock")
local S = {}

local VK = { Backspace = 0x08, Up = 0x26, Down = 0x28, Left = 0x25, Right = 0x27,
             Enter = 0x0D, PageDown = 0x22, PageUp = 0x21, End = 0x23 }

local function in_game()
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0) } }),
    } })
end

local function press(mod, vk, hooked)
    if hooked then
        mock.capture_queue[#mock.capture_queue + 1] = vk
        mod.on_frame()
    else
        mock.keys[vk] = true
        mod.on_frame()
        mock.keys[vk] = nil
        mod.on_frame()
    end
end

function S.every_entry_has_an_explanation_and_a_default(t)
    local sm = require("re4access.settings_menu")
    local config = require("re4access.config")
    local seen_cat = {}
    for _, c in ipairs(sm.CATEGORIES) do seen_cat[c] = true end
    for _, it in ipairs(sm.items()) do
        t.ok(it.name and it.name ~= "", "name")
        t.ok(it.desc and #it.desc > 20, "explanation of " .. it.name)
        t.ok(seen_cat[it.category], "known category for " .. it.name)
        if it.kind ~= "action" then
            t.ok(it.key ~= nil, "key of " .. it.name)
            t.ok(config.get(it.key) ~= nil, "defaults table holds " .. it.key)
            if it.kind == "number" then t.ok(it.min < it.max and it.step > 0, "range of " .. it.name) end
        else
            t.ok(type(it.run) == "function", "action of " .. it.name)
        end
    end
end

function S.opens_in_gameplay_only(t)
    local sm = require("re4access.settings_menu")
    press(sm, VK.Backspace)
    t.eq(mock.take_said(), "", "silent outside the game")
    in_game()
    press(sm, VK.Backspace)
    local said = mock.take_said()
    t.contains(said, "Settings.", "opens")
    t.contains(said, "Sounds, ", "first category")
    t.contains(said, "Sound cues, on", "first entry with its value")
    t.contains(said, "Master switch", "and its explanation")
    t.contains(said, "1 of ", "and its position")
    t.ok(mock.captured ~= nil, "keys taken from the game while open")
    press(sm, VK.Backspace, true)
    t.contains(mock.take_said(), "Settings closed", "Backspace closes")
    t.eq(mock.captured, nil, "keys given back")
end

function S.moves_and_changes_values(t)
    in_game()
    local sm = require("re4access.settings_menu")
    local config = require("re4access.config")
    press(sm, VK.Backspace)
    mock.take_said()
    press(sm, VK.Enter, true)
    t.contains(mock.take_said(), "off", "Enter switches a switch")
    t.eq(config.get("sound_cues"), false, "saved")
    press(sm, VK.Left, true)
    t.eq(config.get("sound_cues"), true, "any change key switches it back")
    mock.take_said()
    press(sm, VK.Down, true)
    t.contains(mock.take_said(), "Sound volume, 80 percent", "number shown as percent")
    press(sm, VK.Left, true)
    t.contains(mock.take_said(), "70 percent", "one step down")
    for _ = 1, 12 do press(sm, VK.Left, true) end
    t.eq(config.get("sound_volume"), 0, "stops at the minimum")
    for _ = 1, 15 do press(sm, VK.Right, true) end
    t.eq(config.get("sound_volume"), 1, "stops at the maximum")
    press(sm, VK.Up, true)
    press(sm, VK.Up, true)
    t.contains(mock.take_said(), "of ", "wraps around")
end

function S.categories_and_choices(t)
    in_game()
    local sm = require("re4access.settings_menu")
    local config = require("re4access.config")
    press(sm, VK.Backspace)
    mock.take_said()
    press(sm, VK.PageDown, true)
    t.contains(mock.take_said(), "Speech, ", "next category")
    press(sm, VK.PageDown, true)
    t.contains(mock.take_said(), "Target scope, this room only", "a choice shows its label")
    press(sm, VK.Right, true)
    t.eq(config.get("target_scope"), "all", "choice changed")
    press(sm, VK.PageUp, true)
    press(sm, VK.PageUp, true)
    t.contains(mock.take_said(), "Sounds, ", "back to the first")
end

function S.other_modules_can_add_entries(t)
    in_game()
    local sm = require("re4access.settings_menu")
    sm.register({ category = "Fighting", key = "x_test", name = "Extra", kind = "bool", default = true,
                  desc = "An entry registered by another module for the test." })
    local found = false
    for _, it in ipairs(sm.items()) do if it.key == "x_test" then found = true end end
    t.ok(found, "registered")
end

function S.freed_keys_are_unbound_and_old_files_migrate(t)
    local config = require("re4access.config")
    t.eq(config.get("sound_test_key"), "", "sound test key")
    t.eq(config.get("update_key"), "", "update key")
    t.eq(config.get("route_tone_key"), "", "path tone key")
    t.eq(config.get("aim_assist_key"), "", "aim assist key")
    t.eq(config.get("auto_pickup_key"), "", "auto pick up key")
    -- A file saved before the menu still holds F9/F10/F11.
    package.loaded["re4access.config"] = nil
    mock.files["re4access_config.json"] = '{"sound_test_key": "F9", "route_tone_key": "F10", "update_key": "F11"}'
    config = require("re4access.config")
    t.eq(config.get("sound_test_key"), "", "migrated sound test key")
    t.eq(config.get("update_key"), "", "migrated update key")
end

return S
