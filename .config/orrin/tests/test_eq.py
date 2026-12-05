#!/usr/bin/env python3
"""Headphone EQ (~/.local/bin/alchemos-eq + Orrin's eq tool): the AutoEq profile parses and can't clip, the
generated filter-chain is a WirePlumber smart filter aimed only at the XM4's A2DP sink, Orrin's audio code sees
through it (not listed as a device, its output never moved, Spotify playing into it counts as the headphones),
the eq tool and fast-path phrases. Fake pactl / pw-dump data and a temp state dir: nothing is switched and no
audio is touched. Run: python tests/test_eq.py"""
import importlib.machinery
import importlib.util
import json
import math
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
TMP = Path(tempfile.mkdtemp(prefix="orrin-eq-test-"))
os.environ["XDG_RUNTIME_DIR"] = str(TMP / "run")
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
os.environ["ORRIN_DB"] = str(TMP / "test.db")

HOME = Path.home()
EQ_BIN = HOME / ".local/bin/alchemos-eq"
PROFILE = HOME / ".config/alchemos/eq/sony-wh1000xm4.txt"
UNIT = HOME / ".config/systemd/user/alchemos-eq.service"

loader = importlib.machinery.SourceFileLoader("alchemos_eq", str(EQ_BIN))
spec = importlib.util.spec_from_loader("alchemos_eq", loader)
EQ = importlib.util.module_from_spec(spec)
loader.exec_module(EQ)

import audio_devices as AD  # noqa: E402
import alchemos_actions as A  # noqa: E402
from core import fastpath  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


# ── the profile: parses, and the preamp keeps the summed curve below 0 dBFS ──
pre, filters = EQ.parse_profile(PROFILE.read_text())
check("profile filters", len(filters), 10)
check("profile preamp negative", pre < 0, True)


def biquad_db(kind, fc, gain, q, f, fs=48000.0):
    """RBJ cookbook magnitude (dB) at f: PK / LSC / HSC, the AutoEq filter types."""
    a_ = 10 ** (gain / 40)
    w = 2 * math.pi * fc / fs
    c, s = math.cos(w), math.sin(w)
    al = s / (2 * q)
    if kind == "PK":
        b, a = [1 + al * a_, -2 * c, 1 - al * a_], [1 + al / a_, -2 * c, 1 - al / a_]
    else:
        sa = 2 * math.sqrt(a_) * al
        if kind in ("LSC", "LS"):
            b = [a_ * ((a_ + 1) - (a_ - 1) * c + sa), 2 * a_ * ((a_ - 1) - (a_ + 1) * c), a_ * ((a_ + 1) - (a_ - 1) * c - sa)]
            a = [(a_ + 1) + (a_ - 1) * c + sa, -2 * ((a_ - 1) + (a_ + 1) * c), (a_ + 1) + (a_ - 1) * c - sa]
        else:
            b = [a_ * ((a_ + 1) + (a_ - 1) * c + sa), -2 * a_ * ((a_ - 1) + (a_ + 1) * c), a_ * ((a_ + 1) + (a_ - 1) * c - sa)]
            a = [(a_ + 1) - (a_ - 1) * c + sa, 2 * ((a_ - 1) - (a_ + 1) * c), (a_ + 1) - (a_ - 1) * c - sa]
    z = complex(math.cos(-2 * math.pi * f / fs), math.sin(-2 * math.pi * f / fs))
    h = (b[0] + b[1] * z + b[2] * z * z) / (a[0] + a[1] * z + a[2] * z * z)
    return 20 * math.log10(abs(h))


peak = max(sum(biquad_db(*flt, f) for flt in filters) for f in (20 * 1.003 ** i for i in range(2300)) if f < 22000)
check("preamp leaves >= 0.3 dB headroom", pre + peak <= -0.3, True)
try:
    EQ.parse_profile("Preamp: 2 dB\nFilter 1: ON PK Fc 100 Hz Gain 3 dB Q 1")
    check("positive preamp refused", "accepted", "ValueError")
except ValueError:
    pass
try:
    EQ.parse_profile("# nothing here\n")
    check("empty profile refused", "accepted", "ValueError")
except ValueError:
    pass
