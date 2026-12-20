-- The grab help never presses Space into the mod's settings menu.
local S = {}

function S.a_grab_closes_the_menu_and_an_open_menu_gets_no_space(t)
    package.loaded["re4access.qte"] = nil
    local real_speech = package.loaded["re4access.speech"]
    package.loaded["re4access.speech"] = { say = function() end }
    local open, dismissed = true, 0
    package.loaded["re4access.settings_menu"] = {
        is_open = function() return open end,
        dismiss = function() open, dismissed = false, dismissed + 1 end,
    }
    local keys = 0
    local old = re4access_speech
    re4access_speech = { key_event = function() keys = keys + 1 end }
    local q = require("re4access.qte")
    local function frames(n)
        for _ = 1, n do
            q.on_gui_element({ call = function() end }, nil)
            q.on_frame()
        end
    end
    local T = require("re4access.gui_text")
    local safe = T.safe
    T.safe = function(_, method) return method == "get_GameObject" and "go" or "Gui_ui2191_Grab_3" end
    frames(8)
    t.eq(dismissed, 1, "the grab closed the menu")
    t.ok(keys > 0, "then Space is pressed for the game")
    q.on_unload()
    -- Reopened while the same grab GUI is still drawn: no Space into it.
    open, keys = true, 0
    frames(12)
    t.eq(dismissed, 1, "not closed again")
    t.eq(keys, 0, "no Space while the menu is open")
    T.safe, re4access_speech = safe, old
    package.loaded["re4access.settings_menu"] = nil
    package.loaded["re4access.qte"] = nil
    package.loaded["re4access.speech"] = real_speech
end

return S
