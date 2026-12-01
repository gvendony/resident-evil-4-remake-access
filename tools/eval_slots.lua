local L = ...
local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
local function fields(obj, label)
  local td = obj:get_type_definition()
  local parts = {}
  while td and not td:get_full_name():find("^via%.") and not td:get_full_name():find("GuiControllerBehavior") do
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
  L(label .. ": " .. table.concat(parts, "; "))
end
for _, name in ipairs({"Gui_ui3002", "Gui_ui3004"}) do
  local go = scene:call("findGameObject(System.String)", name)
  local comps = go:call("get_Components")
  for i = 0, comps:call("get_Count") - 1 do
    local c = comps:call("get_Item", i)
    local tn = c:get_type_definition():get_full_name()
    if tn:find("^chainsaw%.Ac") then fields(c, name .. " " .. tn) end
  end
end
return "ok"
