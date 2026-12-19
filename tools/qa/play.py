"""Plays the game through the test bridge: goes where a player would, with the
mod's own navigation (the target chosen, the face key pressed, the follow key
held together with forward; no auto walk), and, when an enemy is in sight,
aims and shoots by itself, with the combat autopilot OFF.
Every shot is recorded with the aim offset it was fired at, the distance and
what it did, which is the data the aim can be calibrated with.

Needs, switched on by the user in the game (Backspace, Other): Test bridge,
Test input and Test combat. It stops when health falls below --min-health
(share of the maximum), when the player is gone, a menu opens, the budget is
spent or the guard stops (numpad Delete). The game saves by itself while it is
played: keep a copy of the saves.

  python play.py --allow-play [--budget 300] [--offset 0.10] [--settle 0.25] [--min-health 0.4]
"""
import argparse
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import client as C  # noqa: E402
from session import NotReady, Skip, Stopped, armed, kind_index, value  # noqa: E402
from tracker import Store  # noqa: E402

REPORTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "qa-reports")
FIGHT_RANGE = 25
TOO_CLOSE = 2.5      # metres: step back first
ARRIVED = 2.5
# Without a quest point the walk goes to what is nearby, as the explorer does.
FALLBACK = ("Door", "Item", "Object", "Ladder", "Document")


class Halt(Exception):
    pass


def health_share(state):
    h = state["player"]["health"].get("value")
    top = state["player"].get("health_max", {}).get("value")
    return None if h is None or not top else h / top


def nearest_enemy(state):
    enemies = value(state["enemies"]) or []
    near = [e for e in enemies if e["distance"] is not None and e["distance"] <= FIGHT_RANGE]
    return min(near, key=lambda e: e["distance"]) if near else None


def check(state, min_health):
    if "position" not in state.get("player", {}):
        raise Halt("the player is gone (loading, a cutscene or a death)")
    i = state["interaction"]
    if value(i["menu_open"]) or value(i["mod_list_open"]):
        raise Halt("a menu opened")
    if value(i["grabbed"]):
        raise Halt("a grab or quick time event: the user takes over")
    share = health_share(state)
    if share is not None and share < min_health:
        raise Halt(f"health is {round(share * 100)} percent, below the limit")


def reload_gun(game, log):
    game.act("press", button="reload")
    for _ in range(14):
        game.sleep(0.5)
        w = value(game.state()["weapon"]) or {}
        if (w.get("loaded") or 0) > 0:
            log("reloaded")
            return True
    return False


DOOR_NEAR = 3.0


def key_news(texts):
    """True when something the mod said looks like a key being obtained (a guess
    from the wording: navigation lines, the key item tab and lock warnings do not count)."""
    for t in texts:
        low = t.lower()
        if "key" in low and not low.startswith(("key items", "path to", "locked", "f or enter")) \
                and "locked" not in low and "meter" not in low:
            return True
    return False


def menu_open(game):
    i = game.state()["interaction"]
    return bool(i["menu_open"].get("value") or i["mod_list_open"].get("value"))


def wait_for_control(game, max_s=240, first=3.0):
    """After something that starts a cutscene: wait until the game gives control back. The
    objective cannot be read while a cutscene runs (observed in the opening cutscene) and
    reads again afterwards; two readings in a row count as control. Returns True when control
    is back, False when max_s ran out."""
    game.announce("action", "a cutscene follows, waiting for it to end")
    game.sleep(first)
    good, waited = 0, first
    while waited < max_s:
        obj = game.state().get("game", {}).get("objective") or {}
        good = good + 1 if (obj.get("status") == "confirmed" and obj.get("value")) else 0
        if good >= 2:
            game.announce("action", "the cutscene ended, playing on")
            return True
        game.sleep(2.0)
        waited += 2.0
    game.announce("error", "the cutscene did not end in time")
    return False


def close_key_list(game):
    """A locked key-item door answers F with the key item list. Escape closes it.
    Returns True when a menu was open and was closed; Halt when it will not close."""
    if not menu_open(game):
        return False
    for _ in range(3):
        game.announce("recovery", "the key item list opened, closing it with Escape")
        game.act("press", button="cancel")
        game.sleep(1.0)
        if not menu_open(game):
            return True
    raise Halt("a menu is still open after Escape")


def crouching(state):
    """True, False, or None when the game cannot say."""
    f = state["player"].get("crouching")
    return None if not f or f.get("status") == "unavailable" else f.get("value")


