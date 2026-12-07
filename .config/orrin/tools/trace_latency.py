#!/usr/bin/env python3
"""Per-stage latency from core/trace.py's trace.log (and trace.log.old): medians and p90s per period, split by
route (fast / local / claude) and by where the reply played (room speaker / other Bluetooth = headphones /
laptop / default output).

  tools/trace_latency.py                                  everything in the log, one period
  tools/trace_latency.py --period 2026-11-20:2026-11-30 --period 2026-12-01:   compare periods
  tools/trace_latency.py --turns                          one line per spoken turn as well

Trace lines carry only the wall time. Since 2026-12 the trace writes a "# YYYY-MM-DD" line at each start and at
midnight; older lines are dated by matching them against the action log (a reply's text and time) and the
wake-word clips (wakes/MMDD-HHMMSS-*.wav), and a day nothing matched is the day between its dated neighbours.

Stages (ms): vad = listen → end of speech (includes the speech itself), stt = Whisper, route = transcript →
routing decision, claude.first = Claude's first sentence, handle = the whole request, reply→sound = handle done →
first audio written, ttfs = end of speech → first audio (time to first sound), total = wake → first audio."""
import argparse
import os
import re
import sqlite3
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

STATE = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "orrin"
DB = Path(os.environ.get("ORRIN_DB") or Path.home() / ".local/share/orrin/orrin.db")
LINE = re.compile(r'^(\d\d:\d\d:\d\d\.\d{3})  (?:#(\d+)\s+\+(\d+)\s+|\s{13,})(\S+)\s*(.*)$')
FIELD = re.compile(r'(\w[\w.]*)=("(?:[^"]*)"|\S+)')
CLIP = re.compile(r'(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)-')


def secs(t):
    h, m, s = t[:8].split(":")
    return int(h) * 3600 + int(m) * 60 + int(s)


def read(files):
    """→ trace entries (dicts) in file order, each with a day segment and a date when it's known."""
    out, seg, prev, marked = [], 0, None, None
    for f in files:
        if not f.exists():
            continue
        for raw in f.open(encoding="utf-8", errors="replace"):
            raw = raw.rstrip("\n")
            if raw.startswith("# "):
                try:
                    marked = date.fromisoformat(raw[2:12])
                except ValueError:
                    continue
                seg, prev = seg + 1, None
                continue
            m = LINE.match(raw)
            if not m:
                continue
            t, n, rel, stage, rest = m.groups()
            s = secs(t)
            if prev is not None and s < prev - 3600:      # the clock went back: the next day (or later)
                seg += 1
                marked = marked + timedelta(days=1) if marked else None
            prev = s
            out.append({"t": t, "sec": s, "n": int(n) if n else None, "rel": int(rel) if rel else None,
                        "stage": stage, "f": {k: v.strip('"') for k, v in FIELD.findall(rest)},
                        "seg": seg, "date": marked})
    return out


def date_segments(lines, start_year):
    """Dates for segments without a date line: votes from the action log and wake clips, gaps filled in order."""
    anchors = {}
    try:
        with sqlite3.connect(f"file:{DB}?mode=ro", uri=True) as db:
            for ts, res in db.execute("select ts, result from action_log"):
                anchors.setdefault(("reply", res.strip()), []).append(datetime.fromtimestamp(ts))
    except sqlite3.Error:
        pass
    clips = []
    for d in (STATE / "wakes", STATE / "rec"):
        for f in (d.iterdir() if d.is_dir() else []):
            m = CLIP.match(f.name)
            if m:
                try:
                    clips.append(datetime(start_year, int(m[1]), int(m[2]), int(m[3]), int(m[4]), int(m[5])))
                except ValueError:
                    pass
    votes = {}
    for x in lines:
        if x["date"] is not None:
            continue
        cands = anchors.get(("reply", x["f"].get("text", "").strip()), []) if x["stage"] == "reply" else (
            clips if x["stage"] == "wake" else [])
        for d in cands:
            if abs(d.hour * 3600 + d.minute * 60 + d.second - x["sec"]) <= 3:
                v = votes.setdefault(x["seg"], {})
                v[d.date()] = v.get(d.date(), 0) + 1
    known = {s: max(v, key=v.get) for s, v in votes.items()}
    for x in lines:
        if x["date"] is not None:
            known.setdefault(x["seg"], x["date"])
    segs = sorted({x["seg"] for x in lines})
    for i, s in enumerate(segs):                  # an unmatched day: the day after the previous dated one
        if s not in known:
            before = [known[p] for p in segs[:i] if p in known]
            if before:
                known[s] = before[-1] + timedelta(days=1)
    for x in lines:
        if x["date"] is None:
            x["date"] = known.get(x["seg"])
    return lines


