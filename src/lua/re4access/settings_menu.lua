-- Settings menu (config settings_key, default Backspace; "" turns it off).
-- Every setting that does not need its own key lives here, each with a spoken
-- explanation. Asked for 2026-12-02: too many settings were bound to keys.
--   Up / Down      previous / next setting in the category
--   PageUp / PageDown   previous / next category
--   Left / Right   change the value (Enter and Space change it too)
--   Home / End     first / last setting of the category
--   Backspace      closes. Escape is not taken: the game opens its pause menu on it
--                  (observed 2026-12-02), so the menu just closes itself then.
-- Each setting is spoken as: name, value, then its explanation, then the
-- position ("3 of 9"). The keys are taken from the game while the menu is
-- open (listkeys), like the item and enemy lists.
-- Other modules add their own entries with settings_menu.register(item).
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local listkeys = require("re4access.listkeys")
local M = {}

local VK = { Backspace = 0x08, Back = 0x08, Up = 0x26, Down = 0x28, Left = 0x25, Right = 0x27,
             Enter = 0x0D, Escape = 0x1B, Space = 0x20, Home = 0x24, End = 0x23,
             PageUp = 0x21, PageDown = 0x22 }

-- Item: { key, name, kind = "bool" | "number" | "choice" | "action", desc,
--         category, default, min, max, step, percent, choices = { {value, label} },
--         run = function() for an action, on_change = function(value) }
local CATEGORIES = { "Sounds", "Speech", "Navigation", "Fighting", "Other" }

