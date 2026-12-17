-- Smaller pieces: text cleaning, crafting materials, box aim, examine spots.
local mock = require("mock")
local S = {}

function S.clean_drops_tags_and_placeholders(t)
    local T = require("re4access.gui_text")
    t.eq(T.clean("  Hello <COLOR FF0000>world</COLOR>  "), "Hello world", "tags")
    t.eq(T.clean("Time {0:D2}:{1:D2}"), "Time", "format placeholders")
    t.eq(T.clean("WtiWtiWti"), nil, "layout placeholder")
    t.eq(T.clean("#Rejected# CH_Mes_Main"), nil, "unresolved key")
    t.eq(T.clean("???"), "Not found yet", "unknown entry")
    t.eq(T.clean("Request:???"), nil, "label of an unknown entry")
    t.eq(T.clean("Who? Me?"), "Who? Me?", "ordinary question marks kept")
    t.eq(T.clean("Line one\r\nLine two ."), "Line one Line two.", "newlines and spacing")
end

function S.prompt_icons_say_their_meaning(t)
    package.loaded["re4access.keybinds"] = { key_for_icon = function(name)
        return ({ ["ESCAPE_KNIFE-F"] = "Space or XButton2", ["ACTION-F"] = "F" })[name] end }
    local T = require("re4access.gui_text")
    t.eq(T.clean("<ICON ESCAPE_KNIFE-F>"), "Space or XButton2: knife escape, press now", "grab")
    t.eq(T.clean("<ICON ACTION-F>"), "F: action, press now", "kick")
end

function S.grab_assist_mashes_space(t)
    local q = require("re4access.qte")
    local grab = mock.obj({ methods = { get_GameObject = mock.obj({ methods = { get_Name = "Gui_ui2191_Grab_3" } }) } })
    for _ = 1, 12 do q.on_gui_element(grab) q.on_frame() end
    t.contains(mock.take_said(), "Grabbed, breaking free", "announced")
    local presses = 0
    for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == 0x20 and c[3] then presses = presses + 1 end end
    t.ok(presses >= 2, "Space pressed repeatedly: " .. presses)
    mock.native_calls = {}
    for _ = 1, 12 do q.on_frame() end
    local last_space = nil
    for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == 0x20 then last_space = c[3] end end
    t.ok(last_space ~= true, "Space let go after the grab")
end

function S.icon_names(t)
    local T = require("re4access.gui_text")
    t.eq(T.icon_name("QUICK_TURN-FIX"), "Quick Turn", "action icon")
    t.eq(T.icon_name("R_D"), nil, "glyph code")
    t.eq(T.icon_name("UI_TAB_LEFT_TOP"), "", "tab arrow")
end

function S.recipe_materials_are_summed(t)
    mock.singletons["chainsaw.ItemManager"] = mock.obj({ fields = { ["<ItemMessageManager>k__BackingField"] = mock.obj() } })
    mock.typedef("chainsaw.ItemMessageManager"):get_method("getItemNameMsgId").impl = function(_, id) return id end
    mock.typedef("via.gui.message"):get_method("get(System.Guid)").impl = function(_, id)
        return ({ [1] = "Gunpowder", [2] = "Green Herb" })[id]
    end
    local items = require("re4access.items")
    local function req(id, n) return mock.obj({ fields = { _ItemID = id, _RequiredNum = n } }) end
    local arr = mock.obj()
    arr.elements = { req(2, 1), req(1, 5), req(2, 1) }
    local recipe = mock.obj({ fields = { _RequiredItems = arr } })
    t.eq(items.recipe_materials(recipe), "Green Herb 2, Gunpowder 5")
end

-- Wooden boxes in the scene (chainsaw.GmWoodBox) for box aim.
local function box(x, y, z, broken)
    local go = mock.obj({ methods = { get_Transform = mock.obj({ methods = { get_Position = mock.vec(x, y, z) } }) } })
    return mock.obj({ type = "chainsaw.GmWoodBox", methods = { get_GameObject = go, get_IsBroken = function() return broken[1] end } })
end

