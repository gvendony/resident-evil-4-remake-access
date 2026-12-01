-- Debug: once the key binding manager is known, logs the keys of the main
-- commands (skip cutscene, inventory, camera...).
local log = require("re4access.log")
local K = require("re4access.keybinds")
local M = {}
local done = false

local COMMANDS = {
    "EventSkip", "Decide", "Cancel", "OpenMenu", "OpenItem", "OpenMap", "Interact", "Action",
    "Run", "Crouch", "QuickTurn", "Reload", "Shot", "Hold", "CameraLeft", "CameraRight",
    "CameraUp", "CameraDown", "MoveForward", "MoveBack", "MoveLeft", "MoveRight", "Instructions",
}

function M.on_frame()
    if done or not K.ready() then return end
    done = true
    local parts = {}
    for _, c in ipairs(COMMANDS) do
        parts[#parts + 1] = c .. "=" .. tostring(K.keys_for(K.command_for(c)))
    end
    log.info("key bindings: " .. table.concat(parts, ", "))
    -- Every command id, to find what is bound to commands with no name above.
    local all = {}
    for id = 0, 200 do
        local k = K.keys_for(id)
        local n = K.command_name(id)
        if k or n then all[#all + 1] = id .. " " .. tostring(n) .. "=" .. tostring(k) end
    end
    log.info("all bindings: " .. table.concat(all, ", "))
end

return M
