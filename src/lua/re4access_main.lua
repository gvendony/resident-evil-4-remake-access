-- RE4 Access entry point. REFramework runs every .lua file in autorun/,
-- so the modules live in autorun/re4access/ and are loaded from here.
--
-- Hot reload: REFramework callbacks are registered once, here, and forward to
-- the current module tables. When reframework/data/re4access_reload.txt
-- changes (scripts/deploy.ps1 writes it), all re4access.* modules are loaded
-- again without restarting the game.
local RELOAD_FILE = "re4access_reload.txt"
local RELOAD_CHECK_FRAMES = 30

local log, speech, config
local features = {}  -- loaded feature modules with on_frame / on_gui_element

-- Modules let go of the keys and game state they hold before they are replaced.
local function unload_modules()
    for _, mod in ipairs(features) do
        if mod.on_unload then pcall(mod.on_unload) end
    end
end

local function load_modules()
    unload_modules()
    for name in pairs(package.loaded) do
        if name:find("^re4access%.") then package.loaded[name] = nil end
    end
    log = require("re4access.log")
    speech = require("re4access.speech")
    config = require("re4access.config")

    local list = require("re4access.features")
    local loaded = {}
    for _, name in ipairs(list) do
        local ok, mod = pcall(require, name)
        if ok then
            if type(mod) == "table" then
                mod.__name = name
                loaded[#loaded + 1] = mod
            end
        else
            log.error("loading " .. name .. " failed: " .. tostring(mod))
            speech.say("Error loading " .. name:gsub("^re4access%.", ""), false)
        end
    end
    features = loaded
end

local ok, err = pcall(load_modules)
if not ok then
    -- Without the log module there is nowhere else to report this.
    print("[RE4Access] startup failed: " .. tostring(err))
end
if log then log.info("RE4 Access starting, game " .. tostring(reframework:get_game_name())) end

local function read_stamp()
    local ok2, s = pcall(fs.read, RELOAD_FILE)
    if ok2 then return s end
    return nil
end

local stamp = read_stamp()
local frame = 0
local announced = false
local reported = {}

local function report_once(mod, what, e)
    local key = tostring(mod.__name) .. what
    if not reported[key] then
        reported[key] = true
        log.error(tostring(mod.__name) .. " " .. what .. ": " .. tostring(e))
    end
end

re.on_pre_gui_draw_element(function(element, context)
    for _, mod in ipairs(features) do
        if mod.on_gui_element then
            local ok2, e = pcall(mod.on_gui_element, element, context)
            if not ok2 then report_once(mod, "on_gui_element", e) end
        end
    end
    return true
end)

if re.on_script_reset then re.on_script_reset(unload_modules) end

re.on_frame(function()
    frame = frame + 1

    if not announced and speech ~= nil and speech.ready() then
        announced = true
        log.info("speech ready: " .. speech.status())
        speech.say("RE4 Access loaded", true)
        if config.get("debug_probe") then
            speech.say("Menu probe active", false)
        end
    end

    if frame % RELOAD_CHECK_FRAMES == 0 then
        local now = read_stamp()
        if now ~= nil and now ~= stamp then
            stamp = now
            local ok2, e = pcall(load_modules)
            reported = {}
            if ok2 and log then
                log.info("scripts reloaded")
                speech.say("Scripts reloaded", true)
            else
                print("[RE4Access] reload failed: " .. tostring(e))
            end
        end
    end

    for _, mod in ipairs(features) do
        if mod.on_frame then
            local ok2, e = pcall(mod.on_frame)
            if not ok2 then report_once(mod, "on_frame", e) end
        end
    end
end)
