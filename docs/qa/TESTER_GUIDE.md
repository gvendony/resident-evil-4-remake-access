# Tester guide

This is for players who want to test the RE4 Access mod and report what they find. It is optional: the normal mod works without it, and the normal installer does not contain it.

## What it does

The test system watches the game, sends a few limited, logged keys (walk a step, turn, open the pause menu), and writes a report. It reports what it measured, and says "not verified" when it cannot know, for example whether your screen reader actually spoke a sentence. You are the one who hears that, so your opinion is part of the test.

## Safety

- Everything is off by default. In the game, press Backspace, go to the Other category, switch on "Test bridge". "Test input" is a separate switch, off at the start of every session.
- Emergency stop: numpad Delete. A separate guard program also lets go of every key if the game freezes, the connection drops, or a key is held more than 10 seconds. Pressing W, A, S, D, Space, Escape or an arrow yourself stops the test.
- Nothing is sent to the internet. The test system talks to the game through files in the game folder and never runs commands from the game. It never writes your saves, but make a backup copy of your saves before long runs.
- It never fights, never confirms a menu and never uses items by itself. The autonomous walk (explorer) may open doors and pick up items on the way, so it asks for --allow-walk.

## Install

1. Install the normal mod of the same version first (see the main README).
2. Unzip the tester package. Copy the folder `game` over your game folder (the one with re4.exe). It adds files under reframework\autorun\re4access.
3. Install Python 3 on Windows. Open a terminal in the unzipped folder.
4. If your game is not in the default Steam folder, set the environment variable RE4_GAME_DIR to it, or pass --game-dir.
5. Start the game, switch on "Test bridge" (and "Test input" for movement tests).

## Run

- `python tools\qa\qa.py plan` : shows what would run. Sends nothing.
- `python tools\qa\qa.py run` : the scenarios (targets, a step, a turn, the pause menu). Stand in a safe place with no enemies within 20 meters and menus closed.
- `python tools\qa\qa.py explore --allow-walk` : walks to nearby points by itself, stops when an enemy comes near.
- `python tools\qa\exploratory.py --allow-input --seed 1` : seeded random safe inputs. The same seed repeats the same steps.
- `python tools\qa\qa.py defects` : the problems found so far, in report form.

Reports are written to build\qa-reports (in the unzipped folder: create it if missing). Examples of real reports are in docs\qa\reports in the repository.

## Share your findings

Open an issue on the repository using the "Test report" template. Attach the JSON report. Reports contain the game state (positions, objective name, what the mod said), not your name. Look through the file before sending it. Please also write what you heard from your screen reader and whether anything felt wrong, because the test cannot know that.

A defect is only called Confirmed when it repeated. One-time observations are marked as such.
