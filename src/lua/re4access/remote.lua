-- Development remote control: lets the developer drive the game while
-- exploring a level from screenshots, through the plugin's reliable key input
-- (keys sent from another process were often missed).
-- Reads reframework/data/re4access_cmd.txt; a new file content is a list of
-- commands, one per line, run in order:
--   hold <key> <ms>     hold a key down for a time
--   tap <key>           press and release a key
--   wait <ms>
--   pos                 log the player's position and view yaw
-- Keys: see VK below (letters used by the game, arrows, F1-F11, PageUp/Down, Tab, Shift).
-- Only active with config debug_probe on, and only while the game has focus.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local M = {}

local FILE = "re4access_cmd.txt"
local VK = {
    W = 0x57, A = 0x41, S = 0x53, D = 0x44, E = 0x45, Q = 0x51, R = 0x52, F = 0x46,
    Space = 0x20, Enter = 0x0D, Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28, End = 0x23,
    F1 = 0x70, F2 = 0x71, F3 = 0x72, F4 = 0x73, F5 = 0x74, F6 = 0x75, F7 = 0x76, F8 = 0x77,
    PageUp = 0x21, PageDown = 0x22, Escape = 0x1B,
    V = 0x56, M = 0x4D, I = 0x49, G = 0x47, T = 0x54, Z = 0x5A, C = 0x43, X = 0x58, P = 0x50,
    Tab = 0x09, Shift = 0xA0, Backspace = 0x08, F9 = 0x78, F10 = 0x79, F11 = 0x7A,
    RCtrl = 0xA3, RShift = 0xA1, Delete = 0x2E, H = 0x48,
}

local last = nil
pcall(function() last = fs.read(FILE) end)
local queue = {}
local current = nil  -- { key, until_t } or { wait_until }

local function log_pos()
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local p = cm:call("getPlayerContextRef()"):call("get_Position")
    local cam = sdk.get_primary_camera()
    local a = cam:call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
    local yaw = math.deg(math.atan(-a.x, -a.z))
    log.info(string.format("remote pos (%.2f, %.2f, %.2f) yaw %.0f", p.x, p.y, p.z, yaw))
end

function M.on_unload()
    local n = re4access_speech
    if current and current.key and n and n.key_event then n.key_event(current.key, false) end
    current = nil
end

