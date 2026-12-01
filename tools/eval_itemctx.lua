local L = ...
local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
local d = lm:get_field("_PointItem")
local arr = d:get_field("_entries"):get_elements()
for i = 1, math.min(d:get_field("_count"), #arr) do
  local k = arr[i]:get_field("key")
  if k == 4051001 then
    local pt = arr[i]:get_field("value"):get_field("_items"):get_elements()[1]
    for _, obj in ipairs({ pt, pt:get_field("Context") }) do
      local td = obj:get_type_definition()
      local parts = {}
      for _, m in ipairs(td:get_methods()) do
        if m:get_num_params() == 0 and (m:get_name():sub(1,4) == "get_" or m:get_name():sub(1,2) == "is") then
          local ok, v = pcall(m.call, m, obj)
          parts[#parts+1] = m:get_name() .. "=" .. tostring(ok and v)
        end
      end
      for _, f in ipairs(td:get_fields()) do
        local ok, v = pcall(f.get_data, f, obj)
        parts[#parts+1] = "f." .. f:get_name() .. "=" .. tostring(ok and v)
      end
      L(td:get_full_name() .. ": " .. table.concat(parts, "; "))
    end
  end
end
return "ok"
