local L = ...
local scene = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), sdk.find_type_definition("via.SceneManager"), "get_CurrentScene()")
local go = scene:call("findGameObject(System.String)", "Gui_ui3070")
local beh = go:call("getComponent(System.Type)", sdk.typeof("chainsaw.CraftWindowGuiBehavior"))
local lg = beh:get_field("_ListRootGui"):get_field("_ListGui")
local rec = lg:get_field("<CurrSelectedRecipe>k__BackingField")
L("recipe id " .. tostring(rec:get_field("_RecipeID")))
local req = rec:get_field("_RequiredItems")
for i, m in ipairs(req:get_elements()) do
  local td = m:get_type_definition()
  local parts = {}
  for _, f in ipairs(td:get_fields()) do
    if not f:is_static() then parts[#parts+1] = f:get_name() .. "=" .. tostring(f:get_data(m)) end
  end
  L("material " .. i .. " " .. td:get_full_name() .. ": " .. table.concat(parts, ", "))
end
for i, m in ipairs(rec:get_field("_ResultSettings"):get_elements()) do
  local td = m:get_type_definition()
  local parts = {}
  for _, f in ipairs(td:get_fields()) do
    if not f:is_static() then parts[#parts+1] = f:get_name() .. "=" .. tostring(f:get_data(m)) end
  end
  L("result " .. i .. ": " .. table.concat(parts, ", "))
end
local imm = sdk.get_managed_singleton("chainsaw.ItemMessageManager")
L("ItemMessageManager singleton " .. tostring(imm))
return "ok"
