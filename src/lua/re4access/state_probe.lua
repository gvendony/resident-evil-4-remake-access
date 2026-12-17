-- Debug only (config debug_probe): finds out what the game calls traps and how an
-- enemy's state (stunned, on the ground, unaware) can be read. Results go to the log.
--   "trapprobe:" scene objects whose name or component type suggests a trap
--   "enemystate:" the nearest living enemy's context type, its components, and every
--                 simple getter (no arguments, bool/number/enum result) whose name
--                 suggests state; later a line whenever one of those values changes.
-- Asked for 2026-12-02: sounds for traps, stunned and downed enemies.
local log = require("re4access.log")
local config = require("re4access.config")
local clock = require("re4access.clock")
local M = {}

local TRAP_WORDS = { "trap", "bear", "snare", "spike", "wire", "mine", "bomb", "fall", "barbed" }
local STATE_WORDS = { "down", "stun", "flinch", "dying", "stagger", "notice", "alert", "find",
                      "aware", "ground", "knock", "fall", "dead", "state", "mode", "action",
                      "ai", "kick", "damage", "combat", "holding", "grab", "stand", "sleep", "phase" }

local function has_word(s, words)
    s = s:lower()
    for _, w in ipairs(words) do
        if s:find(w, 1, true) then return true end
    end
    return false
end

local done_traps = false
local GUESSES = { "GmBearTrap", "GmTrap", "GmTrapBear", "GmSnare", "GmWireTrap", "GmBarbedWire",
    "GmSpikeTrap", "GmFootTrap", "GmTrapFoot", "GmTrapBase", "GmBearTrapBase", "GmFall", "GmMine",
    "GmCableTrap", "GmTripWire", "GmArrowTrap", "GmFireTrap", "GmBombTrap", "GmTrapBomb" }

