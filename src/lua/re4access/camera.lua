-- Camera control without a mouse. Sends relative mouse movement through the
-- plugin, so the game's own camera logic turns exactly as with a mouse.
--   hold camera_left/right/up/down keys: continuous turn / look up and down
--   camera_snap_left/right: turn exactly 45 degrees (closed loop on the camera's yaw)
--   camera_level: bring the view back to horizontal
-- Only during gameplay: never while a menu list is shown, so menus cannot be
-- disturbed by mouse movement.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local menu_reader = require("re4access.menu_reader")
local M = {}

local KEYS = {
    Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28,
    Comma = 0xBC, Period = 0xBE, End = 0x23, Home = 0x24, Insert = 0x2D, Delete = 0x2E,
    PageUp = 0x21, PageDown = 0x22,
}

local function vk(name) return KEYS[config.get(name) or ""] end

-- The plugin with mouse moving, wrapped so that every move also puts the OS
-- pointer back into the game window: synthetic moves are not held by the
-- game's Cursor Lock, and a pointer over the taskbar or another window is read
-- out by NVDA's mouse tracking (reported twice by the user).
local function native()
    local n = re4access_speech
    if n == nil or n.mouse_move == nil then return nil end
    return {
        is_foreground = n.is_foreground,
        park_mouse = n.park_mouse,
        key_event = n.key_event,
        mouse_move = function(dx, dy)
            local sent = n.mouse_move(dx, dy)
            local parked = n.park_mouse and n.park_mouse()
            if not M.park_logged then
                M.park_logged = true
                log.info("camera move: sent=" .. tostring(sent) .. " parked=" .. tostring(parked)
                    .. " foreground=" .. tostring(n.is_foreground()))
            end
            return sent
        end,
    }
end

-- Camera forward vector (x, y, z) or nil.
local function camera_forward()
    local cam = sdk.get_primary_camera()
    if cam == nil then return nil end
    local ok, axis = pcall(function()
        return cam:call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
    end)
    if not ok or axis == nil then return nil end
    return axis.x, axis.y, axis.z
end

local function yaw_deg()
    local x, _, z = camera_forward()
    if x == nil then return nil end
    return math.deg(math.atan(x, z))
end

-- View pitch, positive = looking up. The camera looks along -Z (config
-- camera_axis_sign), so the axis' y is negated (observed: a view looking up
-- read as -70 degrees).
local function pitch_deg()
    local x, y, z = camera_forward()
    if x == nil then return nil end
    local s = config.get("camera_axis_sign") or -1
    return math.deg(math.atan(y * s, math.sqrt(x * x + z * z)))
end

local function wrap(a)
    while a > 180 do a = a - 360 end
    while a < -180 do a = a + 360 end
    return a
end

local frame = 0
local down = {}       -- key name -> was down last frame
local snap = nil      -- running 45-degree turn
local level = nil     -- running levelling
local warned = false

local function pressed(name)
    local code = vk(name)
    if code == nil then return false, false end
    local d = reframework:is_key_down(code)
    local edge = d and not down[name]
    down[name] = d
    return d, edge
end

local function in_gameplay()
    return not menu_reader.menu_active()
end

local SNAP_DEGREES = 45
local SNAP_TOLERANCE = 0.3  -- mouse mode; 1.5 left a 0.7 degree shortfall per turn (observed 44.3)
local KEY_TOLERANCE = 3.0   -- key mode: arrow keys turn in coarser steps

local VK_LEFT, VK_UP, VK_RIGHT, VK_DOWN = 0x25, 0x26, 0x27, 0x28
local held = nil            -- virtual key the mod is holding down, if any

local function hold(n, key)
    if held == key then return end
    if held then n.key_event(held, false) end
    held = key
    if key then n.key_event(key, true) end
end

-- Releases a key the mod holds (also on menus or focus loss).
local function release_all()
    local raw = re4access_speech
    if held and raw and raw.key_event then raw.key_event(held, false) end
    held = nil
end

M.on_unload = release_all

-- Drops a turn under way.
function M.cancel()
    release_all()
    snap, level = nil, nil
end

-- Key mode: the game's own camera keys (CameraLeft/Right on the arrows by
-- default) are held until the turn is done, so the OS pointer never moves.
-- Yaw from camera_forward grows to the left; turning right lowers it.
-- The arrow camera ramps up and keeps turning briefly after release (observed:
-- short taps barely moved it), so the key is released early by the coast
-- distance measured on the previous release.
RE4ACCESS_CAMERA_COAST = RE4ACCESS_CAMERA_COAST or 3.0  -- degrees, learned

local function step_snap_keys(n)
    local y = yaw_deg()
    if y == nil then release_all(); snap = nil; return end
    snap.frames = snap.frames + 1
    local progress = snap.sign * wrap(snap.start - y)
    local left = snap.degrees - progress
    local limit = 90 + math.floor(snap.degrees * 6)
    if snap.frames > limit then
        hold(n, nil)
        log.warn(string.format("key turn stopped after %d frames, %.1f degrees left", snap.frames, left))
        snap = nil
        return
    end
    if snap.coasting then
        -- After a release: wait until the camera stops, then learn the coast.
        local moved = math.abs(progress - snap.release_progress)
        if snap.last_progress and math.abs(progress - snap.last_progress) < 0.05 then
            snap.still = (snap.still or 0) + 1
        else
            snap.still = 0
        end
        snap.last_progress = progress
        if snap.still >= 3 then
            RE4ACCESS_CAMERA_COAST = math.max(0.5, math.min(30, moved))
            snap.coasting = nil
        else
            return
        end
    end
    if math.abs(left) <= KEY_TOLERANCE then
        hold(n, nil)
        log.info(string.format("snap %s done (keys): %.1f degrees in %d frames, coast %.1f",
            snap.dir, progress, snap.frames, RE4ACCESS_CAMERA_COAST))
        snap = nil
        return
    end
    local right = (snap.sign > 0) == (left > 0)
    local key = right and VK_RIGHT or VK_LEFT
    if held and (held ~= key or math.abs(left) <= RE4ACCESS_CAMERA_COAST) then
        hold(n, nil)
        snap.coasting, snap.release_progress, snap.last_progress, snap.still = true, progress, progress, 0
    elseif not held then
        hold(n, key)
    end
