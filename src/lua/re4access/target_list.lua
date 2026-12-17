-- Enemy target list (config target_list_key, default Y; "" turns it off).
-- Lists the live enemies around (within RANGE, on the player's floor),
-- nearest first: "Enemy 2, 8 meters, ahead left, selected, 2 of 4".
-- Up/Down move, Space selects or unselects, Enter hands the selection to the
-- aim assist (aim_assist.set_queue): the camera turns to the first target, and
-- while aiming it follows that enemy's head until it dies, then the next one.
-- Enter with nothing selected takes the current entry. Escape or Y closes
-- and keeps any queued targets; Delete clears them (the queue also empties
-- itself as its enemies die).
-- The keys are taken from the game while the list is open (plugin capture_keys).
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local enemies = require("re4access.enemies")
local orientation = require("re4access.orientation")
local aim = require("re4access.aim_assist")
local listkeys = require("re4access.listkeys")
local M = {}

local VK = { Y = 0x59, Up = 0x26, Down = 0x28, Enter = 0x0D, Escape = 0x1B,
             Space = 0x20, Home = 0x24, End = 0x23, Back = 0x08, Delete = 0x2E }
local RANGE, MAX_HEIGHT = 30, 3
local open = false
local list, idx = {}, 1   -- { ctx, pos, n }
local chosen = {}         -- selection order: list of ctx
local was_down = false

local function chosen_index(ctx)
    for i, c in ipairs(chosen) do if c == ctx then return i end end
    return nil
end

local function say_entry()
    local e = list[idx]
    if e == nil then return end
    local d, words, dy = orientation.where(e.pos)
    local parts = { "Enemy " .. e.n }
    if d then parts[#parts + 1] = string.format("%d meters", math.floor(d + 0.5)) end
    parts[#parts + 1] = words
    if dy and math.abs(dy) > 1.5 then parts[#parts + 1] = dy > 0 and "above" or "below" end
    if enemies.visible(e.ctx) == false then parts[#parts + 1] = "behind a wall" end
    local ci = chosen_index(e.ctx)
    if ci then parts[#parts + 1] = "selected " .. ci end
    parts[#parts + 1] = string.format("%d of %d", idx, #list)
    speech.say(table.concat(parts, ", "), true)
end

local function close(msg)
    open = false
    listkeys.stop("target list")
    if msg then speech.say(msg, true) end
end

local function player_pos()
    local ok, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    if ok and p then return p end
    return nil
end

local function open_list()
    local p = player_pos()
    if p == nil then return end
    local found = {}
    for _, e in ipairs(enemies.live()) do
        local dx, dz = e.pos.x - p.x, e.pos.z - p.z
        local d = math.sqrt(dx * dx + dz * dz)
        if d <= RANGE and math.abs(e.pos.y - p.y) <= MAX_HEIGHT then
            found[#found + 1] = { ctx = e.ctx, pos = e.pos, d = d }
        end
    end
    if #found == 0 then
        speech.say("No enemies nearby", true)
        return
    end
    table.sort(found, function(a, b) return a.d < b.d end)
    for i, e in ipairs(found) do e.n = i end
    list, idx, chosen = found, 1, {}
    open = true
    listkeys.start({ VK.Up, VK.Down, VK.Enter, VK.Escape, VK.Space, VK.Y, VK.Home, VK.End, VK.Back, VK.Delete }, "target list")
    local q = aim.queue_size()
    local extra = q > 0 and string.format(". %d targets queued, Delete clears them", q) or ""
    speech.say(string.format("Enemies, %d. Space selects, Enter aims, Backspace closes%s", #list, extra), true)
    say_entry()
    log.info("target list: opened with " .. #list .. " enemies")
end

local function confirm()
    if #chosen == 0 then
        local e = list[idx]
        if e then chosen = { e.ctx } end
    end
    close(nil)
    -- N leads to the first enemy along the way (sneaking up on it), like any target;
    -- the aim assist then waits until the weapon is raised before it turns the view.
    local pt = chosen[1] and orientation.enemy_point(chosen[1])
    aim.set_queue(chosen, pt ~= nil)
    if pt then orientation.set_target(pt) end
    if #chosen == 1 then
        speech.say(pt and "Target set. N leads you to it, for sneaking up. Aim to follow its head"
            or "Target set. Turning to it. Aim to follow its head", true)
    else
        speech.say(string.format("%d targets set, in the order chosen. Turning to the first. Aim to follow its head", #chosen), true)
    end
    log.info("target list: " .. #chosen .. " targets queued")
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    if open then
        -- Keep the opening key's state current, so the next press after
        -- closing is seen as a new press.
        local ok_vk = VK[config.get("target_list_key") or "Y"]
        was_down = ok_vk ~= nil and reframework:is_key_down(ok_vk)
        if not fg then return close(nil) end
        for _, vk in ipairs(listkeys.poll()) do
            if vk == VK.Down then
                idx = idx % #list + 1
                say_entry()
            elseif vk == VK.Up then
                idx = (idx - 2) % #list + 1
                say_entry()
            elseif vk == VK.Home then
                idx = 1
                say_entry()
            elseif vk == VK.End then
                idx = #list
                say_entry()
            elseif vk == VK.Space then
                local e = list[idx]
                local ci = chosen_index(e.ctx)
                if ci then
                    table.remove(chosen, ci)
                    speech.say("Unselected, " .. #chosen .. " selected", true)
                else
                    chosen[#chosen + 1] = e.ctx
                    speech.say("Selected " .. #chosen, true)
                end
            elseif vk == VK.Enter then
                return confirm()
            elseif vk == VK.Delete then
                aim.set_queue(nil)
                return close("Targets cleared")
            elseif vk == VK.Escape or vk == VK.Back or vk == VK.Y then
                return close("Closed")
            end
        end
        return
    end
    local key = config.get("target_list_key")
    if key == nil then key = "Y" end
    local vk = VK[key]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down and fg then open_list() end
    was_down = down
end

return M
