"""
Hearing: where a command starts and ends, and what it says. Tuned on recordings
of Trevor at the desk (`orrin --record`, 2026-10-25):

- The wake word fires 0.3-0.6 s after "Jarvis", so in one breath ("hey Jarvis
  dim the lights") the first command word has already gone by. The command
  therefore starts from the audio *before* the wake word fired (PRE_ROLL_S);
  whisper hears "Hey Jarvis, dim the lights" and strip_wake() drops the greeting.
- Silero VAD keeps state between calls: it's reset and primed on that pre-roll,
  and fed whole 40 ms frames (480-sample frames left a ragged remainder and
  scored real speech under the old 0.5 threshold).
- whisper retried low-confidence audio at higher temperatures (1.1-1.7 s instead of
  0.3 s); temperature 0 only, plus a vocabulary prompt, is faster and more accurate.
"""
import contextlib
import difflib
import fcntl
import json
import re
import time

import numpy as np

from . import config as C

RATE = 16000
CHUNK = 1280                # 80 ms, what pw-record delivers per read
PRE_ROLL_S = 1.6            # audio before the wake word that the command keeps
VAD_FRAME = 640             # 40 ms; two per chunk
VAD_THRESHOLD = 0.45        # Silero speech probability
SILENCE_END_S = 0.56        # pause that ends a command (longest mid-command pause measured: 0.40 s;
                            # replaying every recording, 0.56 s cut nothing that 1.0 s kept)
SPECULATE_S = 0.24          # start transcribing after this much silence; used if the command did end
LIVE_TAIL_S = 0.32          # speech this close to the wake word = the command is already under way
MAX_COMMAND_S = 10.0

VOCAB = ("Hey Jarvis. Hey Friday. AlchemOS, Orrin, Selene, AURUM, ARGENT, VERDIGRIS, STARK, MARK III, VIBRANIUM, Govee, Proton VPN, UW CS, workspace, monitor, Spotify, Claude, brighten, "
         "timer, lights, theme.")

# "Hey Jarvis" as whisper hears it from across the desk: "Hey Joris", "Hey Joe, visit",
# "Hey, Jockfuss", "A Jarvis", "Oh Jarvis", "Jarvis,".
_GREET = r"(?:hey|hay|hi|a|oh|ok|okay|yo|hello)"
_NAME = r"(?:jarvis|jarvi|jervis|javis|jarvus|joris|jarv\w*)"                          # alone
_FUZZY = rf"(?:{_NAME}|j\w{{2,6}}s|joe\W{{0,2}}(?:vis|fuss)\w*|john)"                 # after a greeting
# "Hey Friday" (FRIDAY's wake word): only after a real greeting, or alone with a comma ("Friday, switch to
# Jarvis"), because Friday is also a day he says all the time ("what's due on a Friday", "oh Friday's busy").
_FGREET = r"(?:hey|hay|hi|okay|ok|yo|hello)"
_SELENE = r"(?:friday|fri day|fryday|frida|fridey)"
# "Hey Orrin" / "Hey Selene" (the ALCHEMOS names' wake words, tools/wakeword/): the same rule as Friday,
# with how whisper may spell them ("Hey Oren", "Hey Erin", "Hey Celine", "Hey Selena").
_SKIN = r"(?:orrin|orin|oren|orren|oran|erin|aaron|selene|selena|celine|selina|seline|celene|saleen|selenie)"
_NAMED = rf"(?:{_SELENE}|{_SKIN})"
WAKE_PREFIX = re.compile(rf"^\W*(?:(?:{_GREET}\W+)+{_FUZZY}|{_NAME}|(?:{_FGREET}\W+)+{_NAMED}|{_NAMED}(?=\s*,))\b\W*", re.I)


WAKE_INSIDE = re.compile(rf"\b(?:(?:{_GREET}\W+)+{_FUZZY}|(?:{_FGREET}\W+)+{_NAMED})\b\W*", re.I)


def strip_wake(text, anywhere=False):
    """'Hey Joe, visit volume up.' → 'volume up.'; just 'Hey Jarvis' → ''.
    Also cuts whatever came before a "hey Jarvis" in the first few words (the pre-roll
    can catch the end of something else); anywhere=True cuts up to the last one at all,
    for an interruption, whose pre-roll holds Jarvis's own voice."""
    t = text.strip()
    hits = list(WAKE_INSIDE.finditer(t))
    if hits:
        last = hits[-1] if anywhere else next((h for h in hits if len(t[:h.start()].split()) <= 6), None)
        if last:
            t = t[last.end():]
    for _ in range(3):              # "Hey Jarvis. Hey Jarvis, pause."
        m = WAKE_PREFIX.match(t)
        if not m:
            break
        t = t[m.end():]
    return t.strip()


