"""The explorer against a fake game: it must stop when it should, and call
stuck what is stuck."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import explorer as E  # noqa: E402
from session import Game  # noqa: E402


def field(v):
    return {"status": "confirmed", "value": v}


class Fake:
    """One walker on a line; targets lie ahead on x."""

    def __init__(self, targets=((10, "Door"), (25, "Item")), stuck=False, enemy_at=None, hurt_at=None, menu_at=None):
        self.x, self.targets, self.stuck = 0.0, [list(t) for t in targets], stuck
        self.enemy_at, self.hurt_at, self.menu_at = enemy_at, hurt_at, menu_at
        self.selected, self.events, self.walks, self.health = None, [], 0, 100

    def add(self, **e):
        e["seq"] = len(self.events) + 1
        self.events.append(e)

    def request(self, command, params=None):
        params = params or {}
        if command == "events":
            new = [e for e in self.events if e["seq"] > params["since"]]
            return {"ok": True, "result": {"events": new or None, "more": False, "last_seq": len(self.events)}}
        if command == "state":
            near = [{"x": t[0], "name": t[1]} for t in self.targets]
            tg = [{"name": n, "kind": "Door" if n == "Door" else "Item", "distance": round(abs(x - self.x), 1),
                   "position": {"x": x, "z": 0}} for x, n in sorted(self.targets, key=lambda t: abs(t[0] - self.x))]
            enemies = [{"distance": 10}] if self.enemy_at is not None and self.walks >= self.enemy_at else None
            menu = self.menu_at is not None and self.walks >= self.menu_at
            health = 50 if self.hurt_at is not None and self.walks >= self.hurt_at else self.health
            sel = None
            if self.selected:
                sel = field({"name": self.selected[1], "distance": round(abs(self.selected[0] - self.x), 1)})
            return {"ok": True, "result": {
                "player": {"position": field({"x": self.x, "y": 0, "z": 0}), "health": field(health)},
                "interaction": {"menu_open": field(menu), "mod_list_open": field(False), "prompt_shown": field(False)},
                "enemies": field(enemies), "targets": field(tg),
                "navigation": {"selected_target": sel or {"status": "unavailable"},
                               "next_waypoint": field({"x": 1})},
                "game": {}}}
        a = params["action"]
        if a == "select":
            same = [t for t in sorted(self.targets, key=lambda t: abs(t[0] - self.x))
                    if (t[1] == "Door") == (params["kind"] == "Door")]
            self.selected = same[params["index"] - 1]
        if a == "walk":
            self.walks += 1
            if not self.stuck:
                step = min(8.0, abs(self.selected[0] - self.x))
                self.x += step if self.selected[0] > self.x else -step
        self.add(type="action", id=len(self.events) + 1, result="done", moved=0.0)
        return {"ok": True, "result": {"action_id": len(self.events)}}


def run(fake, **kw):
    return E.explore(Game(fake, sleep=lambda s: None), **kw)


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want!r}, got {got!r}")


r = run(Fake())
check("reaches both", (r["visited"], r["stopped_because"]), (2, "nothing left to visit nearby"))
r = run(Fake(), max_steps=1)
check("step limit", r["stopped_because"], "step limit reached")
r = run(Fake(stuck=True))
check("stuck is reported", [d["kind"] for d in r["defects"]], ["stuck", "stuck"])
check("and given up on", r["gave_up_on"], 2)
check("stuck report", E.defect_reports(r, {})[0]["classification"], "Confirmed observation, cause unknown")
check("enemy", run(Fake(enemy_at=1))["stopped_because"], "an enemy is 10 m away; no fighting")
check("health", run(Fake(hurt_at=1))["stopped_because"], "health dropped from 100 to 50")
check("menu", run(Fake(menu_at=1))["stopped_because"], "a menu opened")
check("mode objective", run(Fake(), mode="objective")["stopped_because"], "no objective to follow")
print("explorer selftest: ok")
