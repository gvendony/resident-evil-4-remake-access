# RE4 Access – User Guide

RE4 Access is a screen reader accessibility mod for Resident Evil 4 (the 2023 remake, Steam version). It is made for blind and low-vision players. The mod reads menus, screens and the attache case through your screen reader. It tells you where doors, items and enemies are, and it can walk you to them. Assists that change how the game plays are separate switches, and most of them are off until you turn them on.

This is an early preview (version 0.1.9). It has been played blind from the start of the game through the village and the area after it. Later chapters have not been tested yet. Expect rough edges, and please report what does not work.

## Requirements

- Resident Evil 4 (2023), Steam version, on Windows 10 or 11 (64-bit).
- A screen reader: NVDA is recommended. JAWS and other readers supported by Tolk also work. Without a screen reader the mod speaks with the Windows voice (SAPI).
- A keyboard. The mod is built for keyboard play with the game's default key bindings.

## Installation

The mod comes in two forms. Both contain the same files. Close the game before installing.

### With the installer (recommended)

1. Run RE4Access-Setup-0.1.9.exe.
2. The installer looks for the game in your Steam library. Check the folder it shows; it must be the folder that contains re4.exe. Change it if needed.
3. Finish the installer and start the game from Steam.

The installer also installs REFramework (the mod loader, dinput8.dll) if it is not in the game folder yet. An existing REFramework is left as it is.

### With the zip file

1. Open the game folder. In Steam: right-click Resident Evil 4, then Manage, then Browse local files.
2. Extract everything from RE4Access-0.1.9.zip into that folder, keeping the folder structure. Afterwards the game folder contains dinput8.dll and a reframework folder next to re4.exe.
3. Start the game.

### The first start

When the game starts you hear "RE4 Access loaded". REFramework opens its own overlay menu on the first start; the mod closes it by itself. If the game does not seem to react to the keyboard, press the REFramework menu key (Insert by default) once.

Windows Defender or another antivirus may warn about dinput8.dll; REFramework works by loading into the game. Allow it if you trust the download.

## Basic use

The mod speaks the selected entry of every menu, its value (sliders, switches) and its position, for example "Subtitles, On, 3 of 12". Descriptions are read after a short pause. Screens without a list (brightness, warnings, loading screens) are read when they appear.

In gameplay, the mod announces objectives, subtitles, tutorials, the equipped weapon, health warnings, enemies coming close, and "Blocked" when you walk into an obstacle. When the game sets a new objective, the mod says it together with the distance and direction of its map marker (Announce new objectives, in the Navigation category of the settings menu).

The game's own keys stay the same: W A S D to move, the arrow keys turn the camera, F or Enter to interact, Right Ctrl or the right mouse button to raise the weapon, Right Shift or the left mouse button to shoot, R to reload, Space for the knife, E to crouch, Q for a quick turn, Tab or I for the attache case, V or M for the map, Escape or P for the pause menu.

## Mod keys

Information:

- H: health and ammo of the weapon in hand.
- O: the current objective, and the objective marker's distance and direction.
- F1: read the button hints of the current screen.
- F2: skip a cutscene (when the game allows it).
- F4: obstacle radar: how far the nearest obstacle is in eight directions.
- Control: stop the mod's speech.
- Backspace (in gameplay): the settings menu, see below.

Finding your way:

- F5 and F6: previous and next nearby target (doors, items, objects, ladders, documents), with distance and direction.
- F3: repeat the selected target.
- PageUp and PageDown: change the target category (all, doors, items and so on).
- L: targets in the whole area or in this room only.
- N or F7: navigation assistance. Press once: the camera turns toward the next point of the way, a tone sounds from that direction, and the distance is said. With no target chosen it leads to the game's objective. Hold it: the camera keeps following the way, and the tone rises and settles in the centre as you face it. Let go to stop.
- F8: walk to the selected target automatically; press again to stop. Walking also stops when you press S, A, D or Ctrl. A cart blocking the road is pushed aside on the way.
- K: go back to following the recorded path.
- Comma and Period: turn the camera 45 degrees left or right.
- End: level the camera (look straight ahead).
- Home: move the mouse pointer out of the way if a menu stops responding.

Lists (each list takes the arrow keys, Enter and Escape while it is open):

- U: things to use nearby (doors, locks, ladders, levers, items). Up and Down move, Enter walks you there and says "In position: press F" when the game's prompt shows. Backspace, Escape or U closes. Locks say which key item they need.
- X: item tracker: items, documents and examinable objects around. Enter walks you to the selected one. Escape or X closes.
- Y: enemy list, nearest first. Space selects enemies, Enter hands them to the aim assist and makes the first one the target of N, so you can sneak up on it, Delete clears the selection, Escape or Y closes.

Fighting:

- C: box aim: the camera turns to the nearest wooden crate in sight; raise the weapon and shoot it open.
- Head aim assist and automatic pick-up are switched in the settings menu: with the assist on, the camera follows the head of the enemy closest to the view while you aim; with automatic pick-up on, free items you walk past are picked up and the item screen is closed after its name is read.

Grab escape: when an enemy grabs you, the mod presses the break-free key (Space) for you, which also does the knife escape when the game offers it. This can be turned off in the settings menu (Fighting, Grab escape help).

Auto parry: when the game offers a parry, the mod presses the knife key for you. The knife must not be broken. This can be turned off in the settings menu (Fighting, Auto parry).

Locked gates: when a door or gate did not open for F and you keep walking into it, the mod says that it is locked.

Hit cues: a short click when one of your shots hits an enemy (panned toward it), and a low tone with "Enemy down" when an enemy dies. Turn them off with hit_cues in the settings file.

## Sounds around you