clean = EQ.clean_profile(PROFILE.read_text())
check("cleaned profile has no comments", any(l.startswith("#") for l in clean.splitlines()), False)
check("cleaned profile keeps every line", len(clean.splitlines()), 11)

# ── the generated filter-chain: a smart filter aimed at the XM4 (A2DP) only ──
conf_on, conf_off = EQ.build_conf(Path("/x/profile.txt"), True), EQ.build_conf(Path("/x/profile.txt"), False)
check("smart filter", "filter.smart        = true" in conf_on, True)
for k, v in EQ.TARGET.items():
    check(f"target {k}", f'{k} = "{v}"' in conf_on, True)
check("target is A2DP only", EQ.TARGET.get("api.bluez5.profile"), "a2dp-sink")
check("waits for the XM4 (dont-fallback)", "node.dont-fallback = true" in conf_on, True)
check("waits for the XM4 (linger)", "node.linger        = true" in conf_on, True)
check("baked on", "filter.smart.disabled = false" in conf_on, True)
check("baked off", "filter.smart.disabled = true" in conf_off, True)
check("reads the profile file", 'filename = "/x/profile.txt"' in conf_on, True)

# ── state: missing = on; on / off persist ──
check("default on", EQ.enabled(), True)
EQ.set_enabled(False)
check("saved off", EQ.enabled(), False)
EQ.set_enabled(True)
check("saved on", EQ.enabled(), True)

# ── graph_state from a fake pw-dump ──
def node(i, **props):
    return {"id": i, "type": "PipeWire:Interface:Node", "info": {"props": props}}


def link(o, i):
    return {"id": 1000 + o * 10 + i, "type": "PipeWire:Interface:Link", "info": {"output-node-id": o, "input-node-id": i}}


XM4 = dict(EQ.TARGET, **{"node.name": "bluez_output.AA_BB.1", "api.bluez5.codec": "aac"})
dump = [node(1, **XM4), node(2, **{"node.name": EQ.NODE}), node(3, **{"node.name": EQ.NODE_OUT}),
        node(4, **{"node.name": "spotify"}), node(5, **{"node.name": "alsa_output.Speaker__sink", "media.class": "Audio/Sink"}),
        link(3, 1), link(4, 2)]
g = EQ.graph_state(dump)
check("graph: target", g["target"], "bluez_output.AA_BB.1")
check("graph: linked", g["linked"], True)
check("graph: streams", g["streams"], 1)
check("graph: codec", g["codec"], "aac")
hfp = [node(1, **dict(XM4, **{"api.bluez5.profile": "headset-head-unit"})), node(2, **{"node.name": EQ.NODE})]
check("graph: HFP sink isn't the target", EQ.graph_state(hfp)["target"], None)
check("graph: no EQ", EQ.graph_state([node(1, **XM4)])["loaded"], False)

# ── nothing personal in the tracked files ──
for f in (EQ_BIN, PROFILE, UNIT, Path(__file__)):
    txt = f.read_text()
    check(f"{f.name}: no home path", "/" + "home/" in txt, False)
    check(f"{f.name}: no Bluetooth address", bool(re.search(r"\b(?:[0-9A-F]{2}[:_]){5}[0-9A-F]{2}\b", txt)), False)

# ── Orrin's audio code sees through the EQ ──
SINKS = [{"index": 10, "name": "bluez_output.AA_BB.1", "description": "WH-1000XM4",
          "properties": {"device.form_factor": "headset", "api.bluez5.address": "AA:BB"}, "ports": []},
         {"index": 11, "name": "alsa_output.Speaker__sink", "description": "Speaker", "properties": {"device.bus": "pci"}},
         {"index": 12, "name": "alchemos_eq", "description": "Headphone EQ",
          "properties": {"filter.smart": "true", "node.link-group": "filter-chain-1-8"}}]
INPUTS = [{"index": 20, "sink": 12, "corked": False, "properties": {"application.name": "spotify", "node.name": "spotify"}},
          {"index": 21, "sink": 10, "corked": False, "properties": {"node.name": "alchemos_eq.output", "node.link-group": "filter-chain-1-8"}}]
SOURCES = [{"index": 30, "name": "bluez_input.AA:BB", "description": "WH-1000XM4",
            "properties": {"node.link-group": "loopback-1-18"}}]
