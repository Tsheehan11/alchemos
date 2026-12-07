#!/usr/bin/env python3
"""Corrections (core/corrections.py + orrin.py _fix), the confidence check, the follow-up guard over music, and the
hearing store's CLI: "no, X" undoes and runs X with one reply; plain "no" undoes and asks; "no" after a question or
too late stays an ordinary request; a misheard word is learned and applied after two corrections; a sent message is
said plainly; both personas. Fake Claude, fake desktop (tests/fake_desktop.py), temp data; nothing real runs.
Run: python tests/test_corrections.py"""
import io
import os
import sys
import tempfile
import time
from contextlib import redirect_stdout
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT, os.path.dirname(os.path.abspath(__file__))]
TMP = Path(tempfile.mkdtemp())
os.environ["ORRIN_HISTORY"] = str(TMP / "history.json")
os.environ["ORRIN_DB"] = str(TMP / "orrin.db")
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
import action_history as H  # noqa: E402
import alchemos_actions as A  # noqa: E402
from core import config as C  # noqa: E402
from core import corrections as K  # noqa: E402
from core import hearing, lines  # noqa: E402
from core import persona as P  # noqa: E402
from fake_desktop import S, install  # noqa: E402

C.DATA_DIR = TMP / "data"
C.DATA_DIR.mkdir()
install(A)
FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


# ── the words ──
for text, want in [("No, Iron.", ("replace", "iron", None)), ("No.", ("no", None, None)), ("Nope", ("no", None, None)),
                   ("That's wrong.", ("no", None, None)), ("I said Iron.", ("replace", "iron", None)),
                   ("No, I said theme Argent.", ("replace", "theme argent", None)),
                   ("Not Iron, Argent.", ("replace", "argent", "iron")), ("not lead but argent", ("replace", "argent", "lead")),
                   ("Not that, the music one.", ("replace", "the music one", None)),
                   ("Wrong, workspace 3.", ("replace", "workspace 3", None)), ("No, pause.", ("replace", "pause", None)),
                   ("Actually, play some jazz.", ("actually", "play some jazz", None)),
                   ("No, thanks.", None), ("No, nothing.", None), ("No, you got it right then.", None), ("no music", None),
                   ("No pause.", None), ("Play the next song.", None), ("", None)]:
    check(f"parse {text!r}", K.parse(text), want)
check("resolve: the sound-alike word swapped", K.resolve("Switch to the iren theme.", "iron"), "switch to the iron theme")
check("resolve: a number swapped", K.resolve("set the volume to 50", "60"), "set the volume to 60")
check("resolve: the named wrong words", K.resolve("switch to the iron theme", "argent", "iron"), "switch to the argent theme")
check("resolve: a new request stays", K.resolve("next track", "pause"), "pause")
check("misheard: one swap", K.misheard("theme iren", "theme iron"), ("iren", "iron"))
check("misheard: not a different command", K.misheard("next track", "pause"), None)
check("misheard: never numbers", K.misheard("set volume to 50", "set volume to 60"), None)

# ── through Orrin.handle ──
import orrin as JV  # noqa: E402
from core.brain import Reply  # noqa: E402

JV.hud.ENABLED = False


class Cfg(C.Config):
    over = {"orrinDecisions": "claude"}

    def __getitem__(self, k):
        return self.over.get(k, C.Config.__getitem__(self, k))


class FakeBrain:
    """Claude: per request, the alchemos calls it makes (through the real, recorded tools), other servers' calls,
    and its reply."""
    plan = {}
    asked = []
    history = ""
    policies = {"google": {"read_tools": ["calendar_today"]}}

    async def ask(self, text, on_sentence=None, source="voice"):
        FakeBrain.asked.append(text)
        calls, other, reply = self.plan.get(text, ([], [], "Very well, sir."))
        for tool, args in calls:
            A.TOOLS[tool](**args)
        return Reply(text=reply, tools=[A.tool_label(t, a) for t, a in calls] + [t for _, t, _ in other],
                     tier="claude:haiku", calls=[("alchemos", t, a) for t, a in calls] + list(other))

    async def reset(self):
        pass

    async def disconnect(self):
        pass


asked = []
j = JV.Orrin(Cfg(), dry_run=False, confirm_sync=lambda p: False)
j.router = None
j.llm = None
j.brain = FakeBrain()


