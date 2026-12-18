-- Debug: writes methods and fields of selected types to reframework/data/re4access_types.txt.
local types = {
    "via.hid.Keyboard", "via.hid.KeyboardDevice", "via.hid.KeyboardKey", "via.hid.Mouse", "via.hid.HIDManager", "via.hid.GamePad", "chainsaw.InputManager", "chainsaw.KeyboardCommandManager",
    "via.gui.PlayObject", "via.gui.Control", "via.gui.Text", "via.gui.MaterialText",
    "via.gui.ScrollList", "via.gui.SelectItem", "via.gui.ItemsControl", "via.gui.GUI", "via.gui.View",
    "chainsaw.Cp1021TitleGuiBehavior", "chainsaw.Cp1021MainMenuGuiMediator",
    "chainsaw.AcCursorGui", "chainsaw.AcCursorController",
    "via.gui.message", "chainsaw.InitLanguageSettingGuiBehavior", "chainsaw.GeneralGuideGuiBehavior",
    "chainsaw.SelectSDRBrightnessMaxGuiBehavior",
    "chainsaw.KeyBindManager", "chainsaw.KeyBindData", "chainsaw.KeyBindSingleSetting",
    "chainsaw.KeyBindSaveData", "chainsaw.KeyBindSingleSaveData", "chainsaw.KeyBindSettingUserdata",
    "chainsaw.KeyBindCommandType", "chainsaw.KeyBindKeyType", "chainsaw.KeyBindGroupType",
    "chainsaw.KeyAssignManager", "chainsaw.KeyboardCommand", "chainsaw.EventPauseSkipGuiBehavior",
    "chainsaw.PurposeManager", "chainsaw.CharacterManager", "chainsaw.PlayerManager",
    "chainsaw.InteractManager", "chainsaw.GimmickManager", "chainsaw.LevelMapDataManager",
    "chainsaw.ItemManager", "chainsaw.DropItemManager", "chainsaw.CharacterContext", "chainsaw.gui.PurposeGuiItem", "chainsaw.GimmickContext", "chainsaw.DropItemContext", "chainsaw.LevelMapData.PointGate", "chainsaw.LevelMapData.PointItem", "chainsaw.LevelMapData.PointGimmick", "chainsaw.LevelMapData.PointLadder", "chainsaw.LevelMapData.Section", "chainsaw.GimmickContext.MapData", "chainsaw.ItemMessageManager", "chainsaw.AppObjectBase", "app.dev1lab.CommonSingleton", "share.AppObjectBase", "via.navigation.NavigationManager", "via.navigation.QueryPathSurface", "via.navigation.PathQueryInfo", "via.navigation.PathQueryReport", "via.navigation.QueryObject", "via.navigation.Navigation", "via.navigation.NavigationSurface", "via.navigation.AIMap", "via.navigation.map.PathInfo", "via.navigation.map.NodeInfo", "via.navigation.MapHandle", "via.navigation.MapHandleBase", "chainsaw.NavigationMapClient", "via.navigation.map.LinkInfo", "via.navigation.map.NodeInfoList", "chainsaw.AutoWalkInterpolationNavigator", "chainsaw.AutoWalkFootStepNavigator", "via.physics.System", "via.physics.CastRayQuery", "via.physics.CastRayResult", "via.physics.FilterInfo", "chainsaw.CollisionUtil.Layer", "chainsaw.CollisionUtil.Filter",
}
local out = {}
local function dump(name)
    local td = sdk.find_type_definition(name)
    if td == nil then out[#out + 1] = "== " .. name .. ": not found"; return end
    local parent = td:get_parent_type()
    out[#out + 1] = "== " .. name .. " : " .. (parent and parent:get_full_name() or "-")
    for _, m in ipairs(td:get_methods()) do
        local params = {}
        local ok, ps = pcall(function() return m:get_param_types() end)
        if ok and ps then for _, pt in ipairs(ps) do params[#params + 1] = pt:get_full_name() end end
        local rt = m:get_return_type()
        out[#out + 1] = "  m " .. m:get_name() .. "(" .. table.concat(params, ", ") .. ") -> " .. (rt and rt:get_full_name() or "?")
    end
    for _, f in ipairs(td:get_fields()) do
        local ft = f:get_type()
        local extra = ""
        if f:is_static() then
            -- Enum members and constants: show their values.
            local ok, v = pcall(f.get_data, f, nil)
            if ok and v ~= nil and type(v) ~= "userdata" then extra = " = " .. tostring(v) end
        end
        out[#out + 1] = "  f " .. f:get_name() .. " : " .. (ft and ft:get_full_name() or "?") .. extra
    end
end
for _, n in ipairs(types) do
    local ok, err = pcall(dump, n)
    if not ok then out[#out + 1] = "== " .. n .. ": error " .. tostring(err) end
end
fs.write("re4access_types.txt", table.concat(out, "\n") .. "\n")

-- Live key bindings, if the manager is a singleton.
local OD = require("re4access.object_dump")
for _, name in ipairs({ "chainsaw.KeyBindManager", "chainsaw.KeyAssignManager",
        "chainsaw.PurposeManager", "chainsaw.CharacterManager", "chainsaw.PlayerManager",
        "chainsaw.InteractManager", "chainsaw.GimmickManager", "chainsaw.LevelMapDataManager" }) do
    local ok, obj = pcall(sdk.get_managed_singleton, name)
    if ok and obj ~= nil then OD.dump(name, obj, 2) else OD.dump(name .. " (no singleton)", sdk.find_type_definition(name) or name, 0) end
end
