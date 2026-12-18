"""History decisions: a new failure, a regression, a known one, recovery."""
import os
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import tracker as T  # noqa: E402


def result(sid, verdict):
    return {"id": sid, "name": sid + " name", "verdict": verdict, "actual": verdict + " now", "seconds": 1}


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want!r}, got {got!r}")


with tempfile.TemporaryDirectory() as d:
    path = os.path.join(d, "history.json")
    s = T.Store(path)
    check("first failure", s.record_run([result("A", "fail")], {})["A"], "new_failure")
    check("again", s.record_run([result("A", "fail")], {})["A"], "known")
    check("recovers", s.record_run([result("A", "pass")], {})["A"], "recovered")
    check("it comes back after a recovery", s.record_run([result("A", "fail")], {})["A"], "regression")
    s.resolve("ISSUE-A", "fixed in 0.1.8")
    check("after resolving, a failure after a pass", (s.record_run([result("A", "pass")], {})["A"],
                                                       s.record_run([result("A", "fail")], {})["A"]),
          ("steady", "regression"))
    check("not verified makes no issue", (s.record_run([result("B", "not_verified")], {})["B"],
                                          "ISSUE-B" in s.data["issues"]), ("not_verified", False))
    entry = s.record_repro("A", ["fail", "pass", "fail"])
    check("reliability", entry["reliability"], "failed 2 of 3 repeats")
    s.save()
    again = T.Store(path)
    check("kept on disk", (len(again.data["runs"]), again.data["issues"]["ISSUE-A"]["reproduction"]),
          (7, "failed 2 of 3 repeats"))
    lines = again.progress(["A", "B", "C"])
    check("never run listed", "never run: C" in lines[3], True)
    keys = again.record_explore({"defect_reports": [{"id": "EXPLORE-STUCK-2", "actual": "Door: 9 m before, 9 m after"}]})
    check("exploration issue", keys, [("ISSUE-STUCK-Door", True)])
print("tracker selftest: ok")
