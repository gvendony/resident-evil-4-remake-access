-- Item tracker (config tracker_key, default X): a list of the items,
-- documents and examinable objects around, with their game names
-- ("Green Herb, 12 meters, ahead left"). Up/Down move in the list, Enter
-- tracks the entry: it becomes the target and auto-walk takes the player
-- there (the mesh path). Escape or X closes the list.
-- While the list is open these keys are taken from the game (plugin
-- capture_keys), so the camera does not move and Enter does not interact.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local orientation = require("re4access.orientation")
local listkeys = require("re4access.listkeys")
local M = {}

local VK = { X = 0x58, Up = 0x26, Down = 0x28, Enter = 0x0D, Escape = 0x1B, Home = 0x24, End = 0x23, Back = 0x08 }
local KINDS = { "Item", "Document", "Object" }
local open = false
local list, idx = {}, 1
local was_down = false

local function say_entry()
    local pt = list[idx]
    if pt == nil then return end
    local kind = pt.kind == "Item" and "" or (pt.kind == "Document" and "document, " or "examine, ")
    speech.say(string.format("%s%s, %d of %d", kind, orientation.describe(pt), idx, #list), true)
end

local function close(msg)
    open = false
    listkeys.stop("tracker")
    if msg then speech.say(msg, true) end
end

local function open_list()
    list = orientation.points_of(KINDS, config.get("tracker_range") or 80, true)
    if #list == 0 then
        speech.say("No items in this room", true)
        return
    end
    idx = 1
    open = true
    listkeys.start({ VK.Up, VK.Down, VK.Enter, VK.Escape, VK.X, VK.Home, VK.End, VK.Back }, "tracker")
    speech.say(string.format("Items in this room, %d. Up and Down choose, Enter goes there, Backspace closes", #list), true)
    say_entry()
    log.info("tracker: opened with " .. #list .. " entries")
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    if open then
        -- Keep the opening key's state current, so the next press after
        -- closing is seen as a new press.
        local ok_vk = VK[config.get("tracker_key") or "X"]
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
            elseif vk == VK.Enter then
                local pt = list[idx]
                close(nil)
                orientation.set_target(pt)
                local aw = require("re4access.autowalk")
                if aw.start_to(pt) then
                    speech.say("Going to " .. pt.name .. ". Any movement key stops", true)
                else
                    speech.say("Tracking " .. pt.name .. ". N turns to it", true)
                end
                log.info("tracker: going to " .. pt.name)
                return
            elseif vk == VK.Escape or vk == VK.Back or vk == VK.X then
                return close("Closed")
            end
        end
        return
    end
    local vk = VK[config.get("tracker_key") or "X"]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down and fg then open_list() end
    was_down = down
end

return M
