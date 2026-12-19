"""The autonomous session against a fake game and a temporary directory: state that
survives, findings, the repair loop's budgets and honesty, checkpoints, perception,
the MCP server. Nothing here touches the real game, the real saves or the git tags."""
import json
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", "..", "qa", "selftest"))
import core  # noqa: E402
import mcp_server  # noqa: E402
import ops  # noqa: E402
import perceive  # noqa: E402
import tools  # noqa: E402
import vision  # noqa: E402
from orchestrator import Orchestrator  # noqa: E402
from session import Game  # noqa: E402

# The play selftest's fake game: importing it runs its checks too, which is fine.
import test_play as TP  # noqa: E402


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want!r}, got {got!r}")


ops._git = lambda *a: (0, "")       # no tags in the real repository from a test
tmp = tempfile.mkdtemp()


def fresh():
    d = tempfile.mkdtemp(dir=tmp)
    store = core.Store(d)
    return store, core.Journal(d), d


# ---- state survives a restart ----------------------------------------------------------
store, journal, d = fresh()
store.data["campaign"]["objective"] = "Find the key"
store.set_phase("playing", "x")
again = core.Store(d)
check("the session is read back", (again.data["campaign"]["objective"], again.data["phase"]), ("Find the key", "playing"))
open(os.path.join(d, "session.json"), "w").write("{not json")
check("a broken file starts a clean session, not a crash", core.Store(d).data["phase"], "idle")

# ---- journal: written, timestamped, spoken once --------------------------------------
spoken = []


class Voice:
    def announce(self, kind, text):
        spoken.append((kind, text))


store, journal, d = fresh()
journal.game = Voice()
journal.log("action", "going to the door")
journal.log("action", "going to the door")            # the same text within seconds: spoken once
journal.log("dev", "building", speak=True)
journal.log("note", "silent", speak=False)
check("spoken", spoken, [("action", "going to the door"), ("action", "building")])
tail = journal.tail(10)
check("every line is written", len(tail), 4)
check("with a timestamp", tail[0][4] == "-" and "[action]" in tail[0], True)

# ---- perception rules ---------------------------------------------------------------
def obs(events=(), shown=None, screen=None):
    return {"state": {"interaction": {"prompt_shown": {"value": shown}}}, "events": list(events),
            "speech": [e for e in events if e["type"] == "speech"], "screen": screen}


f = perceive.evaluate(obs([{"type": "error", "text": "box_aim.lua:49: attempt to get length of 12", "seq": 1, "t": 1}]))
check("a mod error is a confirmed finding", (f[0]["class"], f[0]["component"], f[0]["severity"]), ("Confirmed", "mod", "high"))
check("qa lines are not the mod's defects", perceive.evaluate(obs([{"type": "warn", "text": "qa: request refused", "seq": 1, "t": 1}])), [])
speech = [{"type": "speech", "text": "Blocked", "seq": i, "t": i} for i in range(5)]
check("repeated speech is noise", [x["key"] for x in perceive.evaluate(obs(speech))], ["repeat:Blocked"])
check("not when it is spread out",
      perceive.evaluate(obs([{"type": "speech", "text": "Blocked", "seq": i, "t": i * 20} for i in range(5)])), [])
sub = {"seen": True, "text": {"subtitles": [{"text": "Leon you should not be here at night", "conf": 90}], "prompt": [], "top": []}}
check("a subtitle nobody announced", [x["key"] for x in perceive.evaluate(obs(screen=sub))], ["subtitle-not-announced"])
sub["text"]["subtitles"][0]["conf"] = 40
check("a doubtful reading is not evidence", perceive.evaluate(obs(screen=sub)), [])
check("an unseen screen is no evidence either", perceive.evaluate(obs(screen={"seen": False, "why": "x"})), [])
pr = {"seen": True, "text": {"subtitles": [], "prompt": [{"text": "Press F to open", "conf": 88}], "top": []}}
f = perceive.evaluate(obs(shown=False, screen=pr))
check("screen against telemetry, with the doubt recorded", (f[0]["class"], f[0]["confidence"]), ("Potential", "low"))
sl = perceive.evaluate_slice({"steps": [{"to": "Door", "kind": "Door", "before": 10, "after": 10, "said": ["Blocked"],
                                         "note": "no progress, given up on it"}], "shots": [], "mod_warnings": []})
check("a stuck target becomes a navigation finding", (sl[0]["key"], sl[0]["component"]), ("nav-stuck:Door:Door", "navigation"))

