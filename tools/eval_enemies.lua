local L = ...
local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
local td = cm:get_type_definition()
local names = {}
for _, m in ipairs(td:get_methods()) do
  local n = m:get_name()
  if n:lower():find("enemy") then names[#names+1] = n .. "(" .. m:get_num_params() .. ")" end
end
L("methods: " .. table.concat(names, ", "))
local ok, list = pcall(cm.call, cm, "get_EnemyContextList")
if ok and list then
  local cnt = list:call("get_Count")
  L("enemy contexts " .. tostring(cnt))
  local p = cm:call("getPlayerContextRef()"):call("get_Position")
  for i = 0, cnt - 1 do
    local e = list:call("get_Item", i)
    local pos = e:call("get_Position")
    local hp = nil
    pcall(function() hp = e:call("get_HitPoint"):call("get_CurrentHitPoint") end)
    local live = nil
    pcall(function() live = e:call("get_IsLive") end)
    L(string.format("enemy %d at (%.1f,%.1f,%.1f) dist %.1f hp %s live %s", i, pos.x, pos.y, pos.z, math.sqrt((pos.x-p.x)^2+(pos.z-p.z)^2), tostring(hp), tostring(live)))
  end
end
return "ok"
