"""Checkpoints and the development loop's mechanics.

Nothing here edits source code: the repair itself is done by the reasoning
layer (Claude Code), which reads the findings, finds the cause and changes the
files. These functions give that work its safety net and its honesty:
a git tag before a change, bounded attempts, the project's checks, a hot
reload, and a record of how far a fix was actually verified.

Evidence levels of a fix, from weakest to strongest, and only what really ran
is recorded: static (syntax checks), unit (the test suites), integration
(the bridge and Python tests with the game), in_game (the problem looked for,
and not seen again, in the running game after the reload).
"""
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import time

import core

ROOT = core.ROOT
MAX_ATTEMPTS = 3          # per issue: then it needs a human
ERROR_BUDGET = 8          # failed attempts per session: then the loop stops developing
LEVELS = ("static", "unit", "integration", "in_game")


class ApprovalNeeded(Exception):
    """The action overwrites something of the user's and has not been approved."""


def _run(cmd, timeout=900, cwd=ROOT):
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, cwd=cwd, encoding="utf-8", errors="replace")
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def _ps(script, *args, timeout=900):
    return _run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(ROOT, "scripts", script),
                 *args], timeout=timeout)


def game_dir():
    import client as C
    return C.GAME_DIR


def game_log_path():
    return os.path.join(game_dir(), "reframework", "data", "re4access_log.txt")


def game_running():
    code, out = _run(["tasklist", "/FI", "IMAGENAME eq re4.exe"])
    return "re4.exe" in out.lower()


# ---- checkpoints -------------------------------------------------------------------

def save_dir():
    """The game's own save folder in Steam's userdata (read here, never written without approval)."""
    forced = os.environ.get("RE4_SAVE_DIR")
    if forced:
        return forced
    steam = os.path.abspath(os.path.join(game_dir(), "..", "..", ".."))
    found = glob.glob(os.path.join(steam, "userdata", "*", "2050650"))
    return found[0] if found else None


def _git(*args):
    return _run(["git", *args])


def create_checkpoint(store, label="", directory=None):
    """A recoverable copy of the campaign: the save files, the session state, and a git tag
    on the code. Copying is read-only on the game's files."""
    cid = time.strftime("%Y%m%d-%H%M%S")
    base = os.path.join(directory or os.path.join(store.dir, "checkpoints"), cid)
    os.makedirs(base, exist_ok=True)
    copied, src = 0, save_dir()
    if src and os.path.isdir(src):
        shutil.copytree(src, os.path.join(base, "save"))
        copied = sum(len(f) for _, _, f in os.walk(os.path.join(base, "save")))
    with open(os.path.join(base, "campaign.json"), "w", encoding="utf-8") as f:
        json.dump({"label": label, "time": core.now_text(), "campaign": store.data["campaign"]}, f, indent=1,
                  ensure_ascii=False)
    tag = "agent-cp-" + cid
    code, _ = _git("tag", tag)
    cp = {"id": cid, "label": label, "time": core.now_text(), "save_files": copied, "tag": tag if code == 0 else None,
          "path": base, "objective": store.data["campaign"].get("objective")}
    store.data["checkpoints"].append(cp)
    store.data["checkpoints"] = store.data["checkpoints"][-20:]
    store.save()
    return {"ok": True, **cp, "uncertain": [] if copied else ["no save files were found to copy"]}


def restore_checkpoint(store, cid, approved=False):
    """Puts a checkpoint's save files back. Overwrites the user's current save: needs approval,
    and the game must be closed. The current save is copied aside first."""
    if not approved:
        raise ApprovalNeeded("restoring a checkpoint overwrites the current save files: approval is needed")
    if game_running():
        return {"ok": False, "error": "the game is running: close it first"}
    cp = next((c for c in store.data["checkpoints"] if c["id"] == cid), None)
    src = os.path.join(cp["path"], "save") if cp else None
    if not cp or not os.path.isdir(src):
        return {"ok": False, "error": "no such checkpoint, or it holds no save files"}
    dst = save_dir()
    if not dst or not os.path.isdir(dst):
        return {"ok": False, "error": "the game's save folder was not found"}
    aside = os.path.join(store.dir, "checkpoints", "before-restore-" + time.strftime("%Y%m%d-%H%M%S"))
    shutil.copytree(dst, aside)
    shutil.rmtree(dst)
    shutil.copytree(src, dst)
    return {"ok": True, "restored": cid, "previous_save_copied_to": aside}


# ---- the development loop -----------------------------------------------------------

def issue_id(key):
    return hashlib.sha1(key.encode("utf-8")).hexdigest()[:8]


