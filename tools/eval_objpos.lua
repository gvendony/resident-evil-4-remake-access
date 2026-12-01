local L = ...
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local h = mm:get_field("_IconBehavior"):get_field("IconObjectiveHandler")
local list = h:get_field("IdentifiersList")
for i = 1, list:get_field("_size") do
  local st = list:get_field("_items"):get_elements()[i]:call("get_identifier")
  local p = st:call("get_InGameObjectivePos")
  local s = "?"
  pcall(function() s = string.format("(%.2f,%.2f,%.2f)", p.x, p.y, p.z) end)
  local name = nil
  pcall(function() name = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)"):call(nil, st:call("get_MsgID")) end)
  L(i .. " key " .. tostring(st:call("get_ObjectiveUniqueKey")) .. " pos " .. s .. " msg " .. tostring(name) .. " type " .. tostring(p))
end
return "ok"
