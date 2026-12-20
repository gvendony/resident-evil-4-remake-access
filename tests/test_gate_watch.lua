-- A door that stays shut after F is said to be locked.
local S = {}

local function fresh()
    package.loaded["re4access.gate_watch"] = nil
    package.loaded["re4access.interact"] = nil
    return require("re4access.gate_watch")
end

function S.locked_only_after_a_try_at_the_same_door_and_spot(t)
    local g = fresh()
    local p = { x = 54, y = 5, z = -145 }
    t.eq(g.report("gate", p, 10), nil, "never tried")
    g.tried("gate", p, 10)
    t.eq(g.report("gate", p, 10.5), nil, "still opening")
    t.contains(g.report("gate", p, 13), "The gate is locked")
    t.eq(g.report("other", p, 13), nil, "another door")
    t.eq(g.report("gate", { x = 54, y = 5, z = -148 }, 13), nil, "went through")
    t.eq(g.report("gate", p, 60), nil, "old try")
    t.eq(g.report(nil, p, 13), nil, "no door here")
end

return S
