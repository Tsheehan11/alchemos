#!/usr/bin/env python3
"""The local model tier (core/local_llm.py) and open_app's workspace argument.

Unit checks: eligibility (account / sending, two-part, "check …", the router's paths), places, argument checks,
numbers that must come from the user's words, call → intent mapping, the fixed spoken lines, what Claude did, argument
comparison, trust bookkeeping (promotion / demotion), the power rules, the settings writer, the CLI.
End to end through Orrin.handle with a fake llama-server (HTTP, on a free port), a fake Claude and fake tools:
shadow agreement → earned → shadow off runs it locally → "undo" sends it back; a disagreement resets the streak;
a wrong number escalates; a failed live call demotes; ineligible requests never reach the model; dry runs record
nothing; a dead server means Claude only. Temp intents.json, data dir, settings and DB; nothing real runs and no
real model or Claude is used. Run: python tests/test_local_llm.py"""
import asyncio
import json
import os
import shutil
import socket
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
TMP = Path(tempfile.mkdtemp())
os.environ["ORRIN_DB"] = str(TMP / "orrin.db")
os.environ["XDG_STATE_HOME"] = str(TMP / "state")       # core/trace.py: never the live trace.log
import orrin_db as db  # noqa: E402
from core import config as C  # noqa: E402
from core import router_learn as L  # noqa: E402
from core import router_local as R  # noqa: E402
from core import local_llm as LL  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


shutil.copy(R.INTENTS_FILE, TMP / "intents.json")
R.INTENTS_FILE = TMP / "intents.json"
C.DATA_DIR = TMP / "data"
C.DATA_DIR.mkdir()
C.HUD_SETTINGS = TMP / "settings.json"
C.HUD_SETTINGS.write_text(json.dumps({"skin": "alchemos", "orrinVoice": "bm_george"}))
LL.KEY_FILE = TMP / "api-key"
LL.KEY_FILE.write_text("test-key\n")
quiet = lambda *a: None   # noqa: E731


class Cfg(C.Config):
    over = {}

    def __getitem__(self, k):
        return self.over.get(k, C.Config.__getitem__(self, k))


cfg = Cfg()
Cfg.over = {"orrinRouterThreshold": 0.70, "orrinRouterAsk": False, "orrinDecisions": "local", "orrinBrain": "auto",
            "orrinBrainShadow": True, "orrinLocalPromote": 2}

# ── open_app's workspace argument (dry run: nothing starts) ──
import alchemos_actions as A  # noqa: E402
app = next(iter(A.ALIASES))
A.set_dry_run(True)
r = A.open_app(app, 3)
check("open_app on a workspace (dry run)", (r["ok"], "workspace 3" in r.get("would", "") or "is up" in str(r)), (True, True))
check("open_app workspace out of range", A.open_app(app, 11)["ok"], False)
check("open_app workspace 0 = current", "workspace" in A.open_app(app, 0).get("would", ""), False)
A.set_dry_run(False)
check("exec rule carries the workspace", A._hypr_exec("steam", 2)[-1], 'hl.dsp.exec_cmd("steam", { workspace = "2" })')
check("label shows the workspace", A.tool_label("open_app", {"name": "steam", "workspace": 1}), "OPEN → STEAM · WS 1")

# ── eligibility ──
router = R.LocalRouter(cfg, record=False, log=quiet)
tier = LL.LocalTier(cfg, router=router, log=quiet)
D = R.Decision
check("two-part", LL.two_part("restart the song and raise the volume"), True)
check("app on a workspace is one part", LL.two_part("open steam on workspace one"), False)
check("comma without a second verb", LL.two_part("dj, study house mix"), False)
check("ok, great. play music", LL.two_part("ok, great. play music"), False)
check("then", LL.two_part("pause the music then lock the screen"), True)
for text, want in [("check zen browser in workspace 2", "check"), ("Can you monitor workspace 4", "check"),
                   ("email my prof that I'm late", "account or sending"), ("send Sam a message", "account or sending"),
                   ("add this to my calendar", "account or sending"), ("restart song and raise volume", "two-part"),
                   ("open " + "very " * 20 + "slowly", "long")]:
    check(f"not eligible: {text[:30]}", tier.eligible(text, None), (False, want))
