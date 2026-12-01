local L = ...
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local oc = mm:get_field("<ObjectiveClient>k__BackingField")
L("ObjectiveClient " .. tostring(oc) .. " " .. (oc and oc:get_type_definition():get_full_name() or ""))
require("re4access.object_dump").dump("ObjectiveClient", oc, 4)
return "ok"
