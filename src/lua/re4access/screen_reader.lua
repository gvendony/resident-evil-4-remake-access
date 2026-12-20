-- Reads screens that have no list: header and body text when the screen
-- appears, and slider values when they change.
--
-- Observed 2026-11-29: Gui_ui0410 (chainsaw.SelectSDRBrightnessMaxGuiBehavior)
-- has m_header "Max Brightness", two m_text lines, guides "Darker"/"Brighter",
-- and the slider position in the behaviour field _CurrStep (0..20).
local M = {}
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local log = require("re4access.log")
local speech = require("re4access.speech")
local T = require("re4access.gui_text")

-- GUIs that are never read as screens: fades, mouse cursor, button hints, logo slides.
local SKIP = {
    WhiteFade = true, BlackFade = true,
    Gui_ui0300 = true,  -- chainsaw.MouseCursorGuiBehavior
    Gui_ui0200 = true,  -- chainsaw.GeneralGuideGuiBehavior (button hints)
    Gui_ui0900 = true,  -- chainsaw.WakeUpSlidesGuiBehavior (logos)
    Gui_ui2160 = true,  -- action prompt (climb, vault, drop): action_prompt.lua
    -- Attache case: read by case_reader (tab, selected item); the ammo HUD
    -- (Gui_ui2030 "0 / 10") and slot counts (Gui_ui3002) would only be noise.
    Gui_ui3030 = true, Gui_ui3005 = true, Gui_ui3002 = true, Gui_ui2030 = true,
}

local ONCE_PER_TEXT = { Gui_ui2170 = true }  -- chainsaw.PurposeGuiBehavior (objective)
RE4ACCESS_SAID_ONCE = RE4ACCESS_SAID_ONCE or {}
local said_once = RE4ACCESS_SAID_ONCE

local LIST_TYPES = {
    ["via.gui.ItemsControl"] = true, ["via.gui.ScrollList"] = true,
    ["via.gui.ScrollGrid"] = true, ["via.gui.ListView"] = true,
}
local TEXT_TYPES = { ["via.gui.Text"] = true, ["via.gui.MaterialText"] = true }

local SETTLE_FRAMES = 12  -- texts are filled in a few frames after a GUI appears
local NEW_TEXT_CHECKS = 15  -- look for newly shown text every 15 checks (~0.5 s)

local drawn = {}
local screens = {}  -- GUI name -> { age =, spoken =, slider = }
local frame = 0

function M.on_gui_element(element, context)
    local go = T.safe(element, "get_GameObject")
    if go ~= nil then
        local name = T.safe(go, "get_Name")
        if name ~= nil and not SKIP[name] then drawn[name] = element end
    end
    return true
end

