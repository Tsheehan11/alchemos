#!/usr/bin/env python3
"""Mishearing fixes (core/hearing.correct): the seeded ones fix what came back in real use and leave ordinary
sentences alone; the learned store takes a (heard, meant) pair from a correction, applies it only after
CONFIRMS confirmations and only between the same neighbouring words; review / forget / reset.
Runs against a temp data dir. Run: python tests/test_hearing.py"""
import contextlib
import io
import json
import os
import sys
import tempfile
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
TMP = Path(tempfile.mkdtemp(prefix="orrin-hearing-test-"))
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
os.environ["ORRIN_DB"] = str(TMP / "orrin.db")
from core import config as C  # noqa: E402
C.DATA_DIR = TMP / "data"
from core import hearing as H  # noqa: E402
from core import fastpath as F  # noqa: E402
import alchemos_actions as A  # noqa: E402
A.theme_presets = lambda: ["AURUM", "ARGENT", "IRON", "VERDIGRIS", "MERCURY", "LEAD"]   # no live HUD

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


# ── seeded: what was misheard in real use ──
for heard, want in [("Theme item.", "Theme Iron."), ("Theme, Iren.", "Theme, Iron."), ("Irin, theme.", "Iron, theme."),
                    ("i run theme", "Iron theme"), ("Dean, MARK III.", "theme MARK III."),
                    ("And, scene Mark III.", "And, theme Mark III."), ("Dean Archen.", "theme Argent."),
                    ("suspense system.", "suspend system."), ("This is FEND AlchemOS.", "Suspend AlchemOS."),
                    ("Open disk care report in workplace 4.", "Open Discord in workplace 4."),
                    ("Do I need to jack it today?", "Do I need a jacket today?"),
                    ("how much cloud usage", "how much Claude usage")]:          # an older one still works
    check(f"seed {heard!r}", H.correct(heard), want)
# … and now reach the right action
for heard, tool, args in [("Theme item.", "set_theme", {"preset": "IRON"}), ("Irin, theme.", "set_theme", {"preset": "IRON"}),
                          ("Dean Archen.", "set_theme", {"preset": "ARGENT"}), ("suspense system.", "power", {"action": "suspend"})]:
    s = F.match(H.correct(heard))
    check(f"seed acts {heard!r}", (s[0]["tool"], s[0]["args"]) if s else None, (tool, args))
# … and leave ordinary speech alone
for text in ["Irons, yeah.", "I saw the scene yesterday.", "Dean called me.", "I need to jack it up", "Suspense movies are good.",
             "An item in the list.", "The theme is nice.", "Remind me about the iron.", "Fend for yourself.",
             "What disk is this?", "Set the theme to Iron."]:
    check(f"untouched {text!r}", H.correct(text), text)

# ── pairs from a correction ──
check("pair", H.pair_of("Theme, Iren.", "No, theme Iron."), None)       # two changes ("no" added): not a swap
check("pair swap", H.pair_of("theme iren", "theme iron"), ("iren", "iron", "theme", ""))
check("pair middle", H.pair_of("open disc chord now", "open discord now"), ("disc chord", "discord", "open", "now"))
check("pair start", H.pair_of("lose the music", "pause the music"), ("lose", "pause", "", "the"))
check("pair same words", H.pair_of("Theme Iron.", "theme iron"), None)
check("pair too long", H.pair_of("a b c d e f", "x y z w e f"), None)
check("pair insertion", H.pair_of("play music", "play the music"), None)

# ── learning: inactive after one, active after two, only between the same neighbours ──
check("nothing learned", H.review(), [])
r = H.learn("set the volume to plenty", "set the volume to twenty", now=100)
check("learned once", (r["heard"], r["meant"], r["before"], r["after"], r["confirmed"]), ("plenty", "twenty", "to", "", 1))
check("one confirmation: not applied", H.correct("set the volume to plenty"), "set the volume to plenty")
r = H.learn("Set the volume to plenty.", "set the volume to twenty", now=200)
check("second confirmation", (r["id"], r["confirmed"]), (1, 2))
check("applied after two", H.correct("set the volume to plenty"), "set the volume to twenty")
check("applied with punctuation", H.correct("Set the volume to plenty."), "Set the volume to twenty.")
check("not in another context", H.correct("there is plenty of time"), "there is plenty of time")
check("not mid-sentence", H.correct("go to plenty more places"), "go to plenty more places")
check("store untracked file in the data dir", H.store_path(), C.DATA_DIR / "heard_pairs.json")
check("store json", json.loads(H.store_path().read_text())["pairs"]["1"]["meant"], "twenty")
H.learn("lose the music", "pause the music", now=300)
check("second pair inactive", H.correct("lose the music"), "lose the music")

# ── CLI ──
out = io.StringIO()
with contextlib.redirect_stdout(out):
    rc = H.cli(["review"])
check("review rc", rc, 0)
check("review shows both", ('"plenty" → "twenty"' in out.getvalue(), "active" in out.getvalue(), "1/2" in out.getvalue()), (True, True, True))
out = io.StringIO()
with contextlib.redirect_stdout(out):
    H.cli(["review", "--json"])
check("review json", [r["id"] for r in json.loads(out.getvalue())], [1, 2])
with contextlib.redirect_stdout(io.StringIO()):
    check("forget", H.cli(["forget", "1"]), 0)
    check("forget unknown", H.cli(["forget", "99"]), 1)
check("forgotten isn't applied", H.correct("set the volume to plenty"), "set the volume to plenty")
with contextlib.redirect_stdout(io.StringIO()):
    check("reset", H.cli(["reset", "--yes"]), 0)
check("reset empties", H.review(), [])
with contextlib.redirect_stdout(io.StringIO()):
    check("usage", H.cli(["nonsense"]), 2)

# ── size cap: the stalest unconfirmed pair makes room ──
H.MAX_PAIRS = 3
for i, w in enumerate(["alpha", "bravo", "charlie", "delta"]):
    H.learn(f"say {w}x", f"say {w}", now=1000 + i)
check("capped", sorted(r["heard"] for r in H.review()), ["bravox", "charliex", "deltax"])

if FAILS:
    print(f"FAILS: {len(FAILS)}")
    sys.exit(1)
print("ok: hearing")
