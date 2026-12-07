#!/usr/bin/env python3
"""Undo (mcp/action_history.py + the undo section of mcp/alchemos_actions.py): the history store (cap, age, two
processes writing it, an undo never recorded as an action), each reversible tool's inverse against a fake command
runner, an irreversible action and a sent message said plainly, the downloads sort and calendar undos (only when they
were the last action, each with its own question), dry run, both personas' lines and the fast-path phrases.
Nothing real runs: every command goes to a fake. Run: python tests/test_undo.py"""
import json
import os
import subprocess
import sys
import tempfile
import time
import types
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT, os.path.dirname(os.path.abspath(__file__))]
TMP = Path(tempfile.mkdtemp())
os.environ["ORRIN_HISTORY"] = str(TMP / "history.json")
os.environ["ORRIN_DB"] = str(TMP / "orrin.db")
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
import action_history as H  # noqa: E402
import alchemos_actions as A  # noqa: E402
from core import fastpath, lines, persona  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


from fake_desktop import RAN, S, install  # noqa: E402

install(A)


def undo():
    return A.undo_last()


# ── the store ──
H.clear()
for i in range(13):
    H.push("switch_workspace", {"n": i}, "WS", {"tool": "switch_workspace", "args": {"n": 1}})
check("cap: last 10 kept", [e["args"]["n"] for e in H.entries()], list(range(3, 13)))
check("last = newest", H.last()["args"]["n"], 12)
H.mark_done(H.last()["id"])
check("last skips undone", H.last()["args"]["n"], 11)
check("since filters by time", H.last(since=time.time() + 5), None)
H.clear()
check("clear", H.entries(), [])
code = ("import sys; sys.path.insert(0, 'mcp'); import action_history as H; "
        "H.push('set_theme', {'preset': 'LEAD'}, 'THEME', {'tool': 'set_theme', 'args': {'preset': 'IRON'}})")
subprocess.run([sys.executable, "-c", code], cwd=ROOT, check=True, env=dict(os.environ))
check("another process's entry is seen", H.last()["args"], {"preset": "LEAD"})
H.clear()
check("nothing to undo", (undo()["undone"], undo()["say"]), (False, "There's nothing to undo, sir."))

# ── theme ──
r = A.set_theme("argent")
check("theme ran", (r["ok"], S["preset"]), (True, "ARGENT"))
e = H.last()
check("theme recorded with its inverse", (e["tool"], e["undo"]), ("set_theme", {"tool": "set_theme", "args": {"preset": "IRON"}}))
check("theme label", e["label"].startswith("THEME"), True)
n = len(H.entries())
r = undo()
check("theme undone", (r["undone"], S["preset"], r["say"]), (True, "IRON", "Undone, sir."))
check("an undo is never an action to undo", len(H.entries()), n)
check("undone twice: nothing left", undo()["undone"], False)

# ── volume (music), skip, workspace, lights, screen role, widget ──
A.media("volume_up")
check("volume up ran", S["vol"], 0.5)
undo()
check("volume back", S["vol"], 0.40)
A.media("mute")
undo()
check("mute undone", S["muted"], False)
A.media("next")
check("skip ran", S["track"], 6)
check("skip's inverse is previous", H.last()["undo"], {"tool": "media", "args": {"action": "previous"}})
undo()
check("skip undone", S["track"], 5)
A.switch_workspace(7)
undo()
check("workspace back", S["ws"], 4)
A.lights("brightness", 20)
check("lights changed", S["govee"]["level"], 0.2)
undo()
check("lights back", (S["govee"]["mode"], S["govee"]["level"]), ("auto", 0.51))
A.set_screen_role("laptop screen", "clock")
check("role set", S["roles"]["eDP-1"], "clock")
undo()
check("role back", S["roles"], {"eDP-1": "auto", "DP-7": "auto"})
A._ipc_widgets("move", "clock7", "main", "0.8", "0.1")          # a move the HUD would make
S["widget"].update(x=0.2, y=0.3, shown_on="DP-7")
A.widget_move("clock", "main", "top-right")
check("widget moved", S["widget"]["shown_on"], "DP-8")
undo()
check("widget back where it was", (S["widget"]["shown_on"], S["widget"]["x"], S["widget"]["y"]), ("DP-7", 0.2, 0.3))

