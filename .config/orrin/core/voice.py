"""
Orrin's voice. A TTS engine (core/tts/: Kokoro, local ONNX on CPU, by default; piper as the fallback;
more drop in as one file each), then the effect chain (effects.py), streamed into pw-play.

Every line goes through speech.normalize first (times, dates, numbers, units,
symbols → words), then plays as an Utterance: sentences can be added while it's
already talking (Claude's reply streams in sentence by sentence), each is
rendered in the background and written to one pw-play stream. The stream is
opened as soon as Orrin knows what you said, so Bluetooth is awake and the
first syllable isn't clipped. A long first sentence is split at its first comma
so the first sound comes sooner.

Pacing: a live reply (Claude's, streamed: utterance(live=True)) is rendered sentence by sentence; a fixed line
(everything else: stock replies, timers, errors, prompts, DJ lines) of up to WHOLE_MAX_WORDS words is rendered
whole, in one go (better phrasing), and cached on disk. Every render has its leading and trailing silence trimmed
to TRIM_LEAD_S / TRIM_TAIL_S before the effects (which add their own TAIL_S pause). The stock lines are
pre-rendered for both personas in the background, and again after a voice or effect change.

Voice names pick the engine (core/tts/__init__.py): Kokoro voices as-is (bm_george, bm_fable…); piper
voices by model file, with a speaker for multi-speaker models (en_GB-semaine-medium:obadiah); any other
engine's as "<engine>/<voice>".

Output: the default sink, except when it isn't headphones and a Bluetooth speaker
is set (Settings → ORRIN → Speaker): then Orrin connects to it when it hears
"Hey Jarvis" and plays only its own voice there. If it isn't connected within
1.5 s of a reply being ready, that reply plays on the laptop speakers instead.
Other audio (Spotify, browsers) is turned down while Orrin listens and talks.

Setup (venv): uv pip install --python ~/.config/orrin/.venv/bin/python kokoro-onnx pedalboard
Models: kokoro-v1.0.int8.onnx + voices-v1.0.bin from github.com/thewh1teagle/kokoro-onnx
releases (model-files-v1.0) → ~/.local/share/orrin/kokoro/
"""
import hashlib
import json
import queue
import re
import subprocess
import threading
import time

import numpy as np

from . import effects, lines, persona, speech, trace, tts
from . import config as C
from .config import DATA_DIR
from .tts.kokoro import KOKORO_DIR, KOKORO_MODEL, KOKORO_VOICES  # noqa: F401  (tools/wakeword uses these)
from .tts.piper import FALLBACK as FALLBACK_PIPER
CACHE_DIR = DATA_DIR / "tts-cache"
CACHE_MAX_WORDS = 6        # live sentences this short get cached on disk
WHOLE_MAX_WORDS = 20       # fixed lines up to this long are rendered (and cached) whole
TRIM_LEAD_S = 0.06         # silence kept before the first sound of a render...
TRIM_TAIL_S = 0.12         # ...and after the last (engines pad differently; this evens the pacing out)
PACING = "trim1"           # part of the cache key: bump when trimming/whole-line rendering changes
CACHE_MAX_FILES = 800      # every variant of the stock lines for both personas (core/lines.py) + recent lines
COMMON = ["Right away, sir.", "Done, sir.", "Very well, sir.", "Very good, sir.", "Online.",
          "You're welcome, sir.", "Goodnight, sir.", "Your timer is done, sir.", "Nothing's playing, sir.",
          "Sorry sir, I didn't catch that.", "I'm having trouble reaching the network, sir.",
          # the fast path's most frequent replies (Stage 0 count): rendered fresh each time they cost ~0.5 s of silence
          "Next track.", "Paused.", "Resuming.", "Dimmed.", "Louder.", "Moved."]

