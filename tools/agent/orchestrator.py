"""The central orchestrator: one persistent session that plays, observes,
evaluates, and hands over to development when the mod needs repairing.

Division of work, stated plainly: this program plays (it reuses the QA play
loop, controller, guard and bridge), observes (telemetry, the mod's events, the
screen), judges what it saw into findings, keeps the campaign state and the
checkpoints, and decides WHEN gameplay has to stop for a repair. The repair
itself, finding the cause and changing the code, is done by Claude Code, which
is the reasoning layer of the session: it reads `agent.py findings`, works with
the functions in ops.py, and starts the run again. The session state in
build/agent/session.json is what makes that one continuous session: the
campaign, the play memory, the findings and the repair records all carry over.

Only one writer drives the game: this orchestrator, through the QA bridge, whose
guard program stays in charge of the emergency stop.
"""
import os
import sys
import time

import core
import ops
import perceive
import vision

sys.path.insert(0, os.path.join(core.ROOT, "tools", "qa"))
import play as P  # noqa: E402
import session as S  # noqa: E402

CHECKPOINT_EVERY = 600       # seconds, besides every objective change
CHECKPOINT_MIN_GAP = 120
RECOVERIES = 5               # consecutive recoveries before a human is asked
DEV_SEVERITIES = ("medium", "high")


def value(field):
    try:
        return S.value(field)
    except Exception:
        return None


