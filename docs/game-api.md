# Game API notes

Game: Resident Evil 4 Chainsaw Demo (Steam app 2231770). Engine: RE Engine. Executable: re4demo.exe, x64 (PE machine 0x8664).
Data: re_chunk_000.pak, re_chunk_000.pak.patch_001.pak.

Each entry separates what was observed (with the source) from what is assumed.

## Observed

- 2026-11-28: no mod loader present in the game folder.

## Hypotheses (unverified)

- REFramework supports the demo (press reports, March 2023). The exact build still needs checking.
- Menu text is probably reachable through via.gui.Text elements and the on_pre_gui_draw_element callback.

## Observed 2026-11-29 (REFramework log, type list)

- REFramework v1.5.9.1 RE4 build works with the demo; game name reported as "re4".
- Lua is 5.4 (_VERSION). fs.write writes under reframework/data.
- Game namespace is `chainsaw`. Candidate menu types: chainsaw.Cp1021TitleGuiBehavior, chainsaw.Cp1021TitleGuiControlBehavior, chainsaw.Cp1021TitleMenuActionType, chainsaw.Cp1021MainMenuGuiMediator, chainsaw.Cp1021MainMenuBGGuiBehavior, chainsaw.GameStateTitle, chainsaw.GameStateMainMenu, chainsaw.AcCursorGui, chainsaw.AcCursorController, chainsaw.EventPauseSkipGuiBehavior.

## Observed 2026-11-29: GUI text and the setup screen

- GUI objects are found through re.on_pre_gui_draw_element; element:get_GameObject():get_Name() gives names like Gui_ui0430.
- via.gui.Text / via.gui.MaterialText: get_Message() often returns a developer placeholder. The visible string is via.gui.message.get(System.Guid) of get_MessageId(). Inline tags: <ICON ...>, <REF name> (resolved with via.gui.message.getGuidByName).
- Lists: via.gui.ScrollList (ItemsControl) has get_SelectedIndex() and get_SelectedItem(); rows are via.gui.SelectItem with get_Selected().
- Gui_ui0430 = chainsaw.InitLanguageSettingGuiBehavior (first-run language/setup screen). Rows are fields ItemVoice, ItemText, ItemSubtitle, ItemSpeaker, ItemDisplayFrameRate, ItemButtonIconType of type chainsaw.InitLanguageSettingGuiBehavior.ItemSwitch with <SelectedIdx>k__BackingField, <MessageGuids>k__BackingField, <MessageLangues>k__BackingField (chainsaw.option.AppLanguage[], elements boxed, read value__), <CaptionMsgID>k__BackingField.
- Display language row shows its value as a texture; changing it with left/right applies the language immediately.
- chainsaw.option.AppLanguage: 0 UNKNOWN, 1 JAPANESE, 2 ENGLISH, 3 FRENCH, 4 ITALIAN, 5 GERMAN, 6 SPANISH, 7 RUSSIAN, 8 CHINESE_TRADITIONAL, 9 CHINESE_SIMPLIFIED, 10 KOREAN, 11 BRAZILIAN_PORTUGUESE, 12 ARABIC, 13 LATIN_AMERICAN_SPANISH, 14 POLISH.
- Gui_ui0410 = chainsaw.SelectSDRBrightnessMaxGuiBehavior (brightness slider), Gui_ui0418 = chainsaw.SelectBrightnessBlackboardBehavior, Gui_ui0200 = chainsaw.GeneralGuideGuiBehavior (button hints), Gui_ui8000 = chainsaw.DemoAnnounceGuiBehavior, Gui_ui0900 = chainsaw.WakeUpSlidesGuiBehavior, Gui_ui0300 = chainsaw.MouseCursorGuiBehavior.

## Observed 2026-11-29: key bindings, cutscenes, in-game HUD