def starts(reply, line):
    """reply opens with one of the persona's variants of a stock line ("sir" may have been dropped)."""
    return any(reply.startswith(v) or reply.startswith(v.replace(", sir", "")) for v in lines.variants(line, "orrin"))


def ends(reply, line):
    return any(reply.endswith(v) or reply.endswith(v.replace(", sir", "")) for v in lines.variants(line, "orrin"))


def say(text, logprob=None, yes=False):
    out = j.handle(text, source="cli", confirm=lambda p: asked.append(p) or yes, logprob=logprob)
    for th in list(j.learning):
        th.join(15)
    return out


H.clear()
S["preset"] = "AURUM"
FakeBrain.plan["Lights to mosaic."] = ([("lights", {"action": "mode", "value": "theme"})], [], "Lights on theme, sir.")
S["govee"]["mode"] = "auto"
say("Lights to mosaic.")                       # "music", misheard; Claude made the best of it
check("setup: the wrong mode", S["govee"]["mode"], "theme")
check("setup: it acted", j.last_turn["acted"], True)
reply = say("No, music.")
check("no, X: did X", S["govee"]["mode"], "music")
check("no, X: one reply, apology first",
      reply.startswith(tuple(v.replace(", sir", "").rstrip(".") for v in lines.variants("My mistake, sir.", "orrin"))), True)
check("no, X: X's own reply in it", "music" in reply.lower(), True)
check("no, X: 'sir' at most once", reply.count("sir"), min(1, reply.count("sir")))
check("no, X: the wrong mode was undone first", [e["tool"] for e in H.entries() if e["done"]], ["lights"])
check("no, X: not sent to Claude", FakeBrain.asked[-1], "Lights to mosaic.")
pair = next((r for r in hearing.review() if r["heard"] == "mosaic"), None)
check("mishearing noted once", (pair or {}).get("confirmed"), 1)
check("… not applied yet", hearing.correct("lights to mosaic"), "lights to mosaic")
say("Lights to mosaic.")
say("No, music.")
check("… applied after the second correction", hearing.correct("lights to mosaic"), "lights to music")
out = io.StringIO()
with redirect_stdout(out):
    rc = hearing.cli(["list"])
check("orrin hearing list", (rc, '"mosaic" → "music"' in out.getvalue(), "active" in out.getvalue()), (0, True, True))
with redirect_stdout(io.StringIO()):
    check("orrin hearing forget", hearing.cli(["forget", str(pair["id"])]), 0)
check("… forgotten", hearing.correct("lights to mosaic"), "lights to mosaic")

# plain "no": undo + what did you mean
S["track"] = 5
reply = say("Next track.")
check("setup: skipped", S["track"], 6)
reply = say("No.")
check("plain no: undone", S["track"], 5)
check("plain no: asks what he meant", reply, "Undone. What did you mean, sir?")
check("plain no: the next words are an answer", j.last_turn["question"], True)
n = len(FakeBrain.asked)
say("No.")
check("no after a question: an ordinary request", (len(FakeBrain.asked), FakeBrain.asked[-1]), (n + 1, "No."))

# after Claude asked something, "no, X" is an answer too
FakeBrain.plan["Theme aurum and anything else?"] = ([("set_theme", {"preset": "AURUM"})], [], "Done, sir. Anything else?")
say("Theme aurum and anything else?")
say("No, Iron.")
check("no, X after a question: Claude's", (FakeBrain.asked[-1], S["preset"]), ("No, Iron.", "AURUM"))

# not a correction: too late, or an answer that isn't one
say("Next track.")
j.last_turn["ts"] -= JV.CORRECTION_S + 1
say("No, Iron.")
check("too late: an ordinary request", FakeBrain.asked[-1], "No, Iron.")
say("Next track.")
say("No, thanks.")
check("no thanks: an ordinary request", FakeBrain.asked[-1], "No, thanks.")
FakeBrain.plan["What's on today?"] = ([], [], "Nothing today, sir.")
say("What's on today?")
say("No, Iron.")
check("after a read: nothing to correct", FakeBrain.asked[-1], "No, Iron.")

# a fresh request after "no": the whole new command
say("Next track.")
t = S["track"]
reply = say("No, pause the music.")
check("no, <a command>: skip undone, then paused", (S["track"], ends(reply, "Paused.")), (t - 1, True))