check("eligible: theme", tier.eligible("change theme to silver", None), (True, ""))
check("router path below-threshold", tier.eligible("change theme to silver", D("claude:below-threshold"))[0], True)
check("router path slots", tier.eligible("change theme to silver", D("claude:slots:preset"))[0], True)
check("router path claude-only", tier.eligible("change theme to silver", D("claude:claude-only"))[0], False)
check("router path other (chat)", tier.eligible("change theme to silver", D("claude:other"))[0], False)
check("router path negation", tier.eligible("change theme to silver", D("claude:negation"))[0], False)
Cfg.over["orrinBrain"] = "claude"
check("orrinBrain claude: off", tier.eligible("change theme to silver", None), (False, "off"))
Cfg.over["orrinBrain"] = "auto"

# ── places ──
for p, want in [("", ""), ("campus", ""), ("Waterloo, Ontario", ""), ("Toronto", "Toronto, Ontario"),
                ("in toronto", "Toronto, Ontario"), ("Austin", None), ("London", None), ("Kitchener, Ontario", "Kitchener, Ontario")]:
    check(f"place {p!r}", LL.canon_place(p), want)

# ── argument checks ──
check("theme ARGENT ok", LL.validate("set_theme", {"preset": "argent"})[0], True)
check("a colour isn't a preset (the model maps it)", LL.validate("set_theme", {"preset": "silver"})[0], False)
check("unknown theme", LL.validate("set_theme", {"preset": "jarvis"})[0], False)
check("unknown app", LL.validate("open_app", {"name": "wordpress 4"})[0], False)
check("workspace 0 dropped", LL.validate("open_app", {"name": app, "workspace": 0})[2], {"name": app})
check("timer 0", LL.validate("set_timer", {"minutes": 0})[0], False)
check("weather unknown place", LL.validate("weather", {"place": "Austin"})[0], False)
check("weather campus = home", LL.validate("weather", {"place": "campus"}), (True, "", {}))
check("voice set needs a percent", LL.validate("orrin_volume", {"action": "set"})[0], False)
check("music volume 140", LL.validate("media", {"action": "set_volume", "value": 140})[0], False)
check("empty spotify query", LL.validate("spotify_play", {"query": " "})[0], False)

# ── numbers must come from the user's words ──
check("timer 69 for 1 h 29", bool(LL.numbers_said("set_timer", {"minutes": 69}, "one hour 29 minute time.")), True)
check("timer 89 for 1 h 29", LL.numbers_said("set_timer", {"minutes": 89}, "one hour 29 minute time."), "")
check("timer without a duration", bool(LL.numbers_said("set_timer", {"minutes": 10}, "set a timer for the pasta")), True)
check("workspace said as a word", LL.numbers_said("open_app", {"name": "steam", "workspace": 1}, "Open STEAM workspace one."), "")
check("workspace not said", bool(LL.numbers_said("switch_workspace", {"n": 4}, "go to workspace two")), True)
check("percent said", LL.numbers_said("orrin_volume", {"action": "set", "percent": 60}, "set your volume to 60 percent"), "")
check("half = 50", LL.numbers_said("media", {"action": "set_volume", "value": 50}, "music at half"), "")
check("brightness never said", bool(LL.numbers_said("lights", {"action": "brightness", "value": 100}, "Bright.")), True)
check("light mode isn't a number", LL.numbers_said("lights", {"action": "mode", "value": "music"}, "lights to music mode"), "")

# ── call → intent, spoken line ──
I = router.data["intents"]
check("media next", LL.intent_of(I, "media", {"action": "next"}), "media.next")
check("media play_pause isn't mute", LL.intent_of(I, "media", {"action": "play_pause"}), "llm.media.play_pause")
check("status default", LL.intent_of(I, "system_status", {}), "status.overview")
check("status: the router's guess wins", LL.intent_of(I, "system_status", {}, D("claude:below-threshold", top3=[["status.temperature", 0.6]])),
      "status.temperature")
check("restart isn't shuffle", LL.intent_of(I, "spotify_player", {"action": "restart"}), "llm.spotify_player.restart")
check("note widget", LL.intent_of(I, "widget_add", {"type": "note", "text": "x"}), "llm.widget_add.note")
check("dj start with a mood", LL.intent_of(I, "dj_start", {"mood": "gym"}), "dj.start")
check("lights brightness", LL.intent_of(I, "lights", {"action": "brightness", "value": 40}), "lights.brightness")
check("lights on", LL.intent_of(I, "lights", {"action": "on"}), "lights.power")
s = LL.steps_for(I, "set_theme", "set_theme", {"preset": "ARGENT"})
check("theme line is the intent's", "ARGENT" in s["say"] and s["tool"] == "set_theme", True)
s = LL.steps_for(I, "llm.spotify_player.restart", "spotify_player", {"action": "restart"})
check("no intent: the result's own line", (s["say"]({"say": "Restarted, sir."}), s["say"]({})), ("Restarted, sir.", "Done, sir."))

