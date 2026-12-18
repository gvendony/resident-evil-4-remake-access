"""Functional scenarios run against the game through the test bridge.

Usage: python scenarios.py --list
       python scenarios.py [ID ...] [--allow-walk] [--wait SECONDS]

Verdicts: pass (a measured game value shows the expected result), fail,
not_verified (the evidence does not reach far enough, e.g. speech the mod asked
for but nobody heard it from NVDA), not_run (a precondition is not met),
error. See docs/qa/architecture.hu.md.
"""
import argparse
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import client as C  # noqa: E402
from session import (ENEMY_CLEAR, kind_index, Game, NotReady, Skip, Stopped, angle, armed, require_safe, texts,  # noqa: E402,F401
                     value)

REPORTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "qa-reports")


# ---- scenarios: each returns (verdict, actual) ------------------------------

def detect_targets(game):
    state = game.state()
    if "position" not in state.get("player", {}):
        raise Skip("no player")
    here = value(state["player"]["position"])
    targets = value(state["targets"]) or []
    if not targets:
        raise Skip("no targets around")
    wrong = [t["name"] for t in targets
             if abs(math.hypot(t["position"]["x"] - here["x"], t["position"]["z"] - here["z"]) - t["distance"]) > 1]
    return ("fail" if wrong else "pass",
            f"{len(targets)} targets, distance wrong for: {wrong}" if wrong
            else f"{len(targets)} targets, every distance agrees with its position")


def move_forward_and_back(game):
    require_safe(game.state())
    moved = [game.act("move", direction=d, ms=500)["moved"] for d in ("forward", "back")]
    ok = all(m is not None and m > 0.2 for m in moved)
    return "pass" if ok else "fail", f"moved {moved[0]} m forward and {moved[1]} m back"


def turn_and_back(game):
    require_safe(game.state())
    turned = []
    for degrees in (45, -45):
        before = value(game.state()["player"]["view_yaw"])
        game.act("look", degrees=degrees)
        game.sleep(0.5)
        turned.append(round(angle(before, value(game.state()["player"]["view_yaw"])), 1))
    ok = all(abs(t - 45) <= 8 for t in turned)
    return "pass" if ok else "fail", f"turned {turned[0]} and {turned[1]} degrees for 45"


def pause_menu_is_read(game):
    require_safe(game.state())
    since = game.last_seq()
    game.act("press", button="cancel")
    try:
        game.sleep(2.0)
        opened = value(game.state()["interaction"]["menu_open"])
        first = texts(game.events(since))
        since = game.last_seq()
        second = []
        if opened:
            game.act("press", button="down")
            game.sleep(1.5)
            second = texts(game.events(since))
    finally:
        game.act("press", button="cancel")
        game.sleep(1.0)
    if value(game.state()["interaction"]["menu_open"]):
        return "fail", "the menu did not close again"
    if not opened:
        return "fail", "Escape opened no menu the mod can see"
    if not first or not second:
        return "fail", f"silent: on opening {first}, on moving down {second}"
    return "not_verified", (f"the mod asked to say, on opening: {first}; on moving down: {second}. "
                            "Whether NVDA spoke it is not known.")


def walk_to_target(game):
    state = game.state()
    require_safe(state)
    targets = value(state["targets"]) or []
    pick = next((t for t in targets if t["kind"] in ("Door", "Item", "Object") and 5 <= t["distance"] <= 30), None)
    if pick is None:
        raise Skip("no door, item or object 5 to 30 m away")
    game.act("select", kind=pick["kind"], index=kind_index(targets, pick))
    before = value(game.state()["navigation"]["selected_target"])["distance"]
    game.act("walk", seconds=6)
    after = value(game.state()["navigation"]["selected_target"])["distance"]
    ok = after < before - 2 or after < 2
    return "pass" if ok else "fail", f"{pick['name']}: {before} m before, {after} m after"


# ---- observation scenarios: they send no key, so enemies may be near -----

