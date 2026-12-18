-- Automatic pick-up (config auto_pickup, on by default; toggle key config
-- auto_pickup_key, default 9). Asked for 2026-12-01: "when I walk past an
-- item that can be picked up, pick it up automatically".
-- When an item map point (kind Item, not yet taken, not inside a box) is
-- within REACH of the player, the game shows its interaction prompt, and the
-- interactable nearest the player is that item (not a door or ladder beside
-- it), the mod presses F (Interact) once. Each item is tried at most TRIES
-- times. Documents are left alone: picking one up opens it to read.
-- Not while a menu, the case or one of the mod's lists is open, or while the
-- weapon is raised.
-- After a pick-up the game may show the item on its own screen (Gui_ui3040,
-- "RButton or Escape: Close. Yellow Herb.", observed 2026-12-01), which
-- stops the game until closed: once the name has been read (SHOW seconds)
-- the mod closes it with Escape (config auto_pickup_close, default on).
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local clock = require("re4access.clock")
local M = {}

local KEYS = { ["9"] = 0x39, ["0"] = 0x30 }
local VK_F = 0x46
local REACH = 1.8          -- metres from the player (ground distance)
local MATCH = 1.0          -- the nearest interactable within this of the item
local TRIES = 3
local GAP = 1.5            -- seconds between presses
local was_down = false
local tries = {}           -- point key -> presses
local last_press = -100
local next_check = 0
local tap_frames = nil     -- frames left with the tapped key held
local tap_vk = VK_F
local VK_ESCAPE = 0x1B
local SHOWCASE = "Gui_ui3040"
local SHOW = 1.5
local watch_until = -100   -- after our press: close the item screen until then
local shown_since = nil

local function enabled()
    local v = config.get("auto_pickup")
    return v == nil or v == true
end

local function player()
    return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()")
end

local function busy()
    if RE4ACCESS_LIST_OPEN then return true end
    local mr = package.loaded["re4access.menu_reader"]
    if mr and mr.menu_active and mr.menu_active() then return true end
    local ok, holding = pcall(function() return player():call("get_IsHolding") end)
    if ok and holding == true then return true end
    return false
end

-- The item point to pick up now, or nil.
function M.candidate(p)
    local orientation = require("re4access.orientation")
    local interact = require("re4access.interact")
    local items = orientation.points_of({ "Item" }, REACH, false)
    for _, pt in ipairs(items) do
        local key = pt.key or (pt.name .. tostring(pt.pos.x))
        -- Not in a box (break it first) nor locked (a shrine or chest: F
        -- opens the key item screen, observed 2026-12-01 at a wayshrine).
        local in_box = pt.name and (pt.name:find("in a box", 1, true) or pt.name:find(", locked", 1, true))
        if not in_box and math.abs(pt.pos.y - p.y) < 1.5 and (tries[key] or 0) < TRIES then
            -- The interactable nearest the player must be this item.
            local near = interact.nearby(p)
            local first = near[1]
            if first and not first.needs_item
                and (first.pos.x - pt.pos.x) ^ 2 + (first.pos.z - pt.pos.z) ^ 2 <= MATCH * MATCH then
                return pt, key
            end
        end
    end
    return nil
end

local function key_event(vk, down)
    local n = re4access_speech
    if n and n.key_event then n.key_event(vk, down) end
end

function M.on_unload()
    if tap_frames then key_event(tap_vk, false) tap_frames = nil end
end

function M.on_frame()
    if tap_frames then
        tap_frames = tap_frames - 1
        if tap_frames <= 0 then key_event(tap_vk, false) tap_frames = nil end
    end
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    local vk = KEYS[config.get("auto_pickup_key") or "9"]
    if vk then
        local down = reframework:is_key_down(vk)
        if down and not was_down and fg then
            local on = not enabled()
            config.set("auto_pickup", on)
            speech.say(on and "Auto pick up on" or "Auto pick up off", true)
        end
        was_down = down
    end
    if not enabled() or not fg or tap_frames then return end
    local t = clock.now()
    -- The item screen after our own pick-up: close it once it has been read.
    if t < watch_until and config.get("auto_pickup_close") ~= false then
        local hints = package.loaded["re4access.hints"]
        if hints and hints.drawn and hints.drawn(SHOWCASE) then
            shown_since = shown_since or t
            if t - shown_since >= SHOW then
                watch_until, shown_since = -100, nil
                tap_vk = VK_ESCAPE
                key_event(VK_ESCAPE, true)
                tap_frames = 6
                log.info("auto pickup: item screen closed")
            end
            return
        end
    end
    if t < next_check or t - last_press < GAP then return end
    next_check = t + 0.15
    local ok, err = pcall(function()
        local pc = player()
        if pc == nil then return end   -- title screen, loading
        local pos = pc:call("get_Position")
        if pos == nil or busy() then return end
        local interact = require("re4access.interact")
        if not interact.prompt_shown() then return end
        local pt, key = M.candidate({ x = pos.x, y = pos.y, z = pos.z })
        if pt == nil then return end
        tries[key] = (tries[key] or 0) + 1
        last_press = t
        tap_vk = VK_F
        key_event(VK_F, true)
        tap_frames = 6
        watch_until, shown_since = t + 5, nil
        speech.say("Picking up " .. tostring(pt.name), false)
        log.info("auto pickup: " .. tostring(pt.name) .. " try " .. tries[key])
    end)
    if not ok and tostring(err) ~= M.last_error then
        M.last_error = tostring(err)
        log.warn("auto pickup: " .. M.last_error)
    end
end

return M