# ── what Claude did ──
from core.brain import Reply  # noqa: E402
lk = Reply(calls=[("alchemos", "list_audio_devices", {}), ("alchemos", "set_audio_output", {"device": "WH-1000XM4"})],
           tools=["a", "b"])
check("lookup then action", LL.claude_action(lk), ("set_audio_output", {"device": "WH-1000XM4"}))
check("only talked", LL.claude_action(Reply(text="Which one?")), ("none", {}))
check("declined", LL.claude_action(Reply(calls=[("alchemos", "power", {"action": "suspend"})], tools=["power(action=suspend) [declined]"])), None)
check("two actions", LL.claude_action(Reply(calls=[("alchemos", "switch_workspace", {"n": 1}), ("alchemos", "open_app", {"name": "steam"})],
                                            tools=["a", "b"])), None)
check("an error", LL.claude_action(Reply(error="limit")), None)
check("google tool", LL.claude_action(Reply(calls=[("google", "calendar_today", {})], tools=["x"])), None)
check("only a lookup counts as the answer", LL.claude_action(Reply(calls=[("alchemos", "system_status", {})], tools=["x"])),
      ("system_status", {}))

# ── comparing arguments ──
check("legacy ARCTIC = ARGENT", LL.same_args("set_theme", {"preset": "ARGENT"}, {"preset": "ARCTIC"}), True)
check("silver ≠ IRON", LL.same_args("set_theme", {"preset": "ARGENT"}, {"preset": "IRON"}), False)
check("89 = 89.0", LL.same_args("set_timer", {"minutes": 89}, {"minutes": 89.0}), True)
check("mood loosely", LL.same_args("dj_start", {"mood": "Study House Mix"}, {"mood": "study house mix"}), True)
check("mood differs", LL.same_args("dj_start", {"mood": "Study House Mix"}, {"mood": "gym"}), False)
check("weather home either way", LL.same_args("weather", {}, {"place": "Waterloo"}), True)
check("a note is extra", LL.same_args("dj_adjust", {"direction": "more", "note": "house"}, {"direction": "more"}), True)
check("missing workspace", LL.same_args("open_app", {"name": app, "workspace": 1}, {"name": app}), False)

# ── trust ──
check("first agree", LL._bump("media.next", "agree", 2), "shadow")
check("second agree → live", LL._bump("media.next", "agree", 2), "live")
check("event", L.read()["events"][-1]["kind"], "llm-live")
check("disagree → shadow, streak 0", (LL._bump("media.next", "disagree", 2, "x"), LL.trust()["media.next"]["streak"]), ("shadow", 0))
check("demotion event", L.read()["events"][-1]["kind"], "llm-demoted")
LL._bump("media.next", "agree", 2)
LL._bump("media.next", "agree", 2)
LL._live_outcome("media.next", False, "undo")
check("live negative → shadow", (LL.trust()["media.next"]["state"], LL.trust()["media.next"]["live_neg"]), ("shadow", 1))
check("router examples untouched by llm trust", L.read()["examples"], {})
with L.edit() as st:
    st["llm"] = {}

# ── power rules ──
pw = LL.Power(tier, laptop=False, log=quiet)
check("docked: wanted", pw.wanted(False)[0], True)
check("combat: not", pw.wanted(True), (False, "combat mode"))
Cfg.over["orrinBrain"] = "claude"
check("off in Settings: not", pw.wanted(False)[0], False)
Cfg.over["orrinBrain"] = "auto"
lp = LL.Power(LL.LocalTier(cfg, router=router, log=quiet), laptop=True, log=quiet)
check("laptop idle: not", lp.wanted(False), (False, "idle (laptop mode)"))
lp.demand()
check("laptop asked for: wanted", lp.wanted(False)[0], True)
lp.last_use = time.monotonic() - LL.LAPTOP_IDLE_S - 1
check("laptop idle again: not", lp.wanted(False)[0], False)
lp.demand()
check("laptop in combat: not", lp.wanted(True)[0], False)

# ── settings ──
check("shadow off written", LL.write_setting("orrinBrainShadow", False), True)
data = json.loads(C.HUD_SETTINGS.read_text())
check("other settings kept", (data["orrinBrainShadow"], data["skin"], data["orrinVoice"]), (False, "alchemos", "bm_george"))
check("same value: no write", LL.write_setting("orrinBrainShadow", False), False)


