"""The agent's persistent state and its journal.

Session state lives in build/agent/session.json, so the session survives a
crash of the agent, of the game or of the whole computer: it is read back and
the campaign carries on from what it says. The journal is a plain timestamped
text file, readable with a screen reader, and the same lines are spoken in the
test voice (through the mod's announce command) when the game is reachable.
"""
import json
import os
import sys
import time
import uuid

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DIR = os.path.join(ROOT, "build", "agent")
sys.path.insert(0, os.path.join(ROOT, "tools", "qa"))

PHASES = ("idle", "playing", "paused", "developing", "recovering", "blocked", "finished")
# What the mod's announce command takes.
SPOKEN_KINDS = ("started", "scenario", "action", "result", "error", "recovery", "completed")


def now_text():
    return time.strftime("%Y-%m-%d %H:%M:%S")


def default_state():
    return {
        "id": uuid.uuid4().hex[:8], "created": now_text(), "updated": now_text(),
        "phase": "idle", "phase_since": now_text(), "phase_reason": "",
        "slices": 0, "play_seconds": 0.0,
        "campaign": {"objective": None, "area": None, "chapter": None, "position": None,
                     "history": [], "objective_changes": 0},
        "findings": {},           # key -> finding
        "issues": {},             # key -> development record (attempts, status, evidence level)
        "checkpoints": [],
        "memory": {},             # the play loop's memory (play.Memory.to_dict)
        "last_slice": None,
        "stop_requested": False,
    }


class Store:
    def __init__(self, directory=DIR):
        self.dir = directory
        self.path = os.path.join(directory, "session.json")
        os.makedirs(directory, exist_ok=True)
        self.data = self._read() or default_state()

    def _read(self):
        try:
            with open(self.path, encoding="utf-8") as f:
                d = json.load(f)
            base = default_state()
            base.update(d)
            return base
        except (OSError, ValueError):
            return None

    def save(self):
        self.data["updated"] = now_text()
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self.data, f, indent=1, ensure_ascii=False)
        os.replace(tmp, self.path)      # a crash never leaves half a file

    def reload(self):
        self.data = self._read() or self.data
        return self.data

    def new_session(self):
        self.data = default_state()
        self.save()

    def set_phase(self, phase, reason=""):
        assert phase in PHASES, phase
        if self.data["phase"] != phase:
            self.data["phase_since"] = now_text()
        self.data["phase"], self.data["phase_reason"] = phase, reason
        self.save()


class Journal:
    """Writes every line to agent_log.txt and speaks the meaningful ones."""

    SAME_TEXT_SECONDS = 5.0

    def __init__(self, directory=DIR, game=None):
        self.path = os.path.join(directory, "agent_log.txt")
        os.makedirs(directory, exist_ok=True)
        self.game = game
        self._last = ("", 0.0)

    def log(self, kind, text, speak=True):
        """kind: a spoken kind, or 'dev' / 'note' (written, and spoken as an action)."""
        text = " ".join(str(text).split())
        line = f"{now_text()} [{kind}] {text}"
        with open(self.path, "a", encoding="utf-8") as f:
            f.write(line + "\n")
        if speak and self.game is not None:
            same = text == self._last[0] and time.monotonic() - self._last[1] < self.SAME_TEXT_SECONDS
            if not same:
                self._last = (text, time.monotonic())
                self.game.announce(kind if kind in SPOKEN_KINDS else "action", text)
        return line

    def tail(self, n=20):
        try:
            with open(self.path, encoding="utf-8") as f:
                return f.read().splitlines()[-n:]
        except OSError:
            return []
