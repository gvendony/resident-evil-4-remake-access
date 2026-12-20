-- The road-blocking cart (GameObject "gm84_597_00_道ふさぎ荷車"): the game
-- lets Leon push it aside by holding F at one end while facing it. 2026-12-19:
-- auto-walk crouched against it and gave up, and the way to the lake looked
-- shut. The grab point is the position of the cart's action icon.
local M = {}

local NAME = "道ふさぎ荷車"
local RANGE = 3.5          -- metres from the grab point where a stalled walk tries it
local CLOSE = 1.0          -- near enough to the grab point
local APPROACH_MAX = 3     -- seconds of walking up to it
local FACE_MAX = 4
local HOLD = 4.5           -- the trigger asks 1 s or 3 s; 4.5 worked in the game

-- The grab point of a cart within RANGE of p, or nil.
function M.find(p)
    local ok, point = pcall(function()
        local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"),
            sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
        local found = scene:call("findComponents(System.Type)", sdk.typeof("chainsaw.InteractHolder"))
        for i = 0, #found do
            local h = found[i]
            local go = h and h:call("get_GameObject")
            if go and tostring(go:call("get_Name")):find(NAME, 1, true) then
                local trigger = h:call("get_Triggers"):call("get_Item", 0):get_field("_Trigger")
                local at = trigger:get_field("<FuncIconPos>k__BackingField"):call("Invoke")
                if (at.x - p.x) ^ 2 + (at.z - p.z) ^ 2 <= RANGE * RANGE then
                    return { x = at.x, y = at.y, z = at.z }
                end
            end
        end
        return nil
    end)
    return ok and point or nil
end

-- Pure: the next move of a push. s = { phase, t }; dist: metres to the grab
-- point; want: its bearing from the view in degrees, positive right.
-- Returns "walk", "left", "right", "hold", "done" or "fail".
function M.step(s, dist, want, now)
    s.phase, s.t = s.phase or "approach", s.t or now
    if s.phase == "approach" then
        if dist > CLOSE and now - s.t < APPROACH_MAX then
            if math.abs(want) > 25 then return want > 0 and "right" or "left" end
            return "walk"
        end
        s.phase, s.t = "face", now
    end
    if s.phase == "face" then
        if math.abs(want) > 10 then
            if now - s.t >= FACE_MAX then return "fail" end
            return want > 0 and "right" or "left"
        end
        s.phase, s.t = "hold", now
    end
    if now - s.t >= HOLD then return "done" end
    return "hold"
end

return M
