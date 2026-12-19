"""Screen observation: capture the game window and read its text locally.

What this is, honestly. Two sources:
 - Live video of the game window (LiveFeed, Windows Graphics Capture, the
   windows-capture package): about 48 frames a second measured here, only that
   window, and it works while the window is behind others. Frames are analysed a
   few times a second, not all of them.
 - Without that package, a screen grab (PIL), which is refused unless the game is
   the foreground window, so nothing of the user's other windows is captured.
The slow part is the text reading, not the picture: it runs only on regions that
changed. Sending keys still needs the game in front; only seeing does not.

Text is read with the Tesseract program installed on this computer (English
and Hungarian data), with no network and no model call.
"""
import ctypes
import os
import re
import subprocess
import sys
import time
from ctypes import wintypes

TESSERACT = os.environ.get("TESSERACT", r"C:\Program Files\Tesseract-OCR\tesseract.exe")
WINDOW_TITLE = "resident evil 4"
# Regions as fractions (left, top, right, bottom) of the game window.
REGIONS = {
    "full": (0.0, 0.0, 1.0, 1.0),
    "subtitles": (0.1, 0.78, 0.9, 0.97),     # dialogue lines at the bottom
    "prompt": (0.25, 0.55, 0.75, 0.85),      # "F: Open" style prompts, centre low
    "top": (0.0, 0.0, 1.0, 0.18),            # objective banners, notifications
}


class NotVisible(Exception):
    """The game window is not in front, so it cannot be captured."""


def _user32():
    u = ctypes.windll.user32
    try:
        u.SetProcessDPIAware()
    except Exception:
        pass
    return u


def find_window():
    u = _user32()
    found = []

    @ctypes.WINFUNCTYPE(ctypes.c_bool, wintypes.HWND, wintypes.LPARAM)
    def each(h, _):
        n = u.GetWindowTextLengthW(h)
        if n and u.IsWindowVisible(h):
            buf = ctypes.create_unicode_buffer(n + 1)
            u.GetWindowTextW(h, buf, n + 1)
            if buf.value.lower().startswith(WINDOW_TITLE):
                found.append(h)
        return True

    u.EnumWindows(each, 0)
    return found[0] if found else None


def foreground():
    """True when the game window is the one in front."""
    u = _user32()
    h = find_window()
    return h is not None and u.GetForegroundWindow() == h


def capture(path=None):
    """The game window's client area as a PIL image. Raises NotVisible."""
    from PIL import ImageGrab
    u = _user32()
    h = find_window()
    if h is None:
        raise NotVisible("the game window was not found")
    if u.GetForegroundWindow() != h:
        raise NotVisible("the game is not the window in front")
    if u.IsIconic(h):
        raise NotVisible("the game window is minimised")
    rect = wintypes.RECT()
    u.GetClientRect(h, ctypes.byref(rect))
    origin = wintypes.POINT(0, 0)
    u.ClientToScreen(h, ctypes.byref(origin))
    box = (origin.x, origin.y, origin.x + rect.right, origin.y + rect.bottom)
    img = ImageGrab.grab(bbox=box, all_screens=True)
    if path:
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        img.save(path)
    return img


def _prepare(img):
    """Grey, enlarged, with the text brought out: light text on dark and dark on light both work."""
    import numpy as np
    from PIL import Image
    g = img.convert("L")
    if g.width < 1600:
        g = g.resize((g.width * 2, g.height * 2), Image.Resampling.LANCZOS)
    a = np.asarray(g, dtype="uint8")
    # Text in the game is mostly light on a darker background: keep bright pixels.
    thr = max(150, int(np.percentile(a, 92)))
    bw = np.where(a >= thr, 0, 255).astype("uint8")     # black text on white for Tesseract
    return Image.fromarray(bw)


def ocr(img, region="full", lang="eng", psm=11):
    """Lines of text found in the region: [{'text', 'conf'}], best effort.

    Confidence is Tesseract's own, 0-100. Low values mean the text is unreliable.
    """
    if not os.path.exists(TESSERACT):
        raise RuntimeError("Tesseract is not installed at " + TESSERACT)
    l, t, r, b = REGIONS[region]
    w, h = img.size
    crop = img.crop((int(l * w), int(t * h), int(r * w), int(b * h)))
    prepared = _prepare(crop)
    tmp = os.path.join(os.environ.get("TEMP", "."), f"re4agent_ocr_{os.getpid()}.png")
    prepared.save(tmp)
    try:
        out = subprocess.run([TESSERACT, tmp, "stdout", "-l", lang, "--psm", str(psm), "tsv"],
                             capture_output=True, text=True, timeout=30, encoding="utf-8", errors="replace")
    finally:
        try:
            os.remove(tmp)
        except OSError:
            pass
    lines = {}
    for row in out.stdout.splitlines()[1:]:
        p = row.split("\t")
        if len(p) < 12 or not p[11].strip():
            continue
        try:
            conf = float(p[10])
        except ValueError:
            continue
        if conf < 0:
            continue
        key = (p[2], p[3], p[4])        # block, paragraph, line
        lines.setdefault(key, []).append((p[11].strip(), conf))
    result = []
    for words in lines.values():
        text = " ".join(w for w, _ in words)
        if len(re.sub(r"\W", "", text)) < 3:
            continue
        result.append({"text": text, "conf": round(sum(c for _, c in words) / len(words))})
    return result


