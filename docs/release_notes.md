Bear trap warnings, spoken new objectives, and fixes for box aim, walls and walking. Early preview: these changes pass the automated tests, but only some of them have been tried in the game.

Downloads:
- RE4Access-Setup-0.1.8.exe: installer. Finds the game in your Steam library and installs REFramework (dinput8.dll) if it is missing.
- RE4Access-0.1.8.zip: the same files. Extract into the game folder, the one with re4.exe.
- SHA256SUMS.txt: checksums.

To update: press Backspace in the game, go to the Other category and choose Update now (on 0.1.4 or older: press F11); it installs after you close the game. Start the game again afterwards.

Changes:
- Bear traps: a spoken warning with distance and direction, a tone when close, and automatic walking goes round them.
- A new objective is announced as soon as the game sets it, with the distance and direction of its map marker.
- Box aim (C): picks only boxes that a shot can actually reach.
- Enemies behind walls and closed doors are no longer treated as being in line of sight.
- Walls and automatic walking: better obstacle detection.
- Path finding: when the stored map of an area ends in a dead end, the game's own navigation is asked for the way on.
- F8: one press no longer starts and stops walking at once.

User guide: [English](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.md), [magyar](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.hu.md).