end

local function step_level_keys(n)
    local p = pitch_deg()
    if p == nil then release_all(); level = nil; return end
    level.frames = level.frames + 1
    if math.abs(p) <= 2.0 or level.frames > 240 then
        hold(n, nil)
        log.info(string.format("level done (keys): pitch %.1f after %d frames", p, level.frames))
        level = nil
        return
    end
    -- Which key lowers the pitch is learned: if |pitch| grows, swap.
    if level.last_p and held and math.abs(p) > math.abs(level.last_p) + 0.05 then level.swap = not level.swap end
    level.last_p = p
    local down_key = level.swap and VK_UP or VK_DOWN
    local up_key = level.swap and VK_DOWN or VK_UP
    if math.abs(p) < 6 and held then
        hold(n, nil)  -- coast the last degrees
    else
        hold(n, p > 0 and down_key or up_key)
    end
end

local function step_snap(n)
    if n.key_event then return step_snap_keys(n) end
    local y = yaw_deg()
    if y == nil then snap = nil; return end
    local turned = math.abs(wrap(y - snap.start))
    local left = snap.degrees - turned
    snap.frames = snap.frames + 1
    if left <= SNAP_TOLERANCE or snap.frames > 240 then
        log.info(string.format("snap %s done: %.1f degrees in %d frames", snap.dir, turned, snap.frames))
        snap = nil
        return
    end
    if snap.last_turned and turned > snap.last_turned then
        snap.rate = (turned - snap.last_turned) / math.abs(snap.last_dx)
    end
    local dx = snap.rate and (left / snap.rate) or 20
    dx = math.max(1, math.min(60, math.floor(dx * 0.6 + 0.5)))
    if left < 3 then dx = math.min(dx, 2) end
    snap.last_turned, snap.last_dx = turned, dx
    n.mouse_move(snap.sign * dx, 0)
end

local function step_level(n)
    if n.key_event then return step_level_keys(n) end
    local p = pitch_deg()
    if p == nil then level = nil; return end
    level.frames = level.frames + 1
    if math.abs(p) <= 1.0 or level.frames > 180 then
        log.info(string.format("level done: pitch %.1f after %d frames", p, level.frames))
        level = nil
        return
    end
    if level.last_p and math.abs(p) > math.abs(level.last_p) + 0.05 then level.sign = -level.sign end
    local dy = math.max(1, math.min(30, math.floor(math.abs(p) * 2 + 0.5)))
    level.last_p = p
    n.mouse_move(0, level.sign * (p > 0 and -dy or dy))
end

-- Turns the camera by an angle in degrees (positive = right), with the same
-- closed loop as the 45-degree turns. Used by orientation (face target).
function M.turn_by(degrees)
    local y = yaw_deg()
    if y == nil or math.abs(degrees) < 1 then return false end
    snap = { start = y, sign = degrees < 0 and -1 or 1, dir = degrees < 0 and "left" or "right",
             frames = 0, degrees = math.min(math.abs(degrees), 180) }
    return true
end

-- Brings the view back to horizontal, as the camera_level key does.
function M.level_view()
    if pitch_deg() == nil then return false end
    level = { sign = 1, frames = 0 }
    return true
end

-- True while a turn started by turn_by or a levelling is still running.
function M.busy() return snap ~= nil or level ~= nil end

function M.on_frame()
    frame = frame + 1
    local n = native()
    if n == nil then
        if not warned then
            warned = true
            log.warn("camera: plugin without mouse_move, restart the game after updating the plugin")
        end
        return
    end
    if not n.is_foreground() or not in_gameplay() then
        release_all()
        snap, level = nil, nil
        down = {}
        return
    end

    local _, snap_l = pressed("camera_snap_left")
    local _, snap_r = pressed("camera_snap_right")
    local _, lvl = pressed("camera_level")
    if snap_l or snap_r then
        local y = yaw_deg()
        if y ~= nil then
            snap = { start = y, sign = snap_l and -1 or 1, dir = snap_l and "left" or "right", frames = 0,
                     degrees = SNAP_DEGREES }
            speech.say(snap_l and "Left 45" or "Right 45", true)
        else
            speech.say("Camera not found", true)
        end
    end
    if lvl then
        level = { sign = 1, frames = 0 }
        speech.say("Level", true)
    end

    if snap then step_snap(n) end
    if level then step_level(n) end

    local speed = config.get("camera_speed") or 8
    local vspeed = config.get("camera_vertical_speed") or 5
    local dx, dy = 0, 0
    if pressed("camera_left") then dx = dx - speed end
    if pressed("camera_right") then dx = dx + speed end
    if pressed("camera_up") then dy = dy - vspeed end
    if pressed("camera_down") then dy = dy + vspeed end
    if (dx ~= 0 or dy ~= 0) and snap == nil and level == nil then n.mouse_move(dx, dy) end
end

return M
