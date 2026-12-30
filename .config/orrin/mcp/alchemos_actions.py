"""
AlchemOS actions for Orrin: the explicit allowlist of things it may do.

Each action validates its arguments, then wraps an existing command or HUD IPC
call (hyprctl, qs ipc, alchemos-govee, alchemos-vpn, playerctl, wpctl, the uwcs fish
function). Nothing here runs a shell string built from arguments. Used by the
MCP server (alchemos_tools.py) and directly by Orrin's no-AI fast path.

Every action returns a dict: {"ok": True, ...} or {"ok": False, "error": "..."}.
With ALCHEMOS_DRY_RUN=1 (or set_dry_run(True)) actions validate, then report what
they would do instead of doing it.
"""
import configparser
import difflib
import glob
import json
import os
import re
import shlex
import subprocess
import time
import urllib.parse
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path

import orrin_db as db

HOME = Path.home()
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
DRY_RUN = os.environ.get("ALCHEMOS_DRY_RUN") == "1"
CLAUDE_URL = "https://claude.ai/new"


def set_dry_run(on):
    global DRY_RUN
    DRY_RUN = bool(on)


class Invalid(ValueError):
    """A tool argument outside the allowlist."""


# ── plumbing ───────────────────────────────────
def _run(cmd, timeout=6):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except FileNotFoundError:
        return 127, "", f"{cmd[0]} not installed"
    except subprocess.TimeoutExpired:
        return 124, "", f"{cmd[0]} timed out"


def _do(would, cmd, ok_msg=None, timeout=6):
    """Run cmd (a list, no shell) unless dry-running; result dict either way."""
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": would}
    rc, out, err = _run(cmd, timeout)
    if rc != 0:
        return {"ok": False, "error": (err or out or f"exit {rc}")[-300:]}
    return {"ok": True, "result": ok_msg or out or "done"}


def _qs(target, fn, *args):
    return ["qs", "ipc", "call", target, fn, *[str(a) for a in args]]


def _lua(s):
    """A Lua string literal, for Hyprland's Lua dispatchers (hyprctl dispatch 'hl.dsp…')."""
    s = str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r")
    return f'"{s}"'


def _hypr_dispatch(dsp):
    return ["hyprctl", "dispatch", dsp]


def _hypr_exec(cmd, workspace=0):
    """Start a program through Hyprland so it isn't a child of Orrin. workspace: open it there (a rule on the
    exec, so a slow app like Steam still lands there if he moves on before it maps)."""
    if workspace:
        return _hypr_dispatch(f"hl.dsp.exec_cmd({_lua(cmd)}, {{ workspace = {_lua(str(workspace))} }})")
    return _hypr_dispatch(f"hl.dsp.exec_cmd({_lua(cmd)})")


def _norm(s):
    s = s.lower().strip()
    s = re.sub(r"[^\w\s']", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def _int(v, lo, hi, what):
    try:
        n = int(float(v))
    except (TypeError, ValueError):
        raise Invalid(f"{what} must be a number from {lo} to {hi}")
    if not lo <= n <= hi:
        raise Invalid(f"{what} must be from {lo} to {hi}")
    return n


def _choice(v, options, what):
    v = str(v or "").strip().lower().replace(" ", "_").replace("-", "_")
    if v not in options:
        raise Invalid(f"{what} must be one of: {', '.join(options)}")
    return v


def safe(fn):
    """Turn validation errors / surprises into {"ok": False} results."""
    def wrapper(*a, **kw):
        try:
            return fn(*a, **kw)
        except Invalid as e:
            return {"ok": False, "error": str(e)}
        except Exception as e:  # never crash the caller over one tool
            return {"ok": False, "error": f"{type(e).__name__}: {e}"[:300]}
    wrapper.__name__, wrapper.__doc__ = fn.__name__, fn.__doc__
    wrapper.__wrapped__ = fn
    return wrapper


# ── apps ───────────────────────────────────────
ALIASES = {
    "claude": f"zen-browser --new-window {CLAUDE_URL}",
    "claude code": "kitty -e claude",
    "code": "code", "vs code": "code", "vscode": "code", "v s code": "code",
    "visual studio code": "code", "visual studio": "code",
    "browser": "zen-browser", "zen": "zen-browser", "web": "zen-browser", "internet": "zen-browser",
    "terminal": "kitty", "kitty": "kitty", "console": "kitty",
    "files": "dolphin", "file manager": "dolphin", "dolphin": "dolphin",
    "spotify": "spotify-launcher", "music": "spotify-launcher",
    "steam": "steam", "games": "steam",
    "discord": "discord",
    "settings": "systemsettings", "system settings": "systemsettings",
}
_APPS = None


def apps():
    """name → command for every installed app (.desktop files), cached."""
    global _APPS
    if _APPS is not None:
        return _APPS
    found = {}
    for d in ["/usr/share/applications", str(HOME / ".local/share/applications"),
              "/var/lib/flatpak/exports/share/applications"]:
        for path in glob.glob(os.path.join(d, "*.desktop")):
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cp.read(path, encoding="utf-8")
                e = cp["Desktop Entry"]
            except Exception:
                continue
            if e.get("Type", "") != "Application" or e.get("NoDisplay", "false").lower() == "true":
                continue
            name, exe = e.get("Name"), e.get("Exec")
            if not name or not exe:
                continue
            exe = re.sub(r"\s*%[a-zA-Z]", "", exe).strip()
            found.setdefault(_norm(name), exe)
            if e.get("GenericName"):
                found.setdefault(_norm(e.get("GenericName")), exe)
    _APPS = found
    return found


def find_app(target):
    """(command, display name) for a spoken app name, or (None, None)."""
    t = _norm(target)
    t = re.sub(r"^(the|my)\s+", "", t)
    t = re.sub(r"\s+(app|application)$", "", t)
    if not t:
        return None, None
    table = apps()
    if t in ALIASES:
        return ALIASES[t], t
    if t in table:
        return table[t], t
    for n, cmd in table.items():
        if n.startswith(t) or t in n.split():
            return cmd, n
    m = difflib.get_close_matches(t, list(ALIASES) + list(table), n=1, cutoff=0.75)
    if m:
        return ALIASES.get(m[0]) or table[m[0]], m[0]
    return None, None


# Single-window apps: "open X" shows the running window instead of starting another.
# Spotify lives on the special:music workspace (Super+M), so that gets shown.
SINGLE = {"spotify-launcher": "spotify", "spotify": "spotify", "discord": "discord", "steam": "steam",
          "systemsettings": "systemsettings"}


def _running_window(cmd):
    cls = SINGLE.get(cmd.split()[0])
    if not cls:
        return None
    rc, out, _ = _run(["hyprctl", "clients", "-j"])
    try:
        clients = json.loads(out) if rc == 0 else []
    except ValueError:
        return None
    return next((c for c in clients if cls in (c.get("class") or "").lower()), None)


def _show_window(win, found):
    ws = (win.get("workspace") or {}).get("name", "")
    if ws.startswith("special:"):
        rc, out, _ = _run(["hyprctl", "monitors", "-j"])
        try:
            shown = {(m.get("specialWorkspace") or {}).get("name") for m in json.loads(out)} if rc == 0 else set()
        except ValueError:
            shown = set()
        if ws not in shown:
            r = _do(f"show {ws}", _hypr_dispatch(f"hl.dsp.workspace.toggle_special({_lua(ws.split(':', 1)[1])})"))
            if not r["ok"]:
                return r
    return _do(f"focus {found}", _hypr_dispatch(f"hl.dsp.focus({{ window = {_lua('address:' + win['address'])} }})"), f"{found} is up")


@safe
def open_app(name, workspace=0):
    """Open an installed application by name (e.g. "spotify", "vs code", "discord"). Shows it if it's already running.
    workspace (1-10, 0 = the current one): open it on that workspace and go there ("open Steam on workspace one"
    is one call, not a switch and then an open)."""
    cmd, found = find_app(str(name))
    if not cmd:
        raise Invalid(f'no installed app called "{name}"')
    ws = _int(workspace, 1, 10, "workspace") if workspace not in (None, "", 0, "0") else 0
    win = _running_window(cmd)
    if win:
        return _show_window(win, found)       # a single-instance app already up: show it where it is
    if not ws:
        return _do(f"open {found} ({cmd})", _hypr_exec(cmd), f"opened {found}")
    r = _do(f"open {found} ({cmd}) on workspace {ws}", _hypr_exec(cmd, ws), f"opened {found} on workspace {ws}")
    if r["ok"] and not DRY_RUN:
        go = _do(f"workspace {ws}", _hypr_dispatch(f"hl.dsp.focus({{ workspace = {ws} }})"))
        if not go["ok"]:
            r["result"] += f" (couldn't switch to workspace {ws})"
    return r


@safe
def close_focused_window():
    """Close the focused window. Needs confirmation."""
    rc, out, _ = _run(["hyprctl", "activewindow", "-j"])
    try:
        w = json.loads(out) if rc == 0 else {}
    except ValueError:
        w = {}
    if not w.get("address"):
        raise Invalid("no window is focused")
    title = w.get("class") or w.get("title") or "window"
    return _do(f"close {title}", _hypr_dispatch("hl.dsp.window.close()"), f"closed {title}")


def focused_window_name():
    rc, out, _ = _run(["hyprctl", "activewindow", "-j"])
    try:
        w = json.loads(out) if rc == 0 else {}
    except ValueError:
        return "the window"
    name = w.get("initialTitle") or w.get("class") or w.get("title") or "the window"
    return name[:1].upper() + name[1:]


# ── workspaces ─────────────────────────────────
@safe
def switch_workspace(n):
    """Switch to workspace n (1-10)."""
    n = _int(n, 1, 10, "workspace")
    return _do(f"workspace {n}", _hypr_dispatch(f"hl.dsp.focus({{ workspace = {n} }})"), f"workspace {n}")


@safe
def move_window_to_workspace(n):
    """Move the focused window to workspace n (1-10), following it."""
    n = _int(n, 1, 10, "workspace")
    return _do(f"move window to workspace {n}", _hypr_dispatch(f"hl.dsp.window.move({{ workspace = {n}, follow = true }})"),
               f"window moved to workspace {n}")


# ── theme ──────────────────────────────────────
_NUM = {"one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6",
        "seven": "7", "eight": "8", "nine": "9", "ten": "10"}
_ROMAN = {"i": "1", "ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7",
          "viii": "8", "ix": "9", "x": "10"}


def _preset_key(s):
    """'MARK III' / 'mark three' / 'Mark 3' → 'mark3'."""
    words = _norm(s).split()
    out = []
    for i, w in enumerate(words):
        if w in _NUM:
            w = _NUM[w]
        elif w in _ROMAN and i > 0:  # only after a word: "mark iii", not a lone "i"
            w = _ROMAN[w]
        out.append(w)
    return "".join(out)


_PRESETS = (0.0, [])


def theme_presets():
    """Preset names from the HUD (built-ins + custom), [] if the HUD isn't running.
    Cached for a few seconds: one spoken request asks several times."""
    global _PRESETS
    if time.monotonic() - _PRESETS[0] < 5 and _PRESETS[1]:
        return _PRESETS[1]
    rc, out, _ = _run(_qs("theme", "presets"), timeout=3)
    try:
        names = json.loads(out) if rc == 0 else []
    except ValueError:
        names = []
    names = [n for n in names if isinstance(n, str)]
    _PRESETS = (time.monotonic(), names)
    return names


# Each AlchemOS metal took the place of the STARK OS preset closest in hue (quickshell/Skin.qml). Either
# name works in either skin: the one the HUD doesn't have resolves to the one it does.
PRESET_ALIASES = {"SOLAR": "AURUM", "ARCTIC": "ARGENT", "MARK III": "IRON", "MATRIX": "VERDIGRIS",
                  "STARK": "MERCURY", "VIBRANIUM": "LEAD"}
PRESET_ALIASES |= {new: old for old, new in PRESET_ALIASES.items()}


def preset_choices(presets):
    """The HUD's presets plus the other skin's names for them (what can be said)."""
    return list(presets) + [a for a, t in PRESET_ALIASES.items() if t in presets and a not in presets]


def match_preset(spoken, presets=None):
    presets = presets if presets is not None else theme_presets()
    choices = preset_choices(presets)
    hit = None
    key = _preset_key(spoken)
    for p in choices:
        if _preset_key(p) == key:
            hit = p
            break
    if hit is None:
        keys = {_preset_key(p): p for p in choices}
        m = difflib.get_close_matches(key, list(keys), n=1, cutoff=0.8)
        hit = keys[m[0]] if m else None
    return hit if hit is None or hit in presets else PRESET_ALIASES[hit]


@safe
def set_theme(preset):
    """Apply a HUD theme preset: a built-in of the skin (AURUM, ARGENT, IRON, VERDIGRIS, MERCURY, LEAD; the legacy
    skin's STARK, MARK III, VIBRANIUM, MATRIX, ARCTIC, SOLAR; each name works in both) or a custom one."""
    presets = theme_presets()
    if not presets:
        return {"ok": False, "error": "the HUD isn't running, so themes can't change"}
    name = match_preset(str(preset), presets)
    if not name:
        raise Invalid(f"no theme preset \"{preset}\"; presets: {', '.join(presets)}")
    r = _do(f"theme {name}", _qs("theme", "preset", name), f"theme {name}")
    if r.get("ok") and not DRY_RUN and r.get("result", "").startswith("no preset"):
        return {"ok": False, "error": r["result"]}
    return r


# ── a display profile's own theme (quickshell/Profiles.qml) ──
# What a profile is called when spoken → the HUD's word for it (ProfileLogic.profileKey takes these)
PROFILE_WORDS = [
    (r"(?:home )?desk|home|docked|(?:the )?dock|(?:the )?monitors|the desk setup", "desk"),
    (r"laptop(?: only| screen)?|undocked|(?:the )?laptop on its own", "laptop"),
    (r"tv|television|projector|(?:the )?external(?: (?:screen|monitor|display))?|(?:the )?big screen", "tv"),
    (r"here|this|this (?:one|setup|profile)|current|(?:the )?current (?:one|setup|profile)", "current"),
]
PROFILE_SPOKEN = {"desk": "desk", "laptop": "laptop", "tv": "TV", "current": "display"}
FOLLOW_WORDS = r"follow(?:s|ing)?(?: the)?(?: (?:global|main|normal|usual))?(?: theme| look)?|global|default|reset|the global theme"


def norm_profile(spoken):
    """'the TV' / 'my laptop' / 'home desk' / '' → desk | laptop | tv | current; None if it isn't a profile."""
    t = _norm(spoken or "")
    t = re.sub(r"^(?:on|for|at|to|in)\s+", "", t)
    t = re.sub(r"^(?:the|my)\s+", "", t)
    t = re.sub(r"\s+(?:profile|setup|display)$", "", t)
    if t in ("", "-"):
        return "current"
    for pat, word in PROFILE_WORDS:
        if re.fullmatch(pat, t):
            return word
    return None


def norm_profile_theme(spoken, presets=None):
    """'argent' / 'the arctic theme' / 'follow' → a preset name of the skin in use, or "follow"; None if neither."""
    t = _norm(spoken or "")
    t = re.sub(r"^(?:the|to)\s+", "", t)
    if re.fullmatch(FOLLOW_WORDS, t):
        return "follow"
    t = re.sub(r"\s+(?:theme|look|preset|colou?rs?)$", "", t)
    return match_preset(t, presets) if t else None


@safe
def set_profile_theme(preset, profile=""):
    """Give a display profile its own theme preset, or "follow" to make it follow the global theme again.
    profile: desk (home desk) | laptop (laptop only) | TV (the external screen's profile) | "" (the one in use).
    The preset is looked up in the skin in use (aliases work: SOLAR = AURUM). It's applied at once if that
    profile is the active one, otherwise the next time it is."""
    k = norm_profile(profile)
    if k is None:
        raise Invalid(f'unknown display profile "{profile}" (desk, laptop, TV, or empty for this one)')
    presets = theme_presets()
    if not presets and not DRY_RUN:
        return {"ok": False, "error": "the HUD isn't running, so display themes can't change"}
    v = norm_profile_theme(preset, presets or sorted(set(PRESET_ALIASES)))
    if not v:
        raise Invalid(f"no theme preset \"{preset}\"; presets: {', '.join(presets)}, or follow")
    said = PROFILE_SPOKEN[k]
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"profiles theme set {v} {k}", "profile": said, "theme": v}
    rc, out, err = _run(_qs("profiles", "theme", f"set {v} {k}"), timeout=4)
    if rc != 0:
        raise Invalid("the HUD isn't answering (display profiles need Quickshell running)")
    try:
        d = json.loads(out)
    except ValueError:
        raise Invalid(f"unexpected reply from the HUD: {out[:120]}")
    if not d.get("ok"):
        raise Invalid(d.get("error") or "the HUD refused")
    return {"ok": True, "profile": said, "theme": d.get("theme") or v, "active": bool(d.get("active"))}


