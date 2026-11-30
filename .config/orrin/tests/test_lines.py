#!/usr/bin/env python3
"""Stock-line variants (core/lines.py, persona.style): enough variants, never the same twice running, facts
identical in every variant, each persona's manner (ORRIN's "sir" ration, SELENE without titles), templates
that only match what they should, the chime for a repeated confirmation, situational openers, confirmation
questions, the canonical compare, and the voice warm-up fitting the cache.
Run: python tests/test_lines.py"""
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path[:0] = [os.path.join(ROOT, "mcp"), ROOT]
TMP = Path(tempfile.mkdtemp(prefix="orrin-lines-test-"))
os.environ["XDG_STATE_HOME"] = str(TMP / "state")
os.environ["ORRIN_DB"] = str(TMP / "orrin.db")
from core import lines as L  # noqa: E402
from core import persona as P  # noqa: E402

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")


# the 25 most-said lines (Stage 0 counts): 3-5 variants each; every other group at least 2
TOP = ["not_heard", "very_good", "theme", "opening", "limit", "next", "time", "lights_mode", "resuming", "dimmed",
       "paused", "workspace", "welcome", "goodnight", "audio_out", "louder", "dj_off", "voice_volume", "right_away",
       "already_up", "dj_building", "moved", "removed", "done", "very_well"]
for g in L.GROUPS:
    lo, hi = (3, 5) if g["id"] in TOP else (2, 5)
    for who in ("orrin", "selene"):
        check(f"{g['id']} {who} count", lo <= len(g[who]) <= hi, True)
        check(f"{g['id']} {who} distinct", len(set(g[who])), len(g[who]))
check("top groups exist", [t for t in TOP if t not in L.BY_ID], [])

# no phrase under two keys (per persona; "X, sir." and "X." count as the same phrase)
for who in ("orrin", "selene"):
    owners = {}
    for g in L.GROUPS:
        for v in g[who]:
            owners.setdefault(re.sub(r",? sir\b", "", v).lower(), set()).add(g["id"])
    check(f"{who} no phrase under two keys", {v: sorted(ids) for v, ids in owners.items() if len(ids) > 1}, {})

# facts: every variant carries exactly the key's fields; errors keep their key words
fields = lambda s: sorted(re.findall(r"\{(\w+)\}", s))
for g in L.GROUPS:
    want = fields(g["keys"][0])
    for k in g["keys"]:
        check(f"{g['id']} alias fields {k!r}", fields(k), want)
    for who in ("orrin", "selene"):
        for v in g[who]:
            check(f"{g['id']} {who} fields {v!r}", fields(v), want)
for gid, word in [("limit", "limit"), ("noreply", "Claude"), ("auth", "Run claude to sign in again"), ("offline", "network"),
                  ("timeout", "stopped"), ("tools", "steps"), ("no_usage", "usage")]:
    for who in ("orrin", "selene"):
        check(f"{gid} {who} keeps '{word}'", [v for v in L.BY_ID[gid][who] if word not in v], [])

# manner: ORRIN no exclamation, "sir" at most once per line, in about one variant in three; SELENE no titles
orrin = [v for g in L.GROUPS for v in g["orrin"]]
check("orrin no exclamation", [v for v in orrin if "!" in v], [])
check("orrin sir once at most", [v for v in orrin if len(re.findall(r"\bsir\b", v)) > 1], [])
share = sum(bool(re.search(r"\bsir\b", v)) for v in orrin) / len(orrin)
check(f"orrin sir share {share:.2f} about a third", 0.25 <= share <= 0.5, True)
check("selene no titles", [v for g in L.GROUPS for v in g["selene"] if re.search(r"\b(sir|boss)\b", v, re.I)], [])
check("selene no exclamation", [v for g in L.GROUPS for v in g["selene"] if "!" in v], [])

# never the same variant twice running, for both personas (and a confirmation)
L.clock = lambda: T[0]
T = [1000.0]
L.now_hour = lambda: 14                  # daytime unless a check says otherwise (no night opener)
for line in ["Next track.", "Sorry sir, I didn't catch that.", "Aurum, sir.", "Workspace 3.", "Done, sir."]:
    for who in ("orrin", "selene"):
        L.reset(7)
        prev, seen, repeats = None, set(), 0
        for _ in range(40):
            T[0] += L.REPEAT3_S + 1          # past the sticky, chime and "third time" windows
            got = P.style(line, who)
            repeats += got == prev
            prev = got
            seen.add(got)
        check(f"no repeat {line!r} {who}", repeats, 0)
        check(f"all variants used {line!r} {who}", seen <= set(L.variants(line, who)) and len(seen) == len(L.variants(line, who)), True)

