"""Command line of the autonomous session.

  agent.py start              a new session (the old state is kept as session.old.json)
  agent.py run [--minutes 30] play and develop: plays until time is up, a stop is requested,
                              a repair is needed or a human is
  agent.py status [--say]     what the session is doing; --say also speaks it in the test voice
  agent.py stop               ask the running session to stop after its slice
  agent.py resume             clear a stop and carry on from the stored state
  agent.py findings           the accessibility findings
  agent.py watch [SECONDS]    sample the screen for a while and report speed and what was read
  agent.py log [N]            the last lines of the timestamped log
  agent.py tool NAME [JSON]   any tool of the registry (the same ones the MCP server offers)
Exit codes of run: 0 finished or stopped, 10 development needed, 11 blocked.
"""
import argparse
import json
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import core  # noqa: E402
import tools  # noqa: E402
from orchestrator import Orchestrator  # noqa: E402


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["start", "run", "status", "stop", "resume", "findings", "log", "watch", "tool"])
    ap.add_argument("rest", nargs="*")
    ap.add_argument("--minutes", type=float, default=30)
    ap.add_argument("--slice", type=float, default=60, help="seconds of play between two looks at the result")
    ap.add_argument("--wait", type=float, default=600, help="seconds to wait for the game to be ready")
    ap.add_argument("--say", action="store_true")
    ap.add_argument("--no-screen", action="store_true", help="skip the screen snapshots")
    args = ap.parse_args(argv)
    store = core.Store()
    journal = core.Journal()
    orch = Orchestrator(store, journal, screen=not args.no_screen)
    if args.command == "start":
        if os.path.exists(store.path):
            shutil.copyfile(store.path, os.path.join(store.dir, "session.old.json"))
        store.new_session()
        journal.log("started", f"New session {store.data['id']}", speak=False)
        print(json.dumps({"ok": True, "session": store.data["id"]}))
        return 0
    if args.command == "run":
        directory = tools.QA_DIR
        outcome = orch.run(directory, args.minutes, args.slice, args.wait)
        outcome["status"] = orch.describe()
        print(json.dumps(outcome, indent=1, ensure_ascii=False, default=str))
        return {"development_needed": 10, "blocked": 11}.get(outcome["outcome"], 0)
    if args.command == "status":
        print(orch.describe())
        if args.say:
            g, err = tools._game()
            if g:
                g.announce("action", orch.describe())
        return 0
    if args.command == "stop":
        orch.request_stop()
        print("stop requested")
        return 0
    if args.command == "resume":
        orch.clear_stop()
        store.set_phase("playing", "resumed")
        print("resumed: " + orch.describe())
        return 0
    if args.command == "findings":
        print(json.dumps(tools.get_findings(), indent=1, ensure_ascii=False))
        return 0
    if args.command == "log":
        print("\n".join(journal.tail(int(args.rest[0]) if args.rest else 30)))
        return 0
    if args.command == "watch":
        import time
        import vision
        w = vision.Watcher().start()
        time.sleep(float(args.rest[0]) if args.rest else 10)
        w.stop()
        out = w.collect()
        print(json.dumps({"stats": out["stats"], "read": out["text"]}, indent=1, ensure_ascii=False))
        return 0
    name = args.rest[0] if args.rest else ""
    print(json.dumps(tools.call(name, json.loads(args.rest[1]) if len(args.rest) > 1 else {}), indent=1,
                     ensure_ascii=False, default=str))
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
