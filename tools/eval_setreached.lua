local L = ...
RE4ACCESS_ROUTE_REACHED = RE4ACCESS_ROUTE_REACHED or {}
for k, v in pairs(RE4ACCESS_ROUTE_REACHED) do L("was " .. tostring(k) .. "=" .. tostring(v)) end
local key = nil
for k in pairs(RE4ACCESS_ROUTE_REACHED) do key = k end
key = key or "re4access_routes\demo_chapter1.json"
RE4ACCESS_ROUTE_REACHED[key] = 184
L("set " .. key .. "=" .. "184")
return "ok"