- chainsaw.KeyBindManager is not a managed singleton. Its instance is captured by hooking its own lookup methods (getCurrentBindingKeys etc.), which the game calls when it draws key icons. getCurrentBindingKeys(chainsaw.KeyBindCommandType) returns List<via.hid.KeyboardKey>.
- Default keyboard bindings in the demo: Decide Space/F/Enter, Cancel RButton/Escape, OpenMenu P/Escape, OpenItem Tab/I, OpenMap V/M, Interact F/Enter, Run Left Shift, Crouch E, QuickTurn Q, Reload R, Shot LButton, Hold RButton, Camera Up/Down/Left/Right on the arrow keys, Instructions Left Ctrl, OptionAllReset Backspace, PageUp/PageDown page jump. EventSkip (43) has no key.
- Icon tags map to commands by name (QUICK_TURN -> QuickTurn); aliases: UI_EV_SKIP -> EventSkip, PAUSE -> OpenMenu.
- Cutscene pause overlay Gui_ui0510 = chainsaw.EventPauseSkipGuiBehavior (CurrMode, CurrHoldRate, canSkip()). exitEvent() returned true but did not end the cutscene; invoking _OpenParam.OnExit (System.Action) skips it (confirmed by the user).
- HUD: Gui_ui2010 subtitles (chainsaw.SubTitleGuiBehavior), Gui_ui2170 objectives (chainsaw.PurposeGuiBehavior, hidden sub-objective ScrollList), Gui_ui2310 tutorials (chainsaw.TutorialGuiBehavior, m_body), Gui_ui5000 chapter title (two layered copies), Gui_ui1200 loading synopsis (chainsaw.LoadingSynopsisGuiBehavior).
- Pause menu Gui_ui0400-family works through the generic list reader; play time text is a .NET format placeholder ({0:D2}:...).

## Observed 2026-11-29: orientation sources (not yet used)

- Player: sdk.get_managed_singleton("chainsaw.CharacterManager"):getPlayerContextRef():get_Position() -> via.vec3 (example (-256.74, 5.09, 25.97) at the demo start). Enemies: CharacterManager.getEnemyContextRefs().
- Camera yaw/pitch: primary camera GameObject Transform get_AxisZ (used by camera.lua; snaps measured 44.3 degrees with tolerance 1.5).
- Map points: singleton chainsaw.LevelMapDataManager, dictionaries keyed by section id (uint, e.g. 4020000) of List<...>:
  _PointGate (doors; Context chainsaw.GmContextBigDoor etc., IsNaviCut), _PointItem (Context chainsaw.DropItemContext; _SaveInit.ItemID, Count, Position nullable vec3, Static.InitPosition),
  _PointGimmick (Context chainsaw.GimmickContext; Map.MapName, Map.MapPosition), _PointLadder, _PointFile, _PointText (Position, MessageID = area name).
  <CurrentSection>k__BackingField = chainsaw.LevelMapData.Section[] (current area).
  Dictionaries are read through _entries[i].key/value and _count.
- Navigation target: chainsaw.GimmickManager.fireOnChangeNavi(via.GameObject), hooked in nav_probe.lua (not yet observed firing).
- Objective: chainsaw.PurposeManager (singleton): get_CurrPurposeItem() -> chainsaw.gui.PurposeGuiItem (MainPurposeID, Message guid). No position on it.
- Value-type fields (vec3) print as "?" in object_dump; read them with .x/.y/.z.

## Observed 2026-11-29: path finding experiments (unfinished)

- The player body (ch0a0z0_body) has no via.navigation component.
- via.navigation.NavigationSurface.queryPathSync(vec3 from, vec3 to, PathQueryReport) exists; report.get_PathInfo() -> via.navigation.map.PathInfo (get_PathPointCount, getPortalPos(i), calcDistance()).
- A mod-owned GameObject ("RE4AccessNav", via.GameObject.create(System.String)) with a created NavigationSurface reports hasValidMap() = true, but queryPathSync returned false with 0 points (map name not set; Navigation.set_MapName(String) exists).
- Scene AIMap components: on GameObject "AIMap" (2 maps) and "Ch1c0RouteMarker" (1 map) - the latter may be a designer route for chapter 1. Map names not yet read (get_Item(i):get_Name returned nil).
- Ideas: borrow an enemy's NavigationSurface for queries; read the route marker map; set MapName from an existing Navigation component.
- Script: src/lua/re4access/path_probe.lua (removed from the feature list).

## Observed 2026-11-30: navigation maps and the radar

- Scene AIMap components: GameObject "AIMap" (chainsaw.NavigationMapClient) with maps NavMesh_Loc4000 and WayPoint_Loc4000; GameObject "Ch1c0RouteMarker" (chainsaw.Ch1c0DetourWayPointRegister) with Ch1c0WayPoint_Loc40.
- MapHandle.queryClosestNode(vec3) works (from the native plugin; Lua cannot hold NodeInfo: "not a managed object"). NodeInfo is a 32-byte handle returned in a reused scratch object; copy it before the next query.
- NodeInfo.queryLinkToNodes() and queryLinks() return empty lists on both maps (count 0, observed at two start positions). Path finding over these APIs does not work yet; links may live elsewhere (ExtendGraph, LinkArray, section data).
- Physics rays work like REFramework's re4_vr_crosshair.lua: via.physics.System.castRayAsync(CastRayQuery, CastRayResult), FilterInfo group 0, MaskBits 0xFFFFFFFF & ~1, layer 10 (Bullet). Layers 1 (Terrain) and 5 (Damage) did not hit the ground. A synchronous castRay with the player's collider filter hit nothing. Results are ready after one frame (get_Finished), contact Distance via getContactPoint(0):get_field("Distance").

