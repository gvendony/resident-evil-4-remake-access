"""The scenarios against a fake game: the verdicts must not flatter."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import scenarios as S  # noqa: E402


def field(v):
    return {"status": "confirmed", "value": v}


class Fake:
    def __init__(self, **kw):
        self.announced = []
        self.moved, self.speaks, self.enemy, self.result = 0.5, True, None, "done"
        self.weapon = {"id": 4, "name": "SG-09 R", "loaded": 8, "base_capacity": 10}
        self.grabbed, self.features, self.paused = False, {}, []
        self.ashley = {"status": "unavailable", "reason": "no support"}
        self.selected = None
        self.enemy_far = None   # an enemy that does not block, e.g. 40 m
        self.__dict__.update(kw)
        self.menu, self.yaw, self.events, self.id = False, 0.0, [], 0
        self.later, self.polled = None, False

    def add(self, **e):
        e["seq"] = len(self.events) + 1
        self.events.append(e)

    def request(self, command, params=None):
        params = params or {}
        if command == "announce":
            self.announced.append((params["kind"], params["text"], params.get("result")))
            return {"ok": True, "result": {"announced": True}}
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
            dist = self.enemy or self.enemy_far
            enemies = [{"distance": dist, "position": {"x": 0, "z": dist}, "health": 50}] if dist else None
            sel = ({"status": "confirmed", "value": self.selected} if self.selected
                   else {"status": "unavailable", "reason": "none"})
            return {"ok": True, "result": {
                "player": {"position": field({"x": 0, "y": 0, "z": 0}), "view_yaw": field(self.yaw)},
                "interaction": {"menu_open": field(self.menu), "mod_list_open": field(False),
                                "grabbed": field(self.grabbed)},
                "enemies": field(enemies), "weapon": field(self.weapon), "ashley": self.ashley,
                "mod": {"features": self.features, "paused_by_test": self.paused},
                "navigation": {"selected_target": sel, "next_waypoint": field({"x": 1, "z": 1})},
                "targets": field([{"name": "Door", "kind": "Door", "distance": 10,
                                   "position": {"x": 0, "y": 0, "z": 10}}])}}
        if params.get("action") == "press" and self.grabbed:
            return {"ok": False, "error": {"code": "refused", "message": "a grab or quick time event is happening"}}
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


ALL = ["DETECT-001", "NAV-001", "NAV-002", "SPEECH-001", "NAV-003", "COMBAT-001", "COMBAT-002", "SAFETY-001",
       "QTE-001", "ASHLEY-001", "NAV-004"]
healthy = verdicts(Fake())
check("every scenario is listed", sorted(healthy), sorted(ALL))
check("healthy, nothing available is not_run", healthy, {
    "DETECT-001": "pass", "NAV-001": "pass", "NAV-002": "pass", "SPEECH-001": "not_verified", "NAV-003": "not_run",
    "COMBAT-001": "pass", "COMBAT-002": "not_run", "SAFETY-001": "not_run", "QTE-001": "not_run",
    "ASHLEY-001": "not_run", "NAV-004": "not_run"})
check("blocked by a wall", verdicts(Fake(moved=0.0))["NAV-001"], "fail")
check("silent menu", verdicts(Fake(speaks=False))["SPEECH-001"], "fail")
near = verdicts(Fake(enemy=5))
check("enemy near: input scenarios not run", (near["NAV-001"], near["NAV-002"], near["SPEECH-001"]),
      ("not_run", "not_run", "not_run"))
check("enemy near: the enemy can be read", near["COMBAT-002"], "pass")
stopped = verdicts(Fake(result="aborted"))
check("stopped", (stopped["NAV-001"], stopped["NAV-002"], stopped["SPEECH-001"]), ("error", "not_run", "not_run"))

# Announcements: each scenario is named, each verdict is announced, errors too; none of it sends input.
fake = Fake(result="aborted")
S.run(S.Game(fake, sleep=lambda s: None), ["NAV-001", "NAV-002"], False)
kinds = [k for k, _, _ in fake.announced]
check("scenario then error then result", kinds[:3], ["scenario", "error", "result"])
check("the verdict travels with the result", fake.announced[2][2], "error")
check("the next scenario is announced as not run", fake.announced[-1][2], "not_run")


class Broken:
    def request(self, command, params=None):
        raise OSError("no connection")


S.Game(Broken()).announce("error", "x")   # must not raise
print("announcements ok")

# Weapons: a knife has no magazine and is still read; a missing weapon is not_run, never a pass.
check("no weapon", verdicts(Fake(weapon=None))["COMBAT-001"], "not_run")
check("knife", verdicts(Fake(weapon={"id": 1, "name": "Knife", "loaded": None, "base_capacity": None}))["COMBAT-001"], "pass")
check("broken loaded count", verdicts(Fake(weapon={"id": 4, "name": "SG-09 R", "loaded": "x", "base_capacity": 10}))["COMBAT-001"], "fail")
check("nameless weapon", verdicts(Fake(weapon={"id": 4, "name": "", "loaded": 1, "base_capacity": 10}))["COMBAT-001"], "fail")

# Automatic features: paused when on, left to the user with a threat, never flattered.
on = {"auto_pickup": True, "combat_autopilot": True}
check("paused", verdicts(Fake(features=on, paused=["auto pick up", "combat autopilot"]))["SAFETY-001"], "pass")
check("on but not paused", verdicts(Fake(features=on, paused=["auto pick up"]))["SAFETY-001"], "fail")
check("none on", verdicts(Fake(features={}))["SAFETY-001"], "not_run")
check("threat, nothing paused", verdicts(Fake(features=on, enemy=8))["SAFETY-001"], "pass")
check("threat, but still paused", verdicts(Fake(features=on, enemy=8, paused=["auto pick up"]))["SAFETY-001"], "fail")

# A grab: only the refusal is checked.
check("grab refused", verdicts(Fake(grabbed=True))["QTE-001"], "pass")
check("grab, qte answer paused", verdicts(Fake(grabbed=True, features={"qte_auto": True},
                                               paused=["automatic quick time events"]))["QTE-001"], "fail")

# Ashley: no data means not_run; data without a check is not_verified, never pass.
check("ashley data", verdicts(Fake(ashley={"status": "confirmed", "value": {}}))["ASHLEY-001"], "not_verified")

# The selected target.
good = {"name": "Door", "distance": 10, "position": {"x": 0, "z": 10}}
check("target agrees", verdicts(Fake(selected=good))["NAV-004"], "pass")
check("target distance wrong", verdicts(Fake(selected=dict(good, distance=25)))["NAV-004"], "fail")
print("scenario selftest: ok")
