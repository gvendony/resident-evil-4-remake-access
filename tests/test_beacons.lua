-- Beacons: which kind sounds like what, from where, and how loud.
local mock = require("mock")
local S = {}

local P = mock.vec(0, 0, 0)

local function pt(kind, name, x, z, y)
    return { kind = kind, name = name, pos = { x = x, y = y or 0, z = z } }
end

function S.kinds_get_their_own_sound(t)
    local b = require("re4access.beacons")
    local pts = {
        pt("Door", "Door", 3, 0), pt("Item", "Green Herb", 0, 3),
        pt("Item", "Hunter's Lodge Key", 0, -3), pt("Ladder", "Ladder", 4, 4),
        pt("Item", "Handgun Ammo, in a box: C aims at the box", 5, 0),
    }
    local plan = b.plan(pts, P, 0, 10, {})
    t.eq(#plan, 3, "three per round")
    t.eq(b.classify(pts[3], {}), "beacon_key", "key")
    t.eq(b.classify(pts[2], {}), "beacon_item", "item")
    t.eq(b.classify(pts[1], {}), "beacon_door", "door")
    t.eq(b.classify(pts[4], {}), "beacon_ladder", "ladder")
    t.eq(b.classify(pts[5], {}), "beacon_crate", "item in a box")
end

function S.nearest_of_each_kind_and_pan(t)
    local b = require("re4access.beacons")
    local plan = b.plan({ pt("Door", "Door", 6, 0), pt("Door", "Door", 2, 0) }, P, 0, 10, {})
    t.eq(#plan, 1, "one door sounds")
    t.near(plan[1].dist, 2, 1e-6, "the nearer one")
    local ahead = b.plan({ pt("Door", "Door", 0, 4) }, P, 0, 10, {})[1]
    t.near(ahead.pan, 0, 1e-6, "ahead is centred")
    local a = b.plan({ pt("Door", "Door", 4, 0) }, P, 0, 10, {})[1]
    local c = b.plan({ pt("Door", "Door", -4, 0) }, P, 0, 10, {})[1]
    t.ok(a.pan * c.pan < 0, "opposite sides pan opposite ways")
end

function S.far_high_and_behind_things_are_quiet_or_silent(t)
    local b = require("re4access.beacons")
    t.eq(#b.plan({ pt("Door", "Door", 0, 20) }, P, 0, 10, {}), 0, "out of range")
    t.eq(#b.plan({ pt("Door", "Door", 0, 3, 6) }, P, 0, 10, {}), 0, "another floor")
    local front = b.plan({ pt("Door", "Door", 0, 4) }, P, 0, 10, {})[1]
    local behind = b.plan({ pt("Door", "Door", 0, -4) }, P, 0, 10, {})[1]
    t.ok(behind.volume < front.volume, "behind is quieter")
end

function S.kinds_can_be_switched_off(t)
    local b = require("re4access.beacons")
    local pts = { pt("Door", "Door", 0, 3), pt("Ladder", "Ladder", 0, 4), pt("Item", "Herb", 0, 5) }
    t.eq(#b.plan(pts, P, 0, 10, { doors = false }), 2, "no doors")
    t.eq(#b.plan(pts, P, 0, 10, { doors = false, ladders = false, items = false }), 0, "nothing")
end

function S.breakable_box_has_its_own_click_with_height(t)
    local b = require("re4access.beacons")
    local box = pt("Box", "Box", 0, 3, 0.3)
    t.eq(b.classify(box, {}), "beacon_box", "box")
    t.eq(b.classify(box, { boxes = false }), nil, "box beacons off")
    local plan = b.plan({ box }, P, 0, 10, {})
    t.eq(#plan, 1, "one box sound")
    t.eq(plan[1].cue, "beacon_box", "cue")
    t.ok(plan[1].dy ~= nil, "height travels with the sound")
end

-- Quitting to the title screen leaves no player (seen in the log 2026-12-10).
function S.no_player_on_the_title_screen_is_silent(t)
    mock.singletons["chainsaw.CharacterManager"] = mock.obj({ methods = { ["getPlayerContextRef()"] = mock.NIL } })
    local warnings = {}
    package.loaded["re4access.log"] = { info = function() end, error = function() end,
        warn = function(s) warnings[#warnings + 1] = s end }
    package.loaded["re4access.orientation"] = { points_of = function() return { pt("Door", "Door", 0, 3) } end }
    local config = require("re4access.config")
    local get = config.get
    config.get = function(k) if k == "sound_cues" then return true end return get(k) end
    local b = require("re4access.beacons")
    mock.time = 10
    b.on_frame()
    config.get = get
    t.eq(table.concat(warnings, "; "), "", "no warnings without a player")
end

return S
