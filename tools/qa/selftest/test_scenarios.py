"""The scenarios against a fake game: the verdicts must not flatter."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import scenarios as S  # noqa: E402


def field(v):
    return {"status": "confirmed", "value": v}


class Fake:
    def __init__(self, **kw):
        self.moved, self.speaks, self.enemy, self.result = 0.5, True, None, "done"
        self.__dict__.update(kw)
        self.menu, self.yaw, self.events, self.id = False, 0.0, [], 0
        self.later, self.polled = None, False

    def add(self, **e):
        e["seq"] = len(self.events) + 1
        self.events.append(e)

    def request(self, command, params=None):
        params = params or {}
        if command == "events":
            # An action's result shows up only after one empty poll.
            if self.later and params["since"] < 10 ** 9:
                if self.polled:
                    self.add(**self.later)
                    self.later, self.polled = None, False
                else:
                    self.polled = True
            new = [e for e in self.events if e["seq"] > params["since"]]
            # As the game writes it: an empty list arrives as null.
            return {"ok": True, "result": {"events": new or None, "more": False, "last_seq": len(self.events)}}
        if command == "state":
            enemies = [{"distance": self.enemy}] if self.enemy else None
            return {"ok": True, "result": {
                "player": {"position": field({"x": 0, "y": 0, "z": 0}), "view_yaw": field(self.yaw)},
                "interaction": {"menu_open": field(self.menu), "mod_list_open": field(False)},
                "enemies": field(enemies),
                "targets": field([{"name": "Door", "kind": "Door", "distance": 10,
                                   "position": {"x": 0, "y": 0, "z": 10}}])}}
        self.id += 1
        if params["action"] == "look":
            self.yaw -= params["degrees"]
        if params.get("button") == "cancel":
            self.menu = not self.menu
        if params.get("button") in ("cancel", "down") and self.speaks:
            self.add(type="speech", text="Resume" if params["button"] == "cancel" else "Options")
        self.later = dict(type="action", id=self.id, result=self.result, moved=self.moved)
        return {"ok": True, "result": {"action_id": self.id}}


def verdicts(fake, **kw):
    results = S.run(S.Game(fake, sleep=lambda s: None), kw.get("ids"), False)
    return {r["id"]: r["verdict"] for r in results}


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want}, got {got}")


check("healthy", verdicts(Fake()), {"DETECT-001": "pass", "NAV-001": "pass", "NAV-002": "pass",
                                    "SPEECH-001": "not_verified", "NAV-003": "not_run"})
check("blocked by a wall", verdicts(Fake(moved=0.0))["NAV-001"], "fail")
check("silent menu", verdicts(Fake(speaks=False))["SPEECH-001"], "fail")
check("enemy near", verdicts(Fake(enemy=5))["NAV-001"], "not_run")
stopped = verdicts(Fake(result="aborted"))
check("stopped", (stopped["NAV-001"], stopped["NAV-002"], stopped["SPEECH-001"]), ("error", "not_run", "not_run"))
print("scenario selftest: ok")
