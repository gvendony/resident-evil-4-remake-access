local L = ...
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local ib = mm:get_field("_IconBehavior")
local h = ib:get_field("IconObjectiveHandler")
require("re4access.object_dump").dump("IconObjectiveHandler", h, 5)
L("dumped " .. h:get_type_definition():get_full_name())
return "ok"