local function setup_scene(boxes, points)
    local scene = mock.obj({ methods = {
        ["findComponents(System.Type)"] = function()
            local arr = {}
            for i, b in ipairs(boxes) do arr[i - 1] = b end   -- managed arrays index from 0
            return setmetatable(arr, { __len = function() return #boxes - 1 end })
        end,
    } })
    mock.singletons["native:via.SceneManager"] = mock.obj({ methods = { ["get_CurrentScene()"] = scene } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsAiming = false } }),
        get_EnemyContextList = mock.list({}),
    } })
    local o = {}
    function o.points_of() return points end
    function o.where() return 5, "ahead", 0 end
    package.loaded["re4access.orientation"] = o
end

local function press_c(m)
    mock.keys[0x43] = true
    m.on_frame()
    mock.keys[0x43] = nil
    m.on_frame()
end

function S.box_aim_prefers_the_box_holding_an_item(t)
    local near = box(0, 0, 2, { false })                  -- a jar on a shelf, nearest
    local herb1, herb2 = box(0, 0, 6, { false }), box(0.5, 0, 6, { false })
    setup_scene({ near, herb1, herb2 }, {
        { kind = "Item", name = "Green Herb, in a box: C aims at the box", pos = mock.vec(0.2, 0, 6) },
    })
    local ba = require("re4access.box_aim")
    local aim = require("re4access.aim_assist")
    mock.time = 5
    press_c(ba)
    local said = mock.take_said()
    t.contains(said, "Box, 5 meters, ahead, 2 boxes here", "the herb's stack")
    t.eq(aim.queue_size(), 2, "both boxes of the stack queued")
end

function S.box_aim_nearest_without_items_and_skips_broken(t)
    local broken = box(0, 0, 1, { true })
    local near = box(0, 0, 2, { false })
    setup_scene({ broken, near }, {})
    local ba = require("re4access.box_aim")
    local aim = require("re4access.aim_assist")
    mock.time = 5
    press_c(ba)
    t.eq(aim.queue_size(), 1, "only the unbroken box")
end

function S.box_aim_none_and_debounce(t)
    setup_scene({}, {})
    local ba = require("re4access.box_aim")
    mock.time = 5
    press_c(ba)
    press_c(ba)                       -- same second: ignored
    t.eq(mock.take_said(), "No box nearby", "said once")
    mock.time = 7
    press_c(ba)
    t.eq(mock.take_said(), "No box nearby", "again after a second")
end

function S.box_aim_knife_hint_when_close(t)
    setup_scene({ box(0, 0, 1.2, { false }) }, {})
    local ba = require("re4access.box_aim")
    mock.time = 5
    press_c(ba)
    t.contains(mock.take_said(), "Knife: hold Space", "knife hint")
end

local function player_with_hp(hp)
    local hpobj = mock.obj({ methods = { get_CurrentHitPoint = function() return hp[1] end, get_DefaultHitPoint = 1000 } })
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_HitPoint = hpobj, get_Position = mock.vec(0, 0, 0) } }),
    } })
end

function S.status_key_says_health_and_ammo(t)
    player_with_hp({ 750 })
    local st = require("re4access.status")
    mock.keys[0x48] = true
    st.on_frame()
    t.contains(mock.take_said(), "Health 75 percent. No weapon")
end

function S.health_warnings_on_band_changes(t)
    local hp = { 1000 }
    player_with_hp(hp)
    local st = require("re4access.status")
    local function frame(time) mock.time = time st.on_frame() end
    frame(1)
    t.eq(mock.take_said(), "", "nothing at start")
    hp[1] = 400
    frame(2)
    t.eq(mock.take_said(), "Health half", "half")
    hp[1] = 200
    frame(3)
    t.contains(mock.take_said(), "Health danger, 20 percent", "danger")
    frame(4)
    t.eq(mock.take_said(), "", "said once")
    hp[1] = 900
    frame(5)
    t.eq(mock.take_said(), "Health good", "healed")
end

local function setup_weapon(state)
    mock.singletons["chainsaw.ItemManager"] = mock.obj({ fields = { ["<ItemMessageManager>k__BackingField"] = mock.obj() } })
    mock.typedef("chainsaw.ItemMessageManager"):get_method("getItemNameMsgId").impl = function(_, id) return id end
    mock.typedef("via.gui.message"):get_method("get(System.Guid)").impl = function(_, id)
        return ({ [274835456] = "SG-09 R", [1] = "Shotgun" })[id]
    end
    local pe = mock.obj({ type = "chainsaw.PlayerEquipment", methods = {
        getEquipWeaponItem = function()
            return mock.obj({ methods = { get_ItemId = state.id }, fields = {
                _CurrentAmmoCount = state.loaded,
                ["<_DefaultWeaponDefine>k__BackingField"] = mock.obj({ fields = { _AmmoMax = 10 } }),
            } })
        end,
    } })
    local scene = mock.obj({ methods = { ["findComponents(System.Type)"] = function()
        return setmetatable({ [0] = pe }, { __len = function() return 0 end })
    end } })
    mock.singletons["native:via.SceneManager"] = mock.obj({ methods = { ["get_CurrentScene()"] = scene } })
