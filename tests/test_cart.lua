-- Pushing the road-blocking cart: walk up, face it, hold F.
local S = {}

function S.walk_face_hold_done(t)
    local c = require("re4access.cart")
    local s = {}
    t.eq(c.step(s, 2.0, 0, 0), "walk")
    t.eq(c.step(s, 2.0, 60, 0.5), "right", "steer on the way")
    t.eq(c.step(s, 0.8, -100, 1.0), "left", "near: face it")
    t.eq(c.step(s, 0.8, 5, 1.5), "hold")
    t.eq(c.step(s, 1.5, 90, 4.0), "hold", "keeps holding while Leon moves with the cart")
    t.eq(c.step(s, 1.5, 90, 6.1), "done")
end

function S.gives_up_when_it_cannot_turn_to_it(t)
    local c = require("re4access.cart")
    local s = {}
    t.eq(c.step(s, 0.5, 90, 0), "right")
    t.eq(c.step(s, 0.5, 90, 4.5), "fail")
end

return S
