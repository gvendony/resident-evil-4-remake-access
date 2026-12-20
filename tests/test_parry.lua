-- Auto parry presses the knife key once for each prompt.
local S = {}

function S.one_press_per_prompt(t)
    package.loaded["re4access.qte"] = nil
    local q = require("re4access.qte")
    t.eq(q.parry_step(nil, 1, true), nil, "no prompt")
    t.eq(q.parry_step(5.0, 5.0, true), true, "press")
    t.eq(q.parry_step(5.1, 5.1, true), nil, "held")
    t.eq(q.parry_step(5.2, 5.2, true), false, "released")
    t.eq(q.parry_step(5.3, 5.3, true), nil, "same prompt, no second press")
    t.eq(q.parry_step(5.3, 8.0, true), nil, "old reading")
    t.eq(q.parry_step(9.0, 9.0, false), nil, "switched off or in a menu")
    t.eq(q.parry_step(12.0, 12.0, true), true, "next prompt")
    package.loaded["re4access.qte"] = nil
end

return S