class Orchestrator:
    def __init__(self, store, journal, screen=True):
        self.store, self.journal, self.screen = store, journal, screen
        self.last_checkpoint = 0.0
        self.watcher = None
        self.stop_file = os.path.join(store.dir, "stop.request")

    # ---- control -----------------------------------------------------------------
    def request_stop(self):
        with open(self.stop_file, "w") as f:
            f.write("x")

    def clear_stop(self):
        if os.path.exists(self.stop_file):
            os.remove(self.stop_file)

    def stop_reason(self):
        return "stop requested" if os.path.exists(self.stop_file) else None

    # ---- findings ----------------------------------------------------------------
    def record_findings(self, findings):
        """Adds findings to the session. Returns those that are new or came back."""
        known, fresh = self.store.data["findings"], []
        for f in findings:
            rec = known.get(f["key"])
            if rec is None:
                known[f["key"]] = {**f, "count": 1, "first": core.now_text(), "last": core.now_text(), "status": "open"}
                fresh.append(f)
                self.journal.log("error" if f["severity"] == "high" else "action",
                                 f"Finding, {f['class'].lower()}: {f['summary']}", speak=True)
            else:
                rec["count"] += 1
                rec["last"] = core.now_text()
                issue = self.store.data["issues"].get(f["key"])
                if issue and issue["status"] in ("fixed_in_game", "fixed_untested_in_game"):
                    rec["status"] = "regressed" if issue["status"] == "fixed_in_game" else "open"
                    issue["status"] = "open"
                    fresh.append(f)
                    self.journal.log("error", f"The problem is back after the repair: {f['summary']}")
        self.store.save()
        return fresh

    def development_needed(self):
        """Open findings that justify pausing the game for a repair."""
        out = []
        for key, f in self.store.data["findings"].items():
            issue = self.store.data["issues"].get(key, {})
            if f["status"] not in ("open", "regressed") or issue.get("status") in ("needs_human", "in_progress"):
                continue
            if f["component"] == "agent":
                continue            # the agent's own limits are for a human, not for the mod
            if (f["class"] == "Confirmed" and f["severity"] in DEV_SEVERITIES) or f["count"] >= 3 and f["class"] != "Unverified":
                out.append(f)
        return out

    # ---- campaign ----------------------------------------------------------------
    def update_campaign(self, state):
        c = self.store.data["campaign"]
        game = state.get("game") or {}
        objective = value(game.get("objective") or {"status": "unavailable"})
        area = value(game.get("area_maps") or {"status": "unavailable"})
        pos = value(state["player"].get("position") or {"status": "unavailable"})
        c["position"] = {k: round(pos[k], 1) for k in ("x", "y", "z") if pos and k in pos} or c["position"]
        c["area"] = area or c["area"]
        c["chapter"] = value(game.get("chapter") or {"status": "unavailable"}) or c["chapter"]    # not readable: stays None
        if objective and objective != c["objective"]:
            c["history"].append({"time": core.now_text(), "objective": objective, "area": area})
            c["history"] = c["history"][-100:]
            c["objective_changes"] += 1
            c["objective"] = objective
            self.journal.log("action", f"Objective: {objective}")
            self.checkpoint(f"objective: {objective}")
        self.store.save()

    def checkpoint(self, label):
        if time.monotonic() - self.last_checkpoint < CHECKPOINT_MIN_GAP and self.last_checkpoint:
            return None
        self.last_checkpoint = time.monotonic()
        cp = ops.create_checkpoint(self.store, label)
        self.journal.log("action", f"Checkpoint saved, {cp['save_files']} save files")
        return cp

    # ---- one slice ---------------------------------------------------------------
    def slice(self, game, seconds, offset=0.10, settle=0.25, min_health=0.4):
        """Plays for up to `seconds`, then looks at what happened and judges it."""
        mem = P.Memory.from_dict(self.store.data["memory"])
        since = game.last_seq()
        result = P.play(game, budget=seconds, offset=offset, settle=settle, min_health=min_health,
                        memory=mem, stop=self.stop_reason, lifecycle=False)
        self.store.data["memory"] = mem.to_dict()
        self.store.data["slices"] += 1
        self.store.data["play_seconds"] = round(self.store.data["play_seconds"] + result["seconds"], 1)
        self.store.data["last_slice"] = {"time": core.now_text(), "stopped_because": result["stopped_because"],
                                         "steps": len(result["steps"]), "shots": len(result["shots"]),
                                         "seconds": result["seconds"]}
        obs = perceive.observe(game, since, screen=self.screen, shot_dir=os.path.join(self.store.dir, "shots"),
                               watcher=self.watcher)
        if obs["screen"] and obs["screen"].get("stats"):
            self.store.data["last_slice"]["observation"] = obs["screen"]["stats"]
        self.update_campaign(obs["state"])
        found = perceive.evaluate_slice(result) + perceive.evaluate(obs)
        self.record_findings(found)
        if obs["screen"] is not None and not obs["screen"].get("seen"):
            self.journal.log("note", "Screen not read: " + obs["screen"].get("why", ""), speak=False)
        self.store.save()
        return {"result": result, "observation": obs, "findings": found}

    # ---- what a slice's ending means --------------------------------------------
    def signal(self, result):
        why = result["stopped_because"] or ""
        if why == "time budget spent":
            return "continue"
        if why.startswith("paused by the orchestrator"):
            return "stop"
        if why.startswith("test input stopped") or why.startswith("refused") or "guard" in why:
            return "recover"
        if "menu" in why:
            return "wait"
        if "grab" in why:
            return "wait"
        if why.startswith("health"):
            return "blocked"
        if why == "nothing left to walk to":
            return "blocked"
        return "recover"

    # ---- the session -------------------------------------------------------------
    def describe(self):
        d = self.store.data
        c = d["campaign"]
        open_f = [f for f in d["findings"].values() if f["status"] in ("open", "regressed")]
        needs = len(self.development_needed())
        parts = [f"Phase {d['phase']}" + (f", {d['phase_reason']}" if d["phase_reason"] else "") + ".",
                 f"Objective: {c['objective'] or 'unknown'}.",
                 f"{d['slices']} play slices, {round(d['play_seconds'] / 60, 1)} minutes.",
                 f"{len(open_f)} open findings, {needs} need repair.",
                 f"{len(d['checkpoints'])} checkpoints."]
        if d["last_slice"]:
            parts.append(f"Last slice: {d['last_slice']['stopped_because']}.")
        return " ".join(parts)

    def run(self, directory, minutes=30, slice_seconds=60, wait=600, log=print):
        """Plays until the time is up, a stop is requested, a repair is needed, or a human is.
        Returns {'outcome', ...}: playing, finished, stopped, development_needed, blocked."""
        end = time.monotonic() + minutes * 60
        self.clear_stop()
        self.store.data["stop_requested"] = False
        self.store.set_phase("playing", "")
        recoveries, outcome = 0, None
        while outcome is None:
            if time.monotonic() >= end:
                outcome = {"outcome": "finished", "why": "the session time is up"}
                break
            if self.stop_reason():
                outcome = {"outcome": "stopped", "why": "stop requested"}
                break
            try:
                with S.armed(directory, wait, observe_near=True) as (client, game):
                    self.journal.game = game
                    if self.screen and self.watcher is None:
                        self.watcher = vision.Watcher(fps=8, ocr_gap=1.0).start()
                    self.journal.log("started", f"Autonomous session {self.store.data['id']} playing")
                    self.checkpoint("session start")
                    recoveries = 0
                    while outcome is None:
                        if time.monotonic() >= end:
                            outcome = {"outcome": "finished", "why": "the session time is up"}
                            break
                        s = self.slice(game, min(slice_seconds, max(5, end - time.monotonic())))
                        sig = self.signal(s["result"])
                        log(f"slice: {s['result']['stopped_because']} -> {sig}")
                        if sig == "stop":
                            outcome = {"outcome": "stopped", "why": "stop requested"}
                        elif sig == "blocked":
                            why = s["result"]["stopped_because"]
                            self.store.set_phase("blocked", why)
                            self.journal.log("error", f"A human is needed: {why}")
                            outcome = {"outcome": "blocked", "why": why}
                        elif sig == "recover":
                            self.store.set_phase("recovering", s["result"]["stopped_because"])
                            self.journal.log("recovery", "Recovering: " + s["result"]["stopped_because"])
                            break
                        elif sig == "wait":
                            self.store.set_phase("paused", s["result"]["stopped_because"])
                            self.journal.log("recovery", "Waiting: " + s["result"]["stopped_because"])
                            time.sleep(5)
                            self.store.set_phase("playing", "")
                        else:
                            self.store.set_phase("playing", "")
                        needs = self.development_needed()
                        if needs and outcome is None:
                            self.store.set_phase("developing", needs[0]["summary"])
                            self.journal.log("action", f"Pausing play for repair: {needs[0]['summary']}")
                            outcome = {"outcome": "development_needed", "findings": needs}
                    if outcome is not None:        # said while the game is still reachable
                        self._end_log(outcome)
            except S.NotReady as e:
                recoveries += 1
                self.store.set_phase("recovering", str(e))
                self.journal.log("recovery", f"The game is not ready: {e}", speak=False)
                if recoveries > RECOVERIES:
                    self.store.set_phase("blocked", str(e))
                    outcome = {"outcome": "blocked", "why": str(e)}
                time.sleep(5)
            except Exception as e:   # the session must not die of its own bug: it is a finding
                recoveries += 1
                self.record_findings([perceive._finding("agent-exception:" + type(e).__name__ + str(e)[:50], "high",
                                                        "Confirmed", "agent", f"the agent failed: {type(e).__name__}: {e}",
                                                        [repr(e)], "high")])
                if recoveries > RECOVERIES:
                    outcome = {"outcome": "blocked", "why": f"repeated agent errors: {e}"}
                time.sleep(3)
            if outcome is None and self.store.data["phase"] != "playing":
                self.store.set_phase("playing", "")
        if self.watcher is not None:
            self.watcher.stop()
            self.watcher = None
        self.journal.game = None
        if not getattr(self, "_ended", False):
            self._end_log(outcome)
        phase = {"finished": "paused", "stopped": "paused", "development_needed": "developing", "blocked": "blocked"}
        self.store.set_phase(phase.get(outcome["outcome"], "paused"), outcome.get("why", ""))
        self._ended = False
        return outcome

    def _end_log(self, outcome):
        self._ended = True
        self.journal.log("completed" if outcome["outcome"] in ("finished", "stopped") else "error",
                         f"Session ended: {outcome['outcome']}. " + outcome.get("why", ""))
