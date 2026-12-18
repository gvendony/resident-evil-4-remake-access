"""Exploratory tester against a fake game: repeatable plans, safe actions only,
and every oracle fires on the fault it is for."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import exploratory as X  # noqa: E402
from session import Game  # noqa: E402


def field(v):
    return {"status": "confirmed", "value": v}


class Fake:
    def __init__(self, **fault):
        self.fault, self.x, self.yaw, self.crouch = fault, 0.0, 0.0, False
        self.menu, self.events, self.sent, self.health = False, [], [], 100
        self.polled = {}

    def add(self, **e):
        e["seq"] = len(self.events) + 1
        self.events.append(e)

    def request(self, command, params=None):
        params = params or {}
        if command == "events":
            new = [e for e in self.events if e["seq"] > params["since"]]
            return {"ok": True, "result": {"events": new or None, "more": False, "last_seq": len(self.events)}}
        if command == "state":
            hp = 50 if self.fault.get("hurt") and len(self.sent) > self.fault["hurt"] else self.health
            return {"ok": True, "result": {
                "player": {"position": field({"x": self.x, "y": 0, "z": 0}), "health": field(hp),
                           "view_yaw": field(self.yaw % 360), "crouching": field(self.crouch)},
                "interaction": {"menu_open": field(self.menu), "mod_list_open": field(False)},
                "enemies": field(None), "game": {},
                "targets": field([{"name": "Door", "kind": "Door", "distance": abs(5.0 - self.x) + self.fault.get("wrong", 0),
                                   "position": {"x": 5.0, "z": 0}}])}}
        a = params["action"]
        self.sent.append((a, params.get("button")))
        if a == "move":
            self.x += self.fault.get("jump", 1.0)
        elif a == "look":
            self.yaw += params["degrees"] * self.fault.get("turn", 1.0)
        elif a == "press":
            b = params["button"]
            if b == "crouch":
                self.presses = getattr(self, "presses", 0) + 1
                # the fault: only the first press of each pair has any effect
                if not (self.fault.get("crouch_stuck") and self.presses % 2 == 0):
                    self.crouch = not self.crouch
            elif b in ("cancel", "inventory", "map"):
                if self.menu and b == "cancel" and not self.fault.get("menu_stuck"):
                    self.menu = False
                elif not self.menu and not self.fault.get("no_menu"):
                    self.menu = True
                    if not self.fault.get("silent"):
                        self.add(type="speech", text="MENU")
            elif b == "down" and self.menu and not self.fault.get("silent_move"):
                self.add(type="speech", text="ITEM")
        if self.fault.get("warn") and a == "look":
            self.add(type="warn", text="mod broke")
        self.add(type="action", id=len(self.events) + 1, result="done", moved=1.0)
        return {"ok": True, "result": {"action_id": len(self.events)}}


def run(plan=None, **fault):
    fake = Fake(**fault)
    plan = plan or X.make_plan(7, 30)
    return fake, X.explore(Game(fake, sleep=lambda s: None), plan, sleep=lambda s: None)


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want!r}, got {got!r}")


def oracles(r):
    return {f["oracle"] for f in r["findings"]}


check("same seed, same plan", X.make_plan(3, 25), X.make_plan(3, 25))
check("another seed differs", X.make_plan(3, 25) == X.make_plan(4, 25), False)
fake, r = run()
check("clean game: no findings", r["findings"], [])
check("finishes", r["stopped_because"], "plan finished")
allowed = {("move", None), ("look", None), ("press", "crouch"), ("press", "cancel"), ("press", "inventory"),
           ("press", "map"), ("press", "down")}
check("only safe actions", set(fake.sent) <= allowed, True)
check("never confirms or interacts", any(b in ("confirm", "interact", "reload") for _, b in fake.sent), False)
check("menu closed at the end", fake.menu, False)
check("crouch back where it was", fake.crouch, False)
for fault, want in (("jump", "jump"), ("turn", "look-size"), ("crouch_stuck", "crouch-pair"), ("silent", "menu-silent"),
                    ("no_menu", "menu-not-seen"), ("silent_move", "menu-move-silent"), ("wrong", "target-distance"),
                    ("warn", "mod-warning"), ("menu_stuck", "menu-stuck")):
    val = {"jump": 20.0, "turn": 0.4, "wrong": 6}.get(fault, True)
    _, r = run(**{fault: val})
    check(fault, want in oracles(r), True)
_, r = run(hurt=3)
check("health drop halts", r["stopped_because"].startswith("health dropped"), True)
reports = X.defect_reports({"findings": [{"oracle": "jump", "step": 2, "evidence": "x"},
                                         {"oracle": "jump", "step": 5, "evidence": "x"}]}, 7, {})
check("duplicates merged, no cause claimed", (len(reports), reports[0]["classification"]),
      (1, "Megerősítetlen megfigyelés"))
print("exploratory selftest: ok")
