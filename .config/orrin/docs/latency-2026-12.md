# Orrin latency, December 2026

Why Orrin felt slower to reply and to start speaking, what the trace shows, and what changed.
Numbers come from `~/.local/state/orrin/trace.log` (1.4 MB, so nothing has rotated away since late October),
read with `tools/trace_latency.py --period 2026-11-20:2026-11-30 --period 2026-12-01:`, and from scripted runs
of the real voice pipeline (Pocket TTS, both personas' settings, output to /dev/null).

## The data, and its limits

- Trace lines carry only the time of day. Days were recovered by matching replies against the action log and
  wake-word clip names (`tools/trace_latency.py` does this; the trace now writes a date line, see below).
- **Before = Nov 20-30: 52 spoken turns. After = Dec 1 - Dec 6: 7 spoken turns** in three short sessions.
  The "after" medians are a handful of points: read them as examples, not a trend.
- Output device: the trace recorded the sink, but for the default output it didn't record whether that was the
  headphones or the laptop speakers. Every Claude turn since Dec 1 played on the room Bluetooth speaker or the
  laptop speakers; **no turn since Dec 1 played on the WH-1000XM4**, so there is no headphone "after" data at all.
  `tts.audio` now carries `out=headphones|speaker` so the next report can split it.

## Stage timings (ms, median / p90)

| stage | Nov 20-30 (n) | Dec 1-6 (n) | after the fix (scripted) |
|---|---|---|---|
| wake → end of speech (includes speaking) | 2007 / 4376 (52) | 2217 / 4166 (7) | unchanged |
| STT (Whisper base.en) | 334 / 444 (52) | 317 / 662 (7) | unchanged |
| transcript → routing decision | 16 / 40 (52) | 25 / 97 (7) | unchanged |
| fast path, request handled | 7 / 39 (7) | none | unchanged |
| Claude, first sentence | 2023 / 3775 (41) | 2849 / 3780 (6) | not ours (network + Claude) |
| Claude turn, request handled | 2188 / 4592 (41) | 3036 / 4188 (6) | unchanged |
| **fast reply → first sound** | 500 / 2404 (7) | none | **1-18** (frequent lines pre-rendered) |
| **Claude reply → first sound** | 971 / 4638 (41) | 2812 / 5332 (6) | warm 660-720; first after start 950-1040 |
| **first new reply after start → first sound** | 3.9-6.5 s (every start) | 4.6-5.5 s | **0.95-1.04 s** (was 3.85-4.70 s in the same script) |
| end of speech → first sound, Claude | 3902 / 9200 (40) | 5847 / 10680 (6) | expected ≈ Claude time + 0.7 s |
| end of speech → first sound, Claude, room speaker | 8828 / 9118 (2) | 4386 / 6327 (4) | |
| wake → first sound, all | 7684 / 12291 (28) | 9944 / 12814 (4) | |

Per-turn view (`tools/trace_latency.py --turns`): "reply → first sound" is 0.3-1.3 s on most turns and **4-10 s
on the first reply that needs a new render after Orrin starts**. It happened on Nov 15, 18, 19, 21, 22, 23, 24,
26, 28, 29, 30 and Dec 3, 5, 6. Since Dec 1, 3 of the 7 turns were such first replies (two came within a minute
of a start, one during a game), so the slow first reply dominates the few "after" points. Orrin starts every
time the laptop docks (and after `orrinctl restart`), so in real use the first thing said after docking is
the slow one.

## Causes, checked one by one

**1. Pocket TTS worker started on the first uncached render (main cause, fixed).**
`Voice.warm()` pre-renders the stock lines through the on-disk cache. They were all cached, so warm-up never
reached the engine and the Pocket worker (torch + model + voice state) started only when a real reply needed a
new render. Measured: worker start 5.2 s, a sentence after that 0.5 s. Confirmed live: 30 s after a restart
there was no worker process.
*Fix:* warm-up first does one full, uncached, unplayed render per persona voice (engine, voice state and the
effect chain: the effect boards were another ~0.6 s on the first render), then the cached stock lines.
`tts.ready` in the trace records it (about 3 s after start, in the background).
Scripted, the same first new reply after a start: **3.85-4.70 s → 0.95-1.04 s**. Test: `tests/test_pocket.py`.

**2. Frequent fast-path replies rendered fresh each time (fixed).**
Only 11 stock lines were pre-rendered. "Next track.", "Paused.", "Resuming.", "Dimmed.", "Louder.", "Moved."
(the most frequent fast replies in the Stage 0 count) took about 0.5 s to render each time. They are now
pre-rendered for both personas with all their variants: add → first sound 1-18 ms.

**3. Shadow local-LLM call: not in the critical path (no change needed).**
In shadow mode `should_wait()` is False, so the proposal is submitted to the tier's own worker and Claude is
asked at once; the comparison runs in a done-callback. The synchronous parts are `eligible()` (regexes) and
`ready()` (a localhost `/health` call, 0.6 ms). Only 3 shadow proposals ran since Dec 1. Contention: a Pocket
render during a live proposal on the iGPU took 1.23 s against 1.15 s alone (+5 %). `tests/test_local_llm.py`
already checks that a 3 s proposal doesn't delay Claude's reply. llama-server: warm 2-6 s after each start from
the saved prompt cache, never reloaded mid-session in the log; it stops in combat mode and restarts after.

**4. Headphone EQ / smart filter: no latency, but a ducking bug (fixed).**
Per-reply audio lookups cost 4-21 ms each (`output_kind` 10 ms, `explicit_output` 21 ms, both cached for 3 s).
But the ducker turned down every playing stream, and the EQ's own output stream ("Headphone EQ", a
`node.link-group` filter output) is one: with the EQ on, everything through it, Orrin's own voice included, was
turned down to 30 % while Orrin spoke (and 20 % while it listened). The ducker now skips filter outputs, the
same rule `audio_devices` uses for moving streams. Test: `tests/test_eq.py`.