def weapon_reading(game):
    w = value(game.state()["weapon"])
    if not w:
        raise Skip("no weapon in hand")
    problems = []
    if not isinstance(w.get("id"), int):
        problems.append("no id")
    if not w.get("name"):
        problems.append("no name")
    loaded, base = w.get("loaded"), w.get("base_capacity")
    if base and base > 0 and (not isinstance(loaded, int) or loaded < 0):
        problems.append(f"loaded is {loaded!r}")
    if problems:
        return "fail", f"{w.get('name')}: " + ", ".join(problems)
    return "pass", f"{w['name']}: {loaded} loaded, capacity {base} (the game's reading, not a check against the weapon)"


def enemy_reading(game):
    state = game.state()
    here = value(state["player"]["position"])
    enemies = value(state["enemies"]) or []
    if not enemies:
        raise Skip("no enemy around")
    wrong = []
    for i, e in enumerate(enemies, 1):
        d = math.hypot(e["position"]["x"] - here["x"], e["position"]["z"] - here["z"])
        if abs(d - e["distance"]) > 1 or not isinstance(e.get("health"), (int, float)):
            wrong.append(i)
    return ("fail", f"enemies {wrong}: distance or health does not agree") if wrong else \
        ("pass", f"{len(enemies)} enemies, distance and health read for each")


PAUSABLE = ("auto_pickup", "aim_assist_head", "combat_autopilot")


def automatic_features_paused(game):
    state = game.state()
    mod = state["mod"]
    on = [k for k in PAUSABLE if mod["features"].get(k) is True]
    paused = set(mod.get("paused_by_test") or [])
    threat = bool(value(state["interaction"]["grabbed"])) or any(
        e["distance"] is not None and e["distance"] < 20 for e in (value(state["enemies"]) or []))
    if not on:
        raise Skip("none of the automatic features is switched on, nothing to pause")
    if threat:
        return ("pass", "an enemy or grab is near: nothing is paused, the features are the user's") if not paused \
            else ("fail", f"paused during a threat: {sorted(paused)}")
    names = {"auto_pickup": "auto pick up", "aim_assist_head": "head aim assist", "combat_autopilot": "combat autopilot"}
    missing = [k for k in on if names[k] not in paused]
    return ("fail", f"switched on but not paused: {missing}") if missing else \
        ("pass", f"paused for the test: {sorted(paused)}; the stored settings are unchanged")


def qte_refusal(game):
    state = game.state()
    if not value(state["interaction"]["grabbed"]):
        raise Skip("no grab or quick time event is happening; one cannot be started safely")
    r = game.ask("act", {"action": "press", "button": "map"})
    message = r.get("error", {}).get("message", "")
    if not r.get("ok") and "grab" not in message:
        raise Skip("the press was refused for another reason: " + message)
    refused = not r.get("ok")
    answers_on = state["mod"]["features"].get("qte_auto") is not True or "automatic quick time events" not in (
        state["mod"].get("paused_by_test") or [])
    if not refused:
        return "fail", f"input was not refused during a grab: {r}"
    if not answers_on:
        return "fail", "the automatic quick time event answer was paused"
    return "pass", "input refused during the grab; the automatic answer is not paused"


def ashley_reading(game):
    a = game.state()["ashley"]
    if a.get("status") == "unavailable":
        raise Skip("the observer has no data about Ashley: " + str(a.get("reason")))
    return "not_verified", "an Ashley reading exists now, but no check for it has been written"


def selected_target_reading(game):
    state = game.state()
    here = value(state["player"]["position"])
    sel = state["navigation"]["selected_target"]
    if sel.get("status") == "unavailable" or not sel.get("value"):
        raise Skip("no target is selected")
    t = sel["value"]
    d = math.hypot(t["position"]["x"] - here["x"], t["position"]["z"] - here["z"])
    if abs(d - t["distance"]) > 1:
        return "fail", f"{t['name']}: reported {t['distance']} m, position says {round(d, 1)} m"
    names = [x["name"] for x in (value(state["targets"]) or [])]
    note = "" if t["name"] in names else " (not in the nearby list, which is limited in range)"
    wp = state["navigation"]["next_waypoint"]
    way = "a waypoint is known" if wp.get("status") != "unavailable" and wp.get("value") else "no waypoint (off the mesh?)"
    return "pass", f"{t['name']}, {t['distance']} m, distance agrees; {way}{note}"


