-- One snapshot of the game as the mod sees it. Every field says how far it can
-- be trusted:
--   confirmed    read directly from a game value the mod already relies on
--   estimated    derived or guessed (the note says from what)
--   unavailable  no way to read it now (the reason says why)
-- Reading only: nothing here sends input or writes game state.
local M = {}

local MAX_ENEMIES, MAX_TARGETS, TARGET_RANGE = 20, 30, 120   -- 120 m: the range of the select action

local function num(v)
    if type(v) == "number" and v == v and v > -math.huge and v < math.huge then return v end
    return nil
end
local function round(v) v = num(v) return v and math.floor(v * 100 + 0.5) / 100 or nil end
local function vec(p) return p and { x = round(p.x), y = round(p.y), z = round(p.z) } or nil end

local function read(status, note, fn)
    local ok, v = pcall(fn)
    if not ok then return { status = "unavailable", reason = tostring(v):sub(1, 200) } end
    if v == nil then return { status = "unavailable", reason = "nothing to read now" } end
    return { status = status, value = v, note = note }
end
local function confirmed(fn) return read("confirmed", nil, fn) end
local function estimated(note, fn) return read("estimated", note, fn) end
local function unavailable(reason) return { status = "unavailable", reason = reason } end
-- The game's JSON writer turns an empty list into null, so a list says its length.
local function counted(field)
    if field.status ~= "unavailable" then field.count = #field.value end
    return field
end

local function module(name) return require("re4access." .. name) end

local function player()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    return cm and cm:call("getPlayerContextRef()")
end

local function game(pc, menu)
    return {
        player_present = confirmed(function() return pc ~= nil end),
        foreground = confirmed(function() return re4access_speech.is_foreground() and true or false end),
        state = estimated("from the player object and the menu lists; loading, death and cutscenes are not told apart",
            function()
                if pc == nil then return "no_player" end
                if menu then return "menu" end
                return "gameplay"
            end),
        chapter = unavailable("no known way to read it"),
        objective = confirmed(function() return module("orientation").objective_text() end),
        area_maps = estimated("navigation maps matching the level; may include others",
            function() return module("pathfind").map_names() end),
    }
end

local function player_state(pc, p)
    if pc == nil then return unavailable("no player") end
    local function flag(getter) return confirmed(function() return pc:call(getter) == true end) end
    local max = nil
    local health = confirmed(function()
        local _, cur, top = module("status").health()
        max = top
        return num(cur)
    end)
    return {
        position = confirmed(function() return vec(p) end),
        view_yaw = confirmed(function()
            local a = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
            local s = module("config").get("camera_axis_sign") or -1
            return round(math.deg(math.atan(a.x * s, a.z * s)))
        end),
        on_navmesh = estimated("within reach of an exported navigation mesh",
            function() return module("pathfind").on_mesh(p) end),
        health = health,
        health_max = estimated("the getter for the maximum is not verified", function() return num(max) end),
        crouching = flag("get_IsCrouch"),
        weapon_raised = flag("get_IsHolding"),
    }
end

local function weapon()
    return confirmed(function()
        local w = module("weapons").current()
        return w and { id = w.id, name = w.name, loaded = w.loaded, base_capacity = w.capacity }
    end)
end

local function enemy_list(p)
    if p == nil then return unavailable("no player") end
    return counted(confirmed(function()
        local enemies, out = module("enemies"), {}
        for _, e in ipairs(enemies.live()) do
            local seen = enemies.visible(e.ctx)
            out[#out + 1] = { position = vec(e.pos), health = num(e.hp),
                distance = round(math.sqrt((e.pos.x - p.x) ^ 2 + (e.pos.z - p.z) ^ 2)),
                -- From rays cast a moment ago.
                in_sight = seen == nil and "unknown" or (seen and "yes" or "no") }
        end
        table.sort(out, function(a, b) return a.distance < b.distance end)
        while #out > MAX_ENEMIES do out[#out] = nil end
        return out
    end))
end

local function point(o, pt)
    local d, direction, height = o.where(pt.pos)
    return { name = pt.name, kind = pt.kind, position = vec(pt.pos), distance = round(d), direction = direction,
        height = round(height) }
end

local function targets(p)
    if p == nil then return unavailable("no player") end
    return counted(confirmed(function()
        local o, out = module("orientation"), {}
        for _, pt in ipairs(o.points_of({ "Objective", "Door", "Item", "Object", "Ladder", "Document", "Person" },
                TARGET_RANGE)) do
            out[#out + 1] = point(o, pt)
            if #out >= MAX_TARGETS then break end
        end
        return out
    end))
end

local function navigation(p)
    if p == nil then return unavailable("no player") end
    local o = module("orientation")
    local selected = o.selected_target()
    return {
        selected_target = confirmed(function() return selected and point(o, selected) end),
        next_waypoint = estimated("path computed on the exported mesh, not proven walkable", function()
            return selected and vec((o.waypoint_for(selected, p)))
        end),
        auto_walking = confirmed(function() return module("autowalk").active() end),
    }
end

local FEATURES = { "qte_auto", "auto_pickup", "aim_assist_head", "combat_autopilot", "god_mode", "debug_probe",
    "sound_cues", "enemy_cues", "wall_cues", "beacon_cues", "hit_cues" }

function M.snapshot()
    local okp, pc = pcall(player)
    if not okp then pc = nil end
    local p = nil
    pcall(function() p = vec(pc:call("get_Position")) end)
    local okm, menu = pcall(function() return module("menu_reader").menu_active() end)
    menu = okm and menu == true
    local features = {}
    for _, key in ipairs(FEATURES) do features[key] = module("config").stored(key) end
    local loaded = {}
    for name in pairs(package.loaded) do
        local short = name:match("^re4access%.(.+)$")
        if short then loaded[#loaded + 1] = short end
    end
    table.sort(loaded)
    return {
        game = game(pc, menu),
        player = player_state(pc, p),
        weapon = weapon(),
        enemies = enemy_list(p),
        targets = targets(p),
        navigation = navigation(p),
        interaction = {
            prompt_shown = confirmed(function() return module("interact").prompt_shown() end),
            menu_open = confirmed(function() return menu end),
            mod_list_open = confirmed(function() return RE4ACCESS_LIST_OPEN == true end),
            reframework_menu_open = confirmed(function() return reframework:is_drawing_ui() == true end),
            grabbed = confirmed(function() return module("qte").grabbed() end),
        },
        ashley = unavailable("the mod has no support for her yet"),
        mod = { features = features, modules = loaded, paused_by_test = module("qa.controller").paused() },
    }
end

return M