# ── end to end: a fake llama-server ──
ANSWERS = {}            # user text (lower) → (tool, args) | None (talks) ; "warm up" → talks
SEEN = []
SLOW = {}               # user text (lower) → seconds the fake model takes
SLOTS = {"restored": False}
THINK_S = {"s": 0.0}    # how long a thinking request takes on the fake server
SLOT_LOCKS = [threading.Lock(), threading.Lock()]   # like llama-server: one request at a time per slot
ON_SLOT = []            # (text, slot, thinking)
LL.SLOT_DIR = TMP / "slots"
LL.SLOT_DIR.mkdir()


class Fake(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, code, body):
        b = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer test-key":
            return self._send(401, {"error": "key"})
        if self.path == "/props":
            return self._send(200, {"total_slots": 2, "default_generation_settings": {"n_ctx": 16384}})
        self._send(200, {"status": "ok"} if self.path == "/health" else {"data": [{"id": "fake.gguf"}]})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.headers.get("Authorization") != "Bearer test-key":
            return self._send(401, {"error": "key"})
        if "action=save" in self.path:
            (LL.SLOT_DIR / body["filename"]).write_text("kv")
            return self._send(200, {"n_saved": 4200})
        if "action=restore" in self.path:
            if not (LL.SLOT_DIR / body["filename"]).exists():
                return self._send(404, {"error": "no file"})
            SLOTS["restored"] = True
            return self._send(200, {"n_restored": 4200})
        text = body["messages"][-1]["content"]
        think = body["chat_template_kwargs"]["enable_thinking"]
        slot = int(body.get("id_slot", 0))
        with SLOT_LOCKS[slot]:
            ON_SLOT.append((text, slot, think))
            time.sleep(SLOW.get(text.lower(), 0) + (THINK_S["s"] if think else 0))
        SEEN.append((text, body["chat_template_kwargs"]["enable_thinking"], len(body["tools"])))
        a = ANSWERS.get(text.lower())
        msg = {"role": "assistant", "content": "Could you say that again?"}
        if a:
            msg = {"role": "assistant", "content": None,
                   "tool_calls": [{"id": "c0", "type": "function", "function": {"name": a[0], "arguments": json.dumps(a[1])}}]}
        computed = 5 if SLOTS["restored"] else 4200
        SLOTS["restored"] = False
        self._send(200, {"choices": [{"message": msg}], "timings": {"prompt_n": computed if text == "warm up" else 20}})


# ── noise: words that aren't a request never reach the model, and never cost an intent its streak ──
check("colour of a preset names it", LL.colour_preset("A purple look."), "LEAD")
check("silver is the pale preset", LL.colour_preset("silver please"), "ARGENT")
check("a bare 'look' names nothing", (LL.colour_preset("Look."), LL.keywords("Look.")), ("", {}))
check("purple counts as a theme word", LL.keywords("A purple look.").get("theme"), "LEAD")
check("a uwcs host is no keyword here", LL.keywords("That 4.7."), {})
for text, aq, want in [("Uh-huh.", False, "filler"), ("Okay, that one.", True, "filler"), ("So that is...", False, "filler"),
                       ("Jog.", False, "no command shape"), ("Look.", False, "no command shape"),
                       ("That 4.7.", False, "no command shape"), ("Remind me in 5 minutes to stretch", False, "reminder"),
                       ("Set a reminder to head out in 25 minutes", False, "reminder"),
                       ("The gold one.", True, "answers Claude's question"), ("Do that one after lunch.", True, "answers Claude's question")]:
    check(f"noise not sent: {text}", tier.eligible(text, D("claude:below-threshold"), after_question=aq), (False, want))
check("noise: the gold one, unasked", tier.eligible("The gold one.", D("claude:below-threshold"))[0], True)
check("noise: a purple look is theme-shaped", tier.eligible("A purple look.", D("claude:below-threshold")), (True, ""))
check("noise: a full command after a question still goes", tier.eligible(f"open {app} on workspace 4",
                                                                       D("claude:below-threshold"), after_question=True), (True, ""))
