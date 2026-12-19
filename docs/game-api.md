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

## Observed 2026-12-18: the player's own NavigationSurface answers (full game)

- In the full game (chapter 1, village, near (-187, 6.6, 92)) the player body (ch0a0z0_body, from chainsaw.CharacterManager.getPlayerContextRef():get_BodyGameObject) does have a via.navigation.NavigationSurface. This replaces the demo note above ("no via.navigation component").
- queryPathSync(vec3, vec3, PathQueryReport) returns true for goals on the mesh; goals in walls or forest return false with 0 nodes. Observed up to 100 m: 32 / 60 / 111 / 194 polygons for goals 10 / 25 / 50 / 100 m along the exported mesh's own path.
- PathInfo here is read as polygons: getNodeCount(), getNode(i), node:getGlobalVertexCount() / getGlobalVertex(k), get_Pos, get_Attribute (bit 32 = low passage, from the RE4-Access mod; not checked here). The path goes through the middle of the edge each polygon shares with the next (pathfind.live_find).
- Unsmoothed, that path is 12-30 % longer than the exported mesh's funnel-smoothed path (14.2 vs 10.9 m, 30.1 vs 25.6, 57.8 vs 50.7, 116.2 vs 102.8). So pathfind.find uses the exported mesh first and the live query only when it has no data for the place.
- Source of the technique: github.com/Mmaslo1/RE4-Access (lua/RE4Access/route.lua). It also uses synchronous castRay with the player's CharacterController filter (layer 2, mask 788, group 12) for walls; not tried here yet (see the ray notes above: our synchronous castRay hit nothing with another filter).
- Probe: live_nav_probe.lua (debug_probe only).

## Observed 2026-12-18: synchronous rays work in the full game

- via.physics.System.castRay (synchronous, results at once) with the player's CharacterController filter (group 12, MaskBits 788, layer 2, as the RE4-Access mod uses) hit the ground 1.82 m below a point 1.8 m above the player (village, (-187.2, 6.6, 92.2)), and walls 0.6 m, 1.22 m and 2.71 m away at knee (0.55) and chest (1.35) height. This replaces the demo note that a synchronous castRay hit nothing.
- The radar's filter (group 0, every bit but the player's, layer 10) gives the same ground, but sees more: props such as sm31_522_00 and EnvironmentOptimPropCol_204 that the player filter ignores. The player filter reports static terrain and walls only (st40_*), which is what really blocks the player's body.
- Probe: sync_ray_probe.lua (debug_probe only). Not yet used by the walker or radar.
- 2026-12-18: radar.wall_ray (synchronous, player filter) now serves walls.lua and autowalk.lua; async radar.start_ray stays for enemies, box_aim and route. The game frees the query objects now and then ("not a managed object" at setRay): radar rebuilds them and retries once, and falls back to async rays if that fails too. In play: no failure after the rebuild fix, "synchronous wall rays in use" logged.

## Observed 2026-12-19: which GmWoodBox can a shot reach