# ── inverses that need a live device: built from the state before ──
inv = A._inverse
check("eq bass back", inv("eq", {"action": "bass", "value": "+2"}, {}, {"ok": True, "bass": 8, "was": 6}),
      {"tool": "eq", "args": {"action": "bass", "value": "6"}})
check("eq off back on", inv("eq", {"action": "off"}, {"enabled": True, "bass": 6}, {"ok": True}),
      {"tool": "eq", "args": {"action": "on"}})
check("eq toggle back", inv("eq", {"action": "toggle"}, {}, {"ok": True}), {"tool": "eq", "args": {"action": "toggle"}})
check("orrin voice back", inv("orrin_volume", {"action": "up"}, {}, {"ok": True, "percent": 60, "was": 45}),
      {"tool": "orrin_volume", "args": {"action": "set", "percent": 45}})
check("spotify volume back", inv("spotify_player", {"action": "volume", "value": 80}, {"volume": 35}, {"ok": True}),
      {"tool": "spotify_player", "args": {"action": "volume", "value": 35}})
check("spotify skip back", inv("spotify_player", {"action": "next"}, {}, {"ok": True}),
      {"tool": "spotify_player", "args": {"action": "previous"}})
check("spotify shuffle back", inv("spotify_player", {"action": "shuffle_on"}, {"shuffle": False}, {"ok": True}),
      {"tool": "spotify_player", "args": {"action": "shuffle_off"}})
check("like back", inv("spotify_like", {}, {}, {"ok": True, "removed": False}), {"tool": "spotify_like", "args": {"remove": True}})
check("timer cancelled", inv("set_timer", {"minutes": 5}, {}, {"ok": True, "id": "12"}),
      {"tool": "_u_reminder", "args": {"id": 12}})
check("timer widget removed", inv("set_timer", {"minutes": 5}, {}, {"ok": True, "id": "timer3"}),
      {"tool": "_u_widget_remove", "args": {"id": "timer3"}})
check("audio device back", inv("set_audio_output", {"device": "x"}, {"name": "sink.a"}, {"ok": True}),
      {"tool": "_u_audio", "args": {"direction": "out", "name": "sink.a"}})
check("dj off", inv("dj_start", {"mood": "focus"}, {}, {"ok": True}), {"tool": "dj_stop", "args": {}})
check("unknown state: no inverse", inv("set_theme", {"preset": "x"}, None, {"ok": True}), None)
check("failed call: nothing recorded", (A.TOOLS["set_theme"]("no such theme").get("ok"), H.last()), (False, None))

# ── irreversible: said plainly, nothing changes ──
A.clear_snow()
e = H.last()
check("irreversible recorded without an inverse", (e["undo"], e["why_not"]), (None, "cleared"))
r = undo()
check("can't undo", (r["undone"], r["say"]), (False, "I can't undo that, sir."))
check("it stays the last action", H.last()["tool"], "clear_snow")
A.record("email_send", {"to": "someone"}, why_not="sent")
r = undo()
check("a sent message", (r["undone"], r["say"]), (False, "That's already sent, sir. I can't take it back."))
check("irreversible, no question of its own", (A.irreversible("clear_snow", {}), A.irreversible("set_theme", {}),
                                               A.irreversible("power", {"action": "shutdown"})), (True, False, False))
H.clear()
e = H.push("set_theme", {"preset": "LEAD"}, "THEME", {"tool": "set_theme", "args": {"preset": "IRON"}})
d = H._read(H.path())
d["entries"][-1]["ts"] -= H.MAX_AGE_S + 1
H.path().write_text(json.dumps(d))
check("too old", undo()["say"], "That was too long ago to undo, sir.")

