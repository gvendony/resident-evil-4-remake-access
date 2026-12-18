"""Defect reports: classification from evidence, nothing invented."""
import os
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import reports as R  # noqa: E402
import scenarios as S  # noqa: E402
import tracker as T  # noqa: E402


def check(name, got, want):
    if got != want:
        raise AssertionError(f"{name}: expected {want!r}, got {got!r}")


failure = {"id": "NAV-002", "name": "turn", "verdict": "fail", "actual": "turned 10 and 12 degrees for 45",
           "preconditions": "p", "expected": "e", "component": "camera.lua", "category": "navigation",
           "severity": "Medium", "actions": [{"act": "look", "degrees": 45}, {"result": "done", "moved": 0.0}],
           "events": [{"type": "warn", "text": "boom"}]}
with tempfile.TemporaryDirectory() as d:
    store = T.Store(os.path.join(d, "h.json"))
    store.record_run([failure], {"area": {"objective": "x", "maps": ["m"]}, "mod_version": "1"})
    found = {x["id"]: x for x in R.build(store, S.SCENARIOS)}
    check("seen once is probable", found["ISSUE-NAV-002"]["classification"], "Valószínű")
    check("source has a line", found["ISSUE-NAV-002"]["source"][0]["line"] is not None, True)
    check("reproduction is what was recorded", found["ISSUE-NAV-002"]["reproduction"][0], "look degrees=45")
    check("no invented fix", "nincs javaslat" in found["ISSUE-NAV-002"]["suggested_fix"], True)
    store.record_repro("NAV-002", ["fail", "fail", "fail"])
    check("repeated is confirmed", {x["id"]: x for x in R.build(store, S.SCENARIOS)}["ISSUE-NAV-002"]["classification"],
          "Megerősített")
    store.record_repro("NAV-002", ["fail", "pass", "pass"])
    check("passes on repeat is unverified", {x["id"]: x for x in R.build(store, S.SCENARIOS)}["ISSUE-NAV-002"]["classification"],
          "Megerősítetlen megfigyelés")
    check("gaps listed", {"GAP-CHAPTER", "GAP-ASHLEY"} <= set(found), True)
    check("text", "Regressziós teszt: python tools/qa/qa.py run NAV-002" in R.text(found["ISSUE-NAV-002"]), True)
print("reports selftest: ok")