class Memory:
    """What the play loop has learned about the place: kept between slices, so a
    long session does not walk to the same dead end again and again."""

    def __init__(self):
        self.failed, self.visited, self.crouch_tried, self.lock_failed = set(), set(), set(), set()
        self.opened, self.last_goal, self.crouched_at = {}, None, None

    def to_dict(self):
        enc = lambda keys: [list(k) for k in sorted(keys)]
        return {"failed": enc(self.failed), "visited": enc(self.visited), "crouch_tried": enc(self.crouch_tried),
                "lock_failed": enc(self.lock_failed), "opened": [[list(k), v] for k, v in self.opened.items()],
                "last_goal": self.last_goal, "crouched_at": self.crouched_at}

    @classmethod
    def from_dict(cls, d):
        m = cls()
        dec = lambda rows: {tuple(k) for k in rows or []}
        m.failed, m.visited = dec(d.get("failed")), dec(d.get("visited"))
        m.crouch_tried, m.lock_failed = dec(d.get("crouch_tried")), dec(d.get("lock_failed"))
        m.opened = {tuple(k): v for k, v in d.get("opened") or []}
        lg = d.get("last_goal")
        m.last_goal = tuple(lg) if lg else None
        m.crouched_at = tuple(d["crouched_at"]) if d.get("crouched_at") else None
        return m