p = tier.check(LL.Proposal(text="Uh-huh.", raw=[["no_action", {}]]))
check("no_action: nothing to run, Claude has it", (p.none, p.escalate, p.ok), (True, "no action", False))
p = tier.check(LL.Proposal(text="set a reminder to head out in 25 minutes", raw=[["set_timer", {"minutes": 25}]]))
check("a reminder is never a timer", p.escalate, "reminder: not a timer")
check("no_action is the tier's own answer, not a tool", "no_action" in tier.allowed(), False)
far = D("claude:below-threshold", top3=[("lock_screen", 0.42), ("screenshot.screen", 0.36), ("power", 0.3)])
check("off-router: lights never near", LL.near(far, "lights.power", "lights", "I'm going to be trimming the video."), False)
check("near: router's top 3", LL.near(D("x", top3=[("set_theme", 0.5)]), "set_theme", "set_theme", "The gold one."), True)
check("near: a theme word counts", LL.near(far, "set_theme", "set_theme", "A purple look."), True)
check("near: under the floor", LL.near(D("x", top3=[("set_theme", 0.3)]), "set_theme", "set_theme", "Aaron, G."), False)
p = LL.Proposal(text="x", tool="lights", args={"action": "off"}, intent="lights.power", steps=[{}], near=False)
check("an off-router plan never runs locally", p.ok, False)
check("verdict: off-router", LL.shadow_verdict(p, ["none", {}])[0], "off-router")
pn = LL.Proposal(text="x", none=True, escalate="no action")
check("verdict: both did nothing", LL.shadow_verdict(pn, ["none", {}]), ("agree", "both did nothing"))
check("verdict: no_action but Claude acted", LL.shadow_verdict(pn, ["set_theme", {"preset": "LEAD"}])[0], "escalated")
before = json.dumps(LL.trust(), sort_keys=True)
rec_tier = LL.LocalTier(cfg, router=router, log=quiet, record=True)
for pr in (pn, p):
    rec_tier.record_shadow(pr, Reply(text="Quiet, then.", tools=[], tier="claude:haiku", calls=[]))
check("neither streak moves", json.dumps(LL.trust(), sort_keys=True), before)
check("both logged", [r["verdict"] for r in db.llm_log(1)][-2:], ["agree", "off-router"])
import sqlite3  # noqa: E402
with sqlite3.connect(db.DB_PATH) as con:                   # later checks read the log from a clean start
    con.execute("DELETE FROM llm_log")

# the 41 real shadow requests (tests/local_noise_cases.json) through these rules
NOISE = json.loads((Path(__file__).parent / "local_noise_cases.json").read_text())["cases"]
for c in NOISE:
    d = router.decide(c["text"])
    ok, why = tier.eligible(c["text"], d, after_question=c["after_question"])
    if not ok:
        got = f"not sent: {why}"
    else:
        pc = LL.Proposal(text=c["text"])
        if c["before"] == "escalated" or not c["local"]:
            pc.escalate = "model"
        else:
            pc.tool, pc.args, pc.intent = c["local"][0], c["local"][1], c["local_intent"]
            pc.near = LL.near(d, pc.intent, pc.tool, c["text"])
        target = None if c["claude"] is None else ["none", {}] if c["claude"] == [] else c["claude"]
        got = LL.shadow_verdict(pc, target, same=lambda *a, b=c["before"]: b == "agree")[0]
    check(f"replay {c['text'][:36]!r}", got, c["after"])
after = [c["after"] for c in NOISE]
check("replay: disagreements left (only the theme-shaped 'Silver scene.')",
      [c["text"] for c in NOISE if c["after"] == "disagree"], ["Silver scene."])
check("replay: agreements kept", after.count("agree"), 7)

srv = ThreadingHTTPServer(("127.0.0.1", 0), Fake)
threading.Thread(target=srv.serve_forever, daemon=True).start()
LL.URL = f"http://127.0.0.1:{srv.server_address[1]}"

import orrin as JV  # noqa: E402
from core import control as K  # noqa: E402
JV.hud.ENABLED = False
K.STOP_FLAG = TMP / "control-stop"
ran = []
results = {}
A.TOOLS = {k: (lambda k=k: (lambda **a: ran.append((k, a)) or results.get(k, {"ok": True, "say": "ok"})))() for k in A.TOOLS}


class FakeBrain:
    calls = {}
    history = ""
    asked = []

    async def ask(self, text, on_sentence=None, source="voice"):
        self.asked.append(text)
        c = self.calls.get(text)
        return Reply(text="Done, sir." if c else "Pardon?", tools=[A.tool_label(c[0], c[1])] if c else [],
                     tier="claude:haiku", calls=[("alchemos", c[0], c[1])] if c else [])

    async def reset(self):
        pass

    async def disconnect(self):
        pass