# ── lights (Govee strip via alchemos-govee) ───────
LIGHT_MODES = ["auto", "music", "theme", "off"]
_ANIMS = None


def light_anims():
    global _ANIMS
    if _ANIMS is None:
        _, out, err = _run(["alchemos-govee", "anim"])
        m = re.search(r"animations:\s*(.+)", err or out)
        _ANIMS = [a.strip() for a in m.group(1).split(",")] if m else []
    return _ANIMS


@safe
def lights(action, value=""):
    """Govee light strip. action: mode (value auto|music|theme|off), on, off, brightness (value 5-100 %), anim (value = animation name)."""
    action = _choice(action, ["mode", "on", "off", "brightness", "anim"], "action")
    if action == "off":
        return _do("lights off", ["alchemos-govee", "mode", "off"], "lights off")
    if action == "on":
        return _do("lights on (auto)", ["alchemos-govee", "mode", "auto"], "lights on")
    if action == "mode":
        m = _choice(value, LIGHT_MODES, "mode")
        return _do(f"lights mode {m}", ["alchemos-govee", "mode", m], f"lights {m}")
    if action == "brightness":
        pct = _int(str(value).rstrip("%"), 5, 100, "brightness")
        return _do(f"lights {pct}%", ["alchemos-govee", "level", f"{pct / 100:.2f}"], f"lights at {pct}%")
    names = light_anims()
    a = _choice(value, names or ["boot"], "animation")
    return _do(f"lights animation {a}", ["alchemos-govee", "anim", a], f"played {a}", timeout=20)


# ── media ──────────────────────────────────────
MEDIA_ACTIONS = ["play", "pause", "play_pause", "next", "previous", "volume_up", "volume_down",
                 "set_volume", "mute", "unmute"]
SINK = "@DEFAULT_AUDIO_SINK@"


@safe
def media(action, value=""):
    """Music / volume. action: play, pause, play_pause, next, previous, volume_up, volume_down, set_volume (value 0-100), mute, unmute."""
    action = _choice(action, MEDIA_ACTIONS, "action")
    simple = {
        "play": ["playerctl", "play"], "pause": ["playerctl", "pause"],
        "play_pause": ["playerctl", "play-pause"], "next": ["playerctl", "next"],
        "previous": ["playerctl", "previous"],
        # same commands as the volume keys in hypr/alchemos/binds.lua
        "volume_up": ["wpctl", "set-volume", "-l", "1", SINK, "10%+"],
        "volume_down": ["wpctl", "set-volume", SINK, "10%-"],
        "mute": ["wpctl", "set-mute", SINK, "1"], "unmute": ["wpctl", "set-mute", SINK, "0"],
    }
    if action in simple:
        r = _do(action.replace("_", " "), simple[action], action.replace("_", " "))
        if not r["ok"] and "No players found" in r.get("error", ""):
            r["error"] = "nothing is playing"
        return r
    pct = _int(str(value).rstrip("%"), 0, 100, "volume")
    return _do(f"volume {pct}%", ["wpctl", "set-volume", "-l", "1", SINK, f"{pct / 100:.2f}"], f"volume {pct}%")


@safe
def what_is_playing():
    """Current track (title, artist, player, playing/paused) and output volume."""
    rc, out, _ = _run(["playerctl", "-a", "metadata", "--format",
                       "{{status}}\t{{playerName}}\t{{artist}}\t{{title}}"])
    players = [l.split("\t") for l in out.splitlines() if l.count("\t") == 3] if rc == 0 else []
    players.sort(key=lambda p: p[0] != "Playing")
    vol = None
    rc2, vout, _ = _run(["wpctl", "get-volume", SINK])
    m = re.search(r"([\d.]+)", vout or "")
    if rc2 == 0 and m:
        vol = round(float(m.group(1)) * 100)
    if not players:
        return {"ok": True, "playing": False, "volume": vol}
    status, player, artist, title = players[0]
    return {"ok": True, "playing": status == "Playing", "status": status.lower(), "player": player,
            "artist": artist, "title": title, "volume": vol, "muted": "MUTED" in (vout or "")}


# ── system status ──────────────────────────────
def _read(path, default=""):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return default


def _hwmon(name):
    for d in glob.glob("/sys/class/hwmon/hwmon*"):
        if _read(f"{d}/name") == name:
            return d
    return None


def _cpu_percent(sample=0.15):
    def snap():
        f = [int(x) for x in _read("/proc/stat").splitlines()[0].split()[1:]]
        return sum(f), f[3] + f[4]
    t1, i1 = snap()
    time.sleep(sample)
    t2, i2 = snap()
    return round(100 * (1 - (i2 - i1) / max(1, t2 - t1)))


def docked():
    rc, out, _ = _run(["hyprctl", "monitors", "-j"])
    try:
        return any(not m["name"].startswith("eDP") for m in json.loads(out)) if rc == 0 else False
    except (ValueError, KeyError):
        return False


def combat_mode():
    try:
        return bool(json.loads(_read(RUNTIME / "alchemos-game/state.json", "{}")).get("active"))
    except ValueError:
        return False


COMBAT_ACTIONS = ["on", "off", "status"]


@safe
def combat(action):
    """Combat (gaming) mode by hand, as the HUD's control center tile does (alchemos-game on / off; works with the
    HUD down). ALCHEMOS words it as the athanor (core/lines.py). Auto-detect resumes when a game closes."""
    action = _choice(action, COMBAT_ACTIONS, "action")
    was = combat_mode()
    if action == "status":
        return {"ok": True, "active": was, "say": "Combat mode is already on, sir." if was else "Combat mode is already off, sir."}
    on = action == "on"
    if was == on:
        return {"ok": True, "active": was, "changed": False,
                "say": "Combat mode is already on, sir." if on else "Combat mode is already off, sir."}
    r = _do("turn combat mode on" if on else "turn combat mode off", ["alchemos-game", action], timeout=10)
    if not r["ok"]:
        return r
    return {**r, "active": on, "changed": True, "say": "Combat mode on, sir." if on else "Combat mode off, sir."}


DOWNLOADS_ACTIONS = ["tidy", "status", "find", "undo", "pause", "resume"]


def _sort_cli(*args, timeout=60):
    rc, out, err = _run(["alchemos-sort", *args, "--json"], timeout)
    try:
        return json.loads(out) if rc == 0 else {"ok": False, "error": (err or out or f"exit {rc}")[-300:]}
    except ValueError:
        return {"ok": False, "error": "alchemos-sort gave no answer"}


def downloads_pending():
    """How many files a tidy would move now (for the confirmation question)."""
    d = _sort_cli("dry-run", timeout=30)
    return int(d.get("moves", 0)) + len(d.get("trash", [])) if d.get("ok") else 0


@safe
def downloads(action, query=""):
    """The Downloads sorter (alchemos-sort; it also runs by itself as a service): tidy = sort what's there now
    (files go into School/<course>, Documents, Installers… folders; nothing is deleted), find = where a
    downloaded file went (words from its name, e.g. "pdf" or "cs137 lab"), status, undo (the last batch),
    pause / resume the automatic sorting."""
    action = _choice(action, DOWNLOADS_ACTIONS, "action")
    if DRY_RUN and action in ("tidy", "undo", "pause", "resume"):
        return {"ok": True, "dry_run": True, "would": f"downloads {action}"}
    if action == "tidy":
        d = _sort_cli("run")
        if not d.get("ok"):
            return d
        n = sum(1 for a in d.get("actions", []) if a.get("op") == "move")
        return {"ok": True, "moved": n, "say": f"Sorted {n} files, sir." if n else "Your downloads are already tidy, sir."}
    if action == "find":
        words = [w for w in re.split(r"\s+", str(query or "").lower()) if w and w not in ("the", "that", "my", "a", "file")][:6]
        d = _sort_cli("find", *words)
        hits = d.get("hits", []) if d.get("ok") else []
        return {"ok": True, "hits": hits[:5], "say": (f"{hits[0]['name']} is in {hits[0]['now']}, sir." if hits and hits[0]["op"] == "move"
                                                      else f"{hits[0]['name']} went to the Trash, sir." if hits
                                                      else "I couldn't find that in the sorting log, sir.")}
    if action == "undo":
        d = _sort_cli("undo")
        return {**d, "say": f"Put {d.get('restored', 0)} back, sir." if d.get("ok") else "I couldn't undo that, sir."}
    if action in ("pause", "resume"):
        d = _sort_cli(action)
        return {**d, "say": "Paused the downloads sorter, sir." if action == "pause" else "The downloads sorter is back on, sir."}
    return _sort_cli("status")


