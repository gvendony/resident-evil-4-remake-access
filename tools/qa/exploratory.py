"""Exploratory testing: a seeded random sequence of safe actions, with checks
after every step. The seed and the step list make a run repeatable.

Safe means: move, look, crouch (always in pairs), and opening the pause menu,
inventory or map and closing it again. Never interact, confirm, reload,
fight or walk to a target; it stops under the same conditions as the explorer
(enemy near, health drop, an unexpected menu, no player).

  python exploratory.py --allow-input [--seed N] [--steps 20] [--replay report.json]

Findings are observations with the evidence measured; the cause is never
claimed, and a finding stays a candidate until a repeat confirms it.
"""
import argparse
import json
import math
import os
import random
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import client as C  # noqa: E402
from explorer import Halt, KNOWN, check_safe  # noqa: E402
from session import NotReady, Skip, Stopped, angle, armed, texts, value  # noqa: E402
from tracker import Store  # noqa: E402

REPORTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "qa-reports")
WEIGHTS = (("move", 4), ("look", 3), ("crouch", 1), ("pause", 1), ("inventory", 1), ("map", 1))
MENU_BUTTON = {"pause": "cancel", "inventory": "inventory", "map": "map"}
MAX_JUMP = 8.0       # metres in one short move; more is a teleport or a bad reading
LOOK_TOLERANCE = 10  # degrees


def make_plan(seed, count):
    rng = random.Random(seed)
    kinds = [k for k, w in WEIGHTS for _ in range(w)]
    plan = []
    for _ in range(count):
        kind = rng.choice(kinds)
        step = {"kind": kind}
        if kind == "move":
            step.update(direction=rng.choice(["forward", "forward", "back", "left", "right"]),
                        ms=rng.randrange(200, 801, 100), run=rng.random() < 0.3)
        elif kind == "look":
            step["degrees"] = rng.choice([-1, 1]) * rng.randrange(15, 121, 5)
        elif kind in MENU_BUTTON:
            step["moves"] = rng.randrange(0, 4)
        plan.append(step)
    return plan


class Run:
    def __init__(self, game, sleep):
        self.game, self.sleep = game, sleep
        self.findings, self.trace = [], []

    def find(self, oracle, n, text):
        self.findings.append({"oracle": oracle, "step": n, "evidence": text})

    def menu_open(self):
        i = self.game.state()["interaction"]
        return bool(value(i["menu_open"]) or value(i["mod_list_open"]))

    def close_menus(self):
        for _ in range(3):
            if not self.menu_open():
                return True
            self.game.act("press", button="cancel")
            self.sleep(1.0)
        return not self.menu_open()

    def step(self, n, s):
        game, kind = self.game, s["kind"]
        before = game.state()
        pos0 = value(before["player"]["position"])
        since = game.last_seq()
        note = {}
        if kind == "move":
            args = {"direction": s["direction"], "ms": s["ms"]}
            if s["run"]:
                args["run"] = True
            e = game.act("move", **args)
            note["moved"] = e.get("moved")
        elif kind == "look":
            yaw0 = value(before["player"]["view_yaw"])
            game.act("look", degrees=s["degrees"])
            self.sleep(0.5)
            got = round(angle(yaw0, value(game.state()["player"]["view_yaw"])), 1)
            note["turned"] = got
            if abs(got - abs(s["degrees"])) > LOOK_TOLERANCE:
                self.find("look-size", n, f"asked {s['degrees']} degrees, view turned {got}")
        elif kind == "crouch":
            was = before["player"].get("crouching", {}).get("value")
            game.act("press", button="crouch")
            self.sleep(0.6)
            game.act("press", button="crouch")
            self.sleep(0.6)
            now = game.state()["player"].get("crouching", {}).get("value")
            note["crouch"] = [was, now]
            if was is not None and now != was:
                self.find("crouch-pair", n, f"two crouch presses left crouching {was} -> {now}")
        else:
            game.act("press", button=MENU_BUTTON[kind])
            self.sleep(2.0)
            opened = self.menu_open()
            first = texts(game.events(since))
            note.update(opened=opened, said=first)
            if not opened:
                self.find("menu-not-seen", n, f"{kind}: the button was pressed but the mod sees no menu")
            elif not first:
                self.find("menu-silent", n, f"{kind}: opened, and the mod asked for no speech")
            for _ in range(s["moves"] if opened else 0):
                since2 = game.last_seq()
                game.act("press", button="down")
                self.sleep(1.0)
                if not texts(game.events(since2)):
                    self.find("menu-move-silent", n, f"{kind}: moving down asked for no speech")
            if not self.close_menus():
                self.find("menu-stuck", n, f"{kind}: the menu did not close after cancel, three tries")
        after = game.state()
        check_safe(after, None)
        pos1 = value(after["player"]["position"])
        jump = math.hypot(pos1["x"] - pos0["x"], pos1["z"] - pos0["z"])
        if jump > MAX_JUMP:
            self.find("jump", n, f"position changed {round(jump, 1)} m in one {kind} step")
        here = value(after["targets"]) or []
        bad = [t["name"] for t in here if abs(math.hypot(t["position"]["x"] - pos1["x"],
                                                          t["position"]["z"] - pos1["z"]) - t["distance"]) > 1]
        if bad:
            self.find("target-distance", n, f"distance disagrees with position for {bad}")
        for e in game.events(since):
            if e["type"] in ("warn", "error") and not e["text"].startswith("qa:") \
                    and not e["text"].startswith(KNOWN):
                self.find("mod-warning", n, e["text"])
        self.trace.append({"n": n, **s, **note})


