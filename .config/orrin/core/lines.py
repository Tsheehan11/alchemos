"""
Fixed spoken lines in each persona's manner, with variants so the same line isn't said the same way
every time. Call sites keep passing the canonical text ("Next track.", f"Opening {name}.", the
ERRORS strings); persona.style() asks pick() for a variant on the way to the speaker, the HUD and the
stored conversation.

  GROUPS    one entry per line: its canonical key(s), the variants for ORRIN and SELENE, and its kind.
            A key may be a template ("Opening {app}."): it matches the formatted text and the variants
            get the same values, so facts (names, numbers, times) are identical in every variant.
            A group's other keys are aliases: the same line in other words (intents.json's `say` lists).
  kind      ack     an action's confirmation: the same one again within REPEAT_S is the chime only
                    (repeat(), core/voice.py), and it may carry a situational opener
            social  thanks / goodnight / "very good": situational openers allowed, never a chime
            info    an answer (the time): always said in full, no opener
            error   never an opener; the facts are the same in every variant

Picking: never the variant used last time for that group and persona. One spoken line reaches style()
three times (conversation log, HUD, speaker) within a second, so the same text for the same persona
gets the same pick for STICKY_S: the HUD shows what is said.

Situational openers (situation()): after midnight, the same request a third time in REPEAT3_S, the
first exchange after QUIET_S of silence. At most one per SITUATION_EVERY_S.

ORRIN: "sir" in about one variant in three, never twice in a line, no exclamation marks.
SELENE: no titles at all, fewest words, facts plain.
"""
import random
import re
import sys
import threading
import time

STICKY_S = 3.0           # the same text for the same persona within this → the same pick (log, HUD, speaker)
REPEAT_S = 20.0          # an ack said again within this → the chime only
REPEAT3_S = 300.0        # the third time within this → "Once more."
QUIET_S = 4 * 3600       # nothing said for this long → a greeting opener
SITUATION_EVERY_S = 3600 # at most one situational opener per hour
NIGHT = (0, 5)           # after midnight, before five

# fields a template can hold; a value must match its pattern (and theme / mode a known name)
FIELDS = {"theme": r"[A-Za-z][A-Za-z0-9 ]{1,24}?", "app": r"[^.,]{1,40}?", "time": r"\d{1,2}:\d{2}",
          "n": r"\d{1,3}", "p": r"\d{1,3}", "mode": r"[A-Za-z]+", "device": r"[^,]{1,60}?"}
LIGHT_MODES = {"auto", "music", "theme"}
BUILTIN_THEMES = {"AURUM", "ARGENT", "IRON", "VERDIGRIS", "MERCURY", "LEAD",
                  "SOLAR", "ARCTIC", "MARK III", "MATRIX", "STARK", "VIBRANIUM"}

G = lambda gid, kind, keys, orrin, selene: {"id": gid, "kind": kind, "keys": keys, "orrin": orrin, "selene": selene}