# one line reaches style() three times (log, HUD, speaker): the same pick each time, then a new one
L.reset(3)
a, b, c = P.style("Paused.", "orrin"), P.style("Paused.", "orrin"), P.style("Paused.", "orrin")
check("sticky within the window", a == b == c, True)
T[0] += L.STICKY_S + 1
check("new pick after the window", P.style("Paused.", "orrin") != a, True)

# templates: values kept, only the right lines match
L.reset(1)
check("theme value kept", all("MARK III" in v for v in L.variants("MARK III theme engaged.", "selene")), True)
check("theme canon", L.canon("Switching to IRON."), "IRON, sir.")
check("unknown 'X, sir.' isn't a theme", L.group_id("Closed, sir."), None)
check("DJ mode isn't a light mode", L.group_id("DJ mode, sir."), None)
check("light mode alias", L.canon("theme mode, sir."), "Lights on theme.")
check("lights mode capitalised", [v for v in L.variants("Lights on theme.", "orrin") if v[0].islower()], [])
check("time", L.group_id("It's 5:52, sir."), "time")
check("time value", all("5:52" in v for v in L.variants("It's 5:52, sir.", "selene")), True)
check("opening", L.canon("Opening Steam."), "Opening Steam.")
check("opening not a CS-server line", L.group_id("Opening the CS servers, sir."), None)
check("volume aliases", {L.canon(t) for t in ("Louder.", "Louder, sir.", "Volume up.")}, {"Louder."})
check("voice volume value", all("45" in v for v in L.variants("Is this better, sir? I'm at 45 percent.", "orrin")), True)
check("next aliases", {L.canon(t) for t in ("Next track.", "Skipping.", "Next track, sir.")}, {"Next track."})
check("Claude text untouched for orrin", P.style("The lab is due Friday, sir.", "orrin"), "The lab is due Friday, sir.")
check("persona.canon", P.canon("You're welcome, sir."), "You're welcome, sir.")
check("canon of other text", P.canon("Hello there."), "Hello there.")

# the chime: the same confirmation (same values) again within REPEAT_S; not answers, not other values
L.reset()
T[0] += 100
check("first louder is said", L.repeat("Louder, sir."), False)
T[0] += 5
check("second louder (other wording) is a chime", L.repeat("Volume up."), True)
T[0] += 5
check("third louder is a chime", L.repeat("Louder."), True)
T[0] += L.REPEAT_S + 1
check("louder later is said", L.repeat("Louder."), False)
check("other theme is said", (L.repeat("IRON, sir."), L.repeat("AURUM, sir.")), (False, False))
check("time answer never a chime", (L.repeat("It's 5:52, sir."), L.repeat("It's 5:52, sir.")), (False, False))
check("error never a chime", (L.repeat("I've hit the Claude usage limit, sir."),) * 1 + (L.repeat("I've hit the Claude usage limit, sir."),), (False, False))

# situational openers: night, a third time (spaced out), back after hours; one an hour at most
hour = [14]
L.now_hour = lambda: hour[0]
L.reset(5)
T[0] += 10
check("daytime: no opener", P.style("Dimmed.", "orrin") in L.variants("Dimmed.", "orrin"), True)
hour[0] = 1
T[0] += 30
night = P.style("Paused.", "selene")
check("night opener selene", night.startswith("The night is deep. "), True)
T[0] += 30
check("one per hour", P.style("Resuming.", "selene") in L.variants("Resuming.", "selene"), True)
hour[0] = 14
L.reset(5)
for i in range(3):
    T[0] += 60
    got = P.style("Workspace 2.", "orrin")
check("third time opener", got.startswith("Once more. "), True)
L.reset(5)
T[0] += L.QUIET_S + 10
back = P.style("Done, sir.", "orrin")
check("back after hours", back.startswith("Good to hear from you"), True)
check("opener 'sir' not twice", len(re.findall(r"\bsir\b", back)), min(1, len(re.findall(r"\bsir\b", back))))
L.reset(5)
hour[0] = 2
T[0] += 10
check("no opener on errors", P.style("Something went wrong on my end, sir.", "orrin") in
      L.variants("Something went wrong on my end, sir.", "orrin"), True)
check("no opener on answers", P.style("It's 2:10, sir.", "orrin") in L.variants("It's 2:10, sir.", "orrin"), True)
hour[0] = 14