@safe
def system_status():
    """Battery, temperatures, CPU/RAM use, network, VPN, docked or not, combat mode."""
    s = {"ok": True}
    cap = _read("/sys/class/power_supply/BAT0/capacity")
    if cap:
        s["battery"] = {"percent": int(cap), "status": _read("/sys/class/power_supply/BAT0/status").lower(),
                        "ac": _read("/sys/class/power_supply/AC/online") == "1"}
    temps = {}
    ct = _hwmon("coretemp")  # cheap reads; nvme / dell_smm are slow (BIOS SMM)
    if ct:
        for lab in glob.glob(f"{ct}/temp*_label"):
            if _read(lab).startswith("Package"):
                temps["cpu_c"] = int(_read(lab.replace("_label", "_input"), "0")) // 1000
    ddv = _hwmon("dell_ddv")
    if ddv:
        vals = [int(_read(p, "0")) // 1000 for p in glob.glob(f"{ddv}/temp*_input")]
        if vals:
            temps["max_board_c"] = max(vals)
    s["temps"] = temps
    s["cpu_percent"] = _cpu_percent()
    mem = dict(l.split(":", 1) for l in _read("/proc/meminfo").splitlines() if ":" in l)
    total = int(mem["MemTotal"].split()[0])
    avail = int(mem["MemAvailable"].split()[0])
    s["ram"] = {"used_percent": round(100 * (1 - avail / total)), "total_gb": round(total / 1048576, 1)}
    rc, out, _ = _run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"])
    s["network"] = [l.split(":")[0] for l in out.splitlines()
                    if l and ":loopback" not in l and ":dummy" not in l] if rc == 0 else []
    rc, out, _ = _run(["nmcli", "networking", "connectivity"])
    s["connectivity"] = out or "unknown"
    s["vpn"] = _vpn_summary(_vpn_state())
    s["docked"] = docked()
    s["combat_mode"] = combat_mode()
    return s


# ── VPN (alchemos-vpn) ────────────────────────────
def _vpn_state():
    rc, out, _ = _run(["alchemos-vpn", "status"], timeout=8)
    try:
        return json.loads(out) if rc == 0 else {}
    except ValueError:
        return {}


def _vpn_summary(st):
    active = st.get("active") or ""
    p = next((p for p in st.get("providers", []) if p.get("id") == active), {})
    return {"active": active or None, "state": p.get("state", "disconnected"),
            "server": p.get("server"), "country": p.get("country"),
            "kill_switch": next((q.get("killSwitch") for q in st.get("providers", []) if q.get("id") == "proton"), None)}


@safe
def vpn(action):
    """VPN. action: status, connect_proton, disconnect, open_school_login (opens the UWaterloo login window; Orrin never handles its credentials), killswitch_on, killswitch_off."""
    action = _choice(action, ["status", "connect_proton", "disconnect", "open_school_login",
                              "killswitch_on", "killswitch_off"], "action")
    if action == "status":
        return {"ok": True, **_vpn_summary(_vpn_state())}
    if action in ("connect_proton", "disconnect"):
        # Through the HUD (VPN.qml runs alchemos-vpn detached and shows progress), so this
        # returns at once instead of blocking ~10 s; alchemos-vpn directly if the HUD is down.
        on = action == "connect_proton"
        r = _do("connect Proton VPN" if on else "disconnect VPN",
                _qs("vpn", "connect", "proton") if on else _qs("vpn", "disconnect"),
                "Proton connecting; the HUD shows when it's up" if on else "VPN disconnecting")
        if r["ok"]:
            return r
        return _do("", ["alchemos-vpn", "connect", "proton"] if on else ["alchemos-vpn", "disconnect"],
                   "Proton connected" if on else "VPN disconnected", timeout=45)
    if action == "open_school_login":
        st = _vpn_summary(_vpn_state())
        if st["active"] == "school" and st["state"] in ("connected", "connecting"):
            return {"ok": True, "result": f"school VPN already {st['state']}"}
        # toggle = the HUD's own path: opens the floating auth window
        return _do("open school VPN login", _qs("vpn", "toggle", "school"), "school VPN login window opened")
    on = action == "killswitch_on"
    return _do(f"Proton kill switch {'on' if on else 'off'}", ["alchemos-vpn", "killswitch", "on" if on else "off"],
               f"kill switch {'on' if on else 'off'}", timeout=15)


# ── Headphone EQ (alchemos-eq) ────────────────────
def _eq_state():
    rc, out, _ = _run(["alchemos-eq", "status", "--json"], timeout=8)
    try:
        st = json.loads(out) if rc == 0 else {}
    except ValueError:
        st = {}
    return {k: st.get(k) for k in ("enabled", "loaded", "active", "headphones", "codec", "streams", "label", "bass")}


EQ_BASS_STEP = 2          # "more bass" / "less bass", in dB (the HUD stepper goes 1 dB at a time)
_BASS_VALUE = re.compile(r"^(?:reset|[+-]?\d+(?:\.\d+)?)$")


@safe
def eq(action, value=None):
    """Headphone EQ: the AutoEq correction that applies only while the Sony WH-1000XM4 is the output
    (bypassed on every other output), plus a bass boost on top of it (a 105 Hz low shelf, 0 to +10 dB, default +6).
    action: status, on, off, toggle, bass. bass value: dB ("5"), relative ("+2" / "-2") or "reset" (back to +6).
    The HUD's Settings → AUDIO toggle and Bass stepper follow it."""
    action = _choice(action, ["status", "on", "off", "toggle", "bass"], "action")
    if action == "bass":
        v = str(value if value is not None else "").strip().lower().replace(" ", "").removesuffix("db")
        if not _BASS_VALUE.match(v):
            raise Invalid('bass value must be dB (0 to 10), "+N" / "-N", or "reset"')
        if DRY_RUN:
            return {"ok": True, "dry_run": True, "would": f"headphone EQ bass {v}"}
        was = _eq_state()
        rc, out, err = _run(["alchemos-eq", "bass", v], timeout=10)
        try:
            r = json.loads(out)
        except ValueError:
            r = {}
        if rc != 0 or not r.get("ok"):
            return {"ok": False, "error": (r.get("error") or err or out or f"exit {rc}")[-300:]}
        return {"ok": True, "bass": r.get("bass"), "was": was.get("bass"), "enabled": was.get("enabled")}
    if action == "status":
        return {"ok": True, **_eq_state()}
    if action == "toggle":
        action = "off" if _eq_state().get("enabled") is not False else "on"
    r = _do(f"headphone EQ {action}", ["alchemos-eq", action], f"headphone EQ {action}", timeout=15)
    if r.get("ok") and not r.get("dry_run"):
        r["enabled"] = action == "on"
    return r


# ── Seasons (the HUD's Season.qml) ────────────────
def clear_snow():
    """Seasons: every snowball and snowman on every screen melts away (`qs ipc call season clear`, the same as
    Settings → SEASONS → CLEAR SNOW). The snowbank and the snow on windows stay; nothing else changes."""
    return _do("clear the snowballs and snowmen", _qs("season", "clear"), "snowballs and snowmen cleared")


# ── the camera's SD card → iPhone (the HUD's Sd.qml, alchemos-sd) ──
SD_ACTIONS = ["send", "open", "eject", "status"]
_SD_WHY = {"no card": "There's no SD card in, sir.", "nothing starred": "Nothing is starred yet, sir. Shall I open your photos?",
           "all sent": "Your starred ones are all on your phone already, sir.", "still backing up": "I'm still copying from it, sir.",
           "no phone saved": "I don't have your phone saved for that yet, sir.", "already sending": "Those are already on their way, sir.",
           "still sending": "I'm still sending from it, sir."}


def _sd_status():
    return _qs_json("sd", "status") or {}


@safe
def sd_photos(action):
    """Photos, on the computer and the camera's SD card: send = the starred ones not sent yet to his iPhone over the
    local network (he accepts on the phone), open = the picker (to look and star), eject = make the card safe to take
    out, status."""
    action = _choice(action, SD_ACTIONS, "action")
    if action == "status":
        st = _sd_status()
        if not st.get("card"):
            return {"ok": bool(st), "say": _SD_WHY["no card"] if st else "The desktop isn't answering, sir."}
        left = int(st.get("not_backed_up") or 0)
        return {**st, "say": f"{st.get('photos', 0)} photos and {st.get('videos', 0)} videos on the card, "
                             + (f"{left} still to copy, sir." if left else "all on the computer, sir.")}
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"sd card: {action}"}
    r = _qs_json("sd", action)
    if r is None:
        return {"ok": False, "error": "the HUD isn't answering", "say": "The desktop isn't answering, sir."}
    if not r.get("ok"):
        why = str(r.get("error") or "")
        return {"ok": False, "error": why, "say": _SD_WHY.get(why, "I couldn't do that with the card, sir.")}
    n = int(r.get("count") or 0)
    return {**r, "say": {"open": "Your photos, sir.", "eject": "Letting go of the card, sir.",
                         "send": f"Sending {n} to your phone, sir. Accept them there."}[action]}


# ── iPad screen (alchemos-ipad) ───────────────────
IPAD_ACTIONS = ["on", "off", "status"]
# how the iPad is reached, as said aloud (state.json "path")
IPAD_PATHS = {"lan": "the home network", "link": "the laptop's hotspot",
              "link24": "the laptop's hotspot, on 2.4 gigahertz", "tailnet": "Tailscale"}


def _ipad_state():
    rc, out, _ = _run(["alchemos-ipad", "status"], timeout=8)
    try:
        return json.loads(out) if rc == 0 else {}
    except ValueError:
        return {}


def _ipad_summary(st):
    # error: alchemos-ipad's one-line summary ("iPad screen: couldn't start the hotspot"); the raw error stays
    # in `alchemos-ipad last-error`. An older state file's raw text is cut to its first line here.
    err = str(st.get("error") or "").split("\n")[0].strip()
    return {"state": st.get("state", "off"), "path": st.get("path") or None, "label": st.get("label") or None,
            "via": IPAD_PATHS.get(st.get("path") or ""), "address": st.get("address") or None,
            "error": (err[:59] + "…" if len(err) > 60 else err) or None, "code": st.get("code") or None}


@safe
def ipad_screen(action):
    """The iPad as an extra screen: a screen right of the others, streamed to Moonlight on the iPad. action:
    on | off | status. On picks the connection itself: the home network, the laptop's hotspot, or Tailscale."""
    action = _choice(action, IPAD_ACTIONS, "action")
    if action == "status":
        return {"ok": True, **_ipad_summary(_ipad_state())}
    on = action == "on"
    # Through the HUD (IPad.qml starts it detached and shows progress), so this returns at once;
    # alchemos-ipad directly if the HUD is down
    r = _do("turn the iPad screen on" if on else "turn the iPad screen off", _qs("ipad", action),
            "iPad screen starting; the HUD shows how it's connected" if on else "iPad screen turning off")
    if r["ok"]:
        return r
    return _do("", ["alchemos-ipad", action], "iPad screen starting" if on else "iPad screen off", timeout=90)


# ── UW CS servers ──────────────────────────────
def uwcs_hosts():
    """Host suffixes from ~/.ssh/config: '' (load-balanced) plus 002, 004, …"""
    hosts = set()
    for line in _read(HOME / ".ssh/config").splitlines():
        m = re.match(r"\s*Host\s+(.+)", line)
        if m:
            hosts |= {h[5:] for h in m.group(1).split() if re.fullmatch(r"uwcs-\d{3}", h)}
    return sorted(hosts)


@safe
def open_uwcs(host="", folder=""):
    """Open VS Code on the UWaterloo CS servers. host: "" (load-balanced) or a server number like 004; folder: optional path on the server, e.g. ~/cs136."""
    h = re.sub(r"^(uwcs-?|ubuntu2404-?)", "", str(host or "").strip().lower())
    if h:
        h = h.zfill(3) if h.isdigit() else h
        allowed = uwcs_hosts()
        if h not in allowed:
            raise Invalid(f"host must be one of: uwcs, {', '.join(allowed)}")
    folder = str(folder or "").strip()
    if folder and not re.fullmatch(r"~?[\w./-]{1,120}", folder) or ".." in folder:
        raise Invalid("folder must be a plain path like ~/cs136")
    # fish single quotes keep ~ for the server to expand (the regex rules out quotes)
    inner = "uwcs" + (f" '{h}'" if h or folder else "") + (f" '{folder}'" if folder else "")
    cmd = "fish -c " + shlex.quote(inner)
    where = f"uwcs-{h}" if h else "uwcs"
    return _do(f"VS Code on {where} {folder}".strip(), _hypr_exec(cmd), f"opening VS Code on {where}")


# ── lock / power ───────────────────────────────
@safe
def lock_screen():
    """Lock the screen."""
    return _do("lock screen", _qs("alchemos", "lock"), "locked")


# ── screenshots ────────────────────────────────
SHOT_MODES = ["region", "screen", "window", "annotate"]


def _shot_status():
    rc, out, _ = _run(_qs("shot", "status"), timeout=3)
    try:
        return json.loads(out) if rc == 0 else None
    except ValueError:
        return None


@safe
def screenshot(mode="region"):
    """Screenshot, saved to ~/Pictures/Screenshots/alchemos-YYYYMMDD-HHMMSS.png and copied to the clipboard.
    mode: region (Trevor drags a box or clicks a window), screen (the monitor in use), window (the focused
    window), annotate (region, then opens the markup editor). Through the HUD (quickshell/Shot.qml), which keeps
    its overlays out of the shot; straight to alchemos-shot if the HUD is down."""
    mode = _choice(mode or "region", SHOT_MODES, "mode")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"screenshot {mode}"}
    before = _shot_status()
    rc, out, err = _run(_qs("shot", mode), timeout=4)
    if rc != 0 or before is None:                 # HUD down: plain capture (mode is from the allowlist)
        return _do(f"screenshot {mode}", _hypr_exec(f"alchemos-shot {mode}"), "started without the HUD (desktop notification when saved)")
    if out.strip('"') == "busy":
        return {"ok": False, "error": "a screenshot is already being taken"}
    if mode in ("region", "annotate"):
        return {"ok": True, "result": "selector up: Trevor drags a box, clicks a window or a screen, Escape cancels"}
    old = (before.get("last") or {}).get("path")
    for _ in range(40):                           # screen / window finish in well under a second
        time.sleep(0.1)
        st = _shot_status() or {}
        last = st.get("last") or {}
        if not st.get("busy") and (last.get("path") != old or last.get("error")):
            if not last.get("ok"):
                return {"ok": False, "error": last.get("error") or "the capture failed"}
            return {"ok": True, "file": last.get("name"), "size": f"{last.get('width')}x{last.get('height')}",
                    "copied": bool(last.get("copied"))}
    return {"ok": False, "error": "the capture didn't finish"}


POWER = {"suspend": "suspend the system", "shutdown": "shut down", "reboot": "restart", "logout": "log you out"}


@safe
def power(action):
    """Power. action: suspend, shutdown, reboot, logout. Always needs confirmation."""
    action = _choice(action, list(POWER), "action")
    if action == "suspend":
        return _do("suspend", ["alchemos-govee", "suspend"], "suspending", timeout=15)  # same as the power menu
    return _do(action, _qs("alchemos", "power", action), f"{action} started")


# ── timers / reminders ─────────────────────────
@safe
def set_timer(minutes, label="", screen="", position=""):
    """Start a timer. It shows as a countdown widget (on `screen`, default: where the cursor is)
    and rings, flashes the lights and speaks when done. Without the HUD it's a spoken timer.
    minutes: 0.1-1440; label optional."""
    try:
        m = float(minutes)
    except (TypeError, ValueError):
        raise Invalid("minutes must be a number")
    if not 0.1 <= m <= 1440:
        raise Invalid("minutes must be from 0.1 to 1440")
    label = " ".join(str(label or "").split())[:32]
    if screen or position or widget_types():
        r = widget_add("timer", screen=screen, position=position, label=label, seconds=round(m * 60))
        if r.get("ok"):
            r["ends"] = datetime.fromtimestamp(time.time() + m * 60).strftime("%H:%M:%S")
        return r
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"timer {m:g} min {label}".strip()}
    rid = db.add_reminder(time.time() + m * 60, label or "timer", "timer")
    return {"ok": True, "id": rid, "ends": datetime.fromtimestamp(time.time() + m * 60).strftime("%H:%M:%S")}