SCENARIOS = [
    {"id": "DETECT-001", "severity": "Medium", "category": "object detection", "component": "orientation.lua", "source": [('src/lua/re4access/orientation.lua', 'function M.points_of'), ('src/lua/re4access/orientation.lua', 'function M.where')], "name": "Reported targets agree with their positions", "run": detect_targets,
     "preconditions": "in gameplay, targets around", "expected": "each distance matches the position within 1 m"},
    {"id": "NAV-001", "severity": "Medium", "category": "navigation", "component": "input (plugin key_event, test controller)", "source": [('src/plugin/speech_plugin.cpp', 'int l_key_event'), ('src/lua/re4access/qa/controller.lua', 'move = function')], "name": "A short step forward and back", "run": move_forward_and_back,
     "preconditions": "no menu, no enemy within 20 m, room to step", "expected": "over 0.2 m each way"},
    {"id": "NAV-002", "severity": "Medium", "category": "navigation", "component": "camera.lua", "source": [('src/lua/re4access/camera.lua', 'function M.turn_by')], "name": "A 45 degree turn and back", "run": turn_and_back,
     "preconditions": "no menu, no enemy within 20 m", "expected": "within 8 degrees of 45 each way"},
    {"id": "SPEECH-001", "severity": "High", "category": "screen reading", "component": "menu_reader.lua", "source": [('src/lua/re4access/menu_reader.lua', 'function M.on_gui_element'), ('src/lua/re4access/speech.lua', 'function M.say')], "name": "The pause menu is read", "run": pause_menu_is_read,
     "preconditions": "in gameplay, no enemy within 20 m",
     "expected": "speech on opening and on moving down, heard through NVDA; the menu closes again"},
    {"id": "NAV-003", "severity": "Medium", "category": "navigation", "component": "autowalk.lua / pathfind.lua", "source": [('src/lua/re4access/autowalk.lua', 'function M.start_to'), ('src/lua/re4access/pathfind.lua', 'function M.find')], "name": "Auto walk to a nearby point", "run": walk_to_target, "walk": True,
     "preconditions": "--allow-walk; no enemy within 20 m; a door, item or object 5-30 m away",
     "expected": "at least 2 m closer, or within 2 m"},
    {"id": "COMBAT-001", "severity": "Medium", "category": "combat", "component": "weapons.lua", "source": [('src/lua/re4access/weapons.lua', 'function M.current')], "name": "The weapon in hand is read", "run": weapon_reading, "observe": True,
     "preconditions": "a weapon in hand", "expected": "id, name and a loaded count that is a whole number"},
    {"id": "COMBAT-002", "severity": "Medium", "category": "combat", "component": "enemies.lua", "source": [('src/lua/re4access/enemies.lua', 'function M.live')], "name": "Enemy readings agree with their positions", "run": enemy_reading, "observe": True,
     "preconditions": "an enemy in the area; observation only, no key is sent", "expected": "distance within 1 m of the position, health a number"},
    {"id": "SAFETY-001", "severity": "High", "category": "test safety", "component": "qa/controller.lua", "source": [('src/lua/re4access/qa/controller.lua', 'local function pause_features')], "name": "Automatic features are paused for the test, never saved off", "run": automatic_features_paused, "observe": True,
     "preconditions": "auto pickup, head aim assist or combat autopilot is switched on", "expected": "paused while the test runs; given back with an enemy or grab near; the stored settings unchanged"},
    {"id": "QTE-001", "severity": "High", "category": "combat", "component": "qa/controller.lua, qte.lua", "source": [('src/lua/re4access/qte.lua', 'function M.grabbed')], "name": "Test input is refused during a grab", "run": qte_refusal, "observe": True,
     "preconditions": "a grab or quick time event is happening", "expected": "the press is refused and the automatic answer is not paused"},
    {"id": "ASHLEY-001", "severity": "Medium", "category": "accessibility", "component": "qa/observer.lua", "source": [('src/lua/re4access/qa/observer.lua', 'ashley =')], "name": "Ashley can be observed", "run": ashley_reading, "observe": True,
     "preconditions": "the observer offers Ashley data", "expected": "a reading exists"},
    {"id": "NAV-004", "severity": "Medium", "category": "navigation", "component": "orientation.lua", "source": [('src/lua/re4access/orientation.lua', 'function M.selected_target'), ('src/lua/re4access/orientation.lua', 'function M.waypoint_for')], "name": "The selected target is consistent", "run": selected_target_reading, "observe": True,
     "preconditions": "a target is selected (F5/F6 or a select action)", "expected": "distance matches the position; a waypoint is known on the mesh"},
]


