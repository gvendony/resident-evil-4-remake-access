-- Objective announcement: signature and sentence (the game parts need the game).
local S = {}

function S.signature_changes_with_text_or_marker(t)
    local w = require("re4access.objective_watch")
    local m1 = { { key = "Objective:1", pos = { x = 10.2, z = 5.1 } } }
    local m2 = { { key = "Objective:2", pos = { x = 10.2, z = 5.1 } } }
    local m3 = { { key = "Objective:1", pos = { x = 40, z = 5.1 } } }
    local a = w.signature("Head for the lake", m1)
    t.eq(a, w.signature("Head for the lake", m1), "same")
    t.ok(a ~= w.signature("Head for the lake", m2), "other marker")
    t.ok(a ~= w.signature("Head for the lake", m3), "marker moved")
    t.ok(a ~= w.signature("Find the windmill", m1), "other text")
end

function S.sentence_has_text_and_place(t)
    local w = require("re4access.objective_watch")
    t.eq(w.sentence("Head for the lake", "Objective: Lake, 120 meters, ahead"), "New objective: Head for the lake. Objective: Lake, 120 meters, ahead.", "both")
    t.eq(w.sentence("Head for the lake", nil), "New objective: Head for the lake.", "text only")
    t.eq(w.sentence(nil, "Objective: Lake, 5 meters, ahead"), "New objective marker: Objective: Lake, 5 meters, ahead.", "marker only")
    t.eq(w.sentence(nil, nil), nil, "nothing")
end

return S
