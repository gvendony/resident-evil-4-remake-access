local L = ...
local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
local ids = {}
for _, sec in ipairs(lm:call("get_CurrentSection"):get_elements()) do ids[#ids + 1] = tostring(sec:get_field("ID")) end
L("current sections " .. table.concat(ids, ","))
for _, kind in ipairs({ "_PointGate", "_PointItem", "_PointGimmick", "_PointFile" }) do
  local d = lm:get_field(kind)
  local arr = d:get_field("_entries"):get_elements()
  local keys = {}
  for i = 1, math.min(d:get_field("_count"), #arr) do
    local k = arr[i]:get_field("key")
    local v = arr[i]:get_field("value")
    local n = 0
    pcall(function() n = #v:get_elements() end)
    if k and k // 100 == tonumber(ids[1]) then keys[#keys + 1] = k .. ":" .. n end
  end
  L(kind .. " in room: " .. table.concat(keys, " "))
end
return "ok"