GROUPS = [
    # ── the most-said lines (Stage 0 counts, 30 days) ──
    G("not_heard", "error", ["Sorry sir, I didn't catch that."],
      ["Sorry sir, I didn't catch that.", "I'm afraid that escaped me, sir.", "I didn't quite hear that.", "Once more, if you would."],
      ["I didn't catch that.", "Say it again?", "Once more?", "The words slipped past me."]),
    G("very_good", "social", ["Very good, sir."],
      ["Very good, sir.", "Very good.", "Excellent.", "Of course."],
      ["Good.", "So be it.", "As you like.", "Gladly so."]),
    G("theme", "ack", ["{theme}, sir.", "{theme} theme engaged.", "Switching to {theme}."],
      ["{theme}, sir.", "{theme} it is.", "{theme} theme engaged.", "The {theme} theme."],
      ["{theme}.", "{theme}, then.", "Now {theme}."]),
    G("opening", "ack", ["Opening {app}."],
      ["Opening {app}.", "{app}, coming up.", "Opening {app}, sir.", "{app} is on its way."],
      ["{app}.", "Opening {app}.", "{app}, waking."]),
    G("limit", "error", ["I've hit the Claude usage limit, sir."],
      ["I've hit the Claude usage limit, sir.", "The Claude usage limit is spent, I'm afraid.", "I've reached the Claude usage limit."],
      ["The Claude usage limit is reached.", "Claude's limit is spent for now.", "The Claude limit is reached. I must wait."]),
    G("next", "ack", ["Next track.", "Skipping.", "Next track, sir."],
      ["Next track.", "Skipping.", "Next one, sir.", "Moving on."],
      ["Next.", "Onward.", "Another."]),
    G("time", "info", ["It's {time}, sir."],
      ["It's {time}, sir.", "It's {time}.", "{time}.", "The time is {time}."],
      ["{time}.", "It's {time}.", "The hour is {time}."]),
    G("lights_mode", "ack", ["Lights on {mode}.", "{mode} mode, sir."],
      ["Lights on {mode}.", "Lights to {mode}, sir.", "{mode} mode for the lights."],
      ["Lights on {mode}.", "Lights to {mode}.", "{mode}, for the lights."]),
    G("resuming", "ack", ["Resuming.", "Resuming, sir.", "Playing."],
      ["Resuming.", "Carrying on.", "Resuming, sir.", "Back to it."],
      ["Playing.", "It plays on.", "Resuming."]),
    G("dimmed", "ack", ["Dimmed."],
      ["Dimmed.", "Lights down.", "Lowered, sir.", "A little dimmer."],
      ["Dimmer now.", "Softer.", "Dimmed."]),
    G("paused", "ack", ["Paused.", "Paused, sir."],
      ["Paused.", "Paused, sir.", "On hold.", "Holding there."],
      ["Paused.", "Still now.", "Held."]),
    G("workspace", "ack", ["Workspace {n}.", "Workspace {n}, sir."],
      ["Workspace {n}.", "Workspace {n}, sir.", "Over to {n}.", "On {n}."],
      ["{n}.", "Workspace {n}.", "Now {n}."]),
    G("welcome", "social", ["You're welcome, sir."],
      ["You're welcome, sir.", "My pleasure.", "Not at all.", "Any time, sir."],
      ["Always.", "A pleasure.", "Gladly."]),
    G("goodnight", "social", ["Goodnight, sir."],
      ["Goodnight, sir.", "Goodnight.", "Sleep well, sir.", "Until later."],
      ["Goodnight.", "Rest now.", "Sleep."]),
    G("audio_out", "ack", ["Audio's on {device}, sir."],
      ["Audio's on {device}, sir.", "Sound is on {device}.", "Switched to {device}."],
      ["Sound is on {device}.", "Sound moves to {device}.", "Now {device}."]),
    G("louder", "ack", ["Louder.", "Louder, sir.", "Volume up."],
      ["Louder.", "Volume up.", "Up a notch, sir.", "A touch louder."],
      ["Louder.", "Up.", "A little more."]),
    G("quieter", "ack", ["Quieter, sir.", "Volume down."],
      ["Quieter, sir.", "Volume down.", "Down a notch.", "A touch quieter."],
      ["Quieter.", "Softer now.", "Down."]),
    G("dj_off", "ack", ["DJ mode off, sir."],
      ["DJ mode off, sir.", "DJ mode off.", "The DJ is off duty."],
      ["DJ mode off.", "The DJ rests.", "No more DJ."]),
    G("voice_volume", "ack", ["{p} percent, sir. How's this?", "Is this better, sir? I'm at {p} percent.", "Speaking at {p} percent, sir."],
      ["{p} percent, sir. How's this?", "Is this better, sir? I'm at {p} percent.", "{p} percent. Better?", "Speaking at {p} percent."],
      ["{p} percent. Better?", "I'm at {p} percent.", "{p} percent. Is this right?"]),
    G("right_away", "ack", ["Right away, sir."],
      ["Right away, sir.", "Right away.", "At once.", "Certainly."],
      ["Of course.", "At once.", "Yes."]),
    G("already_up", "ack", ["It's already up, sir."],
      ["It's already up, sir.", "Already open.", "That's already running."],
      ["Already open.", "It's already here.", "Already awake."]),
    G("dj_building", "ack", ["Putting a set together, sir."],
      ["Putting a set together, sir.", "Assembling a set.", "Building a set now.", "A set, coming up."],
      ["A set is coming.", "Gathering a set.", "Weaving a set."]),
    G("moved", "ack", ["Moved.", "Moved, sir."],
      ["Moved.", "Moved, sir.", "Relocated.", "There we are."],
      ["Moved.", "In place.", "It's moved."]),
    G("moved_ws", "ack", ["Moved to {n}.", "Moved to workspace {n}.", "On workspace {n}, sir."],
      ["Moved to workspace {n}.", "On workspace {n}, sir.", "Sent to {n}."],
      ["On {n} now.", "Moved to {n}.", "Workspace {n}, now."]),
    G("removed", "ack", ["Removed.", "Removed, sir.", "Cleared."],
      ["Removed.", "Gone, sir.", "Taken away."],
      ["Gone.", "Removed.", "Away."]),
    G("done", "ack", ["Done, sir."],
      ["Done, sir.", "Done.", "That's done.", "Taken care of."],
      ["Done.", "It's so.", "There."]),
    G("very_well", "social", ["Very well, sir."],
      ["Very well, sir.", "Very well.", "As you wish.", "I'll leave it."],
      ["Very well.", "Let it be.", "Then I won't."]),
    # ── the rest of the stock lines (core/voice.py COMMON, core/brain.py ERRORS, core/dj.py) ──
    G("timer_done", "info", ["Your timer is done, sir."],
      ["Your timer is done, sir.", "That's your timer."],
      ["Your timer is done.", "The timer has run out."]),
    G("nothing_playing", "info", ["Nothing's playing, sir."],
      ["Nothing's playing, sir.", "Nothing is playing."],
      ["Nothing is playing.", "All is quiet."]),
    G("offline", "error", ["I'm having trouble reaching the network, sir."],
      ["I'm having trouble reaching the network, sir.", "I can't reach the network just now."],
      ["I can't reach the network.", "The network is silent."]),
    G("noreply", "error", ["Claude isn't answering, sir. I'm reconnecting."],
      ["Claude isn't answering, sir. I'm reconnecting.", "That has not gone to plan. Claude isn't answering. I'm reconnecting."],
      ["Claude isn't answering. I'm reconnecting.", "The line to Claude is quiet. I'm trying again."]),
    G("timeout", "error", ["That took too long, sir. I've stopped."],
      ["That took too long, sir. I've stopped.", "That took too long. I've stopped it."],
      ["That took too long. I've stopped.", "Too long. I've stopped."]),
    G("auth", "error", ["My Claude login has lapsed, sir. Run claude to sign in again."],
      ["My Claude login has lapsed, sir. Run claude to sign in again.", "My Claude login has lapsed. Run claude to sign in again."],
      ["My Claude login has lapsed. Run claude to sign in again.", "My Claude login is gone. Run claude to sign in again."]),
    G("failed", "error", ["Something went wrong on my end, sir."],
      ["Something went wrong on my end, sir.", "That has not gone to plan."],
      ["Something went wrong on my side.", "Something went astray on my side."]),
    G("tools", "error", ["That needed more steps than I'm allowed, sir."],
      ["That needed more steps than I'm allowed, sir.", "That needs more steps than I'm allowed."],
      ["That needs more steps than I'm allowed.", "Too many steps for me."]),
    G("no_usage", "error", ["Claude didn't report my usage just now, sir."],
      ["Claude didn't report my usage just now, sir.", "Claude hasn't reported my usage just now."],
      ["Claude didn't report the usage just now.", "No usage report from Claude yet."]),
    G("dj_wasnt_on", "info", ["DJ mode wasn't on, sir.", "DJ mode isn't on, sir."],
      ["DJ mode wasn't on, sir.", "The DJ wasn't on."],
      ["DJ mode wasn't on.", "The DJ was already resting."]),
    G("dj_keep", "ack", ["Keeping this vibe, sir."],
      ["Keeping this vibe, sir.", "Keeping this mood."],
      ["Keeping this mood.", "This mood stays."]),
    G("dj_more", "ack", ["More like this, sir."],
      ["More like this, sir.", "More in this vein."],
      ["More like this.", "More of this."]),
    G("dj_less", "ack", ["Changing it up, sir."],
      ["Changing it up, sir.", "Something different, then."],
      ["Something different, then.", "A new current."]),
    G("dj_quiet", "ack", ["I'll keep quiet between tracks, sir."],
      ["I'll keep quiet between tracks, sir.", "Quiet between tracks, then."],
      ["I'll stay quiet between tracks.", "Silence between tracks."]),
    G("dj_rare", "ack", ["Only the odd word between tracks, sir."],
      ["Only the odd word between tracks, sir.", "Just the odd word between tracks."],
      ["Only a word now and then between tracks.", "A word, now and then."]),
    G("dj_chatty", "ack", ["I'll chime in more often, sir."],
      ["I'll chime in more often, sir.", "I'll speak up more between tracks."],
      ["I'll speak a little more between tracks.", "More words between tracks."]),
    G("dj_nothing_to_save", "info", ["There's no set playing to save, sir."],
      ["There's no set playing to save, sir.", "No set is playing to save."],
      ["No set is playing to save.", "There's no set to keep."]),
    G("save_failed", "error", ["I couldn't save that, sir."],
      ["I couldn't save that, sir.", "That didn't save, I'm afraid."],
      ["I couldn't save that.", "It wouldn't keep."]),
    G("set_failed", "error", ["I couldn't put that set together, sir."],
      ["I couldn't put that set together, sir.", "That set wouldn't come together."],
      ["I couldn't put that set together.", "That set wouldn't form."]),
    G("library_small", "error", ["There isn't enough in your library for a set yet, sir."],
      ["There isn't enough in your library for a set yet, sir.", "Your library is too thin for a set yet."],
      ["Your library isn't deep enough for a set yet.", "Too few songs for a set yet."]),
    G("dj_busy", "info", ["One moment, sir, I'm still on the last change."],
      ["One moment, sir, I'm still on the last change.", "One moment. I'm still on the last change."],
      ["One moment. I'm still on the last change.", "A moment. The last change is still settling."]),
    G("dj_still_building", "info", ["I'm still putting the last set together, sir."],
      ["I'm still putting the last set together, sir.", "The last set isn't finished yet."],
      ["I'm still putting the last set together.", "The last set is still forming."]),
]

