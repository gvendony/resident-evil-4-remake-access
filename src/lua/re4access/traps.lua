-- Bear traps (chainsaw.GmLegHoldTrap; config trap_cues, default on).
-- 2026-12-19: the examine list called a leg-hold trap just "Object", and the player
-- walked into it. The component's _Routine/_Rno/IsHide tell its state (see is_armed).
-- For every armed trap within TRAP_RANGE of the player:
--   a spoken warning once ("Bear trap, 5 meters, ahead right"), again after the
--     player has been 12 m away;
--   a low square tone panned to its side, faster the closer it is, from 3 m;
--   pathfind.block around it, so auto-walk routes go round (cleared when sprung).
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local sound = require("re4access.sound")
local speech = require("re4access.speech")
local M = {}

local TRAP_RANGE, TONE_RANGE, FORGET = 7, 3, 12
local BLOCK_RADIUS = 1.0
local SCAN_EVERY, COMPONENT_EVERY = 0.4, 5

local traps = {}          -- address string -> { comp, pos, announced, blocked }
local last_scan, last_components, next_tone = -10, -10, 0
local frame = 0

-- Pure: is this trap armed? Observed 2026-12-19: routine 4 / rno 1 traps are hidden
-- and dormant (IsHide true, not drawn); sprung traps are routine 3 / rno 2; the enemy-side
-- ones routine 0 / rno 2. So a live armed trap is one that is not hidden and neither of those.
function M.is_armed(routine, rno, hide)
    if routine == nil or rno == nil or hide ~= false then return false end
    return routine ~= 3 and routine ~= 4 and rno ~= 2
end

-- Pure: seconds between tones for a distance (nil when out of range).
function M.tone_interval(d)
    if d == nil or d > TONE_RANGE then return nil end
    return 0.15 + 0.55 * (d / TONE_RANGE)
end

local function player()
    local ok, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    return ok and p or nil
end

local armed
local function refresh_components()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local found = scene:call("findComponents(System.Type)", sdk.typeof("chainsaw.GmLegHoldTrap"))
    local list = {}
    local okn, n = pcall(function() return #found end)
    if okn and type(n) == "number" then
        for i = 0, n do if found[i] then list[#list + 1] = found[i] end end
    else
        local ok, e = pcall(function() return found:get_elements() end)
        if ok and type(e) == "table" then for _, v in ipairs(e) do list[#list + 1] = v end end
    end
    local seen = {}
    for _, c in ipairs(list) do
        local go = c:call("get_GameObject")
        local key = tostring(go:get_address())
        seen[key] = true
        if not traps[key] then
            local pos = go:call("get_Transform"):call("get_Position")
            traps[key] = { comp = c, pos = { x = pos.x, y = pos.y, z = pos.z }, name = go:call("get_Name") }
        else
            traps[key].comp = c
        end
    end
    for key in pairs(traps) do if not seen[key] then traps[key] = nil end end
    local total, up = 0, 0
    for _, t in pairs(traps) do total = total + 1 if armed(t) then up = up + 1 end end
    if total ~= M.last_total or up ~= M.last_armed then
        M.last_total, M.last_armed = total, up
        log.info(string.format("traps: %d bear traps in the scene, %d armed", total, up))
    end
end

armed = function(t)
    local ok, r, n, h = pcall(function() return t.comp:get_field("_Routine"), t.comp:get_field("_Rno"), t.comp:call("get_IsHide") end)
    return ok and M.is_armed(r, n, h)
end

function M.on_frame()
    if not config.get("trap_cues") then return end
    frame = frame + 1
    local now = clock.now()
    if now - last_scan < SCAN_EVERY then return end
    last_scan = now
    local ok, err = pcall(function()
        local p = player()
        if not p then return end
        if now - last_components > COMPONENT_EVERY then
            last_components = now
            refresh_components()
        end
        local pf = require("re4access.pathfind")
        local orientation = require("re4access.orientation")
        local nearest
        for key, t in pairs(traps) do
            local dx, dz = t.pos.x - p.x, t.pos.z - p.z
            local d = math.sqrt(dx * dx + dz * dz)
            local up = armed(t)
            if up and math.abs(t.pos.y - p.y) < 3 then
                if d <= TRAP_RANGE and not t.announced then
                    t.announced = true
                    local dist, words = orientation.where(t.pos)
                    speech.say(string.format("Bear trap, %d meters, %s", math.floor((dist or d) + 0.5), words or ""), true)
                    log.info(string.format("traps: armed %s at (%.1f,%.1f,%.1f), %.1f m", t.name, t.pos.x, t.pos.y, t.pos.z, d))
                end
                if d > FORGET then t.announced = false end
                if not t.blocked and d < 40 then
                    t.blocked = true
                    pf.block(t.pos, BLOCK_RADIUS)
                end
                if d <= TONE_RANGE and (nearest == nil or d < nearest.d) then nearest = { d = d, t = t } end
            elseif t.blocked and not up then
                t.blocked = false      -- sprung or gone: the block expires with the others
            end
        end
        if nearest and now >= next_tone then
            local iv = M.tone_interval(nearest.d)
            local pan = 0
            pcall(function()
                local a = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
                local sgn = config.get("camera_axis_sign") or -1
                local view = math.deg(math.atan(a.x * sgn, a.z * sgn))
                local bearing = math.deg(math.atan(nearest.t.pos.x - p.x, nearest.t.pos.z - p.z))
                -- yaw grows to the left (as in walls.lua): right of the view is view - bearing
                pan = math.max(-1, math.min(1, math.sin(math.rad(view - bearing)) * 1.3))
            end)
            sound.play("trap", { pan = pan, volume = 0.7 })
            next_tone = now + (iv or 0.5)
        end
    end)
    if not ok and frame % 600 == 0 then log.warn("traps: " .. tostring(err)) end
end

return M
