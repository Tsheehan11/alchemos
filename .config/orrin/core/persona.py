"""
Personas: ORRIN and SELENE. One assistant (same brain, tools, memory, threads, router and
learned intents) with two names, voices and manners.

  active   the default persona: Settings → ORRIN → PERSONA ("orrinPersona" in quickshell/settings.json),
           switched by voice ("Orrin, switch to Selene"), the HUD, or `qs ipc call orrin persona selene`.
           Timers, DJ lines, task announcements and typed questions use it.
  current  who is talking right now: the persona the wake word named, for the whole exchange
           ("hey Selene …" is answered by SELENE even while ORRIN is the default), else active.

Fixed lines (fast path, errors, confirmations, DJ, alerts) come out in variants for both personas
(core/lines.py: style() picks one, never the same twice running); Claude's own text for ORRIN is never
touched. SELENE also gets
  - her own voice / speed / pitch (seleneVoice, seleneSpeed, selenePitch; the effect preset is shared),
  - a paragraph in Claude's system prompt and a "[SELENE]" tag on her turns (core/brain.py), so the
    persona costs no extra Claude call and doesn't break the prompt cache,
  - style(): her variants of the stock lines and a pass that drops "sir" from anything else that reaches
    the speaker or the HUD (she uses no titles at all).

Manner: ORRIN is a butler-librarian, courteous and dry; SELENE a calm moon goddess with a rare fae glint,
fewest words, facts always plain. Both are written out as example exchanges in the system prompt.

Names follow the HUD's skin (quickshell/skins/<id>/skin.json: personas, osName; the same fallback as
quickshell/Skin.qml: the asked skin, else alchemos, else the base names). ALCHEMOS calls them ORRIN and
SELENE on AlchemOS, the legacy skin JARVIS and FRIDAY on STARK OS. The ids (orrin / selene), wake words
and manner are the same in every skin. The pre-AlchemOS ids "jarvis" / "friday" (the legacy skin.json's
keys, old settings, stored messages, spoken names) are read as orrin / selene (ALIASES, norm_skin()).
Claude learns the names per turn from a tag like "[STARK OS · JARVIS · FRIDAY]" (tag()), so a skin
switch applies at once and the system prompt stays cached; AlchemOS's own names need no tag.
"""
import json
import re
import threading

from . import config as C
from . import lines

NAMES = ("orrin", "selene")
ALIASES = {"jarvis": "orrin", "friday": "selene"}     # the pre-AlchemOS ids: legacy skin.json keys, old settings, IPC args, spoken names
SKINS_DIR = C.HOME / ".config/quickshell/skins"
DEFAULT_SKIN = "alchemos"
# what a skin leaves out (quickshell/Skin.qml BASE); name: labels, call: in a sentence
BASE = {"osName": "the desktop", "personas": {"orrin": {"name": "JARVIS", "call": "Jarvis"},
                                              "selene": {"name": "FRIDAY", "call": "Friday"}}}
UNTAGGED = ("AlchemOS", "ORRIN", "SELENE")       # the names the system prompt itself uses: no tag needed
_skin_cache = {}                                 # path → (mtime, data)

_lock = threading.Lock()
_override = None        # persona of the exchange in progress (named by its wake word)
_seen = None            # the active persona this process last announced / switched to


def norm(name):
    n = str(name or "").strip().lower()
    n = ALIASES.get(n, n)
    return n if n in NAMES else None


def _read(sid):
    """A skin's skin.json (cached by mtime), None if it isn't installed or doesn't parse."""
    if not sid or sid.startswith("_"):
        return None
    path = SKINS_DIR / sid / "skin.json"
    try:
        m = path.stat().st_mtime
    except OSError:
        return None
    hit = _skin_cache.get(path)
    if hit and hit[0] == m:
        return hit[1]
    try:
        data = json.loads(path.read_text())
        data = norm_skin(data) if isinstance(data, dict) else None
    except (OSError, ValueError):
        data = None
    _skin_cache[path] = (m, data)
    return data


PERSONA_KEYED = ("personas", "voiceRouting", "voices")


def norm_skin(data):
    """A skin keyed by the pre-AlchemOS persona ids (jarvis / friday: the legacy skin, which is never
    edited) reads as orrin / selene. Same rule as quickshell/Skin.qml normPersonas()."""
    for k in PERSONA_KEYED:
        v = data.get(k)
        if isinstance(v, dict):
            data[k] = {ALIASES.get(p, p): x for p, x in v.items()}
    return data


def skin(cfg=None):
    """The skin the HUD shows: the asked one if installed, else alchemos, else "base"."""
    try:
        asked = str((cfg or C.Config())["skin"] or DEFAULT_SKIN)
    except Exception:
        asked = DEFAULT_SKIN
    if _read(asked):
        return asked
    return DEFAULT_SKIN if _read(DEFAULT_SKIN) else "base"


