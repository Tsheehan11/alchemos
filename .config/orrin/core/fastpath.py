"""
Fast path: common commands matched locally, no AI, answered in well under 300 ms.

match(text, last_query) → list of steps, or None to hand the request to Claude.
A step is {"tool", "args", "say"}; tools are the same alchemos_actions the MCP
server exposes, so validation and confirmation rules are shared. "set the theme
to matrix and dim the lights" splits on "and"/"then" and runs locally if every
part matches. Anything that falls through is logged (tier claude) for new rules:
`orrin --misses`.
"""
import re
from datetime import datetime

import alchemos_actions as A

# Lead-ins people say (and whisper keeps): "uh, can you please dim the lights"
FILLER = re.compile(r"^(?:(?:hey |ok |okay )?(?:orrin|selene|jarvis)\s*|(?:uh+|um+|er+m?|hmm+|so|okay|ok|alright|right|well|"
                    r"actually|now|hey|yeah|yes) |can you |could you |would you |will you |would you mind |"
                    r"please |i want you to |i'd like you to |i need you to |go ahead and |just |let's )+")
TRAILER = re.compile(r"(?:\s+(?:please|for me|now|thanks|thank you|orrin|selene|jarvis|sir|boss|right now|real quick))+$")
# whisper's usual mishearings of words the rules depend on
SOUNDALIKE = [(r"\b(?:v|b)(?:p|v|b)(?:n|m)\b", "vpn"), (r"\bproton ?(?:vpn)?\b", "proton vpn"),
              (r"\bwork ?space\b", "workspace"), (r"\btemp\b", "temperature"),
              (r"\bspot ?a? ?fy\b", "spotify"),
              (r"\b(?:e ?q|equali[sz]er|equali[sz]ation)\b", "eq"), (r"\bcl[ao]u?(?:de|d|ged|wed|w)\b(?= usage)", "claude")]