**5. Room speaker wait (by design, unchanged).**
With a room speaker set and the default output not headphones, Orrin connects it on the wake word and waits up
to 1.5 s when the reply is ready (`speaker.wait ms=1500`), else falls back to the laptop. That wait overlaps
Claude's thinking, so it only adds to fast replies. Left as is: it's the documented trade-off.

**6. VAD and per-exchange work (no change needed).**
`SILENCE_END_S` is 0.56 s, unchanged since Nov 13; wake → end of speech is the same before and after. Whisper is
the same (about 0.33 s; 1.08 s once, during a game). The action log is already written off the critical path;
the thread record (1.5 ms), status file (0.7 ms) and log write (0.3 ms) are small.

**7. Claude itself.** First sentence 2.0 s → 2.8 s median on 6 turns. Haiku in both periods; this is the network
and the service, and the sample is too small to call it a change.

## Also changed

- `core/trace.py` writes `# YYYY-MM-DD` at each start and at midnight, so lines can be dated.
- `tts.audio` has `out=` (what the default output was), so headphones and speakers can be told apart.
- `tools/trace_latency.py`: this report from the trace, any periods, `--turns` for one line per turn.
  Test: `tests/test_trace_latency.py`.

## Not done

- Streaming audio within a sentence (Pocket yields chunks, but the effect chain levels and adds reverb to the
  whole sentence). A warm sentence is about 0.7 s to first sound; chunked effects would cut that but change how
  the chain works, so it was left alone.

## Checks to do by voice

1. Dock (or `orrinctl restart`), wait 10 s, then ask Orrin something Claude answers in one new sentence. The first
   sound should come about 1 s after Claude's reply is ready (`orrin --trace`: `tts.ready` about 3 s after start,
   then `reply` → `tts.audio` under 1.2 s).
2. The same with Selene ("hey Selene").
3. On the WH-1000XM4 with the EQ on and music playing: Orrin's voice keeps its normal level while the music dips.
4. "next track", "pause", "resume": the reply plays at once (`reply` → `tts.audio` under 0.1 s).
5. On the laptop speakers / room speaker: the same checks; `tts.audio ... out=speaker`.
6. After a week: `tools/trace_latency.py --period 2026-12-07:` for real after numbers.
