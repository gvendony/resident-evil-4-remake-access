-- Bear trap states and tone timing (the game parts need the game).
local S = {}

function S.armed_only_when_visible_and_not_sprung(t)
    local tr = require("re4access.traps")
    t.eq(tr.is_armed(4, 1, true), false, "hidden dormant trap")
    t.eq(tr.is_armed(3, 2, false), false, "sprung")
    t.eq(tr.is_armed(0, 2, false), false, "enemy side")
    t.eq(tr.is_armed(2, 1, false), true, "visible and waiting")
    t.eq(tr.is_armed(nil, nil, nil), false, "unreadable")
end

function S.tone_gets_faster_when_closer_and_stops_out_of_range(t)
    local tr = require("re4access.traps")
    t.ok(tr.tone_interval(1) < tr.tone_interval(2.5), "closer is faster")
    t.eq(tr.tone_interval(5), nil, "silent beyond 3 m")
    t.eq(tr.tone_interval(nil), nil, "no distance")
end

return S
