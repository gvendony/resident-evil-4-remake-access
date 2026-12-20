-- Says that a door or gate is locked. 2026-12-19: the crest gate north of the
-- windmill farm shows the game's F prompt but F does nothing, and the mod only
-- said "Blocked", so the player could not know a key was to be found.
-- The evidence is what happened: F (or Enter) was pressed at a door, and a
-- little later the player is still pushing against it at the same spot.
local log = require("re4access.log")
local clock = require("re4access.clock")
local M = {}

local VK_F, VK_ENTER = 0x46, 0x0D
local DOOR_RANGE = 2.2
local SAME_SPOT = 1.0               -- metres from where F was pressed
local MIN_AFTER, MAX_AFTER = 1.5, 20 -- seconds: time to open, then forgotten

local tried = nil   -- { key, t, x, z }
local was_down = false

function M.door_near(p)
    local ok, doors = pcall(require("re4access.orientation").points_of, { "Door" }, DOOR_RANGE)
    local d = ok and doors and doors[1]
    if not d then return nil end
    return d.key or d.name
end

-- F or Enter was pressed at door key, from p.
function M.tried(key, p, now)
    if key then tried = { key = key, t = now, x = p.x, z = p.z } end
end

-- Pure but for the stored try: the sentence when the player is stuck at p, or nil.
function M.report(key, p, now)
    if not (tried and key and tried.key == key) then return nil end
    local after = now - tried.t
    if after < MIN_AFTER or after > MAX_AFTER then return nil end
    if (p.x - tried.x) ^ 2 + (p.z - tried.z) ^ 2 > SAME_SPOT ^ 2 then return nil end
    local line = "The gate is locked. You have to find a key, or a lever that opens it"
    local it = package.loaded["re4access.interact"]
    local m = it and it.mechanism_near and it.mechanism_near(p, 20)
    if m then line = line .. ". A " .. m.name:lower() .. " is nearby, open the U list" end
    return line
end

local function position()
    local ok, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    if ok and p then return { x = p.x, y = p.y, z = p.z } end
    return nil
end

-- The sentence for where the player stands now, or nil.
function M.check()
    local p = position()
    if not p then return nil end
    local line = M.report(M.door_near(p), p, clock.now())
    if line then log.info("gate: " .. line) end
    return line
end

function M.on_frame()
    local down = reframework:is_key_down(VK_F) or reframework:is_key_down(VK_ENTER)
    if down and not was_down and not RE4ACCESS_LIST_OPEN then
        local p = position()
        if p then M.tried(M.door_near(p), p, clock.now()) end
    end
    was_down = down
end

return M
