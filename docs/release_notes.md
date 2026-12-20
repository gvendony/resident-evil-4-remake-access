NVDA commands work in the game again, auto parry, and help at locked gates and a blocked road. Early preview: these changes pass the automated tests, but only some of them have been tried in the game.

Downloads:
- RE4Access-Setup-0.1.9.exe: installer. Finds the game in your Steam library and installs REFramework (dinput8.dll) if it is missing.
- RE4Access-0.1.9.zip: the same files. Extract into the game folder, the one with re4.exe.
- SHA256SUMS.txt: checksums.

To update: press Backspace in the game, go to the Other category and choose Update now (on 0.1.4 or older: press F11); it installs after you close the game. Start the game again afterwards.

Changes:
- NVDA commands did not work while the game had focus; the mod's keyboard hook caused it and has been removed.
- Auto parry: presses the knife key when the game offers a parry (Fighting category in the settings menu; not yet tried in a fight).
- Automatic walking pushes the road-blocking cart aside (not yet tried in the game; pushing it by hand this way works).
- A door or gate that did not open is now said to be locked.
- Climb, vault and drop prompts are spoken every time they appear, and automatic walking uses them.
- At a closed gate, automatic walking names a nearby lever or windmill drive.
- A menu entry is spoken again when the menu is closed and reopened.
- Settings menu: Page Up and Page Down no longer switch the target finder's categories too.
- Grab escape help no longer presses Space into the settings menu.

User guide: [English](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.md), [magyar](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.hu.md).
