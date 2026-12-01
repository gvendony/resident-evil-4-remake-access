-- Reads the text a player actually sees from via.gui elements.
-- Text elements carry a placeholder in Message and the real string in the
-- message table, referenced by MessageId (observed 2026-11-29 on Gui_ui0430).
local M = {}

local message_td = sdk.find_type_definition("via.gui.message")
local msg_get = message_td and message_td:get_method("get(System.Guid)")
local msg_get_by_name = nil
if message_td then
    for _, sig in ipairs({ "getGuidByName(System.String)", "getGuid(System.String)" }) do
        msg_get_by_name = message_td:get_method(sig)
        if msg_get_by_name then break end
    end
end

local EMPTY_GUID = "00000000-0000-0000-0000-000000000000"

local function safe(obj, method, ...)
    local ok, v = pcall(obj.call, obj, method, ...)
    if ok then return v end
    return nil
end
M.safe = safe

function M.type_name(obj)
    local ok, td = pcall(obj.get_type_definition, obj)
    if ok and td then return td:get_full_name() end
    return "?"
end

local function guid_string(guid)
    if guid == nil then return nil end
    local ok, s = pcall(function() return guid:call("ToString()") end)
    if ok then return s end
    return nil
end

-- Message string for a GUID, or nil.
function M.message(guid)
    if msg_get == nil or guid == nil then return nil end
    local gs = guid_string(guid)
    if gs == nil or gs == EMPTY_GUID then return nil end
    local ok, s = pcall(function() return msg_get:call(nil, guid) end)
    if ok and s ~= nil and s ~= "" then return s end
    return nil
end

-- Readable name of a button icon tag (QUICK_TURN-FIX -> "Quick Turn").
-- Controller glyph codes (R_D, LS_P, C_R...) say nothing useful and are dropped.
-- Generic UI icons are named by what they do.
local ICON_NAMES = {
    DECIDE = "Confirm", CANCEL = "Back", SHOT = "Shoot", POPOUT = "",
    -- Grab prompt: which key is mashed is not known yet (no KeyBindCommandType for it).
    ESCAPE_BUTTONRAPID = "press repeatedly",
    -- Tab and page arrows drawn beside tab bars and pages: no words of their own.
    UI_TAB_LEFT_TOP = "", UI_TAB_RIGHT_TOP = "", UI_TAB_LEFT_BOTTOM = "", UI_TAB_RIGHT_BOTTOM = "",
    UI_PAGE_LEFT = "", UI_PAGE_RIGHT = "", UI_PAGE_LEFTRIGHT = "",
}
-- What a lone prompt icon asks for, said after its key ("Space: knife
-- escape"). Seen in fights 2026-11-30: ESCAPE_KNIFE-F (a grab: free yourself
-- with the knife), ESCAPE_BUTTONRAPID-F (mash), ACTION-F (kick a staggered
-- enemy, climb, jump), SHOT-F.
local ICON_MEANING = {
    ESCAPE_KNIFE = "knife escape, press now",
    ESCAPE_BUTTONRAPID = "press repeatedly",
    ACTION = "action, press now",
    PARRY = "parry",
}
function M.icon_meaning(tag)
    return ICON_MEANING[(tag:gsub("%-%u+$", ""))]
end

