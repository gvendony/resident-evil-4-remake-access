"""Combined perception and the accessibility evaluator.

observe() gathers three sources and keeps them apart: the mod's telemetry (the
state snapshot), what the mod said and warned about (the event log), and the
screen (OCR). evaluate() compares them and turns disagreements and defects into
findings. No source is trusted alone: a screen reading that the telemetry
contradicts is a finding about one of them, with the confidence of each recorded.

Finding classes follow the QA reports: Confirmed, Probable, Potential, Missing,
Unverified. Nothing here invents evidence: every finding carries what was seen.
"""
import re
import time

import vision

OCR_MIN_CONF = 70           # below this a screen reading is not used as evidence
REPEAT_COUNT, REPEAT_SECONDS = 4, 10.0
PROMPT_SILENCE_SECONDS = 8.0


def words(text):
    return {w for w in re.findall(r"[a-z']{3,}", text.lower())}


def observe(game, since, screen=True, shot_dir=None, watcher=None):
    """One observation: telemetry, new mod events and (when the game is in front) the screen."""
    obs = {"time": time.strftime("%H:%M:%S"), "state": game.state()}
    events = game.events(since)
    obs["events"] = events
    obs["last_seq"] = events[-1]["seq"] if events else since
    obs["speech"] = [e for e in events if e.get("type") == "speech"]
    obs["screen"] = None
    if screen and watcher is not None:
        obs["screen"] = watcher.collect()      # what the watcher read while the slice was played
    elif screen:
        path = None
        if shot_dir:
            path = f"{shot_dir}/screen-{time.strftime('%H%M%S')}.png"
        obs["screen"] = vision.scan(save_to=path)
        if path and obs["screen"].get("seen"):
            obs["screen"]["file"] = path
    return obs


def _finding(key, severity, klass, component, summary, evidence, confidence):
    return {"key": key, "severity": severity, "class": klass, "component": component,
            "summary": summary, "evidence": evidence, "confidence": confidence}


def evaluate(obs):
    """Findings from one observation. Each rule says what it compared."""
    out = []
    state = obs["state"]
    # 1. The mod's own warnings and errors are Confirmed defects of the mod (or its tools).
    for e in obs["events"]:
        if e.get("type") in ("warn", "error") and not str(e.get("text", "")).startswith("qa:"):
            text = re.sub(r"\d+", "N", str(e["text"]))[:90]
            out.append(_finding("mod-" + e["type"] + ":" + text, "high" if e["type"] == "error" else "medium",
                                "Confirmed", "mod", f"the mod logged a {e['type']}", [str(e["text"])[:300]], "high"))
    # 2. Excessive repetition: the same text again and again is noise for a blind player.
    speech = obs["speech"]
    for text in {s["text"] for s in speech}:
        times = sorted(s["t"] for s in speech if s["text"] == text)
        for i in range(len(times) - REPEAT_COUNT + 1):
            if times[i + REPEAT_COUNT - 1] - times[i] <= REPEAT_SECONDS:
                out.append(_finding("repeat:" + text[:60], "low", "Confirmed", "speech",
                                    f"the same announcement {REPEAT_COUNT} times within {REPEAT_SECONDS:.0f} s",
                                    [text], "high"))
                break
    # 3. A prompt the telemetry sees but nothing announced.
    inter = state.get("interaction", {})
    shown = (inter.get("prompt_shown") or {}).get("value")
    if shown:
        recent = [s for s in speech if re.search(r"\bF\b|press|enter|prompt", s["text"], re.I)]
        if not recent and obs.get("last_prompt_silent", 0) >= PROMPT_SILENCE_SECONDS:
            out.append(_finding("prompt-silent", "medium", "Probable", "interaction",
                                "an action prompt was shown for a while and the mod announced none",
                                [f"prompt_shown true, {len(speech)} announcements in this window"], "medium"))
    # 4. The screen against the telemetry, only with a trustworthy reading.
    screen = obs.get("screen") or {}
    if screen.get("seen"):
        sub = [l for l in screen["text"].get("subtitles", []) if l["conf"] >= OCR_MIN_CONF and len(l["text"]) >= 15]
        if sub:
            seen_words = set().union(*(words(l["text"]) for l in sub))
            said_words = set().union(*(words(s["text"]) for s in speech), set())
            if seen_words and len(seen_words & said_words) / len(seen_words) < 0.3 and not speech:
                out.append(_finding("subtitle-not-announced", "medium", "Probable", "subtitles",
                                    "a subtitle is on screen and the mod announced nothing",
                                    [l["text"] for l in sub][:3], "medium"))
        prompt = [l for l in screen["text"].get("prompt", []) if l["conf"] >= OCR_MIN_CONF]
        if prompt and shown is False and re.search(r"\b(open|press|pick|examine|climb|enter)\b",
                                                   " ".join(l["text"] for l in prompt), re.I):
            out.append(_finding("prompt-on-screen-not-in-telemetry", "low", "Potential", "interaction",
                                "the screen shows an action prompt that the telemetry does not report",
                                [l["text"] for l in prompt][:3], "low"))
    return out


def evaluate_slice(result):
    """Findings from what one play slice did (stuck targets, refused actions, doubtful shots)."""
    out = []
    for s in result.get("steps", []):
        note = s.get("note", "")
        if "given up" in note:
            blocked = any("Blocked" in t for t in s.get("said", []))
            out.append(_finding(f"nav-stuck:{s.get('kind')}:{s.get('to')}", "medium", "Probable", "navigation",
                                f"no progress toward {s.get('to')} ({s.get('kind')})"
                                + (", the mod said Blocked" if blocked else ", the mod said nothing about it"),
                                [f"{s.get('before')} m to {s.get('after')} m"] + s.get("said", [])[-2:], "medium"))
        if "refused" in note:
            out.append(_finding(f"action-refused:{note[:60]}", "medium", "Confirmed", "agent", note, [], "high"))
    for sh in result.get("shots", []):
        if str(sh.get("outcome", "")).startswith("uncertain"):
            out.append(_finding("shot-uncertain", "low", "Unverified", "combat",
                                "a shot whose outcome could not be read", [str(sh)[:200]], "low"))
    for w in result.get("mod_warnings", []):
        out.append(_finding("mod-warn:" + re.sub(r"\d+", "N", w)[:90], "medium", "Confirmed", "mod",
                            "the mod logged a warning during play", [w[:300]], "high"))
    return out