WARM_PERSONAS = ("orrin", "selene")    # Orrin and Selene: both are a wake word away
PRESTART_TEXT = "Ready."               # rendered once per voice at warm-up (never played) so the engine is loaded
RATE = 24000               # the output stream's rate (Kokoro's); piper audio is resampled to it
DUCK_SPEAK = 0.3           # other audio while Orrin talks (fraction of its volume)
DUCK_LISTEN = 0.2          # ...and while it listens, so a song isn't taken for a command
DUCK_DJ = 0.3              # the music under a DJ line (core/dj.py)
DJ_RAMP_S = 0.3            # DJ lines fade the music down and back up instead of stepping
SPEAKER_WAIT_S = 1.5       # Bluetooth speaker not ready by then → laptop speakers for this reply
COMMA_GAP_S = 0.06         # pause where a long first sentence was split at its comma
ORRIN_STREAMS = ("Orrin", "Orrin chime")
# WirePlumber remembers a stream's volume per app and applies it to the next one. Ducking once caught a
# pw-play stream (the timer alarm) and saved ~0 % for "pw-play", which silenced every Orrin line after.
# So Orrin's streams opt out of that memory, and the ducker leaves pw-play streams alone.
NO_RESTORE = "state.restore-props = false"


def clean(text):
    return speech.normalize(text)


def trim(audio, sr, lead=TRIM_LEAD_S, tail=TRIM_TAIL_S):
    """Cut leading/trailing silence down to `lead` / `tail` seconds (an envelope 3 % of the peak counts as sound)."""
    if len(audio) < sr // 10:
        return audio
    env = np.convolve(np.abs(audio), np.ones(240) / 240, "same")
    idx = np.flatnonzero(env > max(env.max() * 0.03, 1e-4))
    if not len(idx):
        return audio
    return audio[max(0, idx[0] - int(lead * sr)): min(len(audio), idx[-1] + int(tail * sr))]


def first_split(parts):
    """Split a long first sentence at its first comma: ['A, b c d.'] → ['A,', 'b c d.']."""
    if not parts or len(parts[0].split()) < 9:
        return parts, False
    m = re.search(r",\s", parts[0])
    if not m or len(parts[0][:m.start()].split()) < 3 or len(parts[0][m.end():].split()) < 3:
        return parts, False
    return [parts[0][:m.start() + 1], parts[0][m.end():]] + parts[1:], True


def is_kokoro(name):
    return tts.resolve(name)[0] is not None and tts.resolve(name)[0].id == "kokoro"


def kokoro_voices():
    return tts.all_voices().get("kokoro", [])


def piper_voices():
    """Piper voices on disk, multi-speaker models expanded (en_GB-semaine-medium:obadiah)."""
    return tts.all_voices().get("piper", [])


def other_voices():
    """Voices of any engine besides Kokoro and piper ("<engine>/<voice>"), for Settings."""
    return [v for eid, vs in tts.all_voices().items() if eid not in ("kokoro", "piper") for v in vs]


def chime_audio(kind, who="orrin"):
    """Soft chimes from the HUD's own notes (unlock.wav is E5 / B5 / E6). listen: rising, error: falling.
    SELENE's listen chime is a fifth higher and quicker (core/persona.CHIME_NOTES), so you hear who woke."""
    # ack: the same confirmation again within a few seconds (core/lines.repeat): the persona's top note alone, short
    notes = {"listen": persona.CHIME_NOTES.get(who, persona.CHIME_NOTES["orrin"]),
             "ack": persona.CHIME_NOTES.get(who, persona.CHIME_NOTES["orrin"])[1:2],
             "error": [(493.9, 0.0), (329.6, 0.11)]}[kind]
    if kind == "ack":
        notes = [(f, 0.0) for f, _ in notes]
    dur = {"listen": 0.34, "ack": 0.22}.get(kind, 0.42)
    t = np.arange(int(RATE * dur)) / RATE
    out = np.zeros_like(t)
    for f, start in notes:
        tt = np.clip(t - start, 0, None)
        env = (t >= start) * (1 - np.exp(-tt / 0.006)) * np.exp(-tt / (0.09 if kind == "listen" else 0.12))
        out += env * (np.sin(2 * np.pi * f * tt) + 0.25 * np.sin(4 * np.pi * f * tt))
    if kind == "listen":    # faint E6 shimmer
        at = notes[1][1]
        out += 0.12 * np.exp(-np.clip(t - at, 0, None) / 0.15) * (t >= at) * np.sin(2 * np.pi * persona.CHIME_SHIMMER.get(who, 1318.5) * t)
    out = 0.22 * out / np.abs(out).max()
    return np.concatenate([np.zeros(int(RATE * 0.12)), out]).astype(np.float32)   # lead-in: a waking BT sink drops the start