def grab_live(timeout=3.0):
    """One frame of the game window through Windows Graphics Capture, even when the window is
    behind others. Raises NotVisible when the package or a frame is missing."""
    if not live_available():
        raise NotVisible("the windows-capture package is not installed")
    feed = LiveFeed(analysis_fps=30).start()
    try:
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            try:
                return feed.latest()
            except NotVisible:
                time.sleep(0.05)
        raise NotVisible("no frame arrived from the game window")
    finally:
        feed.stop()


def scan(regions=("subtitles", "prompt", "top"), save_to=None):
    """One observation of the screen. Returns a dict that says what could and could not be seen."""
    t0 = time.monotonic()
    try:
        try:
            img = grab_live()                  # works with the game behind other windows
            if save_to:
                os.makedirs(os.path.dirname(os.path.abspath(save_to)), exist_ok=True)
                img.save(save_to)
        except NotVisible:
            img = capture(save_to)             # a grab of the foreground window
    except NotVisible as e:
        return {"seen": False, "why": str(e), "seconds": round(time.monotonic() - t0, 2)}
    out = {"seen": True, "size": list(img.size), "text": {}}
    for r in regions:
        try:
            out["text"][r] = ocr(img, r)
        except Exception as e:
            out["text"][r] = []
            out.setdefault("errors", []).append(f"{r}: {e}")
    out["seconds"] = round(time.monotonic() - t0, 2)
    return out


class LiveFeed:
    """Live video of the game window through Windows Graphics Capture (the windows-capture
    package). It captures that one window only, and it works while the window is behind
    others: frames arrive at the game's own pace (about 50 per second measured here). The
    feed keeps the latest frame and hands out a copy at most `analysis_fps` times a second,
    so the analysis never has to keep up with the video.
    """

    def __init__(self, analysis_fps=10.0):
        import threading
        self.gap = 1.0 / analysis_fps
        self._lock = threading.Lock()
        self._frame, self._frame_t = None, 0.0
        self._last_kept = 0.0
        self.received, self.kept, self.error = 0, 0, None
        self._t0 = None
        self._control = None

    def start(self):
        from windows_capture import WindowsCapture
        h = find_window()
        if h is None:
            raise NotVisible("the game window was not found")
        cap = WindowsCapture(cursor_capture=False, draw_border=False, window_hwnd=h)
        self._t0 = time.monotonic()

        @cap.event
        def on_frame_arrived(frame, control):
            self.received += 1
            now = time.monotonic()
            if now - self._last_kept < self.gap:
                return
            self._last_kept = now
            buf = frame.frame_buffer                    # BGRA, numpy
            rgb = buf[..., 2::-1].copy()                # copy: the buffer is reused by the capture
            with self._lock:
                self._frame, self._frame_t = rgb, now
                self.kept += 1

        @cap.event
        def on_closed():
            self.error = "the capture closed"

        self._control = cap.start_free_threaded()
        return self

    def latest(self, max_age=2.0):
        """The newest frame as a PIL image. Raises NotVisible when none arrived lately."""
        from PIL import Image
        with self._lock:
            frame, t = self._frame, self._frame_t
        if frame is None or time.monotonic() - t > max_age:
            raise NotVisible("no new frame from the game window")
        return Image.fromarray(frame)

    def stop(self):
        try:
            if self._control is not None:
                self._control.stop()
        except Exception:
            pass

    def stats(self):
        secs = max(0.001, time.monotonic() - (self._t0 or time.monotonic()))
        return {"source": "Windows Graphics Capture (live video of the game window)",
                "video_fps_from_the_game": round(self.received / secs, 1),
                "frames_handed_to_analysis": self.kept}


def live_available():
    try:
        import windows_capture  # noqa: F401
        return True
    except Exception:
        return False


