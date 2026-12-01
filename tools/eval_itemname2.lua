local L = ...
local im = sdk.get_managed_singleton("chainsaw.ItemManager")
local imm = im:get_field("<ItemMessageManager>k__BackingField")
L("imm " .. tostring(imm))
local m = sdk.find_type_definition("chainsaw.ItemMessageManager"):get_method("getItemNameMsgId")
local get = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")
for _, id in ipairs({117600000, 117606400, 117606600, 117608000}) do
  local ok, guid = pcall(m.call, m, imm, id)
  local ok2, text = false, nil
  if ok and guid then ok2, text = pcall(get.call, get, nil, guid) end
  L(id .. " -> " .. tostring(ok) .. " " .. tostring(guid) .. " " .. tostring(text))
end
return "ok"
