-- Feature modules loaded by re4access_main.lua. Edited here (not in the main
-- script) so that adding a module takes effect on hot reload.
local config = require("re4access.config")

local list = {
    "re4access.reframework_menu",
    "re4access.sound",
    "re4access.settings_menu",
    "re4access.menu_reader",
    "re4access.screen_reader",
    "re4access.action_prompt",
    "re4access.gate_watch",
    "re4access.case_reader",
    "re4access.mouse",
    "re4access.speech_keys",
    "re4access.camera",
    "re4access.orientation",
    "re4access.radar",
    "re4access.walls",
    "re4access.beacons",
    "re4access.traps",
    "re4access.objective_watch",
    "re4access.route",
    "re4access.autowalk",
    "re4access.player_state",
    "re4access.examine",
    "re4access.tracker",
    "re4access.target_list",
    "re4access.box_aim",
    "re4access.interact",
    "re4access.autopickup",
    "re4access.qte",
    "re4access.weapons",
    "re4access.status",
    "re4access.enemies",
    "re4access.aim_assist",
    "re4access.hints",
    "re4access.cutscene",
    "re4access.keybind_report",
    "re4access.selftest",
    "re4access.updater",
    -- Rule-changing assists, both off by default.
    "re4access.combat",
    "re4access.godmode",
}
if config.get("debug_probe") then
    list[#list + 1] = "re4access.gui_probe"
    list[#list + 1] = "re4access.type_dump"
    list[#list + 1] = "re4access.nav_probe"
    list[#list + 1] = "re4access.live_nav_probe"
    list[#list + 1] = "re4access.sync_ray_probe"
    list[#list + 1] = "re4access.box_watch"
    list[#list + 1] = "re4access.remote"
    list[#list + 1] = "re4access.dev_link"
    list[#list + 1] = "re4access.fight_rec"
    list[#list + 1] = "re4access.state_probe"
end
-- Local extensions: re4access/local_features.lua, if present, returns more
-- module names to load.
local ok, extra = pcall(require, "re4access.local_features")
if ok and type(extra) == "table" then
    for _, name in ipairs(extra) do list[#list + 1] = name end
end
return list