## REFramework setup notes (2026-11-30)

- REFramework's menu key defaults to Insert (REFrameworkConfig_MenuKey_V2=45), which is the NVDA key: NVDA commands toggled the REFramework overlay, and with the overlay open game input can be taken. Changed to 110 (numpad decimal with NumLock on) and REFrameworkConfig_MenuOpen=false in re2_fw_config.txt (edit only with the game closed; REFramework rewrites the file on exit). Backup: re2_fw_config.txt.bak-re4access.
- A release package must ship or document this change for screen reader users.
- Characters at the demo start: chainsaw.CharacterManager.get_CharacterContextDB() holds only the player; the DollNpc and enemy lists are empty. The police escorts are not character contexts (probably event actors).
- The start position is a narrow spot between the police car and a wooden fence; radar: about 1 m on every side except behind-left. Leon could not walk forward between car and fence (observed with injected W and on screenshots).
- scripts/drive.ps1 can drive the game from outside (foreground + SendInput + screenshot); short taps are often missed by reframework:is_key_down, holds of 300 ms work.

## Observed 2026-11-30: the demo's opening route (explored with screenshots)

- The police car stands in a dead end: between the car and a wooden fence (around (-255.7, 6.1, 11.7)) there is no way through; the "doors" 12-22 m away are behind that fence.
- The real path starts north of the car: walk along the lane to about (-258.0, 5.4, 30.0), the path bends left past a wooden cross/signpost to (-254.9, 5.7, 36.4), then (-250.7, 6.3, 44.2) and (-249.7, 6.4, 50.0) near candles on the ground, where the game shows the "Run" tutorial. West of the candles, around (-260, 6.2, 51.4), is a dead end in bushes. The continuation from the candles is not yet known.
- Development remote control (src/lua/re4access/remote.lua, scripts/rc.ps1) drives the game reliably through the plugin's key input; external SendInput (drive.ps1) was often missed.
- Continued 2026-11-30: from the candles (-249.7, 50.0) the path runs east to about (-246.0, 48.6), where a barbed wire blocks it toward an iron gate (wire around (-246.6, 6.4, 49.9), Leon is stopped even crouched; rays pass between the strands, so the radar shows it as free). A stone statue with candles stands just north of it. Guides: "look for a narrower path to the right to bypass the barbed wire and through a sizeable broken gate", later "duck under the rest of the barbed wire" before the house. The bypass path was not found yet.
- remote.lua "walkto x z" drives the auto-walk to a point; it arrived at the candles from 7 m away.

## Observed 2026-11-29: player stance
- CharacterManager:getPlayerContextRef() is a chainsaw.PlayerBaseContext. get_IsCrouch() gives the crouch state (true while crouching); there are also RequestCrouch, OnChangeCrouch (event), requestSwitchCrouch, setCrouch.

## Observed 2026-11-29: attache case, crafting, ammo
- Tabs: the tab bar Gui_ui3030 (chainsaw.ItemWindowTabGuiBehavior) shows all five labels as visible and its <CurrFocusTabElement> does not match the c_tab_list_N order; the content GUI tells the tab: Gui_ui3200 Files, Gui_ui3070 Crafting, Gui_ui3080 Key items & treasures, Gui_ui3004 Items, none of these = Map.
- Selected item: Gui_ui3005 / Gui_ui3080 c_mode/c_caption/m_item and m_caption.
- Crafting: CraftWindowGuiBehavior._ListRootGui._ListGui.<CurrSelectedRecipe> is a chainsaw.ItemCraftRecipe; _RequiredItems = ItemCraftMaterial[] with _ItemID, _RequiredNum.
- Item names: ItemManager.<ItemMessageManager>k__BackingField (not a singleton itself) .getItemNameMsgId(id) -> Guid -> via.gui.message.get. 117600000 Gunpowder, 117606400 Resources (S).
- Ammo: Gui_ui2030 (RemainingBulletGuiBehavior) c_ammo/c_ammo_color/m_num0 loaded, m_num1 spare; readable through scene:findGameObject even when not drawn.
- Item grid: AcGridControlBehavior.<CurrSlotIndex> stayed Row 0 Column 0 while moving; AcItemSlotInfoController._SlotInfoGuiTable holds per-item slot GUIs (_NumText) but no item ids: the selected slot's count is not known yet.

