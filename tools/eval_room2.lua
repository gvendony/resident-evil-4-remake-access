local L = ...
local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
local p = cm:call("getPlayerContextRef()"):call("get_Position")
local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
for _, kind in ipairs({ "_PointGate", "_PointItem", "_PointFile" }) do
  local d = lm:get_field(kind)
  local arr = d:get_field("_entries"):get_elements()
  local out = {}
  for i = 1, math.min(d:get_field("_count"), #arr) do
    local k = arr[i]:get_field("key")
    local v = arr[i]:get_field("value")
    local elems = {}
    pcall(function() elems = v:get_field("_items"):get_elements() end)
    if #elems == 0 then pcall(function() elems = v:get_elements() end) end
    for _, pt in ipairs(elems) do
      if pt then
        local ok, pos = pcall(pt.call, pt, "getPosition()")
        if ok and pos then
          local dd = math.sqrt((pos.x - p.x)^2 + (pos.z - p.z)^2)
          if dd < 40 then out[#out + 1] = string.format("%d@%.0fm(%.0f,%.0f,%.0f)", k, dd, pos.x, pos.y, pos.z) end
        end
      end
    end
  end
  L(kind .. ": " .. table.concat(out, " "))
end
return "ok"