end

function S.weapon_change_is_announced(t)
    local state = { id = 274835456, loaded = 10 }
    setup_weapon(state)
    local w = require("re4access.weapons")
    mock.time = 1
    w.on_frame()
    t.eq(mock.take_said(), "", "first weapon not announced")
    state.id, state.loaded = 1, 4
    mock.time = 2
    w.on_frame()
    t.eq(mock.take_said(), "Shotgun, 4 loaded", "change announced")
    state.loaded = 3
    mock.time = 3
    w.on_frame()
    t.eq(mock.take_said(), "", "shooting is not a change")
end

function S.status_includes_the_weapon(t)
    setup_weapon({ id = 274835456, loaded = 7 })
    player_with_hp({ 1000 })
    local st = require("re4access.status")
    t.eq(st.status_line(), "Health 100 percent. SG-09 R, 7 loaded")
end

local function holder(name, x, z, types)
    local trs = {}
    for i, ty in ipairs(types) do trs[i] = mock.obj({ methods = { get_Type = ty } }) end
    local go = mock.obj({ methods = { get_Name = name,
        get_Transform = mock.obj({ methods = { get_Position = mock.vec(x, 0, z) } }) } })
    return mock.obj({ type = "chainsaw.InteractHolder", methods = { get_Triggers = mock.list(trs), get_GameObject = go } })
end

function S.interact_lists_buttons_not_area_triggers(t)
    local hs = { holder("LevelAreaHit_x", 0, 1, { 1 }), holder("door", 0, 3, { 2, 4 }), holder("far", 0, 30, { 2 }) }
    local scene = mock.obj({ methods = { ["findComponents(System.Type)"] = function()
        local arr = {}
        for i, h in ipairs(hs) do arr[i - 1] = h end
        return setmetatable(arr, { __len = function() return #hs - 1 end })
    end } })
    mock.singletons["native:via.SceneManager"] = mock.obj({ methods = { ["get_CurrentScene()"] = scene } })
    local o = { }
    function o.name_near(pos) return pos.z == 3 and "Plank door" or nil end
    function o.where() return 3, "ahead", 0 end
    package.loaded["re4access.orientation"] = o
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0) } }) } })
    local it = require("re4access.interact")
    local list = it.nearby({ x = 0, y = 0, z = 0 })
    t.eq(#list, 1, "only the door")
    t.eq(list[1].name, "Plank door", "named after the map point")
    mock.keys[0x55] = true
    it.on_frame()
    t.contains(mock.take_said(), "Things to use, 1. Up and Down, Enter goes there, Backspace closes. Plank door, 3 meters, ahead, needs a key item, 1 of 1", "list opened")
    mock.keys[0x55] = false
    mock.keys[0x08] = true
    it.on_frame()
    mock.keys[0x08] = false
    t.contains(mock.take_said(), "Closed", "Backspace closes")
end

-- 2026-12-01, windmill farm: unnamed objects were all "Interaction point".
function S.interact_names_objects_by_their_game_names(t)
    local it = require("re4access.interact")
    t.eq(it.name_of("gm91_005_00_0_\u{306F}\u{3057}\u{3054}"), "Ladder", "ladder")
    t.eq(it.name_of("gm84_639_00_0_\u{5927}\u{98A8}\u{8ECA}\u{30EC}\u{30D0}\u{30FC}"), "Windmill lever", "windmill lever")
    t.eq(it.name_of("Before"), nil, "unknown")
end

function S.selftest_reports_missing_api(t)
    local st = require("re4access.selftest")
    local fails, n = st.run()
    t.ok(n > 30, "checks run: " .. n)
    -- The mock has the types but no method or field lists: those must fail.
    local joined = table.concat(fails, "; ")
    t.contains(joined, "method chainsaw.FileManager.getSingleFileData", "method check")
    t.not_contains(joined, "plugin function", "mock plugin is complete")
end

function S.selftest_writes_its_file_once_in_game(t)
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(-177.5, 10.0, 71.5) } }),
    } })
    local st = require("re4access.selftest")
    mock.time = 1
    st.on_frame()
    t.eq(mock.files["re4access_selftest.txt"], nil, "waits for the level")
    mock.time = 7
    st.on_frame()
    t.contains(mock.files["re4access_selftest.txt"], "selftest: FAIL", "result written")
