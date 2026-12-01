#!/usr/bin/env python3
"""A display profile's own theme (set_profile_theme → quickshell/Profiles.qml `profiles theme`): the profile and
preset words, the action in dry-run, the router intent against plain set_theme / lights / screen roles, the
spoken reply and its per-skin lines. Runs against a temp copy of intents.json and a temp data dir. Nothing executes.
Run: python tests/test_profile_theme.py"""
import os
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
ISO = Path(tempfile.mkdtemp(prefix="orrin-profile-theme-test-"))
os.environ["ORRIN_DB"] = str(ISO / "orrin.db")             # never the live orrin.db
os.environ["XDG_STATE_HOME"] = str(ISO / "state")          # nor the live trace.log
from core import config as C  # noqa: E402
from core import fastpath as F  # noqa: E402
from core import lines as L  # noqa: E402
from core import router_local as R  # noqa: E402
import alchemos_actions as A  # noqa: E402

PRESETS = ["AURUM", "ARGENT", "IRON", "VERDIGRIS", "MERCURY", "LEAD", "DEEP SEA"]
A.theme_presets = lambda: PRESETS              # the HUD's presets (ALCHEMOS + one custom), no live qs call
A.DRY_RUN = True
FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


# ── words ──
check("profile desk", A.norm_profile("the desk"), "desk")
check("profile home desk", A.norm_profile("my home desk"), "desk")
check("profile docked", A.norm_profile("docked"), "desk")
check("profile laptop", A.norm_profile("on the laptop"), "laptop")
check("profile undocked", A.norm_profile("undocked"), "laptop")
check("profile tv", A.norm_profile("the TV"), "tv")
check("profile projector", A.norm_profile("projector"), "tv")
check("profile empty = active", A.norm_profile(""), "current")
check("profile 'this setup'", A.norm_profile("this setup"), "current")
check("profile unknown", A.norm_profile("the fridge"), None)
check("preset", A.norm_profile_theme("argent", PRESETS), "ARGENT")
check("preset + 'theme'", A.norm_profile_theme("the aurum theme", PRESETS), "AURUM")
check("preset alias (legacy name)", A.norm_profile_theme("arctic", PRESETS), "ARGENT")
check("preset custom, two words", A.norm_profile_theme("deep sea", PRESETS), "DEEP SEA")
check("follow", A.norm_profile_theme("follow", PRESETS), "follow")
check("follow the theme", A.norm_profile_theme("follow the global theme", PRESETS), "follow")
check("not a preset", A.norm_profile_theme("plaid", PRESETS), None)

# ── action (dry run: the qs ipc call it would make) ──
check("dry laptop", A.set_profile_theme("argent", "the laptop").get("would"), "profiles theme set ARGENT laptop")
check("dry follow desk", A.set_profile_theme("follow", "desk").get("would"), "profiles theme set follow desk")
check("dry tv alias", A.set_profile_theme("solar", "TV").get("would"), "profiles theme set AURUM tv")
check("dry custom", A.set_profile_theme("deep sea", "").get("would"), "profiles theme set DEEP SEA current")
check("dry spoken profile", A.set_profile_theme("iron", "tv").get("profile"), "TV")
check("bad preset", A.set_profile_theme("plaid", "desk")["ok"], False)
check("bad profile", A.set_profile_theme("iron", "the fridge")["ok"], False)
check("in TOOLS", "set_profile_theme" in A.TOOLS, True)
check("label", A.tool_label("set_profile_theme", {"preset": "argent", "profile": "the laptop"}), "DISPLAY THEME → LAPTOP ⇢ ARGENT")
check("label follow", A.tool_label("set_profile_theme", {"preset": "follow", "profile": "tv"}), "DISPLAY THEME → TV ⇢ FOLLOW")

# ── the fast path leaves these to the router (its theme rule would take a profile's preset as the global one) ──
for t in ["use argent on the laptop", "the desk should follow the theme", "set the laptop theme to lead",
          "make the tv aurum", "keep iron on the desk"]:
    s = F.match(t)
    check(f"fast path: not set_theme ({t})", bool(s) and s[0].get("tool") == "set_theme", False)

# ── router ──
tmp = Path(tempfile.mkdtemp())
shutil.copy(R.INTENTS_FILE, tmp / "intents.json")
R.INTENTS_FILE = tmp / "intents.json"
C.DATA_DIR = tmp / "data"
r = R.LocalRouter(C.Config(), record=False, log=lambda *a: None)
check("slots", R.fill_slots({"preset": "profile_theme", "profile": "display_profile?"}, "use argent on the laptop"),
      ({"preset": "ARGENT", "profile": "laptop"}, []))
check("slots follow", R.fill_slots({"preset": "profile_theme", "profile": "display_profile?"}, "the desk should follow the theme"),
      ({"preset": "follow", "profile": "desk"}, []))


def routed(text):
    d = r.decide(text, 0.70)
    return (d.path, d.intent if d.path == "local" else None, d.steps[0]["args"] if d.path == "local" and d.steps else None)


check("router: use argent on the laptop", routed("use argent on the laptop"),
      ("local", "profile.theme", {"preset": "ARGENT", "profile": "laptop"}))
check("router: the desk should follow the theme", routed("the desk should follow the theme"),
      ("local", "profile.theme", {"preset": "follow", "profile": "desk"}))
check("router: novel phrasing", routed("i want the desk in aurum")[1:],
      ("profile.theme", {"preset": "AURUM", "profile": "desk"}))
check("router: novel follow", routed("let the tv go back to following the theme")[1:],
      ("profile.theme", {"preset": "follow", "profile": "tv"}))
check("router: the global theme stays set_theme", routed("switch to the argent theme")[1], "set_theme")
check("router: the strip stays lights", routed("make the strip match the theme")[1], "lights.mode")
check("router: screen roles stay roles", routed("put music on the tv")[1], "screen.role")
check("router: set_theme never takes a profile's request", routed("put mark three on the tv")[1] in (None, "profile.theme"), True)

# ── reply + lines ──
say = R.RESULT_SAY["profile_theme"]
check("say keeps", say({"ok": True, "profile": "laptop", "theme": "ARGENT"}), "The laptop keeps Argent, sir.")
check("say roman numerals", say({"ok": True, "profile": "TV", "theme": "MARK III"}), "The TV keeps Mark III, sir.")
check("say follow", say({"ok": True, "profile": "desk", "theme": "follow"}), "The desk follows the theme, sir.")
g, v = L.match("The laptop keeps Argent, sir.")
check("lines: keeps group", (g and g["id"], v), ("profile_theme", {"profile": "laptop", "theme": "Argent"}))
check("lines: follow group", (L.match("The TV follows the theme, sir.")[0] or {}).get("id"), "profile_follow")
check("lines: not a profile", L.match("The fridge keeps Argent, sir."), (None, None))
alch = L.pick("The desk keeps Aurum, sir.", "orrin", "alchemos")
check("lines: ALCHEMOS orrin is bound", "bound" in alch.lower() or "holds" in alch.lower(), True)
check("lines: ALCHEMOS keeps the facts", "Aurum" in alch and "desk" in alch, True)
leg = L.pick("The desk keeps Aurum, sir.", "selene", "legacy")
check("lines: LEGACY selene plain, no title", "sir" not in leg and "bound" not in leg.lower(), True)
check("lines: selene follow", "sir" in L.pick("The TV follows the theme, sir.", "selene", "alchemos"), False)

shutil.rmtree(tmp, ignore_errors=True)
shutil.rmtree(ISO, ignore_errors=True)
if FAILS:
    print(f"\n{len(FAILS)} failed")
    sys.exit(1)
print("all passed")
