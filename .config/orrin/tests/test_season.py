#!/usr/bin/env python3
"""Seasons (the HUD's Season.qml): Orrin's clear_snow tool runs `qs ipc call season clear` (dry run here: nothing
is cleared), its fast-path phrases ("clear the snow", "melt the snowmen", "get rid of the snowballs"), the router
intent and its reply, the MCP tool, and the HUD side it relies on (the IPC, the Settings button, the control center
tile). The weather's snow stays the weather. Run: python tests/test_season.py"""
import json
import os
import sys
import tempfile
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
TMP = Path(tempfile.mkdtemp(prefix="orrin-season-test-"))
os.environ["XDG_RUNTIME_DIR"] = str(TMP / "run")
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
os.environ["ORRIN_DB"] = str(TMP / "test.db")
os.environ["ALCHEMOS_DRY_RUN"] = "1"

import alchemos_actions as A  # noqa: E402
from core import fastpath  # noqa: E402
from core import router_local as R  # noqa: E402

FAILS = []


def check(name, got, want):
    ok = got == want
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f"\n     got  {got!r}\n     want {want!r}"))
    if not ok:
        FAILS.append(name)


# ── the tool ──
A.set_dry_run(True)
r = A.clear_snow()
check("clear_snow: dry run says what it would do", (r.get("ok"), r.get("dry_run"), r.get("would")),
      (True, True, "clear the snowballs and snowmen"))
check("clear_snow: the season clear IPC", A._qs("season", "clear"), ["qs", "ipc", "call", "season", "clear"])
check("clear_snow: registered", A.TOOLS.get("clear_snow") is A.clear_snow, True)
check("clear_snow: no spoken yes needed", A.confirmation_prompt("clear_snow", {}), None)
check("clear_snow: HUD label", A.tool_label("clear_snow", {}), "SEASON → CLEAR SNOW")
tools_src = (Path(ROOT) / "mcp/alchemos_tools.py").read_text()
check("clear_snow: an MCP tool", "def clear_snow() -> str:" in tools_src and "A.clear_snow()" in tools_src, True)


# ── fast path ──
def fp(u):
    r = fastpath.match(u, None)
    return [(s["tool"], s["args"]) for s in r] if r else None


for u in ("clear the snow", "Clear the snow.", "melt the snowmen", "Melt the snowmen, please.", "get rid of the snowballs",
          "get rid of all the snowballs", "remove the snowballs and snowmen", "melt the snowballs away",
          "clear away the snowmen", "knock down the snowman", "clear the snow off my screens", "let the snowmen melt",
          "get rid of those snow balls", "wipe the snowmen off the screen", "melt all the snow"):
    check(f"fast path {u!r}", fp(u), [("clear_snow", {})])
for u in ("is it going to snow tomorrow", "will it snow", "is it snowing outside", "what's the weather"):
    got = fp(u)
    check(f"not a clear: {u!r}", bool(got) and got[0][0] == "clear_snow", False)
check("lights untouched", fp("turn the lights off"), [("lights", {"action": "off"})])

# ── router intent ──
INT = json.loads((Path(ROOT) / "intents.json").read_text())["intents"]
it = INT.get("season.clear") or {}
check("intent season.clear → clear_snow", (it.get("tool"), it.get("args")), ("clear_snow", {}))
check("intent examples", len(it.get("examples", [])) >= 8 and all("snow" in e for e in it["examples"]), True)
check("intent described", "season.clear" in R.DESCRIBE, True)

# ── the HUD side it relies on ──
QS = Path.home() / ".config/quickshell"
season = (QS / "Season.qml").read_text()
check("HUD: season clear IPC", "function clear(): string { root.clearSnow();" in season, True)
check("HUD: Settings → CLEAR SNOW", 'ConfirmButton { label: "CLEAR SNOW"; onConfirmed: Season.clearSnow() }' in (QS / "Settings.qml").read_text(), True)
check("HUD: control center season tile clears", "act: () => Season.clearSnow()" in (QS / "ControlCenter.qml").read_text(), True)

print("FAILED: " + ", ".join(FAILS) if FAILS else "all season checks passed")
sys.exit(1 if FAILS else 0)
