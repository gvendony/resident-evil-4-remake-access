"""The playing loop against a fake game: what it fights, when it stops, what it records."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import play as P  # noqa: E402
from session import Game  # noqa: E402


def field(v):
    return {"status": "confirmed", "value": v}


class Fake:
    def __init__(self, enemies=1, outcome="hit", health=1000, loaded=10, capacity=10, grabbed=False, refuse=None, kind="Objective", low=False, door_prompt=False, locked=False, key_list=False, stuck_menu=False, lock_data=None, key_hint=None, cutscene_for=0):
        self.cutscene_for = cutscene_for
        self.key_hint = key_hint
        self.lock_data = lock_data
        self.key_list, self.stuck_menu, self.menu = key_list, stuck_menu, False
        self.door_prompt, self.locked = door_prompt, locked
        self.kind = kind
        self.low, self.crouching = low, False
        self.announced = []
        self.enemies, self.outcome, self.health, self.loaded = enemies, outcome, health, loaded
        self.capacity, self.grabbed, self.refuse = capacity, grabbed, refuse
        self.goal, self.events, self.sent, self.hp_after = 40.0, [], [], None

    def add(self, **e):
        e["seq"] = len(self.events) + 1
        self.events.append(e)

    def request(self, command, params=None):
        params = params or {}
        if command == "announce":
            self.announced.append((params["kind"], params["text"], params.get("result")))
            return {"ok": True, "result": {"announced": True}}
        if command == "events":
            new = [e for e in self.events if e["seq"] > params["since"]]
            return {"ok": True, "result": {"events": new or None, "more": False, "last_seq": len(self.events)}}
        if command == "state":
            enemies = [{"distance": 8.0, "position": {"x": 0, "z": 8}, "health": 50}] * self.enemies or None
            goal = {"name": "Goal", "kind": self.kind, "distance": self.goal, "position": {"x": 0, "z": self.goal}}
            return {"ok": True, "result": {
                "player": {"position": field({"x": 0, "z": 0}), "health": field(self.health),
                           "crouching": field(self.crouching),
                           "health_max": field(1000)},
                "interaction": {"menu_open": field(self.menu), "mod_list_open": field(False), "grabbed": field(self.grabbed)},
                "enemies": field(enemies),
                "weapon": field({"id": 1, "name": "SG-09 R", "loaded": self.loaded, "base_capacity": self.capacity}),
                "targets": field([goal] if self.goal > 2.5 else []),
                "navigation": {"selected_target": field({"name": "Objective", "distance": self.goal})},
                "game": {"objective": ({"status": "unavailable"} if self.__dict__.get("cutscene_polls", 0) > 0 and not self.__dict__.update(cutscene_polls=self.cutscene_polls - 1) else field("Reach the door")), "area_maps": field(["Loc4000"])}}}
        a = params["action"]
        self.sent.append((a, params.get("button")))
        if a == "open_door" and self.key_list:
            self.menu = True
        if a == "press" and params.get("button") == "cancel" and not self.stuck_menu:
            self.menu = False
        if a == "open_door" and self.locked:
            return {"ok": False, "error": {"code": "refused", "message": "the door is locked and needs Old Key"}}
        if a == "interact_here":
            self.cutscene_polls = self.cutscene_for
        if a == "follow" and self.key_hint and self.goal - 10 <= 3:
            self.add(type="speech", text=self.key_hint)
        if a == "follow" and self.door_prompt and self.goal - 10 <= 3:
            self.add(type="speech", text="F or Enter.")
        if self.refuse and a == "shoot":
            return {"ok": False, "error": {"code": "refused", "message": self.refuse}}
        extra = {}
        if a == "open_door" and self.lock_data:
            extra = dict(lock_data=self.lock_data)
        if a in ("walk", "follow") and (not self.low or self.crouching):
            self.goal = max(0.0, self.goal - 10)
        if a == "press" and params.get("button") == "crouch":
            self.crouching = not self.crouching
        if a == "press" and params.get("button") == "reload":
            self.loaded = 10
        if a == "shoot":
            self.loaded -= 1
            extra = dict(fired=True, outcome=self.outcome, distance=8.0, offset_at_fire=0.04, hp_before=50, hp_after=20,
                         ammo_before=self.loaded + 1, ammo_after=self.loaded)
            self.enemies = 0 if self.outcome == "hit" else self.enemies
        self.add(type="action", id=len(self.events) + 1, result="done", moved=0.0, **extra)
        return {"ok": True, "result": {"action_id": len(self.events)}}


def run(fake, **kw):
    return P.play(Game(fake, sleep=lambda s: None), log=lambda *a: None, **kw)


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want!r}, got {got!r}")


f = Fake()
r = run(f)
check("fights first, then goes on with the mod's navigation", [a for a, _ in f.sent[:4]],
      ["shoot", "select", "press", "follow"])
check("never the auto walk", "walk" in [a for a, _ in f.sent], False)
check("the face key is pressed", f.sent[2], ("press", "face"))
check("a hit is recorded", [s["outcome"] for s in r["shots"]], ["hit"])
check("arrives and stops", r["stopped_because"], "nothing left to walk to")
check("calibration counts it", (r["calibration"]["all"]["hit"], r["calibration"]["5_to_10m"]["shots"]), (1, 1))
check("the offset bucket", r["calibration"]["offset_under_0.05"]["shots"], 1)

r = run(Fake(outcome="missed, no damage seen"), budget=0.001, clock=iter(range(0, 100, 1)).__next__)
check("budget ends the run", r["stopped_because"], "time budget spent")

f = Fake(enemies=0, kind="Door")
r = run(f)
check("no quest point: goes to a door, steps forward and turns again before following",
      ([a for a, _ in f.sent[:5]], r["stopped_because"]),
      (["select", "press", "move", "press", "follow"], "nothing left to walk to"))
check("no auto walk here either", "walk" in [a for a, _ in f.sent], False)
f = Fake(enemies=0, kind="Person")
check("a person is not a place to walk to", run(f)["stopped_because"], "nothing left to walk to")
check("and nothing was sent", f.sent, [])
f = Fake(enemies=0, kind="Door")
run(f)
kinds = [k for k, _, _ in f.announced]
check("play starts, goes, completes", (kinds[0], kinds[-1]), ("started", "completed"))
check("going to a target is announced once per target", [t for k, t, _ in f.announced if t.startswith("going to")].__len__() >= 1, True)
f = Fake(health=300)
run(f)
check("a halt is announced as an error", [k for k, _, _ in f.announced][-2:], ["error", "completed"])
f = Fake(loaded=0)
run(f)
check("a recovery is announced", "recovery" in [k for k, _, _ in f.announced], True)
f = Fake(enemies=0, low=True)
r = run(f)
check("something low in the way: crouches once, then gets on", [b for a, b in f.sent if a == "press"][:1], ["face"])
check("it crouched", ("press", "crouch") in f.sent, True)
check("the goal was reached after crouching", r["stopped_because"], "nothing left to walk to")
check("a recovery was announced", "crouching" in " ".join(t for k, t, _ in f.announced if k == "recovery"), True)
f = Fake(enemies=0, kind="Door", door_prompt=True)
r = run(f)
check("at the door the test opens it", ("open_door", None) in f.sent, True)
check("not before the game offers it", [a for a, _ in f.sent].index("open_door") > [a for a, _ in f.sent].index("follow"), True)
# A locked door: F is tried (the key may be in the bag); without it the key item list opens,
# Escape closes it, and the door is left.
f = Fake(enemies=0, kind="Door", door_prompt=True, key_list=True, lock_data="Old Key")
r = run(f)
check("a locked door is tried once", [a for a, _ in f.sent].count("open_door"), 1)
check("the key list is closed", ("press", "cancel") in f.sent, True)
check("it says what is missing", any("no key for Goal, it needs Old Key" in t for k, t, _ in f.announced), True)
check("a recovery, not an error", "error" in [k for k, _, _ in f.announced][1:-1], False)
# With the key: no menu opens, the door opens, and it is said so.
f = Fake(enemies=0, kind="Door", door_prompt=True, lock_data="Old Key")
run(f)
check("the key was in the bag", any("was locked and opened with the key" in t for k, t, _ in f.announced), True)
check("no Escape needed", ("press", "cancel") in f.sent, False)
# What counts as news of a key.
check("a pickup counts", P.key_news(["Picked up Old Key"]), True)
check("a path line does not", P.key_news(["Path to Hunter's Lodge Key, walk 15 meters"]), False)
check("the key item tab does not", P.key_news(["Key items & treasures tab"]), False)
check("a lock warning does not", P.key_news(["Locked door with planks here. Its key is in the room to the north"]), False)
f = Fake(enemies=0, kind="Door", door_prompt=True, key_list=True)
r = run(f)
check("the key item list is closed with Escape", ("press", "cancel") in f.sent, True)
check("only after the door was tried", [a for a, _ in f.sent].index("open_door") < f.sent.index(("press", "cancel")), True)
check("the run went on", r["stopped_because"], "nothing left to walk to")
check("it was announced", any("key item list" in t for k, t, _ in f.announced), True)
f = Fake(enemies=0, kind="Door", key_hint="Plank door: press F, then Enter twice to use the Hunter's Lodge Key. Then step right to the handle and press F to open")
run(f)
acts = [a for a, _ in f.sent]
check("the mod's key hint is acted on: use the key, then step to the side it named",
      acts[acts.index("use_key"):acts.index("use_key") + 2] if "use_key" in acts else None, ["use_key", "move"])
f = Fake(enemies=0, kind="Door", key_hint="Here: Curtain in the basement: press F to push it aside. A cutscene follows", cutscene_for=3)
r = run(f)
acts = [a for a, _ in f.sent]
check("F is pressed at the curtain place", "interact_here" in acts, True)
check("the test waits for the cutscene and says so", [t for k, t, _ in f.announced if "cutscene" in t][:2],
      ["a cutscene follows, waiting for it to end", "the cutscene ended, playing on"])
f = Fake(enemies=0, kind="Door", door_prompt=True, key_list=True, stuck_menu=True)
r = run(f)
check("a menu that will not close stops the run", r["stopped_because"], "a menu is still open after Escape")
check("Escape was tried three times", f.sent.count(("press", "cancel")), 3)
f = Fake(enemies=0, kind="Door")
run(f)
check("no prompt, no door opening", ("open_door", None) in f.sent, False)
check("low health stops", run(Fake(health=300))["stopped_because"], "health is 30 percent, below the limit")
check("a grab hands over", run(Fake(grabbed=True))["stopped_because"], "a grab or quick time event: the user takes over")
check("no knife fighting", run(Fake(capacity=0))["stopped_because"], "no gun in hand: not fighting with a knife")
f = Fake(loaded=0)
r = run(f)
check("reloads an empty gun first", [a for a, b in f.sent[:2]], ["press", "shoot"])
check("test combat off ends the run", run(Fake(refuse="test combat is off in the settings menu"))["stopped_because"],
      "shoot refused: test combat is off in the settings menu")
check("a target list ends the run", run(Fake(refuse="a target list is set; clear it first"))["stopped_because"],
      "shoot refused: a target list is set; clear it first")
cal = P.calibration([{"fired": True, "outcome": "hit", "distance": 3, "offset_at_fire": 0.02},
                     {"fired": True, "outcome": "missed, no damage seen", "distance": 12, "offset_at_fire": 0.2},
                     {"fired": True, "outcome": "uncertain, nothing seen", "distance": 6, "offset_at_fire": 0.07},
                     {"fired": False}])
check("never steady is counted apart", (cal["attempts"], cal["never_steady"]), (4, 1))
check("uncertain is not a hit", (cal["all"]["hit"], cal["all"]["missed"], cal["all"]["uncertain"]), (1, 1, 1))
print("play selftest: ok")