class Ducker:
    """Turns other apps' audio streams down (pactl, so any app: Spotify, browsers) and back up.
    What it turned down is also written to a file, so if Orrin is stopped mid-reply (a HUD
    reload restarts it) the next start puts the music back (restore_leftover)."""

    FILE = trace.STATE_DIR / "ducked.json"

    def __init__(self):
        self.saved = {}
        self._lock = threading.Lock()

    def _write(self):
        try:
            if self.saved:
                self.FILE.parent.mkdir(parents=True, exist_ok=True)
                self.FILE.write_text(json.dumps({str(k): v for k, v in self.saved.items()}))
            else:
                self.FILE.unlink(missing_ok=True)
        except OSError:
            pass

    def restore_leftover(self):
        """At startup: volumes a previous run turned down and never restored."""
        try:
            left = json.loads(self.FILE.read_text())
        except (OSError, ValueError):
            return
        with self._lock:
            self.saved = {int(k): v for k, v in left.items()}
        self.restore()

    @property
    def held(self):
        return bool(self.saved)

    def duck(self, level, ramp_s=0.0):
        """False if already ducked (someone else will restore). ramp_s > 0 fades down in steps."""
        with self._lock:
            if self.saved:
                return False
            try:
                inputs = json.loads(subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"], capture_output=True,
                                                   text=True, timeout=2).stdout or "[]")
            except (OSError, ValueError, subprocess.TimeoutExpired):
                return False
            for si in inputs:
                props = si.get("properties", {})
                if si.get("corked") or props.get("media.name") in ORRIN_STREAMS or props.get("application.name") == "pw-play":
                    continue
                if props.get("node.link-group"):     # a filter's own output (the headphone EQ): Orrin's voice
                    continue                         # goes through it too; the apps feeding it are ducked themselves
                vols = [v["value"] for v in si.get("volume", {}).values()]
                if not vols:
                    continue
                self.saved[si["index"]] = vols
            self._write()
            self._fade(1.0, level, ramp_s)
            return True

    def _fade(self, start, end, ramp_s):
        steps = max(1, int(ramp_s / 0.06)) if ramp_s > 0 else 1
        for i in range(1, steps + 1):
            f = start + (end - start) * i / steps
            for idx, vols in self.saved.items():
                subprocess.run(["pactl", "set-sink-input-volume", str(idx)] + [str(int(v * f)) for v in vols],
                               capture_output=True, timeout=2)
            if i < steps:
                time.sleep(ramp_s / steps)

    def restore(self, ramp_s=0.0, level=None):
        """Back to the saved volumes; ramp_s > 0 fades up from `level` (what duck() used)."""
        with self._lock:
            if ramp_s > 0 and level is not None and self.saved:
                self._fade(level, 1.0, ramp_s)
            else:
                for idx, vols in self.saved.items():
                    subprocess.run(["pactl", "set-sink-input-volume", str(idx)] + [str(v) for v in vols],
                                   capture_output=True, timeout=2)
            self.saved = {}
            self._write()


class Engines:
    """synth(name, text, speed) → (float32 audio, sample rate) from whichever engine speaks that voice
    (core/tts). A name no engine claims goes to piper (which falls back to its default model)."""

    def synth(self, name, text, speed):
        try:
            return tts.synth(name, text, speed)
        except LookupError:
            return tts.synth("piper/" + name, text, speed)


def bt_connected(mac):
    try:
        out = subprocess.run(["bluetoothctl", "info", mac], capture_output=True, text=True, timeout=3).stdout
    except (OSError, subprocess.TimeoutExpired):
        return False
    return "Connected: yes" in out


def sink_names():
    try:
        out = subprocess.run(["pactl", "list", "sinks", "short"], capture_output=True, text=True, timeout=2).stdout
    except (OSError, subprocess.TimeoutExpired):
        return []
    return [line.split("\t")[1] for line in out.splitlines() if "\t" in line]


def default_sink():
    try:
        return subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True, timeout=2).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