def parse_when(when, now=None):
    """'HH:MM' (24 h, or with am/pm) → next such time; ISO 'YYYY-MM-DDTHH:MM' → that time."""
    now = now or datetime.now()
    w = str(when or "").strip().lower().replace(".", "")
    try:
        t = datetime.fromisoformat(w.upper().replace(" ", "T")) if re.match(r"\d{4}-\d\d-\d\d", w) else None
    except ValueError:
        t = None
    if t is None:
        m = re.fullmatch(r"(\d{1,2})(?::(\d\d))?\s*(am|pm)?", w)
        if not m:
            raise Invalid("when must be HH:MM, h:mm am/pm, or YYYY-MM-DDTHH:MM (local time)")
        h, mi, ap = int(m.group(1)), int(m.group(2) or 0), m.group(3)
        if ap:
            if not 1 <= h <= 12:
                raise Invalid("hour must be 1-12 with am/pm")
            h = h % 12 + (12 if ap == "pm" else 0)
        if h > 23 or mi > 59:
            raise Invalid("not a valid time")
        t = now.replace(hour=h, minute=mi, second=0, microsecond=0)
        if t <= now:
            t += timedelta(days=1)
    if t <= now:
        raise Invalid("that time has already passed")
    if t - now > timedelta(days=60):
        raise Invalid("reminders can be at most 60 days ahead")
    return t


@safe
def set_reminder(when, text):
    """Reminder at a local time. when: HH:MM, h:mm am/pm, or YYYY-MM-DDTHH:MM; text: what to remind about."""
    t = parse_when(when)
    text = " ".join(str(text or "").split())[:160]
    if not text:
        raise Invalid("text is required")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"reminder {t:%a %H:%M}: {text}"}
    rid = db.add_reminder(t.timestamp(), text, "reminder")
    return {"ok": True, "id": rid, "at": t.strftime("%a %d %b %H:%M")}


@safe
def list_reminders():
    """Pending timers (including countdown widgets) and reminders (id, kind, text, due time)."""
    now = time.time()
    items = [{"id": r["id"], "kind": r["kind"], "text": r["text"],
              "due": datetime.fromtimestamp(r["due"]).strftime("%a %H:%M:%S"),
              "minutes_left": round((r["due"] - now) / 60, 1)} for r in db.pending_reminders()]
    for w in _widget_list():
        if w["type"] == "timer" and not w.get("done"):
            items.append({"id": w["id"], "kind": "timer", "text": w.get("label") or "timer", "screen": w["screen"],
                          "due": datetime.fromtimestamp(now + w["seconds_left"]).strftime("%a %H:%M:%S"),
                          "minutes_left": round(w["seconds_left"] / 60, 1)})
    items.sort(key=lambda i: i["minutes_left"])
    return {"ok": True, "items": items}


@safe
def cancel_reminder(id):
    """Cancel a pending timer/reminder by id (from list_reminders). Needs confirmation."""
    rid = _int(id, 1, 10**9, "id")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"cancel reminder {rid}"}
    r = db.cancel_reminder(rid)
    return {"ok": True, "cancelled": r["text"]}


# ── memory ─────────────────────────────────────
@safe
def remember(fact):
    """Store a fact Trevor explicitly asked you to remember."""
    fact = str(fact or "").strip()
    if len(fact) < 3:
        raise Invalid("fact is too short")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"remember: {fact}"}
    return {"ok": True, "stored": db.remember(fact)}


@safe
def recall(query=""):
    """Search remembered facts (empty query = list all). Returns ids for forget."""
    q = str(query or "").strip()
    facts = db.recall(q, limit=8) if q else db.all_facts()[-30:]
    return {"ok": True, "facts": facts}


@safe
def forget(fact_id):
    """Delete one remembered fact by id (from recall). Needs confirmation."""
    fid = _int(fact_id, 1, 10**9, "fact_id")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"forget fact {fid}"}
    return {"ok": True, "forgot": db.forget(fid)}


def fact_text(fact_id):
    try:
        return next((f["fact"] for f in db.all_facts() if f["id"] == int(fact_id)), None)
    except (TypeError, ValueError):
        return None


# ── browser ────────────────────────────────────
@safe
def open_in_browser(query):
    """Open claude.ai in the browser with a question. ONLY when Trevor explicitly says to open it in the browser."""
    q = " ".join(str(query or "").split())[:2000]
    url = f"{CLAUDE_URL}?q={urllib.parse.quote(q)}" if q else CLAUDE_URL
    return _do(f"browser: {url[:80]}", _hypr_exec(f"zen-browser --new-window {shlex.quote(url)}"), "opened in the browser")


# ── desktop widgets (quickshell/Widgets.qml, through `qs ipc call widgets …`) ──
WIDGET_TYPES = ["clock", "timer", "stopwatch", "media", "stats", "note", "calendar", "due", "orrin", "usage", "weather", "network", "dj", "projects"]
# spoken names → widget types (also used for move / remove targets)
WIDGET_ALIASES = {"music": "media", "now playing": "media", "player": "media", "system": "stats", "stat": "stats",
                  "countdown": "timer", "timers": "timer", "clocks": "clock", "notes": "note", "sticky note": "note",
                  "agenda": "calendar", "schedule": "calendar", "calendars": "calendar", "events": "calendar",
                  "deadlines": "due", "due dates": "due", "assignments": "due", "homework": "due", "tracker": "due", "what's due": "due",
                  "orrin status": "orrin", "status": "orrin", "assistant": "orrin", "tasks": "orrin",
                  "claude": "usage", "claude usage": "usage", "tokens": "usage", "token usage": "usage",
                  "forecast": "weather", "vpn": "network", "wifi": "network", "wi fi": "network", "internet": "network",
                  "dj mode": "dj", "dj set": "dj", "set list": "dj", "setlist": "dj", "deejay": "dj",
                  "project": "projects", "project tracker": "projects", "project list": "projects", "my projects": "projects",
                  "everything": "all"}
WIDGET_POSITIONS = ["top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"]
WIDGET_ROLES = {"main": "main monitor", "diag": "second monitor", "media": "laptop screen"}
WIDGET_SIZES = {"small": "small", "smaller": "smaller", "tiny": "small", "little": "small", "normal": "normal",
                "medium": "normal", "regular": "normal", "default": "normal", "large": "large", "big": "large",
                "bigger": "bigger", "larger": "bigger", "huge": "huge", "giant": "huge", "massive": "huge",
                "full": "huge", "full screen": "huge", "fullscreen": "huge", "dashboard": "huge", "max": "huge"}


def norm_size(spoken):
    t = _norm(spoken or "")
    return WIDGET_SIZES.get(t) if t else ""
# Spoken screen names → Roles roles. Undocked, the HUD shows everything on the laptop.
SCREEN_WORDS = [
    (r"(?:main|primary|first|left) (?:monitor|screen|display)|monitor (?:1|one)|screen (?:1|one)|main", "main"),
    (r"(?:second|middle|diagnostics?|diag) (?:monitor|screen|display)|monitor (?:2|two)|screen (?:2|two)|diagnostics|diag", "diag"),
    (r"laptop(?: screen| display)?|(?:built in|internal) (?:screen|display)|media(?: screen)?", "media"),
    (r"(?:this|current) (?:monitor|screen|display)|here|current", ""),
]
CITY_TZ = {"new york": "America/New_York", "nyc": "America/New_York", "toronto": "America/Toronto",
           "waterloo": "America/Toronto", "vancouver": "America/Vancouver", "los angeles": "America/Los_Angeles",
           "la": "America/Los_Angeles", "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles",
           "chicago": "America/Chicago", "denver": "America/Denver", "london": "Europe/London",
           "paris": "Europe/Paris", "berlin": "Europe/Berlin", "tokyo": "Asia/Tokyo", "sydney": "Australia/Sydney",
           "beijing": "Asia/Shanghai", "shanghai": "Asia/Shanghai", "hong kong": "Asia/Hong_Kong",
           "singapore": "Asia/Singapore", "dubai": "Asia/Dubai", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata",
           "india": "Asia/Kolkata", "utc": "UTC", "gmt": "UTC", "seoul": "Asia/Seoul", "moscow": "Europe/Moscow"}
_WTYPES = (0.0, [])


def norm_screen(spoken):
    """'monitor 2' / 'the laptop screen' / 'diag' / '' → 'main' | 'diag' | 'media' | '' (current); None if unknown."""
    t = _norm(spoken or "")
    t = re.sub(r"^(?:the|my|on|to)\s+", "", t)
    if t in ("", "-"):
        return ""
    for pat, role in SCREEN_WORDS:
        if re.fullmatch(pat, t):
            return role
    return None


def norm_position(spoken):
    t = _norm(spoken or "").replace("centre", "center").replace("middle", "center").replace("upper", "top").replace("lower", "bottom")
    t = re.sub(r"^(?:the|at|in|to)\s+", "", t)
    t = re.sub(r"\s+(?:corner|side|of the screen|edge)$", "", t).replace(" ", "-")
    t = re.sub(r"^(top|bottom)-center$", r"\1", t)
    t = re.sub(r"^center-(left|right)$|^(left|right)-center$", lambda m: m.group(1) or m.group(2), t)
    t = re.sub(r"^(left|right)-(top|bottom)$", r"\2-\1", t)
    return t if t in WIDGET_POSITIONS else None


def city_tz(place):
    """'New York' → 'America/New_York'; also takes IANA names. None if unknown."""
    p = " ".join(str(place or "").split())
    if not p:
        return None
    if p.lower() in CITY_TZ:
        return CITY_TZ[p.lower()]
    if re.fullmatch(r"[A-Za-z_]+(/[A-Za-z0-9_+-]+){1,2}", p) and Path("/usr/share/zoneinfo", p).is_file():
        return p
    under = p.title().replace(" ", "_")
    hits = sorted(glob.glob(f"/usr/share/zoneinfo/*/{under}")) + sorted(glob.glob(f"/usr/share/zoneinfo/*/*/{under}"))
    hits = [h for h in hits if "/posix/" not in h and "/right/" not in h]
    return hits[0].split("zoneinfo/", 1)[1] if hits else None


def _ipc_widgets(*args):
    rc, out, err = _run(_qs("widgets", *args), timeout=4)
    if rc != 0:
        raise Invalid("the HUD isn't answering (widgets need Quickshell running)")
    try:
        return json.loads(out)
    except ValueError:
        raise Invalid(f"unexpected reply from the HUD: {out[:120]}")


def widget_types():
    """Widget types the HUD has (widgets/*.qml), cached; [] if the HUD isn't running."""
    global _WTYPES
    if time.monotonic() - _WTYPES[0] < 30 and _WTYPES[1]:
        return _WTYPES[1]
    try:
        types = _ipc_widgets("types").get("types") or []
    except Invalid:
        types = []
    _WTYPES = (time.monotonic(), types)
    return types


def _widget_list():
    try:
        return _ipc_widgets("list").get("widgets") or []
    except Invalid:
        return []


def widget_showing(kind):
    """Is a widget of this type up (fast path: "put weather top right" moves it rather than adding one)?"""
    return any(w.get("type") == kind for w in _widget_list())


def _check_screen(screen):
    role = norm_screen(screen)
    if role is None:
        raise Invalid(f'unknown screen "{screen}" (main monitor, second monitor, laptop screen, or empty for the current one)')
    return role or "current"


def _check_position(position):
    if not position:
        return "-"
    pos = norm_position(position)
    if pos is None:
        raise Invalid(f'unknown position "{position}" ({", ".join(WIDGET_POSITIONS)})')
    return pos


@safe
def widget_add(type, screen="", position="", label="", minutes=0, seconds=0, tz="", analog=False, text="", pinned=False,
               size=""):
    """Show a desktop widget. type: clock | timer | stopwatch | media | stats | note | calendar (agenda: main Google
    Calendar + Outlook + tracker due dates) | due (tracker) | orrin (your status + tasks) | usage (Claude tokens) |
    weather | network (VPN + Wi-Fi) | projects (project tracker) (see widget_types()).
    screen: main monitor / second monitor / laptop screen, empty = the one in use. position: top-left …
    bottom-right, empty = the type's default. clock: tz (city or IANA zone), analog. timer: minutes/seconds.
    note: text. pinned: stays above windows. size: small | normal | large | huge (stats becomes a dashboard)."""
    t = str(type or "").lower().strip()
    types = widget_types()
    t = WIDGET_ALIASES.get(t, t)
    if t not in (types or WIDGET_TYPES):
        raise Invalid(f'unknown widget type "{type}" ({", ".join(types)})')
    role, pos = _check_screen(screen), _check_position(position)
    params = {}
    label = " ".join(str(label or "").split())[:32]
    if label:
        params["label"] = label
    if t == "clock":
        if tz:
            zone = city_tz(tz)
            if not zone:
                raise Invalid(f'unknown time zone or city "{tz}"')
            params["tz"] = zone
            params.setdefault("label", str(tz).title() if "/" not in str(tz) else zone.split("/")[-1].replace("_", " "))
        params["analog"] = bool(analog)
    if t == "timer":
        try:
            secs = float(minutes or 0) * 60 + float(seconds or 0)
        except (TypeError, ValueError):
            raise Invalid("minutes / seconds must be numbers")
        if not 1 <= secs <= 86400:
            raise Invalid("a timer runs from 1 second to 24 hours")
        params["seconds"] = round(secs)
    if t == "note":
        params["text"] = str(text or "")[:600]
    if pinned:
        params["pinned"] = True
    if size:
        sz = norm_size(size)
        if sz is None or sz in ("bigger", "smaller"):
            raise Invalid(f'unknown size "{size}" (small, normal, large, huge)')
        params["size"] = sz
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"widget {t} on {role} at {pos} {params}"}
    return _ipc_widgets("add", t, role, pos, json.dumps(params))