_VOCAB_WORDS = [w for w in re.findall(r"[a-z]+", VOCAB.lower()) if w not in ("hey", "orrin", "selene", "jarvis", "friday")]


def _echoes_prompt(text):
    """On noise, whisper can recite its prompt. Three prompt words in prompt order = an echo."""
    words = re.findall(r"[a-z]+", text.lower())
    pairs = set(zip(_VOCAB_WORDS, _VOCAB_WORDS[1:], _VOCAB_WORDS[2:]))
    if len(words) >= 3 and all(w in _VOCAB_WORDS for w in words):
        return True
    return any(t in pairs for t in zip(words, words[1:], words[2:])) or (
        len(words) == 1 and words[0] in _VOCAB_WORDS and words[0] not in ("timer", "lights", "theme", "spotify", "monitor", "claude", "brighten"))


_IRONISH = r"(?:item|iren|irin|irene|iran|irons|i run|i ran)"
_THEMES = r"(?:mark (?:iii|3|three)|aurum|argent|archen|iron|verdigris|mercury|lead|solar|arctic|matrix|stark|vibranium)"

# What base.en keeps getting wrong at the desk (orrin.log, 2026-10-25), fixed after the
# fact: only in contexts where the misheard word can't be meant ("cloudy" weather is safe).
CORRECTIONS = [
    (r"\b(?:cloud|clouds|cloud's|clogged|clawed|claw|clod|clot|clawd|claud|clyde)\b(?=\s+(?:usage|use|limits?|plan|code|model|sonnet|haiku|opus)\b)", "Claude"),
    (r"\b(?:ask|tell|open|use)\s+(?:cloud|clogged|clawed|claw|clod)\b", lambda m: m.group(0).split()[0] + " Claude"),
    (r"\bhow much (?:more )?(?:cloud|clod|claw)\b", lambda m: m.group(0).rsplit(" ", 1)[0] + " Claude"),
    (r"\b(?:break|brake|bright|brite)(?:en|in|ing)?(?: in| up)? (?=(?:the |my )?(?:lights?|strip|leds?)\b)", "brighten "),
    (r"\bmake (it|them|the lights?|the strip) (?:break|brake|bright|brite)(?:er)?\b", r"make \1 brighter"),
    (r"^(?:bright|brighter|brite|break|brake)[.!]?$", "brighten the lights"),
    (r"\b(?:cmeo|cmo|cpo|cpu's|see pee you|c p u)\b(?=\s+(?:temp|temperature|usage|load))", "CPU"),
    (r"\bmy attempts\b", "my temps"),
    # The mishearings that came back in a month of real use (trace.log, 2026-10-25 to 11-16), each only where
    # the heard word can't be meant: "Iron" as item / Iren / Irin next to "theme" (5 times), "theme" as
    # Dean / scene before a theme's name (3), "Argent" as Archen, "suspend" as suspense / fend before
    # the system, "Discord" as disk care, "a jacket" as "jack it".
    (rf"\b(theme(?:,| of| to| as)?\s+){_IRONISH}\b", r"\1Iron"),
    (rf"\b{_IRONISH}(,?\s+theme)\b", r"Iron\1"),
    (rf"\b(?:dean|deen|scene)\b,?\s+(?={_THEMES}\b)", "theme "),
    (r"\b(theme,?\s+)(?:archen|archon|argen|argon)\b", r"\1Argent"),
    (r"\bsuspense(?=\s+(?:the\s+)?(?:system|computer|laptop|machine|alchemos)\b)", "suspend"),
    (r"^(?:this is\s+)?fend(?=\s+(?:the\s+)?(?:system|computer|laptop|alchemos)\b)", "Suspend"),
    (r"\bdisk\s?care(?:\s+report)?\b", "Discord"),
    (r"\bneed (?:to |a )?jack it\b(?=\s*(?:today|tonight|tomorrow|later|now|for\b|[.?!,]|$))", "need a jacket"),
]


def correct(text):
    """'how much cloud usage' → 'how much Claude usage'; 'break in the lights' → 'brighten the lights';
    then the mishearings learned from corrections (active ones only, in their context only)."""
    t = text
    for pat, rep in CORRECTIONS:
        t = re.sub(pat, rep, t, flags=re.I)
    for pat, rep in _learned_rules():
        t = pat.sub(rep, t)
    return t


# ── mishearings learned from corrections ─────────────────────────────────────────────────────────────
# "Theme, Iren." then "no, theme Iron": the pair (heard "iren", meant "iron", the word before "theme",
# the word after "") is stored in the data dir next to learned_intents.json (untracked). After the same
# pair has been confirmed CONFIRMS times, correct() applies it, and only between the same neighbours.
# `orrin hearing list | review | forget <id> | reset`.
CONFIRMS = 2
MAX_SPAN = 3                 # words on either side of a pair
MAX_PAIRS = 200
VERSION = 1
_WORD = re.compile(r"[a-z0-9']+")
_cache = {"mtime": None, "rules": []}


