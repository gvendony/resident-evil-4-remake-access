local L = ...
for _, sn in ipairs({"chainsaw.ItemManager","chainsaw.InventoryManager","chainsaw.GuiManager","chainsaw.GameDataManager","chainsaw.CraftManager","chainsaw.MessageManager","chainsaw.AppObjectManager"}) do
  local s = nil
  pcall(function() s = sdk.get_managed_singleton(sn) end)
  if s then
    local td = s:get_type_definition()
    local hits = {}
    while td do
      for _, f in ipairs(td:get_fields()) do
        local ft = f:get_type() and f:get_type():get_full_name() or "?"
        if ft:find("Message") or f:get_name():find("Message") then hits[#hits+1] = f:get_name() .. ":" .. ft end
      end
      td = td:get_parent_type()
    end
    L(sn .. " -> " .. table.concat(hits, ", "))
  else
    L(sn .. " no singleton")
  end
end
return "ok"