# confirmation questions: the question itself never changes; the extra ("sir" / "Say the word.") about one
# time in three, never twice running
q = "Delete Lab 5 from your calendar, sir?"
for who, plain, extra in [("orrin", "Delete Lab 5 from your calendar?", q),
                          ("selene", "Delete Lab 5 from your calendar?", "Delete Lab 5 from your calendar? Say the word.")]:
    L.reset(2)
    outs = []
    for _ in range(600):
        T[0] += 10
        outs.append(P.style(q, who))
    check(f"{who} confirm forms", set(outs), {plain, extra})
    check(f"{who} confirm extra never twice running", any(a == b == extra for a, b in zip(outs, outs[1:])), False)
    share = outs.count(extra) / len(outs)
    check(f"{who} confirm extra share {share:.2f} about a third", 0.28 <= share <= 0.39, True)
check("selene wh-question plain", {P.style("Which window, sir?", "selene") for _ in range(3)}, {"Which window?"})
check("two sentences aren't a confirmation", P.style("Done. Shall I, sir?", "orrin"), "Done. Shall I, sir?")

# skins rename the personas, never the lines: style() only knows orrin / selene
check("legacy id", P.style("Done, sir.", P.norm("friday")) in L.variants("Done, sir.", "selene"), True)

# voice: the warm-up renders every variant of the stock phrases for both personas and fits the cache
from core import voice as V  # noqa: E402
warm = [v for who in V.WARM_PERSONAS for c in V.COMMON for v in L.variants(c, who)]
check("warm-up has every variant", len(warm) > 2 * len(V.COMMON), True)
check("warm-up fits the cache with room", len(warm) * 4 <= V.CACHE_MAX_FILES, True)
check("cache raised", V.CACHE_MAX_FILES, 800)

# voice: a repeated confirmation plays the ack chime instead of words
chimes = []


class FakeVoice:
    cfg = {}

    def params(self, who):
        return ("x", {}, 1.0, 0.0)

    def chime(self, kind="listen", who=None):
        chimes.append((kind, who))


u = V.Utterance.__new__(V.Utterance)
u.v, u.who, u.params, u.live = FakeVoice(), "orrin", None, False
u.texts = __import__("queue").Queue()
u.chars = u.n_added = 0
L.reset()
T[0] += 100
u.add("Next track.")
T[0] += 3
u.add("Skipping.")
check("first said, second chimed", (u.texts.qsize(), chimes), (1, [("ack", "orrin")]))
check("ack chime is short", len(V.chime_audio("ack", "selene")) < len(V.chime_audio("listen", "selene")), True)

# per-skin variants: ALCHEMOS' combat mode is the athanor; any other skin (LEGACY) keeps "combat mode"
L.reset(seed=7)
for who in ("orrin", "selene"):
    al = {L.pick("Combat mode on, sir.", who, "alchemos") for _ in range(6)}
    check(f"{who}: ALCHEMOS combat on says the athanor or the fire", all(re.search(r"athanor|fire|[Kk]indled", x) for x in al), True)
    check(f"{who}: ALCHEMOS never says combat mode", any("ombat" in x for x in al), False)
    lg = {L.pick("Combat mode off, sir.", who, "legacy") for _ in range(6)}
    check(f"{who}: LEGACY keeps the plain combat lines", lg <= {L._cap(v) for v in L.BY_ID["combat_off"][who]}, True)
    check(f"{who}: no athanor in LEGACY", any("thanor" in x for x in lg), False)
L.reset()
asked = []
L.pick("Next track.", "orrin", lambda: asked.append(1) or "alchemos")
check("the skin is asked only for groups with skin variants", asked, [])
L.pick("Combat mode on, sir.", "orrin", lambda: asked.append(1) or "alchemos")
check("…and for those it is", asked, [1])
check("skinned label ALCHEMOS", L.skinned("PAUSED · COMBAT MODE", "alchemos"), "PAUSED · THE ATHANOR IS LIT")
check("skinned label LEGACY", L.skinned("PAUSED · COMBAT MODE", "legacy"), "PAUSED · COMBAT MODE")
check("skinned tool label", (L.skinned("COMBAT → ON", "alchemos"), L.skinned("COMBAT → OFF", "alchemos")), ("ATHANOR → KINDLE", "ATHANOR → BANK"))
check("skinned leaves other text alone", L.skinned("Next track.", "alchemos"), "Next track.")
check("variants per skin", any("thanor" in v for v in L.variants("Combat mode on, sir.", "selene", "alchemos")), True)
check("variants default unchanged", L.variants("Combat mode on, sir.", "selene"), ["Combat mode on.", "Combat mode, then.", "Engaged."])
check("no 'burn' in any athanor line", any("burn" in v.lower() for g in L.GROUPS for sk in g["skins"].values() for vs in sk.values() for v in vs), False)

if FAILS:
    print(f"FAILS: {len(FAILS)}")
    sys.exit(1)
print("ok: lines")
