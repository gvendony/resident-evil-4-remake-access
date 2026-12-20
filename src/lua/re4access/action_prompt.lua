-- The game's action prompt over the world (Gui_ui2160): "F or Enter: Vault Over",
-- "Climb Up", "Drop Down". Observed 2026-12-19: the screen stays drawn after the
-- prompt is gone, so screen_reader said only the first one ever and a blind player
-- stood at a fence without knowing it could be climbed. This speaks a prompt each
-- time it appears, and remembers it for auto-walk (M.traversal).
local log = require("re4access.log")
local clock = require("re4access.clock")
local speech = require("re4access.speech")
local T = require("re4access.gui_text")
local M = {}

local GUI = "Gui_ui2160"
local GONE_AFTER = 1.0     -- seconds without the prompt before it counts as new again
local FRESH = 0.5          -- seconds a read prompt still counts for auto-walk
local CHECK_FRAMES = 6
local TRAVERSALS = { "Vault Over", "Climb Up", "Drop Down", "Climb Down", "Jump" }

local element = nil
local frame = 0
local last_text, last_seen = nil, -10

function M.on_gui_element(el, context)
    local go = T.safe(el, "get_GameObject")
    if go and T.safe(go, "get_Name") == GUI then element = el end
    return true
end

-- Pure: the prompt to speak now, or nil. text is what is shown (nil: nothing).
function M.update(text, now)
    if text == nil or text == "" then return nil end
    local new = text ~= last_text or now - last_seen > GONE_AFTER
    last_text, last_seen = text, now
    if new then return text end
    return nil
end

-- The climbing move offered right now ("Vault Over"), or nil.
function M.traversal()
    if last_text == nil or clock.now() - last_seen > FRESH then return nil end
    for _, name in ipairs(TRAVERSALS) do
        if last_text:find(name, 1, true) then return name end
    end
    return nil
end

local function collect(node, acc, depth)
    if node == nil or depth > 30 or not T.shown(node) then return end
    local tn = T.type_name(node)
    if tn == "via.gui.Text" or tn == "via.gui.MaterialText" then
        local s = T.text_of(node)
        if s then acc[#acc + 1] = s end
    end
    local child = T.safe(node, "get_Child")
    while child ~= nil do
        collect(child, acc, depth + 1)
        child = T.safe(child, "get_Next")
    end
end

function M.on_frame()
    frame = frame + 1
    if frame % CHECK_FRAMES ~= 0 then return end
    local el = element
    element = nil
    if el == nil then return end
    local acc = {}
    collect(T.safe(el, "get_View"), acc, 0)
    local line = M.update(table.concat(acc, " "), clock.now())
    if line then
        speech.say(line, false)
        log.info("prompt: " .. line)
    end
end

return M