-- Visible texts as { name =, text = } in tree order.
local function named_texts(node, acc, depth)
    acc = acc or {}
    depth = depth or 0
    if node == nil or depth > 30 then return acc end
    if T.safe(node, "get_Visible") == false then return acc end
    if TEXT_TYPES[T.type_name(node)] then
        local s = T.text_of(node)
        if s then acc[#acc + 1] = { name = tostring(T.safe(node, "get_Name")), text = s } end
    end
    local child = T.safe(node, "get_Child")
    while child ~= nil do
        named_texts(child, acc, depth + 1)
        child = T.safe(child, "get_Next")
    end
    return acc
end

-- Header first, then body text. Slider end labels (m_guide_l/r) are spoken
-- once as a range hint, in left-to-right order.
local function compose(texts)
    local header, body, left, right = nil, {}, nil, nil
    for _, t in ipairs(texts) do
        if t.name == "m_header" and header == nil then header = t.text
        elseif t.name == "m_guide_l" then left = t.text
        elseif t.name == "m_guide_r" then right = t.text
        else body[#body + 1] = t.text end
    end
    local parts = {}
    if header then parts[#parts + 1] = header end
    for _, b in ipairs(body) do parts[#parts + 1] = b end
    if left and right then parts[#parts + 1] = "Left: " .. left .. ", right: " .. right end
    local out, seen = {}, {}
    for _, p in ipairs(parts) do
        p = p:gsub("%*", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if p ~= "" and not seen[p] then
            seen[p] = true  -- the same text drawn in two layers (CHAPTER 1) is spoken once
            -- Add a full stop only where the text has no closing punctuation.
            if not p:find("[%.%!%?:]$") then p = p .. "." end
            out[#out + 1] = p
        end
    end
    return table.concat(out, " ")
end

local function behaviour_with_field(element, field_name)
    local go = T.safe(element, "get_GameObject")
    local comps = go and T.safe(go, "get_Components")
    if comps == nil then return nil end
    local ok, arr = pcall(function() return comps:get_elements() end)
    if not ok or arr == nil then return nil end
    for _, c in ipairs(arr) do
        local td = c:get_type_definition()
        if td and td:get_full_name():find("^chainsaw%.") then
            local t = td
            while t ~= nil do
                if t:get_field(field_name) then return c end
                t = t:get_parent_type()
            end
        end
    end
    return nil
end

local slider_max = T.slider_max
local find_visible = T.find_visible
local first_number = T.first_number

local function gauge_value(view)
    local slider = find_visible(view, "c_slider")
    if slider == nil then return nil end
    return T.slider_value(slider)
end

-- Behaviour fields that hold a screen's adjustable value, and how to speak them.
-- Observed 2026-11-29: _CurrStep on Gui_ui0410/0411 (0..20), gridSize on
-- Gui_ui0417 (chainsaw.ScreenAreaSettingGuiBehavior, 0.90..1.00 in 0.01 steps).
local FIELD_VALUES = {
    { field = "_CurrStep", format = function(v, view)
        return string.format("%s of %d", tostring(v), slider_max(view)) end },
    { field = "gridSize", format = function(v)
        return string.format("%d percent", math.floor(v * 100 + 0.5)) end },
}

local function find_value_source(element)
    for _, spec in ipairs(FIELD_VALUES) do
        local b = behaviour_with_field(element, spec.field)
        if b then return { behaviour = b, spec = spec } end
    end
    return nil
end

-- Current value text of the screen, or nil. Falls back to the drawn gauge.
local function current_value(st, name, view)
    if st.source then
        local v = st.source.behaviour:get_field(st.source.spec.field)
        if v == nil then return nil end
        return st.source.spec.format(v, view)
    end
    local v, max, raw = gauge_value(view)
    if raw and raw ~= st.last_raw then
        st.last_raw = raw
        log.info("gauge " .. name .. ": " .. raw .. " -> " .. tostring(v))
    end
    if v then return string.format("%d of %d", v, max) end
    return nil
end

local function check(name, element)
    local view = T.safe(element, "get_View")
    if view == nil then return end
    local st = screens[name]
    if st == nil then
        st = { age = 0 }
        screens[name] = st
        st.source = find_value_source(element)
    end
    st.age = st.age + 1

    if st.age < SETTLE_FRAMES then return end
    if st.has_list == nil then
        -- Screens with a list are read by menu_reader. Checked once, the tree walk is costly.
        local shown = 0
        for _, l in ipairs(T.find_types(view, LIST_TYPES)) do
            -- Hidden lists (objective HUD keeps an empty sub-objective list) do not count.
            if T.shown(l) then shown = shown + 1 end
        end
        st.has_list = shown > 0
    end
    if st.has_list then return end

    local value = current_value(st, name, view)
    if st.spoken == nil then
        local texts = named_texts(view)
        st.seen = {}
        for _, t in ipairs(texts) do st.seen[t.name .. "=" .. t.text] = true end
        local text = compose(texts)
        st.spoken = text
        st.value = value
        local full = text
        if value then full = (text ~= "" and (text .. " ") or "") .. value end
        -- The objective (Gui_ui2170) is shown again each time the attache case
        -- or the pause menu opens: say it only when it is new.
        -- The objective shown with the attache case would cut off the item.
        if name == "Gui_ui2170" and RE4ACCESS_CASE_OPEN then full = "" end
        if ONCE_PER_TEXT[name] and full ~= "" then
            if said_once[name] == full then full = "" else said_once[name] = full end
        end
        if full ~= "" then
            speech.say(full, true)
            log.info("screen " .. name .. ": " .. full)
            -- Remembered so menu_reader does not read the same text again when
            -- the screen's buttons appear later (observed on Gui_ui8010).
            RE4ACCESS_SCREEN_SPOKEN = RE4ACCESS_SCREEN_SPOKEN or {}
            RE4ACCESS_SCREEN_SPOKEN[name] = full
        end
        -- Last screen that appeared, for modules that wait for one (the route
        -- counts an item pickup or a read file as a done action).
        RE4ACCESS_LAST_SCREEN = { name = name, t = clock.now() }
    elseif value ~= nil and value ~= st.value then
        st.value = value
        speech.say(value, true)
    elseif st.age % NEW_TEXT_CHECKS == 0 then
        -- Text that appears on a screen that is already shown (loading screen
        -- "START" prompt). Plain numbers are skipped: counters change constantly.
        local fresh = {}
        for _, t in ipairs(named_texts(view)) do
            local k = t.name .. "=" .. t.text
            if not st.seen[k] then
                st.seen[k] = true
                if not t.text:find("^[%d%s%%/%.,:]+$") then fresh[#fresh + 1] = t end
            end
        end
        if #fresh > 0 then
            local line = compose(fresh)
            if line ~= "" then
                speech.say(line, false)
                log.info("screen " .. name .. " new text: " .. line)
            end
        end
    end
end

function M.on_frame()
    frame = frame + 1
    if frame % 2 ~= 0 then return end
    local seen = {}
    for name, element in pairs(drawn) do
        seen[name] = true
        local ok, err = pcall(check, name, element)
        if not ok and screens[name] and not screens[name].error_logged then
            screens[name].error_logged = true
            log.error("screen reader " .. name .. ": " .. tostring(err))
        end
    end
    for name in pairs(screens) do
        if not seen[name] then screens[name] = nil end
    end
    drawn = {}
end

return M