# ---- the screen is never captured unless the game is in front ----------------------
vision.find_window = lambda: None
check("no window, no capture", vision.scan()["seen"], False)

# ---- the watcher reads text only where the picture changed ---------------------------
import time as _time  # noqa: E402
from PIL import Image, ImageDraw  # noqa: E402

frames_made = {"n": 0, "visible": True}
ocr_calls = []


def fake_capture(path=None):
    if not frames_made["visible"]:
        raise vision.NotVisible("not in front")
    frames_made["n"] += 1
    img = Image.new("RGB", (800, 500), (10, 10, 10))
    if frames_made["n"] > 6:                       # a subtitle appears after a while
        ImageDraw.Draw(img).rectangle((120, 400, 700, 470), fill=(240, 240, 240))
    return img


vision.capture = fake_capture
vision.ocr = lambda img, region="full", **k: (ocr_calls.append(region) or
                                               ([{"text": "Leon, wait for me", "conf": 91}] if region == "subtitles" else []))
w = vision.Watcher(fps=40, ocr_gap=0.05, live=False).start()
_time.sleep(1.0)
frames_made["visible"] = False
_time.sleep(0.3)
w.stop()
got = w.collect()
st = got["stats"]
check("many pictures were taken", st["frames"] > 10, True)
check("the text was read only where it changed", ocr_calls.count("subtitles") < st["frames"] / 2, True)
check("the first look at each region is read, an unchanged picture is not", ocr_calls.count("top") <= 2, True)
check("the subtitle was read once, not once per picture", [l["text"] for l in got["text"]["subtitles"]], ["Leon, wait for me"])
check("a game that is not in front is counted, not captured", st["frames_missing"] > 0, True)
check("it says what it misses", "missed" in st["note"], True)
check("the next collection starts empty", w.collect()["text"]["subtitles"], [])

# ---- findings, repair need, regression ------------------------------------------------
store, journal, d = fresh()
orch = Orchestrator(store, journal, screen=False)
conf = perceive._finding("mod-error:x", "high", "Confirmed", "mod", "boom", ["e"], "high")
prob = perceive._finding("nav-stuck:a", "medium", "Probable", "navigation", "stuck", ["e"], "medium")
own = perceive._finding("agent-x", "high", "Confirmed", "agent", "agent bug", ["e"], "high")
check("new findings are reported once", len(orch.record_findings([conf, prob, own])), 3)
check("again: not new", orch.record_findings([conf]), [])
need = [f["key"] for f in orch.development_needed()]
check("a confirmed mod defect needs repair, a single probable one does not, the agent's own never",
      need, ["mod-error:x"])
orch.record_findings([prob, prob])
check("three sightings of a probable one do", sorted(f["key"] for f in orch.development_needed()),
      ["mod-error:x", "nav-stuck:a"])

# ---- the repair loop: bounded and honest ----------------------------------------------
r = ops.begin_fix(store, "mod-error:x", "the array has no length")
check("an attempt opens", (r["ok"], r["attempt"]), (True, 1))
check("it is in progress, no longer offered", [f["key"] for f in orch.development_needed()], ["nav-stuck:a"])
r = ops.finish_fix(store, "mod-error:x", {"static": True, "unit": True}, "read the elements instead")
check("tests outside the game never claim a fix in the game", (r["status"], "NOT verified" in r["claim"]),
      ("fixed_untested_in_game", True))
r = ops.finish_fix(store, "mod-error:x", {"static": True, "unit": True, "in_game": True}, "seen in the game log")
check("only an in-game check does", r["status"], "fixed_in_game")
orch.record_findings([conf])
check("a problem that comes back after an in-game fix is a regression",
      (store.data["findings"]["mod-error:x"]["status"], store.data["issues"]["mod-error:x"]["status"]),
      ("regressed", "open"))
for i in range(5):
    ops.begin_fix(store, "hard", "h")
    ops.finish_fix(store, "hard", {}, "nothing worked")
r = ops.begin_fix(store, "hard", "h")
check("after three attempts a human is asked", (r["ok"], store.data["issues"]["hard"]["status"]), (False, "needs_human"))
check("nothing to finish for an unknown finding", ops.finish_fix(store, "never-begun", {}, "x")["ok"], False)