def turns(lines):
    """One dict per spoken turn (listen → stt → route → reply → first audio)."""
    out, cur = [], None
    for x in lines:
        if x["n"] is None:
            continue
        s, f = x["stage"], x["f"]
        if s == "listen":
            cur = {"date": x["date"], "t": x["t"], "kind": f.get("kind"), "listen": x["rel"]}
            out.append(cur)
            continue
        if cur is None:
            continue
        if s == "vad.end":
            cur["vad_end"], cur["vad_reason"] = x["rel"], f.get("reason")
        elif s == "stt":
            cur.update(stt=int(f.get("ms", 0)), stt_at=x["rel"], text=f.get("command", f.get("text")))
        elif s == "route" and "route" not in cur:
            cur.update(route=f.get("to"), route_at=x["rel"])
        elif s == "claude.sentence" and "c_first" not in cur:
            cur["c_first"] = int(f["ms"])
        elif s == "reply" and "reply_at" not in cur:
            cur.update(handle=int(f.get("ms", 0)), reply_at=x["rel"])
        elif s == "tts.audio" and "sound_at" not in cur:
            cur.update(sound_at=x["rel"], sink=f.get("sink", ""), out=f.get("out", ""))
            if f.get("since_speech_end", "None").lstrip("-").isdigit():
                cur["ttfs"] = int(f["since_speech_end"])
    return [t for t in out if t.get("date") and t.get("text") and t.get("route")]


def group(t):
    r = t["route"]
    return "fast" if r == "fast" else "local" if r in ("local", "ask", "llm") else "claude" if r == "claude" else r


def room_speaker():
    """The room speaker's sink prefix (Settings → ORRIN → Speaker), or "" when none is set."""
    import json
    try:
        mac = json.loads((Path.home() / ".config/quickshell/settings.json").read_text()).get("orrinSpeaker") or ""
    except (OSError, ValueError):
        mac = ""
    return "bluez_output." + mac.strip().replace(":", "_") if mac.strip() else ""


ROOM = room_speaker()


def device(t):
    """Where the reply played: room (the Bluetooth room speaker), bt-other (any other Bluetooth sink: headphones),
    laptop (its speakers, the room speaker's fallback), or for the default output what it was (headphones / speaker:
    traced since 2026-12) or default (older lines: unknown)."""
    s = t.get("sink", "")
    if not s:
        return "-"
    if ROOM and s.startswith(ROOM):
        return "room"
    if s.startswith("bluez_output"):
        return "bt-other"
    if "Speaker" in s:
        return "laptop"
    return {"headphones": "headphones", "speaker": "speaker", "bt_speaker": "bt-other"}.get(t.get("out"), "default")


def q(v, p):
    v = sorted(v)
    k = (len(v) - 1) * p
    i = int(k)
    return v[i] if i + 1 >= len(v) else v[i] + (v[i + 1] - v[i]) * (k - i)


METRICS = [
    ("vad (listen → speech end)", None, lambda t: t["vad_end"] - t["listen"] if t.get("vad_reason") == "silence" else None),
    ("stt", None, lambda t: t.get("stt")),
    ("route (stt → decision)", None, lambda t: t["route_at"] - t["stt_at"] if "route_at" in t and "stt_at" in t else None),
    ("claude first sentence", "claude", lambda t: t.get("c_first")),
    ("handle", None, lambda t: t.get("handle")),
    ("reply → sound", None, lambda t: t["sound_at"] - t["reply_at"] if "sound_at" in t and "reply_at" in t else None),
    ("ttfs (speech end → sound)", None, lambda t: t.get("ttfs")),
    ("total (wake → sound)", None, lambda t: t.get("sound_at") if t.get("kind") == "command" else None),
]


def table(ts, periods):
    print(f"{'stage':28} {'split':16} " + " ".join(f"{p[2]:>22}" for p in periods))
    splits = [("all", lambda t: True)] + [(g, lambda t, g=g: group(t) == g) for g in ("fast", "local", "claude")] + [
        (f"claude/{d}", lambda t, d=d: group(t) == "claude" and device(t) == d) for d in ("headphones", "speaker", "room", "bt-other", "laptop", "default")]
    for name, only, fn in METRICS:
        for sname, sel in splits:
            if only and not sname.startswith(only) and sname != "all":
                continue
            if sname.startswith("claude/") and name not in ("reply → sound", "ttfs (speech end → sound)"):
                continue
            cells, any_ = [], False
            for a, b, _ in periods:
                v = [fn(t) for t in ts if sel(t) and (a is None or t["date"] >= a) and (b is None or t["date"] <= b)]
                v = [x for x in v if x is not None]
                any_ |= bool(v)
                cells.append(f"n={len(v):<3} {q(v, .5):6.0f} /{q(v, .9):6.0f}" if v else f"{'n=0':>22}")
            if any_:
                print(f"{name:28} {sname:16} " + " ".join(f"{c:>22}" for c in cells))
    print("cells: n, median / p90 in ms")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--period", action="append", default=[], help="FROM:TO dates (either side may be empty)")
    ap.add_argument("--turns", action="store_true", help="list every spoken turn too")
    ap.add_argument("--log", type=Path, default=STATE / "trace.log")
    ap.add_argument("--year", type=int, default=date.today().year, help="year of the wake-clip names (MMDD)")
    a = ap.parse_args(argv)
    lines = date_segments(read([a.log.with_suffix(".log.old"), a.log]), a.year)
    ts = turns(lines)
    periods = []
    for p in a.period or [":"]:
        lo, _, hi = p.partition(":")
        periods.append((date.fromisoformat(lo) if lo else None, date.fromisoformat(hi) if hi else None, p))
    if a.turns:
        for t in ts:
            print(t["date"], t["t"][:8], f"{group(t):6} {device(t):9}", " ".join(
                f"{k}={t[k]}" for k in ("stt", "handle", "c_first", "ttfs") if k in t),
                f"reply→sound={t['sound_at'] - t['reply_at']}" if "sound_at" in t and "reply_at" in t else "")
    table(ts, periods)
    return 0


if __name__ == "__main__":
    sys.exit(main())