def explore(game, plan, health_check=True, sleep=time.sleep):
    r = Run(game, sleep)
    first = game.state()
    check_safe(first, None)
    start_health = first["player"]["health"].get("value")
    stopped = None
    try:
        for n, s in enumerate(plan, 1):
            check_safe(game.state(), start_health if health_check else None)
            r.step(n, s)
        stopped = "plan finished"
    except Halt as e:
        stopped = str(e)
    except Stopped as e:
        stopped = "test input stopped: " + str(e)
    except Skip as e:
        stopped = "refused: " + str(e)
    finally:
        try:
            r.close_menus()
        except Exception:  # the run is over; the guard releases everything anyway
            pass
    return {"stopped_because": stopped, "steps_done": len(r.trace), "steps_planned": len(plan),
            "trace": r.trace, "findings": r.findings}


def defect_reports(result, seed, area):
    out = []
    seen = set()
    for f in result["findings"]:
        key = f["oracle"] + "-" + format(zlib.crc32(f["evidence"].encode()), "08x")[:6]
        if key in seen:
            continue
        seen.add(key)
        out.append({"id": "FUZZ-" + key, "severity": "Low", "category": "exploratory: " + f["oracle"],
                    "component": "mod, seen through the test bridge", "area": area,
                    "classification": "Megerősítetlen megfigyelés", "actual": f["evidence"],
                    "reproduction": f"python tools/qa/exploratory.py --allow-input --seed {seed} "
                                    f"(step {f['step']}); not repeated yet",
                    "reliability": "seen once"})
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description="Seeded exploratory testing with safe inputs")
    ap.add_argument("--allow-input", action="store_true", help="accept that keys are sent to the game")
    ap.add_argument("--seed", type=int, default=None)
    ap.add_argument("--steps", type=int, default=20)
    ap.add_argument("--replay", help="a report whose steps are run again")
    ap.add_argument("--wait", type=float, default=120)
    ap.add_argument("--game-dir", default=C.GAME_DIR)
    args = ap.parse_args(argv)
    if not args.allow_input:
        print("needs --allow-input: moves, turns and menus will be pressed in the game. Stay in front of it.")
        return 2
    seed = args.seed if args.seed is not None else int(time.time()) % 100000
    if args.replay:
        with open(args.replay, encoding="utf-8") as f:
            old = json.load(f)
        seed = old["seed"]
        plan = [{k: v for k, v in s.items() if k not in ("n", "moved", "turned", "crouch", "opened", "said")}
                for s in old["trace"]]
        if old["steps_done"] < old["steps_planned"]:
            plan = old["plan"]
    else:
        plan = make_plan(seed, args.steps)
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    try:
        with armed(directory, args.wait) as (client, game):
            state = game.state()
            area = {"objective": state["game"]["objective"].get("value"), "maps": state["game"]["area_maps"].get("value")}
            version = client.request("capabilities")["result"]["mod_version"]
            game.announce("started", f"exploratory run, seed {seed}, {len(plan)} steps")
            result = explore(game, plan)
            game.announce("completed", f"exploratory run, {len(result.get('findings') or [])} findings")
    except NotReady as e:
        print(e)
        return 2
    result.update(seed=seed, plan=plan, mod_version=version, area=area, finished=time.strftime("%Y-%m-%d %H:%M:%S"),
                  defect_reports=defect_reports(result, seed, area))
    store = Store()
    for key, new in store.record_explore(result):
        print(("new issue " if new else "known issue ") + key)
    store.save()
    os.makedirs(REPORTS, exist_ok=True)
    path = os.path.abspath(os.path.join(REPORTS, "exploratory-" + time.strftime("%Y%m%d-%H%M%S") + ".json"))
    with open(path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=1, ensure_ascii=False)
    print(f"seed {seed}: {result['steps_done']} of {result['steps_planned']} steps, stopped because: "
          f"{result['stopped_because']}")
    for f in result["findings"]:
        print(f"  step {f['step']} {f['oracle']}: {f['evidence']}")
    print(f"{len(result['findings'])} findings; report: {path}")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
