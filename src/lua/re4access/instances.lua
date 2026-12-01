-- Captures instances of game managers that are not managed singletons, by
-- hooking methods the game itself calls on them. Hooks cannot be removed, so
-- they are installed once per session; instances live in a global table that
-- survives hot reloads.
local log = require("re4access.log")
local M = {}

RE4ACCESS_INSTANCES = RE4ACCESS_INSTANCES or {}
RE4ACCESS_INSTANCE_HOOKS = RE4ACCESS_INSTANCE_HOOKS or {}

-- type name -> methods to hook (observed signatures)
local TARGETS = {
    ["chainsaw.ItemMessageManager"] = {
        "getItemNameMsgId(chainsaw.ItemID)", "getItemCaptionMsgId(chainsaw.ItemID)",
        "getItemPerksMessage(chainsaw.ItemID)",
    },
}

for type_name, methods in pairs(TARGETS) do
    local td = sdk.find_type_definition(type_name)
    for _, sig in ipairs(methods) do
        local key = type_name .. "::" .. sig
        local m = td and td:get_method(sig)
        if m and not RE4ACCESS_INSTANCE_HOOKS[key] then
            RE4ACCESS_INSTANCE_HOOKS[key] = true
            pcall(sdk.hook, m, function(args)
                if RE4ACCESS_INSTANCES[type_name] == nil then
                    local ok, obj = pcall(sdk.to_managed_object, args[2])
                    if ok and obj then
                        RE4ACCESS_INSTANCES[type_name] = obj
                        log.info("captured " .. type_name)
                    end
                end
            end, function(r) return r end)
        end
    end
end

function M.get(type_name)
    return sdk.get_managed_singleton(type_name) or RE4ACCESS_INSTANCES[type_name]
end

return M
