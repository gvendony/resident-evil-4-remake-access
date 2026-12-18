"""Autonomous exploration through the test bridge: walk to nearby points with
the mod's own navigation, watch for problems, report. It never fights, never
confirms a menu and never presses interact; it stops when an enemy comes near,
health drops, a menu or a cutscene takes over, or the budget is spent.

Usage: python explorer.py --allow-walk [--mode nearby|objective] [--budget 120] [--max-steps 12]

Side effects the user authorises with --allow-walk: doors on the way may open,
items may be picked up by the mod's auto pick up, and story triggers may fire.
Keep a save backup. See docs/qa/architecture.hu.md.
"""
import argparse
import json
import math
import os
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import client as C  # noqa: E402
from session import NotReady, Skip, Stopped, armed, kind_index, value  # noqa: E402
from tracker import Store  # noqa: E402

REPORTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "qa-reports")
KINDS = ("Objective", "Door", "Item", "Object", "Ladder", "Document", "Person")
ENEMY_STOP = 25        # metres
ARRIVED = 2.5          # metres from the target
MIN_PROGRESS = 1.0     # metres in one walk, or it counts as stuck
KNOWN = ("item name:", "pathfind: map names:")   # warnings seen in every session so far


class Halt(Exception):
    """A stop condition: the run ends, with the reason."""


def distance(a, b):
    return math.hypot(a["x"] - b["x"], a["z"] - b["z"])


def check_safe(state, start_health):
    player = state.get("player", {})
    if "position" not in player:
        raise Halt("the player is gone (loading, a cutscene or a death)")
    interaction = state["interaction"]
    if value(interaction["menu_open"]) or value(interaction["mod_list_open"]):
        raise Halt("a menu opened")
    for e in value(state["enemies"]) or []:
        if e["distance"] is not None and e["distance"] < ENEMY_STOP:
            raise Halt(f"an enemy is {e['distance']} m away; no fighting")
    health = player["health"].get("value")
    if start_health is not None and health is not None and health < start_health:
        raise Halt(f"health dropped from {start_health} to {health}")


def pick_target(state, mode, visited, failed):
    targets = value(state["targets"]) or []
    names = KINDS if mode == "nearby" else ("Objective",)
    for t in targets:
        key = (t["kind"], t["name"], round(t["position"]["x"]), round(t["position"]["z"]))
        if t["kind"] in names and t["distance"] >= ARRIVED + 0.5 and key not in visited and key not in failed:
            return t, key, kind_index(targets, t)
    return None, None, None


def explore(game, mode="nearby", budget=120, max_steps=12, clock=time.monotonic):
    start = clock()
    first = game.state()
    check_safe(first, None)
    start_health = first["player"]["health"].get("value")
    since = game.last_seq()
    steps, visited, failed = [], set(), set()
    stopped, stuck = None, 0
    defects = []
    try:
        while len(steps) < max_steps and clock() - start < budget:
            state = game.state()
            check_safe(state, start_health)
            target, key, index = pick_target(state, mode, visited, failed)
            if target is None:
                stopped = "nothing left to visit nearby" if mode == "nearby" else "no objective to follow"
                break
            here = value(state["player"]["position"])
            step = {"n": len(steps) + 1, "target": target["name"], "kind": target["kind"],
                    "from": here, "distance_before": target["distance"],
                    "path_known": state["navigation"]["next_waypoint"].get("status") != "unavailable"}
            steps.append(step)
            game.act("select", kind=target["kind"], index=index)
            sel = value(game.state()["navigation"]["selected_target"])
            if sel["name"] != target["name"]:
                step["note"] = f"the mod selected {sel['name']}, not {target['name']}"
                failed.add(key)
                continue
            walk = game.act("walk", seconds=8)
            after = game.state()
            check_safe(after, start_health)
            now = value(after["navigation"]["selected_target"])
            step["distance_after"] = now["distance"] if now else None
            step["position"] = value(after["player"]["position"])
            step["moved"] = walk.get("moved")
            step["prompt_shown"] = after["interaction"]["prompt_shown"].get("value")
            if step["distance_after"] is not None and step["distance_after"] <= ARRIVED:
                visited.add(key)
                stuck = 0
            elif step["distance_after"] is not None and target["distance"] - step["distance_after"] >= MIN_PROGRESS:
                stuck = 0
            else:
                stuck += 1
                step["note"] = "no progress"
                if stuck >= 2:
                    failed.add(key)
                    stuck = 0
                    defects.append({"kind": "stuck", "step": step["n"], "target": target["name"],
                                    "path_known": step["path_known"], "position": step["position"],
                                    "distance_before": target["distance"], "distance_after": step["distance_after"]})
                else:
                    # One recovery: look away, step back, try again.
                    game.act("look", degrees=90)
                    game.act("move", direction="back", ms=600)
        else:
            stopped = "step limit reached" if len(steps) >= max_steps else "time budget spent"
    except Halt as e:
        stopped = str(e)
    except Stopped as e:
        stopped = "test input stopped: " + str(e)
    except Skip as e:
        stopped = "refused: " + str(e)
    events = game.events(since)
    warnings = sorted({e["text"] for e in events if e["type"] in ("warn", "error") and not e["text"].startswith("qa:")})
    return {"mode": mode, "stopped_because": stopped, "seconds": round(clock() - start, 1),
            "steps": steps, "visited": len(visited), "gave_up_on": len(failed), "defects": defects,
            "mod_warnings": [{"text": w, "known": w.startswith(KNOWN)} for w in warnings],
            "speech": [e["text"] for e in events if e["type"] == "speech"][:60]}


