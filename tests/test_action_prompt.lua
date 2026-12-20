-- Climb, vault and drop prompts: spoken each time they appear.
local mock = require("mock")
local S = {}

local function fresh()
    package.loaded["re4access.action_prompt"] = nil
    return require("re4access.action_prompt")
end

function S.speaks_each_new_appearance(t)
    local p = fresh()
    t.eq(p.update("F or Enter: Drop Down", 10), "F or Enter: Drop Down", "first")
    t.eq(p.update("F or Enter: Drop Down", 10.1), nil, "still shown")
    t.eq(p.update("", 10.5), nil, "gone")
    t.eq(p.update("F or Enter: Drop Down", 12), "F or Enter: Drop Down", "shown again")
    t.eq(p.update("F or Enter: Vault Over", 12.1), "F or Enter: Vault Over", "another one")
end

function S.traversal_is_only_a_fresh_climbing_move(t)
    local p = fresh()
    mock.time = 20
    local clock = require("re4access.clock")
    p.update("F or Enter: Vault Over", clock.now())
    t.eq(p.traversal(), "Vault Over", "offered")
    p.update("F or Enter: Open", clock.now())
    t.eq(p.traversal(), nil, "a door prompt is not a climb")
    p.update("F or Enter: Climb Up", clock.now() - 5)
    t.eq(p.traversal(), nil, "old prompt")
end

function S.auto_walk_climbs_toward_the_target_level_or_when_stalled(t)
    local aw = require("re4access.autowalk")
    t.eq(aw.should_climb("Climb Up", 3.5, false), true, "ladder to a target above")
    t.eq(aw.should_climb("Drop Down", -3.5, false), true, "down to a target below")
    t.eq(aw.should_climb("Climb Up", 0, false), false, "walking past a ladder")
    t.eq(aw.should_climb("Vault Over", 0, true), true, "stalled at a fence")
    t.eq(aw.should_climb(nil, 5, true), false, "no prompt")
end

function S.iron_gate_is_not_said_to_need_an_item(t)
    local it = require("re4access.interact")
    t.eq(it.need_text({ name = "Iron gate", needs_item = true }), ", may need a lever or mechanism")
    t.eq(it.need_text({ name = "Door", needs_item = true }), ", needs a key item")
    t.eq(it.need_text({ name = "Windmill drive", needs_item = true, needs = "Wooden Cog" }), ", needs Wooden Cog")
end

return S
