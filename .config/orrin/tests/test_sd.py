#!/usr/bin/env python3
"""The camera's SD card (sd_photos → the HUD's `qs ipc call sd …`, faked): sending asks first with the count, the reasons
it can't are said plainly, the intents and labels. Nothing is sent. Run: python tests/test_sd.py"""
import json
import os
import sys
import tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
_tmp = tempfile.mkdtemp()
os.environ.setdefault("ORRIN_DB", os.path.join(_tmp, "orrin.db"))
os.environ["ORRIN_HISTORY"] = os.path.join(_tmp, "history.json")
import alchemos_actions as A  # noqa: E402
from core import router_local as R  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


calls, answers = [], {}


def fake(cmd, timeout=6):
    calls.append(cmd)
    if cmd[:4] == ["qs", "ipc", "call", "sd"]:
        a = answers.get(cmd[4])
        return (0, json.dumps(a), "") if a is not None else (1, "", "not running")
    return 0, "", ""


A._run = fake
A.set_dry_run(False)
ask = lambda action: A.confirmation_prompt("sd_photos", {"action": action})

answers["status"] = {"ok": True, "card": "/dev/x", "photos": 9, "videos": 1, "starred": 5, "unsent": 3, "not_backed_up": 0}
answers["send"] = {"ok": True, "count": 3, "phone": "Phone"}
check("send asks first, with the count", ask("send"), "Send 3 starred photos to your phone, sir?")
check("open and eject don't ask", (ask("open"), ask("eject"), ask("status")), (None, None, None))
check("asking sends nothing", [c for c in calls if "send" in c], [])
check("send", A.sd_photos("send")["say"], "Sending 3 to your phone, sir. Accept them there.")
check("the IPC call", calls[-1], ["qs", "ipc", "call", "sd", "send"])
check("status", A.sd_photos("status")["say"], "9 photos and 1 videos on the card, all on the computer, sir.")
answers["status"]["not_backed_up"] = 4
check("status, not all copied", A.sd_photos("status")["say"], "9 photos and 1 videos on the card, 4 still to copy, sir.")
answers["status"]["unsent"] = 0
answers["send"] = {"ok": False, "error": "all sent"}
check("all sent already", (ask("send"), A.sd_photos("send")["say"]), (None, "Your starred ones are all on your phone already, sir."))
answers["send"] = {"ok": False, "error": "nothing starred"}
check("nothing starred: no question", ask("send"), None)
r = A.sd_photos("send")
check("…and it says so", (r["ok"], r["say"]), (False, "Nothing is starred yet, sir. Shall I open your photos?"))
answers["eject"] = {"ok": False, "error": "still sending"}
check("no eject while sending", A.sd_photos("eject")["say"], "I'm still sending from it, sir.")
answers["eject"] = {"ok": False, "error": "still backing up"}
check("no eject while copying", A.sd_photos("eject")["say"], "I'm still copying from it, sir.")
answers.clear()
check("HUD down", (ask("send"), A.sd_photos("send")["ok"], A.sd_photos("status")["ok"]), (None, False, False))
check("only these actions", A.sd_photos("format").get("ok"), False)
check("registered", (A.TOOLS.get("sd_photos") is A.sd_photos, A.tool_label("sd_photos", {"action": "send"})), (True, "SD CARD → SEND"))
src = open(os.path.join(ROOT, "mcp", "alchemos_tools.py")).read()
check("an MCP tool", "A.sd_photos(action)" in src, True)
ints = R.load_intents()["intents"]
for i in ("sd.send", "sd.open", "sd.eject"):
    check(f"intent {i}", (ints[i]["tool"], i in R.DESCRIBE), ("sd_photos", True))

print("FAILED: " + ", ".join(FAILS) if FAILS else "all SD card checks pass")
sys.exit(1 if FAILS else 0)
