-- Test runner: lua tests/run.lua [repository root] [name filter]
-- Runs every tests/test_*.lua. A test file returns a table of
-- name -> function(t); t offers eq, ok, contains, no_error. Each test starts
-- from a fresh mock environment (mock.reset). Exit code 1 on any failure.
local root = arg[1] or "."
local filter = arg[2]
package.path = root .. "/src/lua/?.lua;" .. root .. "/tests/?.lua;" .. package.path

local mock = require("mock")
mock.root = root
mock.install()

local function list_tests()
    local files = {}
    local p = io.popen('dir /b "' .. root:gsub("/", "\\") .. '\\tests\\test_*.lua" 2>nul')
    if p then
        for line in p:lines() do files[#files + 1] = line:gsub("%.lua$", "") end
        p:close()
    end
    table.sort(files)
    return files
end

local T = {}
T.__index = T
local function fail(msg, level) error({ msg = msg }, (level or 1) + 1) end

function T.eq(a, b, what)
    if a ~= b then fail(string.format("%s: expected %s, got %s", what or "value", tostring(b), tostring(a)), 2) end
end
function T.ok(v, what)
    if not v then fail((what or "condition") .. " is false", 2) end
end
function T.contains(s, part, what)
    if type(s) ~= "string" or not s:find(part, 1, true) then
        fail(string.format("%s: %q does not contain %q", what or "text", tostring(s), part), 2)
    end
end
function T.not_contains(s, part, what)
    if type(s) == "string" and s:find(part, 1, true) then
        fail(string.format("%s: %q contains %q", what or "text", s, part), 2)
    end
end
function T.near(a, b, tol, what)
    if type(a) ~= "number" or math.abs(a - b) > (tol or 1e-6) then
        fail(string.format("%s: expected %s +- %s, got %s", what or "number", tostring(b), tostring(tol), tostring(a)), 2)
    end
end

local passed, failed = 0, {}
for _, file in ipairs(list_tests()) do
    local okf, suite = pcall(require, file)
    if not okf then
        failed[#failed + 1] = file .. ": cannot load: " .. tostring(suite)
    else
        local names = {}
        for name in pairs(suite) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local full = file .. "." .. name
            if filter == nil or full:find(filter, 1, true) then
                mock.reset()
                local ok, err = xpcall(suite[name], function(e)
                    if type(e) == "table" and e.msg then return e.msg end
                    return debug.traceback(tostring(e), 2)
                end, setmetatable({}, T))
                if ok then
                    passed = passed + 1
                else
                    failed[#failed + 1] = full .. ": " .. tostring(err)
                end
            end
        end
    end
end

for _, f in ipairs(failed) do print("FAIL " .. f) end
print(string.format("%d passed, %d failed", passed, #failed))
os.exit(#failed == 0 and 0 or 1)
