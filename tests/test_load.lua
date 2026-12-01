-- Every feature module loads in a bare environment, defines no stray
-- globals, and survives a few frames without errors.
local mock = require("mock")
local S = {}

local function module_names()
    local list = require("re4access.features")
    local names = {}
    for _, n in ipairs(list) do names[#names + 1] = n end
    return names
end

function S.all_modules_load_without_stray_globals(t)
    local stray = {}
    setmetatable(_G, { __newindex = function(g, k, v)
        if not (type(k) == "string" and k:find("^RE4ACCESS_")) then stray[#stray + 1] = tostring(k) end
        rawset(g, k, v)
    end })
    local errors = {}
    for _, name in ipairs(module_names()) do
        local ok, err = pcall(require, name)
        if not ok then errors[#errors + 1] = name .. ": " .. tostring(err) end
    end
    setmetatable(_G, nil)
    t.eq(table.concat(errors, "; "), "", "load errors")
    t.eq(table.concat(stray, ", "), "", "stray globals")
end

function S.frames_run_without_errors(t)
    local errors = {}
    local mods = {}
    for _, name in ipairs(module_names()) do
        local ok, m = pcall(require, name)
        if ok and type(m) == "table" then mods[#mods + 1] = { name = name, m = m } end
    end
    for frame = 1, 5 do
        mock.time = frame * 0.1
        for _, e in ipairs(mods) do
            if e.m.on_frame then
                local ok, err = pcall(e.m.on_frame)
                if not ok then errors[#errors + 1] = e.name .. ": " .. tostring(err) end
            end
        end
    end
    t.eq(table.concat(errors, "; "), "", "on_frame errors")
end

function S.main_script_loads(t)
    local f = assert(loadfile(mock.root .. "/src/lua/re4access_main.lua"))
    local ok, err = pcall(f)
    t.ok(ok, "main: " .. tostring(err))
end

-- os.clock() is the process's CPU time, which in the game runs several times
-- faster than real time (all threads count): timeouts measured with it were
-- far too short (the interaction guide's 6 s window, 2026-11-30). Only
-- clock.lua may use it, as a fallback.
function S.no_os_clock_outside_clock_module(t)
    local bad = {}
    local dir = (mock.root .. "/src/lua/re4access/"):gsub("/", "\\")
    local p = io.popen('dir /b "' .. dir .. '*.lua"')
    for name in p:lines() do
        if name ~= "clock.lua" then
            local f = io.open(mock.root .. "/src/lua/re4access/" .. name, "r")
            local n = 0
            for line in f:lines() do
                n = n + 1
                local code = line:gsub("%-%-.*$", "")
                if code:find("os%.clock%(") then bad[#bad + 1] = name .. ":" .. n end
            end
            f:close()
        end
    end
    p:close()
    t.eq(table.concat(bad, ", "), "", "os.clock uses")
end

return S
