-- Interaction guide (config interact_key, default U): finds the nearest
-- thing to interact with (door, lock, curtain, item, merchant ...) and gets
-- the player to the spot where the game's prompt ("F or Enter") appears.
-- U opens a list of them, nearest first (Up/Down move, Home/End, Enter goes
-- there, Escape/Backspace/U close; 2026-12-01: "10 more nearby" could not be
-- heard, and the ladder and the windmill lever were among them). Enter: walk
-- there (auto-walk), turn the camera to it, and step closer a little at a
-- time until the prompt shows; then "In position: press F".
-- Names: the item or map point at the spot, else the object's own (Japanese)
-- name through a word list (NAMES), else "Interaction point".
--
-- Source (observed 2026-11-30): every interactive object carries a
-- chainsaw.InteractHolder component; get_Triggers() lists its triggers and
-- get_Type() tells their kind: 1 = an area the player walks into (story
-- triggers, sounds), 2 = a button action, 4 = using a key item. Only 2 and 4
-- count here. The prompt is the visible m_icon text of Gui_FloatIcon.
-- Why: the prompt only appears from the right spot and facing; the lodge's
-- basement lock and curtain could not be found without looking.
local log = require("re4access.log")
local speech = require("re4access.speech")
local config = require("re4access.config")
local orientation = require("re4access.orientation")
local T = require("re4access.gui_text")
local clock = require("re4access.clock")   -- os.clock is CPU time, faster than real time in the game
local M = {}

local listkeys = require("re4access.listkeys")
local VK = { U = 0x55, Up = 0x26, Down = 0x28, Enter = 0x0D, Escape = 0x1B, Home = 0x24, End = 0x23, Back = 0x08 }
local RANGE, MAX_HEIGHT = 12, 4

-- Words in the game's object names (observed 2026-12-01 at the windmill
-- farm), most specific first.
local NAMES = {
    { "大風車動力装置", "Windmill drive" }, { "大風車レバー", "Windmill lever" }, { "風車", "Windmill" },
    { "はしご", "Ladder" }, { "梯子", "Ladder" }, { "ハシゴ", "Ladder" }, { "レバー", "Lever" },
    { "鉄柵扉", "Iron gate" }, { "扉", "Door" }, { "柵", "Fence" }, { "窓", "Window" },
    { "木箱", "Wooden crate" }, { "たる", "Barrel" }, { "樽", "Barrel" },
    { "イエローハーブ", "Yellow Herb" }, { "グリーンハーブ", "Green Herb" }, { "レッドハーブ", "Red Herb" },
    { "ショットガンの弾", "Shotgun Shells" }, { "ハンドガンの弾", "Handgun Ammo" }, { "弾", "Ammo" },
    { "青コイン", "Blue medallion request" }, { "ファイル", "Document" }, { "センサー爆弾", "Sensor mine" },
    { "タイプライター", "Typewriter" }, { "商人", "Merchant" }, { "宝", "Treasure" },
    { "引き出し", "Drawer" }, { "鍵", "Lock" }, { "カギ", "Lock" }, { "卵", "Egg" },
}

function M.name_of(object_name)
    if type(object_name) ~= "string" then return nil end
    for _, e in ipairs(NAMES) do
        if object_name:find(e[1], 1, true) then return e[2] end
    end
    return nil
end
local NEAR = 2.2             -- close enough to start facing
local CACHE_SECONDS = 2
local was_down = false
local cache, cache_t = nil, -100
local job = nil              -- { pt, phase, t, nudges, held }

local function player_pos()
    local ok, p = pcall(function()
        return sdk.get_managed_singleton("chainsaw.CharacterManager"):call("getPlayerContextRef()"):call("get_Position")
    end)
    if ok and p then return { x = p.x, y = p.y, z = p.z } end
    return nil
end

