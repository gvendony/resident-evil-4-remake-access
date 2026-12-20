-- Speaks the selected entry of list menus (via.gui.ItemsControl and subclasses).
-- Generic: works on any GUI that draws a list with a selected item.
local M = {}
local log = require("re4access.log")
local speech = require("re4access.speech")
local T = require("re4access.gui_text")
local VP = require("re4access.value_providers")
local mouse = require("re4access.mouse")
local config = require("re4access.config")

local LIST_TYPES = {
    ["via.gui.ItemsControl"] = true,
    ["via.gui.ScrollList"] = true,
    ["via.gui.ScrollGrid"] = true,
    ["via.gui.ListView"] = true,
}

local CHECK_EVERY = 2  -- frames
-- A selection is spoken once it has been unchanged this long. Scrolling lists
-- update the index a few frames before the row text (observed in Options).
local STABLE_FRAMES = 12

local drawn = {}     -- this window: GUI name -> via.gui.GUI component
local state = {}     -- GUI name -> { lists = { [key] = {item=, label=, texts=} } }
local frame = 0
local last_menu_frame = -1000

-- True while a menu list was on screen in the last few frames.
function M.menu_active()
    return frame - last_menu_frame <= 10
end
local errors_logged = {}

log.info("menu reader: message api " .. tostring(T.has_message_api) .. ", ref api " .. tostring(T.has_ref_api))

function M.on_gui_element(element, context)
    local go = T.safe(element, "get_GameObject")
    if go ~= nil then
        local name = T.safe(go, "get_Name")
        if name ~= nil then drawn[name] = element end
    end
    return true
end