class Speaker:
    """The Bluetooth speaker Orrin uses when you're not on headphones."""

    def __init__(self, cfg, log):
        self.cfg = cfg
        self.log = log
        self._thread = None
        self._lock = threading.Lock()
        self._wanted = (0.0, False)

    @property
    def mac(self):
        try:
            return (self.cfg["orrinSpeaker"] or "").strip()
        except KeyError:
            return ""

    def wanted(self):
        """Speaker set, not on headphones, and he hasn't picked an output himself since the last
        device change (mcp/audio_devices.py explicit_output: then Orrin follows the default output).
        Checked at most every 3 s, and at once after a new choice (so the confirmation of a switch
        is spoken on the new output)."""
        try:
            import audio_devices as AD
        except ImportError:         # run without mcp/ on the path (orrin-voices): no explicit choices
            AD = None
        at, val = self._wanted
        chose = AD.choice_mtime() if AD else 0.0
        if time.monotonic() - at > 3 or chose != getattr(self, "_chose", None):
            self._chose = chose
            if chose:
                effects.forget_auto()
            val = (bool(self.mac) and not C.LAPTOP and not effects.on_headphones()     # laptop mode: the room speaker isn't there
                   and (AD is None or AD.explicit_output() is None))
            self._wanted = (time.monotonic(), val)
        return val

    def sink(self):
        name = "bluez_output." + self.mac.replace(":", "_")
        return next((s for s in sink_names() if s.startswith(name)), None)

    def _connect(self):
        with self._lock:
            mac = self.mac
            if not mac or bt_connected(mac):
                return
            before = default_sink()
            for _ in range(3):           # the first page after idle often times out; the next one works
                try:
                    subprocess.run(["bluetoothctl", "--timeout", "8", "connect", mac], capture_output=True, timeout=12)
                except (OSError, subprocess.TimeoutExpired):
                    pass
                if bt_connected(mac):
                    break
            for _ in range(20):          # the PipeWire sink shows up a moment after the link
                if self.sink():
                    break
                threading.Event().wait(0.2)
            now = default_sink()
            if before and now != before and now == self.sink():
                subprocess.run(["pactl", "set-default-sink", before], capture_output=True)   # only Orrin goes there
            self.log(f"ORRIN: speaker {'connected' if self.sink() else 'unreachable'}")
            trace.t("speaker", state="connected" if self.sink() else "unreachable")

    def prepare(self):
        """Start connecting in the background (on the wake word)."""
        if self.wanted() and not (self._thread and self._thread.is_alive()):
            self._thread = threading.Thread(target=self._connect, daemon=True)
            self._thread.start()

    def target(self, wait=SPEAKER_WAIT_S):
        """(sink for pw-play or None for the default output, fell_back). Waits up to `wait`
        for a connect in progress; if the speaker isn't there by then, this reply goes to the
        laptop speakers (the connect carries on for the next one)."""
        if not self.wanted():
            return None, False
        self.prepare()
        if self._thread and self._thread.is_alive():
            t0 = time.monotonic()
            self._thread.join(wait)
            trace.t("speaker.wait", ms=int((time.monotonic() - t0) * 1000), ready=bool(self.sink()))
        s = self.sink()
        if s:
            return s, False
        return laptop_sink(), True

    def now(self):
        """Sink for a sound that can't wait (the chime): the speaker if it's already up."""
        return (self.sink() if self.wanted() else None) or None


def laptop_sink():
    return next((s for s in sink_names() if "Speaker__sink" in s or ("alsa_output" in s and "speaker" in s.lower())), None)