function M.icon_name(tag)
    local name = tag:gsub("%-%u+$", "")
    if ICON_NAMES[name] ~= nil then return ICON_NAMES[name] end
    name = name:gsub("^UI_", "")
    local words = {}
    for w in name:gmatch("[^_]+") do
        if #w <= 2 then return nil end  -- glyph code like R_D or LS_P
        words[#words + 1] = w:sub(1, 1) .. w:sub(2):lower()
    end
    if #words == 0 then return nil end
    return table.concat(words, " ")
end

-- Resolves <REF name> tags to their message text and drops icon/format tags.
function M.clean(s)
    if s == nil then return nil end
    s = s:gsub("<REF%s+([%w_]+)>", function(name)
        if msg_get_by_name then
            local ok, guid = pcall(function() return msg_get_by_name:call(nil, name) end)
            if ok then
                local r = M.message(guid)
                if r then return r end
            end
        end
        return ""
    end)
    -- A button icon followed by text ("<ICON CANCEL>Back") only shows the key for
    -- that action: drop it. A lone icon ("... with <ICON QUICK_TURN-FIX>.") is
    -- replaced by the action's name.
    local okk, keybinds = pcall(require, "re4access.keybinds")
    if not okk then keybinds = nil end
    s = s:gsub("<ICON%s+([%w_%-]+)>(%s*)(.?)", function(name, sp, nextc)
        -- Last prompt icons seen, for modules that react to a prompt
        -- (ACTION-F = kick).
        RE4ACCESS_ICONS = RE4ACCESS_ICONS or {}
        RE4ACCESS_ICONS[(name:gsub("%-%u+$", ""))] = require("re4access.clock").now()
        local key = keybinds and keybinds.key_for_icon(name)
        if nextc ~= "" and nextc:find("[%w<]") then
            -- "<ICON CANCEL>Back" -> "Escape: Back" when the key is known.
            return (key and (key .. ": ") or "") .. sp .. nextc
        end
        local meaning = M.icon_meaning(name)
        if key and meaning then return " " .. key .. ": " .. meaning .. " " .. sp .. nextc end
        return " " .. (key or M.icon_name(name) or "") .. " " .. sp .. nextc
    end)
    s = s:gsub("<[^>]*>", " ")
    -- Unfilled .NET format placeholders such as {0:D2}:{1:D2}:{2:D2}.
    s = s:gsub("{%d+[^}]*}[:%.]?", "")
    s = s:gsub("[\r\n]+", " "):gsub("%s+", " ")
    s = s:gsub("%s+([%.,!%?:;])", "%1")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    -- Unresolved message keys, e.g. "#Rejected# CH_Mes_Main_Sys_Hud_LOADING".
    if s:find("^#Rejected#") or s:find("^CH_Mes_") then return nil end
    -- Layout placeholders left in unused panels (observed in the attache case
    -- and the key-item lock screen): "WtiWti...", "あああ...", "9999 x99.9".
    if s:find("WtiWti", 1, true) or s:find("ああ", 1, true) or s:find("9999 x99", 1, true) then return nil end
    -- "???" marks what is not found yet (2026-12-01, Files tab requests:
    -- "??? 16 of 19", "Request:??? Area:??? Reward:??? Progress:???").
    -- A label with "???" says nothing more: dropped.
    if s:find("^%?%?%?$") then return "Not found yet" end
    if s:find("^[^%?]+:%s*%?%?%?$") then return nil end
    return s
end

-- Visible text of one Text/MaterialText element, or nil.
local tag_logged = {}

function M.text_of(node)
    local s = M.message(safe(node, "get_MessageId"))
    if s == nil then s = safe(node, "get_Message") end
    if s ~= nil and s:find("<ICON") and not tag_logged[s] then
        -- Which icon names does the game use? Logged once per text (debug aid).
        tag_logged[s] = true
        local ok, log = pcall(require, "re4access.log")
        if ok then log.info("tagged text: " .. s) end
    end
    return M.clean(s)
end

local TEXT_TYPES = { ["via.gui.Text"] = true, ["via.gui.MaterialText"] = true }

-- All visible texts under node, in tree order. Hidden subtrees are skipped.
function M.texts_under(node, acc, depth)
    acc = acc or {}
    depth = depth or 0
    if node == nil or depth > 30 then return acc end
    if safe(node, "get_Visible") == false then return acc end
    if TEXT_TYPES[M.type_name(node)] then
        local s = M.text_of(node)
        if s then acc[#acc + 1] = s end
    end
    local child = safe(node, "get_Child")
    while child ~= nil do
        M.texts_under(child, acc, depth + 1)
        child = safe(child, "get_Next")
    end
    return acc
end

-- Visible texts under node, skipping subtrees whose type is in skip_types.
-- Returns { name =, text = } entries in tree order.
-- skip_name: optional Lua pattern; subtrees whose node name matches are skipped.
function M.texts_outside(node, skip_types, acc, depth, skip_name)
    acc = acc or {}
    depth = depth or 0
    if node == nil or depth > 30 then return acc end
    if safe(node, "get_Visible") == false then return acc end
    local tn = M.type_name(node)
    if skip_types[tn] then return acc end
    if skip_name and tostring(safe(node, "get_Name")):find(skip_name) then return acc end
    if TEXT_TYPES[tn] then
        local s = M.text_of(node)
        if s then acc[#acc + 1] = { name = tostring(safe(node, "get_Name")), text = s } end
    end
    local child = safe(node, "get_Child")
    while child ~= nil do
        M.texts_outside(child, skip_types, acc, depth + 1, skip_name)
        child = safe(child, "get_Next")
    end
    return acc
end

-- Joins texts into sentences: removes asterisks, adds a full stop only where
-- a part has no closing punctuation.
function M.sentences(parts)
    local out = {}
    for _, p in ipairs(parts) do
        p = p:gsub("%*", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if p ~= "" then
            if not p:find("[%.%!%?:]$") then p = p .. "." end
            out[#out + 1] = p
        end
    end
    return table.concat(out, " ")
end

-- First node with the given name under root (depth first), or nil.
function M.find(root, name, depth)
    depth = depth or 0
    if root == nil or depth > 30 then return nil end
    if safe(root, "get_Name") == name then return root end
    local child = safe(root, "get_Child")
    while child ~= nil do
        local r = M.find(child, name, depth + 1)
        if r then return r end
        child = safe(child, "get_Next")
    end
    return nil
end

-- All nodes whose type is in the set, under root.
function M.find_types(root, types, acc, depth)
    acc = acc or {}
    depth = depth or 0
    if root == nil or depth > 30 then return acc end
    if types[M.type_name(root)] then acc[#acc + 1] = root end
    local child = safe(root, "get_Child")
    while child ~= nil do
        M.find_types(child, types, acc, depth + 1)
        child = safe(child, "get_Next")
    end
    return acc
end

-- Highest step: the visible "bg_stepN" panel under the slider, default 20.
function M.slider_max(view)
    for _, n in ipairs({ 20, 10, 3 }) do
        local p = M.find(view, "bg_step" .. n)
        if p and safe(p, "get_Visible") ~= false then return n end
    end
    return 20
end

-- First node with this name whose whole path is visible.
function M.find_visible(node, name, depth)
    depth = depth or 0
    if node == nil or depth > 30 or safe(node, "get_Visible") == false then return nil end
    if safe(node, "get_Name") == name then return node end
    local child = safe(node, "get_Child")
    while child ~= nil do
        local r = M.find_visible(child, name, depth + 1)
        if r then return r end
        child = safe(child, "get_Next")
    end
    return nil
end

-- Horizontal extent of a GUI control from whichever accessor this build has.
function M.first_number(v)
    if type(v) == "number" then return v end
    if v == nil then return nil end
    for _, k in ipairs({ "w", "x" }) do
        local ok, n = pcall(function() return v[k] end)
        if ok and type(n) == "number" then return n end
        ok, n = pcall(function() return v:get_field(k) end)
        if ok and type(n) == "number" then return n end
    end
    return nil
end

-- Slider value from the drawn marker, for screens whose behaviour keeps no
-- step (observed: Gui_ui0412 gamma). The marker "gauge" moves along x, centre 0,
-- one step = distance between tick marks line_0 and line_r1 of the visible
-- bg_stepN panel (observed 11 units, N = 10, range -55..55).
-- Returns value (0..N), N, raw description.
function M.slider_value(slider)
    local gauge = M.find_visible(slider, "gauge")
    if gauge == nil then return nil end
    local max = M.slider_max(slider)
    local x = M.first_number(safe(gauge, "get_Position"))
    local step = nil
    local ticks = M.find_visible(slider, "bg_step" .. max)
    if ticks then
        local t0 = M.find_visible(ticks, "line_0")
        local t1 = M.find_visible(ticks, "line_r1")
        local x0 = t0 and M.first_number(safe(t0, "get_Position"))
        local x1 = t1 and M.first_number(safe(t1, "get_Position"))
        if x0 and x1 and x1 ~= x0 then step = math.abs(x1 - x0) end
    end
    local raw = string.format("marker x=%s step=%s max=%d", tostring(x), tostring(step), max)
    if x == nil then return nil, max, raw end
    step = step or 11
    local v = math.floor(x / step + 0.5) + math.floor(max / 2)
    if v < 0 then v = 0 elseif v > max then v = max end
    return v, max, raw
end


-- Opacity of a control including its parents (ColorScale.w multiplied up the
-- tree). Menus keep a fully transparent twin of animated lists (observed:
-- Options sl_option0/sl_option1, one with alpha 0), so alpha 0 means not shown.
function M.alpha(node)
    local a, n, depth = 1.0, node, 0
    while n ~= nil and depth < 40 do
        local cs = safe(n, "get_ColorScale")
        if cs ~= nil then
            local ok, w = pcall(function() return cs.w end)
            if ok and type(w) == "number" then a = a * w end
        end
        n = safe(n, "get_Parent")
        depth = depth + 1
    end
    return a
end

function M.shown(node)
    return safe(node, "get_Visible") ~= false and safe(node, "get_ActualVisible") ~= false and M.alpha(node) > 0.01
end

M.has_message_api = msg_get ~= nil
M.has_ref_api = msg_get_by_name ~= nil

return M