local function visible_items(list)
    local items = {}
    local child = T.safe(list, "get_Child")
    while child ~= nil do
        if T.type_name(child) == "via.gui.SelectItem" and T.safe(child, "get_Visible") ~= false then
            items[#items + 1] = child
        end
        child = T.safe(child, "get_Next")
    end
    return items
end

-- Total entries of a list. Scrolling lists reuse a few SelectItem rows, so the
-- visible rows are not the length (observed: Options showed "18 of 10").
local function item_count(list)
    local max = T.safe(list, "get_ItemMax")
    if type(max) == "number" and max > 0 then return max end
    return #visible_items(list)
end

local function row_debug(list)
    local out = {}
    local child = T.safe(list, "get_Child")
    while child ~= nil do
        if T.type_name(child) == "via.gui.SelectItem" then
            local pos = T.safe(child, "get_Position")
            local y = nil
            if pos then pcall(function() y = pos.y end) end
            local ci, cs = T.find(child, "c_item"), T.find(child, "c_subitem")
            out[#out + 1] = string.format("%s y=%s shown=%s item=%s sub=%s sel=%s [%s]",
                tostring(T.safe(child, "get_Name")), tostring(y), tostring(T.shown(child)),
                tostring(ci and T.safe(ci, "get_Visible")), tostring(cs and T.safe(cs, "get_Visible")),
                tostring(T.safe(child, "get_Selected")), table.concat(T.texts_under(child), "; "))
        end
        child = T.safe(child, "get_Next")
    end
    return table.concat(out, " | ")
end

-- Grouped lists (Options > Camera): heading rows show c_item, selectable rows
-- show c_subitem; rows are laid out top to bottom with growing y (observed
-- 60 units apart). Headings cannot be selected.
local function row_y(row)
    local pos = T.safe(row, "get_Position")
    local y = nil
    if pos then pcall(function() y = pos.y end) end
    return y
end

local function is_heading(row)
    local ci, cs = T.find(row, "c_item"), T.find(row, "c_subitem")
    return ci ~= nil and cs ~= nil and T.safe(ci, "get_Visible") ~= false and T.safe(cs, "get_Visible") == false
end

-- Remembers index -> group heading for every visible row, so a group whose
-- heading has scrolled out of view is still known. Returns the selected
-- entry's group, and whether the list has groups at all.
local function group_of(st, key, list, item, idx)
    st.groups = st.groups or {}
    local g = st.groups[key]
    local sig = tostring(T.safe(list, "get_ItemMax")) .. "/" .. tostring(st.other_sel)
    if g == nil or g.sig ~= sig then
        g = { by_index = {}, grouped = false, sig = sig }
        st.groups[key] = g
    end
    local sel_y = row_y(item)
    if sel_y == nil or type(idx) ~= "number" then return g.by_index[idx], g.grouped end
    -- Learn only from a settled layout: while the list scrolls, rows are
    -- mid-animation and the index arithmetic below would be wrong.
    if T.safe(list, "get_Scrolling") == true then return g.by_index[idx], g.grouped end
    local rows = {}
    local child = T.safe(list, "get_Child")
    while child ~= nil do
        if T.type_name(child) == "via.gui.SelectItem" and T.shown(child) then
            local y = row_y(child)
            if y then rows[#rows + 1] = { row = child, y = y } end
        end
        child = T.safe(child, "get_Next")
    end
    table.sort(rows, function(a, b) return a.y < b.y end)
    local step = nil
    for i = 2, #rows do
        local d = rows[i].y - rows[i - 1].y
        if d > 1 and (step == nil or d < step) then step = d end
    end
    if step == nil then return g.by_index[idx], g.grouped end
    for _, r in ipairs(rows) do
        local f = (r.y - sel_y) / step
        if math.abs(f - math.floor(f + 0.5)) > 0.05 then
            return g.by_index[idx], g.grouped  -- rows not on the grid yet
        end
    end
    local current = nil
    for _, r in ipairs(rows) do
        local ri = idx + math.floor((r.y - sel_y) / step + 0.5)
        if is_heading(r.row) then
            g.grouped = true
            local t = T.texts_under(r.row)
            current = t[1]
        elseif current then
            g.by_index[ri] = current
        end
    end
    return g.by_index[idx], g.grouped
end

-- Rows whose texts need shaping, by list name.
local ROW_FORMATTERS = {
    -- Crafting (Gui_ui3070, chainsaw.CraftWindowGuiBehavior): texts are
    -- name, stock, then "+" and the amount of each material (the materials
    -- themselves are icons): "Handgun Ammo x10, 0, +, 1, 5".
    -- The material names come from the selected recipe
    -- (CraftWindowGuiBehavior._ListRootGui._ListGui.CurrSelectedRecipe).
    sl_craft_list = function(texts, element)
        local name, stock, needs = texts[1], texts[2], {}
        for i = 3, #texts do
            if texts[i] ~= "+" then needs[#needs + 1] = texts[i] end
        end
        local out = { name }
        if stock then out[#out + 1] = "have " .. stock end
        local named = nil
        pcall(function()
            local go = element:call("get_GameObject")
            local beh = go:call("getComponent(System.Type)", sdk.typeof("chainsaw.CraftWindowGuiBehavior"))
            local rec = beh:get_field("_ListRootGui"):get_field("_ListGui"):get_field("<CurrSelectedRecipe>k__BackingField")
            named = require("re4access.items").recipe_materials(rec)
        end)
        if named then
            out[#out + 1] = "needs " .. named
        elseif #needs > 0 then
            out[#out + 1] = "materials " .. table.concat(needs, " and ")
        end
        return out
    end,
}

-- GUIs whose lists are not read here (another module reads them).
local SKIP_GUIS = {
    Gui_ui3004 = true,  -- attache case item grid: case_reader names the selected item
    Gui_ui3080 = true,  -- key items & treasures grids: case_reader again
}
-- Lists that are not read (only show amounts or perks of the selected row).
local SKIP_LISTS = { sl_perks = true, sl_resource = true,
    sl_floor_change = true }  -- map tab: zoom / floor buttons, not a choice to read
-- GUIs whose context (headings around the list) is not read on opening.
local NO_CONTEXT = { Gui_ui3070 = true }  -- crafting: column headings only

-- Loading screen tips (Gui_ui0600): the list rows have no text; the tip is
-- in c_tips_text as m_header0/m_tips0 and m_header1/m_tips1 (two pages for
-- the slide). The pair that differs from the one said last is the new tip.
local last_tip = nil
local function loading_tip(element)
    local view = T.safe(element, "get_View")
    local found = {}
    local function walk(node, depth)
        if node == nil or depth > 30 then return end
        local n = tostring(T.safe(node, "get_Name"))
        local k, i = n:match("^m_(%a+)(%d)$")
        if (k == "header" or k == "tips") and T.shown(node) then
            found[i] = found[i] or {}
            found[i][k] = T.text_of(node)
        end
        local child = T.safe(node, "get_Child")
        while child ~= nil do
            walk(child, depth + 1)
            child = T.safe(child, "get_Next")
        end
    end
    walk(view, 0)
    local pick = nil
    for _, i in ipairs({ "0", "1" }) do
        local f = found[i]
        if f and f.header then
            local line = f.header .. ". " .. (f.tips or "")
            if line ~= last_tip then pick = line end
        end
    end
    if pick then last_tip = pick end
    return pick
end

local function describe(element, list, item)
    local texts = T.texts_under(item)
    if #texts == 0 and T.safe(T.safe(element, "get_GameObject"), "get_Name") == "Gui_ui0600" then
        local tip = loading_tip(element)
        if tip then texts = { tip } end
    end
    local fmt = ROW_FORMATTERS[tostring(T.safe(list, "get_Name"))]
    if fmt then texts = fmt(texts, element) end
    -- A slider inside the row (Options: Aim Assist Max Speed and similar).
    local slider = T.find_visible(item, "c_slider")
    if slider then
        local v, max = T.slider_value(slider)
        if v then texts[#texts + 1] = string.format("%d of %d", v, max) end
    end
    if #texts == 1 then
        -- Label only: the value may be drawn as an image (for example language names).
        local v = VP.value_for(element, texts[1])
        if v then texts[2] = v end
    end
    local idx = T.safe(list, "get_SelectedIndex")
    local count = item_count(list)
    local pos = ""
    if type(idx) == "number" and count > 0 then
        pos = string.format("%d of %d", idx + 1, count)
    end
    return texts, pos, idx
end

-- Description panels of the selected entry (Options: c_common_text0/1, each with
-- m_header = entry name and m_guide = explanation; two copies for the fade).
local DESCRIPTION_PANEL = "^c_common_text%d*$"

-- The header inside the panel is marked hidden (observed), so it is matched
-- by text; the panel itself must be shown (one of the two twins has alpha 0).
local function description_of(view, label)
    local panels = {}
    T.find_types(view, { ["via.gui.Panel"] = true }, panels)
    for _, p in ipairs(panels) do
        if tostring(T.safe(p, "get_Name")):find(DESCRIPTION_PANEL) and T.shown(p) then
            local h = T.find(p, "m_header")
            local g = T.find(p, "m_guide")
            local ht = h and T.text_of(h)
            if g and (ht == nil or ht == label) then
                local gt = T.text_of(g)
                if gt then return gt, ht end
            end
        end
    end
    return nil
end

-- Title and body text of the screen outside its lists (dialog message, header).
-- Identical texts (the same help line drawn twice) are spoken once.
local function context_of(view)
    local header, body, seen = nil, {}, {}
    for _, t in ipairs(T.texts_outside(view, LIST_TYPES, nil, 0, DESCRIPTION_PANEL)) do
        if not seen[t.text] then
            seen[t.text] = true
            if t.name == "m_header" and header == nil then header = t.text
            else body[#body + 1] = t.text end
        end
    end
    local parts = {}
    if header then parts[#parts + 1] = header end
    for _, b2 in ipairs(body) do parts[#parts + 1] = b2 end
    if #parts == 0 then return nil end
    return T.sentences(parts)
end

local LIST_REFRESH_CHECKS = 15  -- re-find list nodes every ~1 s; the tree walk is costly

-- A list that stays hidden has been closed: forget what was said in it, so
-- reopening it (the case's item menu, 2026-12-19) speaks the entry again. A
-- few checks of grace, so a flicker does not repeat the line.
local CLOSED_AFTER = 8

function M.note_shown(st, key, shown)
    st.hidden = st.hidden or {}
    if shown then
        st.hidden[key] = nil
        return
    end
    st.hidden[key] = (st.hidden[key] or 0) + 1
    if st.hidden[key] == CLOSED_AFTER then
        st.lists[key], st.pending[key] = nil, nil
    end
end

local function check_gui(name, element)
    local view = T.safe(element, "get_View")
    if view == nil then return end
    local st = state[name]
    local fresh = st == nil
    if fresh then
        st = { lists = {}, pending = {}, checks = 0 }
        state[name] = st
    end
    st.checks = st.checks + 1
    if st.list_nodes == nil or st.checks % LIST_REFRESH_CHECKS == 0 then
        st.list_nodes = T.find_types(view, LIST_TYPES)
        -- Tab lists first: on opening, "ALL" (the category) comes before the
        -- first entry of the list under it (crafting).
        local tabs, rest = {}, {}
        for _, l in ipairs(st.list_nodes) do
            if tostring(T.safe(l, "get_Name")):find("tab") then tabs[#tabs + 1] = l else rest[#rest + 1] = l end
        end
        for _, l in ipairs(rest) do tabs[#tabs + 1] = l end
        st.list_nodes = tabs
    end

    if config.get("debug_probe") and #st.list_nodes > 1 and st.checks % 30 == 0 then
        -- Which control property tells the live list from its animation twin?
        local lines = {}
        for i, list in ipairs(st.list_nodes) do
            local cs = T.safe(list, "get_ColorScale")
            local alpha = cs and (T.first_number(cs) and (function()
                local ok, w = pcall(function() return cs.w end)
                return ok and w or nil end)()) or nil
            lines[#lines + 1] = string.format("%s vis=%s actual=%s state=%s alpha=%s inter=%s hit=%s sel=%s idx=%s",
                tostring(T.safe(list, "get_Name")), tostring(T.safe(list, "get_Visible")),
                tostring(T.safe(list, "get_ActualVisible")), tostring(T.safe(list, "get_PlayState")),
                tostring(alpha), tostring(T.safe(list, "get_Interactive")), tostring(T.safe(list, "get_HitVisible")),
                tostring(T.safe(T.safe(list, "get_SelectedItem") or list, "get_Name")), tostring(T.safe(list, "get_SelectedIndex")))
        end
        local joined = table.concat(lines, " | ")
        if joined ~= st.last_list_debug then
            st.last_list_debug = joined
            log.info("lists " .. name .. ": " .. joined)
        end
    end

    -- Selection of the GUI's lists without many items (tabs). A change means
    -- the option list now shows other content.
    local sels = {}
    for _, l in ipairs(st.list_nodes) do
        local m = T.safe(l, "get_ItemMax")
        if type(m) ~= "number" or m <= 10 then sels[#sels + 1] = tostring(T.safe(l, "get_SelectedIndex")) end
    end
    st.other_sel = table.concat(sels, ",")

    for i, list in ipairs(st.list_nodes) do
        M.note_shown(st, tostring(T.safe(list, "get_Name")) .. "#" .. i, T.shown(list))
        if T.shown(list) and T.safe(list, "get_SelectedItem") ~= nil then
            last_menu_frame = frame  -- a menu is on screen: camera control stays off
        end
        if T.shown(list) and T.safe(list, "get_Scrolling") ~= true
            and not SKIP_LISTS[tostring(T.safe(list, "get_Name"))] then
            local key = tostring(T.safe(list, "get_Name")) .. "#" .. i
            local item = T.safe(list, "get_SelectedItem")
            if item ~= nil then
                local texts, pos, idx = describe(element, list, item)
                local group, grouped = group_of(st, key, list, item, idx)
                if grouped then
                    -- Positions count the unselectable headings, which misleads; leave them out.
                    pos = ""
                end
                local joined = table.concat(texts, ", ")
                local sig = tostring(idx) .. "|" .. joined

                -- Speak only what stays the same over two checks: while a list
                -- scrolls, reused rows briefly show the previous entry's text.
                local pend = st.pending[key]
                if pend == nil or pend.sig ~= sig then
                    st.pending[key] = { sig = sig, since = frame }
                elseif frame - pend.since >= STABLE_FRAMES and pend.done == nil then
                    pend.done = true
                    local prev = st.lists[key]
                    if prev == nil or prev.idx ~= idx or prev.label ~= texts[1] then
                        local parts = {}
                        if not st.context_spoken then
                            st.context_spoken = true
                            mouse.on_menu_opened()
                            local h = not NO_CONTEXT[name] and context_of(view) or nil
                            local already = RE4ACCESS_SCREEN_SPOKEN and RE4ACCESS_SCREEN_SPOKEN[name]
                            if h and already and already:find(h:sub(1, 40), 1, true) then
                                h = nil  -- the screen reader has just read this text
                            end
                            if h then
                                parts[#parts + 1] = h
                                log.info("menu " .. name .. " context: " .. h)
                            end
                        end
                        local last_group = st.spoken_group and st.spoken_group[key]
                        if group and group ~= last_group then
                            parts[#parts + 1] = group .. ":"
                        end
                        st.spoken_group = st.spoken_group or {}
                        st.spoken_group[key] = group
                        if joined ~= "" then parts[#parts + 1] = joined end
                        if pos ~= "" then parts[#parts + 1] = pos end
                        if #parts > 0 then
                            local line = table.concat(parts, ", "):gsub("([%.%!%?:]),", "%1")
                            speech.say(line, true)
                        end
                        if config.get("read_descriptions") and texts[1] then
                            local d, dh = description_of(view, texts[1])
                            if d then
                                log.info("description for " .. tostring(texts[1]) .. " (header " .. tostring(dh) .. "): " .. d)
                                speech.say(d, false)
                            end
                        end
                        if config.get("debug_probe") then log.info("rows: " .. row_debug(list)) end
                        log.info(string.format("menu %s list %s idx=%s count=%s texts=[%s]",
                            name, key, tostring(idx), tostring(T.safe(list, "get_ItemMax")), joined))
                    elseif prev.joined ~= joined then
                        -- Same entry, value changed (left/right on a selector or slider).
                        local value = {}
                        for j = 2, #texts do value[#value + 1] = texts[j] end
                        speech.say(#value > 0 and table.concat(value, ", ") or joined, true)
                        log.info(string.format("menu %s value -> [%s]", name, joined))
                    end
                    st.lists[key] = { idx = idx, label = texts[1], joined = joined }
                end
            end
        end
    end
end

function M.on_frame()
    frame = frame + 1
    if frame % CHECK_EVERY ~= 0 then return end
    local seen = {}
    for name, element in pairs(drawn) do
        seen[name] = true
        local ok, err = true, nil
        if not SKIP_GUIS[name] then ok, err = pcall(check_gui, name, element) end
        if not ok and not errors_logged[name] then
            errors_logged[name] = true  -- once per GUI, so a persistent failure does not flood the log
            log.error("menu reader " .. name .. ": " .. tostring(err))
        end
    end
    for name in pairs(state) do
        if not seen[name] then
            state[name] = nil
            if RE4ACCESS_SCREEN_SPOKEN then RE4ACCESS_SCREEN_SPOKEN[name] = nil end
        end
    end
    drawn = {}
end

return M
