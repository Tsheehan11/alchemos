#!/usr/bin/env python3
"""trace.log's date line and tools/trace_latency.py: an exchange written through core/trace.py in a temp state dir
gets a "# YYYY-MM-DD" line first, and the report reads its stages back (stt, route, reply → sound, time to first
sound, where it played). Lines from before the date lines are dated by the clock going back a day.
Run: python tests/test_trace_latency.py"""
import io
import os
import sys
import tempfile
import time
from contextlib import redirect_stdout
from datetime import date, timedelta
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TMP = Path(tempfile.mkdtemp(prefix="orrin-trace-test-"))
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
os.environ["ORRIN_DB"] = str(TMP / "none.db")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT, os.path.join(ROOT, "tools")]
from core import trace  # noqa: E402
import trace_latency as TL  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")
    else:
        print(f"ok  {name}")


check("the trace is in the temp state dir", str(trace.TRACE_FILE).startswith(str(TMP)), True)
trace.begin()
trace.t("wake", score=0.9)
trace.t("listen", kind="command", wait=4)
trace.mark("speech_end")
trace.t("vad.end", reason="silence", len=1.2)
trace.t("stt", model="base.en", text="next track", ms=300)
trace.t("route", to="fast", steps="media")
trace.t("reply", tier="fast", ms=2, tools=1, text="Next track.")
time.sleep(0.05)
trace.t("tts.audio", sink="default", since_speech_end=trace.since("speech_end"), out="headphones")
trace.end()
text = trace.TRACE_FILE.read_text().splitlines()
check("first line is today's date", text[0], f"# {date.today().isoformat()}")
check("one date line per day, not per line", sum(1 for x in text if x.startswith("# ")), 1)

lines = TL.date_segments(TL.read([trace.TRACE_FILE]), date.today().year)
ts = TL.turns(lines)
check("one turn", len(ts), 1)
t = ts[0]
check("dated today", t["date"], date.today())
check("route group", TL.group(t), "fast")
check("stt ms", t["stt"], 300)
check("played on the headphones", TL.device(t), "headphones")
check("reply → sound measured", 30 <= t["sound_at"] - t["reply_at"] < 1000, True)
check("time to first sound measured", t["ttfs"] >= 30, True)
with redirect_stdout(io.StringIO()) as out:
    TL.table(ts, [(None, None, "all")])
check("report has the ttfs row", "ttfs (speech end → sound)" in out.getvalue(), True)

# old lines without date lines: the clock going back means the next day
old = TMP / "old.log"
old.write_text("# 2026-11-29\n"
               "23:59:58.000  #1   +0      listen      kind=command wait=4\n"
               "23:59:59.000  #1   +900    stt         text=\"a\" ms=200\n"
               "23:59:59.100  #1   +1000   route       to=claude\n"
               "00:00:03.000  #2   +0      listen      kind=command wait=4\n"
               "00:00:04.000  #2   +900    stt         text=\"b\" ms=210\n"
               "00:00:04.100  #2   +1000   route       to=fast\n")
ts = TL.turns(TL.date_segments(TL.read([old]), 2026))
check("midnight rollover dates the next day", [x["date"] for x in ts], [date(2026, 11, 29), date(2026, 11, 29) + timedelta(days=1)])

import shutil  # noqa: E402
shutil.rmtree(TMP, ignore_errors=True)
print(f"\n{'FAILED: ' + ', '.join(FAILS) if FAILS else 'all passed'}")
sys.exit(1 if FAILS else 0)
