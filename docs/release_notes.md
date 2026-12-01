The mod can now update itself from GitHub.

Downloads:
- RE4Access-Setup-0.1.2.exe: installer. Finds the game in your Steam library and installs REFramework (dinput8.dll) if it is missing.
- RE4Access-0.1.2.zip: the same files. Extract into the game folder, the one with re4.exe.
- SHA256SUMS.txt: checksums.

New:
- Updates from GitHub. About 20 seconds after the game starts, the mod checks for a newer release and says "RE4 Access x.y.z is available". Press F11 to download it. The download is checked against the release's checksums, and the installer runs by itself after you close the game (Windows may ask for permission then). F11 also checks for an update on demand. To turn the check off, set check_updates to false in reframework\data\re4access_config.json.

This version has to be installed by hand once; later versions can come through F11.

From 0.1.1: path guidance beeps work only on the level their route was recorded on, and they are off by default (F10).

User guide: [English](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.md), [magyar](https://github.com/gvendony/resident-evil-4-remake-access/blob/main/docs/USER_GUIDE.hu.md). Please report problems in Issues or in the forum thread, and attach reframework\data\re4access_log.txt.
