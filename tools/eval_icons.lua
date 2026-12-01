local L = ...
local mm = sdk.get_managed_singleton("chainsaw.MapManager")
local oc = mm:get_field("<ObjectiveClient>k__BackingField")
local hashes = {}
for _, h in ipairs(oc:get_field("<ObjectiveIconUniqueHashes>k__BackingField"):get_field("_items"):get_elements()) do hashes[#hashes+1] = tostring(h) end
L("objective hashes " .. table.concat(hashes, ","))
local ib = mm:get_field("_IconBehavior")
L("IconBehavior " .. tostring(ib) .. " " .. (ib and ib:get_type_definition():get_full_name() or ""))
local names = {}
local td = ib and ib:get_type_definition()
while td and not td:get_full_name():find("^via%.") do
  for _, f in ipairs(td:get_fields()) do
    local ok, v = pcall(f.get_data, f, ib)
    local sv = type(v) == "userdata" and (pcall(function() return v:get_type_definition():get_full_name() end) and v:get_type_definition():get_full_name()) or tostring(v)
    names[#names+1] = f:get_name() .. "=" .. tostring(sv)
  end
  td = td:get_parent_type()
end
L("fields: " .. table.concat(names, "; "))
return "ok"
