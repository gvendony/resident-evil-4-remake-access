-- Settings in reframework/data/re4access_config.json. Missing keys use defaults.
local M = {}
local path = "re4access_config.json"

local defaults = {
    debug_probe = false,       -- developer tools: GUI text log, remote control, dev messages
    mouse_park_auto = true,    -- move the mouse pointer aside at start and when a menu opens
    mouse_park_key = "Home",   -- key that moves the pointer aside; "" to disable
    stop_speech_key = "Control", -- key that stops the mod's speech; "" to disable
    read_descriptions = true,  -- after a menu entry, also read its explanation (queued)
    -- Camera without a mouse (gameplay only). Key names: Left Right Up Down
    -- Comma Period End Home Insert Delete PageUp PageDown; "" disables a key.
    -- The game binds its camera to the arrow keys itself (observed in the key
    -- bindings), so continuous turning by the mod is off by default.
    camera_left = "", camera_right = "", camera_up = "", camera_down = "",
    camera_snap_left = "Comma", camera_snap_right = "Period", camera_level = "End",
    camera_speed = 8,           -- mouse counts per frame while a turn key is held
    camera_vertical_speed = 5,
    hints_key = "F1",           -- reads the button hints of the current screen
    skip_cutscene_key = "F2",   -- skips a cutscene while its pause overlay is shown
    target_info_key = "F3",     -- speak the selected target (distance, direction)
    target_prev_key = "F5",     -- previous nearby target
    target_next_key = "F6",     -- next nearby target
    target_face_key = "N",      -- turn toward the path / selected target (TLOU navigation assistance); was X
    target_face_key2 = "F7",    -- the same, alternative key
    category_prev_key = "PageUp",   -- previous target category (doors, items, ...)
    category_next_key = "PageDown", -- next target category
    camera_axis_sign = -1,      -- -1: the camera looks along its -Z axis
    announce_blocked = true,    -- say "Blocked" when walking into an obstacle
    radar_key = "F4",           -- obstacle distances in eight directions
    autowalk_key = "F8",        -- walk to the selected target (assist); again to stop
    route_tone = false,         -- guidance beeps toward the next point of a recorded route (off: 2026-12-01, a playtester was led astray)
    route_tone_key = "",        -- toggles the guidance beeps (now in the settings menu)
    sound_cues = true,          -- play sound cues (navigation, obstacles, enemies)
    sound_volume = 0.8,         -- master volume of the cues, 0..1
    sound_test_key = "",        -- plays left, centre and right test tones (now in the settings menu)
    enemy_cue_volume = 0.5,     -- level of the enemy tones, 0..1 (only the 3 nearest sound)
    hit_cues = true,            -- a click when an enemy is hit, a low tone and "Enemy down" when one dies
    close_reframework_menu = true, -- close REFramework's overlay if it is open after start
    check_updates = true,       -- look for a newer release on GitHub when the game starts
    update_key = "",            -- downloads an available update (now in the settings menu)
    reframework_menu_key = 110,    -- virtual key of REFramework's menu (re2_fw_config MenuKey_V2)
    settings_key = "Backspace",    -- opens the settings menu (gameplay only); "" disables
    settings_version = 2,          -- 2: sound test, path tone, update and aim keys moved into the menu
    -- Settings that used to be read by the code only (defaults as the code assumed them):
    enemy_cues = true, qte_auto = true, auto_parry = true, announce_weapon = true, health_warnings = true,
    auto_pickup = true, auto_pickup_close = true, autowalk_run = true,
    aim_assist_head = false, target_scope = "room", tracker_range = 80,
    -- Keys given up on 2026-12-02 (the settings menu does these now); "" = unbound.
    aim_assist_key = "", auto_pickup_key = "",
    qa_voice = "",           -- SAPI voice for the test status messages ("" = the screen reader, the default)
    qa_status_key = "F10",   -- reads the test status aloud (only while the test bridge is on)
    beacon_cues = true, beacon_range = 10, beacon_volume = 0.6,
    beacon_items = true, beacon_doors = true, beacon_ladders = true, beacon_crates = true, beacon_boxes = true,
    nav_tone = true, nav_hold = true,    -- navigation key (N): direction tone, hold to follow
    objective_announce = true,   -- says a new objective and where it is (objective_watch.lua)
    trap_cues = true,   -- bear traps: spoken warning, tone, auto-walk goes round (traps.lua)
    wall_cues = true, wall_cue_range = 2.0, wall_cue_volume = 0.6,   -- wall sounds (walls.lua)
}
local FREED_KEYS = { "sound_test_key", "route_tone_key", "update_key", "aim_assist_key", "auto_pickup_key" }

local values = {}
for k, v in pairs(defaults) do values[k] = v end

local loaded = json.load_file(path)
if type(loaded) == "table" then
    for k, v in pairs(loaded) do values[k] = v end
    -- Files written before settings_version 2 hold the old key defaults (F9, F10, F11).
    if (tonumber(loaded.settings_version) or 1) < 2 then
        for _, k in ipairs(FREED_KEYS) do values[k] = "" end
        values.settings_version = 2
    end
end
json.dump_file(path, values)

local held_by = {}
local overrides = {}

function M.get(key)
    if held_by[key] ~= nil then return overrides[key] end
    return values[key]
end

-- Temporary values that win over the stored ones and are never saved: the
-- test system uses them to pause automatic input (a lost session leaves the
-- user's file as it was). `owner` names who asked, so only that one lifts it.

function M.hold(owner, key, value)
    held_by[key] = owner
    overrides[key] = value
end

function M.release(owner)
    for key, who in pairs(held_by) do
        if who == owner then held_by[key], overrides[key] = nil, nil end
    end
end

-- The value the user stored, ignoring any hold.
function M.stored(key) return values[key] end

-- Changes a setting and saves the file.
function M.set(key, value)
    values[key] = value
    json.dump_file(path, values)
end

return M
