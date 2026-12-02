#!/usr/bin/env python3
"""The iPad screen (alchemos-ipad, quickshell/IPad.qml): the ipad_screen tool in dry-run, its status reply,
the router intents (on / off / status) and the iPad as a screen-role target, in the fast path and the router.
Runs against a temp copy of intents.json and a temp data dir. Nothing executes.
Run: python tests/test_ipad_screen.py"""
import os
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
ISO = Path(tempfile.mkdtemp(prefix="orrin-ipad-test-"))
os.environ["ORRIN_DB"] = str(ISO / "orrin.db")             # never the live orrin.db
os.environ["XDG_STATE_HOME"] = str(ISO / "state")          # nor the live trace.log
from core import config as C  # noqa: E402
from core import fastpath as F  # noqa: E402
from core import router_local as R  # noqa: E402
import alchemos_actions as A  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


# ── the tool ──
A.set_dry_run(True)
check("on (dry run)", A.ipad_screen("on"), {"ok": True, "dry_run": True, "would": "turn the iPad screen on"})
check("off (dry run)", A.ipad_screen("off"), {"ok": True, "dry_run": True, "would": "turn the iPad screen off"})
check("bad action", A.ipad_screen("explode")["ok"], False)
check("registered", "ipad_screen" in A.TOOLS, True)
check("no spoken yes needed", A.confirmation_prompt("ipad_screen", {"action": "on"}), None)
check("label", A.tool_label("ipad_screen", {"action": "on"}), "IPAD → ON")

# status: a fake alchemos-ipad state, no live call
A._ipad_state = lambda: {"state": "on", "path": "link24", "label": "LINK · 2.4G", "address": "10.42.77.1", "error": ""}
st = A.ipad_screen("status")
check("status fields", (st["ok"], st["state"], st["label"], st["address"]), (True, "on", "LINK · 2.4G", "10.42.77.1"))
check("status said", F._ipad_status(st), "The iPad screen is on, over the laptop's hotspot, on 2.4 gigahertz, sir.")
check("status off", F._ipad_status({"state": "off"}), "The iPad screen is off, sir.")
check("status failed", F._ipad_status({"state": "off", "error": "iPad screen: couldn't start the hotspot"}),
      "The iPad screen is off. Last try failed: couldn't start the hotspot.")
# only the one line reaches Orrin, even from an old state file that still holds a raw, multi-line error
A._ipad_state = lambda: {"state": "off", "code": "tailnet_operator", "error": "iPad screen: Tailscale needs operator rights"}
st = A.ipad_screen("status")
check("status failure fields", (st["error"], st["code"]), ("iPad screen: Tailscale needs operator rights", "tailnet_operator"))
check("status failure said", F._ipad_status(st), "The iPad screen is off. Last try failed: Tailscale needs operator rights.")
A._ipad_state = lambda: {"state": "off", "error": "TAILNET: se 'sudo tailscale up --accept-dns=false --accept-routes=false "
                         "--ssh=false --exit-node= --advertise-exit-node=false'.\nTo not require root, use it once."}
st = A.ipad_screen("status")
check("raw error cut to one short line", ("\n" not in st["error"], len(st["error"]) <= 60), (True, True))
check("status said via the router", R.RESULT_SAY["ipad_status"]({"state": "on", "via": "the home network"}),
      "The iPad screen is on, over the home network, sir.")

# ── the iPad as a screen-role target ──
check("role target", A.norm_role_screen("the ipad"), "ipad")
check("role target, screen", A.norm_role_screen("my ipad screen"), "ipad")
check("role dry run", A.set_screen_role("the iPad", "clock")["ok"], True)
s = F.match("put the clock on the ipad")
check("fast path: clock on the ipad", (s[0]["tool"], s[0]["args"]) if s else None,
      ("set_screen_role", {"screen": "ipad", "role": "clock"}))
s = F.match("set the ipad screen to stats")
check("fast path: ipad screen to stats", (s[0]["tool"], s[0]["args"]) if s else None,
      ("set_screen_role", {"screen": "ipad", "role": "stats"}))
check("fast path leaves on/off to the router", F.match("turn off the ipad screen"), None)

# ── the router ──
tmp = Path(tempfile.mkdtemp())
shutil.copy(R.INTENTS_FILE, tmp / "intents.json")
R.INTENTS_FILE = tmp / "intents.json"
C.DATA_DIR = tmp / "data"
r = R.LocalRouter(C.Config(), record=False, log=lambda *a: None, settle=True)


def local(text):
    d = r.decide(text, 0.70)
    return (d.intent, d.steps[0]["tool"], d.steps[0]["args"]) if d.path == "local" else d.path


for text, want in [
    ("use my ipad as another screen", ("ipad.on", "ipad_screen", {"action": "on"})),
    ("switch on the ipad display", ("ipad.on", "ipad_screen", {"action": "on"})),
    ("turn the ipad screen off", ("ipad.off", "ipad_screen", {"action": "off"})),
    ("stop the ipad display", ("ipad.off", "ipad_screen", {"action": "off"})),
    ("is the ipad screen connected", ("ipad.status", "ipad_screen", {"action": "status"})),
]:
    check(f"router: {text}", local(text), want)
# off-words never turn it on; "ipad" is required
check("off is never on", (local("turn off the ipad screen") or ("",))[0] != "ipad.on", True)
check("no ipad, no iPad intent", str(local("turn off the screen")).startswith("ipad"), False)
check("intents loaded", all(k in R.load_intents()["intents"] for k in ("ipad.on", "ipad.off", "ipad.status")), True)

shutil.rmtree(ISO, ignore_errors=True)
print(f"{'FAIL' if FAILS else 'OK'}: test_ipad_screen ({len(FAILS)} failed)")
sys.exit(1 if FAILS else 0)