UNITS = {"zero": 0, "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
         "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
         "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19}
TENS = {"twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90}
NUM = r"(\d+(?:\.\d+)?|(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?: \w+)?|\w+)"
# a lone number word whisper writes as its homophone ("workspace too", "desktop for")
HOMOPHONES = {"to": 2, "too": 2, "for": 4, "fore": 4, "won": 1, "tree": 3, "free": 3, "ate": 8}


# Email, calendars, documents, assignments and grades always go to Claude, which has the
# integration tools and the untrusted-content rules (core/brain.py); no local rule may answer
# them, even when a phrase looks like one ("remind me when my CS 137 assignment is due").
INTEGRATION_INTENT = re.compile(
    r"\b(?:e ?mails?|inbox|gmail|outlook|mail|messages? from|calendars?|schedule|agenda|meetings?|events?|"
    r"appointments?|google drive|drive|docs?|documents?|spreadsheets?|assignments?|homework|due|deadlines?|"
    r"grades?|graded|crowdmark|learn|d2l|quiz(?:zes)?|midterms?|exams?)\b")


# Placing a widget isn't reading the calendar: "put the calendar widget on monitor 2" may stay local
# (the widget shows data the HUD fetches itself, no model reads it). Only with the word "widget" / "card".
WIDGET_WORD = re.compile(r"\b(?:widgets?|card)\b")


# "undo that", "never mind, put it back", "change it back": the last action (not "undo the downloads sort", which is
# the downloads tool's own undo, and not "go back", which is the previous track)
UNDO = (r"(?:(?:no|nope|oops|never ?mind|actually|wait|sorry|ugh)\s+)*"
        r"(?:undo(?: that| it| this| the last (?:one|thing|change|action))?(?: again)?|"
        r"revert(?: that| it| this| the last (?:one|thing|change))?|reverse that|"
        r"(?:put|change|set|turn|switch) (?:it|that|them) back(?: (?:the way it was|how it was|again))?|"
        r"go back to (?:how it was|the way it was|what it was)|take that back|cancel that change)")


def is_integration_intent(text):
    t = norm(text)
    return bool(INTEGRATION_INTENT.search(t)) and not WIDGET_WORD.search(t)


def norm(s):
    s = s.lower().replace("-", " ")
    s = re.sub(r"[^\w\s'%.]", " ", s)
    s = re.sub(r"(?<!\d)\.|\.(?!\d)", " ", s)   # keep decimals, drop sentence dots
    s = re.sub(r"\b(\d+)\.0\b", r"\1", s)        # "workspace 2.0"
    s = re.sub(r"\s+", " ", s).strip()
    for pat, rep in SOUNDALIKE:
        s = re.sub(pat, rep, s)
    return s.replace("proton vpn vpn", "proton vpn")


def to_num(w):
    w = w.strip()
    try:
        return float(w)
    except ValueError:
        pass
    parts = w.split()
    if len(parts) == 1:
        return UNITS.get(w, TENS.get(w, HOMOPHONES.get(w)))
    if len(parts) == 2 and parts[0] in TENS and parts[1] in UNITS:
        return TENS[parts[0]] + UNITS[parts[1]]
    return None


def duration_minutes(s):
    """'5 minutes', 'an hour and a half', '90 seconds', '1 hour 30 minutes' → minutes, else None."""
    s = s.replace("half an hour", "30 minutes").replace("a half hour", "30 minutes")
    s = s.replace("a quarter of an hour", "15 minutes")
    total, found = 0.0, False
    for num, unit in re.findall(rf"{NUM} (second|sec|minute|min|hour|hr)s?\b", s):
        n = to_num(num)
        if n is None:
            return None
        total += n * {"second": 1 / 60, "sec": 1 / 60, "minute": 1, "min": 1, "hour": 60, "hr": 60}[unit]
        found = True
    if found and re.search(r"(hour|hr)s? and a half", s):
        total += 30
    left = re.sub(rf"{NUM} (second|sec|minute|min|hour|hr)s?\b|and a half|and|\s", "", s)
    return total if found and not left else None


# "clear the snow", "melt the snowmen", "get rid of the snowballs", "knock down the snowman": the season's
# snowballs and snowmen (not the weather: "is it going to snow" never says what to do with it)
_SNOW = r"(?:(?:all )?(?:of )?(?:the |my |those |these |that )?)(?:snow ?balls?|snow ?m[ae]n|snow ?people|snow)"
SNOW_CLEAR = (rf"(?:clear|remove|melt|get rid of|delete|wipe|clean up|clear up|clear away|clear off|knock down|"
              rf"smash|destroy|bin) {_SNOW}(?: (?:and|&) {_SNOW})?(?: away| off| up| down)?(?: (?:from|on|off) (?:the |my )?(?:screens?|desktop))?|"
              rf"melt {_SNOW}(?: (?:and|&) {_SNOW})? away|(?:let|make) {_SNOW}(?: (?:and|&) {_SNOW})? melt(?: away)?")


def step(tool, say, **args):
    return {"tool": tool, "args": args, "say": say}


def _now_playing(r):
    if not r.get("title"):
        return "Nothing's playing, sir."
    who = f" by {r['artist']}" if r.get("artist") else ""
    return f"{r['title']}{who}{'' if r.get('playing') else ', paused'}."


def _vpn_status(r):
    if not r.get("active"):
        return "The VPN is off, sir."
    where = f", {r['country']}" if r.get("country") else ""
    return f"{r['active'].title()} is {r['state']}{where}."


def _bass_words(db):
    return f"plus {db} decibels" if db else "flat, no boost"


def _eq_status(r):
    bass = f" Bass {_bass_words(r['bass'])}." if isinstance(r.get("bass"), int) else ""
    if r.get("enabled") is False:
        return "The headphone EQ is off, sir." + bass
    if not r.get("loaded"):
        return "The headphone EQ is switched on, but it isn't running, sir."
    if r.get("active"):
        return "The headphone EQ is on, correcting the headphones, sir." + bass
    return "The headphone EQ is on, sir. It applies when the headphones are the output." + bass


def _eq_bass(r):
    """The reply to eq(bass): the new level; at a limit, that it was already there; a note if the EQ is off."""
    db, was = r.get("bass"), r.get("was")
    if not isinstance(db, int):
        return "Done, sir."
    if db == was == 10:
        s = "The bass is already at the maximum, plus 10 decibels, sir."
    elif db == was == 0:
        s = "The bass boost is already off, sir."
    else:
        s = f"Bass {'at ' if db else ''}{_bass_words(db)}, sir."
    if r.get("enabled") is False:
        s += " The headphone EQ is off, so you'll hear it once it's back on."
    return s


BASS_STEP = 2            # dB per "more bass" / "less bass" (alchemos_actions.EQ_BASS_STEP)


def _bass_level(w):
    """A spoken bass level → whole dB 0..10, or None (out of range / not a number: left to Claude)."""
    w = re.sub(r"^plus ", "", w.strip())
    if w in ("max", "maximum", "full", "the max", "the maximum"):
        return 10
    if w in ("zero", "nothing", "none", "off", "flat", "minimum", "the minimum"):
        return 0
    n = to_num(w)
    return int(n) if n is not None and float(n).is_integer() and 0 <= n <= 10 else None


def _ipad_status(r):
    if r.get("state") == "on":
        return f"The iPad screen is on, over {r.get('via') or 'its connection'}, sir."
    if r.get("state") in ("starting", "stopping"):
        return f"The iPad screen is {r['state']}, sir."
    if r.get("error"):                  # the one-line summary, without its "iPad screen: "
        why = str(r["error"]).split("\n")[0].removeprefix("iPad screen: ")
        return f"The iPad screen is off. Last try failed: {why}."
    return "The iPad screen is off, sir."


SCREEN = r"(?: (?:the|my))?(?: screen| computer| pc| laptop| system)?"
# Widgets: "… on the second monitor", "… in the top right", "… to the laptop screen"
WSCREEN = (r"(?:the |my )?(?:(?:main|primary|first|left|second|middle|diagnostics?) (?:monitor|screen|display)|"
           r"monitor (?:1|one|2|two)|screen (?:1|one|2|two)|laptop(?: screen| display)?|diagnostics|(?:this|current) (?:monitor|screen))")
WPOS = (r"(?:the )?(?:(?:top|bottom|upper|lower)(?: (?:left|right|center|centre|middle))?|(?:left|right|center|centre|middle)"
        r"(?: (?:top|bottom))?)(?: corner| side| of the screen)?")
WTYPE = (r"(clock|timer|countdown|stopwatch|sticky note|note|now playing|music|media|player|system stats|stats|"
         r"calendar|agenda|schedule|due dates|deadlines|due|orrin status|jarvis status|orrin|jarvis|claude usage|token usage|usage|weather|"
         r"network|vpn|wi ?fi|dj|project tracker|project list|project|widget|everything)s?(?: widgets?| card| player)?")
BARE_MUSIC = re.compile(r"(?:start|open|give me|bring up|pull up|set up|kill|cancel|close|clear|stop)(?: me)?(?: up)? "
                        r"(?:the |my |a |that |this )?(?:music|song|spotify|tunes)")
WSIZE = r"(?:(big|large|huge|giant|massive|full|small|tiny|little|full size|full screen) )?"
WSIZES = {"big": "large", "large": "large", "huge": "huge", "giant": "huge", "massive": "huge", "full": "huge",
          "full size": "huge", "full screen": "huge", "small": "small", "tiny": "small", "little": "small"}
WTARGET = {"countdown": "timer", "sticky note": "note", "now playing": "media", "music": "media", "player": "media",
           "system stats": "stats", "widget": "all", "everything": "all", "agenda": "calendar", "schedule": "calendar",
           "due dates": "due", "deadlines": "due", "orrin status": "orrin", "jarvis status": "orrin", "claude usage": "usage", "token usage": "usage",
           "vpn": "network", "wifi": "network", "wi fi": "network",
           "project": "projects", "project tracker": "projects", "project list": "projects"}
# The widgets added with the agenda: shown only when called a widget / card (else "show the weather" is a question)
NEW_WIDGETS = [(r"calendar|agenda|schedule", "calendar", "Agenda"), (r"due dates?|deadlines?|what's due|due|tracker|assignments?", "due", "Due dates"),
               (r"(?:orrin|jarvis)(?: status)?|status|assistant", "orrin", "Status"), (r"claude(?: usage)?|token usage|tokens?|usage", "usage", "Usage"),
               (r"weather|forecast", "weather", "Weather"), (r"network|vpn|wi ?fi|internet", "network", "Network"),
               (r"dj(?: mode| set)?|set ?list|deejay", "dj", "DJ deck"),
               (r"projects?(?: tracker| list)?", "projects", "Projects")]
LIGHTS = r"(?:the |my )?(?:lights?|strip|led strip|leds)"


# "switch to Selene" / "Selene, switch to Orrin" (the wake word is already cut) / "let me talk to Orrin"
# (and the pre-AlchemOS names, Friday / Jarvis). Matched before TRAILER, which drops a trailing name.
PERSONA = re.compile(r"(?:(?:switch|change|swap|go|flip|hand (?:it |me )?(?:over|back))(?: (?:it|me|back|over))*(?: to| for)|"
                     r"(?:let me|can i|i want to|i'd like to) (?:talk|speak) to|(?:put|bring|get)(?: back)?|"
                     r"give me) (jarvis|friday|orrin|oren|orin|selene|selena|celine)(?: (?:back|on|instead|mode|please|now))*")
# "what's next on Orrin?" / "how far along is AlchemOS?": a project from his project tracker by name. Matched before
# TRAILER (which would drop a trailing "Orrin"), and only when the name is a project in the cache (projects.py).
PROJECT_Q = re.compile(r"(?:what's|what is|whats) (?:the )?next(?: step| milestone)? (?:on|for|with) (?:the |my )?(.+?)(?: project)?|"
                       r"how far along (?:is|are) (?:the |my )?(.+?)(?: project)?|"
                       r"how(?:'s| is) (?:the |my )?(.+?)(?: project)? (?:coming along|progressing)|"
                       r"(?:what's the )?(?:status|progress) (?:on|of) (?:the |my )?(.+?)(?: project)?")
# how Whisper spells the AlchemOS names, and which persona each is
PERSONA_WORDS = {"orrin": "orrin", "oren": "orrin", "orin": "orrin", "selene": "selene", "selena": "selene", "celine": "selene",
                 "jarvis": "orrin", "friday": "selene"}      # the pre-AlchemOS names


# "switch to the legacy skin" / "go back to the AlchemOS skin" / "switch skins" (the HUD's look, Skin.qml).
# "skin" has to be said, except "switch back" while the legacy skin is on.
SKIN_WORDS = {"legacy": "legacy", "old": "legacy", "original": "legacy", "stark": "legacy", "stark os": "legacy",
              "alchemos": "alchemos", "alchemy": "alchemos", "alchemy os": "alchemos", "alchemist": "alchemos",
              "al chemos": "alchemos", "default": "alchemos", "normal": "alchemos", "new": "alchemos",
              # how Whisper hears "AlchemOS"
              "alkene os": "alchemos", "alkeneos": "alchemos", "alkene": "alchemos", "alchem os": "alchemos",
              "alcamos": "alchemos", "alchemist os": "alchemos", "alkemos": "alchemos", "al kemos": "alchemos",
              "alchemy o s": "alchemos", "alchem o s": "alchemos"}
# names that can only mean a skin, so "switch back to AlchemOS" needs no "skin"
SKIN_ONLY = sorted((w for w, s in SKIN_WORDS.items() if w not in ("old", "original", "stark", "stark os", "default",
                                                                 "normal", "new", "alchemy", "alchemist", "alkene")),
                   key=len, reverse=True)
_SKIN_NAME = "|".join(sorted(map(re.escape, SKIN_WORDS), key=len, reverse=True))
SKIN = re.compile(
    # "[switch to] [the] legacy skin [please]"
    rf"(?:(?:switch|change|swap|go|flip|put|set)(?: (?:it|me|us|the hud|the desktop))?(?: back)?(?: to| into)? )?"
    rf"(?:(?:the|a|my) )?({_SKIN_NAME}) skin(?: (?:back|on|please|now))*"
    # "switch skins [back] [to legacy]"
    rf"|(?:switch|change|swap|flip|toggle)(?: the)? skins?(?: back| over| around)?(?: (?:to|into)(?: the)? ({_SKIN_NAME})(?: skin)?)?"
    rf"(?: please| now)*")
SKIN_BACK = re.compile(r"(?:switch|change|go|flip|put|take)(?: (?:it|me|us|everything))? back(?: please| now)*")
SKIN_TO = re.compile(rf"(?:switch|change|go|flip|swap)(?: (?:it|me|us|everything))?(?: back)? to (?:the )?({'|'.join(map(re.escape, SKIN_ONLY))})"
                     rf"(?: please| now)*")


def _skin(t):
    m = SKIN.fullmatch(t)
    if m:
        word = m.group(1) or m.group(2)
        return SKIN_WORDS[word] if word else "toggle"
    m = SKIN_TO.fullmatch(t)
    if m:
        return SKIN_WORDS[m.group(1)]
    if SKIN_BACK.fullmatch(t) and A.skin_current() == "legacy":
        return "alchemos"
    return None


def _clause(t, last_query):
    m = PERSONA.fullmatch(FILLER.sub("", t).strip())
    if m:
        return [step("orrin_persona", lambda r: r.get("say") or "Done.", name=PERSONA_WORDS.get(m.group(1), m.group(1)))]
    m = PROJECT_Q.fullmatch(FILLER.sub("", t).strip().rstrip("?. "))
    if m:
        import projects
        named = next(g for g in m.groups() if g)
        hit = projects.match_name(named, [p["name"] for p in (projects.load() or {}).get("projects") or []])
        if hit and len(named.split()) <= len(hit.split()) + 1:
            return [step("project_status", lambda r: r.get("say") or "I couldn't read your projects, sir.", name=hit)]
    sk = _skin(TRAILER.sub("", FILLER.sub("", t)).strip())
    if sk:
        return [step("set_skin", lambda r: r.get("say") or "Done.", name=sk)]
    t = TRAILER.sub("", FILLER.sub("", t)).strip()
    if not t:
        return None
    m = None

    def M(p):
        nonlocal m
        m = re.fullmatch(p, t)
        return m

    # ── undo: the last action this session, whoever ran it (alchemos_actions.undo_last) ──
    if M(UNDO):
        return [step("undo_last", lambda r: r.get("say") or "I couldn't put that back, sir.")]
    # ── chit-chat / dismiss ──
    if M(r"(?:never ?mind|cancel|nothing|forget it|stop|no thanks|that's all|that is all)"):
        return [step(None, "Very good, sir.")]
    if M(r"(?:thanks|thank you|cheers)"):
        return [step(None, "You're welcome, sir.")]
    # ── time ──
    if M(r"what(?:'s| is) the time|what time is it|time"):
        return [step(None, datetime.now().strftime("It's %-I:%M, sir."))]
    if M(r"what(?:'s| is) (?:the |today's )?(?:date|day)(?: today)?|what day is it(?: today)?"):
        return [step(None, datetime.now().strftime("It's %A, the %-d of %B."))]
    # ── media ──
    if M(r"(?:pause|stop)(?: the)?(?: music| song| playback| spotify| track)?"):
        return [step("media", "Paused.", action="pause")] if t != "stop" else None
    if M(r"(?:play|resume|unpause|continue)(?: the)?(?: music| song| spotify| playback)?|start (?:the |my )?(?:music|tunes)(?: again| back up)?"):
        return [step("media", "Resuming.", action="play")]
    if M(r"(?:next|skip)(?: this)?(?: song| track)?|(?:play )?(?:the )?next (?:song|track)"):
        return [step("media", "Next track.", action="next")]
    if M(r"(?:previous|go back|last)(?: song| track)?|(?:play )?(?:the )?(?:previous|last) (?:song|track)"):
        return [step("media", "Previous track.", action="previous")]
    if M(r"(?:turn (?:it|the volume|the music|the sound) up|volume up|louder|turn up the (?:volume|music))"):
        return [step("media", "Louder.", action="volume_up")]
    if M(r"(?:turn (?:it|the volume|the music|the sound) down|volume down|quieter|turn down the (?:volume|music))"):
        return [step("media", "Quieter.", action="volume_down")]
    if M(rf"(?:set |turn )?(?:the )?volume (?:to |at )?{NUM}(?: ?%| percent)?"):
        n = to_num(m.group(1))
        return [step("media", f"Volume {n:g}.", action="set_volume", value=n)] if n is not None else None
    if M(r"mute(?: the)?(?: sound| audio| volume| music)?"):
        return [step("media", "Muted.", action="mute")]
    if M(r"unmute(?: the)?(?: sound| audio| volume| music)?"):
        return [step("media", "Unmuted.", action="unmute")]
    if M(r"what(?:'s| is) (?:playing|this song|the song|this track|this)|what song is (?:this|playing)"):
        return [step("what_is_playing", _now_playing)]
    # ── audio devices (mcp/audio_devices.py): "switch audio to my headphones", "use my headset mic" ──
    a = _audio(t)
    if a is not None:
        return a
    # ── Spotify + DJ mode (mcp/spotify_api.py, core/dj.py): "like this song", "play discovery", "DJ for me" ──
    sp = _spotify(t)
    if sp is not None:
        return sp
    # ── lock / power / windows ──
    if M(rf"lock{SCREEN}|lock (?:it|up)"):
        return [step("lock_screen", "Locking.")]
    if M(rf"(?:suspend|go to sleep|sleep){SCREEN}|put{SCREEN} to sleep"):
        return [step("power", "Goodnight, sir.", action="suspend")]
    if M(rf"(?:shut ?down|power off|turn off){SCREEN}") and (t.startswith("shut") or "computer" in t or "pc" in t or "laptop" in t or "system" in t):
        return [step("power", "Shutting down.", action="shutdown")]
    if M(rf"(?:restart|reboot){SCREEN}"):
        return [step("power", "Restarting.", action="reboot")]
    if M(r"(?:log|sign) ?(?:me )?out"):
        return [step("power", "Logging out.", action="logout")]
    if M(r"close (?:this |the |that )?(?:window|app)"):
        return [step("close_focused_window", "Closed.")]
    # ── workspaces ──
    if M(rf"(?:go to |switch to |show |open |change to )?(?:the |a )?(?:workspace|desktop) (?:number )?{NUM}"):
        n = to_num(m.group(1))
        return [step("switch_workspace", f"Workspace {n:g}.", n=int(n))] if n is not None and n == int(n) else None
    if M(rf"(?:move|send|put) (?:this |the |that )?(?:window |app )?to (?:the |a )?(?:workspace|desktop) (?:number )?{NUM}"):
        n = to_num(m.group(1))
        return [step("move_window_to_workspace", f"Moved to {n:g}.", n=int(n))] if n is not None and n == int(n) else None
    # ── lights ──
    if M(rf"(?:turn |switch )?{LIGHTS} off|(?:turn|switch) off {LIGHTS}|kill {LIGHTS}"):
        return [step("lights", "Lights off.", action="off")]
    if M(rf"(?:turn |switch )?{LIGHTS} on|(?:turn|switch) on {LIGHTS}"):
        return [step("lights", "Lights on.", action="on")]
    if M(rf"dim {LIGHTS}|{LIGHTS} dim|dim {LIGHTS} down"):
        return [step("lights", "Dimmed.", action="brightness", value="30")]
    if M(rf"(?:brighten|raise) (?:{LIGHTS}|them|it)(?: up)?|{LIGHTS} (?:to )?(?:full|max(?:imum)?)(?: brightness)?|full brightness|"
         rf"make (?:{LIGHTS}|them|it) brighter|{LIGHTS} brighter|brighter"):
        return [step("lights", "Full brightness.", action="brightness", value="100")]
    if M(rf"(?:set |turn )?{LIGHTS} (?:brightness )?(?:to )?{NUM}(?: ?%| percent)"):
        n = to_num(m.group(1))
        return [step("lights", f"Lights at {n:g} percent.", action="brightness", value=f"{n:g}")] if n is not None else None
    if M(rf"(?:set |switch |put )?{LIGHTS} (?:to |on )?(music|theme|auto)(?: mode)?|(music|theme|auto) mode (?:for |on )?{LIGHTS}"):
        mode = m.group(1) or m.group(2)
        return [step("lights", f"Lights on {mode}.", action="mode", value=mode)]
    if M(rf"(?:set |switch |change |make )?{LIGHTS} (?:to |on )?(.+?)(?: theme| mode| colou?rs?)?"):
        name = A.match_preset(m.group(1))     # "set the lights to MARK III": the lights follow the theme
        return [step("set_theme", f"{_pretty(name)}, sir.", preset=name)] if name else None
    # ── VPN ──
    if M(r"(?:turn on|connect|enable|start|switch on)(?: to)?(?: the)?(?: proton)? ?vpn|vpn on|connect(?: to)? proton"):
        return [step("vpn", "Connecting Proton.", action="connect_proton")]
    if M(r"(?:turn off|disconnect|disable|stop|switch off)(?: from)?(?: the)?(?: proton| school)? ?vpn|vpn off|disconnect(?: from)? proton"):
        return [step("vpn", "Disconnecting the VPN.", action="disconnect")]
    if M(r"(?:connect|open|turn on|start)(?: to)?(?: the)? (?:school|uni|university|waterloo|uw) vpn(?: login)?"):
        return [step("vpn", "The login window is up, sir.", action="open_school_login")]
    if M(r"(?:what(?:'s| is) (?:the )?)?vpn(?: status)?|(?:is|it's|is it|it is|is my) (?:the )?vpn (?:on|connected|up|running|active|working)|"
         r"am i (?:on|connected to|using) (?:the )?vpn|(?:what(?:'s| is) )?the vpn (?:status|doing)"):
        return [step("vpn", _vpn_status, action="status")]
    # ── headphone EQ (alchemos-eq) ──
    EQW = r"(?:the |my )?(?:headphones? |sony )?eq"
    if M(rf"(?:is|it's|is it) {EQW} (?:on|off|active|enabled|working|running)|{EQW}(?: status)?|"
         rf"what(?:'s| is) {EQW} (?:doing|set to|status)|(?:what(?:'s| is) )?the status of {EQW}"):
        return [step("eq", _eq_status, action="status")]
    if M(rf"(?:turn|switch|put) {EQW} (?:back )?on|(?:turn|switch) (?:back )?on {EQW}|(?:re ?)?enable {EQW}|{EQW} (?:back )?on"):
        return [step("eq", "Headphone EQ on, sir.", action="on")]
    if M(rf"(?:turn|switch) {EQW} off|(?:turn|switch) off {EQW}|(?:disable|bypass|kill) {EQW}|{EQW} off"):
        return [step("eq", "Headphone EQ off, sir.", action="off")]
    if M(rf"(?:toggle|flip) {EQW}"):
        return [step("eq", lambda r: f"Headphone EQ {'on' if r.get('enabled') else 'off'}, sir.", action="toggle")]
    # bass: the low shelf on top of the EQ (alchemos-eq bass): "more bass", "less bass", "bass to 5", "reset bass"
    # ("base" is whisper's usual spelling of it)
    BASS = r"(?:the |my )?(?:headphones? )?ba(?:ss|se)"
    if M(rf"(?:reset|default) {BASS}|reset {BASS} to (?:the )?(?:default|normal)|{BASS} reset|"
         rf"(?:put|set) {BASS} back(?: to (?:the )?(?:default|normal))?|{BASS} back to (?:the )?(?:default|normal)"):
        return [step("eq", _eq_bass, action="bass", value="reset")]
    if M(rf"(?:(?:set|put|turn|make) )?{BASS} (?:to |at )?(plus \w+|\d+|max|maximum|full|zero|off|flat|\w+)(?: ?(?:db|dbs|decibels?))?|"
         rf"(?:set|put|turn) {BASS} (?:up |down )?to (plus \w+|\d+|max|maximum|full|zero|off|flat|\w+)(?: ?(?:db|dbs|decibels?))?"):
        n = _bass_level(m.group(1) or m.group(2))
        if n is not None:
            return [step("eq", _eq_bass, action="bass", value=str(n))]
    if M(rf"(?:(?:a )?(?:bit |little )?)?more ba(?:ss|se)|(?:turn|crank|bring|pump|bump|boost) up {BASS}(?: a (?:bit|little|notch))?|"
         rf"(?:turn|crank|bring|pump|bump) {BASS} up(?: a (?:bit|little|notch))?|{BASS} up|(?:boost|increase|raise) {BASS}|"
         rf"(?:give me|add) (?:some |a bit of |a little )?(?:more )?ba(?:ss|se)|"
         rf"make {BASS} (?:a (?:bit|little) )?(?:punchier|stronger|louder|heavier|bigger|deeper|fuller)|not enough ba(?:ss|se)"):
        return [step("eq", _eq_bass, action="bass", value=f"+{BASS_STEP}")]
    if M(rf"(?:(?:a )?(?:bit |little )?)?less ba(?:ss|se)|(?:turn|bring|take) down {BASS}(?: a (?:bit|little|notch))?|(?:take) {BASS} down(?: a (?:bit|little|notch))?|(?:turn|bring) {BASS} down(?: a (?:bit|little|notch))?|"
         rf"{BASS} down|(?:reduce|lower|decrease|cut) {BASS}|too much ba(?:ss|se)|{BASS} is too (?:much|loud|strong|heavy|boomy)"):
        return [step("eq", _eq_bass, action="bass", value=f"-{BASS_STEP}")]
    # ── Seasons: the snowballs and snowmen melt away (season clear) ──
    if M(SNOW_CLEAR):
        return [step("clear_snow", "Melting the snow away, sir.")]
    # ── screenshots (before themes / screen roles: "screenshot this screen" isn't a panel) ──
    sh = _screenshot(t)
    if sh is not None:
        return sh
    # ── theme ──
    if M(r"(?:set|change|switch|make)(?: the)? (?:theme|colou?rs?|hud) to (.+?)(?: theme)?|(?:switch to |use |activate )?(.+?) theme|theme (.+)"):
        name = A.match_preset(next(g for g in m.groups() if g))
        return [step("set_theme", f"{_pretty(name)}, sir.", preset=name)] if name else None
    # ── what a screen's HUD shows (Roles.qml), before widgets: "put music on the TV" ──
    r = _screen_role(t)
    if r is not None:
        return r
    # ── widgets (Widgets.qml) ──
    w = _widget(t)
    if w is not None:
        return w or None
    # ── timers ──
    if M(r"(?:timers?|reminders?) status|(?:what|which) (?:timers?|reminders?) (?:do i have|are (?:running|set|there))|"
         r"(?:list|show|check)(?: me)? (?:my |the )?(?:timers?|reminders?)|how (?:long|much time) (?:is |'s )?left(?: on (?:my |the )?timer)?|"
         r"how long (?:until|till|on) (?:my |the )?timer|(?:any|are there any) (?:timers?|reminders?)(?: running| set)?"):
        return [step("list_reminders", _timers)]
    if M(r"(?:set |start )?(?:a |an )?(?:timer|countdown)(?: for)? (.+?)(?: timer)?|(?:set |start )?(?:a |an )?(.+?) timer"):
        mins = duration_minutes(m.group(1) or m.group(2))
        return [step("set_timer", f"Timer set for {_spoken_minutes(mins)}.", minutes=round(mins, 2))] if mins else None
    if M(r"remind me in (.+?) to (.+)"):
        mins = duration_minutes(m.group(1))
        return [step("set_timer", f"I'll remind you in {_spoken_minutes(mins)}.", minutes=round(mins, 2),
                     label=m.group(2))] if mins else None
    # ── system ──
    if M(r"(?:what(?:'s| is) |that's |thats )?(?:my |the )?(?:cpu|processor|computer|laptop|pc) temperature|how hot is (?:my |the )?(?:cpu|computer|laptop|pc|processor)"):
        return [step("system_status", _cpu_temp)]
    if M(r"(?:what(?:'s| is) )?(?:my |the )?battery(?: level| status| percentage| life)?|how much battery(?: do i have| is left)?"):
        return [step("system_status", _battery)]
    # ── weather ──
    if M(r"(?:what(?:'s| is) )?(?:the )?(?:weather|forecast)(?: like)?(?: (?:today|now|outside|right now))?|how(?:'s| is) the weather(?: today| outside)?|"
         r"what(?:'s| is) it like outside|is it (?:cold|warm|hot|raining|snowing|nice)(?: outside| out)?(?: today)?"):
        return [step("weather", _weather_now)]
    if M(r"(?:what(?:'s| is) )?(?:the )?(?:weather|forecast)(?: like)? (?:for |like )?tomorrow|(?:will|is) it (?:going to )?(?:rain|snow|be cold|be warm)(?: tomorrow)?"):
        return [step("weather", _weather_tomorrow)]
    if M(r"(?:what(?:'s| is) )?(?:the )?(?:weather|forecast)(?: like)? (?:in|for|at) ([a-z][a-z .']{1,40})"):
        return [step("weather", _weather_now, place=m.group(1))]
    # ── browser (only when explicitly asked) ──
    if M(r"(?:open|ask|put|show|send) (?:it|that|this)(?: question)? in (?:the )?browser"):
        return [step("open_in_browser", "Opened in the browser.", query=last_query or "")]
    if M(r"(?:ask claude|search|look up) in (?:the )?browser (?:for |about )?(.+)|open (.+) in (?:the )?browser"):
        return [step("open_in_browser", "Opened in the browser.", query=m.group(1) or m.group(2))]
    # ── apps ──
    if M(r"(?:open|launch|start|run|bring up|pull up|fire up|load)(?: up)?(?: the| my)? (.+?)(?: app| application)?"):
        target = m.group(1)
        if re.search(r"\b(?:uw ?cs|cs servers?|school servers?|student servers?)\b", target):
            return [step("open_uwcs", "Opening VS Code on the CS servers.")]
        cmd, name = A.find_app(target)
        return [step("open_app", _opened(name), name=target)] if cmd else None
    if len(t.split()) <= 2:   # a bare app name, exact matches only
        if t in A.ALIASES or t in A.apps():
            return [step("open_app", f"Opening {t.title()}.", name=t)]
    return None


def _where(t):
    """Strip a trailing screen / position: 'show a clock on monitor 2 top right' → ('show a clock', 'monitor 2', 'top right')."""
    screen = pos = ""
    for _ in range(3):
        m = re.search(rf"\s+(?:on|to|onto|in|at|of|over to)\s+({WSCREEN})$", t)
        if m and not screen:
            screen, t = m.group(1), t[:m.start()]
            continue
        m = re.search(rf"\s+(?:in|at|to|on|into)\s+({WPOS})$", t)
        if m and not pos:
            pos, t = m.group(1), t[:m.start()]
            continue
        break
    return t, screen, pos


def _on(screen):
    role = A.norm_screen(screen) if screen else ""
    return {"main": " on the main monitor", "diag": " on the second monitor", "media": " on the laptop screen"}.get(role or "", "")


# Screen roles (set_screen_role) vs widgets. Widget: the word "widget" or a widget-only thing (timer, note…).
# Role: the TV, "screen", "panel", "HUD", "set <screen> to <role>", "nothing / none / auto on". Anything else
# that could be either ("put music on monitor 2") asks "Panel or widget?" once; Orrin remembers the answer.
RROLE = (r"(?:the |a |an |my )?(?:arc reactor|reactor|alchemical circle|astrolabe|clock|stats|statistics|system stats|diagnostics|telemetry|music|media|"
         r"audio|now playing|visuali[sz]er|player|nothing|none|blank|auto|automatic|default)(?: deck| panel| hud| wall| view)?")
RSCREEN = (r"(?:the |my )?(?:tv|t v|television|telly|i ?pad(?: screen| display)?|tablet|laptop(?: screen| display)?|(?:built in|internal) (?:screen|display)|"
           r"(?:main|primary|first|left|second|middle) (?:monitor|screen|display)|(?:monitor|screen|display) (?:1|one|2|two|3|three)|"
           r"(?:this|current) (?:monitor|screen|display)|this one)")
RVERB = r"(?:put|show|set|switch|change|make|display|use|give me|throw|pull up|bring up|i want)(?: up)?"
WIDGET_ONLY = re.compile(r"\b(?:widgets?|timers?|countdown|stopwatch|notes?|sticky|analog|card)\b")
ROLE_SIGNAL = re.compile(r"\b(?:tv|t v|television|telly|screen|panel|hud)\b")
CHOICE_PANEL = re.compile(r"(?:the |a )?(?:panel|screen|hud|role|whole screen|the whole thing|first one|the first)(?: one)?")
CHOICE_WIDGET = re.compile(r"(?:the |a )?(?:widget|card|little one|small one|second one|the second)(?: one)?")


def _role_said(role, screen):
    where = {"tv": "the TV", "ipad": "the iPad screen", "laptop": "the laptop screen", "current": "this screen", "main": "the main monitor",
             "diag": "the second monitor"}.get(screen, screen)
    if role == "none":
        return f"Clearing {where}, sir."
    if role == "auto":
        return f"{where[0].upper() + where[1:]} is back on automatic."
    return f"{ {'clock': 'Clock', 'stats': 'Diagnostics', 'music': 'Music'}[role] } on {where}."


def _screen_role(t):
    """Screen-role command → [step]; ambiguous with a widget → [ask step carrying "choice"]; None = not one."""
    if WIDGET_ONLY.search(t):
        return None
    set_form = False
    m = re.fullmatch(rf"(?:{RVERB} )?({RROLE}) (?:on|onto|to|for|over to) ({RSCREEN})", t)
    if m:
        role_w, scr_w = m.group(1), m.group(2)
    else:
        m = re.fullmatch(rf"(?:(?:set|switch|change|make|turn|put) )?({RSCREEN}) (?:to|into|as|on|shows?|showing) ({RROLE})", t)
        if not m:
            return None
        scr_w, role_w, set_form = m.group(1), m.group(2), True
    role, scr = A.norm_role(role_w), A.norm_role_screen(scr_w)
    if role is None or scr is None:
        return None
    panel = step("set_screen_role", _role_said(role, scr), screen=scr, role=role)
    if set_form or role in ("none", "auto") or ROLE_SIGNAL.search(t):
        return [panel]
    widget = _widget(t)
    if not widget:
        return [panel]
    return [{"tool": None, "args": {}, "say": "Panel or widget, sir?", "choice": {"text": t, "panel": [panel], "widget": widget}}]


def choice_answer(text):
    """Reply to "Panel or widget?" → "panel" | "widget" | None (something else: drop the question)."""
    t = TRAILER.sub("", FILLER.sub("", norm(text))).strip()
    t = re.sub(r"^(?:make it|use|i mean|i meant|the answer is|a|the) ", "", t)
    if CHOICE_PANEL.fullmatch(t):
        return "panel"
    if CHOICE_WIDGET.fullmatch(t):
        return "widget"
    return None


def _widget(t):
    """Widget commands → steps; [] = it's a widget command but not one the fast path can do; None = not one."""
    rest, scr, pos = _where(t)
    where = dict(screen=scr, position=pos)
    m = None
    # "start the music" / "kill the music" is playback, not the media widget: with these verbs a bare
    # music word needs "widget" / "card" / "player" or a screen / position to mean the widget
    if not scr and not pos and BARE_MUSIC.fullmatch(rest):
        return None

    def W(p):
        nonlocal m
        m = re.fullmatch(p, rest)
        return m
    show = r"(?:show|put|add|display|open|give me|bring up|pull up|start|set up|pop up|throw up)(?: me)?(?: up)?"
    # timer, when a screen / position is given ("set a timer for 10 minutes on monitor 2")
    if (scr or pos) and W(rf"(?:set |start |{show} )?(?:a |an |the )?(?:timer|countdown)(?: for)? (.+?)(?: timer)?|"
                         rf"(?:set |start |{show} )?(?:a |an )?(.+?) (?:timer|countdown)"):
        mins = duration_minutes(m.group(1) or m.group(2) or "")
        if mins:
            return [step("set_timer", f"Timer set for {_spoken_minutes(mins)}{_on(scr)}.", minutes=round(mins, 2), **where)]
    # move / pin
    if (scr or pos) and W(rf"(?:move|send|drag|shift) (?:the |my |that |this )?{WTYPE}|(?:put|bring) (?:the |my |that |this ){WTYPE}"):
        kind = m.group(1) or m.group(2)
        target = WTARGET.get(kind, kind)
        if target == "projects" and not A.widget_showing("projects"):     # not a panel either: one is up or it's an add
            return [step("widget_add", f"Projects{_on(scr)}.", type="projects", **where)]
        return [step("widget_move", "Moved.", target=target, **where)]
    # Whisper drops articles: "put weather in the centre of the laptop screen" moves it if one is up;
    # with none showing it's an add ("put music on monitor 2" → a now-playing card), below
    if (scr or pos) and W(rf"(?:put|bring) {WTYPE}"):
        target = WTARGET.get(m.group(1), m.group(1))
        if target != "all" and A.widget_showing(target):
            return [step("widget_move", "Moved.", target=target, **where)]
    if W(rf"(?:make|set) (?:the |my |that |this )?{WTYPE} (bigger|larger|smaller|big|large|huge|giant|small|tiny|normal|normal size|full size|full screen)|"
         rf"(enlarge|grow|expand|maximi[sz]e|shrink|minimi[sz]e) (?:the |my |that |this )?{WTYPE}"):
        kind = m.group(1) or m.group(4)
        word = m.group(2) or {"enlarge": "bigger", "grow": "bigger", "expand": "bigger", "shrink": "smaller"}.get(m.group(3), "")
        if not word:
            word = "huge" if m.group(3).startswith("maxim") else "small"
        size = {"larger": "bigger", "big": "large", "giant": "huge", "tiny": "small", "normal size": "normal",
                "full size": "huge", "full screen": "huge"}.get(word, word)
        return [step("widget_move", "Done.", target=WTARGET.get(kind, kind), size=size)]
    if W(rf"(pin|unpin) (?:the |my |that |this )?{WTYPE}(?: (?:on top|to the top|above (?:the )?windows))?"):
        target = WTARGET.get(m.group(2), m.group(2))
        on = m.group(1) == "pin"
        return [step("widget_move", "Pinned above your windows." if on else "Unpinned.", target=target, pinned=on)]
    # clocks: "show a clock", "show an analog clock", "show New York time", "show a Tokyo clock", "a clock for London"
    if W(rf"{show} (?:a |an |the )?{WSIZE}(?:(analog|analogue|digital) )?clock(?: for (.+))?|"
         rf"{show} (?:the )?time (?:in|for) (.+)|{show} (?:a |an |the )?(?!a |an |the |big |large |huge |small )(.+?) (?:time|clock)"):
        size, style, city = WSIZES.get(m.group(1) or "", ""), m.group(2), m.group(3) or m.group(4) or m.group(5)
        if city and city in ("local", "current"):
            city = None
        if city and not A.city_tz(city):
            return []                          # Claude can work out an odd place name
        name = city.title() if city else ""
        return [step("widget_add", f"{name + ' time' if name else 'Clock'}{_on(scr)}.", type="clock",
                     tz=city or "", analog=bool(style and style.startswith("analog")), size=size, **where)]
    if W(rf"{show} (?:a |an |the )?{WSIZE}stopwatch"):
        return [step("widget_add", f"Stopwatch running{_on(scr)}.", type="stopwatch", size=WSIZES.get(m.group(1) or "", ""), **where)]
    if W(rf"{show} (?:the |a |my )?{WSIZE}(?:now playing|music|media|song|spotify)(?: widget| player| card| info)?"):
        return [step("widget_add", f"Now playing{_on(scr)}.", type="media", size=WSIZES.get(m.group(1) or "", ""), **where)]
    if W(rf"{show} (?:the |my |a )?{WSIZE}(?:system |computer |pc )?(?:stats|statistics|system monitor|system info|system status|cpu and ram|dashboard|diagnostics)(?: widget| card| dashboard)?"):
        size = WSIZES.get(m.group(1) or "", "") or ("huge" if re.search(r"dashboard|diagnostics", rest) else "")
        return [step("widget_add", f"{'Diagnostics dashboard' if size == 'huge' else 'System stats'}{_on(scr)}.", type="stats", size=size, **where)]
    for words, kind, name in NEW_WIDGETS:
        if W(rf"{show} (?:the |a |an |my )?{WSIZE}(?:{words}) (?:widget|card)"):
            return [step("widget_add", f"{name}{_on(scr)}.", type=kind, size=WSIZES.get(m.group(1) or "", ""), **where)]
    # the projects card is never a screen role or a question once a screen / position is named
    if (scr or pos) and W(rf"(?:{show}|put) (?:the |a |my )?{WSIZE}projects?(?: tracker| list)?"):
        return [step("widget_add", f"Projects{_on(scr)}.", type="projects", size=WSIZES.get(m.group(1) or "", ""), **where)]
    if W(r"(?:add|make|put up|create|leave|show|pin up|write)(?: me)? (?:a )?(?:sticky )?note(?: saying| that says| reading| with| to)? (.+)"):
        text = m.group(1).strip()
        return [step("widget_add", f"Noted{_on(scr)}.", type="note", text=text[:1].upper() + text[1:], **where)]
    # reset the layout (positions only: nothing is closed)
    if not scr and not pos and W(r"(?:reset|restore|tidy(?: up)?|re ?arrange|clean up) (?:the |my |all (?:the |my )?)?(?:widgets?|widget (?:layout|positions?)|"
                                 r"layout of (?:the |my )?widgets|widgets? layout)|(?:put|move) (?:the |my |all (?:the |my )?)?widgets back(?: where they (?:were|belong)| to (?:their )?defaults?)?"):
        return [step("widget_reset", "Widgets back in their places, sir.")]
    # remove / clear
    if W(rf"(?:remove|close|hide|get rid of|dismiss|delete|cancel|kill|clear|take down) (?:the |my |that |this |all (?:the |my )?)?{WTYPE}"):
        target = WTARGET.get(m.group(1), m.group(1))
        return [step("widget_remove", "Cleared." if target == "all" else "Removed.", target=target, screen=scr)]
    if (scr and W(r"clear(?: off)?(?: (?:all|everything|the widgets|all widgets))?")) or W(r"clear (?:all )?(?:the |my )?widgets"):
        return [step("widget_remove", "Cleared.", target="all", screen=scr)]
    m = re.fullmatch(rf"clear(?: off| up)? ({WSCREEN})", t)       # "clear monitor 2"
    if m:
        return [step("widget_remove", "Cleared.", target="all", screen=m.group(1))]
    return None


# Audio routing. Device words are a closed list, so "put music on the TV" (a screen role) and
# "connect my headphones" (Bluetooth) never land here; "the TV" needs an audio word in front.
ADEV = (r"(?:the |my |our )?(head ?phones?|head ?sets?|ear ?buds?|ear ?phones?|air ?pods?|sonys?|"
        r"(?:room |bluetooth |google |nest |laptop |built in |computer |monitor |tv )?speakers?|google home|nest|"
        r"laptop|built in|bluetooth|usb(?: audio| dongle)?|tv|television|hdmi|monitor)")
ASOUND = r"(?:the |my )?(?:audio|sound|output|music|playback|everything|it)"
AMIC = r"(?:mic|microphone|input|mike)"


def _audio(t):
    m = None

    def M(p):
        nonlocal m
        m = re.fullmatch(p, t)
        return m
    # microphone first: "use my headset mic", "switch the mic to the laptop", "headset mic"
    if (M(rf"(?:use|switch to|change to|go to|set) (?:the |my )?(head ?sets?|head ?phones?|laptop|built in|usb|bluetooth|computer|internal) {AMIC}") or
            M(rf"(?:switch|change|set|move|put) (?:the |my )?{AMIC} (?:to|on|over to) {ADEV}(?: {AMIC})?") or
            M(rf"(?:back to |use )?(?:the |my )?(laptop|built in|internal) {AMIC}(?: again)?")):
        return [step("set_audio_input", lambda r: A.audio_said(r, mic=True), device=m.group(1))]
    # output
    if (M(rf"(?:switch|change|move|send|put|route|set|play|output) {ASOUND} (?:to|on|onto|through|over to|out of|out through) {ADEV}") or
            M(rf"(?:switch|change|go|move) (?:back )?(?:the audio |the sound |audio |sound )?(?:over )?to {ADEV}(?: audio| output| sound)?") or
            M(rf"(?:back to|use|play (?:it |audio |sound |music )?(?:on|through)|audio (?:to|on)|sound (?:to|on)|output to) {ADEV}(?: audio| output| sound| instead| again)?")):
        dev = m.group(1)
        if re.fullmatch(r"(?:tv|television|hdmi|monitor)", dev) and not re.search(r"audio|sound|output|playback|speaker", t):
            return None                     # "switch to the TV" alone could be a screen role: Claude decides
        return [step("set_audio_output", lambda r: A.audio_said(r), device=dev)]
    if M(r"(?:what|which) (?:audio |sound )?(?:devices?|outputs?|mics?|microphones?) (?:do i have|are there|are connected|is (?:it|that) (?:using|on))|"
         r"list (?:the |my )?(?:audio|sound) (?:devices|outputs)|where(?:'s| is) (?:the )?(?:audio|sound) (?:going|playing)"):
        return [step("list_audio_devices", _audio_list)]
    return None


def _said(default):
    """A step's spoken reply: the tool's own "say" line (Spotify / DJ results carry one), else default."""
    return lambda r: r.get("say") or default


def _dj_status(r):
    if not r.get("active"):
        return "DJ mode is off, sir." if not r.get("building") else "I'm still putting the set together, sir."
    line = f"{r.get('set') or 'The set'}, sir." + (f" Now: {r['now']}." if r.get("now") else "")
    if r.get("next"):
        line += " Then " + ", then ".join(r["next"][:2]) + "."
    return line


DJ_MOOD_WORDS = (r"chill|upbeat|relaxing|relaxed|calm|energetic|sad|happy|mellow|dark|fun|loud|soft|heavy|old school|"
                 r"fast|slow|moody|dreamy|groovy|funky|angry|romantic|nostalgic|summery|cosy|cozy|epic|hype")
SP_DEVICE = r"laptop|computer|pc|google home|room speaker|speaker|nest|tv|phone"
NOT_MUSIC = re.compile(r"\b(?:game|video|movie|film|episode|youtube|netflix|show|podcast|audiobook|trailer)\b")
VAGUE = {"music", "something", "it", "this", "that", "the music", "spotify", "some music", "a song", "songs", "some songs",
         "anything", "whatever", "tunes", "some tunes", "a playlist", "a mix", "something else", "the radio"}


def _spotify(t):
    m = None

    def M(p):
        nonlocal m
        m = re.fullmatch(p, t)
        return m
    # DJ mode
    if M(r"(?:be my dj|(?:start |turn on |begin |go into )?(?:the )?dj(?: mode)?(?: for me| on| please)?|"
         r"dj (?:for me|something|it up|a set)|(?:start|turn on|do) (?:a )?dj set)"):
        return [step("dj_start", _said("DJ mode, sir."), mood="")]
    if M(r"(?:stop|end|turn off|exit|kill|quit|cancel|switch off) (?:the )?dj(?: mode| set)?|(?:no more|enough) dj|dj (?:mode )?off"):
        return [step("dj_stop", _said("DJ mode off, sir."))]
    if M(r"(?:more (?:like this|of this|songs like this|tracks like this|like that|of that)(?: one| song| track)?|"
         r"(?:play|give me|find me) more (?:songs |music |tracks |stuff )?like this(?: one| song)?)"):
        return [step("dj_adjust", _said("More like this, sir."), direction="more")]
    if M(r"(?:less (?:of )?(?:this|that|like this)(?: kind of (?:music|stuff))?|(?:not|no more) (?:this|like this|of this)(?: kind of (?:music|stuff))?|"
         r"(?:i )?(?:don't|do not) (?:like|want) this (?:kind of )?(?:music|stuff|vibe|genre))"):
        return [step("dj_adjust", _said("Changing it up, sir."), direction="less")]
    if M(r"keep (?:this|the) (?:vibe|mood|energy|feel)(?: going)?|keep it like this|stay with this (?:vibe|mood)"):
        return [step("dj_keep", _said("Keeping this vibe, sir."))]
    if M(r"save (?:this|the) (?:vibe|mood|set) as (?:a |my )?(.+?)(?: mood| vibe| preset)?"):
        return [step("dj_save_mood", _said("Saved, sir."), name=m.group(1))]
    if M(r"(?:set )?dj (?:chatter|talk(?:ing)?|commentary|voice) (?:to )?(off|rare|normal|on|less|more)"):
        return [step("dj_chatter", _said("Very good, sir."), level=m.group(1))]
    if M(r"(?:stop|quit|no more|don't keep) talking between (?:songs|tracks)|(?:be )?quiet between (?:songs|tracks)"):
        return [step("dj_chatter", _said("Very good, sir."), level="off")]
    if M(r"talk (more|less) between (?:songs|tracks)"):
        return [step("dj_chatter", _said("Very good, sir."), level="normal" if m.group(1) == "more" else "rare")]
    if M(r"what(?:'s| is) (?:playing |coming up |up )?next on the (?:set|dj)|what(?:'s| is) (?:the )?next (?:song|track)(?: on the (?:set|dj))?|"
         r"what(?:'s| is) playing next|what(?:'s| is) (?:the )?dj (?:set|playing)|what(?:'s| is) (?:on )?the (?:dj )?set|what set is this"):
        return [step("dj_status", _dj_status)]
    if M(rf"(?:dj|play|put on|throw on|queue up|give me)(?: me)? (?:some ?thing|some music|music|some tunes|tunes|a mix|a set|a playlist|"
         rf"some songs|songs)(?: (?:for|to|while(?: i'm| i am| i)?|when(?: i'm| i am| i)?) (?:me )?(?:to )?(.+?))?"):
        return [step("dj_start", _said("Putting a set together, sir."), mood=m.group(1) or "")]
    if M(rf"(?:dj|play|put on|throw on)(?: me)? (?:some ?thing|some music|music|a mix|a set) (?:a (?:bit|little) )?((?:{DJ_MOOD_WORDS})\b.*)"):
        return [step("dj_start", _said("Putting a set together, sir."), mood=m.group(1))]
    if M(r"(?:play|put on|throw on|queue up|dj)(?: me)? (?:some |a |my )?(\w+(?: \w+){0,2}) (music|mix|set|vibes|tunes)"):
        try:
            from core.dj import match_mood
            key, _ = match_mood(m.group(1))
        except Exception:
            key = None
        if key or m.group(2) != "mix":       # "some jazz music" is a vibe, not a search for a song called that
            return [step("dj_start", _said("Putting a set together, sir."), mood=key or f"{m.group(1)} music")]
    # library
    if M(r"(?:like|heart|love|save) (?:this|that|the)(?: song| track| one)?(?: (?:to|in) (?:my )?(?:liked songs|library|favou?rites))?|"
         r"add (?:this|the|that) (?:song|track) to (?:my )?(?:liked songs|library|favou?rites)|i (?:really )?like this (?:song|track), save it"):
        return [step("spotify_like", _said("Saved, sir."))]
    if M(r"(?:unlike|unsave|un like|un save) (?:this|that|the)(?: song| track)?|remove (?:this|that|the) (?:song|track) from (?:my )?(?:liked songs|library|favou?rites)"):
        return [step("spotify_like", _said("Removed, sir."), remove=True)]
    # playback modes
    if M(r"(?:turn |switch |put )?shuffle (on|off)|turn (on|off) shuffle|shuffle(?: it| this| the music| my music| on)?|(?:stop|no more) shuffl(?:e|ing)"):
        on = not (re.search(r"\boff\b|stop|no more", t))
        return [step("spotify_player", "Shuffle on." if on else "Shuffle off.", action="shuffle_on" if on else "shuffle_off")]
    if M(r"(?:repeat|loop) (?:this|the) (?:song|track|one)|(?:put )?(?:this|the) (?:song|track) on (?:repeat|loop)|(?:repeat|loop) it"):
        return [step("spotify_player", "On repeat, sir.", action="repeat_track")]
    if M(r"(?:repeat|loop) (?:this|the) (?:album|playlist)"):
        return [step("spotify_player", "Repeating it, sir.", action="repeat_context")]
    if M(r"(?:turn off|stop|no more|switch off) (?:repeat|repeating|looping|the loop)|repeat off"):
        return [step("spotify_player", "Repeat off.", action="repeat_off")]
    if M(rf"(?:skip|go|jump|fast forward)(?: ahead| forward)? {NUM} seconds?(?: ahead| forward)?"):
        n = to_num(m.group(1))
        return [step("spotify_player", "Forward.", action="forward", value=n)] if n else None
    if M(rf"(?:rewind|go back|skip back|jump back)(?: by)? {NUM} seconds?"):
        n = to_num(m.group(1))
        return [step("spotify_player", "Back.", action="back", value=n)] if n else None
    if M(r"restart (?:this|the) (?:song|track)|(?:play|start) (?:this|the) (?:song|track) (?:again|from the (?:start|beginning|top))|from the top"):
        return [step("spotify_player", "From the top.", action="restart")]
    if M(rf"(?:set )?(?:the )?spotify(?:'s)? volume (?:to |at )?{NUM}(?: ?%| percent)?"):
        n = to_num(m.group(1))
        return [step("spotify_player", f"Spotify at {n:g} percent.", action="volume", value=n)] if n is not None else None
    # Spotify Connect: only when Spotify is named or it's a cast; "play it on the speaker" stays audio routing
    if M(rf"(?:play|move|switch|send|transfer|put|cast) spotify (?:on|to|over to|onto) (?:the |my )?(.+)|spotify on (?:the |my )?(.+)|"
         rf"cast (?:the music|music|it|this|the song) (?:to|on|onto) (?:the |my )?(.+)"):
        dev = next(g for g in m.groups() if g)
        return [step("spotify_transfer", _said("Moved, sir."), device=dev)]
    # queue
    if M(r"(?:add|queue|put) (.+?) (?:to|in|on|onto) (?:the |my )?queue|queue(?: up)? (?!up\b)(.+)|play (.+?) next"):
        q = next(g for g in m.groups() if g)
        if q in VAGUE or NOT_MUSIC.search(q) or q in ("the", "the song", "the track", "this song"):
            return None
        return [step("spotify_queue", _said("Queued, sir."), query=q)]
    # play X
    if M(rf"(?:play|put on|throw on|start playing|listen to)(?: me| us)? (.+?)(?: on spotify)?(?: (?:on|through) (?:the |my )?({SP_DEVICE}))?"):
        q, dev = m.group(1), m.group(2) or ""
        if q in VAGUE or NOT_MUSIC.search(q) or re.fullmatch(r"(?:the )?(?:next|previous|last) (?:song|track)|it again|again", q):
            return None
        return [step("spotify_play", _said("Playing, sir."), query=q, kind="any", device=dev)]
    return None


def _audio_list(r):
    outs = [d for d in r.get("outputs", []) if d["available"]]
    cur = next((d for d in outs if d["default"]), None)
    mic = next((d for d in r.get("inputs", []) if d["default"]), None)
    line = f"Sound is on {cur['label']}" if cur else "No output is set"
    if mic:
        line += f", microphone {mic['label']}"
    others = [d["label"] for d in outs if not d["default"]]
    return line + (". Also available: " + ", ".join(others) + "." if others else ".")


SHOT = r"(?:screen ?shots?|screen ?caps?|screen (?:capture|grab)|screengrab|print ?screen)"
SHOT_DO = r"(?:take|grab|get|capture|snap|make|do)(?: me| us)?(?: a| an| another| one more)?"
SHOT_WHAT = (r"(?:(?:this|the|my|that|a|an|current|whole|full|entire|focused|active|open|selected|one) ){0,2}"
             r"(?:(window|app)|(monitor|screen|display|desktop)|(region|area|part|bit|selection|section|box|portion))")
SHOT_MARK = r"(?:annotate|mark(?: it)? up|markup|draw on|edit|highlight)(?: it| that)?"
SHOT_SAY = {"region": "Select the area, sir.", "annotate": "Select the area to mark up, sir."}


def _screenshot(t):
    """"take a screenshot" → region (like Print), "screenshot this monitor" → screen, "… this window" → window,
    "… and annotate it" → annotate. None = not a screenshot request."""
    def F(p):
        return re.fullmatch(p, t)
    m = (F(rf"(?:{SHOT_DO} )?{SHOT}(?: (?:of|on|from))?(?: {SHOT_WHAT})?(?: (?:i'm|i am) (?:on|in|using)| here)?"
           rf"(?: (?:and|to|then) {SHOT_MARK})?")
         or F(rf"(?:capture|snap|screenshot) {SHOT_WHAT}(?: (?:i'm|i am) (?:on|in|using)| here)?")
         or F(rf"{SHOT_MARK} (?:a |the )?{SHOT}"))
    if not m:
        return None
    g = m.groups() if m.re.groups else ()
    if re.search(SHOT_MARK, t):
        mode = "annotate"
    elif g and g[0]:
        mode = "window"
    elif g and len(g) > 1 and g[1]:
        mode = "screen"
    else:
        mode = "region"
    if mode in SHOT_SAY:
        return [step("screenshot", SHOT_SAY[mode], mode=mode)]
    return [step("screenshot", "Window captured, sir." if mode == "window" else "Captured, sir.", mode=mode)]


def _pretty(name):
    return " ".join(w if re.fullmatch(r"[IVX]+", w) else w.title() for w in (name or "").split())


def _opened(name):
    return lambda r: f"{name.title()} is up, sir." if "is up" in str(r.get("result", "")) else f"Opening {name.title()}."


def _timers(r):
    items = r.get("items") or []
    if not items:
        return "No timers running, sir."
    def one(i):
        left = max(0.0, i["minutes_left"])
        what = "" if i["text"] in ("timer", "") else f" for {i['text']}" if i["kind"] == "timer" else f": {i['text']}"
        return f"{'a timer' if i['kind'] == 'timer' else 'a reminder'}{what}, {_spoken_minutes(round(left)) if left >= 1 else 'under a minute'} left"
    head = "You have " if len(items) == 1 else f"You have {len(items)}: "
    return head + "; ".join(one(i) for i in items[:3]) + "."


def _cpu_temp(r):
    c = (r.get("temps") or {}).get("cpu_c")
    return f"The CPU is at {c} degrees, sir, at {r.get('cpu_percent', 0):g}% load." if c else "I can't read the CPU temperature, sir."


def _battery(r):
    b = r.get("battery")
    if not b:
        return "There's no battery reading, sir."
    return f"Battery at {b['percent']}%, {'charging' if b['status'] == 'charging' else b['status'] if b['ac'] else 'on battery'}."


def _weather_now(r):
    n, d = r["now"], r["today"]
    rain = f" {d['rain_chance_pct']}% chance of rain." if (d.get("rain_chance_pct") or 0) >= 30 else ""
    feels = f", feels like {n['feels_like_c']}" if abs(n["feels_like_c"] - n["temp_c"]) >= 3 else ""
    return f"{n['temp_c']}°C and {n['sky']} in {r['place']}{feels}. High of {d['high_c']}, low of {d['low_c']}.{rain}"


def _weather_tomorrow(r):
    d = r["tomorrow"]
    rain = f", {d['rain_chance_pct']}% chance of rain" if (d.get("rain_chance_pct") or 0) >= 20 else ""
    return f"Tomorrow in {r['place']}: {d['sky']}, high of {d['high_c']}, low of {d['low_c']}{rain}."


def _spoken_minutes(m):
    if m < 1:
        return f"{round(m * 60)} seconds"
    if m >= 60 and m % 60 == 0:
        h = int(m // 60)
        return f"{h} hour{'s' if h > 1 else ''}"
    if m >= 60:
        return f"{int(m // 60)} hour{'s' if m >= 120 else ''} {round(m % 60)} minutes"
    return f"{m:g} minute{'s' if m != 1 else ''}"


def match(text, last_query=""):
    t = norm(text)
    if not t or (INTEGRATION_INTENT.search(t) and not WIDGET_WORD.search(t)):
        return None
    whole = _clause(t, last_query)
    if whole:
        return whole
    parts = [p for p in re.split(r"\s*(?:,|\band then\b|\bthen\b|\band\b|\balso\b)\s*", t) if p.strip()]
    if len(parts) < 2:
        return None
    steps = []
    for p in parts:
        s = _clause(p, last_query)
        if not s or s[0]["tool"] is None:
            return None
        steps += s
    return steps