-- Names the type database knows: sdk's own list first, then guessed chainsaw.Gm* names.
local function type_scan()
    local keys = {}
    for k in pairs(sdk) do keys[#keys + 1] = k end
    table.sort(keys)
    log.info("trapprobe: sdk functions: " .. table.concat(keys, ", "))
    local found = {}
    for _, g in ipairs(GUESSES) do
        if sdk.find_type_definition("chainsaw." .. g) then found[#found + 1] = "chainsaw." .. g end
    end
    log.info("trapprobe: guessed types present: " .. table.concat(found, ", "))
    -- Every type in the database, when sdk offers a way to list them.
    local n = sdk.get_tdb_num_types and sdk.get_tdb_num_types() or nil
    if n and sdk.get_tdb_type then
        local hits = {}
        for i = 0, n - 1 do
            local ok, td = pcall(sdk.get_tdb_type, i)
            if ok and td then
                local ok2, name = pcall(td.get_full_name, td)
                if ok2 and name and has_word(name, TRAP_WORDS) and #hits < 150 then hits[#hits + 1] = name end
            end
        end
        log.info("trapprobe: tdb types (" .. n .. ") with trap words: " .. table.concat(hits, ", "))
    end
end

local function trap_scan()
    done_traps = true
    pcall(type_scan)
    local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
        sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
    local tr = scene:call("get_FirstTransform")
    local seen, count, hits = 0, 0, 0
    local types = {}
    while tr ~= nil and seen < 60000 do
        seen = seen + 1
        local ok = pcall(function()
            local go = tr:call("get_GameObject")
            local name = go:call("get_Name") or ""
            local match = has_word(name, TRAP_WORDS)
            local comps = {}
            if not match then
                local cs = go:call("get_Components")
                if cs then
                    for _, c in ipairs(cs:get_elements()) do
                        local t = c:get_type_definition():get_full_name()
                        if has_word(t, TRAP_WORDS) then match = true end
                        comps[#comps + 1] = t
                    end
                end
            end
            if match then
                hits = hits + 1
                local p = tr:call("get_Position")
                local cs = go:call("get_Components")
                local names = {}
                if cs then
                    for _, c in ipairs(cs:get_elements()) do names[#names + 1] = c:get_type_definition():get_full_name() end
                end
                if hits <= 40 then
                    log.info(string.format("trapprobe: %s at (%.1f, %.1f, %.1f): %s", name, p.x, p.y, p.z, table.concat(names, ", ")))
                end
                for _, n in ipairs(names) do types[n] = (types[n] or 0) + 1 end
            end
            count = count + 1
        end)
        local okn, nxt = pcall(tr.call, tr, "get_Next")
        tr = okn and nxt or nil
    end
    local list = {}
    for n, c in pairs(types) do list[#list + 1] = n .. " x" .. c end
    table.sort(list)
    log.info(string.format("trapprobe: scanned %d objects, %d matches; types: %s", seen, hits, table.concat(list, "; ")))
end

-- Enemy state ------------------------------------------------------------------
local state = { ctx = nil, getters = nil, last = {}, next_t = 0 }

local function collect_getters(ctx)
    local getters, seen = {}, {}
    local td = ctx:get_type_definition()
    log.info("enemystate: context type " .. td:get_full_name())
    local t = td
    while t ~= nil do
        for _, m in ipairs(t:get_methods()) do
            local name = m:get_name()
            local okp, ps = pcall(m.get_param_types, m)
            local no_args = okp and (ps == nil or #ps == 0)
            if no_args and not seen[name] and (name:find("^get_") or name:find("^is")) and has_word(name, STATE_WORDS) then
                seen[name] = true
                getters[#getters + 1] = name
            end
        end
        t = t:get_parent_type()
        if t and t:get_full_name() == "System.Object" then break end
    end
    table.sort(getters)
    log.info("enemystate: getters " .. table.concat(getters, ", "))
    -- The body's components, as another place a state may live.
    pcall(function()
        local go = ctx:call("get_BodyGameObject")
        local names = {}
        for _, c in ipairs(go:call("get_Components"):get_elements()) do
            names[#names + 1] = c:get_type_definition():get_full_name()
        end
        log.info("enemystate: body " .. go:call("get_Name") .. " components " .. table.concat(names, ", "))
    end)
    return getters
end

local function nearest_enemy()
    local E = require("re4access.enemies")
    local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
    local ctx = cm and cm:call("getPlayerContextRef()")
    if ctx == nil then return nil end
    local pl = ctx:call("get_Position")
    local best, bd
    for _, e in ipairs(E.live()) do
        local dx, dz = e.pos.x - pl.x, e.pos.z - pl.z
        local d = dx * dx + dz * dz
        if bd == nil or d < bd then best, bd = e, d end
    end
    return best, bd and math.sqrt(bd)
end

local function enemy_step()
    local e, d = nearest_enemy()
    if e == nil or d > 20 then return end
    if state.ctx ~= e.ctx then
        state.ctx, state.last = e.ctx, {}
        state.getters = collect_getters(e.ctx)
    end
    local changed = {}
    for _, g in ipairs(state.getters or {}) do
        local ok, v = pcall(function() return e.ctx:call(g) end)
        local s = ok and tostring(v) or "err"
        if type(v) == "userdata" then s = "obj" end
        if state.last[g] ~= s then
            if state.last[g] ~= nil then changed[#changed + 1] = g .. " " .. state.last[g] .. "->" .. s end
            state.last[g] = s
        end
    end
    if #changed > 0 then
        log.info(string.format("enemystate: %.1f m: %s", d, table.concat(changed, "; ")))
    end
end

local start = nil
function M.on_frame()
    if not config.get("debug_probe") then return end
    local t = clock.now()
    start = start or t
    if not done_traps and t - start > 8 then
        local ok, err = pcall(trap_scan)
        if not ok then log.warn("trapprobe: " .. tostring(err)) end
    end
    if t >= state.next_t then
        state.next_t = t + 0.4
        local ok, err = pcall(enemy_step)
        if not ok then
            state.next_t = t + 5
            log.warn("enemystate: " .. tostring(err))
        end
    end
end

return M
