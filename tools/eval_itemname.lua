local L = ...
local td = sdk.find_type_definition("chainsaw.ItemMessageManager")
local names = {}
for _, m in ipairs(td:get_methods()) do names[#names+1] = m:get_name() .. (m:is_static() and "[s]" or "") end
L("methods: " .. table.concat(names, ", "))
L("parent " .. tostring(td:get_parent_type() and td:get_parent_type():get_full_name()))
local inst = nil
for _, mn in ipairs({"get_Instance", "get_instance"}) do
  local m = td:get_method(mn)
  if m then local ok, r = pcall(m.call, m, nil) if ok and r then inst = r end end
end
L("instance " .. tostring(inst))
if inst then
  for _, id in ipairs({117600000, 117606400}) do
    local ok, guid = pcall(inst.call, inst, "getItemNameMsgId", id)
    local text = ok and guid and sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)"):call(nil, guid)
    L(id .. " -> " .. tostring(ok) .. " " .. tostring(text))
  end
end
return "ok"
