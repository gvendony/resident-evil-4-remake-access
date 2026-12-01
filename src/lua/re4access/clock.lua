-- Wall-clock seconds. os.clock() is process CPU time, which runs faster than
-- real time in a multi-threaded game; the engine's uptime is used instead.
local M = {}

local app = sdk.get_native_singleton("via.Application")
local app_td = sdk.find_type_definition("via.Application")
local method = nil
for _, name in ipairs({ "get_UpTimeSecond", "get_UpTimeMilliSecond" }) do
    if app_td and app_td:get_method(name) then method = name break end
end

function M.now()
    if app and method then
        local ok, v = pcall(sdk.call_native_func, app, app_td, method)
        if ok and type(v) == "number" then
            if method == "get_UpTimeMilliSecond" then return v / 1000 end
            return v
        end
    end
    return os.clock()
end

return M
