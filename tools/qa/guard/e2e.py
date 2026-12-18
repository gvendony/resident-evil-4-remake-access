"""The guard program against simulated faults, in a temporary folder (dry run:
no input is sent, nothing beeps). Usage: python e2e.py path\\to\\re4access_guard.exe
"""
import json
import os
import subprocess
import sys
import tempfile
import threading
import time


class World:
    """Stands in for the mod (heartbeat), the client and the game process."""

    def __init__(self, directory):
        self.dir = directory
        self.mod = self.client = True
        self.enabled = True
        self.nonce = 0
        self.done = False
        self.game = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])
        self.thread = threading.Thread(target=self.beat, daemon=True)
        self.thread.start()

    def write(self, name, text):
        with open(os.path.join(self.dir, name), "w", encoding="ascii") as f:
            f.write(text)

    def beat(self):
        while not self.done:
            if self.mod:
                self.write("status.json", json.dumps({"enabled": self.enabled}))
            if self.client:
                self.write("client.beat", "x")
            time.sleep(0.2)

    def arm(self):
        self.nonce += 1
        self.write("arm.txt", str(self.nonce))

    def state(self):
        try:
            with open(os.path.join(self.dir, "guard.json"), encoding="utf-8") as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def expect(self, state, reason=None, within=4.0):
        end = time.monotonic() + within
        while time.monotonic() < end:
            s = self.state()
            if s.get("state") == state and (reason is None or s.get("reason") == reason):
                return
            time.sleep(0.05)
        raise AssertionError(f"expected {state} {reason}, got {self.state()}")


def main():
    exe = sys.argv[1]
    with tempfile.TemporaryDirectory() as d:
        w = World(d)
        guard = subprocess.Popen([exe, "--dir", d, "--pid", str(w.game.pid), "--dry-run", "--quiet",
                                  "--run-seconds", "40"], stdout=subprocess.PIPE, text=True)
        try:
            w.expect("waiting")
            time.sleep(0.5)
            w.arm()
            w.expect("armed")
            w.mod = False  # the game or its scripts freeze
            w.expect("stopped", "no heartbeat from the mod")
            w.mod = True
            time.sleep(0.5)
            w.arm()
            w.expect("armed")
            w.client = False
            w.expect("stopped", "the test client is gone")
            w.client = True
            time.sleep(0.5)
            w.arm()
            w.expect("armed")
            w.write("stop.txt", "x")
            w.expect("stopped", "stop requested")
            w.arm()
            w.expect("armed")
            w.enabled = False
            w.expect("stopped", "test bridge switched off")
            w.enabled = True
            time.sleep(0.5)
            w.arm()
            w.expect("armed")
            w.game.kill()
            w.expect("stopped", "the game is not running")
        finally:
            w.done = True
            w.game.kill()
            guard.kill()  # our own process
            out = guard.communicate()[0]
            w.thread.join()
        releases = out.count("release all (dry run)")
        if releases != 5:
            raise AssertionError(f"expected 5 releases, got {releases}:\n{out}")
    print("guard e2e: ok")


if __name__ == "__main__":
    main()