def _widget_targets(target, screen=""):
    """'clock' / 'timer4' / 'all' (+ screen) → the matching widgets."""
    t = _norm(target or "").replace("widgets", "all").replace("widget", "").strip() or "all"
    t = WIDGET_ALIASES.get(t, t)
    role = _check_screen(screen) if screen else ""
    items = _widget_list()
    if role == "current":
        try:
            role = _ipc_widgets("list").get("current", "")
        except Invalid:
            role = ""
    hits = [w for w in items if (w["id"] == t or t == "all" or w["type"] == t) and (not role or w["screen"] == role)]
    return hits


@safe
def widget_remove(target, screen=""):
    """Close desktop widgets. target: a widget id, a type (clock, timer…), or "all"; screen narrows it.
    Removing a note needs Trevor's yes (its text is lost)."""
    hits = _widget_targets(target, screen)
    if not hits:
        raise Invalid(f"no {target} widget" + (f" on the {screen}" if screen else "") + " is showing")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": "remove " + ", ".join(w["id"] for w in hits)}
    for w in hits:
        _ipc_widgets("remove", w["id"])
    return {"ok": True, "removed": [w["id"] for w in hits], "types": sorted({w["type"] for w in hits})}


@safe
def widget_move(target, screen="", position="", pinned=None, size=""):
    """Move a desktop widget (the newest match) to another screen and/or position; pinned true/false
    puts it above windows or back behind them; size small | normal | large | huge | bigger | smaller.
    Widgets sit anywhere (the HUD saves fractions per monitor): a named position puts it there, kept
    off the edges and nudged clear of other widgets; a new screen alone keeps its relative spot."""
    hits = _widget_targets(target)
    if not hits:
        raise Invalid(f"no {target} widget is showing")
    w = hits[-1]
    role = _check_screen(screen) if screen else "-"
    pos = _check_position(position)
    sz = norm_size(size) if size else ""
    if sz is None:
        raise Invalid(f'unknown size "{size}" (small, normal, large, huge, bigger, smaller)')
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"move {w['id']} to {role} {pos} pinned={pinned} size={sz}"}
    r = _ipc_widgets("move", w["id"], role, pos, "-") if (role != "-" or pos != "-") else {"ok": True, "id": w["id"]}
    if r.get("ok") and pinned is not None:
        _ipc_widgets("pin", w["id"], "true" if pinned else "false")
        r["pinned"] = bool(pinned)
    if r.get("ok") and sz:
        rs = _ipc_widgets("resize", w["id"], sz)
        if not rs.get("ok"):
            return rs
        r["size"] = rs.get("size")
    return r


@safe
def widget_reset():
    """Put every widget on the connected monitors back in its type's default spot (sizes kept)."""
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": "reset the widget layout"}
    return _ipc_widgets("reset")


@safe
def widget_list():
    """Desktop widgets showing now: id, type, screen (main / diag / media), position, label, timer time left."""
    try:
        d = _ipc_widgets("list")
    except Invalid as e:
        raise e
    return {"ok": True, "docked": d.get("docked"), "current_screen": d.get("current"), "widgets": d.get("widgets", [])}


def widget_note_count(target, screen=""):
    try:
        return sum(1 for w in _widget_targets(target, screen) if w["type"] == "note")
    except Invalid:
        return 0


# ── what each screen's HUD shows (quickshell/Roles.qml, through `qs ipc call roles …`) ──
# Not widgets: a whole screen's panel (arc-reactor clock / diagnostics wall / audio deck /
# nothing), saved per monitor. Never moves workspaces.
SCREEN_ROLES = ["auto", "clock", "stats", "music", "none"]
ROLE_WORDS = [   # spoken → role; fullmatch on the normalized phrase
    (r"(?:the )?(?:arc |alchemical |alchemy )?(?:reactor|clock|time|circle|astrolabe)(?: panel| hud| view)?", "clock"),
    (r"(?:the )?(?:system )?(?:stats|statistics|diagnostics|diag|telemetry)(?: wall| panel| hud| view)?", "stats"),
    (r"(?:the )?(?:music|media|audio|now playing|visualizer|visualiser|player|spotify)(?: deck| panel| hud| view)?", "music"),
    (r"nothing|none|blank|empty|(?:just )?(?:the )?grid|no panel|off", "none"),
    (r"auto|automatic|default|normal", "auto"),
]
# Spoken screen → the HUD's target token. "TV" = any screen that isn't a Dell / Acer / the laptop
ROLE_SCREENS = [
    (r"(?:the |my )?(?:tv|t v|television|telly)(?: screen)?", "tv"),
    (r"(?:the |my )?(?:i ?pad|tablet)(?: screen| display)?", "ipad"),
    (r"(?:the |my )?(?:laptop(?: screen| display)?|(?:built in|internal) (?:screen|display))", "laptop"),
    (r"(?:the |my )?(?:monitor|screen|display) (?:1|one)", "monitor 1"),
    (r"(?:the |my )?(?:monitor|screen|display) (?:2|two)", "monitor 2"),
    (r"(?:the |my )?(?:monitor|screen|display) (?:3|three)", "monitor 3"),
    (r"(?:the |my )?(?:main|primary|first|left)(?: (?:monitor|screen|display))?", "main"),
    (r"(?:the |my )?(?:second|middle|diagnostics?)(?: (?:monitor|screen|display))?", "diag"),
    (r"(?:this|current|the current)(?: (?:monitor|screen|display))?|this one|here", "current"),
]


def norm_role(spoken):
    """'the music deck' → 'music'; None if it isn't a role."""
    t = _norm(spoken or "")
    t = re.sub(r"^(?:a|an|my)\s+", "", t)
    for pat, role in ROLE_WORDS:
        if re.fullmatch(pat, t):
            return role
    return t if t in SCREEN_ROLES else None


def norm_role_screen(spoken):
    """'the TV' / 'monitor 2' / 'laptop screen' / '' → HUD target token ('' = the focused one); None if unknown."""
    t = _norm(spoken or "")
    t = re.sub(r"^(?:on|to|for)\s+", "", t)
    if t in ("", "-"):
        return "current"
    for pat, token in ROLE_SCREENS:
        if re.fullmatch(pat, t):
            return token
    return None


@safe
def set_screen_role(screen, role):
    """Choose what a screen's HUD shows: clock (the big clock) | stats (diagnostics) | music (audio deck +
    visualizer) | none (grid only) | auto (by position). screen: "TV" | "laptop screen" | "monitor 2" |
    "main monitor" | "second monitor" | "" (the one in use). Saved per monitor; workspaces don't move."""
    r = norm_role(role)
    if r is None:
        raise Invalid(f"role must be one of: {', '.join(SCREEN_ROLES)}")
    s = norm_role_screen(screen)
    if s is None:
        raise Invalid(f'unknown screen "{screen}" (TV, laptop screen, monitor 1/2, main / second monitor, or empty for this one)')
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"roles set {s} {r}"}
    rc, out, err = _run(_qs("roles", "set", s, r), timeout=4)
    if rc != 0:
        raise Invalid("the HUD isn't answering (screen roles need Quickshell running)")
    try:
        d = json.loads(out)
    except ValueError:
        raise Invalid(f"unexpected reply from the HUD: {out[:120]}")
    if not d.get("ok"):
        raise Invalid(d.get("error") or "the HUD refused")
    return {"ok": True, "role": r, "screens": [x.get("name") for x in d.get("set", [])]}


# ── weather (Open-Meteo: no key, no account; read-only) ──
HUD_SETTINGS = HOME / ".config/quickshell/settings.json"
DEFAULT_PLACE = "Waterloo, Ontario"
WMO = {0: "clear", 1: "mostly clear", 2: "partly cloudy", 3: "overcast", 45: "foggy", 48: "foggy",
       51: "light drizzle", 53: "drizzle", 55: "heavy drizzle", 56: "freezing drizzle", 57: "freezing drizzle",
       61: "light rain", 63: "rain", 65: "heavy rain", 66: "freezing rain", 67: "freezing rain",
       71: "light snow", 73: "snow", 75: "heavy snow", 77: "snow grains", 80: "light showers", 81: "showers",
       82: "heavy showers", 85: "snow showers", 86: "heavy snow showers", 95: "thunderstorms",
       96: "thunderstorms with hail", 99: "thunderstorms with hail"}
_places = {}


def _get_json(url, timeout=4):
    req = urllib.request.Request(url, headers={"User-Agent": "orrinctl/2"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read(200_000))


def home_place():
    """Settings → orrinPlace, else Waterloo."""
    try:
        return str(json.loads(HUD_SETTINGS.read_text()).get("orrinPlace") or DEFAULT_PLACE)
    except (OSError, ValueError):
        return DEFAULT_PLACE


@safe
def weather(place=""):
    """Current weather plus today's and tomorrow's forecast, for a place (default: home)."""
    place = " ".join(str(place or "").split()) or home_place()
    if len(place) > 60 or not re.fullmatch(r"[\w .,'-]+", place):
        raise Invalid("place must be a town or city name")
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"weather for {place}"}
    key = place.lower()
    if key not in _places:
        name, _, region = place.partition(",")
        g = _get_json("https://geocoding-api.open-meteo.com/v1/search?count=5&language=en&name="
                      + urllib.parse.quote(name.strip()))
        hits = g.get("results") or []
        if region.strip():
            r = region.strip().lower()
            hits = [h for h in hits if r in " ".join(str(h.get(k, "")) for k in ("admin1", "country", "country_code")).lower()] or hits
        if not hits:
            raise Invalid(f'no place called "{place}"')
        h = hits[0]
        _places[key] = (h["latitude"], h["longitude"], h["name"])
    lat, lon, name = _places[key]
    w = _get_json(f"https://api.open-meteo.com/v1/forecast?latitude={lat}&longitude={lon}&timezone=auto&forecast_days=2"
                  "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m"
                  "&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code")
    c, d = w["current"], w["daily"]
    day = lambda i: {"high_c": round(d["temperature_2m_max"][i]), "low_c": round(d["temperature_2m_min"][i]),
                     "sky": WMO.get(d["weather_code"][i], "mixed"), "rain_chance_pct": d["precipitation_probability_max"][i]}
    return {"ok": True, "place": name, "now": {"temp_c": round(c["temperature_2m"]),
            "feels_like_c": round(c["apparent_temperature"]), "sky": WMO.get(c["weather_code"], "mixed"),
            "wind_kmh": round(c["wind_speed_10m"])}, "today": day(0), "tomorrow": day(1)}


# ── Orrin's own voice volume (Settings → ORRIN → VOICE VOLUME) ──
VOICE_STEP = 15


def _hud_settings():
    try:
        return json.loads(HUD_SETTINGS.read_text())
    except (OSError, ValueError):
        return {}


def _write_hud_setting(key, value):
    """One key in quickshell/settings.json, written atomically. The HUD (FileView watchChanges)
    reloads it, and Orrin's Config re-reads it by mtime, so the next sentence is at the new level."""
    data = _hud_settings()
    data[key] = value
    tmp = HUD_SETTINGS.with_suffix(".orrin.tmp")
    tmp.write_text(json.dumps(data, indent=4, ensure_ascii=False) + "\n")
    tmp.replace(HUD_SETTINGS)


def _speaker_in_use(mac):
    """Orrin is talking through the Bluetooth speaker: it's connected and the default output isn't
    headphones (the same rule as core/voice.py Speaker.wanted + core/effects.on_headphones)."""
    if not mac:
        return False
    rc, out, _ = _run(["pactl", "-f", "json", "list", "sinks"], timeout=3)
    rc2, default, _ = _run(["pactl", "get-default-sink"], timeout=3)
    try:
        sinks = json.loads(out) if rc == 0 else []
    except ValueError:
        return False
    if not any(s.get("name", "").startswith("bluez_output." + mac.replace(":", "_")) for s in sinks):
        return False
    for s in sinks:
        if s.get("name") == default:
            p = s.get("properties", {})
            hints = " ".join(str(x) for x in (p.get("device.form_factor"), p.get("device.icon_name"), s.get("active_port")))
            return not (re.search(r"head(phone|set)", hints, re.I) or p.get("device.bus") == "usb")
    return True


@safe
def orrin_volume(action, percent=0):
    """Orrin's own speaking volume (not the music). action: up | down (one step) | set (percent 0-100).
    Changes the Bluetooth speaker's own level instead when that's what Orrin is playing on and it
    has a separate level."""
    action = _choice(action, ["up", "down", "set"], "action")
    cfg = _hud_settings()
    key = "orrinVoiceVolume"
    try:
        if int(cfg.get("orrinSpeakerVolume", -1)) >= 0 and _speaker_in_use(str(cfg.get("orrinSpeaker") or "")):
            key = "orrinSpeakerVolume"
        now = int(round(float(cfg.get(key, 60))))
    except (TypeError, ValueError):
        now = 60
    if action == "set":
        new = _int(str(percent).rstrip("%"), 0, 100, "percent")
    elif action == "up":
        new = min(100, now + VOICE_STEP)
    else:
        new = max(10, now - VOICE_STEP)          # a step down never makes him inaudible
    where = "Bluetooth speaker" if key == "orrinSpeakerVolume" else "voice"
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"Orrin {where} volume {now}% → {new}%", "percent": new, "was": now}
    if new != now or key not in cfg:
        _write_hud_setting(key, new)
    return {"ok": True, "percent": new, "was": now, "where": where,
            **({"note": "already at the limit"} if new == now and action != "set" else {})}


