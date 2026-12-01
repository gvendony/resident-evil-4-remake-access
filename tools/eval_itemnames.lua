local L = ...
local lm = sdk.get_managed_singleton("chainsaw.LevelMapDataManager")
local d = lm:get_field("_PointItem")
local arr = d:get_field("_entries"):get_elements()
local out = {}
for i = 1, math.min(d:get_field("_count"), #arr) do
  local k = arr[i]:get_field("key")
  if k and k // 100 == 40510 then
    local v = arr[i]:get_field("value")
    local elems = {}
    pcall(function() elems = v:get_field("_items"):get_elements() end)
    for _, pt in ipairs(elems) do
      if pt then
        local ok, res = pcall(function()
          local ctx = pt:get_field("Context")
          local id = ctx:call("getItemID()")
          local raw = id
          if type(id) == "userdata" then id = id:get_field("value__") end
          return tostring(require("re4access.items").name(id)) .. " deleted=" .. tostring(ctx:call("isDeleted")) .. " lost=" .. tostring(ctx:call("isLostItem")) .. " det=" .. tostring(ctx:call("isDetected"))
        end)
        out[#out+1] = tostring(ok and res or res)
      end
    end
  end
end
L(table.concat(out, " | "))
return "ok"