# situational openers: (ORRIN, ORRIN when the line already says "sir", SELENE)
OPENERS = {"night": ("Late hours, sir.", "Late hours.", "The night is deep."),
           "third": ("Once more.", "Once more.", "Again."),
           "back": ("Good to hear from you, sir.", "Good to hear from you.", "There you are.")}
SITUATED = ("ack", "social")

# confirmation questions ("Delete Lab 5 from your calendar, sir?", core/brain.py): one sentence ending ", sir?"
CONFIRM = re.compile(r"^([^.?!]+), sir\?$")
CONFIRM_EXTRA = 0.5          # chance of ORRIN's "sir" / SELENE's "Say the word." when the last one had none;
                             # never twice running, so overall one confirmation in three gets it
WH = re.compile(r"^(?:which|what|where|when|who|whom|how|why|do you|did you|is it|are you)\b", re.I)


def _template(key):
    """'Opening {app}.' → (compiled regex, field names)."""
    names, out, pos = [], "", 0
    for m in re.finditer(r"\{(\w+)\}", key):
        out += re.escape(key[pos:m.start()]) + f"(?P<{m.group(1)}>{FIELDS[m.group(1)]})"
        names.append(m.group(1))
        pos = m.end()
    return re.compile("^" + out + re.escape(key[pos:]) + "$"), names


