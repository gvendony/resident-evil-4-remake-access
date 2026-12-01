local L = ...
local function fields(obj, label)
  if obj == nil then L(label .. " nil") return end
  local td = obj:get_type_definition()
  local parts = {}
  while td and not td:get_full_name():find("^System%.") do
    for _, f in ipairs(td:get_fields()) do
      if not f:is_static() then
        local ok, v = pcall(f.get_data, f, obj)
        local sv = tostring(ok and v)
        if type(v) == "userdata" then local ok2, tn = pcall(function() return v:get_type_definition():get_full_name() end) sv = ok2 and tn or "obj" end
        parts[#parts+1] = f:get_name() .. "=" .. sv
      end
    end
    td = td:get_parent_type()
  end
  L(label .. " [" .. obj:get_type_definition():get_full_name() .. "]: " .. table.concat(parts, "; "))
end
local pm = sdk.get_managed_singleton("chainsaw.PurposeManager")
local it = pm:call("get_CurrPurposeItem")
fields(it, "purpose")
local okp, ud = pcall(function() return it:get_field("_Data") or it:get_field("<Data>k__BackingField") end)
-- search all objects on the purpose item for anything with a position
local td = it:get_type_definition()
for _, m in ipairs(td:get_methods()) do
  if m:get_num_params() == 0 and m:get_name():sub(1,4) == "get_" then
    local ok, v = pcall(m.call, m, it)
    L("  " .. m:get_name() .. "=" .. tostring(ok and v))
  end
end
local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
local ltd = lm:get_type_definition()
local names = {}
for _, f in ipairs(ltd:get_fields()) do names[#names+1] = f:get_name() end
L("LevelMapDataManager fields: " .. table.concat(names, ", "))
local mm2 = sdk.get_managed_singleton("chainsaw.MapManager")
names = {}
for _, f in ipairs(mm2:get_type_definition():get_fields()) do names[#names+1] = f:get_name() end
L("MapManager fields: " .. table.concat(names, ", "))
return "ok"