end

function S.auto_pickup_presses_F_by_an_item_only(t)
    local herb = { name = "Green Herb", kind = "Item", key = "herb", pos = { x = 1, y = 0, z = 0 } }
    local boxed = { name = "Red Herb, in a box: C aims at the box", kind = "Item", key = "boxed", pos = { x = 0, y = 0, z = 1 } }
    local items = { herb }
    package.loaded["re4access.orientation"] = { points_of = function() return items end }
    local nearest = { pos = herb.pos }
    local prompt = true
    package.loaded["re4access.interact"] = { prompt_shown = function() return prompt end,
        nearby = function() return { nearest } end }
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0), get_IsHolding = false } }) } })
    package.loaded["re4access.autopickup"] = nil
    local ap = require("re4access.autopickup")
    local function f_presses()
        local n = 0
        for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == 0x46 and c[3] then n = n + 1 end end
        return n
    end
    mock.native_calls = {}
    mock.time = 50
    ap.on_frame()
    t.eq(f_presses(), 1, "F pressed by the herb")
    t.contains(mock.take_said(), "Picking up Green Herb", "announced")
    -- The game shows the item; after it has been read the mod closes it.
    local shown = true
    package.loaded["re4access.hints"] = { drawn = function(n) return shown and n == "Gui_ui3040" or nil end }
    local function esc()
        for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == 0x1B and c[3] then return true end end
        return false
    end
    for i = 1, 8 do mock.time = 50 + i * 0.05 ap.on_frame() end
    t.ok(not esc(), "item screen left open while it is read")
    for i = 1, 40 do mock.time = 50.5 + i * 0.05 ap.on_frame() end
    t.ok(esc(), "item screen closed with Escape")
    shown = false
    -- A door is nearer than the item: leave it.
    for i = 1, 10 do mock.time = 50 + i * 0.1 ap.on_frame() end
    mock.native_calls = {}
    nearest = { pos = { x = -1, y = 0, z = 0 } }
    mock.time = 60
    ap.on_frame()
    t.eq(f_presses(), 0, "not when a door is the nearest interactable")
    -- In a box: never.
    items = { boxed }
    nearest = { pos = boxed.pos }
    mock.time = 70
    ap.on_frame()
    t.eq(f_presses(), 0, "not an item in a box")
    -- Locked in a shrine: never (F would open the key item screen).
    items = { { name = "Antique Pipe, locked: needs Old Wayshrine Key", kind = "Item", key = "pipe", pos = herb.pos } }
    nearest = { pos = herb.pos, needs_item = true }
    mock.time = 75
    ap.on_frame()
    t.eq(f_presses(), 0, "not a locked item")
    -- No prompt: nothing.
    items, nearest, prompt = { herb }, { pos = herb.pos }, false
    mock.time = 80
    ap.on_frame()
    t.eq(f_presses(), 0, "not without the game's prompt")
end

-- 2026-12-01: the Antique Pipe lies in a wayshrine that takes the Old
-- Wayshrine Key; the lock's trigger lists the accepted items.
function S.interact_names_the_key_a_lock_needs(t)
    package.loaded["re4access.items"] = { name = function(id) return id == 119256000 and "Old Wayshrine Key" or nil end }
    local arr = mock.obj()
    arr.elements = { mock.obj({ fields = { Item = 119256000 } }) }
    local container = mock.obj({ fields = { _Trigger = mock.obj({ fields = { _ItemSuccess = arr } }) } })
    package.loaded["re4access.interact"] = nil
    local it = require("re4access.interact")
    t.eq(it.required_items(container), "Old Wayshrine Key", "key named")
    t.eq(it.required_items(mock.obj()), nil, "unknown trigger")
    package.loaded["re4access.items"] = nil
end

