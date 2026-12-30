# The assistant: ORRIN ☉ · SELENE ☽

[← Back to the README](../README.md) · setup: [Install → Orrin](INSTALL.md#4-orrin) · wiring: [Orrin ↔ everything](HOW-IT-WORKS.md#orrin--everything)

Its two voices are the two great metals of the work. **ORRIN** ☉, the sun and gold: a dry, well-read butler
who answers by default. **SELENE** ☽, the moon and silver: calm, brief and a little cryptic. They are
one assistant (the same brain, tools and memory) with two names, voices and manners.

ORRIN ☉ answers by default and SELENE ☽ is the second persona: one assistant, two names, voices and
manners ("switch to Selene"). **"Hey Orrin"** / **"hey Selene"** (custom openWakeWord models, `tools/wakeword/`;
openWakeWord's built-in "hey Jarvis" stays loaded as a fallback for both) → faster-whisper `base.en` → a regex **fast path** for everyday
commands (media, lights, workspaces, VPN, themes, timers, weather: 5–40 ms, no AI) → a local
**router** that matches by meaning (embeddings, `core/router_local.py`; it learns from corrections,
`core/router_learn.py`) → the optional **local model** (Qwen3.5-9B through llama.cpp on the iGPU,
`core/local_llm.py`; in shadow by default, `orrin brain report`) → only then **Claude** through the
Agent SDK: Haiku by default, Sonnet for longer or "explain / plan" requests.
Replies are spoken sentence by sentence as they stream. About 0.6–1 s from the end of your sentence
to his voice on the fast path, 2–3 s through Claude.

- **Rules enforced by Orrin, not the model:** at most 8 tool calls per request, a 30 s timeout,
  the browser only when you ask for it, and a spoken yes before power actions, closing windows,
  deleting anything, the VPN kill switch, or sending a message. Tool output is data, never
  instructions. No network listeners. Runs with `NoNewPrivileges` (no sudo / setuid helpers).
- **Its own service:** `orrin.service` (systemd user unit), so restarting or hot-reloading
  Quickshell never stops it: a DJ set, a timer or a conversation carries on. The HUD
  (`quickshell/OrrinState.qml`) only starts and stops it, through `orrinctl start docked|laptop`
  / `stop`, keeping the rules: docked it follows the Orrin toggle (`orrinDocked`, and battery saver
  if `saverStopOrrin`); undocked it's off until switched on for now, any dock / undock resets that;
  laptop mode stops under 20 % on battery; combat mode only pauses the wake word. A restarted HUD
  adopts whatever is running (a laptop-mode Orrin stays on) and picks its state back up: the next
  heartbeat (`qs ipc call orrin online` → `resync`) makes Orrin send `restore` (listening / thinking
  / confirm, combat pause), the app socket resends threads and the task in hand, and the widgets reread
  `status.json` (background tasks) and `dj.json` (DJ set). systemd restarts it after a crash
  (`Restart=on-failure`). It stops when you switch it off, at log-out (the power menu stops it, it's
  `PartOf=graphical-session.target`, and it exits by itself once its Hyprland instance is gone), and
  the stop takes its whole cgroup (claude CLI, MCP servers, `pw-record`). One voice loop at a time
  (a lock in `$XDG_RUNTIME_DIR/orrin/voice.lock`): a hand-run `orrin` says it's already running.
  `orrinctl status|log|restart`, `journalctl --user -u orrin`, `alchemos-rescue status`.
- **Hearing:** `orrinMic` picks the PipeWire source (AUTO follows headsets; a plug / unplug or a
  Settings change restarts capture in place, without losing the pre-wake buffer); pre-roll keeps "hey Orrin dim the lights"
  in one breath intact; Silero VAD ends the command; music ducks while listening. Barge in with
  "Hey Orrin"; follow-ups need no wake word for 8 s (2 s more after a play / skip). While music plays, a
  follow-up is taken only if it's shaped like a command (a fast-path action, the router acting or asking, an
  undo or a correction); anything else, lyrics included, is dropped without a word (Settings → ORRIN →
  Follow-up over music; off = no follow-up window while music plays). Words base.en keeps mishearing are fixed after
  the fact, only where the misheard word can't be meant (`core/hearing.py`: "Theme item" → "Theme
  Iron", "Dean Argent" → "theme Argent", "suspense system" → "suspend system"). A store for
  mishearings learned from corrections, `~/.local/share/orrin/heard_pairs.json` (never committed), gets a
  pair each time "no, X" swaps one short sound-alike word ("Lights to mosaic." → "No, music."), and applies it
  after two such corrections, only between the same neighbouring words: `orrin hearing list` (or `review`),
  `orrin hearing forget <id>`, `orrin hearing reset`.
- **Undo:** "undo that", "put it back", "never mind, change it back" undo the last action of this session
  (the last 10, for 10 minutes, in `$XDG_RUNTIME_DIR/orrin/history.json`; Orrin and its MCP server both
  write it): a theme, screen role, widget move, workspace, volume (music, his voice, Spotify), EQ / bass,
  lights, audio device, skip / pause / shuffle, a like, a timer, DJ mode, a downloads sort or a calendar
  change (those two ask first, and go through the sorter's and the calendar's own undo; "undo the downloads
  sort" by name is still the sorter's). A sent message, an opened app, a screenshot and the like can't be
  undone, and he says so instead of trying.
- **Corrections:** within a minute of an action, "no, X" / "I said X" / "not A, B" / "wrong, X" undoes it,
  runs X (or the same request with the misheard word swapped: "theme Iren" + "no, Iron") and answers once
  ("My mistake. Iron, sir."). A plain "no" undoes it and asks what you meant. After a question, "no" is just
  an answer. A wrong local action counts against the router's reading of those words.
- **Confidence check:** "Did you mean …?" comes only before an action that can't be undone and has no
  question of its own (opening an app, a screenshot, clearing the snow…), when the router is in its
  "nearly sure" band or Whisper wasn't sure of the words (average logprob under −0.6). Anything undo can put
  back just runs; writes and sends keep their own spoken yes.
- **Speech:** text is normalised first (`core/speech.py`: times, dates, units), the first sentence
  plays while the rest render, and stock lines are cached.
- **Fixed lines vary:** every stock line (confirmations, "didn't catch that", errors, DJ lines) has
  2-5 variants per persona in `core/lines.py`, never the same one twice running; names, numbers and
  times are the same in every variant. ORRIN says "sir" in about one in three; SELENE uses no titles.
  The same confirmation again within 20 s ("volume up" three times) is a short chime instead of words.
  Now and then a line gets a short opener: after midnight, the same request a third time in a few
  minutes, or the first exchange after four quiet hours (at most one an hour). Both personas' prompts
  carry example exchanges, and no two replies in a row open with the same words. Every variant of the
  common lines (and the fast path's most frequent replies) is pre-rendered for both voices (the cache holds 800
  lines), and each persona's voice engine is started with one silent render when Orrin starts, so the first new
  reply after a start doesn't wait ~5 s for the Pocket worker.
- **Memory:** "remember that…", reminders and facts live in `~/.local/share/orrin/orrin.db`.
- **Project tracker (read-only):** a second Google Sheet of personal projects, read from the cache
  `~/.cache/alchemos/projects.json` only. `project_status` answers "what's next on Orrin?" / "how far along
  is AlchemOS?" locally (fast path by project name, router intent `projects.status`; no Claude). The cache is
  written by `alchemos-projects refresh` (`mcp/projects.py`) through a Sheets client that can only send GET
  requests for that one sheet (`google_api.read_guard`); the SE tracker keeps its own guard and is the only
  sheet Orrin can write. Set it up with `alchemos-projects set-sheet <ID or URL>` (the id goes in the keyring).
- **CLI:** `orrin --text "…" [--dry-run]`, `--misses`, `--log`, `--facts`, `--reminders`,
  `--say "…"`, `--trace` (wake score, VAD, transcript, route, latency), `--record [MIN]`.
  `tools/trace_latency.py --period FROM:TO …` turns the trace into per-stage medians and p90s (by route and by
  output); the trace writes a `# YYYY-MM-DD` line at each start and midnight so lines can be dated.

Try: *"set the theme to Iron and dim the lights"*, *"timer for 10 minutes on the second
monitor"*, *"connect the VPN"*, *"what's playing"*, *"move the clock to the top right"*,
*"play Discovery by Daft Punk"*, *"DJ for me"*, *"like this song"*.

## Voice presets and settings

Settings → ORRIN: Claude model (`auto` = Haiku, Sonnet when needed · or haiku / sonnet / opus),
voice (Kokoro `bm_*`, or a piper model; `orrin-voices` auditions them all), volume, speech rate,
pitch, voice effect, Bluetooth speaker, **INPUT DEVICE** (the wake-word mic: AUTO = a wired / USB
headset mic while one is plugged in, else the laptop mic; Bluetooth headset mics only if you allow
them, since they drop the headphones to call quality), follow-up window, follow-up over music, spoken replies, music
ducking, pause in combat mode, plus **TEST VOICE** and **MISSED COMMANDS**.

Voice effects are presets in `~/.config/orrin/effects.json`, an effect chain run through pedalboard:

| Preset | Sound |
| --- | --- |
| `CLEAN` | Dry voice |
| `HOLOGRAM` | Warm, slight chorus and small-room reverb |
| `SUIT` | Band-limited helmet comms, a little drive |
| `AUTO` | SUIT on headphones, HOLOGRAM on speakers |

Add your own by copying a block in `effects.json` (keys: `highpass_hz`, `lowpass_hz`, `warmth_db`,
`presence_db`, `air_db`, `drive_db`, `compress`, `chorus_*`, `reverb_*`, `gain_db`, `speed`,
`pitch`); `_help` in the file explains each.

## Audio devices

"Switch audio to my headphones", "back to the speakers", "use my headset mic", "audio on the TV":
fast-path commands (`mcp/audio_devices.py`, also `orrin audio list|output|input`) that move whatever
is playing with the output and ask "which one?" instead of guessing. "Speaker" means the Google Home
(connected on demand), "laptop" the built-in speakers / mic. A pick in Settings → AUDIO goes through
the same code. Your explicit choice wins over the Bluetooth-speaker rule below until a device is
plugged in or unplugged, or something else changes the default output (the HDMI auto-switch), and
Orrin confirms on the new output.

## Headphone EQ

"Turn the EQ off", "put the EQ back on", "is the EQ on?" (also "equalizer", "headphone EQ"): fast-path
commands for the tool `eq` (`status`, `on`, `off`, `toggle`), no Claude needed. They switch the AutoEq
correction for the WH-1000XM4 (Settings → AUDIO → Headphone EQ, see the customizing guide); the HUD toggle
follows. With the EQ in the path the headphones are still the output, so Orrin's headphone voice effects
and DJ lines (which play where Spotify is) work as before.

Bass (the shelf on top of the EQ, 0 to +10 dB): "more bass" / "less bass" (±2 dB, also "turn the bass up",
"too much bass"), "bass to 5" (also "bass to max", "bass off" = 0), "reset bass" (back to +6). Fast path again,
`eq` with `action: bass` and a `value` of dB, `+N` / `-N` or `reset`; the HUD's Bass stepper follows. A level
outside 0 to 10 ("bass to 20") goes to Claude. If the EQ is off, Orrin says the bass applies once it's back on.

## SD card photos

"Send my starred photos to my phone" (asks first, with the count, then you accept on the phone), "open the SD
card", "eject the SD card": the tool `sd_photos` (router intents `sd.send`, `sd.open`, `sd.eject`), which runs
`qs ipc call sd …`. It sends the starred ones that weren't sent before; with nothing to send, or a backup still
reading the card, he says so. The picker itself: `CUSTOMIZE.md` → SD card to iPhone.

## Seasons

"Clear the snow", "melt the snowmen", "get rid of the snowballs": fast-path commands (and the router intent
`season.clear`) for the tool `clear_snow`, which runs `qs ipc call season clear`: every snowball and snowman
on every screen melts away, the same as Settings → SEASONS → CLEAR SNOW. The snowbank and the snow on windows
stay. Questions about the weather ("is it going to snow?") still go to the weather.

## Bluetooth speaker

Set **Speaker without headphones** in Settings → ORRIN (stored as a MAC in `orrinSpeaker`). When
the output isn't headphones, Orrin connects the speaker as soon as it hears the wake word; if it
isn't up within 1.5 s, that reply plays on the laptop instead. Headphones, headsets and USB audio
always keep Orrin on them.

## Spotify and DJ mode

Your own Spotify developer app (Development Mode: the app owner needs Premium) with PKCE sign-in, no
client secret: `orrin spotify connect` (or Settings → ORRIN → SPOTIFY → CONNECT) walks you through
creating it. The redirect is `http://127.0.0.1:8898/callback`, open only while you sign in, because
Spotify refuses `localhost`. Tokens go to the system keyring (`orrin:spotify`), refreshed on demand
under a lock (the voice loop, the MCP server and the CLI share them). `orrin spotify status|devices|now|disconnect`.

- **Control** (`mcp/spotify_api.py`, alchemos tools `spotify_*`): play a track / album / artist / your
  playlist / Liked Songs by name, queue, like, shuffle, repeat, seek, Spotify's own volume, and move
  playback to a Connect device ("play Spotify on the Google Home"). "Next song", "pause" and the like stay
  on MPRIS. Without Premium, play / pause / skip fall back to MPRIS and Orrin says the rest needs Premium.
  "Play it on the speaker" still means the Bluetooth audio route (above), not Spotify Connect.
- **DJ mode** (`core/dj.py`, in the voice process): *"DJ for me"*, *"play something for studying"*,
  *"put on some gym music"*. One Haiku call per set builds 20–30 tracks from your top tracks, recently
  played and liked songs (plus a few Spotify searches), ordered for genre, energy and era. Recommendations
  and audio-features aren't open to Development Mode apps, so Orrin doesn't use them. Tracks are queued
  three ahead, nothing repeats within 48 h, and the set refills itself when it runs low. *"More / less like
  this"* reshapes the rest with one more call; *"keep this vibe"* holds it; *"save this vibe as late night"*
  makes a preset. Presets are in `orrin/dj_moods.json`, your saved ones in `~/.local/share/orrin/dj/`. Put
  something else on and DJ mode bows out.
- **DJ chatter** (Settings → ORRIN → SPOTIFY, `orrinDjChatter`): off · **rare** (default, a line every
  4–5 tracks) · normal (every 2–3). Lines are under ten seconds, said as a track starts on the output
  Spotify plays on, with the music faded to 30 % and back. On a Connect device, Orrin lowers that device's
  Spotify volume instead. Silent in combat mode and while Discord (or any call app) has the mic open.
- **Crossfade:** Spotify's API can't set it. Use Spotify → Settings → Playback → Crossfade songs
  (6–8 s suits DJ mode).
- **HUD:** MediaPanel shows DJ MODE, the set name and the next three; add the **dj deck** widget for
  the same on any screen.
