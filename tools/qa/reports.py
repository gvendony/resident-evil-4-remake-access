"""Defect reports from the history: the format the test plan asks for.

Classes: Megerősített (confirmed), Valószínű (probable), Lehetséges kockázat
(potential risk), Hiányzó funkció (missing functionality), Megerősítetlen
megfigyelés (unverified observation). Nothing is invented: a field the tests
did not measure says so, and a reproduction is only what was recorded.
"""
import json
import os
import time

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")

# Known gaps and risks of the test system itself (from the audit).
STATIC = [
    {"id": "GAP-CHAPTER", "classification": "Hiányzó funkció", "severity": "Informational", "category": "observation",
     "component": "qa observer", "actual": "A fejezetszám nem olvasható ki, a mező mindig nem elérhető.",
     "suggested_fix": "Felderítés kell a játék objektumaiban."},
    {"id": "GAP-ASHLEY", "classification": "Hiányzó funkció", "severity": "Informational", "category": "accessibility",
     "component": "mod", "actual": "Ashley-ről a mod nem ad információt, és a megfigyelő sem.",
     "suggested_fix": "Felderítés kell, a teljes játék megfelelő részén."},
    {"id": "RISK-SPEECH-EVIDENCE", "classification": "Lehetséges kockázat", "severity": "Medium",
     "category": "test reliability", "component": "speech.lua / plugin",
     "actual": "A beszéd tesztjei csak azt igazolják, hogy a mod kérte a mondatot; hogy az NVDA kimondta, azt a tesztrendszer nem látja.",
     "suggested_fix": "A Tolk visszaigazolásának visszaadása a pluginból; az NVDA naplójának ellenőrzése."},
    {"id": "RISK-INPUT-CONFLICT", "classification": "Lehetséges kockázat", "severity": "Low",
     "category": "test reliability", "component": "qte, interact, examine, camera",
     "actual": "A teszt idejére szünetel az automata felvétel, a fejcélzás és a harci robotpilóta (memóriában, a beállításfájl változatlan), és ellenfélnél vagy elkapásnál a teszt áll le. A QTE-válasz szándékosan nem szünetel, és más modulok (használat, megvizsgálás, kamera) csak a játékos gombjára indulnak, de a teszt billentyűit ezek sem ismerik fel. Valódi játékban nem igazolt.",
     "suggested_fix": "Valódi játékban ellenőrizni a SAFETY-001 és QTE-001 forgatókönyvvel."},
]


def line_of(file, symbol):
    try:
        with open(os.path.join(ROOT, file), encoding="utf-8") as f:
            for n, text in enumerate(f, 1):
                if symbol in text:
                    return n
    except OSError:
        pass
    return None


def classify(issue, repro):
    """From the evidence: reproduced -> confirmed, seen once -> probable, passed again -> unverified."""
    if issue["source"] == "exploration":
        return "Valószínű" if "stuck" in issue["id"].lower() else "Megerősítetlen megfigyelés"
    if repro is None:
        return "Valószínű"
    verdicts = repro["verdicts"]
    if len(verdicts) > 1 and all(v == "fail" for v in verdicts):
        return "Megerősített"
    if len(verdicts) > 1 and "fail" in verdicts[1:]:
        return "Megerősített"
    if len(verdicts) > 1:
        return "Megerősítetlen megfigyelés"
    return "Valószínű"


def steps(actions):
    out = []
    for a in actions or []:
        if "act" in a:
            out.append(a["act"] + " " + ", ".join(f"{k}={v}" for k, v in a.items() if k != "act"))
        elif "result" in a:
            out.append("  eredmény: " + str(a["result"]) + (f", mozgás {a['moved']} m" if a.get("moved") is not None else ""))
    return out


def build(store, scenarios):
    by_id = {s["id"]: s for s in scenarios}
    repro = {}
    for r in store.data["repro"]:
        repro[r["scenario"]] = r
    out = []
    for issue in store.data["issues"].values():
        if issue["state"] not in ("open", "fixed_candidate"):
            continue
        d = issue.get("details") or {}
        s = by_id.get(issue.get("scenario") or "", {})
        rep = repro.get(issue.get("scenario"))
        out.append({
            "id": issue["id"], "title": issue["title"], "state": issue["state"],
            "severity": d.get("severity") or "Low", "category": d.get("category") or issue["source"],
            "component": d.get("component") or "ismeretlen",
            "source": [{"file": f, "line": line_of(f, sym), "symbol": sym} for f, sym in s.get("source", [])],
            "area": d.get("area"), "mod_version": d.get("mod_version"),
            "preconditions": d.get("preconditions"), "reproduction": steps(d.get("actions")) or "nincs rögzítve",
            "expected": d.get("expected"), "actual": issue.get("evidence"),
            "logs": [e for e in d.get("events", []) if e.get("type") in ("warn", "error", "action", "speech")][:10],
            "reliability": issue.get("reproduction") or "egyszer látva, nem ismételve",
            "classification": classify(issue, rep), "first_seen": issue["first_seen"], "times_seen": issue["times_seen"],
            "suggested_fix": "nincs javaslat; a hibát ki kell vizsgálni",
            "regression_test": (f"python tools/qa/qa.py run {issue['scenario']}" if issue.get("scenario")
                                else "a felfedező futtatása ugyanazon a helyen"),
        })
    out += [dict(g, state="open") for g in STATIC]
    return out


def text(defect):
    lines = [f"{defect['id']} [{defect['classification']}, {defect['severity']}]: {defect.get('title') or defect['actual']}"]
    for label, key in (("Összetevő", "component"), ("Kategória", "category"), ("Elvárt", "expected"),
                       ("Tényleges", "actual"), ("Megbízhatóság", "reliability"), ("Javaslat", "suggested_fix"),
                       ("Regressziós teszt", "regression_test"), ("Előfeltétel", "preconditions")):
        if defect.get(key):
            lines.append(f"  {label}: {defect[key]}")
    for src in defect.get("source", []):
        lines.append(f"  Forrás: {src['file']}" + (f", {src['line']}. sor" if src["line"] else "") + f" ({src['symbol']})")
    if isinstance(defect.get("reproduction"), list):
        lines.append("  Reprodukálás:")
        lines += ["    " + x for x in defect["reproduction"]]
    area = defect.get("area")
    if area:
        lines.append(f"  Hely: küldetés \"{area.get('objective')}\", térképek {area.get('maps')}")
    return "\n".join(lines)


def export(store, scenarios, folder):
    defects = build(store, scenarios)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, "defects-" + time.strftime("%Y%m%d-%H%M%S") + ".json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(defects, f, indent=1, ensure_ascii=False)
    for d in defects:
        print(text(d))
    print(f"{len(defects)} tétel, jelentés: {path}")
    return 0
