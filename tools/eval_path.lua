local L = ...
local pf = require("re4access.pathfind")
pf.reload()
local cm = sdk.get_managed_singleton("chainsaw.CharacterManager")
local p = cm:call("getPlayerContextRef()"):call("get_Position")
local t0 = os.clock()
local path, len = pf.find({ x = p.x, y = p.y, z = p.z }, { x = -197.0, y = 10.0, z = 85.5 })
L(string.format("from (%.1f,%.1f,%.1f): %s points, %s, %.0f ms", p.x, p.y, p.z, path and #path or "nil", tostring(len), (os.clock() - t0) * 1000))
return "ok"
