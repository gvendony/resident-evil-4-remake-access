local L = ...
local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
local function fields(obj, label)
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
local go = scene:call("findGameObject(System.String)", "Gui_ui3002")
local beh = go:call("getComponent(System.Type)", sdk.typeof("chainsaw.AcItemSlotInfoController"))
local tbl = beh:get_field("_SlotInfoGuiTable")
local entries = tbl:get_field("_entries")
for i, e in ipairs(entries:get_elements()) do
  local v = e:get_field("value")
  if v then fields(v, "slot " .. i) end
  if i > 4 then break end
end
local grid = scene:call("findGameObject(System.String)", "Gui_ui3004"):call("getComponent(System.Type)", sdk.typeof("chainsaw.AcGridControlBehavior"))
fields(grid:get_field("<CurrSlotIndex>k__BackingField"), "currslot")
return "ok"
