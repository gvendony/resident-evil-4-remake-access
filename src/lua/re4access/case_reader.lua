-- Attache case (Tab / I): says the tab when it changes and the selected item
-- of the Items grid (name and description) when the selection changes.
-- Observed 2026-11-29:
--   Gui_ui3030 (chainsaw.ItemWindowTabGuiBehavior): c_tab/c_tab_list_N/m_tab,
--     only the current tab's label is shown (ITEMS, CRAFTING, FILES, ...).
--   Gui_ui3005 (chainsaw.AcHudGuiBehavior): c_mode/c_caption/m_item (name),
--     m_caption (description), c_custom_param_N (specs), sl_feature (perks).
--     Its c_ticket/c_spinel/c_money texts are templates ("x", "Money ptas.").
local speech = require("re4access.speech")
local log = require("re4access.log")
local T = require("re4access.gui_text")
local M = {}

local drawn, last = {}, {}
-- Content GUI of each tab: files, crafting, key items & treasures, items.
local CONTENT = {
    { gui = "Gui_ui3200", tab = "FILES" },
    { gui = "Gui_ui3070", tab = "CRAFTING" },
    { gui = "Gui_ui3080", tab = "KEY ITEMS & TREASURES" },
    { gui = "Gui_ui3004", tab = "ITEMS" },
    { gui = "Gui_ui3100", tab = "MAP" },   -- map view (zoom / floor buttons list)
}
local TRACKED = { Gui_ui3030 = true, Gui_ui3005 = true, Gui_ui3080 = true,
    Gui_ui3200 = true, Gui_ui3070 = true, Gui_ui3004 = true, Gui_ui3100 = true }
local tab_said, item_said = nil, nil
local frame = 0
local last_labels = nil
local tab_seen = nil
local tab_spoken_now = false
local empty_checks = 0
local lock_open = false

function M.on_gui_element(element, context)
    local go = T.safe(element, "get_GameObject")
    if go ~= nil then
        local name = T.safe(go, "get_Name")
        if TRACKED[name] then drawn[name] = element end
    end
    return true
end

-- Visible text of the first shown node named `name` under node.
local function text_named(node, name, depth)
    depth = depth or 0
    if node == nil or depth > 30 or not T.shown(node) then return nil end
    if T.safe(node, "get_Name") == name then
        local s = T.text_of(node)
        if s and s ~= "" then return s end
    end
    local child = T.safe(node, "get_Child")
    while child ~= nil do
        local s = text_named(child, name, depth + 1)
        if s then return s end
        child = T.safe(child, "get_Next")
    end
    return nil
end

local function nice(tab)
    -- "KEYITEM & TREASURE" -> "Keyitem & treasure"
    return tab:sub(1, 1) .. tab:sub(2):lower()
end

function M.on_frame()
    frame = frame + 1
    if frame % 6 ~= 0 then return end
    last, drawn = drawn, {}
    local tabs = last.Gui_ui3030
    local was_open = RE4ACCESS_CASE_OPEN
    RE4ACCESS_CASE_OPEN = tabs ~= nil
    if tabs == nil then
        -- Only after a real opening (a tab was said): the tab bar also flashes
        -- up while a checkpoint loads (observed after continuing).
        if was_open and tab_said then speech.say("Case closed", false) end
        tab_said, tab_seen, tab_spoken_now = nil, nil, false
        empty_checks = 0
        -- Using a key item at a lock (observed 2026-11-30, the lodge basement
        -- door): the key items grid Gui_ui3080 opens on its own, without the
        -- case's tab bar. Space uses the selected item, Escape goes back.
        local keys = last.Gui_ui3080
        if keys then
            local view = T.safe(keys, "get_View")
            local name = text_named(view, "m_item")
            if not lock_open then
                lock_open = true
                item_said = nil
                local need = ""
                local it = package.loaded["re4access.interact"]
                local okp, p = pcall(function()
                    return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
                end)
                if it and it.lock_near and okp and p then
                    local locked, needs = it.lock_near({ x = p.x, y = p.y, z = p.z }, 3)
                    if locked and needs then need = ". This lock needs " .. needs end
                end
                speech.say("Use a key item" .. need .. ". Space uses the selected one, Escape goes back", true)
                log.info("case: key item use screen")
            end
            if name and name ~= item_said then
                item_said = name
                local caption = text_named(view, "m_caption")
                speech.say(name .. (caption and (". " .. caption) or ""), false)
            end
        else
            lock_open, item_said = false, nil
        end
        return
    end
    lock_open = false
    -- The current tab is told by the content GUI on screen; the tab bar's
    -- labels and its focus index do not line up (observed 2026-11-29).
    -- None of them drawn (the tab bar alone shows while loading): say nothing.
    local tab = nil
    for _, c in ipairs(CONTENT) do
        if last[c.gui] then tab = c.tab break end
    end
    -- A tab counts after two checks in a row (~0.1 s): when the case opens,
    -- no content GUI is drawn for a moment, which looked like the Map tab.
    if tab ~= tab_seen then
        tab_seen = tab
        tab = nil
    end
    if tab and tab ~= tab_said then
        tab_said, item_said = tab, nil
        speech.say(nice(tab) .. " tab", true)
        log.info("case: tab " .. tab)
        tab_spoken_now = true
    end
    -- Items are read only after the tab name has been said in this opening.
    if not tab_spoken_now then return end
    local cur = tab_said
    local hud = (cur == "KEY ITEMS & TREASURES") and last.Gui_ui3080 or last.Gui_ui3005
    if hud and cur ~= nil and cur ~= "CRAFTING" and cur ~= "FILES" then
        local view = T.safe(hud, "get_View")
        local name = text_named(view, "m_item")
        -- No item name: the cursor is on an empty slot. Said after two checks
        -- (~0.1 s), so a moment between two items does not count.
        if name == nil then
            empty_checks = empty_checks + 1
            if empty_checks == 2 and item_said ~= "" then
                item_said = ""
                speech.say("Empty", true)
            end
        else
            empty_checks = 0
        end
        if name and name ~= item_said then
            item_said = name
            local caption = text_named(view, "m_caption")
            -- Interrupts: moving on quickly should not queue long descriptions.
            speech.say(name .. (caption and (". " .. caption) or ""), true)
            log.info("case: item " .. name)
        end
    end
end

return M