def store_path():
    return C.DATA_DIR / "heard_pairs.json"         # looked up each time: tests point DATA_DIR elsewhere


def _empty():
    return {"version": VERSION, "next_id": 1, "pairs": {}}


def read_store():
    try:
        d = json.loads(store_path().read_text())
        return d if isinstance(d, dict) and d.get("version") == VERSION else _empty()
    except (OSError, ValueError):
        return _empty()


@contextlib.contextmanager
def _locked():
    p = store_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    with open(p.with_suffix(".lock"), "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        d = read_store()
        yield d
        tmp = p.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(d, indent=1, ensure_ascii=False) + "\n")
        tmp.replace(p)


def _words(text):
    return _WORD.findall(str(text or "").lower())


def pair_of(heard, meant):
    """The words that differ between what was heard and what was meant, with the heard words' neighbours:
    ("theme iren", "theme iron") → ("iren", "iron", "theme", ""). None unless it's one short swap."""
    a, b = _words(heard), _words(meant)
    ops = [o for o in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes() if o[0] != "equal"]
    if len(ops) != 1 or ops[0][0] != "replace":
        return None
    _, i1, i2, j1, j2 = ops[0]
    if i2 - i1 > MAX_SPAN or j2 - j1 > MAX_SPAN:
        return None
    h, m = " ".join(a[i1:i2]), " ".join(b[j1:j2])
    if h.replace("'", "") == m.replace("'", ""):
        return None
    return h, m, a[i1 - 1] if i1 else "", a[i2] if i2 < len(a) else ""


def learn(heard, meant, now=None):
    """A correction showed `heard` was a mishearing of `meant` → the stored pair (one more confirmation),
    or None if the difference isn't a short word swap."""
    p = pair_of(heard, meant)
    if not p:
        return None
    h, m, before, after = p
    now = now or time.time()
    with _locked() as d:
        hit = next((r for r in d["pairs"].values()
                    if (r["heard"], r["meant"], r["before"], r["after"]) == (h, m, before, after)), None)
        if hit:
            hit["confirmed"] += 1
            hit["last"] = now
        else:
            if len(d["pairs"]) >= MAX_PAIRS:          # the stalest unconfirmed one makes room
                old = min(d["pairs"].values(), key=lambda r: (r["confirmed"] >= CONFIRMS, r["last"]))
                del d["pairs"][str(old["id"])]
            rid = d["next_id"]
            d["next_id"] += 1
            hit = {"id": rid, "heard": h, "meant": m, "before": before, "after": after,
                   "confirmed": 1, "first": now, "last": now}
            d["pairs"][str(rid)] = hit
        return dict(hit)


def _rule(r):
    """An active pair → (regex, replacement): the heard words, only between the same neighbours."""
    heard = r"\W+".join(map(re.escape, r["heard"].split()))
    pre = rf"(?P<pre>\b{re.escape(r['before'])}\W+)" if r["before"] else r"(?P<pre>^\W*)"
    post = rf"(?=\W+{re.escape(r['after'])}\b)" if r["after"] else r"(?=\W*$)"
    return re.compile(pre + rf"\b{heard}\b" + post, re.I), lambda m, w=r["meant"]: m.group("pre") + w


def _learned_rules():
    try:
        mt = store_path().stat().st_mtime_ns
    except OSError:
        return []
    if mt != _cache["mtime"]:
        _cache["rules"] = [_rule(r) for r in read_store()["pairs"].values() if r["confirmed"] >= CONFIRMS]
        _cache["mtime"] = mt
    return _cache["rules"]


def review():
    return sorted(read_store()["pairs"].values(), key=lambda r: r["id"])


def forget(rid):
    with _locked() as d:
        return d["pairs"].pop(str(rid).lstrip("#"), None)


def reset():
    with _locked() as d:
        n = len(d["pairs"])
        d["pairs"] = {}
        return n


USAGE = """usage: orrin hearing list|review [--json]     mishearings learned from corrections (active after {n} confirmations)
       orrin hearing forget <id> [<id> …]
       orrin hearing reset [--yes]""".format(n=CONFIRMS)


