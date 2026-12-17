-- Wall sounds: the planning of tones from ray distances.
local S = {}

function S.nothing_when_standing_still(t)
    local w = require("re4access.walls")
    t.eq(#w.plan({ [0] = 0.5 }, nil, 2), 0, "no sound without movement")
end

function S.front_tone_gets_higher_and_faster_when_closer(t)
    local w = require("re4access.walls")
    local far = w.plan({ [0] = 1.8 }, 0, 2)[1]
    local near = w.plan({ [0] = 0.3 }, 0, 2)[1]
    t.eq(far.kind, "front", "kind")
    t.ok(near.freq > far.freq, "higher when closer")
    t.ok(near.interval < far.interval, "faster when closer")
    t.ok(near.volume > far.volume, "louder when closer")
    t.near(near.pan, 0, 1e-6, "ahead is centred")
end

function S.wall_beyond_range_is_silent(t)
    local w = require("re4access.walls")
    t.eq(#w.plan({ [0] = 3.0 }, 0, 2), 0, "too far")
end

function S.pan_follows_the_side_of_the_wall(t)
    local w = require("re4access.walls")
    local right = w.plan({ [45] = 1.0 }, 45, 2)[1]
    local left = w.plan({ [-45] = 1.0 }, -45, 2)[1]
    t.ok(right.pan > 0.5, "wall to the right pans right")
    t.ok(left.pan < -0.5, "wall to the left pans left")
end

function S.only_the_wall_in_the_way_counts_as_front(t)
    local w = require("re4access.walls")
    -- Walking ahead; a wall 0.4 m to the right is a side click, a wall at 0.3 m behind is ignored.
    local plan = w.plan({ [90] = 0.4, [180] = 0.3 }, 0, 2)
    t.eq(#plan, 1, "one cue")
    t.eq(plan[1].kind, "side", "side click")
    t.ok(plan[1].pan > 0.9, "on the right")
end

function S.walking_backwards_uses_the_rear_walls(t)
    local w = require("re4access.walls")
    local plan = w.plan({ [180] = 0.5, [0] = 0.5 }, 180, 2)
    t.eq(#plan, 1, "only the wall behind")
    t.eq(plan[1].kind, "front", "it is the one in the way")
end

-- 2026-12-02: walking right into a wall on the right pulled the sound to the front.
function S.walking_sideways_keeps_the_sound_on_that_side(t)
    local w = require("re4access.walls")
    -- Walking right (90): the shortest ray may be 45, 90 or 135; the sound stays right.
    for _, ray in ipairs({ 45, 90, 135 }) do
        local c = w.plan({ [ray] = 1.0 }, 90, 2)[1]
        t.eq(c.kind, "front", "in the way for ray " .. ray)
        t.ok(c.pan >= 0.99, "right side for ray " .. ray .. ", pan " .. c.pan)
    end
    local ahead = w.plan({ [0] = 1.0 }, 0, 2)[1]
    t.near(ahead.pan, 0, 1e-6, "walking forward stays centred")
    local left = w.plan({ [-90] = 1.0 }, -90, 2)[1]
    t.ok(left.pan <= -0.99, "walking left sounds on the left")
end

return S