EXACT = {}            # canonical text → group
TEMPLATES = []        # (regex, fields, group), in GROUPS order
BY_ID = {}
for _g in GROUPS:
    BY_ID[_g["id"]] = _g
    for _k in _g["keys"]:
        if "{" in _k:
            TEMPLATES.append((*_template(_k), _g))
        else:
            EXACT[_k] = _g

_lock = threading.Lock()
rng = random.Random()
_last = {}            # (group id, who) → index of the variant used last
_sticky = {}          # (who, text) → (styled, monotonic time)
_said = {}            # repeat key → [monotonic times]  (repeat(): spoken occurrences)
_seen = {}            # repeat key → [monotonic times]  (pick(): every occurrence, for "a third time")
_state = {"last_any": time.monotonic(), "last_situation": -1e9}
clock = time.monotonic     # tests replace these two
now_hour = lambda: time.localtime().tm_hour


def _themes():
    names = set(BUILTIN_THEMES)
    A = sys.modules.get("alchemos_actions")     # the HUD's presets, if a theme request just asked for them
    if A is not None:
        try:
            names |= {str(n).upper() for n in (A._PRESETS[1] or [])}
            names |= {str(n).upper() for n in A.PRESET_ALIASES}
        except Exception:
            pass
    return names


def _valid(values):
    if "theme" in values and values["theme"].upper() not in _themes():
        return False
    if "mode" in values and values["mode"].lower() not in LIGHT_MODES:
        return False
    return True


def match(text):
    """Canonical text → (group, field values) or (None, None)."""
    s = str(text or "").strip()
    g = EXACT.get(s)
    if g:
        return g, {}
    for rx, _names, g in TEMPLATES:
        m = rx.match(s)
        if m and _valid(m.groupdict()):
            return g, m.groupdict()
    return None, None


