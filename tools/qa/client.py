"""Test bridge client (see docs/qa/architecture.hu.md).

Usage: python client.py [--game-dir DIR] [--timeout S] status|ping|capabilities|state|events [--since N]
       python client.py guard-start|guard-status|stop
       python client.py arm [--seconds S]   (stays running: it is the client's heartbeat)
       python client.py act move direction=forward ms=500 [run=true]
       python client.py act press button=cancel | look degrees=45 | walk seconds=5
       python client.py act select kind=Door index=1 | stop
Exit code: 0 ok, 1 the game answered with an error, 2 no answer / not connected.
"""
import argparse
import json
import os
import subprocess
import sys
import time
import uuid

PROTOCOL = 1
GAME_DIR = os.environ.get("RE4_GAME_DIR",
                          r"C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4")
STATUS_MAX_AGE = 3
_HERE = os.path.dirname(os.path.abspath(__file__))
# In the repository the guard is built into build/Release; in the tester package it sits in tools/.
GUARD = next((p for p in (os.path.join(_HERE, "..", "..", "build", "Release", "re4access_guard.exe"),
                          os.path.join(_HERE, "..", "re4access_guard.exe")) if os.path.exists(p)),
             os.path.join(_HERE, "..", "..", "build", "Release", "re4access_guard.exe"))


def read_json(path):
    """The file's JSON object, or None while it is missing or half written."""
    try:
        with open(path, encoding="utf-8") as f:
            value = json.load(f)
    except (OSError, ValueError):
        return None
    return value if isinstance(value, dict) else None


class Client:
    def __init__(self, directory, timeout=5.0):
        self.directory = directory
        self.timeout = timeout
        self.session = uuid.uuid4().hex[:16]
        self.id = 0

    def path(self, name):
        return os.path.join(self.directory, name)

    def status(self):
        s = read_json(self.path("status.json"))
        if not s or not s.get("enabled") or abs(time.time() - s.get("time", 0)) > STATUS_MAX_AGE:
            return None
        return s

    def request(self, command, params=None):
        """The game's response, or None on timeout."""
        self.id += 1
        os.makedirs(self.directory, exist_ok=True)
        body = {"protocol": PROTOCOL, "session": self.session, "id": self.id,
                "created": int(time.time()), "command": command}
        if params:
            body["params"] = params
        tmp = self.path("request.tmp")
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(body, f)
        end = time.monotonic() + self.timeout
        while True:
            try:
                os.replace(tmp, self.path("request.json"))
                break
            except PermissionError:  # the game is reading the old one
                if time.monotonic() > end:
                    return None
                time.sleep(0.05)
        while time.monotonic() < end:
            res = read_json(self.path("response.json"))
            if res and res.get("session") == self.session and res.get("id") == self.id:
                return res
            time.sleep(0.05)
        return None


def write_text(directory, name, text):
    os.makedirs(directory, exist_ok=True)
    with open(os.path.join(directory, name), "w", encoding="ascii") as f:
        f.write(text)


def parse_params(pairs):
    """name=value pairs; numbers and true/false become their JSON types."""
    out = {}
    for pair in pairs:
        name, _, value = pair.partition("=")
        try:
            out[name] = json.loads(value)
        except ValueError:
            out[name] = value
    return out


def guard_state(directory):
    """The guard's state, or None when no guard is writing it."""
    path = os.path.join(directory, "guard.json")
    try:
        if time.time() - os.path.getmtime(path) > 1:
            return None
    except OSError:
        return None
    return read_json(path)


def arm(directory, seconds):
    """Asks the guard to arm and keeps the client's heartbeat until it stops."""
    if guard_state(directory) is None:
        print(json.dumps({"armed": False, "error": "the guard is not running"}))
        return 2
    write_text(directory, "client.beat", "x")
    time.sleep(0.2)
    write_text(directory, "arm.txt", uuid.uuid4().hex)
    end = time.monotonic() + seconds
    was_armed, state = False, None
    while time.monotonic() < end:
        write_text(directory, "client.beat", "x")
        time.sleep(0.25)
        state = guard_state(directory)
        if state is None or (was_armed and state.get("state") != "armed"):
            break
        was_armed = was_armed or state.get("state") == "armed"
    print(json.dumps({"was_armed": was_armed, "guard": state}))
    return 0 if was_armed else 1


def main(argv=None):
    ap = argparse.ArgumentParser(description="RE4 Access test bridge client")
    ap.add_argument("command", choices=["status", "ping", "capabilities", "state", "events", "status_report", "announce",
                                         "guard-start", "guard-status", "arm", "stop", "act"])
    ap.add_argument("rest", nargs="*", help="for act: the action and name=value pairs")
    ap.add_argument("--seconds", type=float, default=60.0, help="how long arm keeps the heartbeat")
    ap.add_argument("--since", type=int, default=0, help="events after this sequence number")
    ap.add_argument("--game-dir", default=GAME_DIR)
    ap.add_argument("--timeout", type=float, default=5.0)
    args = ap.parse_args(argv)
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    if args.command == "stop":
        write_text(directory, "stop.txt", "x")
        print(json.dumps({"stop": "requested"}))
        return 0
    if args.command == "guard-status":
        state = guard_state(directory)
        print(json.dumps(state or {"state": "not running"}))
        return 0 if state else 2
    if args.command == "guard-start":
        if guard_state(directory) is None:
            os.makedirs(directory, exist_ok=True)
            subprocess.Popen([os.path.abspath(GUARD), "--dir", directory], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             creationflags=subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP)
            time.sleep(0.5)
        state = guard_state(directory)
        print(json.dumps(state or {"state": "not running"}))
        return 0 if state else 2
    if args.command == "arm":
        return arm(directory, args.seconds)
    client = Client(directory, args.timeout)
    status = client.status()
    if status is None:
        print(json.dumps({"connected": False}))
        return 2
    if args.command == "status":
        print(json.dumps({"connected": True, **status}))
        return 0
    params = {"since": args.since} if args.command == "events" else None
    if args.command == "announce":
        if len(args.rest) < 2:
            ap.error("announce needs a kind and a text")
        params = {"kind": args.rest[0], "text": " ".join(args.rest[1:])}
    if args.command == "act":
        if not args.rest:
            ap.error("act needs an action")
        params = {"action": args.rest[0], **parse_params(args.rest[1:])}
    res = client.request(args.command, params)
    if res is None:
        print(json.dumps({"connected": True, "error": "timeout"}))
        return 2
    print(json.dumps(res))
    return 0 if res.get("ok") else 1


if __name__ == "__main__":
    sys.exit(main())
