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
    route_tone_key = "F10",     -- toggles the guidance beeps
    sound_cues = true,          -- play sound cues (navigation, obstacles, enemies)
    sound_volume = 0.8,         -- master volume of the cues, 0..1
    sound_test_key = "F9",      -- plays left, centre and right test tones
    hit_cues = true,            -- a click when an enemy is hit, a low tone and "Enemy down" when one dies
    close_reframework_menu = true, -- close REFramework's overlay if it is open after start
    check_updates = true,       -- look for a newer release on GitHub when the game starts
    update_key = "F11",         -- downloads an available update (or checks again)
    reframework_menu_key = 110,    -- virtual key of REFramework's menu (re2_fw_config MenuKey_V2)
}

local values = {}
for k, v in pairs(defaults) do values[k] = v end

local loaded = json.load_file(path)
if type(loaded) == "table" then
    for k, v in pairs(loaded) do values[k] = v end
end
json.dump_file(path, values)

function M.get(key) return values[key] end

-- Changes a setting and saves the file.
function M.set(key, value)
    values[key] = value
    json.dump_file(path, values)
end

return M