# can't be undone: said plainly
FakeBrain.plan["Clear the snow."] = ([("clear_snow", {})], [], "Cleared, sir.")
say("Clear the snow.")
check("irreversible: plain no", say("No."), "I can't undo that, sir.")
FakeBrain.plan["Email the group I'm late."] = ([], [("google", "email_send", {"to": "group"})], "Sent, sir.")
say("Email the group I'm late.")
check("a send is recorded as sent", H.last()["why_not"], "sent")
reply = say("No, pause the music.")
check("no, X after a send: said, then X", (starts(reply, "That's already sent, sir. I can't take it back."), ends(reply, "Paused.")),
      (True, True))
FakeBrain.plan["Move the lab to Friday."] = ([], [("google", "calendar_update_event", {"ref": "x"})], "Moved, sir.")
say("Move the lab to Friday.")
check("a calendar write can be undone", H.last()["undo"], {"tool": "_u_calendar", "args": {}})
FakeBrain.plan["What's on the calendar today?"] = ([], [("google", "calendar_today", {})], "Nothing, sir.")
n = len(H.entries())
say("What's on the calendar today?")
check("a calendar read isn't an action", len(H.entries()), n)

# "undo that" on its own: the fast path (a calendar change asks first; no keeps it)
check("calendar undo asks", (say("Undo that."), asked[-1]), ("Very well, sir.", "Undo that calendar change, sir?"))
H.clear()
A.set_theme("lead")
check("undo that", (say("Undo that."), S["preset"]), ("Undone, sir.", "AURUM"))
check("nothing left", say("Undo that."), "There's nothing to undo, sir.")

# SELENE: the same flow, her words
P_active = P.active
P.active = P.current = lambda cfg=None: "selene"
say("Lights to mosaic.")
reply = say("No, music.")
check("selene: did X", S["govee"]["mode"], "music")
check("selene: no titles", "sir" in reply.lower(), False)
check("selene: her apology", reply.startswith(tuple(v.rstrip(".") for v in lines.variants("My mistake, sir.", "selene"))), True)
P.active = P.current = P_active

# ── the confidence check: irreversible + unsure words → "Did you mean …?" first ──
asked.clear()
FakeBrain.plan["Open discord."] = ([], [], "Opening it, sir.")
n = len(FakeBrain.asked)
say("Open discord.", logprob=-0.9)
check("unsure + irreversible: asks", len(asked) == 1 and asked[0].startswith("Did you mean"), True)
check("… no → Claude has the words", FakeBrain.asked[n:], ["Open discord."])
asked.clear()
say("Open discord.", logprob=-0.2)
check("sure: no question", asked, [])
S["track"] = 5
say("Next track.", logprob=-0.9)
check("unsure but reversible: runs, no question", (asked, S["track"]), ([], 6))
check("unsure + irreversible fast path: asks", say("Clear the snow.", logprob=-0.9) is not None and len(asked), 1)
asked.clear()
FakeBrain.plan["Melt it all away."] = ([("clear_snow", {})], [], "Done, sir.")
say("Melt it all away.", logprob=-0.9)
check("Claude's own choice: unchanged", asked, [])

# ── the follow-up window over music ──
check("command-shaped: a fast-path action", j.command_shaped("Next track."), True)
check("command-shaped: undo", j.command_shaped("Undo that."), True)
check("command-shaped: a correction", j.command_shaped("No, Iron."), True)
for lyric in ["I've been waiting all my life for you", "Take me home tonight", "Oh oh oh oh", "Thank you"]:
    check(f"lyrics dropped: {lyric}", j.command_shaped(lyric), False)
for tools, want in [(["media(action=next)"], True), (["spotify_play(query=x)"], True), (["SPOTIFY ▶ daft punk"], True),
                    (["media(action=pause)"], False), (["THEME → IRON"], False), (["DJ → OFF"], False), (["DJ → FOCUS"], True)]:
    check(f"started music: {tools[0]}", bool(JV.STARTED_MUSIC.search(" ".join(tools))), want)
check("follow-up over music defaults on", C.Config.__getitem__(Cfg(), "orrinFollowupMusic"), True)
real_run = JV.subprocess.run
JV.subprocess.run = lambda *a, **k: type("R", (), {"stdout": "Paused\nPlaying\n"})()
check("music playing: any player", JV.music_playing(), True)
JV.subprocess.run = lambda *a, **k: type("R", (), {"stdout": "Paused\n"})()
check("music paused", JV.music_playing(), False)
JV.subprocess.run = real_run

print(f"FAILED {len(FAILS)}" if FAILS else "all passed")
sys.exit(1 if FAILS else 0)