class Utterance:
    """One spoken reply. add() sentences any time (even while it's talking), finish()
    when there's no more, wait() until it's done. Opens the output stream right away."""

    def __init__(self, voice, target=None, live=False):
        self.v = voice
        self.target = target          # a sink to play on instead of the usual pick (DJ lines: where the music is)
        self.live = live              # Claude's streamed reply: per sentence; otherwise short lines render whole
        self.texts = queue.Queue()
        self.audio = queue.Queue()
        self.stopped = threading.Event()
        self.done = threading.Event()
        self.started = False          # any audio written yet
        self.fell_back = False        # speaker unreachable → laptop speakers
        self.n_added = 0
        self.chars = 0                # spoken characters added so far (for the pop-up's progress)
        self.progress = voice.progress  # (start, end, total, ms) per sentence as it starts playing; None at the end
        # who speaks is fixed by the first sentence, not when the stream opens: the output opens as soon as
        # he stops talking, and "switch to Friday" is answered by SELENE in the same exchange
        self.who = None
        self.params = None
        self.proc = None
        threading.Thread(target=self._produce, daemon=True).start()
        threading.Thread(target=self._play, daemon=True).start()

    def add(self, text):
        if self.who is None:
            self.who = persona.current(self.v.cfg)
            self.params = self.v.params(self.who)
        if lines.repeat(text):        # "volume up" again within seconds: the chime says it's done
            self.v.chime("ack", self.who)
            return
        line = speech.normalize(persona.style(text, self.who))
        if not line:
            return
        if not self.live and len(line.split()) <= WHOLE_MAX_WORDS:      # a fixed line: one render, cached
            self.texts.put((line, None, True))
            self.chars += len(line) + 1
            self.n_added += 1
            return
        parts = speech.sentences(line)
        split = False
        if self.n_added == 0:
            parts, split = first_split(parts)
        for i, p in enumerate(parts):
            self.texts.put((p, COMMA_GAP_S if split and i == 0 else None, None))
            self.chars += len(p) + 1
        self.n_added += len(parts)

    def finish(self):
        self.texts.put(None)

    def stop(self):
        self.stopped.set()
        p = self.proc
        if p and p.poll() is None:
            p.kill()

    def wait(self, timeout=None):
        """True if it finished, False if stopped (or still going after timeout)."""
        self.done.wait(timeout)
        return self.done.is_set() and not self.stopped.is_set()

    def _produce(self):
        while not self.stopped.is_set():
            item = self.texts.get()
            if item is None:
                break
            text, gap, cache = item
            try:
                audio, sr = self.v.render(text, self.params, cache=cache)
                audio = resample(audio, sr, RATE)
                if gap is not None:      # comma split: shorter pause than a full stop
                    audio = audio[:max(0, len(audio) - int((effects.TAIL_S - gap) * RATE))]
                self.audio.put((audio, len(text) + 1))
            except Exception as e:
                self.v.log(f"ORRIN: speech failed: {e}")
                trace.t("error", where="tts", err=f"{type(e).__name__}: {e}")
        self.audio.put(None)

    def _play(self):
        ducked = False
        try:
            if self.target:
                target, self.fell_back = self.target, False
            else:
                target, self.fell_back = self.v.speaker.target()
            if self.fell_back:
                trace.t("speaker.fallback", sink=target or "default")
            if self.stopped.is_set():
                return
            self.proc = self.v.open_stream(target)
            first = True
            spoken = 0
            while not self.stopped.is_set():
                item = self.audio.get()
                if item is None:
                    break
                audio, n = item
                if self.progress:
                    try:
                        self.progress(spoken, spoken + n, max(self.chars, spoken + n), len(audio) * 1000 // RATE)
                    except Exception:
                        pass
                spoken += n
                if first:
                    first = False
                    self.started = True
                    # out: what the default output was (effects' 3 s cache, no lookup here): headphones / speaker
                    trace.t("tts.audio", sink=target or "default", since_speech_end=trace.since("speech_end"),
                            out=effects.last_kind())
                    if self.v.cfg["orrinDuck"]:
                        ducked = self.v.ducker.duck(DUCK_SPEAK)
                self.proc.stdin.write((audio * self.v.volume(target)).astype(np.float32).tobytes())
                self.proc.stdin.flush()
            self.proc.stdin.close()
            while self.proc.poll() is None and not self.stopped.wait(0.03):
                pass
        except (BrokenPipeError, OSError, ValueError):
            pass
        finally:
            if self.progress:
                try:
                    self.progress(None, None, None, None)
                except Exception:
                    pass
            if self.proc and self.proc.poll() is None:
                self.proc.kill()
            if self.proc:
                self.proc.wait()
            if ducked:
                self.v.ducker.restore()
            self.done.set()
            if self.v.prewarm:
                self.v.warm()    # re-render the stock phrases if the voice settings changed


def resample(audio, sr, to):
    if sr == to:
        return audio
    n = int(len(audio) * to / sr)
    return np.interp(np.linspace(0, len(audio) - 1, n), np.arange(len(audio)), audio).astype(np.float32)


class Voice:
    def __init__(self, cfg, log=lambda *a: None, prewarm=False):
        self.cfg = cfg
        self.prewarm = prewarm         # long-running Orrin only: one-shot runs exit mid-render otherwise
        self.log = log
        self.engines = Engines()
        self._lock = threading.Lock()
        self._warmed = None
        self._current = None           # the Utterance playing now
        self._chimes = {}
        self.ducker = Ducker()
        self.overrides = {}            # audition / preview: {"voice", "preset", "pitch", "speed"}
        self.speaker = Speaker(cfg, log)
        self.progress = None           # set by orrin.py: the pop-up follows the speech (core/hud.speak)

    # ── settings ──
    def _setting(self, key, cfg_key, default):
        if key in self.overrides:
            return self.overrides[key]
        try:
            return self.cfg[cfg_key]
        except KeyError:
            return default

    def params(self, who=None):
        """(voice, effect preset, speed, pitch) for who's talking (core/persona.py; default: the current
        persona). ORRIN: orrinVoice / orrinSpeed / orrinPitch / orrinEffect; SELENE: her own voice, speed
        and pitch, and seleneEffect when it's set (else orrinEffect). AUTO resolves through the skin's routing for
        whoever is talking (core/effects.py routing())."""
        try:
            name, speed, pitch = persona.voice_params(self.cfg, who)
        except KeyError:
            name, speed, pitch = "bm_george", 1.0, 0.0
        name = self.overrides.get("voice", name)
        fx_name = self._setting("preset", "orrinEffect", "AUTO")
        if "preset" not in self.overrides and (who or persona.current(self.cfg)) == "selene":
            try:
                fx_name = self.cfg["seleneEffect"] or fx_name
            except KeyError:
                pass
        fx = effects.preset(fx_name, who or persona.current(self.cfg), self.cfg)     # AUTO: this persona's routing
        speed = float(self.overrides.get("speed", speed) or 1.0) * float(fx.get("speed", 1.0))
        pitch = float(self.overrides.get("pitch", pitch) or 0.0) + float(fx.get("pitch", 0.0))
        return name, fx, speed, pitch

    # ── rendering ──
    def render(self, text, params=None, cache=None):
        """One sentence (or a whole fixed line) → (processed float32 audio, sample rate). The voice's engine failing
        falls back to piper. cache: True/False, or None = only if it's short (CACHE_MAX_WORDS)."""
        name, fx, speed, pitch = params or self.params()
        cached = len(text.split()) <= CACHE_MAX_WORDS if cache is None else cache
        if cached:
            key = hashlib.sha1(json.dumps([name, round(speed, 3), round(pitch, 2), fx, text, tts.cache_tag(name),
                                           effects.NORM_VERSION, PACING],
                                          sort_keys=True).encode()).hexdigest()[:20]
            hit = next(CACHE_DIR.glob(f"{key}-*.npy"), None)
            if hit:
                try:
                    out = np.load(hit), int(hit.stem.rsplit("-", 1)[1])
                    hit.touch()              # the cache is pruned oldest-first: a line still in use stays
                    return out
                except (OSError, ValueError):
                    pass
        try:
            audio, sr = self.engines.synth(name, text, speed)
        except Exception as e:
            self.log(f"ORRIN: {name} failed ({type(e).__name__}: {e}), using piper")
            audio, sr = self.engines.synth(FALLBACK_PIPER, text, speed)
            cached = False
        out = effects.apply(trim(np.asarray(audio, np.float32), sr), sr, fx, pitch)
        if cached:
            try:
                CACHE_DIR.mkdir(parents=True, exist_ok=True)
                np.save(CACHE_DIR / f"{key}-{sr}.npy", out)
                self._prune_cache()
            except OSError:
                pass
        return out, sr

    def _prune_cache(self):
        files = sorted(CACHE_DIR.glob("*.npy"), key=lambda f: f.stat().st_mtime)
        for f in files[:-CACHE_MAX_FILES]:
            f.unlink(missing_ok=True)

    def prestart(self, jobs):
        """Load each persona's voice into its engine now: one short render per voice that is never cached or played.
        The stock lines are usually all on disk already, so without this nothing reaches the engine until the first
        reply that isn't cached, and that reply waited for the Pocket worker to start (~5 s: torch + the model +
        the voice state). trace.log showed it as a 4-6 s gap before the first sound of the first new reply after
        every start (docs/latency-2026-12.md)."""
        for who, params in jobs:                   # a full render: the engine, the voice state and the effect chain
            t0 = time.monotonic()
            try:
                self.render(PRESTART_TEXT, params, cache=False)
            except Exception as e:                 # the first real reply falls back to piper as before
                self.log(f"ORRIN: voice {params[0]} didn't start: {type(e).__name__}: {e}")
                continue
            trace.t("tts.ready", who=who, voice=params[0], ms=int((time.monotonic() - t0) * 1000))

    def warm(self):
        """Start the voices' engines now and pre-render the stock phrases whole, for both personas (in the background,
        pausing while anything is being said so a live reply never queues behind it)."""
        jobs = [(who, self.params(who)) for who in WARM_PERSONAS]
        sig = json.dumps(jobs, sort_keys=True)
        if sig == self._warmed:
            return
        self._warmed = sig

        def run():
            self.prestart(jobs)
            for who, params in jobs:
                for t in [v for c in COMMON for v in lines.variants(c, who)]:
                    while self.speaking:
                        time.sleep(0.5)
                    if self._warmed != sig:          # settings changed again: a newer warm-up takes over
                        return
                    try:
                        self.render(clean(t), params, cache=True)
                    except Exception as e:
                        self.log(f"ORRIN: voice warm-up failed: {e}")
                        return
        threading.Thread(target=run, daemon=True).start()

    # ── playback ──
    def volume(self, target=None):
        """Settings → ORRIN → VOICE VOLUME (0-100 %) as a linear gain on the loudness-matched output
        (core/effects.py: 100 % = OUT_LUFS), the same on headphones, laptop speakers and the Bluetooth
        speaker. When `target` is the Bluetooth speaker and SPEAKER VOLUME isn't "same", that level
        is used instead. Read per sentence, so a change applies to the very next one."""
        pct = self._setting("volume", "orrinVoiceVolume", 60)
        try:
            spk = int(self._setting("speaker_volume", "orrinSpeakerVolume", -1))
            if spk >= 0 and target and target == self.speaker.sink():
                pct = spk
            return max(0.0, min(100.0, float(pct))) / 100.0
        except (TypeError, ValueError):
            return 0.6

    def open_stream(self, target=None):
        return subprocess.Popen(
            ["pw-play", "--raw", "--rate", str(RATE), "--channels", "1", "--format", "f32",
             "--media-role", "Assistant", "-P", f'{{ media.name = "Orrin" {NO_RESTORE} }}']
            + (["--target", target] if target else []) + ["-"],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def utterance(self, target=None, live=False):
        """Start a reply now (opens the output); add sentences to it as they come. target: a sink name
        to play on instead of the usual pick (DJ lines go where Spotify is playing). live: Claude's streamed
        reply (rendered per sentence); otherwise each add() of up to WHOLE_MAX_WORDS words renders whole."""
        u = Utterance(self, target, live)
        with self._lock:
            self._current = u
        return u

    def speak(self, text):
        """Speak text, blocking. Returns False if stop() cut it short."""
        u = self.utterance()
        u.add(text)
        u.finish()
        return u.wait()

    def chime(self, kind="listen", who=None):
        """Non-blocking: the soft "I'm listening" (or "done again", or error) tone, in the persona's notes."""
        target = self.speaker.now()
        key = (kind, (who or persona.current(self.cfg)) if kind in ("listen", "ack") else "")

        def play():
            try:
                p = subprocess.Popen(["pw-play", "--raw", "--rate", str(RATE), "--channels", "1", "--format", "f32",
                                      "--media-role", "Notification", "-P", f'{{ media.name = "Orrin chime" {NO_RESTORE} }}']
                                     + (["--target", target] if target else []) + ["-"],
                                     stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                p.communicate((self._chimes.setdefault(key, chime_audio(kind, key[1] or "orrin")) * self.volume(target)).astype(np.float32).tobytes(), timeout=5)
            except (OSError, subprocess.TimeoutExpired):
                pass
        threading.Thread(target=play, daemon=True).start()

    @property
    def speaking(self):
        u = self._current
        return bool(u and not u.done.is_set())

    def stop(self):
        u = self._current
        if u:
            u.stop()