function M.on_frame()
    if not config.get("debug_probe") then return end
    local n = re4access_speech
    if n == nil or n.key_event == nil then return end

    local ok, content = pcall(fs.read, FILE)
    if ok and content and content ~= last then
        last = content
        for line in content:gmatch("[^\r\n]+") do
            local cmd, a1, a2 = line:match("^(%S+)%s*(%S*)%s*(%S*)")
            if cmd and cmd:sub(1, 1) ~= "#" then queue[#queue + 1] = { cmd = cmd, a1 = a1, a2 = tonumber(a2) or tonumber(a1), raw = line } end
        end
        log.info("remote: " .. #queue .. " commands")
    end

    if not n.is_foreground() then return end
    local t = clock.now()
    if current then
        if current.cond then
            if not current.cond() and t < current.until_t then return end
        elseif t < current.until_t then
            return
        end
        if current.key then n.key_event(current.key, false) end
        current = nil
    end
    local c = table.remove(queue, 1)
    if c == nil then return end
    local vk = VK[c.a1]
    if c.cmd == "hold" and vk then
        n.key_event(vk, true)
        current = { key = vk, until_t = t + (c.a2 or 200) / 1000 }
    elseif c.cmd == "tap" and vk then
        n.key_event(vk, true)
        current = { key = vk, until_t = t + 0.1 }
    elseif c.cmd == "wait" then
        current = { until_t = t + (c.a2 or 200) / 1000 }
    elseif c.cmd == "pos" then
        pcall(log_pos)
    elseif c.cmd == "walkto" then
        -- walkto <x> <z>: auto-walk to a point (line: "walkto -249.7 50.0")
        local x, z = tonumber(c.a1), c.a2
        local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
        local p = cm:call("getPlayerContextRef()"):call("get_Position")
        if x and z then
            require("re4access.autowalk").start_to({ name = "point", pos = { x = x, y = p.y, z = z } })
        end
    elseif c.cmd == "waitwalk" then
        -- Wait until the auto-walk has stopped (at most 30 s).
        local aw = require("re4access.autowalk")
        current = { until_t = t + 30, cond = function() return not aw.active() end }
    elseif c.cmd == "rec" then
        -- rec start <name> | rec point | rec action <Text_with_underscores> | rec stop
        local r = require("re4access.route")
        local sub = c.a1
        local arg = c.raw and c.raw:match("^rec%s+%S+%s+(.+)$")
        if sub == "start" then r.rec_start(arg or "route")
        elseif sub == "point" then r.rec_point(nil)
        elseif sub == "action" then r.rec_point(arg and arg:gsub("_", " ") or "Action")
        elseif sub == "stop" then r.rec_stop() end
    elseif c.cmd == "fightrec" then
        RE4ACCESS_FIGHTREC = c.a1 == "on"
        if c.a1 == "on" then RE4ACCESS_FIGHT_OUT = {} end
        log.info("fightrec " .. tostring(c.a1))
    elseif c.cmd == "eval" then
        -- eval: runs reframework/data/re4access_eval.lua (development probes);
        -- its function gets a log function, the result is logged.
        local okr, code = pcall(fs.read, "re4access_eval.lua")
        local f, err = nil, nil
        if okr and code then f, err = load(code, "eval", "t", _ENV) end
        if f then
            local ok, res = pcall(f, function(s) log.info("eval: " .. tostring(s)) end)
            log.info("eval result: " .. tostring(ok) .. " " .. tostring(res))
        else
            log.info("eval load error: " .. tostring(err))
        end
    elseif c.cmd == "odump" then
        -- odump <GameObject> <Field[.Field...]> <depth>: writes the object reached
        -- from the GameObject's behaviour component to re4access_objects.txt.
        pcall(function()
            local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
                sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
            local go = scene:call("findGameObject(System.String)", c.a1)
            local comps = go:call("get_Components")
            local obj = nil
            for i = 0, comps:call("get_Count") - 1 do
                local comp = comps:call("get_Item", i)
                local tn = comp:get_type_definition():get_full_name()
                if tn:find("^chainsaw%.") then obj = comp end
            end
            local path = c.raw:match("^%S+%s+%S+%s+(%S+)") or ""
            for f in path:gmatch("[^%.]+") do
                if obj == nil then break end
                obj = obj:get_field(f)
            end
            local depth = tonumber(c.raw:match("(%d+)%s*$")) or 2
            require("re4access.object_dump").dump(c.a1 .. " " .. path, obj, depth)
            log.info("odump " .. c.a1 .. " " .. path .. " done")
        end)
    elseif c.cmd == "tfind" then
        -- tfind <Type1,Type2,...> <word>: does the type exist, members with the
        -- word, and the managed singleton's values for parameterless getters.
        for tn in (c.a1 or ""):gmatch("[^,]+") do
            local td = sdk.find_type_definition(tn)
            if td == nil then
                log.info("tfind " .. tn .. ": no such type")
            else
                local single = nil
                pcall(function() single = sdk.get_managed_singleton(tn) end)
                local out = {}
                local word = (c.raw:match("^%S+%s+%S+%s+(%S+)") or ""):lower()
                local t = td
                while t do
                    for _, m in ipairs(t:get_methods()) do
                        local n = m:get_name()
                        if word == "" or n:lower():find(word, 1, true) then
                            local v = ""
                            if single and m:get_num_params() == 0 and n:sub(1, 4) == "get_" then
                                local ok, r = pcall(m.call, m, single)
                                v = "=" .. tostring(ok and r)
                            end
                            out[#out + 1] = n .. "(" .. m:get_num_params() .. ")" .. v
                        end
                    end
                    for _, f in ipairs(t:get_fields()) do
                        local n = f:get_name()
                        if word == "" or n:lower():find(word, 1, true) then out[#out + 1] = "f " .. n end
                    end
                    t = t:get_parent_type()
                    if t and t:get_full_name():find("^System%.") then break end
                end
                log.info("tfind " .. tn .. " singleton=" .. tostring(single ~= nil) .. ": " .. table.concat(out, "; "))
            end
        end
    elseif c.cmd == "guifields" then
        -- guifields <GameObject name>: fields of its behaviour components with values.
        pcall(function()
            local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
                sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
            local go = scene:call("findGameObject(System.String)", c.a1)
            local comps = go:call("get_Components")
            for i = 0, comps:call("get_Count") - 1 do
                local comp = comps:call("get_Item", i)
                local td = comp:get_type_definition()
                local tn = td:get_full_name()
                if not tn:find("^via%.") then
                    local parts = {}
                    while td and not td:get_full_name():find("^via%.") do
                        for _, f in ipairs(td:get_fields()) do
                            if not f:is_static() then
                                local ok, v = pcall(f.get_data, f, comp)
                                local sv = tostring(ok and v)
                                if type(v) == "userdata" then sv = "obj" end
                                parts[#parts + 1] = f:get_name() .. "=" .. sv
                            end
                        end
                        td = td:get_parent_type()
                    end
                    log.info("guifields " .. c.a1 .. " " .. tn .. ": " .. table.concat(parts, "; "))
                end
            end
        end)
    elseif c.cmd == "mouse" then
        -- mouse <dx> <dy>: relative mouse movement in 20 steps over 20 frames
        local dx, dy = tonumber(c.a1) or 0, c.a2 or 0
        local k = 0
        current = { until_t = t + 2, cond = function()
            k = k + 1
            if k <= 20 then n.mouse_move(math.floor(dx / 20), math.floor(dy / 20)) end
            return k > 20
        end }
    elseif c.cmd == "find" then
        -- find <word>: members of the player context and of the player's
        -- components whose name contains the word (case ignored), with values.
        local word = (c.a1 or ""):lower()
        local out = {}
        local function scan(obj, label)
            if obj == nil then return end
            local td = obj:get_type_definition()
            local tn = td:get_full_name()
            while td do
                for _, m in ipairs(td:get_methods()) do
                    local n = m:get_name()
                    if n:lower():find(word, 1, true) then
                        local v = ""
                        if m:get_num_params() == 0 and (n:sub(1, 4) == "get_" or n:sub(1, 2) == "is") then
                            local ok, r = pcall(m.call, m, obj)
                            v = "=" .. tostring(ok and r)
                        end
                        out[#out + 1] = label .. " " .. tn .. "." .. n .. v
                    end
                end
                for _, f in ipairs(td:get_fields()) do
                    local n = f:get_name()
                    if not f:is_static() and n:lower():find(word, 1, true) then
                        local ok, r = pcall(f.get_data, f, obj)
                        out[#out + 1] = label .. " " .. tn .. "." .. n .. "=" .. tostring(ok and r)
                    end
                end
                td = td:get_parent_type()
            end
        end
        pcall(function()
            local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
            local ctx = cm:call("getPlayerContextRef()")
            scan(ctx, "ctx")
            local go = ctx:call("get_BodyGameObject")
            if go then
                local comps = go:call("get_Components")
                if comps then
                    for i = 0, comps:call("get_Count") - 1 do
                        scan(comps:call("get_Item", i), "comp")
                    end
                end
            end
        end)
        log.info("find " .. word .. ": " .. #out .. " hits")
        for _, l in ipairs(out) do log.info("  " .. l) end
    elseif c.cmd == "nearest" then
        require("re4access.orientation").debug_nearest(10)
    elseif c.cmd == "radar" then
        local ok, radar = pcall(require, "re4access.radar")
        if ok then radar.trigger() end
    elseif c.cmd == "state" then
        local mr = require("re4access.menu_reader")
        log.info("remote state: menu_active=" .. tostring(mr.menu_active()) .. " drawing_ui=" ..
            tostring(reframework:is_drawing_ui()) .. " F4down=" .. tostring(reframework:is_key_down(0x73)))
    else
        log.warn("remote: unknown command " .. tostring(c.cmd) .. " " .. tostring(c.a1))
    end
end

return M