def begin_fix(store, key, hypothesis):
    """Opens one repair attempt on a finding. Refuses beyond the attempt and error budgets."""
    issues = store.data["issues"]
    rec = issues.setdefault(key, {"attempts": 0, "status": "open", "history": []})
    failed_total = sum(1 for r in issues.values() for h in r["history"] if h.get("result") == "failed")
    if rec["status"] in ("fixed_in_game", "needs_human"):
        return {"ok": False, "error": f"already {rec['status']}"}
    if rec["attempts"] >= MAX_ATTEMPTS:
        rec["status"] = "needs_human"
        store.save()
        return {"ok": False, "error": f"{MAX_ATTEMPTS} attempts used: a human has to look at this"}
    if failed_total >= ERROR_BUDGET:
        return {"ok": False, "error": f"the session's error budget of {ERROR_BUDGET} failed repairs is spent"}
    rec["attempts"] += 1
    tag = f"agent-fix-{issue_id(key)}-{rec['attempts']}"
    code, out = _git("tag", "-f", tag)
    rec["history"].append({"attempt": rec["attempts"], "hypothesis": hypothesis, "start": core.now_text(),
                           "tag": tag if code == 0 else None})
    rec["status"] = "in_progress"
    store.save()
    return {"ok": True, "attempt": rec["attempts"], "rollback_tag": tag if code == 0 else None}


def run_checks(build=True):
    """The project's own checks (scripts/check.ps1): syntax, Lua tests, guard tests, Python tests."""
    args = [] if build else ["-NoBuild"]
    code, out = _ps("check.ps1", *args, timeout=1200)
    passed = re.search(r"(\d+) passed, (\d+) failed", out)
    ok = code == 0 and "CHECK PASSED" in out
    return {"ok": ok, "unit_passed": int(passed.group(1)) if passed else None,
            "unit_failed": int(passed.group(2)) if passed else None,
            "levels": {"static": ok, "unit": ok, "integration": ok},
            "tail": out.strip().splitlines()[-12:]}


def deploy():
    """Copies the mod into the game. With the game running only the Lua scripts are
    copied, and REFramework reloads them. A changed plugin DLL needs the game closed."""
    code, out = _ps("deploy.ps1", timeout=300)
    hot = "Lua scripts only" in out
    return {"ok": code == 0 and "Deployed" in out, "hot_reload": hot,
            "plugin_copied": not hot and "Deployed" in out,
            "needs_restart_for_plugin": hot, "tail": out.strip().splitlines()[-3:]}


def log_mark():
    """Where the game's log ends now, to read what comes after a reload."""
    try:
        with open(game_log_path(), encoding="utf-8", errors="replace") as f:
            return len(f.read().splitlines())
    except OSError:
        return 0


def verify_in_game(mark, absent=None, present=None):
    """Looks at the game's log lines written after `mark`. `absent`: a pattern that must not
    appear (the defect). `present`: a pattern that must appear (proof that the code ran).
    Returns the evidence level reached: in_game only when both conditions held."""
    try:
        with open(game_log_path(), encoding="utf-8", errors="replace") as f:
            new = f.read().splitlines()[mark:]
    except OSError:
        return {"ok": False, "level": None, "reason": "the game's log cannot be read"}
    hit_absent = [l for l in new if absent and re.search(absent, l)]
    hit_present = [l for l in new if present and re.search(present, l)]
    ran = bool(new)
    ok = ran and not hit_absent and (present is None or bool(hit_present))
    return {"ok": ok, "level": "in_game" if ok and (present is not None) else ("log_only" if ok else None),
            "new_lines": len(new), "defect_seen": hit_absent[:3], "proof_seen": hit_present[:2],
            "note": "without a 'present' pattern the log being quiet does not prove the code ran"
            if present is None else ""}


def finish_fix(store, key, levels, summary):
    """Closes an attempt with the evidence that really exists. Only in_game counts as fixed in the game."""
    rec = store.data["issues"].get(key)
    if rec is None or not rec["history"]:
        return {"ok": False, "error": "no attempt is open for this finding"}
    got = [l for l in LEVELS if levels.get(l)]
    last = rec["history"][-1]
    last.update(end=core.now_text(), summary=summary, evidence=got,
                result="verified" if "in_game" in got else ("failed" if not got else "unverified_in_game"))
    rec["status"] = "fixed_in_game" if "in_game" in got else ("fixed_untested_in_game" if got else "open")
    store.save()
    return {"ok": True, "status": rec["status"], "evidence": got,
            "claim": "fixed and seen working in the running game" if "in_game" in got else
            ("changed and tested outside the game only: NOT verified in the game" if got else "not fixed")}


def rollback(store, key):
    """Restores the tracked source files to the tag taken before the last attempt."""
    rec = store.data["issues"].get(key)
    tag = rec and rec["history"] and rec["history"][-1].get("tag")
    if not tag:
        return {"ok": False, "error": "no rollback tag for this finding"}
    code, out = _git("checkout", tag, "--", "src", "tools", "tests", "scripts", "docs")
    if rec["history"]:
        rec["history"][-1]["result"] = "failed"
    rec["status"] = "open"
    store.save()
    return {"ok": code == 0, "tag": tag, "output": out.strip()[-300:]}