# ── downloads: the general undo calls the sorter's own undo only when a sort was the last action ──
H.clear()
check("no sort: no downloads question", A.confirmation_prompt("undo_last", {}), None)
r = A.downloads("tidy")
check("tidy recorded", (r["moved"], H.last()["undo"]), (2, {"tool": "_u_downloads", "args": {}}))
check("undo asks first", A.confirmation_prompt("undo_last", {}), "Undo the last downloads sort, sir?")
RAN.clear()
r = undo()
check("undo the sort", (r["undone"], [c[:2] for c in RAN]), (True, [["alchemos-sort", "undo"]]))
A.downloads("tidy")
A.set_theme("lead")
RAN.clear()
undo()
check("sort not last: the theme is undone, not the sort", (S["preset"], any(c[0] == "alchemos-sort" for c in RAN)), ("IRON", False))
check("downloads undo by name stays its own", fastpath.match("undo the downloads sort"), None)

# ── calendar: Claude's write on the google server, put back by its own undo ──
cal = types.ModuleType("google_api")


class Writer:
    calls = []

    def __init__(self, source):
        self.source = source

    def undo(self):
        Writer.calls.append(self.source)
        return True, "removed Lab"


cal.CalendarWriter = Writer
sys.modules["google_api"] = cal
H.clear()
A.record("calendar_create_event", {"title": "Lab"}, undo={"tool": "_u_calendar", "args": {}})
check("calendar undo asks", A.confirmation_prompt("undo_last", {}), "Undo that calendar change, sir?")
r = undo()
check("calendar undone through its own undo", (r["undone"], Writer.calls), (True, ["undo"]))

# ── dry run: nothing recorded, nothing undone ──
H.clear()
A.set_dry_run(True)
A.set_theme("argent")
check("dry run records nothing", H.entries(), [])
H.push("set_theme", {"preset": "LEAD"}, "THEME", {"tool": "set_theme", "args": {"preset": "IRON"}})
check("dry run undo only says", (undo().get("dry_run"), H.last() is not None), (True, True))
A.set_dry_run(False)

# ── the MCP server and the fast path ──
check("undo_last is a tool", "undo_last" in A.TOOLS and A.TOOLS["undo_last"] is A.undo_last, True)
check("server exposes it", "def undo_last()" in (Path(ROOT) / "mcp" / "alchemos_tools.py").read_text(), True)
for t in ["Undo that.", "Never mind, put it back.", "Change it back.", "Put it back the way it was.", "Revert that.",
          "Oops, undo that please.", "Take that back."]:
    m = fastpath.match(t)
    check(f"fast path undo: {t}", [s["tool"] for s in m] if m else None, ["undo_last"])
for t in ["go back", "put it back on workspace 2", "undo the downloads sort"]:
    m = fastpath.match(t)
    check(f"not the general undo: {t}", bool(m) and m[0]["tool"] == "undo_last", False)

# ── lines: both personas ──
for line in ["Undone, sir.", "I can't undo that, sir.", "That's already sent, sir. I can't take it back.",
             "There's nothing to undo, sir.", "That was too long ago to undo, sir.", "My mistake, sir.",
             "Undone. What did you mean, sir?", "What did you mean, sir?", "I couldn't put that back, sir."]:
    check(f"stock line: {line}", lines.group_id(line) is not None, True)
    check(f"selene says it without titles: {line}",
          all("sir" not in v for v in lines.variants(line, "selene")), True)
    check(f"orrin has variants: {line}", len(lines.variants(line, "orrin")) >= 2, True)
check("persona style picks a variant", persona.style("Undone, sir.", "selene") in lines.variants("Undone, sir.", "selene"), True)

print(f"FAILED {len(FAILS)}" if FAILS else "all passed")
sys.exit(1 if FAILS else 0)
