-- Values that a menu shows as images instead of text, read from the game's own
-- GUI behaviour objects.
--
-- Observed 2026-11-29 (Gui_ui0430, chainsaw.InitLanguageSettingGuiBehavior):
-- each row is a chainsaw.InitLanguageSettingGuiBehavior.ItemSwitch with
-- CaptionMsgID (row label), SelectedIdx, MessageGuids (text values) and
-- MessageLangues (chainsaw.option.AppLanguage values for language rows).
local T = require("re4access.gui_text")
local log = require("re4access.log")
local M = {}

-- English names for chainsaw.option.AppLanguage enum names (observed in the
-- demo: 0 UNKNOWN .. 14 POLISH). Unknown names are spoken as the enum name.
local LANGUAGE_NAMES = {
    JAPANESE = "Japanese", ENGLISH = "English", FRENCH = "French", ITALIAN = "Italian",
    GERMAN = "German", SPANISH = "Spanish", RUSSIAN = "Russian",
    CHINESE_TRADITIONAL = "Traditional Chinese", CHINESE_SIMPLIFIED = "Simplified Chinese",
    KOREAN = "Korean", BRAZILIAN_PORTUGUESE = "Brazilian Portuguese", ARABIC = "Arabic",
    LATIN_AMERICAN_SPANISH = "Latin American Spanish", POLISH = "Polish", UNKNOWN = "Unknown",
}

local enum_names = nil  -- AppLanguage value -> enum name

local function load_enum()
    enum_names = {}
    local td = sdk.find_type_definition("chainsaw.option.AppLanguage")
    if td == nil then return end
    for _, f in ipairs(td:get_fields()) do
        if f:is_static() then
            local ok, v = pcall(f.get_data, f, nil)
            if ok and v ~= nil then enum_names[tonumber(v) or v] = f:get_name() end
        end
    end
    local seen = {}
    for v, n in pairs(enum_names) do seen[#seen + 1] = tostring(v) .. "=" .. n end
    log.info("AppLanguage enum: " .. table.concat(seen, ", "))
end

-- Array elements of an enum array arrive boxed (observed: sol.REManagedObject*).
local function unbox_enum(value)
    if type(value) ~= "userdata" then return value end
    local ok, v = pcall(function() return value:get_field("value__") end)
    if ok and type(v) == "number" then return v end
    ok, v = pcall(function() return value:call("ToString()") end)
    if ok and type(v) == "string" then return v end
    return nil
end

function M.language_name(value)
    if enum_names == nil then load_enum() end
    value = unbox_enum(value)
    if value == nil then return nil end
    if type(value) == "string" then return LANGUAGE_NAMES[value] or value end
    local name = enum_names[tonumber(value) or value]
    if name == nil then return "language " .. tostring(value) end
    return LANGUAGE_NAMES[name] or name
end

local function field(obj, name)
    local td = obj:get_type_definition()
    while td ~= nil do
        local f = td:get_field(name)
        if f then return f:get_data(obj) end
        td = td:get_parent_type()
    end
    return nil
end

local function element(arr, idx)
    if arr == nil or idx == nil then return nil end
    local ok, elems = pcall(function() return arr:get_elements() end)
    if not ok or elems == nil then return nil end
    return elems[idx + 1]
end

-- Value of one ItemSwitch row: message text, or language name.
local function switch_value(item)
    local idx = field(item, "<SelectedIdx>k__BackingField")
    local text = T.message(element(field(item, "<MessageGuids>k__BackingField"), idx))
    if text then return T.clean(text) end
    local lang = element(field(item, "<MessageLangues>k__BackingField"), idx)
    if lang ~= nil then return M.language_name(lang) end
    return nil
end

local getcomponent_failed = false

local function get_behaviour(gui_element, type_name)
    local go = T.safe(gui_element, "get_GameObject")
    if go == nil then return nil end
    local ok, c = pcall(function()
        return go:call("getComponent(System.Type)", sdk.typeof(type_name))
    end)
    if ok then return c end
    if not getcomponent_failed then
        getcomponent_failed = true
        log.warn("value provider: getComponent failed: " .. tostring(c))
    end
    return nil
end

local providers = {}
local reported = {}  -- diagnostic messages already logged

local function report(msg)
    if not reported[msg] then
        reported[msg] = true
        log.warn("value provider: " .. msg)
    end
end

-- Elements of a managed array or System.Collections.Generic.List.
local function elements_of(obj)
    if obj == nil then return {} end
    local ok, elems = pcall(function() return obj:get_elements() end)
    if ok and type(elems) == "table" then return elems end
    local items = field(obj, "_items")
    local size = field(obj, "_size")
    local ok2, arr = pcall(function() return items:get_elements() end)
    if not ok2 or type(arr) ~= "table" then return {} end
    local out = {}
    for i = 1, math.min(tonumber(size) or #arr, #arr) do out[i] = arr[i] end
    return out
end
M.elements_of = elements_of

-- Every ItemSwitch-like row object held in the behaviour's fields.
local function switch_rows(behaviour)
    local rows = {}
    local td = behaviour:get_type_definition()
    for _, f in ipairs(td:get_fields()) do
        if not f:is_static() then
            local ft = f:get_type()
            local tn = ft and ft:get_full_name() or ""
            if tn:find("ItemSwitch$") then
                local ok, v = pcall(f.get_data, f, behaviour)
                if ok and v ~= nil then rows[#rows + 1] = v end
            end
        end
    end
    if #rows == 0 then
        for _, v in ipairs(elements_of(field(behaviour, "ItemList"))) do rows[#rows + 1] = v end
    end
    return rows
end

-- Initial language/setup screen.
providers["chainsaw.InitLanguageSettingGuiBehavior"] = function(behaviour, label)
    local rows = switch_rows(behaviour)
    if #rows == 0 then report("InitLanguageSetting: no rows found"); return nil end
    local captions = {}
    for _, item in ipairs(rows) do
        local caption = T.clean(T.message(field(item, "<CaptionMsgID>k__BackingField")))
        captions[#captions + 1] = tostring(caption)
        if caption == label then
            local v = switch_value(item)
            if v == nil then report("InitLanguageSetting: no value for " .. label) end
            return v
        end
    end
    report("InitLanguageSetting: label '" .. label .. "' not among captions [" .. table.concat(captions, "; ") .. "]")
    return nil
end

-- Returns a value string for the row with this label in this GUI, or nil.
function M.value_for(gui_element, label)
    if label == nil then return nil end
    for type_name, fn in pairs(providers) do
        local b = get_behaviour(gui_element, type_name)
        if b ~= nil then
            local ok, v = pcall(fn, b, label)
            if not ok then report(type_name .. " error: " .. tostring(v)) end
            if ok and v ~= nil then
                -- Never speak object handles or addresses; they change every frame.
                if type(v) ~= "string" or v:find("REManagedObject") or v:find("0x%x%x%x%x") or v:find("%x%x%x%x%x%x%x%x%x%x%x%x") then
                    report(type_name .. " returned an object instead of text: " .. tostring(v))
                    return nil
                end
                return v
            end
        end
    end
    return nil
end

return M