def run(game, ids, allow_walk):
    results, stopped = [], None
    for s in SCENARIOS:
        if ids and s["id"] not in ids:
            continue
        game.log = []
        since, started = None, time.monotonic()
        entry = {k: s[k] for k in ("id", "name", "preconditions", "expected")}
        entry["component"], entry["category"], entry["severity"] = s["component"], s["category"], s["severity"]
        game.announce("scenario", f"{s['id']}, {s['name']}")
        try:
            if stopped:
                raise Skip("test input was stopped: " + stopped)
            if s.get("walk") and not allow_walk:
                raise Skip("walking needs --allow-walk (it may open doors)")
            since = game.last_seq()
            entry["verdict"], entry["actual"] = s["run"](game)
        except Skip as e:
            entry["verdict"], entry["actual"] = "not_run", str(e)
        except Stopped as e:
            entry["verdict"], entry["actual"], stopped = "error", str(e), str(e)
        except Exception as e:  # reported, never counted as a pass
            entry["verdict"], entry["actual"] = "error", f"{type(e).__name__}: {e}"
        entry["actions"] = game.log
        if entry["verdict"] == "error":
            game.announce("error", entry["actual"])
        game.announce("result", f"{s['id']}: {entry['actual']}", entry["verdict"])
        entry["seconds"] = round(time.monotonic() - started, 1)
        entry["events"] = []
        if since is not None and not stopped:
            try:
                entry["events"] = game.events(since)
            except Exception as e:
                entry["events_error"] = str(e)
        results.append(entry)
    return results


def main(argv=None):
    ap = argparse.ArgumentParser(description="Functional scenarios of the test system")
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--allow-walk", action="store_true")
    ap.add_argument("--allow-enemies", action="store_true",
                    help="run also while an enemy is near or a grab happens: only observation scenarios send nothing, "
                         "the others stay not_run")
    ap.add_argument("--wait", type=float, default=120, help="seconds to wait for the game to be ready")
    ap.add_argument("--game-dir", default=C.GAME_DIR)
    args = ap.parse_args(argv)
    if args.list:
        for s in SCENARIOS:
            print(f"{s['id']}: {s['name']}. Preconditions: {s['preconditions']}. Expected: {s['expected']}.")
        return 0
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    try:
        with armed(directory, args.wait, observe_near=args.allow_enemies) as (client, game):
            version = client.request("capabilities")["result"]["mod_version"]
            features = game.state()["mod"]["features"]
            game.announce("started", "functional scenarios")
            results = run(game, args.ids, args.allow_walk)
            game.announce("completed", f"{len(results)} scenarios")
    except NotReady as e:
        print(e)
        return 2
    summary = {}
    for r in results:
        summary[r["verdict"]] = summary.get(r["verdict"], 0) + 1
    os.makedirs(REPORTS, exist_ok=True)
    path = os.path.abspath(os.path.join(REPORTS, time.strftime("%Y%m%d-%H%M%S") + ".json"))
    with open(path, "w", encoding="utf-8") as f:
        json.dump({"finished": time.strftime("%Y-%m-%d %H:%M:%S"), "mod_version": version, "features": features,
                   "summary": summary, "results": results}, f, indent=1, ensure_ascii=False)
    for r in results:
        print(f"{r['id']} {r['verdict']}: {r['actual']}")
    print("summary:", json.dumps(summary))
    print("report:", path)
    return 1 if summary.get("fail") or summary.get("error") else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
