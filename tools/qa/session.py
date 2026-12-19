"""What scenarios and the explorer share: the running game as Python sees it,
and an armed session (guard started, client heartbeat, game ready)."""
import contextlib
import math
import os
import subprocess
import sys
import threading
import time
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import client as C  # noqa: E402

ENEMY_CLEAR = 20      # metres with no enemy before anything is pressed


class Skip(Exception):
    """A precondition is not met."""


class Stopped(Exception):
    """Test input was stopped: the run ends."""


class Game:
    """The running game as the scenarios see it."""

    def __init__(self, client, sleep=time.sleep):
        self.client = client
        self.sleep = sleep
        self.log = []

    def ask(self, command, params=None):
        r = self.client.request(command, params)
        if r is None:
            raise Stopped("the game did not answer")
        return r

    def announce(self, kind, text, result=None):
        """Has the mod say and log a short status line (kinds: started, scenario, action,
        result, error, recovery, completed). Best effort: a failed announcement never
        disturbs a test, and it sends no input to the game."""
        params = {"kind": kind, "text": str(text)[:140]}
        if result:
            params["result"] = result
        try:
            self.client.request("announce", params)
        except Exception:
            pass

    def state(self):
        r = self.ask("state")
        if not r.get("ok"):
            raise RuntimeError(r["error"]["message"])
        return r["result"]

    def last_seq(self):
        return self.ask("events", {"since": 10 ** 9})["result"]["last_seq"]

    def events(self, since):
        out = []
        while True:
            r = self.ask("events", {"since": since})["result"]
            out += r["events"] or []   # the game writes an empty list as null
            if not r["more"]:
                return out
            since = out[-1]["seq"]

    def act(self, action, **params):
        """Runs one action to its end and returns the game's result event."""
        since = self.last_seq()
        self.log.append({"act": action, **params})
        r = self.ask("act", {"action": action, **params})
        if not r.get("ok"):
            raise Skip(f"{action} refused: {r['error']['message']}")
        if "action_id" not in r["result"]:
            return r["result"]
        for _ in range(60):
            self.sleep(0.25)
            for e in self.events(since):
                if e.get("type") == "action" and e.get("id") == r["result"]["action_id"]:
                    self.log.append({"result": e["result"], "reason": e.get("reason"), "moved": e.get("moved")})
                    if e["result"] != "done":
                        raise Stopped(f"{action} {e['result']}: {e.get('reason')}")
                    return e
        raise Stopped(f"{action}: no result")


def value(field):
    """The value of an observed field; Skip when it cannot be read."""
    if field.get("status") == "unavailable":
        raise Skip("not readable: " + str(field.get("reason")))
    return field.get("value")


def require_safe(state, menu=False):
    player = state.get("player", {})
    if "position" not in player:
        raise Skip("no player")
    if value(state["interaction"]["menu_open"]) != menu or value(state["interaction"]["mod_list_open"]):
        raise Skip("a menu is open" if not menu else "no menu is open")
    for e in value(state["enemies"]) or []:
        if e["distance"] is not None and e["distance"] < ENEMY_CLEAR:
            raise Skip(f"an enemy is {e['distance']} m away")


def angle(a, b):
    return abs((b - a + 180) % 360 - 180)


def texts(events):
    return [e["text"] for e in events if e.get("type") == "speech"]


class NotReady(Exception):
    pass


@contextlib.contextmanager
def armed(directory, wait=120, observe_near=False, allow_menu=False):
    """Yields (client, game) once the guard is armed and the game is in front
    with no menu open. Stops a guard started here, and the heartbeat, on exit.
    With observe_near the game also counts as ready while an enemy is near or a
    grab is happening (the mod then refuses all input by itself, so only
    observation can run)."""
    client = C.Client(directory)
    if client.status() is None:
        raise NotReady("not connected: is the game running with the Test bridge on?")
    guard = None
    if C.guard_state(directory) is None:
        guard = subprocess.Popen([os.path.abspath(C.GUARD), "--dir", directory],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.5)
    done = threading.Event()

    def heartbeat():
        C.write_text(directory, "client.beat", "x")
        time.sleep(0.2)
        C.write_text(directory, "arm.txt", uuid.uuid4().hex)
        while not done.is_set():
            C.write_text(directory, "client.beat", "x")
            time.sleep(0.25)

    beat = threading.Thread(target=heartbeat)
    beat.start()
    try:
        game = Game(client)
        end, good, why = time.monotonic() + wait, 0, "no answer"
        told, said_at = None, 0.0
        while good < 3:
            r = client.request("capabilities")
            why = r["result"].get("blocked") if r and r.get("ok") else "no answer"
            if observe_near and why and (why.startswith("an enemy is") or why.startswith("a grab")):
                why = None
            if why is None:
                state = game.state()["interaction"]
                if not allow_menu and (state["menu_open"].get("value") or state["mod_list_open"].get("value")):
                    why = "a menu is open"
            good = good + 1 if why is None else 0
            # A tester who cannot see the terminal hears why nothing happens yet.
            if why is not None and (why != told or time.monotonic() - said_at > 60):
                game.announce("action", "waiting for the game: " + str(why))
                told, said_at = why, time.monotonic()
            if time.monotonic() > end:
                game.announce("error", "test not started, the game was not ready: " + str(why))
                raise NotReady("not ready: " + str(why))
            time.sleep(0.7)
        yield client, game
    finally:
        done.set()
        beat.join()
        if guard:
            guard.terminate()  # the one started here


def kind_index(targets, pick):
    """The 1-based place of pick among the targets of its kind (what select takes)."""
    same = [t for t in targets if t["kind"] == pick["kind"]]
    return same.index(pick) + 1
