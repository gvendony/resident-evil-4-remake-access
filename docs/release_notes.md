Fixes from the playtest reports.

Downloads:
- RE4Access-Setup-0.1.3.exe: installer. Finds the game in your Steam library and installs REFramework (dinput8.dll) if it is missing.
- RE4Access-0.1.3.zip: the same files. Extract into the game folder, the one with re4.exe.
- SHA256SUMS.txt: checksums.

If you have 0.1.2, press F11 in the game to update; it installs after you close the game.

Changes:
- Grab escape: the knife escape is the attack key (left mouse button or Right Shift), not Space as the mod used to say. The prompt now names the right key, and the automatic grab escape presses Right Shift during a knife escape prompt. The assist also starts on more kinds of grab prompts.
- Hit cues: a short click when a shot hits an enemy, panned toward it, and a low tone with "Enemy down" when one dies. Turn them off with hit_cues in the settings file.
- The previous game session's log is kept as reframework\data\re4access_log_previous.txt, so problems can be reported after restarting the game.

User guide: [English](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.md), [magyar](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.hu.md).
