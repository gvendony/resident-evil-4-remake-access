"""The agent's tools, one registry for the command line (agent.py) and the MCP
server (mcp_server.py). Every tool returns a dict with `ok` and, where a fact
is not certain or cannot be had, an `uncertain` or `error` entry saying so. No
tool returns a made-up success: what the mod cannot read is reported as
unavailable (the inventory and the chapter number are two such cases).
"""
import json
import os
import re
import subprocess
import sys
import time

import core
import ops
import vision

sys.path.insert(0, os.path.join(core.ROOT, "tools", "qa"))
import client as C  # noqa: E402
import session as S  # noqa: E402

QA_DIR = os.path.join(C.GAME_DIR, "reframework", "data", "re4access_qa")


def _store():
    return core.Store()


def _game():
    client = C.Client(QA_DIR)
    if client.status() is None:
        return None, {"ok": False, "error": "not connected: is the game running with the Test bridge on?"}
    return S.Game(client), None


def _fields(state, *path):
    cur = state
    for p in path:
        cur = cur.get(p) if isinstance(cur, dict) else None
    return cur


def _field_value(f):
    if f is None:
        return {"value": None, "uncertain": "not in the state"}
    if f.get("status") == "unavailable":
        return {"value": None, "uncertain": f.get("reason", "unavailable")}
    out = {"value": f.get("value"), "status": f.get("status")}
    if f.get("status") == "estimated":
        out["uncertain"] = f.get("note", "estimated")
    return out


# ---- observation --------------------------------------------------------------------
def get_game_state():
    g, err = _game()
    return err or {"ok": True, "state": g.state()}


def get_current_objective():
    g, err = _game()
    if err:
        return err
    s = g.state()
    return {"ok": True, "objective": _field_value(_fields(s, "game", "objective")),
            "chapter": _field_value(_fields(s, "game", "chapter")),
            "area_maps": _field_value(_fields(s, "game", "area_maps"))}


def get_player_status():
    g, err = _game()
    if err:
        return err
    p = g.state()["player"]
    return {"ok": True, **{k: _field_value(v) for k, v in p.items()}}


def get_nearby_enemies():
    g, err = _game()
    return err or {"ok": True, "enemies": _field_value(g.state()["enemies"])}


def get_nearby_objects(kind=None):
    g, err = _game()
    if err:
        return err
    t = _field_value(g.state()["targets"])
    if kind and isinstance(t.get("value"), list):
        t["value"] = [x for x in t["value"] if x.get("kind") == kind]
    return {"ok": True, "targets": t}


def get_inventory():
    return {"ok": False, "error": "the mod cannot read the inventory yet: it has no inventory reader. "
            "Use capture_game_screen with the inventory open, or add a reader to the mod."}


def get_mod_events(since=0):
    g, err = _game()
    return err or {"ok": True, "events": g.events(int(since))[-100:]}


def get_speech_log(count=20):
    g, err = _game()
    if err:
        return err
    ev = [e for e in g.events(0) if e.get("type") == "speech"]
    return {"ok": True, "speech": [{"t": e["t"], "text": e["text"], "interrupt": e.get("interrupt")}
                                   for e in ev[-int(count):]],
            "uncertain": "this is what the mod asked the screen reader to say, not proof that it was heard"}


def capture_game_screen(save=True):
    """A snapshot of the screen with OCR. Only while the game is the window in front."""
    path = os.path.join(core.DIR, "shots", f"screen-{time.strftime('%Y%m%d-%H%M%S')}.png") if save else None
    r = vision.scan(save_to=path)
    r["ok"] = bool(r.get("seen"))
    if not r["ok"]:
        r["error"] = r.get("why")
    else:
        r["file"] = path
        r["uncertain"] = "OCR is approximate: see each line's conf (0 to 100)"
    return r


def get_campaign_progress():
    d = _store().data
    c = d["campaign"]
    return {"ok": True, "objective": c["objective"], "area": c["area"], "position": c["position"],
            "chapter": c["chapter"], "chapter_uncertain": "the chapter number cannot be read from the game"
            if not c["chapter"] else None,
            "objective_changes": c["objective_changes"], "recent_objectives": c["history"][-5:],
            "play_minutes": round(d["play_seconds"] / 60, 1), "slices": d["slices"]}


