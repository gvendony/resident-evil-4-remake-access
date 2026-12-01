-- Debug: records a fight for building the aim assist. While on (remote
-- "fightrec on/off"), every 0.2 s writes to reframework/data/re4access_fight.txt:
-- player position, camera direction, aiming state, and each live enemy's
-- position, hit points and head joint position. Joint names are logged once.
local clock = require("re4access.clock")
local M = {}

RE4ACCESS_FIGHT_OUT = RE4ACCESS_FIGHT_OUT or {}
local out = RE4ACCESS_FIGHT_OUT
local next_t = 0
local joints_logged = {}

local function v3(v) return v and string.format("(%.2f,%.2f,%.2f)", v.x, v.y, v.z) or "nil" end

local HEAD_NAMES = { "Head", "head", "J_Head", "j_head", "Head_01", "head_01" }

local function head_of(ctx)
    local go = ctx:call("get_BodyGameObject")
    if go == nil then return nil, nil end
    local tr = go:call("get_Transform")
    local key = tostring(go:call("get_Name"))
    if not joints_logged[key] then
        joints_logged[key] = true
        local names = {}
        pcall(function()
            for _, j in ipairs(tr:call("get_Joints"):get_elements()) do
                local n = j:call("get_Name")
                if n and (n:lower():find("head") or n:lower():find("neck") or n:lower():find("spine")) then names[#names + 1] = n end
            end
        end)
        out[#out + 1] = "joints " .. key .. ": " .. table.concat(names, ",")
    end
    for _, n in ipairs(HEAD_NAMES) do
        local ok, j = pcall(tr.call, tr, "getJointByName", n)
        if ok and j then
            local okp, p = pcall(j.call, j, "get_Position")
            if okp and p then return p, n end
        end
    end
    return nil, nil
end

function M.on_frame()
    if not RE4ACCESS_FIGHTREC then return end
    local t = clock.now()
    if t < next_t then return end
    next_t = t + 0.2
    local ok, err = pcall(function()
        local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
        local pc = cm:call("getPlayerContextRef()")
        local pp = pc:call("get_Position")
        local cam = sdk.get_primary_camera():call("get_GameObject"):call("get_Transform")
        local hold = nil
        pcall(function() hold = pc:call("get_IsHoldingWeapon") end)
        local line = { string.format("%.2f P%s camPos%s camZ%s hold=%s ctrl=%s shift=%s", t, v3(pp),
            v3(cam:call("get_Position")), v3(cam:call("get_AxisZ")), tostring(hold),
            tostring(reframework:is_key_down(0xA3)), tostring(reframework:is_key_down(0xA1))) }
        local list = cm:call("get_EnemyContextList")
        for i = 0, list:call("get_Count") - 1 do
            local e = list:call("get_Item", i)
            local ep = e:call("get_Position")
            local dx, dz = ep.x - pp.x, ep.z - pp.z
            if math.sqrt(dx * dx + dz * dz) < 25 then
                local hp = nil
                pcall(function() hp = e:call("get_HitPoint"):call("get_CurrentHitPoint") end)
                local hpos, hn = head_of(e)
                line[#line + 1] = string.format("E%d%s hp=%s head(%s)%s", i, v3(ep), tostring(hp), tostring(hn), v3(hpos))
            end
        end
        out[#out + 1] = table.concat(line, " | ")
    end)
    if not ok then out[#out + 1] = "error " .. tostring(err) end
    if #out % 10 == 0 then fs.write("re4access_fight.txt", table.concat(out, "\n") .. "\n") end
end

return M