j = JV.Orrin(cfg, dry_run=False, confirm_sync=lambda p: False)
j.router = router
j.llm.router = router
j.brain = FakeBrain()
j._learn = lambda *a: None             # keep the router from learning these words (so they stay the router's misses)
check("tier constructed", j.llm is not None, True)
check("not warm until asked", j._local_model("change theme to silver", D("claude:slots:preset")), (None, None))
check("warm-up through the fake server", j.llm.warm_up(), True)
check("first start computes and saves the prompt cache", (j.llm.warm_from, [f.name for f in LL.SLOT_DIR.iterdir()]),
      ("computed and saved", [j.llm.prefix_file()]))
(LL.SLOT_DIR / "orrin-prefix-0000000000000000.bin").write_text("old")
t2 = LL.LocalTier(cfg, router=router, log=quiet)
check("next start restores it", (t2.warm_up(), t2.warm_from), (True, "restored from disk"))
check("a restored start saves nothing new", sorted(f.name for f in LL.SLOT_DIR.iterdir()),
      sorted([j.llm.prefix_file(), "orrin-prefix-0000000000000000.bin"]))
(LL.SLOT_DIR / j.llm.prefix_file()).unlink()
SLOTS["restored"] = False
t3 = LL.LocalTier(cfg, router=router, log=quiet)
t3.warm_up()
check("a new prompt replaces the old saved one", [f.name for f in LL.SLOT_DIR.iterdir()], [t3.prefix_file()])


def say(text):
    out = j.handle(text, source="cli", confirm=lambda p: False)
    for th in list(j.learning):
        th.join(15)
    j.llm.flush()                                   # shadow comparisons (done callbacks) have run
    return out


def last_llm():
    rows = db.llm_log(1)
    return rows[-1] if rows else {}


SILVER = "Change theme to silver."
check("silver goes past the router", router.decide(SILVER).path.startswith(LL.ELIGIBLE), True)
ANSWERS[SILVER.lower()] = ("set_theme", {"preset": "ARGENT"})
FakeBrain.calls[SILVER] = ("set_theme", {"preset": "ARGENT"})

say(SILVER)
check("shadow: Claude acted", (j._last_tier, ran), ("claude:haiku", []))
check("shadow: agree logged", (last_llm().get("verdict"), last_llm().get("intent"), last_llm().get("mode")), ("agree", "set_theme", "shadow"))
check("voice-less cli = no thinking", SEEN[-1][1], False)
check("allowlisted tools + escalate", SEEN[-1][2], len(j.llm.tools()))
say(SILVER)
check("two agreements → earned", LL.trust()["set_theme"]["state"], "live")
say(SILVER)
check("shadow on: still Claude", (j._last_tier, ran), ("claude:haiku", []))

Cfg.over["orrinBrainShadow"] = False
n_claude = len(FakeBrain.asked)
reply = say(SILVER)
check("shadow off: ran locally", (j._last_tier, ran[-1:]), ("llm:set_theme", [("set_theme", {"preset": "ARGENT"})]))
check("… without Claude", len(FakeBrain.asked), n_claude)
check("… with the intent's fixed line", "ARGENT" in reply, True)
check("live logged", last_llm().get("verdict"), "live")
check("action log written", j.flush_log(2.0), True)       # the write runs on a thread: wait for it, then read
check("action log tier", db.recent_log(1)[0]["tier"], "llm:set_theme")
reply = say("undo")
check("undo after a local-model action", reply.startswith("My mistake"), True)
time.sleep(0.2)
check("undo → back to shadow", (LL.trust()["set_theme"]["state"], LL.trust()["set_theme"]["live_neg"]), ("shadow", 1))
check("demotion event", L.read()["events"][-1]["kind"], "llm-demoted")
say(SILVER)
check("demoted: Claude again", j._last_tier, "claude:haiku")

# shadow mode never makes the user wait: a 3 s proposal, Claude answers at once
Cfg.over["orrinBrainShadow"] = True
SLOW[SILVER.lower()] = 3.0
rows = len(db.llm_log(1))
t0 = time.monotonic()
j.handle(SILVER, source="cli", confirm=lambda p: False)
took = time.monotonic() - t0
check("shadow: the reply didn't wait for the slow proposal", took < 1.5, True)
check("… and the comparison wasn't logged yet", len(db.llm_log(1)), rows)
j.llm.flush()
check("… it was logged once the proposal came in", (len(db.llm_log(1)), last_llm().get("verdict")), (rows + 1, "agree"))
SLOW.clear()