def skins():
    """Installed HUD skins (quickshell/skins/<id>/skin.json; _template and the like aren't skins)."""
    from core import persona
    try:
        return sorted(p.parent.name for p in persona.SKINS_DIR.glob("*/skin.json") if not p.parent.name.startswith("_"))
    except OSError:
        return []


def skin_current():
    """The HUD skin in use (alchemos, legacy, …), "" if the HUD isn't answering."""
    rc, out, _ = _run(_qs("skin", "get"), timeout=3)
    return out if rc == 0 and re.fullmatch(r"[a-z0-9][a-z0-9_-]*", out or "") else ""


def _combat_label(action, what="COMBAT"):
    from core import persona
    return persona.skinned(f"{what} → {action}")          # ALCHEMOS: ATHANOR → KINDLE / BANK, DOWNLOADS → DISTIL (core/lines.py)


def _persona_label(name):
    from core import persona
    return persona.label(name) if persona.norm(name) else str(name or "").upper()


@safe
def set_skin(name):
    """The HUD's look (quickshell/Skin.qml): an installed skin's id (alchemos, the default; legacy, a private
    overlay that may be missing; any other folder in quickshell/skins) | toggle (the legacy skin and back).
    Behaviour, tools and wake word are the same in every skin."""
    name = _choice(name, skins() + ["toggle"], "name")
    r = _do(f"skin {name}", _qs("skin", "toggle") if name == "toggle" else _qs("skin", "set", name), timeout=4)
    if not r.get("ok") or r.get("dry_run"):
        return r
    res = r.get("result", "")
    if not res.startswith("skin "):
        return {"ok": False, "error": res or "the HUD didn't switch"}
    now = res.split()[1]
    from core import persona
    label = persona.os_name_of(now) if now != "legacy" else "Legacy"     # the incoming skin's name, not settings.json's
    return {"ok": True, "skin": now, "say": f"{label} skin, sir."}


def orrin_persona(name):
    """Who answers by default: orrin | friday (core/persona.py). Same brain, tools and memory; SELENE has
    her own voice and manner. The switch is announced in the new voice (by the voice loop when the
    change comes from Settings, IPC or Claude; as this reply when it's the fast path)."""
    from core import persona
    name = _choice(persona.norm(name) or name, ["orrin", "selene"], "name")    # "orrin" / "selene" too
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"persona → {name}"}
    changed = persona.set_active(name)
    return {"ok": True, "persona": name, "changed": changed, "say": persona.switch_reply(name, changed)}


# ── audio devices (mcp/audio_devices.py: kinds, spoken names, stream moves, his explicit choice) ──
def _audio_pick(direction, device):
    import audio_devices as AD
    what = "output" if direction == "out" else "microphone"
    state, hit = AD.resolve(device, direction)
    if state == "ask":
        names = [d["label"] for d in hit]
        return None, {"ok": True, "ambiguous": True, "choices": [d["name"] for d in hit],
                      "say": f"Which one, sir: {', '.join(names[:-1])} or {names[-1]}?"}
    if state == "none":
        raise Invalid(f"{hit}" if hit.startswith("no ") or hit.startswith("that") else hit)
    if state == "connect":
        if DRY_RUN:
            return None, {"ok": True, "dry_run": True, "would": f"connect the room speaker {hit} and switch the {what} to it"}
        sink = AD._connect_bt(hit)
        if not sink:
            raise Invalid("the room speaker didn't answer over Bluetooth")
        return {"name": sink, "label": "room speaker", "kind": "speaker"}, None
    return hit, None


@safe
def set_audio_output(device):
    """Switch the sound output (and everything playing) to a device: headphones / headset, speaker (the Google Home),
    TV, laptop, or a name from list_audio_devices. Ambiguous names ask instead of guessing."""
    import audio_devices as AD
    d, early = _audio_pick("out", device)
    if early:
        return early
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"output → {d['name']}"}
    r = AD.switch("out", d["name"])
    if r.get("ok"):
        r.update(label=d["label"], kind=d["kind"])
    return r


@safe
def set_audio_input(device):
    """Switch the default microphone: headset (mic), laptop (built-in), USB, or a name from list_audio_devices.
    Orrin's own wake-word mic follows Settings → ORRIN → INPUT DEVICE (AUTO picks a headset mic itself)."""
    import audio_devices as AD
    d, early = _audio_pick("in", device)
    if early:
        return early
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"input → {d['name']}"}
    r = AD.switch("in", d["name"])
    if r.get("ok"):
        r.update(label=d["label"], kind=d["kind"])
        if d["bluetooth"]:
            r["note"] = "a Bluetooth headset mic switches the headphones to call quality while it's in use"
    return r


@safe
def list_audio_devices():
    """Sound outputs and microphones: name, label, kind (headphones | speaker | laptop | tv | usb), default, unplugged."""
    import audio_devices as AD
    return {"ok": True, "outputs": AD.devices("out"), "inputs": AD.devices("in"),
            "room_speaker_paired": bool(AD.room_speaker_mac())}


AUDIO_SAY = {"headphones": "your headphones", "speaker": "the room speaker", "laptop": "the laptop", "tv": "the TV",
             "usb": "the USB audio"}


def audio_said(r, mic=False):
    """Fast-path reply for a switch result (spoken on the new output)."""
    if r.get("ambiguous"):
        return r["say"]
    if mic:
        m = {"headphones": "your headset mic", "laptop": "the laptop mic", "usb": "the USB mic"}.get(r.get("kind"))
        return f"Using {m}, sir." if m else f"Microphone set to {r.get('label') or 'that'}, sir."
    return f"Audio's on {AUDIO_SAY.get(r.get('kind'), r.get('label') or 'that')}, sir."


# ── Spotify (mcp/spotify_api.py) and DJ mode (core/dj.py, in the voice process) ──
SPOTIFY_ACTIONS = ["play", "pause", "next", "previous", "volume", "shuffle_on", "shuffle_off", "repeat_off", "repeat_track",
                   "repeat_context", "seek", "forward", "back", "restart"]
MPRIS_OK = {"play", "pause", "next", "previous"}


def _sp():
    import spotify_api
    return spotify_api


def _spotify(fn):
    """Like safe(), and a SpotifyError becomes {"ok": False, "error", "say"} with its spoken line."""
    def wrapper(*a, **kw):
        S = _sp()
        try:
            return fn(*a, **kw)
        except S.SpotifyError as e:
            return {"ok": False, "error": str(e), "say": e.say}
        except Invalid as e:
            return {"ok": False, "error": str(e)}
        except Exception as e:
            return {"ok": False, "error": f"{type(e).__name__}: {e}"[:300]}
    wrapper.__name__, wrapper.__doc__ = fn.__name__, fn.__doc__
    wrapper.__wrapped__ = fn
    return wrapper


@_spotify
def spotify_player(action, value=0):
    """Spotify playback. play / pause / next / previous fall back to MPRIS when the Web API can't
    (not connected, or not Premium), and say so. volume: value 0-100 (Spotify's own volume, which
    is the only one for a Connect device like the Google Home). seek: value = seconds into the track;
    forward / back: value seconds (default 15); restart = from the top."""
    S = _sp()
    action = _choice(action, SPOTIFY_ACTIONS, "action")
    if DRY_RUN:
        return {"ok": True, "would": f"spotify {action} {value or ''}".strip()}
    if action in MPRIS_OK and (not S.connected() or S.premium() is False):
        r = S.mpris(action)
        if r["ok"] and S.premium() is False:
            r["note"] = "not Premium: MPRIS only"
        return r
    if not S.connected():
        raise S.NotConnected()
    try:
        if action == "play":
            S.api("PUT", "/me/player/play", {"device_id": S.ensure_device()})
        elif action == "pause":
            S.api("PUT", "/me/player/pause")
        elif action in ("next", "previous"):
            S.api("POST", f"/me/player/{action}")
        elif action == "volume":
            S.set_volume(_int(str(value).rstrip("%"), 0, 100, "volume"))
        elif action.startswith("shuffle"):
            S.api("PUT", "/me/player/shuffle", {"state": "true" if action == "shuffle_on" else "false"})
        elif action.startswith("repeat"):
            S.api("PUT", "/me/player/repeat", {"state": action.split("_", 1)[1]})
        else:
            st = S.state() or {}
            pos = st.get("progress_ms") or 0
            step = int(float(value or 15) * 1000)
            ms = {"seek": int(float(value or 0) * 1000), "forward": pos + step, "back": max(0, pos - step), "restart": 0}[action]
            S.api("PUT", "/me/player/seek", {"position_ms": max(0, ms)})
    except S.PremiumRequired:
        if action in MPRIS_OK:
            r = S.mpris(action)
            if r["ok"]:
                return dict(r, note="not Premium: MPRIS only")
        raise
    except S.NoDevice:
        if action in MPRIS_OK:
            r = S.mpris(action)
            if r["ok"]:
                return r
        raise
    return {"ok": True, "action": action}


@_spotify
def spotify_play(query, kind="any", device=""):
    """Find and play a track / album / artist / one of his playlists by name ("discovery by daft punk",
    "my study playlist", "liked songs"). device: a Spotify Connect device to play on ("" = current)."""
    S = _sp()
    query = " ".join(str(query or "").split())[:120]
    kind = _choice(kind or "any", ["any", "track", "album", "artist", "playlist"], "kind")
    if not query:
        raise Invalid("play what?")
    if DRY_RUN:
        return {"ok": True, "would": f"spotify play {kind} {query!r}" + (f" on {device}" if device else "")}
    if not S.connected():
        raise S.NotConnected()
    r = S.play_query(query, kind, device)
    if r.get("ok"):
        r["say"] = f"Playing {S.describe(r)}" + (", sir." if r.get("via") != "mpris" else ", sir. Through the desktop app, as you're not on Premium.")
    return r


@_spotify
def spotify_queue(query):
    """Add a track to the Spotify queue by name ("one more time by daft punk")."""
    S = _sp()
    query = " ".join(str(query or "").split())[:120]
    if not query:
        raise Invalid("queue what?")
    if DRY_RUN:
        return {"ok": True, "would": f"spotify queue {query!r}"}
    if not S.connected():
        raise S.NotConnected()
    hit = S.resolve(query, "track")
    S.queue_add(hit["uri"])
    return {"ok": True, **hit, "say": f"{S.describe(hit)} is in the queue, sir."}


@_spotify
def spotify_like(remove=False):
    """Save the current song to his Liked Songs (remove=true takes it out)."""
    S = _sp()
    if DRY_RUN:
        return {"ok": True, "would": "spotify " + ("unlike" if remove else "like") + " current track"}
    if not S.connected():
        raise S.NotConnected()
    np = S.now_playing()
    if not np.get("uri"):
        return {"ok": False, "error": "nothing playing", "say": "Nothing's playing, sir."}
    S.save_tracks([np["uri"]], remove=bool(remove))
    name = f"{np['title']} by {np['artist']}" if np.get("artist") else np.get("title", "it")
    return {"ok": True, "title": np.get("title"), "artist": np.get("artist"), "removed": bool(remove),
            "say": (f"Removed {name} from your Liked Songs, sir." if remove else f"Saved {name} to your Liked Songs, sir.")}


@_spotify
def spotify_now_playing():
    """What Spotify is playing, on which device, its volume, shuffle and repeat."""
    S = _sp()
    if not S.connected():
        return what_is_playing()
    return S.now_playing()


@_spotify
def spotify_devices():
    """Spotify Connect devices (name, type, active, volume)."""
    S = _sp()
    if not S.connected():
        raise S.NotConnected()
    return {"ok": True, "devices": [{"name": d.get("name"), "type": d.get("type"), "active": d.get("is_active"),
                                     "volume": d.get("volume_percent")} for d in S.devices()]}


@_spotify
def spotify_transfer(device):
    """Move Spotify playback to a Connect device ("laptop", "google home", or a name from spotify_devices)."""
    S = _sp()
    if DRY_RUN:
        return {"ok": True, "would": f"spotify transfer to {device}"}
    if not S.connected():
        raise S.NotConnected()
    d, say = S.resolve_device(device)
    if not d:
        return {"ok": False, "error": say, "say": say}
    S.transfer(d["id"], start=True)
    return {"ok": True, "device": d.get("name"), "type": d.get("type"), "say": f"Playing on {d.get('name')}, sir."}


DJ_SOCK = RUNTIME / "orrin" / "dj.sock"


def _dj(op, timeout=15, **kw):
    """One op to DJ mode in the running voice process (core/dj.py)."""
    import socket
    if DRY_RUN:
        return {"ok": True, "would": f"dj {op} {kw or ''}".strip()}
    try:
        c = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        c.settimeout(timeout)
        c.connect(str(DJ_SOCK))
        c.sendall((json.dumps({"op": op, **kw}) + "\n").encode())
        buf = b""
        while not buf.endswith(b"\n"):
            chunk = c.recv(65536)
            if not chunk:
                break
            buf += chunk
        c.close()
        return json.loads(buf.decode() or "{}")
    except (OSError, ValueError):
        return {"ok": False, "error": "Orrin's voice loop isn't running",
                "say": "DJ mode needs me running, sir. Switch me on in Settings, under Orrin."}


def dj_start(mood=""):
    """DJ mode: build a set from his library for a vibe ("studying", "gym", "gaming", or any description)."""
    return _dj("start", mood=" ".join(str(mood or "").split())[:200])


def dj_stop():
    """End DJ mode (the music keeps playing)."""
    return _dj("stop")


def dj_adjust(direction, note=""):
    """Steer the running set: direction "more" (more like the current track) or "less" (away from it)."""
    return _dj("adjust", direction=_choice(direction, ["more", "less"], "direction"), note=str(note or "")[:120])


def dj_keep():
    """Keep the current vibe for the rest of the set and its refills."""
    return _dj("keep")


