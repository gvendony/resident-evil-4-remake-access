-- Simple file log in reframework/data/re4access_log.txt, plus REFramework's log.
local M = {}
local path = "re4access_log.txt"
-- The previous game session's log is kept as re4access_log_previous.txt
-- (2026-12-01: a playtester restarted the game and lost the log of a problem).
if RE4ACCESS_LOG_BUFFER == nil and fs and fs.read then
    local ok, old = pcall(fs.read, path)
    if ok and type(old) == "string" and #old > 0 then pcall(fs.write, "re4access_log_previous.txt", old) end
end
-- Kept in a global so a hot reload of this module does not wipe the log.
RE4ACCESS_LOG_BUFFER = RE4ACCESS_LOG_BUFFER or {}
local buffer = RE4ACCESS_LOG_BUFFER
local max_lines = 4000

local function flush()
    fs.write(path, table.concat(buffer, "\n") .. "\n")
end

local function add(level, msg)
    buffer[#buffer + 1] = os.date("%H:%M:%S") .. " [" .. level .. "] " .. msg
    if #buffer > max_lines then table.remove(buffer, 1) end
    flush()
end

function M.info(msg) add("info", msg) end
function M.warn(msg) add("warn", msg); log.warn("[RE4Access] " .. msg) end
function M.error(msg) add("error", msg); log.error("[RE4Access] " .. msg) end

return M