-- Names of the key items a "use an item" trigger accepts (observed
-- 2026-12-01, a village wayshrine holding the Antique Pipe:
-- TriggerContainer._Trigger (chainsaw.InteractTriggerUseItem)._ItemSuccess[]
-- .Item = 119256000, "Old Wayshrine Key"). "A or B", or nil.
function M.required_items(container)
    local ok, names = pcall(function()
        local tr = container:get_field("_Trigger")
        local arr = tr:get_field("_ItemSuccess")
        local out = {}
        for _, d in ipairs(arr:get_elements()) do
            local id = d:get_field("Item")
            if type(id) == "userdata" then id = id:get_field("value__") end
            local n = require("re4access.items").name(id)
            if n then out[#out + 1] = n end
        end
        return out
    end)
    if ok and names and #names > 0 then return table.concat(names, " or ") end
    return nil
end

-- { pos, key, kinds } of the scene's interactable holders.
local function holders()
    local now = clock.now()
    if cache and now - cache_t < CACHE_SECONDS then return cache end
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local found = scene:call("findComponents(System.Type)", sdk.typeof("chainsaw.InteractHolder"))
    local out = {}
    for i = 0, #found do
        local h = found[i]
        if h then
            pcall(function()
                local trs = h:call("get_Triggers")
                local act, needs_item, needs = false, false, nil
                for j = 0, (trs:call("get_Count") or 0) - 1 do
                    local tr = trs:call("get_Item", j)
                    local ty = tr:call("get_Type")
                    if ty == 2 then act = true end
                    if ty == 4 then
                        act, needs_item = true, true
                        needs = needs or M.required_items(tr)
                    end
                end
                if act then
                    local go = h:call("get_GameObject")
                    local p = go:call("get_Transform"):call("get_Position")
                    out[#out + 1] = { pos = { x = p.x, y = p.y, z = p.z }, key = tostring(go:call("get_Name")),
                        needs_item = needs_item, needs = needs }
                end
            end)
        end
    end
    cache, cache_t = out, now
    return out
end
M._holders = holders

-- What the nearest key-item lock within r metres of pos needs: (true, names
-- or nil) when there is one, else false. orientation.lua names items locked
-- in a shrine or chest with it.
function M.lock_near(pos, r)
    local ok, list = pcall(holders)
    if not ok then return false end
    local best, best_d = nil, nil
    for _, h in ipairs(list) do
        if h.needs_item then
            local d = (h.pos.x - pos.x) ^ 2 + (h.pos.z - pos.z) ^ 2
            if d <= r * r and math.abs(h.pos.y - pos.y) < 2 and (best_d == nil or d < best_d) then best, best_d = h, d end
        end
    end
    if best then return true, best.needs end
    return false
end

-- true when the game offers an action (button or key item) within r metres
-- of pos: autowalk.lua presses F at a door only then.
function M.action_near(pos, r)
    local ok, list = pcall(holders)
    if not ok then return true end   -- unknown: let the caller try
    for _, h in ipairs(list) do
        if (h.pos.x - pos.x) ^ 2 + (h.pos.z - pos.z) ^ 2 <= r * r and math.abs(h.pos.y - pos.y) < 2.5 then return true end
    end
    return false
end

local MECHANISMS = { ["Windmill drive"] = true, ["Windmill lever"] = true, Lever = true }

-- The nearest lever or drive within r metres of p, or nil: what opens a closed
-- gate that offers nothing itself (2026-12-19, the portcullis under the windmill).
function M.mechanism_near(p, r)
    local ok, list = pcall(holders)
    if not ok then return nil end
    local best = nil
    for _, h in ipairs(list) do
        local name = M.name_of(h.key)
        if name and MECHANISMS[name] then
            local d = math.sqrt((h.pos.x - p.x) ^ 2 + (h.pos.z - p.z) ^ 2)
            if d <= r and math.abs(h.pos.y - p.y) <= 8 and (best == nil or d < best.d) then
                best = { name = name, pos = h.pos, d = d }
            end
        end
    end
    return best
end

-- Pure: what an entry needs, as said after its distance.
function M.need_text(e)
    if e.needs then return ", needs " .. e.needs end
    if not e.needs_item then return "" end
    -- A portcullis asks for no item itself: a mechanism raises it.
    if e.name == "Iron gate" then return ", may need a lever or mechanism" end
    return ", needs a key item"
end

-- Interaction points within RANGE, nearest first. Holders at the same spot
-- (a crate and its generic "Before" trigger) are one entry.
function M.nearby(p)
    local list = {}
    for _, h in ipairs(holders()) do
        local dx, dz = h.pos.x - p.x, h.pos.z - p.z
        local d = math.sqrt(dx * dx + dz * dz)
        if d <= RANGE and math.abs(h.pos.y - p.y) <= MAX_HEIGHT then
            local name = orientation.name_near(h.pos, 2.5)
            if name == nil or name == "Door" or name == "Object" or name == "Gate" then name = M.name_of(h.key) or name end
            local e = { pos = h.pos, key = h.key, d = d, name = name, needs_item = h.needs_item, needs = h.needs }
            local dup = nil
            for _, o in ipairs(list) do
                if (o.pos.x - e.pos.x) ^ 2 + (o.pos.z - e.pos.z) ^ 2 < 0.25 and math.abs(o.pos.y - e.pos.y) < 0.5 then dup = o break end
            end
            if dup then
                if dup.name == nil then dup.name = e.name end
                dup.needs_item = dup.needs_item or e.needs_item
                dup.needs = dup.needs or e.needs
            else
                list[#list + 1] = e
            end
        end
    end
    for _, e in ipairs(list) do e.name = e.name or "Interaction point" end
    table.sort(list, function(a, b) return a.d < b.d end)
    return list
end

-- true while the game shows its interaction prompt.
function M.prompt_shown()
    local hints = package.loaded["re4access.hints"]
    local el = hints and hints.drawn("Gui_FloatIcon")
    if el == nil then return false end
    local view = T.safe(el, "get_View")
    local icon = view and T.find_visible(view, "m_icon")
    local s = icon and T.text_of(icon)
    return s ~= nil and s ~= ""
end

local function key(vk, down)
    local n = re4access_speech
    if n and n.key_event then n.key_event(vk, down) end
end

local function finish(msg)
    if job and job.held then key(0x57, false) end
    job = nil
    if msg then speech.say(msg, true) end
end

function M.on_unload() finish(nil) end

local function face(pt, p)
    local d, words = orientation.where(pt.pos)
    local camera = require("re4access.camera")
    local dx, dz = pt.pos.x - p.x, pt.pos.z - p.z
    -- Same bearing convention as orientation.relative: view yaw minus target yaw.
    local ok, a = pcall(function()
        local ax = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform"):call("get_AxisZ")
        local sgn = config.get("camera_axis_sign") or -1
        local vy = math.deg(math.atan(ax.x * sgn, ax.z * sgn))
        local r = vy - math.deg(math.atan(dx, dz))
        while r > 180 do r = r - 360 end
        while r < -180 do r = r + 360 end
        return r
    end)
    if ok and a then camera.turn_by(a) end
    return d, words
end

local function step_job()
    local p = player_pos()
    if p == nil then return finish(nil) end
    local pt = job.pt
    local d = math.sqrt((pt.pos.x - p.x) ^ 2 + (pt.pos.z - p.z) ^ 2)
    local now = clock.now()
    if M.prompt_shown() and job.phase ~= "walk" then
        log.info(string.format("interact: prompt at %.1f m from %s", d, pt.key))
        return finish("In position: press F for " .. pt.name)
    end
    if job.phase == "walk" then
        local aw = require("re4access.autowalk")
        if aw.active() then return end
        if d > NEAR + 1.5 then return finish("Could not get to " .. pt.name) end
        job.phase, job.t = "face", now
        face(pt, p)
    elseif job.phase == "face" then
        if now - job.t < 0.8 then return end
        if M.prompt_shown() then return end
        -- Step toward it a little, then face it again.
        if job.nudges >= 5 then return finish("No prompt here. Try walking around " .. pt.name) end
        job.nudges = job.nudges + 1
        job.phase, job.t, job.held = "nudge", now, true
        key(0x57, true)
    elseif job.phase == "nudge" then
        if now - job.t < (d > 1.2 and 0.35 or 0.15) then return end
        key(0x57, false)
        job.held = false
        job.phase, job.t = "face", now
        face(pt, p)
    end
end

-- The list (U).
local list, idx, open = nil, 1, false

local function entry_text(e, i)
    local d, words, dy = orientation.where(e.pos)
    local h = ""
    if dy and dy > 1.5 then h = ", above" elseif dy and dy < -1.5 then h = ", below" end
    return string.format("%s, %d meters, %s%s%s, %d of %d", e.name, math.floor((d or e.d) + 0.5),
        words or "", h, M.need_text(e), i, #list)
end

local function close(msg)
    open = false
    listkeys.stop("interact list")
    if msg then speech.say(msg, true) end
end

local function go(pt)
    local p = player_pos()
    if p == nil then return end
    job = { pt = pt, phase = "walk", t = clock.now(), nudges = 0 }
    local d = math.sqrt((pt.pos.x - p.x) ^ 2 + (pt.pos.z - p.z) ^ 2)
    if d <= NEAR then
        job.phase = "face"
        face(pt, p)
        speech.say("Turning to " .. pt.name, true)
    else
        local aw = require("re4access.autowalk")
        if not aw.start_to({ name = pt.name, pos = pt.pos, key = "interact:" .. pt.key }) then
            return finish("Auto walk is not available")
        end
        speech.say("Going to " .. pt.name, true)
    end
end

local function press()
    local p = player_pos()
    if p == nil then return end
    local ok, found = pcall(M.nearby, p)
    if not ok then
        log.warn("interact: " .. tostring(found))
        return speech.say("Interaction points cannot be read", true)
    end
    if #found == 0 then return speech.say("Nothing to interact with nearby", true) end
    list, idx, open = found, 1, true
    listkeys.start({ VK.Up, VK.Down, VK.Enter, VK.Escape, VK.Home, VK.End, VK.Back, VK.U }, "interact list")
    speech.say(string.format("Things to use, %d. Up and Down, Enter goes there, Backspace closes. %s",
        #list, entry_text(list[1], 1)), true)
    log.info("interact list: " .. #list .. " entries")
end

local function list_frame()
    was_down = reframework:is_key_down(VK.U)
    for _, vk in ipairs(listkeys.poll()) do
        if vk == VK.Down then idx = idx % #list + 1 speech.say(entry_text(list[idx], idx), true)
        elseif vk == VK.Up then idx = (idx - 2) % #list + 1 speech.say(entry_text(list[idx], idx), true)
        elseif vk == VK.Home then idx = 1 speech.say(entry_text(list[idx], idx), true)
        elseif vk == VK.End then idx = #list speech.say(entry_text(list[idx], idx), true)
        elseif vk == VK.Enter then
            local pt = list[idx]
            close(nil)
            go(pt)
            return
        elseif vk == VK.Escape or vk == VK.Back or vk == VK.U then
            return close("Closed")
        end
    end
end

function M.on_frame()
    local n = re4access_speech
    local fg = n and n.is_foreground and n.is_foreground()
    if job then
        if not fg then return finish(nil) end
        local ok, err = pcall(step_job)
        if not ok then
            log.warn("interact: " .. tostring(err))
            finish("Interaction guide failed")
        end
    end
    if open then
        if not fg then return close(nil) end
        local ok, err = pcall(list_frame)
        if not ok then log.warn("interact list: " .. tostring(err)) close(nil) end
        return
    end
    local k = config.get("interact_key")
    if k == nil then k = "U" end
    local vk = VK[k]
    if vk == nil then return end
    local down = reframework:is_key_down(vk)
    if down and not was_down and fg then press() end
    was_down = down
end

return M