def get_agent_status():
    from orchestrator import Orchestrator
    st = _store()
    o = Orchestrator(st, core.Journal())
    d = st.data
    return {"ok": True, "phase": d["phase"], "reason": d["phase_reason"], "spoken": o.describe(),
            "open_findings": [k for k, f in d["findings"].items() if f["status"] in ("open", "regressed")],
            "need_repair": [f["key"] for f in o.development_needed()],
            "issues": {k: v["status"] for k, v in d["issues"].items()}, "log_tail": o.journal.tail(8)}


def get_findings(only_open=True):
    d = _store().data
    return {"ok": True, "findings": [f for f in d["findings"].values()
                                     if not only_open or f["status"] in ("open", "regressed")]}


def inspect_mod_logs(count=40, pattern=None):
    try:
        with open(ops.game_log_path(), encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines()
    except OSError as e:
        return {"ok": False, "error": str(e)}
    if pattern:
        lines = [l for l in lines if re.search(pattern, l)]
    return {"ok": True, "lines": lines[-int(count):]}


# ---- control ------------------------------------------------------------------------
def send_game_input(action, params=None):
    """One validated action through the QA bridge (the mod checks it against its allowlist and
    the guard program must be armed)."""
    try:
        with S.armed(QA_DIR, 30, observe_near=True) as (client, game):
            r = game.act(action, **(params or {}))
            return {"ok": True, "result": r}
    except S.NotReady as e:
        return {"ok": False, "error": str(e)}
    except (S.Skip, S.Stopped) as e:
        return {"ok": False, "error": str(e)}


def release_all_inputs():
    g, err = _game()
    if err:
        return err
    r = g.ask("act", {"action": "stop"})
    return {"ok": bool(r.get("ok")), "result": r.get("result"), "error": (r.get("error") or {}).get("message")}


def pause_gameplay():
    from orchestrator import Orchestrator
    st = _store()
    Orchestrator(st, core.Journal()).request_stop()
    st.set_phase("paused", "pause requested")
    return {"ok": True, "note": "the running session ends its current slice and stops"}


def resume_gameplay():
    from orchestrator import Orchestrator
    st = _store()
    Orchestrator(st, core.Journal()).clear_stop()
    st.set_phase("playing", "resumed")
    return {"ok": True, "note": "start the session with agent.py run to play on"}


def run_qa_test(ids=""):
    code, out = ops._run([sys.executable, os.path.join(core.ROOT, "tools", "qa", "scenarios.py"), *ids.split()],
                         timeout=600)
    return {"ok": code == 0, "exit_code": code, "tail": out.strip().splitlines()[-15:]}


# ---- development --------------------------------------------------------------------
def run_mod_tests(build=False):
    return ops.run_checks(build=bool(build))


def build_mod():
    return ops.run_checks(build=True)


def reload_lua_scripts():
    mark = ops.log_mark()
    r = ops.deploy()
    r["log_mark"] = mark
    r["note"] = "REFramework reloads the Lua scripts of a running game; a changed plugin DLL needs the game closed"
    return r


def create_checkpoint(label=""):
    return ops.create_checkpoint(_store(), label)


def restore_checkpoint(checkpoint_id, approved=False):
    try:
        return ops.restore_checkpoint(_store(), checkpoint_id, approved=bool(approved))
    except ops.ApprovalNeeded as e:
        return {"ok": False, "needs_approval": True, "error": str(e)}


def begin_fix(key, hypothesis):
    return ops.begin_fix(_store(), key, hypothesis)


def verify_in_game(mark, absent=None, present=None):
    return ops.verify_in_game(int(mark), absent, present)


def finish_fix(key, summary, static=False, unit=False, integration=False, in_game=False):
    return ops.finish_fix(_store(), key, {"static": static, "unit": unit, "integration": integration,
                                          "in_game": in_game}, summary)


def rollback_fix(key):
    return ops.rollback(_store(), key)


P = lambda t, d, req=True: {"type": t, "description": d, "required": req}  # noqa: E731
TOOLS = {
    "get_agent_status": (get_agent_status, "Phase, open findings, repairs needed, and the log's tail.", {}),
    "get_game_state": (get_game_state, "The mod's complete state snapshot with per-field confidence.", {}),
    "get_current_objective": (get_current_objective, "Objective, chapter (unavailable) and area.", {}),
    "get_campaign_progress": (get_campaign_progress, "The session's campaign record.", {}),
    "get_player_status": (get_player_status, "Position, health, crouching, weapon raised.", {}),
    "get_inventory": (get_inventory, "Not available: the mod has no inventory reader.", {}),
    "get_nearby_enemies": (get_nearby_enemies, "Enemies in range.", {}),
    "get_nearby_objects": (get_nearby_objects, "Map targets in range, optionally of one kind.",
                           {"kind": P("string", "Door, Item, Object, Ladder, Document, Person, Objective", False)}),
    "get_mod_events": (get_mod_events, "The mod's numbered events after a sequence number.",
                       {"since": P("integer", "sequence number", False)}),
    "get_speech_log": (get_speech_log, "What the mod asked the screen reader to say.",
                       {"count": P("integer", "how many lines", False)}),
    "capture_game_screen": (capture_game_screen, "Snapshot with OCR; only while the game is in front.",
                            {"save": P("boolean", "keep the image", False)}),
    "send_game_input": (send_game_input, "One validated action through the QA bridge.",
                        {"action": P("string", "move, press, follow, look, select, shoot, open_door, use_key, stop"),
                         "params": P("object", "the action's parameters", False)}),
    "release_all_inputs": (release_all_inputs, "Ends the running action and releases its keys.", {}),
    "pause_gameplay": (pause_gameplay, "Asks the running session to stop after its slice.", {}),
    "resume_gameplay": (resume_gameplay, "Clears a pause.", {}),
    "get_findings": (get_findings, "The accessibility findings of the session.",
                     {"only_open": P("boolean", "only open ones", False)}),
    "run_qa_test": (run_qa_test, "Runs QA scenarios (the QA system is one of the tools).",
                    {"ids": P("string", "scenario ids separated by spaces; empty for all", False)}),
    "inspect_mod_logs": (inspect_mod_logs, "The game-side mod log.",
                         {"count": P("integer", "lines", False), "pattern": P("string", "regex filter", False)}),
    "run_mod_tests": (run_mod_tests, "Syntax checks and all test suites.", {"build": P("boolean", "build first", False)}),
    "build_mod": (build_mod, "Builds the plugin and runs the checks.", {}),
    "reload_lua_scripts": (reload_lua_scripts, "Deploys the mod; Lua hot reloads in a running game.", {}),
    "create_checkpoint": (create_checkpoint, "Copy the save files and tag the code.",
                          {"label": P("string", "a name", False)}),
    "restore_checkpoint": (restore_checkpoint, "Puts a checkpoint's saves back. Needs approval and a closed game.",
                           {"checkpoint_id": P("string", "id"), "approved": P("boolean", "the user approved", False)}),
    "begin_fix": (begin_fix, "Opens a bounded repair attempt on a finding.",
                  {"key": P("string", "finding key"), "hypothesis": P("string", "the specific hypothesis")}),
    "verify_in_game": (verify_in_game, "Reads the game log after a reload for a defect and for proof the code ran.",
                       {"mark": P("integer", "log_mark from reload_lua_scripts"),
                        "absent": P("string", "regex that must not appear", False),
                        "present": P("string", "regex that must appear", False)}),
    "finish_fix": (finish_fix, "Closes an attempt with the evidence levels that really ran.",
                   {"key": P("string", "finding key"), "summary": P("string", "what changed"),
                    "static": P("boolean", "syntax checks passed", False), "unit": P("boolean", "tests passed", False),
                    "integration": P("boolean", "integration tests passed", False),
                    "in_game": P("boolean", "verified in the running game", False)}),
    "rollback_fix": (rollback_fix, "Restores the source files to the tag taken before the attempt.",
                     {"key": P("string", "finding key")}),
}


def call(name, arguments=None):
    if name not in TOOLS:
        return {"ok": False, "error": "unknown tool " + name}
    fn = TOOLS[name][0]
    try:
        return fn(**(arguments or {}))
    except TypeError as e:
        return {"ok": False, "error": f"bad arguments: {e}"}
    except Exception as e:
        return {"ok": False, "error": f"{type(e).__name__}: {e}"}


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    print(json.dumps(call(sys.argv[1], json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}), indent=1,
                     ensure_ascii=False))
