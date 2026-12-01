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
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local sec = mm:call("get_CurrentPlayerMapSection")
fields(sec, "playersection")
local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
local cs = lm:call("get_CurrentSection")
local ok, el = pcall(function() return cs:get_elements() end)
if ok then for i, e in ipairs(el) do L("cursection " .. i .. " " .. tostring(e)) ; if type(e) == "userdata" then fields(e, "  cs" .. i) end end end
L("hash " .. tostring(lm:get_field("_CurrentSectionHash")))
local area = mm:call("getCurrentAreaSetting")
fields(area, "area")
return "ok"
