-- Debug: field values of game objects, written to reframework/data/re4access_objects.txt.
local T = require("re4access.gui_text")
local M = {}
RE4ACCESS_OBJECTS_OUT = RE4ACCESS_OBJECTS_OUT or {}  -- survives hot reload
local out = RE4ACCESS_OBJECTS_OUT

local function value_str(v)
    if v == nil then return "nil" end
    if type(v) ~= "userdata" then return tostring(v) end
    local tn = T.type_name(v)
    local n = T.safe(v, "get_Name")
    if n ~= nil then return tn .. " '" .. tostring(n) .. "'" end
    local s = T.safe(v, "ToString()")
    return tn .. (s and (" " .. tostring(s)) or "")
end

local function fields_of(td)
    local all = {}
    while td ~= nil do
        for _, f in ipairs(td:get_fields()) do
            if not f:is_static() then all[#all + 1] = f end
        end
        td = td:get_parent_type()
        if td and td:get_full_name():find("^System%.") then break end
    end
    return all
end

local function dump(obj, indent, depth, seen)
    if obj == nil or depth < 0 then return end
    local ok, td = pcall(obj.get_type_definition, obj)
    if not ok or td == nil then return end
    for _, f in ipairs(fields_of(td)) do
        local ok2, v = pcall(f.get_data, f, obj)
        out[#out + 1] = indent .. f:get_name() .. " = " .. (ok2 and value_str(v) or "<error>")
        if ok2 and type(v) == "userdata" and depth > 0 and not seen[v] then
            local tn = T.type_name(v)
            if tn:find("^chainsaw%.") or tn:find("List`1") or tn:find("%[%]$") then
                seen[v] = true
                -- Collections: dump their elements.
                local ok3, elems = pcall(function() return v:get_elements() end)
                if ok3 and type(elems) == "table" then
                    for i, e in ipairs(elems) do
                        if i > 40 then break end
                        out[#out + 1] = indent .. "  [" .. (i - 1) .. "] " .. value_str(e)
                        if type(e) == "userdata" then dump(e, indent .. "    ", depth - 1, seen) end
                    end
                else
                    dump(v, indent .. "  ", depth - 1, seen)
                end
            end
        end
    end
end

local last = {}  -- title -> text of the previous dump

-- Appends a dump of obj, unless it is identical to the previous dump with this title.
function M.dump(title, obj, depth)
    local start = #out
    local ok, err = pcall(dump, obj, "  ", depth or 2, {})
    if not ok then out[#out + 1] = "  dump error: " .. tostring(err) end
    local body = table.concat(out, "\n", start + 1)
    if last[title] == body then
        for i = #out, start + 1, -1 do out[i] = nil end
        return
    end
    last[title] = body
    table.insert(out, start + 1, os.date("%H:%M:%S") .. " == " .. title .. " (" .. T.type_name(obj) .. ")")
    if #out > 30000 then for _ = 1, #out - 30000 do table.remove(out, 1) end end
    fs.write("re4access_objects.txt", table.concat(out, "\n") .. "\n")
end

return M
