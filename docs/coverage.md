# Feature coverage

What of the game is accessible, by feature. States: done (confirmed by the
user in the game), partial, untested (written, not tried in the game), open
(not started). Updated 2026-11-30.

## Menus and screens
- Title, main menu, options, first-run setup, brightness, consent dialogs: done.
- Pause menu: done. Key Bindings rows (bound key, "press a key" state): partial.
- Difficulty selection descriptions: partial (not read when the selection changes).
- Loading screens and tips, chapter titles: done.
- Death / continue screen: open (not seen yet).
- Chapter results screen: open.
- Save and load (typewriter): open.

## Story
- Subtitles, objectives, tutorials: done. Cutscene skip (F2): done.
- Files: reading in the attache case: done. Document points named by title: untested.
- QTE prompts (dodge, mash): partial (prompts read; mash key unknown).

## Inventory
- Attache case tabs, items, empty slots: done. Crafting with materials: done.
- Rearranging and rotating items in the case: open.
- Key items used at locks: partial (lock screen read, placeholders filtered).
- Map tab: open (only the tab name).
- Charms, treasures and combining gems: open.

## Merchant
- Buy, sell, upgrade, tune-up, treasure sale, spinel trades, requests list: open.

## Navigation
- Nearby doors, items, objects, ladders, documents, people, enemies (F5/F6, categories): done.
- Objective marker (O), recorded routes (K, beeps): done.
- Path finding on the game's navigation meshes, auto-walk (F8, N): partial
  (stairs, run-time walls; blocked places are remembered and avoided).
- Item list (X): untested in its final form (room only, taken items hidden).
- Moving between areas (map names): partial (village fallback only).

## Combat
- Enemy cues (tones, "Enemy close"): done. Ammo (H): done.
- Head aim assist (J): untested. Enemy target list (Y): untested.
- Box aim (C), knife and gun: untested.
- Weapon switching by number keys: game's own (not announced): open.
- Health: open (no key yet).

## Puzzles and set pieces
- Examine view: turning objects, search spots (Space): done.
- Lake boat, shooting gallery, Ashley commands, puzzles (church, lithographs,
  clock, ...): open.

## Development workflow
- scripts/check.ps1: build, Lua syntax, tests (tests/run.lua with the
  REFramework mocks in tests/mock.lua), data files. Runs before every commit
  (.githooks/pre-commit, core.hooksPath).
- scripts/ship.ps1 -Message "...": check, deploy, commit.
- In-game self test (selftest.lua): checks the game API the mod reads,
  writes reframework/data/re4access_selftest.txt after each load.