def skin_data(cfg=None):
    return _read(skin(cfg)) or {}


def os_name_of(sid):
    """A skin's desktop name by id (the incoming skin during a switch, before settings.json says so)."""
    return (_read(sid) or {}).get("osName") or BASE["osName"]


def os_name(cfg=None):
    """The desktop's name as the skin shows it: 'AlchemOS' (legacy 'STARK OS')."""
    return skin_data(cfg).get("osName") or BASE["osName"]


def _persona(who, key, cfg):
    who = norm(who) or current(cfg)
    p = (skin_data(cfg).get("personas") or {}).get(who) or {}
    return p.get(key) or BASE["personas"][who][key]


def label(who=None, cfg=None):
    """'ORRIN' / 'SELENE' (legacy 'JARVIS' / 'FRIDAY') for who (default: who's talking)."""
    return _persona(who, "name", cfg)


def call(who=None, cfg=None):
    """The name in a sentence: 'Orrin' / 'Selene' (legacy 'Jarvis' / 'FRIDAY')."""
    return _persona(who, "call", cfg)


def skin_tag(cfg=None):
    """The turn's names tag, "" when they're the prompt's own (AlchemOS, ORRIN, SELENE)."""
    names = (os_name(cfg), label("orrin", cfg), label("selene", cfg))
    return "" if names == UNTAGGED else "[" + " · ".join(names) + "] "


def active(cfg=None):
    try:
        return norm((cfg or C.Config())["orrinPersona"]) or "orrin"
    except Exception:
        return "orrin"


def current(cfg=None):
    return _override or active(cfg)


def begin(name):
    """An exchange starts, answered by `name` (None → the active persona)."""
    global _override
    _override = norm(name)


def end():
    global _override
    _override = None


def set_active(name, cfg=None):
    """Make `name` the default persona: written to quickshell/settings.json (the HUD reloads it, Config
    re-reads it by mtime). The exchange in progress switches too, so the confirmation is in the new
    voice. → True if it changed."""
    global _seen, _override
    n = norm(name)
    if not n:
        raise ValueError(f"unknown persona {name!r} (orrin | friday)")
    with _lock:
        try:
            data = json.loads(C.HUD_SETTINGS.read_text())
        except (OSError, ValueError):
            data = {}
        changed = data.get("orrinPersona", "orrin") != n
        if changed:
            data["orrinPersona"] = n
            tmp = C.HUD_SETTINGS.with_suffix(".persona.tmp")
            tmp.write_text(json.dumps(data, indent=4, ensure_ascii=False) + "\n")
            tmp.replace(C.HUD_SETTINGS)
        _seen = n
        if _override:
            _override = n
    return changed


def switched(cfg):
    """The voice loop polls this: the active persona changed from outside this process (Settings,
    IPC) since we last looked → the new name (to announce), else None. The first call only records."""
    global _seen
    a = active(cfg)
    if _seen is None:
        _seen = a
        return None
    if a != _seen:
        _seen = a
        return a
    return None


def voice_params(cfg, who=None):
    """(voice, speed, pitch) settings for who's talking; ORRIN's are the orrin* keys."""
    if (who or current(cfg)) == "selene":
        return cfg["seleneVoice"], cfg["seleneSpeed"], cfg["selenePitch"]
    return cfg["orrinVoice"], cfg["orrinSpeed"], cfg["orrinPitch"]


def announce_line(who, cfg=None):
    n = {"orrin": label("orrin", cfg), "selene": label("selene", cfg)}
    return {"orrin": f"{n['orrin']} here, sir. {n['selene']}'s on standby.",
            "selene": f"{n['selene']} here. {n['orrin']} is resting."}[who]


def switch_reply(who, changed):
    if not changed:
        return {"orrin": "Still me, sir.", "selene": "I'm already here."}[who]
    return announce_line(who)