_orig = (AD._json, AD._pactl, AD.subprocess.run)
AD._json = lambda *a: {"sinks": SINKS, "sink-inputs": INPUTS, "sources": SOURCES}.get(a[-1], [])
AD._pactl = lambda *a, **k: "bluez_output.AA_BB.1" if a[0] == "get-default-sink" else ""
outs = [d["name"] for d in AD.devices("out")]
check("EQ isn't an output", "alchemos_eq" in outs, False)
check("XM4 still an output", "bluez_output.AA_BB.1" in outs, True)
check("XM4 still headphones", next(d["kind"] for d in AD.devices("out") if d["name"] == "bluez_output.AA_BB.1"), "headphones")
check("headset mic (a loopback) still an input", [d["name"] for d in AD.devices("in")], ["bluez_input.AA:BB"])
check("music through the EQ = on the headphones", AD.music_stream(), (20, "bluez_output.AA_BB.1"))
check("filter targets", AD.filter_targets(INPUTS, SINKS), {12: 10})
moved = []


class _R:
    returncode = 0


AD.subprocess.run = lambda cmd, **k: (moved.append(cmd[2]), _R())[1]
AD.move_streams("out", "alsa_output.Speaker__sink")
check("the EQ's own output is never moved", moved, ["20"])
AD._json, AD._pactl, AD.subprocess.run = _orig

# ── the eq tool ──
calls = []
_orig = (A._run, A.DRY_RUN)
A.DRY_RUN = False
STATUS = {"enabled": True, "loaded": True, "active": True, "headphones": "bluez_output.AA_BB.1", "codec": "aac",
          "streams": 1, "label": "WH-1000XM4", "target": EQ.TARGET}
A._run = lambda cmd, timeout=6: (calls.append(cmd[1:]), (0, json.dumps(STATUS) if cmd[1] == "status" else "{}", ""))[1]
r = A.eq("status")
check("eq status", (r["ok"], r["enabled"], r["active"]), (True, True, True))
calls.clear()
r = A.eq("toggle")
check("toggle while on → off", calls[-1], ["off"])
check("toggle result", r.get("enabled"), False)
check("eq off", (A.eq("off")["ok"], calls[-1]), (True, ["off"]))
check("eq on", (A.eq("on")["ok"], calls[-1]), (True, ["on"]))
check("bad action refused", A.eq("louder")["ok"], False)
A._run, A.DRY_RUN = _orig
check("eq in the tool registry", "eq" in A.TOOLS, True)
check("HUD label", A.tool_label("eq", {"action": "off"}), "HEADPHONE EQ → OFF")

# ── status lines ──
check("say off", fastpath._eq_status({"enabled": False}), "The headphone EQ is off, sir.")
check("say active", "correcting" in fastpath._eq_status({"enabled": True, "loaded": True, "active": True}), True)
check("say waiting", "when the headphones" in fastpath._eq_status({"enabled": True, "loaded": True, "active": False}), True)
check("say not running", "isn't running" in fastpath._eq_status({"enabled": True, "loaded": False}), True)

# ── fast path ──
def fp(u):
    r = fastpath.match(u, None)
    return [(s["tool"], s["args"]) for s in r] if r else None


for u, want in [("turn the eq off", "off"), ("Turn the EQ off.", "off"), ("turn off the equalizer", "off"),
                ("bypass the headphone eq", "off"), ("eq off", "off"), ("turn the eq back on", "on"),
                ("enable the eq", "on"), ("put the eq back on please", "on"), ("is the eq on", "status"),
                ("is the E Q on?", "status"), ("what's the eq doing", "status"), ("eq status", "status"),
                ("toggle the eq", "toggle")]:
    check(f"fast path {u!r}", fp(u), [("eq", {"action": want})])
check("lights untouched", fp("turn the lights off"), [("lights", {"action": "off"})])
check("'equal' isn't eq", fp("split it into equal parts") is None or fp("split it into equal parts")[0][0] != "eq", True)

print("FAILED: " + ", ".join(FAILS) if FAILS else "all headphone EQ checks passed")
sys.exit(1 if FAILS else 0)
