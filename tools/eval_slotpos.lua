local L = ...
local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
local beh = scene:call("findGameObject(System.String)", "Gui_ui3002"):call("getComponent(System.Type)", sdk.typeof("chainsaw.AcItemSlotInfoController"))
local entries = beh:get_field("_SlotInfoGuiTable"):get_field("_entries")
for i, e in ipairs(entries:get_elements()) do
  local v = e:get_field("value")
  if v then
    local rp = v:get_field("_RootPanel")
    local pos = rp:call("get_Position")
    local gp = nil
    pcall(function() gp = rp:call("get_GlobalPosition") end)
    local nt = v:get_field("_NumText")
    local np = v:get_field("_NumPanel")
    L(string.format("slot %d %s pos=(%.1f,%.1f) gpos=%s num=%s numvis=%s", i, tostring(rp:call("get_Name")), pos.x, pos.y,
      gp and string.format("(%.1f,%.1f)", gp.x, gp.y) or "nil", tostring(nt:call("get_Message")), tostring(np:call("get_Visible"))))
  end
end
local grid = scene:call("findGameObject(System.String)", "Gui_ui3004"):call("getComponent(System.Type)", sdk.typeof("chainsaw.AcGridControlBehavior"))
local cs = grid:get_field("<CurrSlotIndex>k__BackingField")
L("cursor row " .. tostring(cs:get_field("Row")) .. " col " .. tostring(cs:get_field("Column")))
return "ok"