# ---- verification reads the game's log, for the defect and for proof of running ---------
logfile = os.path.join(tmp, "game.log")
ops.game_log_path = lambda: logfile
open(logfile, "w").write("old line\n")
mark = ops.log_mark()
check("the mark is where the log ends", mark, 1)
open(logfile, "a").write("12:00:00 [info] box beacon ok\n")
r = ops.verify_in_game(mark, absent="box beacon:.*attempt", present="box beacon ok")
check("defect absent and the code seen running: in game", (r["ok"], r["level"]), (True, "in_game"))
open(logfile, "a").write("12:00:05 [warn] box beacon: x attempt to get length\n")
r = ops.verify_in_game(mark, absent="box beacon:.*attempt", present="box beacon ok")
check("defect seen again: not verified", (r["ok"], r["level"]), (False, None))
open(logfile, "w").write("old line\n")
r = ops.verify_in_game(1, absent="x")
check("a quiet log with no proof of running is not proof", (r["ok"], r["level"]), (False, None))
r = ops.verify_in_game(0, absent="x")
check("quiet without a proof pattern is only log_only", r["level"], "log_only")

# ---- checkpoints ------------------------------------------------------------------------
saves = os.path.join(tmp, "saves")
os.makedirs(saves)
open(os.path.join(saves, "slot1.bin"), "w").write("campaign")
os.environ["RE4_SAVE_DIR"] = saves
store, journal, d = fresh()
cp = ops.create_checkpoint(store, "before", directory=os.path.join(d, "cps"))
check("the save files are copied, not moved", (cp["save_files"], os.path.exists(os.path.join(saves, "slot1.bin"))), (1, True))
try:
    ops.restore_checkpoint(store, cp["id"])
    raise AssertionError("restoring without approval must not run")
except ops.ApprovalNeeded:
    pass
check("the current save is untouched", open(os.path.join(saves, "slot1.bin")).read(), "campaign")
ops.game_running = lambda: True
check("a running game blocks even an approved restore", ops.restore_checkpoint(store, cp["id"], approved=True)["ok"], False)
ops.game_running = lambda: False
open(os.path.join(saves, "slot1.bin"), "w").write("later progress")
r = ops.restore_checkpoint(store, cp["id"], approved=True)
check("an approved restore puts the old save back", open(os.path.join(saves, "slot1.bin")).read(), "campaign")
check("and keeps the replaced save", open(os.path.join(r["previous_save_copied_to"], "slot1.bin")).read(), "later progress")

# ---- a slice against the fake game: play, observe, judge, remember ---------------------
store, journal, d = fresh()
fake = TP.Fake(enemies=0, kind="Door")
fake.announced = []
orch = Orchestrator(store, journal, screen=False)
s = orch.slice(Game(fake, sleep=lambda x: None), 5)
check("the slice ran", store.data["slices"], 1)
check("the play memory is stored for the next slice", "failed" in store.data["memory"], True)
check("the campaign records the objective", store.data["campaign"]["objective"], "Reach the door")
check("and says so aloud once", len([h for h in store.data["campaign"]["history"]]), 1)
check("signal for a spent budget", orch.signal({"stopped_because": "time budget spent"}), "continue")
check("signal for a guard stop", orch.signal({"stopped_because": "test input stopped: x"}), "recover")
check("signal for an exhausted map", orch.signal({"stopped_because": "nothing left to walk to"}), "blocked")
check("the pause is a stop", orch.stop_reason(), None)
orch.request_stop()
check("a stop request is seen", orch.stop_reason(), "stop requested")
orch.clear_stop()

# ---- the tool registry and the MCP server ---------------------------------------------
check("no fake inventory", tools.call("get_inventory")["ok"], False)
check("unknown tools are refused", tools.call("rm_rf")["ok"], False)
check("bad arguments are refused", tools.call("get_findings", {"nope": 1})["ok"], False)
for name, (fn, desc, params) in tools.TOOLS.items():
    assert desc and isinstance(params, dict), name
r = mcp_server.handle({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
names = [t["name"] for t in r["result"]["tools"]]
check("the server lists the registry", sorted(names), sorted(tools.TOOLS))
r = mcp_server.handle({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "get_inventory"}})
check("a failed tool is flagged as an error", r["result"]["isError"], True)
check("a notification gets no answer", mcp_server.handle({"jsonrpc": "2.0", "method": "notifications/initialized"}), None)
check("an unknown method is an error", mcp_server.handle({"jsonrpc": "2.0", "id": 3, "method": "x"})["error"]["code"], -32601)
check("nothing in the registry runs arbitrary commands", [n for n in tools.TOOLS if n in ("shell", "exec", "run_command", "eval")], [])

print("agent selftest: ok")
