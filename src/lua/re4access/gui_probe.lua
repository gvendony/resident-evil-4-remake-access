-- Debug probe: records which GUIs are drawn and what text they show.
-- Output: reframework/data/re4access_gui_probe.txt. Observation only, changes nothing.
local M = {}
local log = require("re4access.log")
local T = require("re4access.gui_text")
local OD = require("re4access.object_dump")

RE4ACCESS_PROBE_OUT = RE4ACCESS_PROBE_OUT or {}  -- survives hot reload
local out = RE4ACCESS_PROBE_OUT
local dirty = false
local function write(line)
    out[#out + 1] = os.date("%H:%M:%S") .. " " .. line
    if #out > 20000 then table.remove(out, 1) end
    dirty = true
end

local function safe(obj, method, ...)
    local ok, v = pcall(obj.call, obj, method, ...)
    if ok then return v end
    return nil
end

local function type_name(obj)
    local ok, td = pcall(obj.get_type_definition, obj)
    if ok and td then return td:get_full_name() end
    return "?"
end

-- Walk a via.gui.PlayObject tree. Collects "path = text" for texts into acc,
-- and, when tree is given, one line per node with its type and visibility.
local function collect(node, path, acc, depth, tree)
    if node == nil or depth > 40 then return end
    local name = tostring(safe(node, "get_Name") or "?")
    local p = path .. "/" .. name
    local visible = safe(node, "get_Visible")
    local tn = type_name(node)
    local text = nil
    if tn == "via.gui.Text" or tn == "via.gui.MaterialText" then
        text = T.text_of(node)
        if text ~= nil and text ~= "" then
            acc[#acc + 1] = p .. (visible == false and " (hidden)" or "") .. " = " .. tostring(text)
        end
    end
    local extra = ""
    if tn == "via.gui.ScrollList" or tn == "via.gui.SelectItem" or tn == "via.gui.ItemsControl" then
        for _, m in ipairs({"get_SelectedIndex", "get_SelectedItem", "get_Selected", "get_Index", "get_FocusItem"}) do
            local v = safe(node, m)
            if v ~= nil then
                if type(v) == "userdata" then v = tostring(safe(v, "get_Name") or type_name(v)) end
                extra = extra .. " " .. m .. "=" .. tostring(v)
            end
        end
    end
    if tree ~= nil and #tree < 800 then
        tree[#tree + 1] = string.rep("  ", depth) .. name .. " [" .. tn .. "]" .. extra
            .. (visible == false and " hidden" or "")
            .. (text ~= nil and (" = " .. tostring(text)) or "")
    end
    local child = safe(node, "get_Child")
    while child ~= nil do
        collect(child, p, acc, depth + 1, tree)
        child = safe(child, "get_Next")
    end
end

local dumped = {}  -- GUI name -> node count of the last full tree dump

local drawn = {}      -- GUI game object name -> element, this window
local snapshots = {}  -- GUI name -> joined text from last snapshot
local active = {}     -- GUI names drawn in the previous window
local frame = 0
local behaviours = {}  -- title -> game GUI behaviour component, re-dumped while shown

function M.on_gui_element(element, context)
    local go = safe(element, "get_GameObject")
    if go ~= nil then
        local name = safe(go, "get_Name")
        if name ~= nil then drawn[name] = element end
    end
    return true
end

function M.on_frame()
    frame = frame + 1
    if frame % 30 ~= 0 then return end

    local now = {}
    for name, element in pairs(drawn) do
        now[name] = true
        if not active[name] then
            write("GUI shown: " .. name)
            local go = safe(element, "get_GameObject")
            local comps = go and safe(go, "get_Components")
            if comps ~= nil then
                local list = {}
                local ok, arr = pcall(function() return comps:get_elements() end)
                if ok and arr then
                    for _, c in ipairs(arr) do
                        local tn = type_name(c)
                        list[#list + 1] = tn
                        -- The game's own GUI behaviour holds the menu's logical state.
                        if tn:find("^chainsaw%.") and tn:find("Gui") then behaviours[name .. " " .. tn] = c end
                    end
                end
                write("  components: " .. table.concat(list, ", "))
            end
        end
        local view = safe(element, "get_View")
        local acc, tree = {}, {}
        if view ~= nil then collect(view, "", acc, 0, tree) end
        if dumped[name] ~= #tree then
            dumped[name] = #tree
            write("TREE " .. name .. " (" .. #tree .. " nodes, view type " .. (view and type_name(view) or "nil") .. ")")
            for _, line in ipairs(tree) do write("    " .. line) end
        end
        local joined = table.concat(acc, "\n")
        if snapshots[name] ~= joined then
            snapshots[name] = joined
            write("TEXT " .. name .. " (" .. #acc .. " items)")
            for _, line in ipairs(acc) do write("  " .. line) end
        end
    end
    for name in pairs(active) do
        if not now[name] then
            write("GUI hidden: " .. name)
            snapshots[name] = nil
        end
    end
    if frame % 90 == 0 then
        for title, c in pairs(behaviours) do
            local gui = title:match("^(%S+)")
            if now[gui] then OD.dump(title, c, 3) else behaviours[title] = nil end
        end
    end
    active = now
    drawn = {}
    if dirty then
        dirty = false
        fs.write("re4access_gui_probe.txt", table.concat(out, "\n") .. "\n")
    end
end

log.info("gui probe active")

return M