def play(game, budget=300, offset=0.10, settle=0.25, min_health=0.4, clock=time.monotonic, log=print,
         memory=None, stop=None, lifecycle=True):
    """One slice of play. `memory` carries what was learned into the next slice;
    `stop()` returning a reason ends the slice early (the orchestrator's pause)."""
    start = clock()
    shots, steps, stopped, since = [], [], None, None
    mem = memory if memory is not None else Memory()
    failed, visited, last_goal = mem.failed, mem.visited, mem.last_goal
    crouch_tried, crouched_at, opened, lock_failed = mem.crouch_tried, mem.crouched_at, mem.opened, mem.lock_failed
    try:
        first = game.state()
        check(first, min_health)
        since = game.last_seq()
        if lifecycle:
            game.announce("started", f"play with aimed shots, up to {round(budget)} seconds")
        while clock() - start < budget:
            if stop is not None and stop():
                stopped = "paused by the orchestrator: " + str(stop())
                break
            state = game.state()
            check(state, min_health)
            enemy = nearest_enemy(state)
            if enemy:
                w = value(state["weapon"]) or {}
                if not (w.get("base_capacity") or 0) > 0:
                    raise Halt("no gun in hand: not fighting with a knife")
                if (w.get("loaded") or 0) == 0:
                    game.announce("recovery", "the gun is empty, reloading")
                    if not reload_gun(game, log):
                        raise Halt("the gun stays empty")
                    continue
                if enemy["distance"] < TOO_CLOSE:
                    game.announce("recovery", "enemy too close, stepping back")
                    game.act("move", direction="back", ms=500)
                game.announce("action", f"aiming at an enemy, {round(enemy['distance'])} meters")
                try:
                    e = game.act("shoot", seconds=5, offset=offset, settle=settle)
                except Skip as s:
                    steps.append({"note": "shoot refused: " + str(s)})
                    if "target list" in str(s) or "test combat" in str(s):
                        raise Halt(str(s))
                    game.sleep(0.5)
                    continue
                shots.append({k: e.get(k) for k in ("distance", "fired", "outcome", "offset_at_fire", "aim_error_at_fire",
                                                    "seconds_to_fire", "best_offset", "reason", "hp_before", "hp_after",
                                                    "ammo_before", "ammo_after", "weapon", "offset_limit", "settle")})
                log(f"shot {len(shots)}: {e.get('outcome') or e.get('reason')} at {e.get('distance')} m")
                game.announce("action", f"shot {len(shots)}: {e.get('outcome') or e.get('reason')}")
                continue
            # Nothing to shoot: on towards the objective.
            targets = value(state["targets"]) or []

            def key(t):
                return (t["kind"], t["name"], round(t["position"]["x"]), round(t["position"]["z"]))

            def open_target(t):
                return t["distance"] > ARRIVED and key(t) not in failed and key(t) not in visited

            goal = next((t for t in targets if t["kind"] == "Objective" and open_target(t)), None) \
                or next((t for t in targets if t["kind"] in FALLBACK and open_target(t)), None)
            if goal is None:
                stopped = "nothing left to walk to"
                break
            before = goal["distance"]
            if key(goal) != last_goal:
                game.announce("action", f"going to {goal['name']}, {round(before)} meters")
            seen = game.last_seq()
            game.act("select", kind=goal["kind"], index=kind_index(targets, goal))
            if key(goal) != last_goal:
                last_goal = key(goal)
                game.act("press", button="face")      # the mod turns toward the way and says how far
                game.sleep(1.0)
                if goal["kind"] == "Door":
                    # At a door the way is blocked until the character has moved on a little:
                    # step forward, then turn toward the path again.
                    try:
                        game.act("move", direction="forward", ms=1200)
                        game.act("press", button="face")
                        game.sleep(0.5)
                    except Skip:
                        pass
            game.act("follow", seconds=3)
            said = [e["text"] for e in game.events(seen) if e["type"] == "speech"]
            after = game.state()
            if crouching(after) is True and crouched_at is not None:
                p = value(after["player"]["position"])
                if ((p["x"] - crouched_at[0]) ** 2 + (p["z"] - crouched_at[1]) ** 2) ** 0.5 > 3:
                    game.act("press", button="crouch")      # past the low obstacle: stand up again
                    crouched_at = None
            check(after, min_health)
            sel = value(after["navigation"]["selected_target"])
            now = sel["distance"] if sel else None
            steps.append({"to": goal["name"], "kind": goal["kind"], "before": before, "after": now, "said": said})
            # A key was found: the doors that were locked are worth another try.
            if lock_failed and key_news(said):
                for k in lock_failed:
                    failed.discard(k)
                    opened[k] = 0
                game.announce("recovery", "a key was found, trying the locked doors again")
                lock_failed.clear()
            # A place on the route where F is part of the way ("Here: Curtain in the basement: press
            # F to push it aside. A cutscene follows"): F once, then wait for the cutscene.
            here = next((t for t in said if t.startswith("Here: ")
                         and ("press F to push" in t or "press F to open" in t)), None)
            if here and opened.get(("here", here[:60]), 0) < 2:
                opened[("here", here[:60])] = opened.get(("here", here[:60]), 0) + 1
                try:
                    game.act("interact_here")
                    steps[-1]["note"] = "F pressed here: " + here[6:80]
                    if "cutscene follows" in here:
                        wait_for_control(game)
                except Skip as s:
                    steps[-1]["note"] = "F here was refused: " + str(s)
                    game.announce("error", "F could not be pressed here: " + str(s))
                continue
            # The mod says what a door needs: "press F, then Enter twice to use the Hunter's Lodge Key.
            # Then step right to the handle and press F to open". The key is used (F, Enter, Enter),
            # then the player steps to the side the mod named; the door is opened by the next round.
            hint = next((t for t in said if "Enter" in t and "Key" in t), None)
            if goal["kind"] == "Door" and hint and now is not None and now <= 5.0 \
                    and opened.get(("usekey",) + key(goal), 0) < 2:
                opened[("usekey",) + key(goal)] = opened.get(("usekey",) + key(goal), 0) + 1
                try:
                    game.act("use_key")
                    game.sleep(1.0)
                    side = "left" if "step left" in hint else "right" if "step right" in hint else None
                    if side:
                        game.act("move", direction=side, ms=800)
                        game.sleep(0.6)
                    steps[-1]["note"] = "the key was used on the door" + (f", stepped {side}" if side else "")
                    game.announce("action", "key used on the door" + (f", stepping {side} to the handle" if side else ""))
                except Skip as s:
                    steps[-1]["note"] = "using the key was refused: " + str(s)
                    game.announce("error", "the key could not be used: " + str(s))
                continue
            # At a door the game offers "F or Enter": the test opens it, as a player would.
            # With the key in the bag the door opens; without it F shows the key item list,
            # which Escape closes, and the door is left until a key turns up.
            if goal["kind"] == "Door" and now is not None and now <= DOOR_NEAR and opened.get(key(goal), 0) < 2 \
                    and any(t.startswith("F or Enter") for t in said):
                opened[key(goal)] = opened.get(key(goal), 0) + 1
                try:
                    e = game.act("open_door")
                    steps[-1]["note"] = "the door was opened"
                    game.sleep(1.5)
                    if any("cutscene follows" in t for t in said):
                        wait_for_control(game)
                    if close_key_list(game):
                        steps[-1]["note"] = "no key for this door: the key item list opened and was closed with Escape"
                        need = e.get("lock_data")
                        game.announce("recovery", f"no key for {goal['name']}"
                                      + (f", it needs {need}" if isinstance(need, str) else "") + ", leaving it")
                        lock_failed.add(key(goal))
                        failed.add(key(goal))
                    elif e.get("lock_data") or e.get("said_locked"):
                        steps[-1]["note"] = "a locked door opened: the key was in the bag"
                        game.announce("action", f"{goal['name']} was locked and opened with the key")
                except Skip as s:
                    steps[-1]["note"] = "open door refused: " + str(s)
                    game.announce("error", "the door could not be opened: " + str(s))
                continue
            if now is not None and now <= ARRIVED:
                visited.add(key(goal))
            elif now is not None and before - now < 0.5 and key(goal) not in crouch_tried \
                    and crouching(after) is False:
                # Something low in the way (the game offers "E: Crouch"): crouch once and try again.
                crouch_tried.add(key(goal))
                p = value(after["player"]["position"])
                crouched_at = (p["x"], p["z"])
                game.announce("recovery", f"stuck on the way to {goal['name']}, crouching to pass")
                game.act("press", button="crouch")
                game.sleep(0.5)
                steps[-1]["note"] = "no progress, crouched and trying again"
            elif now is not None and before - now < 0.5:
                failed.add(key(goal))
                steps[-1]["note"] = "no progress, given up on it"
                game.announce("recovery", f"no progress toward {goal['name']}, trying another target")
        else:
            stopped = "time budget spent"
    except Halt as e:
        stopped = str(e)
    except Stopped as e:
        stopped = "test input stopped: " + str(e)
    except Skip as e:
        stopped = "refused: " + str(e)
    mem.last_goal, mem.crouched_at = last_goal, crouched_at
    if stopped and stopped != "time budget spent" and stopped != "nothing left to walk to":
        if lifecycle:
            game.announce("error", "play stopped: " + stopped)
    if lifecycle:
        game.announce("completed", f"play over: {stopped}. {len(shots)} shots, {len(steps)} steps")
    try:
        events = game.events(since) if since is not None else []
    except Exception:  # the run is over; the report goes on without the log
        events = []
    warnings = sorted({e["text"] for e in events if e["type"] in ("warn", "error") and not e["text"].startswith("qa:")})
    return {"stopped_because": stopped, "seconds": round(clock() - start, 1), "shots": shots, "steps": steps,
            "mod_warnings": warnings, "calibration": calibration(shots)}