def cli(argv):
    import sys
    cmd = argv[0] if argv else "review"
    if cmd in ("review", "list"):
        rows = review()
        if "--json" in argv:
            print(json.dumps(rows))
            return 0
        if not rows:
            print("Nothing learned yet.")
        for r in rows:
            ctx = f"{r['before'] or '^'} _ {r['after'] or '$'}"
            state = "active" if r["confirmed"] >= CONFIRMS else f"{r['confirmed']}/{CONFIRMS}"
            print(f"{r['id']:>4}  {state:<7} \"{r['heard']}\" → \"{r['meant']}\"  in: {ctx}  "
                  f"last {time.strftime('%m-%d %H:%M', time.localtime(r['last']))}")
        return 0
    if cmd in ("forget", "remove") and len(argv) > 1:
        gone = [r for r in map(forget, argv[1:]) if r]
        print(f"Forgot {len(gone)}: " + ", ".join(f'"{r["heard"]}" → "{r["meant"]}"' for r in gone) if gone else "No such id.")
        return 0 if gone else 1
    if cmd == "reset":
        if "--yes" not in argv and sys.stdin.isatty() and input("Forget every learned mishearing? [y/N] ").lower() != "y":
            return 1
        print(f"Forgot {reset()} learned mishearings.")
        return 0
    print(USAGE)
    return 2


class Endpointer:
    """Feed 80 ms chunks; tells when the command has ended.

    pre: chunks from just before the wake word. They prime the VAD and are kept
    (they hold the start of a one-breath command); speech right at the end of them
    means the command is already under way."""

    def __init__(self, vad, no_speech_s, pre=(), threshold=VAD_THRESHOLD, silence_s=SILENCE_END_S):
        self.vad = vad
        self.threshold = threshold
        self.silence_s = silence_s
        self.no_speech_s = no_speech_s
        self.frames, self.probs = [], []
        self.speech = False
        self.silent = 0.0
        self.elapsed = 0.0           # since the wake word
        self.first = self.last = None
        self.step = CHUNK / RATE
        vad.reset_states()
        pre = list(pre)[-int(PRE_ROLL_S * RATE / CHUNK):]
        tail = int(LIVE_TAIL_S * RATE / CHUNK)
        for i, c in enumerate(pre):
            p = self.prob(c)
            self.frames.append(c)
            if p > threshold and i >= len(pre) - tail:
                self.speech, self.first, self.last = True, len(self.frames) - 1, len(self.frames)
        self.n_pre = len(pre)

    def prob(self, chunk):
        return float(max(self.vad.predict(chunk[i:i + VAD_FRAME], VAD_FRAME)
                         for i in range(0, len(chunk) - VAD_FRAME + 1, VAD_FRAME)))

    def feed(self, chunk):
        """→ None while listening, else why it stopped: silence | no-speech | max-length."""
        self.frames.append(chunk)
        self.elapsed += self.step
        p = self.prob(chunk)
        self.probs.append(p)
        if p > self.threshold:
            if not self.speech:
                self.first = len(self.frames) - 1
            self.speech, self.silent, self.last = True, 0.0, len(self.frames)
            self.speech_end = time.monotonic()
        else:
            self.silent += self.step
        if self.speech and self.silent >= self.silence_s:
            return "silence"
        if not self.speech and self.elapsed >= self.no_speech_s:
            return "no-speech"
        if self.elapsed >= MAX_COMMAND_S + (0 if self.speech else self.no_speech_s):
            return "max-length"
        return None

    def audio(self):
        return np.concatenate(self.frames) if self.frames else np.zeros(0, np.int16)


class STT:
    """faster-whisper with Trevor's vocabulary. transcribe(float32 audio) → (text, info dict).

    speculate(audio) starts a transcription in the background while the endpointer is
    still waiting out the silence; if no more speech comes, that result is used
    (it differs only by trailing silence), which takes whisper's ~0.3 s off the wait."""

    def __init__(self, model):
        from concurrent.futures import ThreadPoolExecutor
        from faster_whisper import WhisperModel
        self.name = model
        self.model = WhisperModel(model, device="cpu", compute_type="int8")
        self.pool = ThreadPoolExecutor(max_workers=1)

    def speculate(self, audio):
        return self.pool.submit(self.transcribe, audio)

    def transcribe(self, audio):
        t0 = time.monotonic()
        segments, _ = self.model.transcribe(audio, language="en", beam_size=1, temperature=0,
                                            initial_prompt=VOCAB, without_timestamps=True,
                                            condition_on_previous_text=False, max_new_tokens=60)
        segments = list(segments)
        text = " ".join(s.text for s in segments).strip()
        info = {"ms": int((time.monotonic() - t0) * 1000),
                "logprob": round(min((s.avg_logprob for s in segments), default=0), 2),
                "no_speech": round(max((s.no_speech_prob for s in segments), default=0), 2)}
        # music / noise: whisper invents a line ("and we'll be right back") with low confidence
        if text and info["no_speech"] > 0.6 and info["logprob"] < -0.9:
            info["dropped"] = text
            text = ""
        if _echoes_prompt(text):
            info["dropped"] = text      # echoed the prompt back ("STARK, VIBRANIUM, Govee, …")
            text = ""
        return text, info