def dj_chatter(level):
    """How often DJ mode talks between tracks: off, rare (every 4-5) or normal (every 2-3)."""
    return _dj("chatter", level=str(level or ""))


def dj_status():
    """DJ mode: on/off, set name, mood, now playing, next three."""
    return _dj("status")


def dj_save_mood(name):
    """Save the running set's vibe as a mood preset under this name."""
    return _dj("save_mood", name=str(name or "")[:30])


# ── background tasks (run by the voice process, core/tasks.py) ──
MAX_QUEUED_TASKS = 4


def start_task(title, instructions):
    """Queue a long, multi-step job. Orrin's task runner picks it up (at most two at once), runs it
    with its own Claude session behind the same confirmations, and announces the result."""
    title = " ".join(str(title or "").split())[:80]
    instructions = str(instructions or "").strip()[:4000]
    if not title or not instructions:
        return {"ok": False, "error": "a task needs a short title and instructions"}
    if len(db.list_tasks(status="queued")) >= MAX_QUEUED_TASKS:
        return {"ok": False, "error": "too many tasks already waiting", "say": "I've a queue of tasks already, sir."}
    if DRY_RUN:
        return {"ok": True, "would": f"queue task {title!r}"}
    tid = db.add_task(title, instructions)
    return {"ok": True, "task": tid, "say": "I've started on that in the background, sir. I'll let you know when it's done."}


@safe
def project_status(name=""):
    """His project tracker (read-only, from the cache the HUD refreshes; projects.py): no name = what's in
    progress + the next milestone; a name = that project's progress, next step, next milestone, target, blockers."""
    import projects
    return projects.status(" ".join(str(name or "").split())[:80])


# ── registry, confirmation policy, HUD labels ──
TOOLS = {f.__name__: f for f in [
    open_app, close_focused_window, switch_workspace, move_window_to_workspace, set_theme, lights,
    media, what_is_playing, system_status, vpn, ipad_screen, combat, downloads, sd_photos, open_uwcs, lock_screen, power,
    set_timer, set_reminder, list_reminders, cancel_reminder, remember, recall, forget, open_in_browser, weather,
    widget_add, widget_remove, widget_move, widget_reset, widget_list, set_screen_role, set_profile_theme, orrin_volume, orrin_persona, set_skin, start_task, screenshot,
    set_audio_output, set_audio_input, list_audio_devices, eq, clear_snow,
    spotify_player, spotify_play, spotify_queue, spotify_like, spotify_now_playing, spotify_devices, spotify_transfer,
    dj_start, dj_stop, dj_adjust, dj_keep, dj_chatter, dj_status, dj_save_mood, project_status,
]}


def confirmation_prompt(tool, args):
    """Spoken question if this call needs Trevor's "yes" first, else None.

    Enforced by Orrin itself (not the model): power, closing windows, deleting
    anything, the Proton kill switch.
    """
    a = args or {}
    if tool == "power":
        what = POWER.get(str(a.get("action", "")).lower())
        return f"Shall I {what}, sir?" if what else None   # invalid action fails validation anyway
    if tool == "close_focused_window":
        return f"Close {focused_window_name()}, sir?"
    if tool == "forget":
        f = fact_text(a.get("fact_id"))
        return f"Forget that {f.rstrip('.!')}, sir?" if f else "Forget that, sir?"
    if tool == "downloads" and str(a.get("action", "")).lower() in ("tidy", "undo"):
        if str(a.get("action")).lower() == "undo":
            return "Undo the last downloads sort, sir?"
        n = downloads_pending()
        return f"Sort {n} file{'s' if n != 1 else ''} out of your downloads, sir?" if n else None
    if tool == "sd_photos" and str(a.get("action", "")).lower() == "send":
        n = int(_sd_status().get("unsent") or 0)
        return f"Send {n} starred {'photo' if n == 1 else 'photos'} to your phone, sir?" if n else None   # none: it says so
    if tool == "cancel_reminder":
        return "Cancel that reminder, sir?"
    if tool == "undo_last":
        return undo_confirmation()
    if tool == "widget_remove":
        n = widget_note_count(a.get("target", ""), a.get("screen", ""))
        if n:
            return ("Remove that note, sir? Its text will be lost." if n == 1
                    else f"That closes {n} notes, sir, and their text is lost. Go ahead?")
    if tool == "vpn" and str(a.get("action", "")).lower() == "killswitch_on":
        return "Turn on the Proton kill switch, sir? It cuts the internet if the tunnel drops."
    return None


def tool_label(tool, args):
    """HUD line for a running tool, e.g. 'THEME → MARK III'."""
    a = args or {}
    v = lambda k: str(a.get(k, "")).replace("_", " ").upper()
    labels = {
        "open_app": lambda: f"OPEN → {v('name')}" + (f" · WS {v('workspace')}" if a.get("workspace") not in (None, "", 0, "0") else ""),
        "close_focused_window": lambda: "WINDOW → CLOSE",
        "switch_workspace": lambda: f"WORKSPACE → {v('n')}",
        "move_window_to_workspace": lambda: f"MOVE → WS {v('n')}",
        "set_theme": lambda: f"THEME → {match_preset(str(a.get('preset', ''))) or v('preset')}",
        "lights": lambda: f"LIGHTS → {v('action')} {v('value')}".strip(),
        "media": lambda: f"MEDIA → {v('action')} {v('value')}".strip(),
        "what_is_playing": lambda: "MEDIA → NOW PLAYING",
        "system_status": lambda: "SYSTEM → STATUS",
        "vpn": lambda: {"CONNECT PROTON": "VPN → PROTON", "OPEN SCHOOL LOGIN": "VPN → SCHOOL"}.get(v("action"), f"VPN → {v('action')}"),
        "ipad_screen": lambda: f"IPAD → {v('action')}",
        "combat": lambda: _combat_label(v("action")),
        "downloads": lambda: _combat_label(v("action"), "DOWNLOADS"),
        "sd_photos": lambda: f"SD CARD → {v('action')}",
        "open_uwcs": lambda: f"UW CS → {v('host') or 'UWCS'}",
        "lock_screen": lambda: "SYSTEM → LOCK",
        "screenshot": lambda: f"SCREENSHOT → {v('mode') or 'REGION'}",
        "power": lambda: f"POWER → {v('action')}",
        "set_timer": lambda: f"TIMER → {v('minutes')} MIN",
        "set_reminder": lambda: f"REMINDER → {v('when')}",
        "list_reminders": lambda: "REMINDERS → LIST",
        "cancel_reminder": lambda: "REMINDER → CANCEL",
        "remember": lambda: "MEMORY → STORE",
        "recall": lambda: "MEMORY → RECALL",
        "forget": lambda: "MEMORY → FORGET",
        "open_in_browser": lambda: "BROWSER → CLAUDE",
        "weather": lambda: f"WEATHER → {v('place') or 'HOME'}",
        "project_status": lambda: f"PROJECTS → {v('name') or 'ALL'}",
        "widget_add": lambda: f"WIDGET → {v('type')}" + (f" · {v('tz') or v('label')}" if a.get("tz") or a.get("label") else "")
                              + (f" @ {(WIDGET_ROLES.get(norm_screen(a.get('screen')) or '', '') or 'HERE').upper()}"),
        "widget_remove": lambda: f"WIDGET ✕ {v('target') or 'ALL'}" + (f" @ {v('screen')}" if a.get("screen") else ""),
        "widget_move": lambda: f"WIDGET → {v('target')} ⇢ {v('position') or v('screen') or v('size') or ('PIN' if a.get('pinned') else 'UNPIN' if a.get('pinned') is False else '')}".rstrip(" ⇢"),
        "widget_list": lambda: "WIDGETS → LIST",
        "widget_reset": lambda: "WIDGETS → RESET LAYOUT",
        "set_screen_role": lambda: f"SCREEN → {(norm_role_screen(a.get('screen')) or v('screen')).upper()} ⇢ {(norm_role(a.get('role')) or v('role')).upper()}",
        "set_profile_theme": lambda: f"DISPLAY THEME → {PROFILE_SPOKEN.get(norm_profile(a.get('profile')) or '', v('profile')).upper()} ⇢ {(norm_profile_theme(a.get('preset')) or v('preset')).upper()}",
        "orrin_volume": lambda: f"VOICE → {v('percent') + '%' if a.get('action') == 'set' else v('action')}",
        "orrin_persona": lambda: f"PERSONA → {_persona_label(a.get('name'))}",
        "set_skin": lambda: f"SKIN → {v('name')}",
        "start_task": lambda: f"TASK → {v('title')}",
        "set_audio_output": lambda: f"AUDIO OUT → {v('device')}",
        "eq": lambda: f"HEADPHONE EQ → BASS {a.get('value')}" if a.get("action") == "bass" else f"HEADPHONE EQ → {v('action')}",
        "set_audio_input": lambda: f"MIC → {v('device')}",
        "clear_snow": lambda: "SEASON → CLEAR SNOW",
        "list_audio_devices": lambda: "AUDIO → DEVICES",
        "spotify_player": lambda: f"SPOTIFY → {v('action')} {v('value') if a.get('value') else ''}".strip(),
        "spotify_play": lambda: f"SPOTIFY ▶ {v('query')}" + (f" @ {v('device')}" if a.get("device") else ""),
        "spotify_queue": lambda: f"SPOTIFY + QUEUE {v('query')}",
        "spotify_like": lambda: "SPOTIFY → UNLIKE" if a.get("remove") else "SPOTIFY → ♥ LIKE",
        "spotify_now_playing": lambda: "SPOTIFY → NOW PLAYING",
        "spotify_devices": lambda: "SPOTIFY → DEVICES",
        "spotify_transfer": lambda: f"SPOTIFY → {v('device')}",
        "dj_start": lambda: f"DJ → {v('mood') or 'MIX'}",
        "dj_stop": lambda: "DJ → OFF",
        "dj_adjust": lambda: f"DJ → {'MORE' if a.get('direction') == 'more' else 'LESS'} LIKE THIS",
        "dj_keep": lambda: "DJ → KEEP VIBE",
        "dj_chatter": lambda: f"DJ CHATTER → {v('level')}",
        "dj_status": lambda: "DJ → STATUS",
        "dj_save_mood": lambda: f"DJ → SAVE {v('name')}",
        "undo_last": lambda: "UNDO",
    }
    try:
        return labels[tool]()
    except Exception:
        return tool.replace("_", " ").upper()


# ── undo: what each tool changes, and how to put it back (mcp/action_history.py, docs/stage2-plan.md) ──
# Every tool in TOOLS is wrapped once (_recorded, at the end of this file). A reversible tool reads the state it's
# about to change (SNAPSHOT), runs, and on success records the call that reverts it (_inverse). A tool with side
# effects that can't be reverted records why not; a read-only one records nothing. Only the outermost call is
# recorded (set_timer adds a widget itself), and an undo's own calls never are.
import threading as _threading  # noqa: E402

import action_history as H  # noqa: E402

READ_ONLY = {"what_is_playing", "system_status", "list_reminders", "recall", "weather", "widget_list",
             "list_audio_devices", "spotify_now_playing", "spotify_devices", "dj_status", "project_status", "undo_last"}
# why each of these can't be undone (core/lines.py says it in the persona's words; "sent" has its own line)
WHY_NOT = {"open_app": "opened", "open_in_browser": "opened", "open_uwcs": "opened", "close_focused_window": "closed",
           "power": "power", "lock_screen": "locked", "screenshot": "taken", "remember": "memory", "forget": "memory",
           "set_reminder": "reminder", "cancel_reminder": "reminder", "start_task": "task", "widget_remove": "removed",
           "widget_reset": "reset", "clear_snow": "cleared", "vpn": "network", "ipad_screen": "screen", "combat": "combat",
           "set_skin": "skin", "orrin_persona": "persona", "spotify_play": "spotify", "spotify_queue": "spotify",
           "spotify_transfer": "spotify", "dj_stop": "dj", "dj_adjust": "dj", "dj_keep": "dj", "dj_chatter": "dj",
           "dj_save_mood": "dj", "downloads": "downloads", "set_profile_theme": "profile", "sd_photos": "sent"}
_rec = _threading.local()


def _depth():
    return getattr(_rec, "depth", 0)


def _wpctl_volume():
    """(volume 0-1.5, muted) of the default sink, or None."""
    rc, out, _ = _run(["wpctl", "get-volume", SINK], timeout=3)
    m = re.search(r"Volume:\s*([\d.]+)", out or "")
    return (float(m.group(1)), "MUTED" in out) if rc == 0 and m else None


def _govee_state():
    rc, out, _ = _run(["alchemos-govee", "status"], timeout=4)
    try:
        st = json.loads(out) if rc == 0 else {}
    except ValueError:
        st = {}
    return {"mode": st.get("mode"), "level": st.get("level")} if st.get("mode") else None


def _focused_window():
    rc, out, _ = _run(["hyprctl", "activewindow", "-j"], timeout=3)
    try:
        w = json.loads(out) if rc == 0 else {}
    except ValueError:
        w = {}
    return {"address": w.get("address"), "workspace": (w.get("workspace") or {}).get("id")} if w.get("address") else None


def _active_workspace():
    rc, out, _ = _run(["hyprctl", "activeworkspace", "-j"], timeout=3)
    try:
        return int(json.loads(out)["id"]) if rc == 0 else None
    except (ValueError, KeyError, TypeError):
        return None


def _qs_json(*args):
    rc, out, _ = _run(_qs(*args), timeout=4)
    try:
        return json.loads(out) if rc == 0 else None
    except ValueError:
        return None


def _snap_widget(args):
    hits = _widget_targets(args.get("target", ""))
    if not hits:
        return None
    w = hits[-1]
    return {k: w.get(k) for k in ("id", "screen", "shown_on", "position", "x", "y", "pinned", "scale")}