class Watcher:
    """Change-driven observation. A thread takes a cheap picture a few times a second,
    compares each region with the one before (a small greyscale copy), and runs the slow
    text reading only on a region that changed, and not more often than `ocr_gap` seconds
    per region. It reads at most what the pictures show: it is sampling at `fps`, not
    video, and it says so in stats().

    The game must be the window in front; while it is not, the thread idles and counts it.
    """

    CHANGE = 6.0          # mean grey-level difference of the small copy that counts as a change
    SMALL = (96, 60)

    def __init__(self, fps=3.0, ocr_gap=1.5, regions=("subtitles", "prompt", "top"), keep=200, live=None):
        import threading
        self.fps, self.ocr_gap, self.regions, self.keep = fps, ocr_gap, regions, keep
        # live: True = live video (error if unavailable), False = screen grabs, None = live when possible
        self.live_requested = live
        self.feed = None
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)
        self.seen = []                     # {time, region, text, conf}
        self.last_text = {}                # region -> the lines last read
        self._prev = {}
        self._last_ocr = {}
        self.n = {"frames": 0, "not_visible": 0, "changes": 0, "ocr_runs": 0}
        self.ms = {"capture": 0.0, "compare": 0.0, "ocr": 0.0}
        self.started = None

    def start(self):
        self.started = time.monotonic()
        if self.live_requested is not False and live_available():
            try:
                self.feed = LiveFeed(analysis_fps=self.fps).start()
            except Exception as e:
                if self.live_requested:
                    raise
                self.feed = None
                self.fallback = f"live video unavailable ({e}); screen grabs instead"
        elif self.live_requested:
            raise RuntimeError("the windows-capture package is not installed")
        self._thread.start()
        return self

    def stop(self):
        self._stop.set()
        self._thread.join(timeout=5)
        if self.feed is not None:
            self.feed.stop()

    def _frame(self):
        """The picture to analyse: the live feed's newest frame, else a screen grab."""
        return self.feed.latest() if self.feed is not None else capture()

    def _small(self, img, region):
        import numpy as np
        l, t, r, b = REGIONS[region]
        w, h = img.size
        crop = img.crop((int(l * w), int(t * h), int(r * w), int(b * h))).convert("L").resize(self.SMALL)
        return np.asarray(crop, dtype="int16")

    def _run(self):
        import numpy as np
        period = 1.0 / self.fps
        while not self._stop.is_set():
            t0 = time.monotonic()
            try:
                c0 = time.perf_counter()
                img = self._frame()
                self.ms["capture"] += time.perf_counter() - c0
            except NotVisible:
                self.n["not_visible"] += 1
                self._prev.clear()
                self._stop.wait(period)
                continue
            except Exception:
                self._stop.wait(period)
                continue
            self.n["frames"] += 1
            for region in self.regions:
                c1 = time.perf_counter()
                small = self._small(img, region)
                prev = self._prev.get(region)
                changed = prev is None or float(np.abs(small - prev).mean()) >= self.CHANGE
                self._prev[region] = small
                self.ms["compare"] += time.perf_counter() - c1
                if not changed:
                    continue
                self.n["changes"] += 1
                if t0 - self._last_ocr.get(region, -99) < self.ocr_gap:
                    self._prev.pop(region, None)       # look again at the next picture
                    continue
                self._last_ocr[region] = t0
                o0 = time.perf_counter()
                try:
                    lines = ocr(img, region)
                except Exception:
                    lines = []
                self.ms["ocr"] += time.perf_counter() - o0
                self.n["ocr_runs"] += 1
                with self._lock:
                    if [l["text"] for l in lines] != [l["text"] for l in self.last_text.get(region, [])]:
                        for l in lines:
                            self.seen.append({"time": time.strftime("%H:%M:%S"), "region": region, **l})
                        self.seen = self.seen[-self.keep:]
                    self.last_text[region] = lines
            self._stop.wait(max(0.0, period - (time.monotonic() - t0)))

    def collect(self):
        """What has been read since the last call, in the same shape as scan()."""
        with self._lock:
            seen, self.seen = self.seen, []
            last = {r: list(v) for r, v in self.last_text.items()}
        text = {r: [] for r in self.regions}
        for item in seen:
            text[item["region"]].append({"text": item["text"], "conf": item["conf"]})
        n = self.n
        return {"seen": n["frames"] > 0, "why": None if n["frames"] else "the game was not in front",
                "text": text, "on_screen_now": last, "stats": self.stats()}

    def stats(self):
        n, secs = self.n, max(0.001, time.monotonic() - (self.started or time.monotonic()))
        frames = max(1, n["frames"])
        live = self.feed.stats() if self.feed is not None else {"source": "screen grabs of the foreground window"}
        return {**live, "seconds": round(secs, 1), "frames": n["frames"], "fps_actual": round(n["frames"] / secs, 2),
                "frames_missing": n["not_visible"], "regions_changed": n["changes"],
                "ocr_runs": n["ocr_runs"], "capture_ms_avg": round(self.ms["capture"] / frames * 1000, 1),
                "compare_ms_avg_per_frame": round(self.ms["compare"] / frames * 1000, 1),
                "ocr_s_avg": round(self.ms["ocr"] / max(1, n["ocr_runs"]), 2),
                "note": ("live video, analysed %.0f times a second: text that comes and goes between two analysed frames is missed"
                         % self.fps) if self.feed is not None else
                "sampled pictures, not video: a text that appears and goes between two pictures is missed"}


if __name__ == "__main__":
    import json
    sys.stdout.reconfigure(encoding="utf-8")
    shot = sys.argv[1] if len(sys.argv) > 1 else None
    print(json.dumps(scan(save_to=shot), ensure_ascii=False, indent=1))
