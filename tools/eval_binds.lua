local L = ...
local K = require("re4access.keybinds")
L("Hold=" .. tostring(K.keys_for(K.command_for("Hold"))) .. " Shot=" .. tostring(K.keys_for(K.command_for("Shot"))))
return "ok"