def _snap_spotify(args):
    a = str(args.get("action", "")).lower()
    if a not in ("volume", "shuffle_on", "shuffle_off", "repeat_off", "repeat_track", "repeat_context"):
        return {}
    try:
        st = _sp().state() or {}
    except Exception:
        return None
    return {"volume": (st.get("device") or {}).get("volume_percent"), "shuffle": st.get("shuffle_state"),
            "repeat": st.get("repeat_state")}


def _snap_audio(direction):
    import audio_devices as AD
    try:
        return {"name": AD._pactl("get-default-sink" if direction == "out" else "get-default-source")}
    except Exception:
        return None


# tool → (args) → the state it's about to change (None: can't read it, so it won't be undoable this time)
SNAPSHOT = {
    "set_theme": lambda a: {"preset": str(_qs_json("theme", "get", "preset") or "").strip('"') or None},
    "set_screen_role": lambda a: {"screens": {s["name"]: s.get("pick", "auto")
                                              for s in (_qs_json("roles", "get") or {}).get("screens", [])}},
    "widget_move": _snap_widget,
    "switch_workspace": lambda a: {"ws": _active_workspace()},
    "move_window_to_workspace": lambda a: _focused_window(),
    "media": lambda a: {"vol": _wpctl_volume()} if "volume" in str(a.get("action")) or "mute" in str(a.get("action")) else {},
    "orrin_volume": lambda a: {},          # the tool reports "was" itself
    "eq": lambda a: _eq_state() if str(a.get("action")) in ("on", "off") else {},   # bass reports "was" itself
    "lights": lambda a: _govee_state(),
    "set_audio_output": lambda a: _snap_audio("out"),
    "set_audio_input": lambda a: _snap_audio("in"),
    "spotify_player": _snap_spotify,
    "spotify_like": lambda a: {},
    "set_timer": lambda a: {},
    "widget_add": lambda a: {},
    "dj_start": lambda a: {},
}

MEDIA_OPPOSITE = {"next": "previous", "previous": "next", "play": "pause", "pause": "play", "play_pause": "play_pause",
                  "mute": "unmute", "unmute": "mute"}
SPOTIFY_OPPOSITE = {"next": "previous", "previous": "next", "play": "pause", "pause": "play"}


def _inverse(tool, a, st, r):
    """The call that puts back what tool(**a) changed, given the state before (st) and its result (r); None if
    this particular call can't be reverted (nothing changed, or the state before couldn't be read)."""
    if st is None or r.get("ambiguous") or r.get("dry_run"):
        return None
    act = str(a.get("action", "")).lower()
    if tool == "set_theme":
        return {"tool": "set_theme", "args": {"preset": st["preset"]}} if st.get("preset") else None
    if tool == "set_screen_role":
        back = {n: st["screens"][n] for n in r.get("screens") or [] if n in st["screens"]}
        return {"tool": "_u_roles", "args": {"picks": back}} if back else None
    if tool == "widget_move":
        return {"tool": "_u_widget", "args": st}
    if tool == "switch_workspace":
        return {"tool": "switch_workspace", "args": {"n": st["ws"]}} if st.get("ws") and st["ws"] > 0 else None
    if tool == "move_window_to_workspace":
        return {"tool": "_u_window", "args": st} if st.get("workspace") and st["workspace"] > 0 else None
    if tool == "media":
        if act in MEDIA_OPPOSITE and "vol" not in st:
            return {"tool": "media", "args": {"action": MEDIA_OPPOSITE[act]}}
        if st.get("vol"):
            vol, muted = st["vol"]
            return {"tool": "_u_volume", "args": {"volume": vol, "muted": muted}}
        return None
    if tool == "orrin_volume":
        return {"tool": "orrin_volume", "args": {"action": "set", "percent": r["was"]}} if r.get("was") is not None else None
    if tool == "eq":
        if act == "bass":
            return {"tool": "eq", "args": {"action": "bass", "value": str(r["was"])}} if r.get("was") is not None else None
        if act == "toggle":
            return {"tool": "eq", "args": {"action": "toggle"}}
        if st.get("enabled") is None:
            return None
        return {"tool": "eq", "args": {"action": "on" if st["enabled"] else "off"}}
    if tool == "lights":
        return {"tool": "_u_lights", "args": st}
    if tool in ("set_audio_output", "set_audio_input"):
        return {"tool": "_u_audio", "args": {"direction": "out" if tool == "set_audio_output" else "in",
                                             "name": st["name"]}} if st.get("name") else None
    if tool == "spotify_player":
        if act in SPOTIFY_OPPOSITE:
            return {"tool": "spotify_player", "args": {"action": SPOTIFY_OPPOSITE[act]}}
        if act == "volume" and st.get("volume") is not None:
            return {"tool": "spotify_player", "args": {"action": "volume", "value": st["volume"]}}
        if act.startswith("shuffle") and st.get("shuffle") is not None:
            return {"tool": "spotify_player", "args": {"action": "shuffle_on" if st["shuffle"] else "shuffle_off"}}
        if act.startswith("repeat") and st.get("repeat"):
            return {"tool": "spotify_player", "args": {"action": f"repeat_{st['repeat']}"}}
        return None
    if tool == "spotify_like":
        return {"tool": "spotify_like", "args": {"remove": not bool(r.get("removed"))}}
    if tool in ("set_timer", "widget_add"):
        if r.get("id") and str(r["id"]).isdigit() and tool == "set_timer":
            return {"tool": "_u_reminder", "args": {"id": int(r["id"])}}
        return {"tool": "_u_widget_remove", "args": {"id": r["id"]}} if r.get("id") else None
    if tool == "dj_start":
        return {"tool": "dj_stop", "args": {}}
    return None


# ── the inverses that aren't tools of their own ──
def _u_roles(picks):
    for name, pick in picks.items():
        rc, out, err = _run(_qs("roles", "set", name, pick), timeout=4)
        if rc != 0:
            return {"ok": False, "error": err or out or "the HUD isn't answering"}
    return {"ok": True}


def _u_widget(id, screen="", shown_on="", position="", x=None, y=None, pinned=None, scale=None):
    where = shown_on or screen or "-"                  # the connector it was drawn on, else its screen role
    if x is not None and y is not None:
        r = _ipc_widgets("move", id, where, x, y)
    else:                                              # it sat in a named slot ("top-left")
        r = _ipc_widgets("move", id, where, position or "-", "-")
    if r.get("ok") and pinned is not None:
        _ipc_widgets("pin", id, "true" if pinned else "false")
    if r.get("ok") and scale:
        _ipc_widgets("resize", id, str(scale))
    return r


def _u_window(address, workspace):
    return _do(f"window back to workspace {workspace}",
               _hypr_dispatch(f"hl.dsp.window.move({{ workspace = {int(workspace)}, follow = false, window = {_lua('address:' + address)} }})"))


def _u_volume(volume, muted):
    r = _do(f"volume {volume:.2f}", ["wpctl", "set-volume", "-l", "1.5", SINK, f"{float(volume):.2f}"])
    if r.get("ok"):
        _do("mute", ["wpctl", "set-mute", SINK, "1" if muted else "0"])
    return r


def _u_lights(mode, level=None):
    r = _do(f"lights mode {mode}", ["alchemos-govee", "mode", str(mode)])
    if r.get("ok") and level is not None:
        _do(f"lights level {level}", ["alchemos-govee", "level", f"{float(level):.2f}"])
    return r


def _u_audio(direction, name):
    import audio_devices as AD
    return AD.switch(direction, name)


def _u_reminder(id):
    db.cancel_reminder(int(id))
    return {"ok": True}


def _u_widget_remove(id):
    return _ipc_widgets("remove", id)


def _u_calendar():
    import google_api
    try:
        ok, msg = google_api.CalendarWriter("undo").undo()
    except Exception as e:                     # GoogleError carries a spoken line
        return {"ok": False, "error": str(e), "say": getattr(e, "say", None)}
    return {"ok": ok, "result": msg, **({} if ok else {"error": msg})}


def _u_downloads():
    d = _sort_cli("undo")
    return {**d, "ok": bool(d.get("ok"))}


INVERSE_FNS = {"_u_roles": _u_roles, "_u_widget": _u_widget, "_u_window": _u_window, "_u_volume": _u_volume,
               "_u_lights": _u_lights, "_u_audio": _u_audio, "_u_reminder": _u_reminder,
               "_u_widget_remove": _u_widget_remove, "_u_calendar": _u_calendar, "_u_downloads": _u_downloads}

UNDONE = "Undone, sir."
CANT_UNDO = "I can't undo that, sir."
CANT_UNSEND = "That's already sent, sir. I can't take it back."
NOTHING_TO_UNDO = "There's nothing to undo, sir."
UNDO_TOO_OLD = "That was too long ago to undo, sir."


def record(tool, args, undo=None, why_not=""):
    """Record an action from outside these tools (orrin.py: a Claude call on another MCP server)."""
    if DRY_RUN or _depth():
        return None
    return H.push(tool, args, tool_label(tool, args) if tool in TOOLS else tool.replace("_", " ").upper(), undo, why_not)


def _recorded(tool, fn):
    def wrapper(*a, **kw):
        if DRY_RUN or _depth() or tool in READ_ONLY:
            _rec.depth = _depth() + 1
            try:
                return fn(*a, **kw)
            finally:
                _rec.depth -= 1
        args = dict(kw)
        if a:                                   # positional (the MCP server calls A.set_theme(preset))
            import inspect
            try:
                args = dict(inspect.signature(getattr(fn, "__wrapped__", fn)).bind_partial(*a, **kw).arguments)
            except TypeError:
                pass
        st = {}
        snap = SNAPSHOT.get(tool)
        if snap:
            try:
                st = snap(args)
            except Exception:
                st = None
        _rec.depth = 1
        try:
            r = fn(*a, **kw)
        finally:
            _rec.depth = 0
        if isinstance(r, dict) and r.get("ok") and not r.get("dry_run") and not r.get("ambiguous") \
                and not (tool == "eq" and str(args.get("action")) == "status"):
            undo = None
            if snap:
                try:
                    undo = _inverse(tool, args, st, r)
                except Exception:
                    undo = None
            if tool == "downloads":
                da = str(args.get("action", "")).lower()
                if da not in ("tidy", "undo", "pause", "resume") or (da == "tidy" and not r.get("moved")):
                    return r                    # find / status: reads; a tidy that moved nothing changed nothing
                undo = ({"tool": "_u_downloads", "args": {}} if da == "tidy" else
                        {"tool": "downloads", "args": {"action": "resume" if da == "pause" else "pause"}} if da != "undo" else None)
            try:
                H.push(tool, args, tool_label(tool, args), undo, "" if undo else WHY_NOT.get(tool, "nothing to revert"))
            except OSError:
                pass
        return r
    wrapper.__name__, wrapper.__doc__ = fn.__name__, fn.__doc__
    wrapper.__wrapped__ = getattr(fn, "__wrapped__", fn)
    wrapper.__recorded__ = True
    return wrapper


def irreversible(tool, args):
    """A step that changes something undo can't put back and that has no spoken confirmation of its own (the
    confidence check asks "Did you mean …?" before it when the words were unclear)."""
    return tool in WHY_NOT and not confirmation_prompt(tool, args or {})


def undo_target():
    """The action "undo that" would revert now: (entry, why) with why "" (undoable), "none", "old", or the entry's
    why_not."""
    e = H.last()
    if e is None:
        return None, "none"
    if time.time() - e["ts"] > H.MAX_AGE_S:
        return e, "old"
    if not e.get("undo"):
        return e, e.get("why_not") or "irreversible"
    return e, ""


def undo_last():
    """Undo Orrin's last action this session: a theme, screen role, widget move, workspace, volume (music, Orrin's
    voice, Spotify), EQ / bass, lights, audio device, skip / pause, a like, a timer, DJ mode, a downloads sort or a
    calendar change. If that action can't be undone (a sent message, an opened app…), says so and does nothing."""
    e, why = undo_target()
    if why == "none":
        return {"ok": True, "undone": False, "say": NOTHING_TO_UNDO}
    if why == "old":
        return {"ok": True, "undone": False, "say": UNDO_TOO_OLD, "action": e["label"]}
    if why:
        return {"ok": True, "undone": False, "action": e["label"], "why_not": why,
                "say": CANT_UNSEND if why == "sent" else CANT_UNDO}
    u = e["undo"]
    if DRY_RUN:
        return {"ok": True, "dry_run": True, "would": f"undo {e['label']}: {u['tool']}({u['args']})"}
    fn = INVERSE_FNS.get(u["tool"]) or TOOLS.get(u["tool"])
    _rec.depth = _depth() + 1                   # the inverse's own call isn't an action to undo later
    try:
        r = fn(**u["args"]) if fn else {"ok": False, "error": f"no inverse {u['tool']}"}
    except Exception as ex:
        r = {"ok": False, "error": f"{type(ex).__name__}: {ex}"[:300]}
    finally:
        _rec.depth -= 1
    if not r.get("ok"):
        return {"ok": False, "error": r.get("error", "the undo failed"), "action": e["label"],
                "say": r.get("say") or "I couldn't put that back, sir."}
    H.mark_done(e["id"])
    return {"ok": True, "undone": True, "action": e["label"], "say": UNDONE}


def undo_confirmation():
    """undo_last's own question: reverting a downloads sort or a calendar change is a write, so it asks first."""
    e, why = undo_target()
    if why or not e:
        return None
    t = e["undo"]["tool"]
    if t == "_u_downloads":
        return "Undo the last downloads sort, sir?"
    if t == "_u_calendar":
        return "Undo that calendar change, sir?"
    return None


TOOLS["undo_last"] = undo_last
for _name, _fn in list(TOOLS.items()):
    if not getattr(_fn, "__recorded__", False):
        TOOLS[_name] = _recorded(_name, _fn)
        globals()[_name] = TOOLS[_name]
