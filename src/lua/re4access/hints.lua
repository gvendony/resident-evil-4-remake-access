-- Reads the button hints of the current screen on demand (config hints_key,
-- default F1): the hint bar Gui_ui0200 (chainsaw.GeneralGuideGuiBehavior) and
-- hint texts inside other screens (m_btn_* nodes, c_guide/c_btn panels), such
-- as "Skip Cutscene" on the cutscene pause overlay Gui_ui0510.
local speech = require("re4access.speech")
local config = require("re4access.config")
local log = require("re4access.log")
local T = require("re4access.gui_text")
local M = {}

local KEYS = { F1 = 0x70, F2 = 0x71, F3 = 0x72, F4 = 0x73, Backspace = 0x08, Delete = 0x2E }

local drawn, last_drawn = {}, {}
local was_down = false

function M.on_gui_element(element, context)
    local go = element:call("get_GameObject")
    if go ~= nil then drawn[go:call("get_Name")] = element end
end

local HINT_BAR = "Gui_ui0200"

-- Visible texts under node; only_hints keeps texts that sit in hint panels.
local function collect(node, acc, depth, in_hint, only_hints)
    if node == nil or depth > 30 or not T.shown(node) then return end
    local name = tostring(T.safe(node, "get_Name"))
    if name:find("^c_common_text") then return end  -- Options description panels
    local hint = in_hint or name:find("^m_btn") or name == "c_guide" or name == "c_btn" or name == "c_hold"
    local tn = T.type_name(node)
    if (tn == "via.gui.Text" or tn == "via.gui.MaterialText") and (hint or not only_hints) then
        local s = T.text_of(node)
        if s then
            if name == "m_hold" or s == "HOLD" then s = "hold" end
            acc[#acc + 1] = s
        end
    end
    local child = T.safe(node, "get_Child")
    while child ~= nil do
        collect(child, acc, depth + 1, hint, only_hints)
        child = T.safe(child, "get_Next")
    end
end

local function read_hints()
    local acc = {}
    local bar = last_drawn[HINT_BAR]
    if bar then collect(T.safe(bar, "get_View"), acc, 0, true, false) end
    for name, element in pairs(last_drawn) do
        if name ~= HINT_BAR then collect(T.safe(element, "get_View"), acc, 0, false, true) end
    end
    local seen, parts = {}, {}
    for _, s in ipairs(acc) do
        if not seen[s] then
            seen[s] = true
            parts[#parts + 1] = s
        end
    end
    local line = #parts > 0 and table.concat(parts, ", ") or "No hints"
    log.info("hints: " .. line)
    speech.say(line, true)
end

-- Texts of the hint bar as shown now (for modules that react to a screen
-- by its hints, such as the examine view).
function M.bar_text()
    local acc = {}
    local bar = last_drawn[HINT_BAR]
    if bar then collect(T.safe(bar, "get_View"), acc, 0, true, false) end
    return table.concat(acc, ", ")
end

-- The GUI element named name (e.g. "Gui_ui2230") if drawn last frame.
function M.drawn(name) return last_drawn[name] end

function M.on_frame()
    last_drawn, drawn = drawn, {}
    local vk = KEYS[config.get("hints_key") or ""]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() then read_hints() end
    end
    was_down = down
end

return M