def canon(text):
    """The group's first key for text (its canonical form, values filled in), else text unchanged.
    Compare this, never a styled variant: canon("Skipping.") == "Next track."."""
    g, values = match(text)
    if not g:
        return text
    return g["keys"][0].format(**values)


def group_id(text):
    g, _ = match(text)
    return g["id"] if g else None


def variants(text, who):
    """Every variant text could be said as by who (for the cache warm-up and tests)."""
    g, values = match(text)
    if not g:
        return [text]
    return [_cap(v.format(**values)) for v in g[who]]


def _cap(line):
    return line[:1].upper() + line[1:]


def _repeat_key(g, values):
    return (g["id"],) + tuple(sorted((values or {}).items()))


def _situation(g, key, who, line):
    """An opener for this occurrence, or None (at most one per SITUATION_EVERY_S)."""
    now = clock()
    quiet = now - _state["last_any"]
    times = [t for t in _seen.get(key, []) if now - t < REPEAT3_S]
    times.append(now)
    _seen[key] = times
    if g["kind"] not in SITUATED or now - _state["last_situation"] < SITUATION_EVERY_S:
        return None
    if quiet >= QUIET_S:
        kind = "back"
    elif len(times) == 3 and times[-1] - times[-2] >= REPEAT_S:      # not a quick repeat (that's a chime)
        kind = "third"
    elif NIGHT[0] <= now_hour() < NIGHT[1]:
        kind = "night"
    else:
        return None
    _state["last_situation"] = now
    o = OPENERS[kind]
    if who == "selene":
        return o[2]
    return o[1] if re.search(r"\bsir\b", line) else o[0]


def pick(text, who):
    """A variant of a known line for who (orrin | selene), or None if text isn't one."""
    g, values = match(text)
    if not g:
        return None
    key = (who, str(text).strip())
    with _lock:
        now = clock()
        hit = _sticky.get(key)
        if hit and now - hit[1] < STICKY_S:
            return hit[0]
        opts = g[who]
        last = _last.get((g["id"], who))
        idx = [i for i in range(len(opts)) if i != last] or [0]
        i = rng.choice(idx)
        _last[(g["id"], who)] = i
        line = _cap(opts[i].format(**values))
        opener = _situation(g, _repeat_key(g, values), who, line)
        if opener:
            line = f"{opener} {line}"
        _sticky[key] = (line, now)
        if len(_sticky) > 64:
            for k in [k for k, (_, t) in _sticky.items() if now - t >= STICKY_S]:
                del _sticky[k]
        _state["last_any"] = now
        return line


def confirm(text, who):
    """A confirmation question ("Delete X from your calendar, sir?"): the question itself never changes.
    ORRIN keeps ", sir" about one time in three; SELENE asks it plainly, and a yes-or-no one gets "Say the
    word." about one time in three. Neither extra comes twice running. None if text isn't one."""
    m = CONFIRM.match(str(text or "").strip())
    if not m:
        return None
    q = m.group(1)
    with _lock:
        hit = _sticky.get((who, text))
        if hit and clock() - hit[1] < STICKY_S:
            return hit[0]
        if who == "selene":
            plain, extra = f"{q}?", (f"{q}? Say the word." if not WH.match(q) else None)
        else:
            plain, extra = f"{q}?", f"{q}, sir?"
        key = ("confirm", who)
        use = bool(extra) and not _last.get(key) and rng.random() < CONFIRM_EXTRA
        _last[key] = use
        out = extra if use else plain
        _sticky[(who, text)] = (out, clock())
        return out


def note_activity():
    """Anything said (Claude's replies too): "first exchange after a long quiet" counts from here."""
    _state["last_any"] = clock()


def repeat(text):
    """The voice is about to say text: True if it's an action's confirmation and the same one (same values)
    was said within REPEAT_S, so a chime will do. Records this occurrence either way."""
    g, values = match(text)
    if not g or g["kind"] != "ack":
        return False
    key = _repeat_key(g, values)
    with _lock:
        now = clock()
        times = [t for t in _said.get(key, []) if now - t < REPEAT_S]
        again = bool(times)
        _said[key] = times + [now]
        return again


def reset(seed=None):
    """Tests: forget every pick and occurrence."""
    with _lock:
        _last.clear(), _sticky.clear(), _said.clear(), _seen.clear()
        _state.update(last_any=clock(), last_situation=-1e9)
        if seed is not None:
            rng.seed(seed)