def defect_reports(result, area):
    """Candidate defects in the report format. Only what was measured is
    'Confirmed'; causes are never claimed."""
    out = []
    for d in result["defects"]:
        out.append({"id": f"EXPLORE-STUCK-{d['step']}", "severity": "Medium", "category": "navigation",
                    "component": "autowalk / pathfind", "area": area,
                    "classification": "Confirmed observation, cause unknown",
                    "expected": "the walk gets at least 1 m closer in 8 seconds, or arrives",
                    "actual": f"{d['target']}: {d['distance_before']} m before, {d['distance_after']} m after, "
                              f"twice in a row; the mod {'had' if d['path_known'] else 'had no'} computed path",
                    "reproduction": "the steps of this report, from the recorded start position; "
                                    "not reproduced yet",
                    "reliability": "seen once"})
    for w in result["mod_warnings"]:
        if not w["known"]:
            out.append({"id": "EXPLORE-WARN-" + format(zlib.crc32(w["text"].encode()), "08x"), "severity": "Low",
                        "category": "mod warning", "area": area, "classification": "Unverified observation",
                        "actual": w["text"], "reliability": "seen once, effect unknown"})
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description="Autonomous exploration of the test system")
    ap.add_argument("--allow-walk", action="store_true", help="accept doors opening and items picked up on the way")
    ap.add_argument("--mode", choices=["nearby", "objective"], default="nearby")
    ap.add_argument("--budget", type=float, default=120)
    ap.add_argument("--max-steps", type=int, default=12)
    ap.add_argument("--wait", type=float, default=120)
    ap.add_argument("--game-dir", default=C.GAME_DIR)
    args = ap.parse_args(argv)
    if not args.allow_walk:
        print("needs --allow-walk: doors may open, items may be picked up, story triggers may fire. Have a save backup.")
        return 2
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    try:
        with armed(directory, args.wait) as (client, game):
            state = game.state()
            area = {"objective": state["game"]["objective"].get("value"), "maps": state["game"]["area_maps"].get("value")}
            game.announce("started", f"exploration, mode {args.mode}")
            result = explore(game, args.mode, args.budget, args.max_steps)
            game.announce("completed", "exploration over")
            version = client.request("capabilities")["result"]["mod_version"]
    except NotReady as e:
        print(e)
        return 2
    result["defect_reports"] = defect_reports(result, area)
    result.update({"mod_version": version, "area": area, "finished": time.strftime("%Y-%m-%d %H:%M:%S")})
    os.makedirs(REPORTS, exist_ok=True)
    path = os.path.abspath(os.path.join(REPORTS, "explore-" + time.strftime("%Y%m%d-%H%M%S") + ".json"))
    with open(path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=1, ensure_ascii=False)
    store = Store()
    for key, new in store.record_explore(result):
        print(("new issue " if new else "known issue ") + key)
    store.save()
    print("stopped because:", result["stopped_because"])
    print(f"{len(result['steps'])} steps, {result['visited']} reached, {result['gave_up_on']} given up, "
          f"{len(result['defect_reports'])} candidate defects, {result['seconds']} s")
    for s in result["steps"]:
        print(f"  {s['n']}. {s['kind']} {s['target']}: {s['distance_before']} m -> {s.get('distance_after')} m {s.get('note', '')}")
    print("report:", path)
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