-- 2026-12-01: the demo's route led a playtester astray in the full game.
function S.routes_stay_on_their_own_levels(t)
    package.loaded["re4access.route"] = nil
    local route = require("re4access.route")
    local demo = { maps = { "AIMap_loc70", "AIMap_loc72" } }
    t.ok(route.matches(demo, { "AIMap_loc72" }), "demo route in the demo")
    t.ok(not route.matches(demo, { "NavMesh_Loc4000", "NavMesh_Loc4010" }), "not in the full game")
    t.ok(not route.matches(demo, {}), "not when the maps are unknown")
    t.ok(route.matches({}, { "NavMesh_Loc4000" }), "a route without maps everywhere")
    t.eq(require("re4access.config").get("route_tone"), false, "guidance beeps off by default")
    -- The chapter 1 route starts where the full game starts too.
    local f = io.open(mock.root .. "/data/routes/demo_chapter1.json", "rb")
    local ch1 = mock.json_decode(f:read("a"))
    f:close()
    t.ok(route.matches(ch1, { "NavMesh_Loc4000", "NavMesh_Loc4010", "NavMesh_Loc4011" }), "chapter 1 route in the full game")
    t.ok(route.matches(ch1, { "AIMap_loc72" }), "and in the demo")
    t.ok(not route.matches(ch1, { "NavMesh_Loc4300" }), "not in the village")
end