These sounds play in gameplay, from the side the thing is on. To learn them by ear, open the settings menu and run Sound test.

Beacons: every two seconds the nearest key item, item, door, ladder and item hidden in a box within 10 metres each have their own sound, at most three at a time. Things behind you are quieter. Things on another floor are silent.

Breakable boxes: a sharp click comes from the nearest unbroken wooden box, several times a second. A higher click means the box is above the crosshair, a lower one means it is below. The clicks speed up as you get closer to aiming at it and are fastest when you are on target.

Walls: while you move, a tone warns of a wall in your way, higher and faster the closer it is. A soft click marks a wall right beside you, and a thud means you are pressing into a wall.

Bear traps: when an armed bear trap is within 7 metres, the mod says so once with its distance and direction. Within 3 metres a low tone sounds from its side, faster the closer you are. Automatic walking goes round it.

Each of these can be turned off in the Sounds category of the settings menu, where volumes and distances can be changed too.

## The attache case and files

Tab or I opens the case. The tab name is read when it changes (Q and E switch tabs). On the Items tab the selected item, its description and its stats are read. On the Files tab Up and Down choose a file and its whole text is read; A and D turn the pages. Sub-tabs switch with Z and C (Y and C on a German or Hungarian keyboard). Entries not found yet are read as "Not found yet".

Using a key item at a lock: the key item screen says what the lock needs. Space uses the selected item, Escape goes back.

## Updates

About 20 seconds after the game starts, the mod asks GitHub whether a newer version has been released. If there is one, it says "RE4 Access x.y.z is available". Open the settings menu and choose Update now to download it. The mod checks the download against the release's checksums, and the installer runs by itself after you close the game; Windows asks for permission at that point. Update now also checks for an update on demand.

The check sends one request to GitHub (api.github.com) per game start. To turn it off, set check_updates to false in the settings file.

## Settings menu

Press Backspace during gameplay (not in a list, the attache case or an item view) to open the settings menu. It reads each setting as its name, its value, an explanation of what it does, and its place ("3 of 9").

- Up and Down: previous and next setting.
- Page Up and Page Down: previous and next category: Sounds, Speech, Navigation, Fighting, Other.
- Left and Right change the value; Enter and Space do too. Switches go on and off, numbers go up and down in steps, choices go through their options. Actions, such as Sound test and Update now, run with Enter.
- Home and End: first and last setting of the category.
- Backspace closes the menu. Escape also closes it, but the game opens its pause menu on that key. Changes are saved at once.

The sound test, the path tone, the update and the aim and pick-up switches used to have keys (F9, F10, F11, J, 9). They are in the menu now, and those keys are free. A key can still be bound again in the settings file.

## Combat autopilot and god mode

Two assists change the game's rules. Both are off by default.

- Combat autopilot (Backspace menu, Fighting category): the mod aims, shoots, reloads and uses the knife by itself while it is on. It presses nothing in menus or while you are grabbed. When it stops it tells you the shots, the confirmed hits and the uncertain ones.
- God mode (Backspace menu, Other category): you cannot die, your health is refilled, and the gun in your hand stays loaded. The knife can still break.

The mod says when either is switched on or off.

## Settings file

Settings are in the game folder, in reframework\data\re4access_config.json. The file is created at the first start and can be edited with Notepad while the game is closed. Every key can be changed there; an empty value ("") turns a key off. Useful settings:

- sound_cues, sound_volume: sound cues on or off, and their volume (0 to 1).
- read_descriptions: read menu descriptions after the entry.
- announce_blocked: say "Blocked" when walking into an obstacle.
- enemy_cues, enemy_cue_volume: tones for nearby enemies (the three nearest, one after another) and their level (0 to 1).
- hit_cues: hit and kill cues.
- qte_auto: automatic grab escape.
- auto_parry: automatic parry.
- auto_pickup, auto_pickup_close: automatic pick-up and closing the item screen.
- aim_assist_head: the head aim assist (false = off).
- mouse_park_auto: move the mouse pointer aside when a menu opens.
- check_updates, update_key: the update check at start and its key.

The mod writes a log to reframework\data\re4access_log.txt. The log of the previous game session is kept as re4access_log_previous.txt, so a problem can still be reported after restarting the game. Please attach the log when you report a problem.

## Uninstalling

- Installer version: Windows Settings, Apps, RE4 Access, Uninstall. REFramework (dinput8.dll) is kept, because other mods may use it. Delete dinput8.dll from the game folder to remove it too.
- Zip version: delete these from the game folder: reframework\autorun\re4access_main.lua, the folder reframework\autorun\re4access, reframework\plugins\re4access_speech.dll, Tolk.dll, nvdaControllerClient64.dll and SAAPI64.dll in reframework\plugins, and the re4access_ files and folders in reframework\data. Delete dinput8.dll and the reframework folder to remove REFramework as well.

Steam's "Verify integrity of game files" does not remove the mod, because the mod adds files and changes none of the game's own.

## Known limitations

- Tested from the start through the village and the farm after it. Later areas may have screens the mod does not read yet.
- Automatic walking finds paths on the game's navigation meshes, but it can still get stuck at stairs, narrow gaps and scripted doors. Press F8 again and walk a few steps yourself, then retry.
- The aim assist helps most at short and medium range; crowds and fast enemies remain hard.
- A game update can rename what the mod reads. The mod checks this at start and says when something is missing.
- Only the Steam version of the game has been tried.

## Credits and licences

- RE4 Access: MIT License, see LICENSE.txt.
- REFramework by praydog: MIT License.
- Tolk by Davy Kager and contributors: LGPL-3.0. NVDA Controller Client: LGPL-2.1.
- Resident Evil 4 is a trademark of Capcom. This mod is an unofficial fan project and contains no game code or assets.
