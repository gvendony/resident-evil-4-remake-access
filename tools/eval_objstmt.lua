local L = ...
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local h = mm:get_field("_IconBehavior"):get_field("IconObjectiveHandler")
local ic = h:get_field("IdentifiersList"):get_field("_items"):get_elements()[1]
local st = ic:call("get_identifier")
require("re4access.object_dump").dump("StatementMapObjective", st, 4)
local td = st:get_type_definition()
local ms = {}
while td and not td:get_full_name():find("^System%.") do
  for _, m in ipairs(td:get_methods()) do ms[#ms+1] = m:get_name() .. "(" .. m:get_num_params() .. ")" end
  td = td:get_parent_type()
end
L("methods: " .. table.concat(ms, ", "))
return "ok"
