# RE4 Access

A screen reader accessibility mod for Resident Evil 4 (2023 remake, Steam), for blind and low-vision players.

The mod reads menus, screens, subtitles, objectives and the attache case through NVDA, JAWS or other screen readers (Windows SAPI as a fallback). It announces nearby doors, items and enemies with distance and direction, plays positional sound cues, and can walk the player to a chosen target along the game's navigation meshes. Assists that change the rules (head aim assist) are separate switches and are off by default.

Status: early preview, version 0.1.9. Played blind from the start of the game through the village and the farm after it.

## Download and install

Get the latest release from the [Releases page](https://github.com/gvendony/resident-evil-4-remake-access/releases):

- RE4Access-Setup-x.y.z.exe: installer. It finds the game in your Steam library and installs REFramework too if it is missing.
- RE4Access-x.y.z.zip: the same files; extract into the game folder (the folder with re4.exe).

Read the user guide for installation, keys and settings:

- [User guide (English)](docs/USER_GUIDE.md)
- [Használati útmutató (magyar)](docs/USER_GUIDE.hu.md)

## How it works

- Loader: [REFramework](https://github.com/praydog/REFramework) by praydog (dinput8.dll in the game folder), v1.5.9.1 RE4 build.
- Speech and sound: a small REFramework plugin (C++) that talks to the screen reader through Tolk, plays sound cues through XAudio2, sends keyboard and mouse input, and finds paths on navigation meshes.
- Logic: Lua scripts in `reframework/autorun/re4access/`.

## Repository

- `src/plugin/` native plugin (C++, CMake).
- `src/lua/` Lua scripts.
- `data/nav/` navigation meshes converted from the game's AI map files by `tools/aimap_export`; `data/routes/` recorded routes.
- `tests/` Lua unit tests with a mock of the game API (`scripts/check.ps1` builds and runs everything).
- `docs/` user guides, discovered game API (`game-api.md`) and development status.
- `installer/` Inno Setup script; `scripts/package.ps1` builds the zip and the installer.

## Testing and feedback

Players who want to test the mod and share their opinion can use the optional test system (`src/lua/re4access/qa`, `tools/qa`): it watches the game, sends a few limited and logged keys, and writes reports that say what was measured and what could not be verified. It is not part of the normal installer. See `docs/qa/TESTER_GUIDE.md` (Hungarian: `TESTER_GUIDE.hu.md`), build the tester package with `scripts/package_tester.ps1`, and report with the "Test report" issue template. Real example reports are in `docs/qa/reports`.

Building: Visual Studio Build Tools (x64) with CMake, then `powershell -ExecutionPolicy Bypass -File scripts\package.ps1`. Inno Setup 6 is needed for the installer.

This repository contains no game code or assets.

## Licences

- RE4 Access: MIT, see [LICENSE](LICENSE).
- REFramework: MIT, praydog.
- Tolk: LGPL-3.0, Davy Kager and contributors. NVDA Controller Client: LGPL-2.1.
- Lua 5.4 (used by the tests): MIT.
- Resident Evil 4 is a trademark of Capcom. This is an unofficial fan project.
