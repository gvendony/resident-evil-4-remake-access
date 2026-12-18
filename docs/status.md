# Status

## Audit 2026-12-05 (existing project, nothing changed during the audit)

Architecture (kept as it is):
- Loader: REFramework v1.5.9.1 RE4 build (dinput8.dll). Game: full RE4 remake (re4.exe); the demo lives in a separate folder with git tag demo-final.
- Native plugin (C++, CMake, src/plugin): speech through Tolk to NVDA (SAPI fallback), XAudio2 sound cues with WAV override, keyboard and mouse input, low-level hook for the physical keys, navmesh path finding (pathfind.cpp), GitHub updater.
- Lua (src/lua): 34 feature modules listed in features.lua, hot reload from re4access_main.lua. Debug-only modules load only with debug_probe. The test system (src/lua/re4access/qa, tools/qa, docs/qa) is loaded through local_features.lua and is not part of the player release; see docs/qa/TESTER_GUIDE.md.
- Data: data/nav (53 navigation meshes exported from the game's AI map files by tools/aimap_export), data/routes (chapter 1 route), assets/sounds (CC0 cues).
- There is no Python application and no socket or pipe. The speech and sound run inside the game process through the plugin; dev_link.lua and remote.lua (debug only) give a file-based remote control used by scripts/rc.ps1, drive.ps1, play.ps1 and say.ps1. Python appears only in the build tools (to_nav.py, md2html.py). The plan's Python/IPC suggestion is not needed; no new architecture is introduced.
- Language: the mod speaks English (user decision, 2026-11-28); the user guide exists in English and Hungarian.

Implemented (see coverage.md for the per-feature state): menus, options, pause, case, crafting, files, subtitles, objectives, tutorials, QTE prompts, F-key orientation lists, objective marker, radar, wall tones, beacons, path finding on the real navmeshes, auto-walk, navigation key N (tone, objective fallback, hold to follow), enemy tones, hit cues, ammo and health keys, grab and knife escape, auto pick-up, settings menu, updater, installer.
Partial: key bindings menu, difficulty descriptions, area changes, key items at locks, enemy target list, box aim, head aim assist.
Open: death and results screens, save at the typewriter, merchant, case rearranging, map tab, charms and treasures, weapon switch announcement, lake boat, shooting gallery, Ashley commands and position, puzzles, chapters after the village and farm (never played blind).
Known problems: village fight against many villagers is lethal; keyboard hook (keycapture.cpp) gets no events inside the game; recorded route actions can be off in the full game; auto-walk in narrow rooms; navmesh links in memory are unreadable (the exported files are used instead).
Tests: scripts/check.ps1 (build, Lua syntax, tests/run.lua with REFramework mocks, JSON data). Result of this audit: 85 tests passed, 0 failed (run with -NoBuild; the plugin build was not run). Unit-tested means against mocks only; everything that touches the running game is verified only by the user's or my play sessions, as noted per feature below.
Dependencies: Visual Studio 2022 Build Tools with CMake, Tolk, NVDA controller client, Lua 5.4 (tests), Inno Setup 6 (installer), RE-Engine-Lib (exporter), the game's PAK files.

Next steps, in order: (1) Ashley: position, distance, state, and a key for her; she is the biggest gap for chapters 2 and later. (2) Death/continue and results screens, typewriter save and merchant menus, because a blind player cannot get past them. (3) Weapon switching and healing announcements. (4) Puzzle and set-piece support (lake boat, church, shooting gallery). (5) Keep playing chapter by chapter and fix what breaks.

## History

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
- 2026-12-01: paths are pulled tight through the navmesh triangles' shared edges, turns 0.35 m out from corners; auto-walk and the F7 turn stop at each turn instead of cutting it. First version gave a turn every 10-30 cm (fixed). To check in the game: lodge corridor to the Crude Charm.
- 2026-12-01: auto-walk ignored the user's W (it holds W itself): the plugin's physical_key_down (low-level hook, injected keys excluded) now stops it on W or Shift. Needs the new plugin DLL (game closed).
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

## 2026-12-18

- Fixed: beacons and the enemy state probe logged "attempt to index a nil value" after quitting to the title screen (no player there). Unit-tested only.
- To check in the game: box aim and the box beacon (last session 2026-12-10 ended right after aiming at a box; whether it broke is not in the log).
