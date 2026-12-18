"""Session tracking for the test system: what ran, what failed, what is known.

One JSON file (build/qa-reports/history.json) keeps every run, the issues found
and the attempts to reproduce them. Nothing here talks to the game.
"""
import json
import os
import time

DEFAULT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "qa-reports", "history.json")


class Store:
    def __init__(self, path=DEFAULT, now=time.time):
        self.path, self.now = path, now
        self.data = {"runs": [], "issues": {}, "repro": []}
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                self.data = json.load(f)

    def save(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self.data, f, indent=1, ensure_ascii=False)
        os.replace(tmp, self.path)

    def stamp(self):
        return time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(self.now()))

    def last_verdict(self, scenario):
        for run in reversed(self.data["runs"]):
            for r in run["results"]:
                if r["id"] == scenario and r["verdict"] in ("pass", "fail"):
                    return r["verdict"]
        return None

    def open_issue(self, key, title, scenario, evidence, source="scenario"):
        issues = self.data["issues"]
        issue = issues.get(key)
        if issue is None:
            issue = issues[key] = {"id": key, "title": title, "scenario": scenario, "state": "open",
                                   "source": source, "first_seen": self.stamp(), "times_seen": 0}
        if issue["state"] != "open":
            issue["state"] = "open"
            issue["reopened"] = self.stamp()
        issue["last_seen"], issue["evidence"] = self.stamp(), evidence
        issue["times_seen"] += 1
        return issue

    def record_run(self, results, meta):
        """Stores a run and says, for every result, what it means against history:
        new_failure, regression (passed before), known (already open), recovered
        (passed after a failure), steady, or other."""
        decisions = {}
        for r in results:
            before = self.last_verdict(r["id"])
            key = "ISSUE-" + r["id"]
            known = key in self.data["issues"] and self.data["issues"][key]["state"] == "open"
            if r["verdict"] == "fail":
                decisions[r["id"]] = "known" if known else ("regression" if before == "pass" else "new_failure")
                issue = self.open_issue(key, r["name"], r["id"], r["actual"])
                issue["details"] = {k: r.get(k) for k in ("preconditions", "expected", "actions", "component",
                                                         "category", "severity")}
                issue["details"]["events"] = (r.get("events") or [])[-20:]
                issue["details"]["area"] = meta.get("area")
                issue["details"]["mod_version"] = meta.get("mod_version")
            elif r["verdict"] == "pass":
                if known:
                    self.data["issues"][key]["state"] = "fixed_candidate"
                    self.data["issues"][key]["passed_again"] = self.stamp()
                    decisions[r["id"]] = "recovered"
                else:
                    decisions[r["id"]] = "steady"
            else:
                decisions[r["id"]] = r["verdict"]
        self.data["runs"].append({"time": self.stamp(), **meta,
                                  "results": [{k: r.get(k) for k in ("id", "name", "verdict", "actual", "seconds")}
                                              for r in results], "decisions": decisions})
        return decisions

    def record_explore(self, result):
        """Candidate defects of an exploration become issues, once per target."""
        out = []
        for d in result.get("defect_reports", []):
            if d["id"].startswith("EXPLORE-STUCK"):
                key = "ISSUE-STUCK-" + str(d["actual"]).split(":")[0].replace(" ", "-")
            else:
                key = d["id"]
            new = key not in self.data["issues"]
            self.open_issue(key, d.get("category", "exploration") + ": " + str(d["actual"])[:80], None,
                            d["actual"], source="exploration")
            out.append((key, new))
        return out

    def record_repro(self, scenario, verdicts):
        failed = sum(1 for v in verdicts if v == "fail")
        entry = {"time": self.stamp(), "scenario": scenario, "verdicts": verdicts,
                 "reliability": f"failed {failed} of {len(verdicts)} repeats" if verdicts else "not repeated"}
        self.data["repro"].append(entry)
        issue = self.data["issues"].get("ISSUE-" + scenario)
        if issue:
            issue["reproduction"] = entry["reliability"]
        return entry

    def resolve(self, key, note):
        issue = self.data["issues"][key]
        issue["state"], issue["note"], issue["resolved"] = "resolved", note, self.stamp()

    def progress(self, all_ids):
        """Plain lines for a report."""
        lines = []
        latest = {}
        for run in self.data["runs"]:
            for r in run["results"]:
                latest[r["id"]] = r["verdict"]
        for sid in all_ids:
            lines.append(f"{sid}: {latest.get(sid, 'never run')}")
        never = [s for s in all_ids if s not in latest]
        opened = [i for i in self.data["issues"].values() if i["state"] in ("open", "fixed_candidate")]
        lines.append(f"{len(self.data['runs'])} runs, {len(latest)} of {len(all_ids)} scenarios run at least once"
                     + (f", never run: {', '.join(never)}" if never else ""))
        for i in opened:
            extra = f" ({i['reproduction']})" if i.get("reproduction") else ""
            lines.append(f"{i['state']}: {i['id']} - {i['title']}, seen {i['times_seen']} times{extra}")
        return lines
