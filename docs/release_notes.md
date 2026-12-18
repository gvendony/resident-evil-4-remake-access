Fixes for the combat autopilot and god mode. Early preview: these fixes pass the automated tests but have not been tried in play.

Downloads:
- RE4Access-Setup-0.1.7.exe: installer. Finds the game in your Steam library and installs REFramework (dinput8.dll) if it is missing.
- RE4Access-0.1.7.zip: the same files. Extract into the game folder, the one with re4.exe.
- SHA256SUMS.txt: checksums.

To update: press Backspace in the game, go to the Other category and choose Update now; it installs after you close the game. Start the game again afterwards.

Changes:
- Combat autopilot: lets go of every key when it is switched off, the game loses focus, you are grabbed, a menu opens or an error happens, and presses nothing in menus.
- Combat autopilot: a hit is only counted as confirmed when the enemy lost health, a round left the weapon and nothing else was seen hurting it; other cases are reported as uncertain.
- Combat autopilot: waits for the reload to finish, and takes the knife only if no rounds came in within 4 seconds.
- God mode: keeps bought extra health and larger magazines, leaves the knife alone, and no longer logs an error on the title screen.
- Scripts let go of held keys when they are reloaded.
- Auto pick up: no more error on the title screen.

User guide: [English](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.md), [magyar](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.hu.md).