# a wrong number never runs: 69 for "one hour 29"
TIMER = "one hour 29 minute time."
check("timer goes past the router", router.decide(TIMER).path.startswith(LL.ELIGIBLE), True)
ANSWERS[TIMER.lower()] = ("set_timer", {"minutes": 69})
FakeBrain.calls[TIMER] = ("set_timer", {"minutes": 89})
say(TIMER)
check("wrong number → escalated", (last_llm().get("verdict"), last_llm().get("why", "").startswith("numbers")), ("escalated", True))
check("Claude's intent counted as escalated", LL.trust().get("set_timer", {}).get("escalated"), 1)

# a disagreement resets the streak
DJ = "DJ, Study House Mix."
check("dj goes past the router", router.decide(DJ).path.startswith(LL.ELIGIBLE), True)
ANSWERS[DJ.lower()] = ("dj_start", {"mood": "Study House Mix"})
FakeBrain.calls[DJ] = ("dj_start", {"mood": "study house mix"})
Cfg.over["orrinBrainShadow"] = True
say(DJ)
check("dj agree", (last_llm().get("verdict"), LL.trust()["dj.start"]["streak"]), ("agree", 1))
FakeBrain.calls[DJ] = ("dj_start", {"mood": "gym"})
say(DJ)
check("dj disagree → streak 0", (last_llm().get("verdict"), LL.trust()["dj.start"]["streak"]), ("disagree", 0))

# the model talks instead of calling a tool → escalated, Claude answers
HOLD = "Hold on, I can't."
if router.decide(HOLD).path.startswith(LL.ELIGIBLE):
    say(HOLD)
    check("talking = escalated", (last_llm().get("verdict"), last_llm().get("why")), ("escalated", "no call"))

# ineligible never reaches the model
n = len(SEEN)
say("restart the song and raise the volume")
say("check zen browser in workspace 2")
check("two-part / check: model not asked", len(SEEN), n)

# a failed live call demotes
FakeBrain.calls[SILVER] = ("set_theme", {"preset": "ARGENT"})
say(SILVER)
say(SILVER)
check("earned again", LL.trust()["set_theme"]["state"], "live")
Cfg.over["orrinBrainShadow"] = False
results["set_theme"] = {"ok": False, "error": "theme engine down"}
say(SILVER)
check("failed live call", (j._last_tier, last_llm().get("verdict")), ("llm:set_theme", "live-failed"))
check("failed → shadow", LL.trust()["set_theme"]["state"], "shadow")
results.clear()

# typed requests think
j.surface = "typed"
f = j.llm.submit(SILVER, None, "typed")
f.result(10)
check("typed = thinking", SEEN[-1][1], True)
j.surface = "voice"

# dry run records nothing
rows = len(db.llm_log(1))
jd = JV.Orrin(cfg, dry_run=True, confirm_sync=lambda p: False)
jd.router, jd.llm.router, jd.brain, jd._learn = router, router, FakeBrain(), (lambda *a: None)
jd.llm.warm_up()
Cfg.over["orrinBrainShadow"] = True
jd.handle(SILVER, source="cli", confirm=lambda p: False)
jd.llm.flush()
check("dry run: nothing logged", len(db.llm_log(1)), rows)

# "Did you mean …?" answered no: on to Claude (this crashed in the route trace before 2026-11-15)
real_route = j.route_local
j.route_local = lambda text: R.Decision("ask", intent="weather.tomorrow", ask="Did you mean check tomorrow's weather, sir?",
                                       steps=[{"tool": "weather", "args": {}, "say": "x"}], text=R.clean(text))
n_claude = len(FakeBrain.asked)
check("declined ask → Claude, no crash", (say("do I need an umbrella for my walk"), j._last_tier, len(FakeBrain.asked)),
      ("Pardon?", "claude:haiku", n_claude + 1))
j.route_local = real_route

# voice first: two server slots, slot 0 only for a voice request Orrin waits on
check("two slots from /props", j.llm.slots, 2)
check("slot for a waited-on voice request", j.llm.slot_for("voice", True), 0)
check("shadow voice proposals use the other slot", j.llm.slot_for("voice", False), 1)
check("typed requests use the other slot", j.llm.slot_for("typed", True), 1)
one = LL.LocalTier(cfg, router=router, log=quiet)
check("a one-slot server: everything in slot 0", (one.slot_for("voice", True), one.slot_for("typed", False)), (0, 0))
THINK_S["s"] = 3.0
ft = j.llm.submit(SILVER, None, "typed")                   # a 3 s thinking request on slot 1
time.sleep(0.3)
t0 = time.monotonic()
pv = j.llm.submit(SILVER, None, "voice", urgent=True).result(10)
check("voice during a thinking request: not queued behind it", (time.monotonic() - t0 < 1.0, pv.ok), (True, True))
check("… while the thinking one still runs", ft.done(), False)
ft.result(10)
check("slots used", [x[1:] for x in ON_SLOT[-2:]], [(1, True), (0, False)])