local items = {
    -- Sounds
    { category = "Sounds", key = "sound_cues", name = "Sound cues", kind = "bool", default = true,
      desc = "Master switch of all the mod's sounds: enemy tones, hits, path tones and the other cues." },
    { category = "Sounds", key = "sound_volume", name = "Sound volume", kind = "number", default = 0.8,
      min = 0, max = 1, step = 0.1, percent = true,
      desc = "How loud all the mod's sounds are. A test tone plays when you change it." },
    { category = "Sounds", key = "enemy_cues", name = "Enemy tones", kind = "bool", default = true,
      desc = "A low tone for each of the three nearest enemies, panned to the side where it is. Higher when it is in front, lower when it is behind you." },
    { category = "Sounds", key = "enemy_cue_volume", name = "Enemy tone volume", kind = "number", default = 0.5,
      min = 0, max = 1, step = 0.1, percent = true,
      desc = "How loud the enemy tones are, compared with the other sounds." },
    { category = "Sounds", key = "trap_cues", name = "Bear trap warnings", kind = "bool", default = true,
      desc = "Says when an armed bear trap is near, with a low tone that gets faster the closer it is, and makes auto-walk go round it." },
    { category = "Sounds", key = "wall_cues", name = "Wall sounds", kind = "bool", default = true,
      desc = "While you move, a tone warns of a wall in your way: higher and faster the closer it is, and from the side where it is. A soft click marks a wall right beside you, and a thud plays when you press into a wall and do not move. Silent when you stand still." },
    { category = "Sounds", key = "wall_cue_range", name = "Wall sound distance", kind = "number", default = 2.0,
      min = 1, max = 4, step = 0.5,
      desc = "How many metres ahead a wall starts to sound. More gives earlier warning, but more sound near walls." },
    { category = "Sounds", key = "wall_cue_volume", name = "Wall sound volume", kind = "number", default = 0.6,
      min = 0, max = 1, step = 0.1, percent = true,
      desc = "How loud the wall sounds are." },
    { category = "Sounds", key = "beacon_cues", name = "Beacons", kind = "bool", default = true,
      desc = "Short sounds from things around you, from the side they are on: a chime for key items, a soft ping for other items and documents, a thud for doors, a tick for ladders and stairs, and a knock for items hidden in a box. Each kind has its own sound." },
    { category = "Sounds", key = "beacon_range", name = "Beacon distance", kind = "number", default = 10,
      min = 4, max = 20, step = 2,
      desc = "How many metres away a thing is heard. Doors and items outside this distance stay silent." },
    { category = "Sounds", key = "beacon_volume", name = "Beacon volume", kind = "number", default = 0.6,
      min = 0, max = 1, step = 0.1, percent = true,
      desc = "How loud the beacons are." },
    { category = "Sounds", key = "beacon_items", name = "Beacons for items", kind = "bool", default = true,
      desc = "Sounds for key items, other items and documents lying around." },
    { category = "Sounds", key = "beacon_doors", name = "Beacons for doors", kind = "bool", default = true,
      desc = "Sounds for doors and gates." },
    { category = "Sounds", key = "beacon_ladders", name = "Beacons for ladders", kind = "bool", default = true,
      desc = "Sounds for ladders and stairs." },
    { category = "Sounds", key = "beacon_crates", name = "Beacons for boxes", kind = "bool", default = true,
      desc = "Sounds for items hidden in boxes. Press C to aim at the box, then use the knife or the gun." },
    { category = "Sounds", key = "beacon_boxes", name = "Beacons for breakable boxes", kind = "bool", default = true,
      desc = "A sharp click from the nearest wooden box on your level. Pitch follows your view: 1000 Hz when the box is level with the crosshair, an octave higher for every 8 degrees above it, lower below it. Look up or down until the click sounds like the middle pitch. Press C to aim at it." },
    { category = "Sounds", key = "hit_cues", name = "Hit sounds", kind = "bool", default = true,
      desc = "A click when an enemy loses health, usually from your hit, and a low tone with the words Enemy down when one dies." },
    { category = "Sounds", key = "route_tone", name = "Path tone", kind = "bool", default = false,
      desc = "Beeps that lead you along a recorded route. Higher when you face the right way, lower when you are off it. Off by default, because a tester was once led astray." },
    { category = "Sounds", name = "Sound test", kind = "action",
      desc = "Plays a tone on the left, in the centre and on the right, to check your headphones. Press Enter.",
      run = function()
          local snd = require("re4access.sound")
          snd.test()
      end },
    { category = "Sounds", name = "Sound guide", kind = "action",
      desc = "Names each of the mod's sounds and plays it: enemies, hits, walls, key items, doors, ladders, boxes. Press Enter and listen.",
      run = function() require("re4access.sound").guide() end },
    -- Speech
    { category = "Speech", key = "read_descriptions", name = "Read menu explanations", kind = "bool", default = true,
      desc = "In the game's menus, read the explanation of an entry after its name." },
    { category = "Speech", key = "announce_blocked", name = "Say Blocked", kind = "bool", default = true,
      desc = "Says Blocked when you keep walking into something. Holding Shift can silence speech, so the wall sounds are the better warning." },
    { category = "Speech", key = "announce_weapon", name = "Announce weapon", kind = "bool", default = true,
      desc = "Says which weapon you take in hand, with its ammunition." },
    { category = "Speech", key = "health_warnings", name = "Health warnings", kind = "bool", default = true,
      desc = "Says once when your health gets low." },
    -- Navigation
    { category = "Navigation", key = "target_scope", name = "Target scope", kind = "choice", default = "room",
      choices = { { "room", "this room only" }, { "all", "the whole area" } },
      desc = "Whether the target keys and lists show only things in the room you are in, or everything in the area." },
    { category = "Navigation", key = "nav_tone", name = "Navigation tone", kind = "bool", default = true,
      desc = "When you press N, a tone sounds from the direction of the next point of the way, higher the closer you face it. Without a chosen target, N leads to the game's objective." },
    { category = "Navigation", key = "nav_hold", name = "Hold N to follow", kind = "bool", default = true,
      desc = "Holding N keeps turning the camera along the way while the tone rises and settles in the centre as you face it. Let go to stop." },
    { category = "Navigation", key = "autowalk_run", name = "Auto-walk runs from enemies", kind = "bool", default = true,
      desc = "While auto-walk takes you somewhere, it runs when an enemy is close, to get away." },
    { category = "Navigation", key = "objective_announce", name = "Announce new objectives", kind = "bool", default = true,
      desc = "Says the new objective and how far and in which direction its map marker is, as soon as the game sets it. O repeats it." },
    { category = "Navigation", key = "auto_pickup", name = "Auto pick up", kind = "bool", default = true,
      desc = "Picks up items by itself when you walk past them, and closes the item screen after it was read." },
    { category = "Navigation", key = "auto_pickup_close", name = "Close item screen", kind = "bool", default = true,
      desc = "After an automatic pick up, closes the item screen once it has been read." },
    { category = "Navigation", key = "mouse_park_auto", name = "Move mouse aside", kind = "bool", default = true,
      desc = "Moves the mouse pointer out of the way when the game starts and when a menu opens, so it does not select things by accident." },
    -- Fighting
    { category = "Fighting", key = "aim_assist_head", name = "Head aim assist", kind = "bool", default = false,
      desc = "While you aim, turns the camera to the head of the nearest enemy in front of you and keeps it there. Does not shoot for you." },
    { category = "Fighting", key = "qte_auto", name = "Grab escape help", kind = "bool", default = true,
      desc = "When an enemy grabs you, presses the escape key for you, the fast presses the game asks for." },
    { category = "Fighting", key = "auto_parry", name = "Auto parry", kind = "bool", default = true,
      desc = "When the game offers a parry, presses the knife key for you. The knife must not be broken." },
    -- Other
    { category = "Other", key = "check_updates", name = "Check for updates", kind = "bool", default = true,
      desc = "Looks for a newer version of the mod on GitHub a little after the game starts, and tells you if there is one." },
    { category = "Other", name = "Update now", kind = "action",
      desc = "Checks for a newer version, and downloads it when there is one. Press Enter.",
      run = function() require("re4access.updater").on_key() end },
    { category = "Other", key = "close_reframework_menu", name = "Close REFramework overlay", kind = "bool", default = true,
      desc = "Closes the REFramework overlay at the start, if it is open, because a screen reader cannot use it." },
}

