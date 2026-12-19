-- Stand-ins for the REFramework environment (sdk, reframework, json, fs, re,
-- log, imgui) and the mod's native plugin (re4access_speech), so the mod's Lua
-- modules can be loaded and exercised outside the game.
--
-- Game objects are built with M.obj{ fields = {...}, methods = {...}, type = "..." }:
-- obj:get_field(name) reads fields, obj:call(name, ...) runs methods (a value
-- that is not a function is returned as is). M.dict / M.list build the
-- System.Collections.Generic layouts the mod reads (_entries/_count, _items/_size).
local M = {}

M.root = nil         -- repository root, set by run.lua
M.said = {}          -- { text, interrupt } spoken through the plugin
M.said_voice = {}    -- { text, voice, interrupt } spoken with a separate SAPI voice
M.keys = {}          -- vk -> true while "held"
M.physical = {}      -- vk -> true while the user holds it (physical_key_down)
M.singletons = {}    -- managed singletons by type name
M.types = {}         -- type name -> type definition stub (find_type_definition)
M.files = {}         -- fs: in-memory files
M.native_calls = {}  -- plugin calls other than speech: { name, args... }
M.captured = nil     -- keys the plugin is capturing
M.capture_queue = {}
M.scene_components = {}  -- type name -> list of components (findComponents)
M.time = 0           -- os.clock and clock.now in tests

local function pack(...) return { n = select("#", ...), ... } end

-- Game object ---------------------------------------------------------------
local Obj = {}
Obj.__index = Obj

function M.obj(spec)
    spec = spec or {}
    return setmetatable({ fields = spec.fields or {}, methods = spec.methods or {}, type = spec.type or "mock.Object" }, Obj)
end

function Obj:get_field(name)
    local v = self.fields[name]
    if v == nil then error("mock: no field " .. tostring(name) .. " on " .. self.type) end
    if v == M.NIL then return nil end
    return v
end

function Obj:set_field(name, v) self.fields[name] = v end

function Obj:call(name, ...)
    local m = self.methods[name]
    if m == nil then error("mock: no method " .. tostring(name) .. " on " .. self.type) end
    if type(m) == "function" then return m(self, ...) end
    if m == M.NIL then return nil end
    return m
end

function Obj:get_type_definition()
    return M.typedef(self.type)
end

function Obj:get_elements()
    if self.elements then return self.elements end
    error("mock: not an array")
end

M.NIL = setmetatable({}, { __tostring = function() return "mock.NIL" end })

