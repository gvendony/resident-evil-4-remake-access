# Status

Levels: written, built, installed, observed at runtime, confirmed by the user.

## 2026-11-29

Confirmed by the user in the Chainsaw Demo (REFramework v1.5.9.1 RE4 build):

- Speech through Tolk to NVDA; "RE4 Access loaded" at start.
- First-run setup screen (Gui_ui0430): labels, values, left/right changes, position; Display Language value read from the game's ItemSwitch.
- Brightness screens (Gui_ui0410/0411 via _CurrStep, Gui_ui0412 via marker position), display area (Gui_ui0417, gridSize in percent).
- Dialogs (Gui_ui0210, consent screens Gui_ui0431/0432): message text plus buttons.
- Title screen text, main menu (Gui_ui1010).
- Options (Gui_ui0400): tabs, entries with values and sliders, real item count via ScrollList.get_ItemMax, entry descriptions, group headings in grouped tabs (Camera). Animation twin lists filtered by alpha.
- Mouse parking (auto + Home key) releases menus blocked by a hovering pointer; sometimes needs two presses.
- Ctrl stops the mod's speech (NVDA does not see Ctrl in the game, other NVDA commands work).
- Hot reload: scripts/deploy.ps1 copies Lua while the game runs; the mod reloads itself.

Removed: group jump by calling ScrollList.next() directly; it moved the list without the game's option logic noticing. A safe version would send real arrow key presses. PageUp/PageDown are the game's own page jump in Options.

Also confirmed: subtitles, objectives, tutorials, chapter title, loading screen with START prompt; pause menu; F1 reads button hints with real key names; F2 skips cutscenes; key bindings read from the game.
Camera: the game binds its camera to the arrow keys; the mod adds 45-degree turns (Comma/Period) and level view (End) by sending mouse movement (not yet confirmed by the user).

Orientation plan (user's choices, 2026-11-29): target = game objective marker plus selectable nearby doors/items/interactables; first a key that speaks distance and direction, then a continuous stereo beacon, then turn-to-target, then optional auto-walk (toggleable assist). Data sources found, see game-api.md.

Orientation done so far (confirmed by the user): F6/F5 nearby doors/items/objects/ladders/documents with distance and direction, F3 repeat, F7 face target (holds the game's arrow camera keys; ~3 degrees), Comma/Period 45-degree turns, End level view, "Blocked" when walking into an obstacle. Item names wait for the ItemMessageManager to be captured (the game must show an item name once). Direction is straight-line; path finding is under research (game-api.md).

Next: orientation in gameplay (where am I, doors, items, enemies), inventory, autosave indicator, play time in pause menu.

Open questions:
- Mouse parking: why a second Home press is sometimes needed.
- Home key: verify it is unbound in the game's Key Bindings.

## Known issues found while recording the lodge (2026-11-29)
- Camera level (End) once stopped at pitch 70 (camera looking at the ceiling) after auto-walk; arrow Down fixed it.
- The key-item screen at a locked door read the layout's placeholder text aloud ("WtiWti...", Japanese "あああ"); placeholder texts must be filtered.
- Auto-walk struggles in the narrow lodge rooms (stuck, unstick loops).
- Remote control: the map key (V) did not open the map in the demo before the lodge cutscene (map unlocks there).

## Attache case (checked 2026-11-29)
- Tab or I opens it; Q/E switch the tabs (Key items, Items, Crafting, Files, ...). FILES: sub-tabs Village / Comms on Z and C (Y and C on a Hungarian keyboard); Up/Down choose a file, its whole text is read; A/D turn the pages and the new page is read.
- Gaps: switching tabs does not say the tab name (only FILES is read, from Gui_ui3030); the Items tab reads clutter ("1 of 70", "0 / 10", "x. Money ptas."); crafting rows read the numbers without meaning ("Handgun Ammo x10, 0, +, 1, 5").
- Key room (kitchen): the map's Item point (-180.7, 10.0, 85.8) offered no pickup when standing on it (screenshot: fireplace, stove, table, no item shown). Map item points may stay after the item is gone or hidden; orientation should check whether the item is still there.

## Done 2026-11-29 evening
- Enemies: live enemies from CharacterManager.get_EnemyContextList (HP via get_HitPoint().get_CurrentHitPoint, 0 = dead). Enemies category lists only live enemies (they were labelled Person before). enemies.lua: a low tone per enemy within 15 m each second, panned toward it, lower when behind; "Enemy close" under 5 m (config enemy_cues).
- Auto-walk "Stuck" now says what to do.
## Still open
- Key Bindings menu: say the bound key of each row and "press the key" state (needs the menu open for a GUI probe; the log keeps only 4000 lines).
- Map item points that are empty (key room); ammo of the selected weapon on the Items tab; camera level stopping at pitch 70; auto-walk at stair feet and near bodies.

## Full game (from 2026-11-29)
- The demo project was copied to ..\resident evil demó (git tag demo-final). This folder now targets the full game: C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4 (re4.exe, re_chunk_000.pak + 6 patches, about 58 GB).
- Installed there: REFramework v1.5.9.1 RE4 dinput8.dll (same build as the demo, sha256 473c8e66...), the demo's re2_fw_config.txt (menu key 110, menu closed) and re4access_config.json, and the mod (deploy.ps1 now defaults to the full game).

## Playing blind with the mod (2026-11-30, Claude playing, chapter 1 from the start to "Head for the lake")
Played with scripts/play.ps1 (keys in, the mod's speech out), screenshots only when stuck.
Fixed while playing: auto-walk opens closed doors, no corner cutting at doorways, long stuck check,
keys released after a reload; key item use at a lock is read; "Case closed"; O says the objective
text; weapon change and health announced; enemies behind walls marked; head aim turns to the nearest
visible enemy; lists close with Backspace.
Open:
- The keyboard hook (keycapture.cpp) gets no events inside the game (works in a test program):
  Escape and Enter still reach the game while a list is open. Needs a look with the game restarted.
- Interaction points: the prompt ("F or Enter") only shows from the right spot and facing; a blind
  player cannot find it (lodge basement lock, curtain). Idea: a key that guides to the nearest
  interaction marker (Gui_FloatIcon) left/right/closer until the prompt appears.
- Combat needs quick reactions: the grab prompt ("press repeatedly") and attackers at 1 m.
- Recorded route actions from the demo can be 9 m off in the full game (plank door).
- Treasure grid moves in the key items tab are silent.

## Second play session (2026-11-30 evening): the woods and the village fight
Reached "Fight them off" (the village, about 15 villagers). Died there repeatedly.
Added while playing: grab assist (qte.lua, Space mashed while grabbed, qte_auto), prompt meanings
("F: action, press now", knife escape), auto-walk
crouches under fallen trees and runs when enemies are near, real time instead of os.clock,
stuck = no progress toward the target, line of sight from head height, map names now read
(village NavMesh_Loc4300 loads), first aid spray found and used through the case reader.
Open:
- The village fight against many villagers is hard. Ideas: pick up ammo and herbs during the
  fight, retreat into a house, run circles.
- With no marker during "Fight them off", F8 has no target.