# … and through Orrin: a typed request waiting on its thinking proposal gives the turn to a spoken one
with L.edit() as st:
    st["llm"]["set_theme"] = dict(LL._blank(), state="live", streak=2)
Cfg.over["orrinBrainShadow"] = False
THINK_S["s"] = 3.0
typed = {}


def typed_turn():
    t0 = time.monotonic()
    typed["reply"] = j.handle(SILVER, source="typed", confirm=lambda p: False)
    typed["tier"], typed["s"] = j._last_tier, time.monotonic() - t0


th = threading.Thread(target=typed_turn)
th.start()
time.sleep(0.4)                                            # it's waiting on its 3 s thinking proposal now
t0 = time.monotonic()
j.handle(SILVER, source="cli", confirm=lambda p: False)   # (not say(): that waits for every proposal to finish)
voice_s = time.monotonic() - t0
th.join(10)
check("spoken request: ran locally, fast", (j._last_tier, voice_s < 2.0), ("llm:set_theme", True))
check("typed one stopped waiting and went to Claude", (typed.get("tier"), typed.get("s", 9) < 2.0), ("claude:haiku", True))
THINK_S["s"] = 0.0
j.llm.flush()
Cfg.over["orrinBrainShadow"] = True

# a dead server: Claude only, no error
LL.URL = "http://127.0.0.1:9"
check("dead server: not ready", j.llm.ready(), False)
n_claude = len(FakeBrain.asked)
say(SILVER)
check("dead server: Claude answered", (j._last_tier, len(FakeBrain.asked)), ("claude:haiku", n_claude + 1))

# Claude asked something ("Pardon?"): the answer stays with Claude, which has the context
LL.URL = f"http://127.0.0.1:{srv.server_address[1]}"
say("tell me something odd")
check("Claude's question remembered", j.asked_at is not None, True)
check("its answer isn't sent to the model", j._local_model("The gold one.", D("claude:below-threshold")), (None, None))
j.asked_at -= C.CONTEXT_IDLE_S + 1
check("an old question doesn't hold the next words", j._local_model("The gold one.", D("claude:below-threshold"))[1] is not None, True)
j.llm.flush()
LL.URL = "http://127.0.0.1:9"

# CLI
import contextlib  # noqa: E402
import io  # noqa: E402
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    rc = LL.cli(["shadow", "report"])
check("report runs", (rc, "set_theme" in buf.getvalue(), "agree" in buf.getvalue()), (0, True, True))
with contextlib.redirect_stdout(io.StringIO()):
    check("shadow on", LL.cli(["shadow", "on"]), 0)
check("shadow on written", json.loads(C.HUD_SETTINGS.read_text())["orrinBrainShadow"], True)
with contextlib.redirect_stdout(io.StringIO()):
    check("bad command", LL.cli(["shadow", "maybe"]), 2)

# core/local_llm.py missing or broken (a clone without it once crashed text mode): Claude only, no crash
import argparse  # noqa: E402
import core  # noqa: E402
saved = sys.modules["core.local_llm"]
sys.modules["core.local_llm"] = None                  # any import of it now raises ImportError
del core.local_llm
try:
    jm = JV.Orrin(cfg, dry_run=True, confirm_sync=lambda p: False)
    check("tier missing: Orrin has no local tier", jm.llm, None)
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            JV.text_mode(argparse.Namespace(no_hud=True, confirm=None, dry_run=True, speak=False, text=[]))
        crashed = None
    except Exception as e:
        crashed = f"{type(e).__name__}: {e}"
    check("tier missing: text mode starts on Claude only", crashed, None)
finally:
    sys.modules["core.local_llm"] = saved
    core.local_llm = saved

srv.shutdown()
asyncio.run_coroutine_threadsafe(asyncio.sleep(0), j.loop).result(5)
shutil.rmtree(TMP, ignore_errors=True)
print(f"{'FAILED ' + str(len(FAILS)) if FAILS else 'all passed'}")
sys.exit(1 if FAILS else 0)