-- System.Collections.Generic.List<T>
function M.list(items)
    local arr = M.obj({ type = "System.Object[]" })
    arr.elements = items
    return M.obj({ type = "System.Collections.Generic.List`1", fields = { _items = arr, _size = #items },
        methods = { get_Count = #items, get_Item = function(_, i) return items[i + 1] end } })
end

-- System.Collections.Generic.Dictionary<K, V> from { {key, value}, ... }
function M.dict(pairs_list)
    local entries = {}
    for i, kv in ipairs(pairs_list) do
        entries[i] = M.obj({ type = "Entry", fields = { key = kv[1], value = kv[2] } })
    end
    local arr = M.obj({ type = "Entry[]" })
    arr.elements = entries
    return M.obj({ type = "System.Collections.Generic.Dictionary`2", fields = { _entries = arr, _count = #entries } })
end

function M.vec(x, y, z) return { x = x, y = y, z = z } end

-- Type definitions: every lookup answers, methods return nil unless set.
local TD = {}
TD.__index = TD
function M.typedef(name)
    local td = M.types[name]
    if td == nil then
        td = setmetatable({ name = name, methods = {} }, TD)
        M.types[name] = td
    end
    return td
end
function TD:get_full_name() return self.name end
function TD:get_name() return (self.name:match("([^%.]+)$")) end
function TD:get_method(sig)
    local m = self.methods[sig]
    if m == nil then
        m = { sig = sig, impl = nil }
        function m:call(obj, ...) if self.impl then return self.impl(obj, ...) end return nil end
        function m:get_name() return (self.sig:match("^[^%(]+")) end
        function m:get_num_params() return 0 end
        function m:get_return_type() return nil end
        function m:get_param_types() return {} end
        self.methods[sig] = m
    end
    return m
end
function TD:get_methods() return {} end
function TD:get_fields() return {} end
function TD:get_parent_type() return nil end
function TD:is_a() return false end

-- Globals ---------------------------------------------------------------------
function M.install()
    sdk = {
        find_type_definition = function(name) return M.typedef(name) end,
        get_managed_singleton = function(name) return M.singletons[name] end,
        get_native_singleton = function(name) return M.singletons["native:" .. name] end,
        call_native_func = function(obj, td, method, ...)
            if obj and obj.call then return obj:call(method, ...) end
            return nil
        end,
        typeof = function(name) return name end,
        hook = function() end,
        to_managed_object = function(x) return x end,
        get_primary_camera = function() return M.singletons["camera"] end,
        create_instance = function() return nil end,
        PreHookResult = { CALL_ORIGINAL = 0, SKIP_ORIGINAL = 1 },
    }
    Vector3f = { new = function(x, y, z) return { x = x, y = y, z = z } end }
    reframework = {
        is_key_down = function(_, vk) return M.keys[vk] == true end,
        is_drawing_ui = function() return M.drawing_ui == true end,
        get_game_name = function() return "re4" end,
    }
    re = {
        on_frame = function() end, on_pre_gui_draw_element = function() end,
        on_draw_ui = function() end, on_config_save = function() end,
        on_script_reset = function() end,
    }
    imgui = setmetatable({}, { __index = function() return function() return false end end })
    draw = imgui
    log = { info = function() end, warn = function() end, error = function() end, debug = function() end }
    fs = {
        write = function(p, s) M.files[p] = s end,
        read = function(p) return M.files[p] end,
        glob = function() return {} end,
    }
    json = {
        load_file = function(p)
            if p:find("^re4access_nav/") and M.root then
                local f = io.open(M.root .. "/data/nav/" .. p:sub(#"re4access_nav/" + 1), "rb")
                if not f then return nil end
                local s = f:read("a")
                f:close()
                return M.json_decode(s)
            end
            if M.files[p] then
                local ok, v = pcall(M.json_decode, M.files[p])   -- a broken file reads as nil
                if ok then return v end
            end
            return nil
        end,
        dump_file = function(p, v) M.files[p] = M.json_encode(v) return true end,
    }
    re4access_speech = {
        is_ready = function() return true end,
        status = function() return "mock" end,
        screen_reader = function() return "mock" end,
        speak = function(text, interrupt) M.said[#M.said + 1] = { text = text, interrupt = interrupt } end,
        silence = function() end,
        speak_voice = function(text, voice, interrupt)
            M.said_voice[#M.said_voice + 1] = { text = text, voice = voice, interrupt = interrupt }
            return true
        end,
        is_foreground = function() return true end,
        park_mouse = function() return true end,
        mouse_move = function(dx, dy) M.native_calls[#M.native_calls + 1] = { "mouse_move", dx, dy } end,
        mouse_button = function(b, down) M.native_calls[#M.native_calls + 1] = { "mouse_button", b, down } end,
        key_event = function(vk, down) M.native_calls[#M.native_calls + 1] = { "key_event", vk, down } end,
        capture_keys = function(keys) M.captured = keys M.capture_queue = {} end,
        poll_keys = function() local q = M.capture_queue M.capture_queue = {} return q end,
        capture_info = function() return { hooked = true, error = 0, events = 0, swallowed = 0 } end,
        physical_key_down = function(vk) return M.physical[vk] == true end,
        update_fetch = function() return false end,
        update_poll = function() return nil end,
        update_launch = function() return false end,
        play_tone = function() end,
    }
    local real_clock = os.clock
    M.real_clock = real_clock
    os.clock = function() return M.time end
end

-- Spoken texts since the last call, joined with " | ".
function M.take_said()
    local out = {}
    for i, s in ipairs(M.said) do out[i] = s.text end
    M.said = {}
    M.said_voice = {}
    return table.concat(out, " | ")
end

-- Minimal JSON encoder for plain tables (arrays are tables with [1]).
function M.json_encode(v)
    if type(v) == "string" then
        return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
    end
    if type(v) ~= "table" then return tostring(v) end
    local out = {}
    if v[1] ~= nil then
        for i, x in ipairs(v) do out[i] = M.json_encode(x) end
        return "[" .. table.concat(out, ",") .. "]"
    end
    for k, x in pairs(v) do out[#out + 1] = M.json_encode(tostring(k)) .. ":" .. M.json_encode(x) end
    return "{" .. table.concat(out, ",") .. "}"
end

-- Minimal JSON decoder (objects, arrays, strings, numbers, true/false/null).
function M.json_decode(s)
    local pos = 1
    local function ws() pos = s:find("[^ \t\r\n]", pos) or #s + 1 end
    local value
    local function str()
        local out, i = {}, pos + 1
        while true do
            local c = s:sub(i, i)
            if c == '"' then break end
            if c == "\\" then
                local n = s:sub(i + 1, i + 1)
                local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
                if n == "u" then
                    out[#out + 1] = utf8.char(tonumber(s:sub(i + 2, i + 5), 16))
                    i = i + 6
                else
                    out[#out + 1] = map[n] or n
                    i = i + 2
                end
            else
                local j = s:find('["\\]', i)
                out[#out + 1] = s:sub(i, j - 1)
                i = j
            end
        end
        pos = i + 1
        return table.concat(out)
    end
    function value()
        ws()
        local c = s:sub(pos, pos)
        if c == "{" then
            pos = pos + 1
            local t = {}
            ws()
            if s:sub(pos, pos) == "}" then pos = pos + 1 return t end
            while true do
                ws()
                local k = str()
                ws(); pos = pos + 1  -- :
                t[k] = value()
                ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == "}" then return t end
            end
        elseif c == "[" then
            pos = pos + 1
            local t = {}
            ws()
            if s:sub(pos, pos) == "]" then pos = pos + 1 return t end
            while true do
                t[#t + 1] = value()
                ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == "]" then return t end
            end
        elseif c == '"' then
            return str()
        elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4 return true
        elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5 return false
        elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4 return nil
        else
            local num = s:match("^-?[%d%.eE+%-]+", pos)
            pos = pos + #num
            return tonumber(num)
        end
    end
    return value()
end

-- Forget every loaded mod module and the per-test state.
function M.reset()
    for name in pairs(package.loaded) do
        if name:find("^re4access") then package.loaded[name] = nil end
    end
    for k in pairs(_G) do
        if type(k) == "string" and k:find("^RE4ACCESS_") then _G[k] = nil end
    end
    M.said, M.keys, M.singletons, M.types, M.files = {}, {}, {}, {}, {}
    M.physical = {}
    M.native_calls, M.captured, M.capture_queue, M.scene_components = {}, nil, {}, {}
    M.time = 0
    M.install()
end

-- A game restart: the Lua modules and globals are gone, the files stay.
function M.reset_modules_keep_files()
    for name in pairs(package.loaded) do
        if name:find("^re4access") then package.loaded[name] = nil end
    end
    for k in pairs(_G) do
        if type(k) == "string" and k:find("^RE4ACCESS_") then _G[k] = nil end
    end
end

return M
