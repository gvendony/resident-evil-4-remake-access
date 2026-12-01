First public preview of RE4 Access, a screen reader accessibility mod for Resident Evil 4 (2023, Steam).

Downloads:
- RE4Access-Setup-0.1.exe: installer. Finds the game in your Steam library and installs REFramework (dinput8.dll) if it is missing.
- RE4Access-0.1.zip: the same files. Extract into the game folder, the one with re4.exe.
- SHA256SUMS.txt: checksums.

Read the user guide before playing: [English](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.md), [magyar](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.hu.md). The guide is also installed in the RE4Access folder of the game.

What it does:
- Reads menus, settings, screens, subtitles, objectives, tutorials, button hints and the attache case (items, files) through NVDA, JAWS or SAPI.
- Nearby doors, items, objects and enemies with distance and direction; sound cues; obstacle radar.
- Lists of things to use (U), items (X) and enemies (Y); auto-walk to a chosen target on the game's navigation meshes (F8).
- Automatic item pick-up and grab escape (on by default, switchable).
- Optional assist, off by default: head aim assist (J).

Known limitations: tested from the start through the village and the farm after it; later areas are untested. Auto-walk can still get stuck at stairs and narrow gaps. Only the Steam version has been tried. Please report problems in Issues and attach reframework\data\re4access_log.txt.
