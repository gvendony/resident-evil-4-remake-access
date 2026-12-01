-- Status key (config status_key, default H): health, then the equipped weapon's ammo,
-- read from the ammo HUD Gui_ui2030 (chainsaw.RemainingBulletGuiBehavior):
-- c_ammo/c_ammo_color/m_num0 = loaded, m_num1 = spare (observed 2026-11-29).
-- The HUD is found in the scene even when it is not drawn.
local clock = require("re4access.clock")  -- real time (os.clock is CPU time in the game)
local speech = require("re4access.speech")
local config = require("re4access.config")
local log = require("re4access.log")
local T = require("re4access.gui_text")
local M = {}

local KEYS = { H = 0x48, J = 0x4A, K = 0x4B, L = 0x4C }
local was_down = false

local function find(node, name, depth)
    depth = depth or 0
    if node == nil or depth > 30 then return nil end
    if T.safe(node, "get_Name") == name then return node end
    local child = T.safe(node, "get_Child")
    while child ~= nil do
        local r = find(child, name, depth + 1)
        if r then return r end
        child = T.safe(child, "get_Next")
    end
    return nil
end

local function ammo()
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local go = scene:call("findGameObject(System.String)", "Gui_ui2030")
    if go == nil then return nil end
    local gui = go:call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
    local view = gui and gui:call("get_View")
    local color = find(view, "c_ammo_color")
    if color == nil then return nil end
    local loaded = find(color, "m_num0")
    local spare = find(color, "m_num1")
    local l = loaded and T.text_of(loaded)
    local s = spare and T.text_of(spare)
    if l == nil then return nil end
    -- After loading, until the HUD is first filled, it holds its layout
    -- placeholder "99 / 99" (observed after a continue).
    if l == "99" and s == "99" then return "Ammo not known yet; ready the weapon with Right Ctrl once" end
    return string.format("%s loaded, %s spare", l, s or "0")
end

-- Player health from the player context's HitPoint (the same object enemies
-- use: get_CurrentHitPoint). The maximum's getter name is not confirmed yet,
-- so several names are tried (selftest logs the real ones: "discover:").
local MAX_GETTERS = { "get_DefaultHitPoint", "get_CurrentMaximumHitPoint", "get_MaximumHitPoint", "get_MaxHitPoint" }

function M.health()
    local hp = sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_HitPoint")
    local cur = hp:call("get_CurrentHitPoint")
    if type(cur) ~= "number" then return nil end
    local max = nil
    for _, g in ipairs(MAX_GETTERS) do
        local ok, v = pcall(hp.call, hp, g)
        if ok and type(v) == "number" and v > 0 then max = v break end
    end
    if max then
        local pct = math.floor(cur / max * 100 + 0.5)
        local word = pct <= 25 and ", danger" or (pct <= 50 and ", caution" or "")
        return string.format("Health %d percent%s", pct, word), cur, max
    end
    return string.format("Health %d", cur), cur, nil
end

local function status_line()
    local parts = {}
    local okh, h = pcall(M.health)
    if okh and h then parts[#parts + 1] = h end
    local okw, w = pcall(function() return require("re4access.weapons").current() end)
    local oka, a = pcall(ammo)
    if not oka then log.warn("status: " .. tostring(a)) end
    if okw and w then
        -- The HUD's spare count when it is known; otherwise the weapon's own count.
        if oka and a and not a:find("not known", 1, true) then
            parts[#parts + 1] = w.name .. ": " .. a
        else
            parts[#parts + 1] = require("re4access.weapons").describe(w)
        end
    else
        parts[#parts + 1] = (oka and a) or "No weapon"
    end
    return table.concat(parts, ". ")
end
M.status_line = status_line

-- Health warnings (config health_warnings, default on): said once when
-- health falls to half and to a quarter, and when it is back above half.
local next_watch, band = 0, nil

local function watch_health()
    if config.get("health_warnings") == false then return end
    local now = clock.now()
    if now < next_watch then return end
    next_watch = now + 0.5
    local ok, _, cur, max = pcall(M.health)
    if not ok or cur == nil or max == nil then return end
    local pct = cur / max * 100
    local b = pct <= 25 and 2 or (pct <= 50 and 1 or 0)
    if band ~= nil and b ~= band then
        if b == 2 then speech.say("Health danger, " .. math.floor(pct + 0.5) .. " percent. Heal", true)
        elseif b == 1 and band == 0 then speech.say("Health half", false)
        elseif b == 0 then speech.say("Health good", false) end
    end
    band = b
end

function M.on_frame()
    pcall(watch_health)
    local vk = KEYS[config.get("status_key") or "H"]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down then
        local n = re4access_speech
        if n and n.is_foreground and n.is_foreground() then
            speech.say(status_line(), true)
        end
    end
    was_down = down
end

return M