-- 2026-12-01: GitHub updater. A newer release is announced; the key fetches
-- the checksums and the installer, checks its hash and hands it over.
function S.updater_finds_downloads_verifies_and_launches(t)
    local up = require("re4access.updater")
    t.ok(up.newer("0.1.10", "0.1.9"), "numeric compare")
    t.ok(not up.newer("0.1", "0.1.0"), "0.1 equals 0.1.0")
    t.ok(up.newer("0.2", "0.1.1"), "minor")
    t.eq(up.checksum_of("ab12  RE4Access-0.2.zip\r\nCD34  RE4Access-Setup-0.2.exe\r\n", "RE4Access-Setup-0.2.exe"), "CD34", "checksum line")

    local fetched, launched, results = {}, nil, {}
    local n = re4access_speech
    n.update_fetch = function(url, file) fetched[#fetched + 1] = { url, file } return true end
    n.update_poll = function() return table.remove(results, 1) end
    n.update_launch = function(path) launched = path return true end
    package.loaded["re4access.updater"] = nil
    up = require("re4access.updater")
    local v = up.VERSION
    local newer = "9.9.9"
    local body = '{"tag_name": "v' .. newer .. '", "assets": [' ..
        '{"browser_download_url": "https://github.com/x/releases/download/v9.9.9/RE4Access-9.9.9.zip"},' ..
        '{"browser_download_url": "https://github.com/x/releases/download/v9.9.9/RE4Access-Setup-9.9.9.exe"},' ..
        '{"browser_download_url": "https://github.com/x/releases/download/v9.9.9/SHA256SUMS.txt"}]}'

    mock.time = 0
    up.on_frame()
    t.eq(#fetched, 0, "waits after loading")
    mock.time = 30
    up.on_frame()
    t.eq(#fetched, 1, "checks the latest release")
    t.contains(fetched[1][1], "/releases/latest", "GitHub API")
    results[1] = { ok = true, status = 200, body = body }
    up.on_frame()
    local said = mock.take_said()
    t.contains(said, "RE4 Access 9.9.9 is available", "announced")
    t.contains(said, "settings menu and choose Update now", "says how, the key is unbound by default")

    up.on_key()   -- what the menu's Update now does
    t.contains(fetched[2][1], "SHA256SUMS.txt", "checksums first")
    results[1] = { ok = true, status = 200, body = "AAAA  RE4Access-9.9.9.zip\nBEEF  RE4Access-Setup-9.9.9.exe\n" }
    up.on_frame()
    t.eq(fetched[3][2], "RE4Access-Setup-9.9.9.exe", "installer saved under its name")
    results[1] = { ok = true, status = 200, path = "C:/Temp/RE4Access/RE4Access-Setup-9.9.9.exe", sha256 = "DEAD" }
    up.on_frame()
    t.eq(launched, nil, "a wrong checksum is not launched")
    t.contains(mock.take_said(), "does not match", "says so")

    -- Up to date: a manual check says it.
    package.loaded["re4access.updater"] = nil
    up = require("re4access.updater")
    fetched = {}
    up.on_key()
    results[1] = { ok = true, status = 200, body = '{"tag_name": "v' .. v .. '"}' }
    up.on_frame()
    t.contains(mock.take_said(), "is up to date", "up to date")
end

-- 2026-12-01, a playtester: the knife escape took left clicks (Shot).
function S.grab_assist_uses_shot_for_a_knife_escape(t)
    package.loaded["re4access.qte"] = nil
    local q = require("re4access.qte")
    mock.time = 10
    RE4ACCESS_ICONS = { ESCAPE_KNIFE = 9.8 }
    for _ = 1, 12 do q.on_frame() end
    t.contains(mock.take_said(), "Grabbed, breaking free", "the knife prompt alone starts the assist")
    local shifts = 0
    for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == 0xA1 and c[3] then shifts = shifts + 1 end end
    t.ok(shifts >= 2, "Right Shift pressed repeatedly: " .. shifts)
    mock.time = 20
    mock.native_calls = {}
    for _ = 1, 12 do q.on_frame() end
    local last_shift
    for _, c in ipairs(mock.native_calls) do if c[1] == "key_event" and c[2] == 0xA1 then last_shift = c[3] end end
    t.ok(last_shift ~= true, "Right Shift let go after the prompt")
    RE4ACCESS_ICONS = nil
end

-- 2026-12-01, a playtester asked for a hit indicator.
function S.hits_and_kills_are_heard(t)
    local en = mock.obj({ methods = { get_Position = mock.vec(0, 0, 5) } })
    local hpv = 100
    en.methods.get_HitPoint = function() return mock.obj({ methods = { get_CurrentHitPoint = function() return hpv end } }) end
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = {
        get_EnemyContextList = function() return mock.list({ en }) end,
        ["getPlayerContextRef()"] = mock.obj({ methods = { get_Position = mock.vec(0, 0, 0) } }),
    } })
    package.loaded["re4access.enemies"] = nil
    local e = require("re4access.enemies")
    local played = {}
    package.loaded["re4access.sound"].play = function(cue) played[#played + 1] = cue end
    e.check_hits({ x = 0, y = 0, z = 0 }, 0)
    hpv = 60
    e.check_hits({ x = 0, y = 0, z = 0 }, 0)
    t.eq(played[1], "hit", "hit cue")
    hpv = 0
    e.check_hits({ x = 0, y = 0, z = 0 }, 0)
    t.eq(played[2], "kill", "kill cue")
    t.contains(mock.take_said(), "Enemy down", "said")
    package.loaded["re4access.sound"] = nil
    package.loaded["re4access.enemies"] = nil
end

-- 2026-12-01: a dozen enemy tones at once made Windows turn the whole mix down.
function S.enemy_cues_are_few_and_staggered(t)
    package.loaded["re4access.enemies"] = nil
    local e = require("re4access.enemies")
    local near = {}
    for i = 6, 1, -1 do near[#near + 1] = { d = i * 2, dx = 0, dz = i * 2 } end
    local plan = e.cue_plan(near, 0, 0.5)
    t.eq(#plan, 3, "three nearest only")
    t.eq(plan[1].delay, 0, "the nearest at once")
    t.ok(plan[2].delay > 0 and plan[3].delay > plan[2].delay, "the others one after another")
    t.ok(plan[1].opts.volume <= 0.5 and plan[1].opts.volume > plan[3].opts.volume, "quieter, nearest loudest")
    package.loaded["re4access.enemies"] = nil
end

-- 2026-12-01: auto-walk holds W itself, so a W the user pressed to take over
-- went unnoticed and Leon kept running. The plugin tells the user's keys
-- apart (physical_key_down).
function S.autowalk_stops_when_the_user_presses_w_or_shift(t)
    local aw = require("re4access.autowalk")
    t.eq(aw.user_took_over(), false, "nothing pressed")
    mock.keys[0x57] = true          -- the W auto-walk sends
    t.eq(aw.user_took_over(), false, "auto-walk's own W")
    mock.physical[0x57] = true
    t.eq(aw.user_took_over(), true, "the user's W")
    mock.physical[0x57] = nil
    mock.physical[0xA0] = true
    t.eq(aw.user_took_over(), true, "the user's Shift")
    mock.physical[0xA0] = nil
    mock.keys[0x53] = true
    t.eq(aw.user_took_over(), true, "S as before")
end

return S
