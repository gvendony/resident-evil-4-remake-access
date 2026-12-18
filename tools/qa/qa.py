"""One entry point for the Claude-side test workflow.

  python qa.py plan                      what would run, and what is ready (sends no input)
  python qa.py run [ID ...] [--allow-walk] [--repro N]
                                         run, compare with history, repeat failures N times, report
  python qa.py explore [explorer options]
  python qa.py regress [--allow-walk]    every scenario again, failures repeated twice
  python qa.py report                    progress and open issues
  python qa.py defects                   defect reports of the open issues (text and JSON)
  python qa.py resolve ISSUE-ID "note"   close an issue

The steps: objective, inspect, preconditions, execute, observe, compare with
history, decide (new failure, regression, known, recovered), reproduce, report.
Reports and history are kept in build/qa-reports. See docs/qa/architecture.hu.md.
"""
import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import client as C  # noqa: E402
import scenarios as S  # noqa: E402
from session import NotReady, Skip, armed, require_safe  # noqa: E402
from tracker import Store  # noqa: E402
import reports  # noqa: E402


def orchestrate(game, store, ids, allow_walk, repro, meta):
    """Runs, decides, repeats failures. Returns (results, decisions, repro entries)."""
    results = S.run(game, ids, allow_walk)
    decisions = store.record_run(results, meta)
    repeats = []
    for r in results:
        if r["verdict"] != "fail" or repro < 1:
            continue
        again = [x["verdict"] for x in (S.run(game, [r["id"]], allow_walk)[0] for _ in range(repro))]
        repeats.append(store.record_repro(r["id"], [r["verdict"]] + again))
    store.save()
    return results, decisions, repeats


def plan(args):
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    client = C.Client(directory)
    if client.status() is None:
        print("not connected: is the game running with the Test bridge on?")
        return 2
    caps = client.request("capabilities")["result"]
    state = client.request("state")["result"]
    print("mod", caps["mod_version"], "| input blocked:", caps.get("blocked") or "no")
    try:
        require_safe(state)
        ready = "ready"
    except Skip as e:
        ready = "would not run: " + str(e)
    print("situation:", ready)
    store = Store()
    for s in S.SCENARIOS:
        last = store.last_verdict(s["id"]) or "never run"
        extra = " (needs --allow-walk)" if s.get("walk") else ""
        print(f"{s['id']}: {s['name']}. Last result: {last}{extra}. Preconditions: {s['preconditions']}")
    return 0


def run_cmd(args):
    directory = os.path.join(args.game_dir, "reframework", "data", "re4access_qa")
    store = Store()
    try:
        with armed(directory, args.wait, observe_near=args.allow_enemies) as (client, game):
            state = game.state()
            meta = {"mode": "scenarios", "mod_version": client.request("capabilities")["result"]["mod_version"],
                    "features": state["mod"]["features"],
                    "area": {"objective": state["game"]["objective"].get("value"),
                             "maps": state["game"]["area_maps"].get("value")}}
            results, decisions, repeats = orchestrate(game, store, args.ids, args.allow_walk, args.repro, meta)
    except NotReady as e:
        print(e)
        return 2
    for r in results:
        print(f"{r['id']} {r['verdict']} ({decisions[r['id']]}): {r['actual']}")
    for e in repeats:
        print(f"repeated {e['scenario']}: {e['reliability']}")
    path = os.path.abspath(os.path.join(S.REPORTS, time.strftime("%Y%m%d-%H%M%S") + "-run.json"))
    os.makedirs(S.REPORTS, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump({"meta": meta, "results": results, "decisions": decisions, "repeats": repeats}, f, indent=1,
                  ensure_ascii=False)
    print("report:", path)
    return 1 if any(d in ("new_failure", "regression") for d in decisions.values()) or any(
        r["verdict"] == "error" for r in results) else 0


def report_cmd(args):
    store = Store()
    for line in store.progress([s["id"] for s in S.SCENARIOS]):
        print(line)
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description="Claude-side test workflow")
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("plan", "run", "regress", "report", "defects", "resolve", "explore"):
        p = sub.add_parser(name)
        p.add_argument("--game-dir", default=C.GAME_DIR)
    sub.choices["run"].add_argument("ids", nargs="*")
    sub.choices["regress"].add_argument("--allow-walk", action="store_true")
    sub.choices["regress"].add_argument("--allow-enemies", action="store_true")
    sub.choices["regress"].add_argument("--wait", type=float, default=120)
    sub.choices["run"].add_argument("--allow-walk", action="store_true")
    sub.choices["run"].add_argument("--allow-enemies", action="store_true",
                                    help="also run while an enemy is near: only the observation scenarios run")
    sub.choices["run"].add_argument("--repro", type=int, default=1, help="extra runs of each failed scenario")
    sub.choices["run"].add_argument("--wait", type=float, default=120)
    sub.choices["resolve"].add_argument("issue")
    sub.choices["resolve"].add_argument("note")
    sub.choices["explore"].add_argument("rest", nargs=argparse.REMAINDER)
    args = ap.parse_args(argv)
    if args.cmd == "plan":
        return plan(args)
    if args.cmd == "run":
        return run_cmd(args)
    if args.cmd == "regress":
        # Every scenario again, failures repeated twice; a regression is the headline.
        args.ids, args.repro = [], 2
        code = run_cmd(args)
        for run in Store().data["runs"][-1:]:
            for sid, d in run["decisions"].items():
                if d == "regression":
                    print("REGRESSION:", sid)
        return code
    if args.cmd == "defects":
        return reports.export(Store(), S.SCENARIOS, os.path.abspath(S.REPORTS))
    if args.cmd == "report":
        return report_cmd(args)
    if args.cmd == "resolve":
        store = Store()
        store.resolve(args.issue, args.note)
        store.save()
        print("resolved", args.issue)
        return 0
    import explorer
    return explorer.main(args.rest)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