- chainsaw.GmWoodBox (parent GmWoodBoxBase) has _BreakLevel (1: 141 boxes, 2: 13, 3: 9 in the village scene), _ObjBefore (whole box), _ObjAfter (pieces); all boxes carry the same components, so type and level do not tell which one is a real, solid crate.
- Ray test, in a house, 14 boxes within 4 m: a ray from head height through the box centre (bullet filter: group 0, all bits but the player's, layer 10) hit the box's own collider, a GameObject named "Before" whose parent is the box object, for only ONE box. For the others it passed through to the wall behind (st40_510) or hit a prop (EnvironmentOptimPropCol_*, parent HideProps) or missed. These boxes are not solid where the mod believed they were.
- box_aim.lua now keeps only boxes whose first ray hit is the box's own child, within 0.8 m of the centre (radar.probe_ray). Same room: 27 boxes, 4 solid and in reach, 23 rejected.
- Not yet explained: eight pistol shots and the knife at that solid crate (aim assist on target within 1 degree) did not break it. From the aim camera (over the shoulder) the forward ray's first hit was a "HideProps" collider at the crate's position, 2.7 m away. A different standing place may be needed; box_watch.lua (debug_probe) logs every box that breaks.
- 2026-12-19, second box: gm31_522_00_0 (level 1, with a RigidBodySet, unlike the crate before it), picked by C as a solid box (5 of 27 solid), camera on target within 1.2 degrees, pistol shots from 4.4 m with Right Control held: box_watch logged "BROKE ... level 1" within a second. So the filter picks boxes that really break. The crate gm51_503_20 (level 1, no RigidBodySet) did not break after 12 shots and a knife attempt; its first ray hit from the aim camera was a HideProps collider.
- 2026-12-19 survey of the 163 GmWoodBox of one village scene: level 1 fixed 139 (no RigidBodySet), level 1 with RigidBodySet 2, level 2 fixed 13, level 3 fixed 9. The one rigid box that could be reached broke from 3 pistol shots. Fixed ones did not break: gm51_503_20 (crate, 12 shots, knife), gm51_504_10 (a barrel lying against a wall; shots from 1.0 m and 6.6 m, 4 each; knife 3 slashes). Not tried: level 2 and 3 boxes, the second rigid box (upstairs, y 10.0), fixed boxes outside the house. box_aim now leads with a rigid box when one is in reach.
- 2026-12-19, upstairs: the second rigid box (gm31_522_00_0, y 10.0) broke from pistol shots at 5.2 m; the mod itself said "Box broken", box_watch logged BROKE. Rigid boxes: 2 of 2 broke; fixed boxes: 0 of 3 kinds. The route there needed no connection: pathfind.find led from the ground floor to the upper corridor (36 m) and autowalk followed it. The box's own collider can be hit up to ~0.9 m before the centre (it is deep), so box_aim accepts the own-collider hit anywhere up to 1 m past the centre; the stricter +-0.8 m test had rejected this box.
- 2026-12-19, more fixed boxes: gm24_501_00_0 (level 3, upstairs at (-194.5,10.3,77.0), solid from 2.6 m) did not break from 5 pistol shots with the aim assist within 1.2 degrees; the level 2 box gm30_519 (-184.0,10.8,70.6) was not solid from its standing place (0 solid in reach). No box outside the house was solid: the scan found no solid box more than 30 m from the house, so the physics is probably not loaded there; outdoor boxes remain untested. Score so far: rigid boxes 2 of 2 broke; fixed boxes (levels 1 and 3, crates and a barrel) 0 of 4 kinds.

## Observed 2026-12-19: shots through a wall

- Upstairs in the lodge the combat autopilot shot about 20 times at an enemy it counted as in sight ("shot missed, no damage seen at 4.9 m, 0.05 m off", "target skipped after 3 misses", then engaged again). Replaying the geometry (player (-184.3,10.0,71.2), the enemy's head (-187.5,11.65,74.0)): a bullet-filter ray hits stage geometry "st40_510" at 2.0 m, 2.3 m before the enemy.
- Cause: enemies.lua cast its line-of-sight ray only up to 1.5 m short of the enemy and then ignored hits in the last 1.0 m, so a wall less than 2.5 m from the enemy never counted.
- Now enemies.update_los casts a synchronous ray (radar.probe_ray) from head height to the enemy's head and counts the enemy as hidden when the first hit is stage geometry (name st<digits>) or a door (gm80...). Bushes and props do not block. Enemies farther than 30 m: unknown (nil). Without physics the old asynchronous rays are used.
- Not yet seen live: an alive enemy in the open (must stay visible) and one behind a wall within 30 m (must be hidden). The two living enemies were 100 m away.
- 2026-12-19, live fight in the forest west of the village (player (-111.7,5.5,30.2)): of three enemies 15-35 m away, one stood behind stage geometry (first hit st40_504_00 at 13.3 m, visible=false) and one behind a fallen tree trunk ("OptimizedPropsRoot" at 1.4 m; first rule let props through, shots at it all missed). Rule now: anything solid before the enemy except characters ("ch<digit>...") and the last 0.5 m blocks. After that the autopilot did not shoot at the trunk, the walker went round it, and the shots at the same enemy hit (5 of 6 hit, "Enemy down"). Props named HideProps / OptimizedPropsRoot do stop bullets.
- autowalk stops ("Stopped") when the autopilot presses Right Shift, because autowalk counts any physical Right Shift as the user taking over; during a fight the walk ends at the first shot.

## Observed 2026-12-19: sneaking up on enemies (first attempts)

- Enemy awareness: chainsaw.Ch1c0z0Context get_TargetFindState: 0 unaware, 1 noticed something, 2 has found the player (get_TargetFinding goes true). Facing: enemy:get_BodyGameObject():get_Transform():get_AxisZ() (x, z). Idle enemies stand still and keep their facing (yaw 87, 151 over several samples). Other getters: get_TargetAttention, get_TargetLost, get_WatchDirection (zero on idle ones), get_IsStunModeExecuted, get_Direction (a value type, not a vec3).
- Attempt 1 (autowalk to a point 8 m behind an idle enemy, then on): the walk's route came at the enemy from the side; at 5 m the enemy noticed and attacked ("parry" prompt).
- Attempt 2 (crouched with E, autowalk with autowalk_run off, approaching from directly behind): findState 0 -> 1 at 2.3 m, -> 2 at 1.6 m; the enemy turned and grabbed Leon before any stealth prompt appeared. autowalk says "Standing" at arrival, so it ends the crouch.
- No stealth-kill prompt was seen. Not yet known: the distance and key at which the game offers the stealth kill or the stun and kick, and how slow the approach must be. Combat autopilot and autowalk_run were put back (true) afterwards.

## Observed 2026-12-19: bear traps (chainsaw.GmLegHoldTrap)

- The examine list shows a bear trap only as "Object" (it carries GmLegHoldTrap, InteractHolder and EmShellCh1c0z0LegHoldTrapExtraGenerator, name gm84_515_00_0_トラばさみ). The player stepped in one at (-76.1, 4.9, 35.8) at 04:09, "Damn it".
- Component fields: _Routine and _Rno give the state. CORRECTION 04:30: _Routine 4 / _Rno 1 traps are NOT armed: get_IsHide is true, the object is not drawn and not updated (dormant, probably shown by a later event). Holding F 1.6 s next to one, and knife slashes, did nothing; stepping on its spot did not spring it. Sprung: _Routine 3, _Rno 2 (names with 【閉】, and the one stepped in; its IsMoveSelf was true). Enemy-side traps ("ガナード用"): _Routine 0, _Rno 2. 12 in the scene in total.
- traps.lua (config trap_cues) warns by speech within 7 m, ticks within 3 m, and blocks the path around armed traps. Scan logged "traps: 12 bear traps in the scene, 4 armed". Not yet tested live near an armed trap.
- InteractHolder of a trap has two triggers: InteractTriggerAreaHit and InteractTriggerKey (KeyHoldDownSec 1.0, RangeSize 0.785 rad, CheckGround true). So a visible trap is probably disarmed by holding the interact key for 1 s while facing it. Not yet seen live: no visible armed trap was found (all 5 enemy-side ones are routine 0 / rno 2, drawn; the 4 village ones are hidden).

## Observed 2026-12-19: objective announcement

- After the village fight: subtitles "Look for a large windmill", "Head for the lake", "Map Updated", "Open Map". The objective HUD text (Gui_ui2170) read "Head for the lake" and the objective map marker was one: Objective:chp0101_3 "Lakeside Cabin" at about (255, -142), 297 m away.
- objective_watch.lua compares text plus marker keys and positions once a second (settling 1.5 s) and speaks "New objective: <text>. <marker, distance, direction, path>". The first objective seen after loading is the baseline, not announced. Tested live only for the sentence; the change detection has not yet fired on a real new objective.

## Observed 2026-12-19: auto-walk to the Lakeside Cabin stopped at the area edge

- The exported mesh route to a faraway target ends at the loaded mesh's triangle nearest to it. Here that was a dead-end pocket at (33, 1.2, -5) (rock wall ahead), 261 m from the cabin; the real way out of the village was elsewhere. NavMesh_Loc4310 holds the cabin; 4300, 4700 and 4710 lie between. Only 4000, 4010 and 4300 are loaded in the scene, and the exported route searches only the player's own mesh.
- The game's own queryPathSync from the player body: no path to the cabin (262 m) or to points 60+ m away (nodes 0, result false), but live paths of 42-72 m to points up to about 40 m away (straight line) in mesh 4300 worked. So the streamed navigation mesh reaches about 40 m.
- pathfind.find now, when the exported route ends more than 10 m short of the target, tries up to 8 stepping stones (loaded mesh points 12-40 m from the player, at least 15 m closer to the target) with the live query and returns the first live path (log "pathfind: live hop to ..."). The walk re-plans every 2 m, so it follows the real way as more mesh streams in.
- Live test: the walk went from (33, -5) back west and south to about (22, 1.4, -20) and was then "Blocked" at (22.9, 1.5, -21.2): a wooden fence across the way (screenshot). The live path crosses it, so it is probably a vault or climb point; auto-walk has no handling for that yet.
- 2026-12-19: one physical F8 press started auto-walk and stopped it again in the same second (log: start, "Stopped", repeated). A synthetic single tap did not do this. Auto-walk now needs the key to have been up 0.25 s before a new press counts (key repeat or a flickering read while held was the suspect; not reproduced).