## Observed 2026-11-29: aiming
- PlayerBaseContext: get_IsAiming, get_AimTargetEnemy (the game's own assist target), get_AimAssistType (2 = Snap and Follow), get_IsEnableAimAssist.
- Enemy head: BodyGameObject Transform getJointByName("Head") (joints Spine_0..2, Neck_0, Neck_1, Head). Recorded fight: the stair villager (900 HP) went 900, 570, 471, 141, 0.
- The camera looks along -AxisZ; reframework:is_key_down(Right Ctrl 0xA3) stayed false during the fight (not reliable for aiming state).

## 2026-11-29: navigation meshes from the game files (full game)
- tools/aimap_export (RE-Engine-Lib by kagenocookie) reads the PAK files with the public file list. Campaign maps: natives/stm/_chainsaw/appsystem/navigation/aimap/loc4000|loc4010|loc4011.ainvm.18 (NavMesh) and waypoint/loc40xx.aiwayp.5 (WayPoint, no links in the exported group).
- NavMesh_Loc4000: 1847 triangles, 4272 links (median neighbour distance 0.6 m), x -260..-32, z 0..94: chapter 1 forest and lodge, same coordinates as the demo. Links >= triangle count point into other groups and are dropped. 3 components (1046, 797, 4 triangles).
- A* on triangle centres: start of chapter 1 to the lodge door 130 triangles, 129 m. The mod's pathfind.lua now uses these files (data/nav, deployed to re4access_nav).
- 2026-12-01: the exporter also writes the triangle corners (ContentGroupTriangle.Nodes[i].index1..3 into the main container's Vertices). Every link between two triangles shares exactly two corners (loc4000: 4256 of 4256 links; loc6900: 838 of 838), so the shared edge is the portal. ReeLib's GetNodeCenter multiplies the corner sum by 0.333, not 1/3: the old centres were off by up to 0.25 m at 250 m from the origin; to_nav.py now computes them from the corners.
- Path smoothing: A* over the triangles, the funnel through the portals (exact ends), then turns dropped where a straight line stays on the mesh (sampled every 0.25 m) or bends under 8 degrees; each remaining turn moves 0.35 m (pathfind.AGENT_RADIUS) outward where both sides stay on the mesh. A start or target off the mesh joins through the nearest triangle's centre.
- First version (both portal ends narrowed by 0.35 m) failed in the game, 2026-12-01: most portal ends are open floor (small triangles), short portals shrank to points, and the way to the Crude Charm (-186.6, 10.8, 77.1) had a turn every 10-30 cm; F7 said "walk 1 meters" at every press. Now 8 turns, at least 0.5 m apart.
- Current area: LevelMapDataManager.get_CurrentSection() is an array of LevelMapData.Section (ID, Group); 40510 while the player was in the hunter's lodge. MapManager.get_CurrentPlayerMapSection gave ID -1. Map point dictionaries (_PointGate, _PointItem...) are keyed by section ID * 100 + n (4051000, 4051001), so a point's section is key // 100.
- Objective marker: MapManager._IconBehavior (MapIconGuiBehavior).IconObjectiveHandler.IdentifiersList (List of MapObjectiveIcon); get_identifier() -> GameConditionCollector.StatementMapObjective with get_InGameObjectivePos (vec3), get_MsgID (name: "Escape Route" at (-177.5, 13.5, 68.0) after the lodge basement), get_ObjectiveUniqueKey ("chp0101_0"), get_Enable. PurposeManager.get_CurrPurposeID gives the objective text id (1102).
- GimmickManager.fireOnChangeNavi is the interaction target the player looks at, not the objective.

## Taken items and documents (observed 2026-11-30, full game, hunter's lodge)
- Items: LevelMapData.PointItem.Context (chainsaw.DropItemContext) has _SaveInit and _SaveCur (DropItemContext.SaveData). After pickup _SaveCur.Count is 0 (was 1) and Attr 513. isDeleted stays false.
- The map can list one item twice a few metres apart (two Hunter's Lodge Keys 2.6 m apart, only one changed on pickup).
- Documents: PointFile:get_DocID(). chainsaw.FileManager singleton: getSingleFileData(id).<TitleGuid>k__BackingField -> via.gui.message.get gives the title (DocID 35 "Officer's Badge"); IsOpenedFile(id) / HasReadFile(id) true once obtained. A document point can be inside an examined object (DocID 38 came from the crucifix).
- Examine view with search spots: Gui_ui2230 (chainsaw.DetailSearchGuiBehavior), node main/c_interact/c_icon_move is shown while a spot is under the centre. Clearing GuiMouseCtrl.isMouseFocusSelectItem there made Space do nothing.
- Run-time walls not in the navmesh: gm91_027_00_1 (generic wall) at (-193.3, 10.0, 70.2) on the lodge's upper corridor; GimmickManager.fireOnChangeNavi reports such gimmicks.
