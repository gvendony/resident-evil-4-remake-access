local L = ...
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local h = mm:get_field("_IconBehavior"):get_field("IconObjectiveHandler")
local list = h:get_field("IdentifiersList")
local n = list:get_field("_size")
local items = list:get_field("_items"):get_elements()
for i = 1, n do
  local ic = items[i]
  local td = ic:get_type_definition()
  local parts = {}
  while td and not td:get_full_name():find("^System%.") do
    for _, f in ipairs(td:get_fields()) do
      if not f:is_static() then
        local ok, v = pcall(f.get_data, f, ic)
        local sv = tostring(ok and v)
        if type(v) == "userdata" then
          local ok2, tn = pcall(function() return v:get_type_definition():get_full_name() end)
          sv = ok2 and tn or "obj"
          local okx, x = pcall(function() return v.x end)
          if okx and x then sv = string.format("(%.2f,%.2f,%.2f)", v.x, v.y, v.z) end
        end
        parts[#parts+1] = f:get_name() .. "=" .. sv
      end
    end
    td = td:get_parent_type()
  end
  L("icon " .. i .. " " .. ic:get_type_definition():get_full_name() .. ": " .. table.concat(parts, "; "))
  for _, m in ipairs(ic:get_type_definition():get_methods()) do
    if m:get_num_params() == 0 and m:get_name():sub(1,4) == "get_" then
      local ok, v = pcall(m.call, m, ic)
      local sv = tostring(ok and v)
      local okx = ok and type(v) == "userdata" and pcall(function() return v.x end)
      if okx and v.x then sv = string.format("(%.2f,%.2f,%.2f)", v.x, v.y, v.z) end
      L("   " .. m:get_name() .. "=" .. sv)
    end
  end
end
return "ok"
