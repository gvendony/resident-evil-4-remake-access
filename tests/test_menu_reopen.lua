-- A closed and reopened list is spoken again.
local S = {}

function S.a_list_hidden_long_enough_is_forgotten(t)
    package.loaded["re4access.menu_reader"] = nil
    local m = require("re4access.menu_reader")
    local st = { lists = { a = { idx = 0 } }, pending = { a = { done = true } } }
    for _ = 1, 3 do m.note_shown(st, "a", false) end
    m.note_shown(st, "a", true)
    t.ok(st.lists.a, "a flicker keeps it")
    for _ = 1, 8 do m.note_shown(st, "a", false) end
    t.eq(st.lists.a, nil, "closed: forgotten")
    t.eq(st.pending.a, nil, "closed: speaks again")
end

return S
