-- Research probe, passive: how does the game read the keyboard, and does it keep
-- reading it while its window is in the background? It only counts calls of
-- via.hid.KeyboardDevice isDown / isTrigger / isRelease and notes whether the game
-- window had focus. It changes no return value and sends no input.
-- Result: reframework/data/re4access_qa/input_probe.txt (one line per 2 seconds).
-- Loaded from local_features.lua only (local development).
local clock = require("re4access.clock")
local log = require("re4access.log")
local M = {}

RE4ACCESS_INPUT_PROBE = RE4ACCESS_INPUT_PROBE or { calls = {}, keys = {}, lines = {}, hooked = false }
local P = RE4ACCESS_INPUT_PROBE
local FILE = "re4access_qa/input_probe.txt"
local WINDOW = 2.0
local last_flush = 0

local function counter(name)
    return function(args)
        P.calls[name] = (P.calls[name] or 0) + 1
        local ok, k = pcall(sdk.to_int64, args[3])
        if ok and type(k) == "number" then P.keys[k] = (P.keys[k] or 0) + 1 end
    end
end

local function install()
    if P.hooked then return end
    P.hooked = true
    local td = sdk.find_type_definition("via.hid.KeyboardDevice")
    if td == nil then log.warn("input probe: via.hid.KeyboardDevice not found") return end
    for _, name in ipairs({ "isDown", "isTrigger", "isRelease" }) do
        local m = td:get_method(name)
        if m then
            local ok, err = pcall(sdk.hook, m, counter(name), function(r) return r end)
            if not ok then log.warn("input probe: hook " .. name .. " failed: " .. tostring(err)) end
        else
            log.warn("input probe: method " .. name .. " not found")
        end
    end
end

function M.on_frame()
    install()
    P.frames = (P.frames or 0) + 1
    local now = clock.now()
    if now - last_flush < WINDOW then return end
    local fg = re4access_speech and re4access_speech.is_foreground and re4access_speech.is_foreground()
    local keys = {}
    for k, n in pairs(P.keys) do keys[#keys + 1] = string.format("%d:%d", k, n) end
    table.sort(keys)
    P.lines[#P.lines + 1] = string.format("%s foreground=%s frames=%d isDown=%d isTrigger=%d isRelease=%d keys[%s]",
        os.date("%H:%M:%S"), tostring(fg), P.frames, P.calls.isDown or 0, P.calls.isTrigger or 0,
        P.calls.isRelease or 0, table.concat(keys, " "):sub(1, 300))
    if #P.lines > 60 then table.remove(P.lines, 1) end
    pcall(fs.write, FILE, table.concat(P.lines, "\n") .. "\n")
    P.calls, P.keys, P.frames, last_flush = {}, {}, 0, now
end

return M