def calibration(shots):
    fired = [s for s in shots if s.get("fired")]

    def rate(group):
        hit = sum(1 for s in group if s["outcome"] == "hit")
        miss = sum(1 for s in group if (s["outcome"] or "").startswith("missed"))
        unsure = len(group) - hit - miss
        return {"shots": len(group), "hit": hit, "missed": miss, "uncertain": unsure}

    out = {"attempts": len(shots), "never_steady": len(shots) - len(fired), "all": rate(fired)}
    for name, lo, hi in (("under_5m", 0, 5), ("5_to_10m", 5, 10), ("over_10m", 10, 99)):
        out[name] = rate([s for s in fired if lo <= (s.get("distance") or 0) < hi])
    for name, lo, hi in (("offset_under_0.05", 0, 0.05), ("offset_0.05_to_0.10", 0.05, 0.10), ("offset_over_0.10", 0.10, 9)):
        out[name] = rate([s for s in fired if lo <= (s.get("offset_at_fire") or 0) < hi])
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description="Plays the game with aimed shots and records the aim data")
    ap.add_argument("--allow-play", action="store_true", help="accept that the test plays and fights in the game")
    ap.add_argument("--budget", type=float, default=300)
    ap.add_argument("--offset", type=float, default=0.10)
    ap.add_argument("--settle", type=float, default=0.25)
    ap.add_argument("--min-health", type=float, default=0.4)
    ap.add_argument("--wait", type=float, default=600)
    ap.add_argument("--game-dir", default=C.GAME_DIR)
    args = ap.parse_args(argv)
    if not args.allow_play:
        print("needs --allow-play: the test walks and fights in the game, and the game saves as it goes. "
              "Switch on Test input and Test combat in the game first.")
        return 2
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    try:
        with armed(directory, args.wait, observe_near=True) as (client, game):
            state = game.state()
            area = {"objective": state["game"]["objective"].get("value"), "maps": state["game"]["area_maps"].get("value")}
            version = client.request("capabilities")["result"]["mod_version"]
            result = play(game, args.budget, args.offset, args.settle, args.min_health)
    except NotReady as e:
        print(e)
        return 2
    result.update(mod_version=version, area=area, finished=time.strftime("%Y-%m-%d %H:%M:%S"),
                  parameters={"offset": args.offset, "settle": args.settle, "min_health": args.min_health})
    os.makedirs(REPORTS, exist_ok=True)
    path = os.path.abspath(os.path.join(REPORTS, "play-" + time.strftime("%Y%m%d-%H%M%S") + ".json"))
    with open(path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=1, ensure_ascii=False)
    print("stopped because:", result["stopped_because"])
    print("calibration:", json.dumps(result["calibration"]))
    print("report:", path)
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