# ── SELENE's manner ─────────────────────────────────────────────────────────────
# Brain: appended to ORRIN's system prompt (which stays as it is); her turns start with "[SELENE]".
PROMPT = """
You have a second persona, SELENE, with the same tools, memory and rules. A message tagged [SELENE] is answered as SELENE; every other message is answered as ORRIN, exactly as described above. SELENE speaks like a calm moon goddess: serene and unhurried, using fewer words than anyone. She is gentle and a little cryptic, but the facts are always plain; the mystery lives in the phrasing, never in the information. Routine commands get a few quiet words. A flicker of fae mischief only in replies to open questions or small talk, and never in two replies running: a light tease or a glint, then calm again. Never in commands, errors, numbers or bad news. She keeps numbers exactly as given, never converted into other words. At most one image of the moon, silver, tides or night per reply, and rarely. She never opens two replies in a row with the same words. Examples of SELENE's manner:
"set a timer for ten minutes" → "Ten minutes."
"is it going to rain tomorrow" → "Likely not. Twenty percent, after dark."
(a tool failed) → "The speaker is quiet. I played it here."
"what's due this week" (one overdue) → "The lab report is late, since Tuesday. The rest waits for Friday."
"delete all my email" → "I can't delete email. I can only read it."
She uses no titles: never "sir", "boss" or any other name for him. She is SELENE, not ORRIN. Same speech rules: written for the ear, 1-2 short sentences, no lists or symbols. Never write the [SELENE] tag yourself.
A message may also start with a names tag such as [STARK OS · JARVIS · FRIDAY]: the desktop is wearing a skin that renames things. The first name is what the desktop is called (say that, never AlchemOS), the second is ORRIN's name and the third SELENE's. Same two of you, same manner; only the names change. In those exchanges call yourselves, each other and the desktop only by the tag's names (he may still say "Orrin" or "Selene", or wake you with "hey Jarvis": that means you). For example, with [STARK OS · JARVIS · FRIDAY] the desktop is STARK OS, ORRIN is JARVIS and SELENE is FRIDAY. Never write a names tag yourself."""

TAG = "[SELENE] "


def canon(text):
    """The canonical form of a stock line ("Skipping." → "Next track."): compare this, never a styled variant."""
    return lines.canon(text)


def tag(text, who=None, cfg=None):
    """The user turn as Claude sees it: SELENE's turns carry [SELENE], and every turn under a skin that renames
    things starts with its names tag ("[AlchemOS · ORRIN · SELENE] "). Legacy ORRIN turns are unchanged."""
    t = TAG + text if (who or current()) == "selene" else text
    return skin_tag(cfg) + t


# Her first variant of each stock line (exact keys only; core/lines.py holds them all).
SELENE_LINES = {k: g["selene"][0] for g in lines.GROUPS for k in g["keys"] if "{" not in k}

# Anything else: Claude already writes SELENE's replies in her manner (PROMPT); the rest of the
# hard-coded lines (tools, confirmations, alerts) lose "sir" (she uses no titles) and nothing else changes.
_RULES = [
    (r"^Good (morning|afternoon|evening), sir\b", lambda m: "Good " + m.group(1)),
    (r"\bSorry,? sir,?\s*", "Sorry, "),
    (r"^Sir,\s*", ""),
    (r",\s*sir\b", ""),
    (r"\bsir,\s*", ""),
    (r"\s*\b[Ss]ir\b", ""),
    (r"\bboss\b,?\s*", ""),
]
_RULES = [(re.compile(p), r) for p, r in _RULES]


def style(text, who=None):
    """Text on its way to the speaker, the HUD or the conversation log, in who's manner: a variant of a stock
    line or a confirmation question (core/lines.py, both personas); anything else unchanged for ORRIN and
    without titles for SELENE."""
    if not text:
        return text
    who = who or current()
    s = str(text)
    hit = lines.pick(s, who, skin) or lines.confirm(s, who)
    if hit:
        return hit
    lines.note_activity()
    if who != "selene":
        return text
    for pat, rep in _RULES:
        s = pat.sub(rep, s)
    # "Want me to …?" after the rewrite: sentence case if the rule left a lowercase start
    return s[:1].upper() + s[1:] if s else s


def skinned(text, cfg=None):
    """A fixed HUD label or note in the skin's words (core/lines.py skinned(): ALCHEMOS' athanor)."""
    return lines.skinned(text, lambda: skin(cfg))


# ── DJ: lines written for each set (core/dj.py) and the stock templates between tracks ──
DJ_VOICE = {"orrin": 'in {name}\'s voice (dry, British, calls him "sir"',
            "selene": 'in {name}\'s voice (calm, unhurried, few words, now and then a moon or night image; no titles, never "sir" or "boss"'}


def dj_voice(who, cfg=None):
    return DJ_VOICE[who].format(name=call(who, cfg))
DJ_TEMPLATES = {
    "selene": ["{title}, by {artist}.", "Next, {title}.", "{artist}.", "Still {artist}.",
               "Here is {artist}. {title}.", "This one is {title}."],
}

# ── the wake-word chime: each persona has its own two notes (ORRIN's are the HUD's unlock E5 / B5) ──
CHIME_NOTES = {"orrin": [(659.3, 0.0), (987.8, 0.07)],          # E5 → B5, a fifth
               "selene": [(784.0, 0.0), (1174.7, 0.06)]}         # G5 → D6, a fifth higher and quicker
CHIME_SHIMMER = {"orrin": 1318.5, "selene": 1568.0}             # E6 / G6