local open = false
local cat, idx = 1, 1       -- category index, item index within the category
local was_down = false
local esc_down = false

-- Add an entry from another module. Called with the same fields as above.
function M.is_open() return open end

-- Closes the menu if it is open (a grab: its Space would change a setting).
function M.dismiss()
    if not open then return end
    open = false
    listkeys.stop("settings menu")
    log.info("settings menu: closed for a grab")
end

function M.register(item)
    for i, it in ipairs(items) do
        if it.key and it.key == item.key then items[i] = item return end
    end
    items[#items + 1] = item
end

function M.items() return items end
M.CATEGORIES = CATEGORIES

local function in_category(c)
    local out = {}
    for _, it in ipairs(items) do
        if it.category == CATEGORIES[c] then out[#out + 1] = it end
    end
    return out
end

local function current_list() return in_category(cat) end

local function value_of(it)
    local v = config.get(it.key)
    if v == nil then v = it.default end
    return v
end

local function round(x, step)
    return math.floor(x / step + 0.5) * step
end

function M.format(it)
    if it.kind == "action" then return "" end
    local v = value_of(it)
    if it.kind == "bool" then return v and "on" or "off" end
    if it.kind == "number" then
        if it.percent then return string.format("%d percent", math.floor(v * 100 + 0.5)) end
        if v == math.floor(v) then return string.format("%d", v) end
        return string.format("%.1f", v)
    end
    if it.kind == "choice" then
        for _, c in ipairs(it.choices) do
            if c[1] == v then return c[2] end
        end
        return tostring(v)
    end
    return tostring(v)
end

-- Changes an item's value by dir (+1 or -1). Returns the new spoken value.
function M.change(it, dir)
    if it.kind == "action" then
        if it.run then pcall(it.run) end
        return nil
    end
    local v = value_of(it)
    if it.kind == "bool" then
        v = not v
    elseif it.kind == "number" then
        v = round(v + dir * it.step, it.step)
        if v < it.min then v = it.min end
        if v > it.max then v = it.max end
        v = round(v, it.step)
        if math.abs(v) < 1e-9 then v = 0 end
    elseif it.kind == "choice" then
        local pos = 1
        for i, c in ipairs(it.choices) do if c[1] == v then pos = i end end
        pos = (pos - 1 + dir) % #it.choices + 1
        v = it.choices[pos][1]
    end
    config.set(it.key, v)
    if it.on_change then pcall(it.on_change, v) end
    if it.key == "sound_volume" or it.key == "enemy_cue_volume" then
        pcall(function() require("re4access.sound").play("test", { pan = 0 }) end)
    end
    return M.format(it)
end

local function say_item(with_desc)
    local list = current_list()
    local it = list[idx]
    if it == nil then return end
    local head = it.name
    if it.kind ~= "action" then head = head .. ", " .. M.format(it) end
    speech.say(head, true)
    if with_desc ~= false and it.desc then speech.say(it.desc, false) end
    speech.say(string.format("%d of %d", idx, #list), false)
end

local function say_category()
    local list = current_list()
    speech.say(string.format("%s, %d settings", CATEGORIES[cat], #list), true)
    idx = 1
    local it = list[1]
    if it then
        local head = it.name
        if it.kind ~= "action" then head = head .. ", " .. M.format(it) end
        speech.say(head, false)
        if it.desc then speech.say(it.desc, false) end
        speech.say(string.format("1 of %d", #list), false)
    end
end

local function close(msg)
    open = false
    listkeys.stop("settings menu")
    speech.say(msg or "Settings closed", true)
end

local function gameplay()
    local ok, v = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()")
    end)
    return ok and v ~= nil
end

local function open_menu()
    -- RE4ACCESS_CASE_OPEN is not used: observed 2026-12-02 it stays true in free play
    -- (the case's tab bar GUI is always drawn), which kept the menu from ever opening.
    if RE4ACCESS_LIST_OPEN or RE4ACCESS_EXAMINING then
        log.info(string.format("settings menu: not opened, list=%s examining=%s",
            tostring(RE4ACCESS_LIST_OPEN), tostring(RE4ACCESS_EXAMINING)))
        return
    end
    if not gameplay() then
        log.info("settings menu: not opened, no player in the scene")
        return
    end
    open, cat, idx = true, 1, 1
    listkeys.start({ VK.Up, VK.Down, VK.Left, VK.Right, VK.Enter, VK.Space,
                     VK.Home, VK.End, VK.PageUp, VK.PageDown, VK.Backspace }, "settings menu")
    speech.say("Settings. Up and Down move, Left and Right change, Page Up and Page Down change category, Backspace closes", true)
    local list = current_list()
    speech.say(string.format("%s, %d settings", CATEGORIES[cat], #list), false)
    say_item(true)
    log.info("settings menu: opened")
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    local keyname = config.get("settings_key")
    if keyname == nil then keyname = "Backspace" end
    local key_vk = VK[keyname]
    if open then
        was_down = key_vk ~= nil and reframework:is_key_down(key_vk)
        if not fg then return close("Settings closed") end
        local esc = reframework:is_key_down(VK.Escape)
        if esc and not esc_down then esc_down = true return close("Settings closed") end
        esc_down = esc
        for _, vk in ipairs(listkeys.poll()) do
            local list = current_list()
            if vk == VK.Down then
                idx = idx % #list + 1
                say_item(true)
            elseif vk == VK.Up then
                idx = (idx - 2) % #list + 1
                say_item(true)
            elseif vk == VK.Home then
                idx = 1
                say_item(true)
            elseif vk == VK.End then
                idx = #list
                say_item(true)
            elseif vk == VK.PageDown then
                cat = cat % #CATEGORIES + 1
                if #current_list() == 0 then cat = 1 end
                say_category()
            elseif vk == VK.PageUp then
                cat = (cat - 2) % #CATEGORIES + 1
                if #current_list() == 0 then cat = 1 end
                say_category()
            elseif vk == VK.Left or vk == VK.Right or vk == VK.Enter or vk == VK.Space then
                local it = list[idx]
                local dir = (vk == VK.Left) and -1 or 1
                local out = it and M.change(it, dir)
                if out then speech.say(out, true) end
            elseif vk == VK.Backspace then
                return close()
            end
        end
        return
    end
    if key_vk == nil then return end
    local down = reframework:is_key_down(key_vk)
    if down and not was_down then
        log.info("settings menu: key seen, foreground=" .. tostring(fg))
        if fg then open_menu() end
    end
    was_down = down
end

M._VK = VK
return M
