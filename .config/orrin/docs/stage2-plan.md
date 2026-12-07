# Stage 2: undo, corrections, learned mishearings, follow-ups, confidence (plan)

Built on the Stage 0 evidence (an untracked report next to Orrin's data: 61 fix incidents in 30 days, 33 of
them mishearings, median 11.4 s to recover, 18 never recovered) and the Stage 2 prompt. Where the two differed,
the decisions below were confirmed: the confidence check asks only before irreversible actions; the follow-up
setting goes into Settings → ORRIN; the music follow-up window is built with a command-shape guard.
Shadow mode stays on; no intent moves to live local handling; no new dependencies.

## 1. Action history and real undo

- **`mcp/action_history.py` (new):** the last 10 actions of this voice session in
  `$XDG_RUNTIME_DIR/orrin/history.json` (file-locked: Orrin and its alchemos MCP server both write it; cleared when
  the voice loop starts). Entry: id, time, tool, args, HUD label, `undo` (the inverse call) or `why_not`
  (irreversible: "sent", "opened", "power", …), `done` once undone. Entries older than 10 min are not undone.
- **`mcp/alchemos_actions.py`:** every tool in `TOOLS` is wrapped once (`_recorded`): a reversible tool snapshots
  the state it's about to change, runs, and on success records the inverse; a tool with side effects that can't
  be reversed records a `why_not`; read-only tools record nothing. Snapshots read state only (hyprctl -j, `qs ipc
  call … get/list`, settings.json, `alchemos-eq status`, `alchemos-govee status`, Spotify state). Inverses run
  without being recorded themselves.

  | tool | inverse |
  |---|---|
  | `set_theme` | the preset before (`theme get preset`) |
  | `set_profile_theme` | that profile's theme before (`profiles status`) |
  | `set_screen_role` | each changed screen's previous pick (`roles get`) |
  | `widget_move` | the widget's screen, x/y fraction, pin and size before (`widgets list`) |
  | `switch_workspace` | the workspace before |
  | `move_window_to_workspace` | that window (by address) back to its workspace, without following |
  | `media` volume up/down/set, mute/unmute | the volume / mute before (wpctl) |
  | `media` next / previous / play / pause | previous / next / pause / play |
  | `orrin_volume` | the voice volume before |
  | `eq` on/off/toggle, bass | the EQ state / bass before |
  | `lights` mode/on/off/brightness | the strip's mode / level before (Stage 0: lights.mode was the most frequent wrong action) |
  | `set_audio_output` / `set_audio_input` | the device before |
  | `spotify_player` next/previous/pause/resume/volume/shuffle | the opposite / the value before |
  | `spotify_like` | unlike / like |
  | `set_timer` | the timer removed (widget or reminder) |
  | `dj_start` | `dj_stop` |
  | `downloads tidy` | `alchemos-sort undo` (its own confirmation, as before; "undo the downloads sort" unchanged) |
  | calendar writes (Claude, google tools) | `CalendarWriter.undo()` of the last batch, with a spoken yes (an external write) |

  Irreversible (undo says so): sent messages and other integration writes ("it's already sent"), `spotify_play` /
  `spotify_queue` (Spotify has no un-queue), `open_app`, `open_in_browser`, `close_focused_window`, `power`,
  `lock_screen`, `screenshot`, `remember` / `forget`, `set_reminder` / `cancel_reminder`, `start_task`,
  `widget_add` / `widget_remove` / `widget_reset`, `clear_snow`, `vpn`, `ipad_screen`, `combat`, `set_skin`,
  `orrin_persona`.
- **Tool `undo_last`** (alchemos MCP server and fast path): reverts the newest entry if it's undoable; if the
  newest is irreversible, says so plainly and does nothing; nothing in the last 10 min → "nothing to undo".
- **Fast path:** "undo (that/it)", "revert that", "put it back", "change it back", "never mind, put it back",
  "take that back", "go back to how it was". "undo the downloads sort" stays the downloads tool.
- **Router learning:** an undo right after a local / llm action is a negative for it, as before (`_correction`),
  and now also really undoes it (it used to only say "My mistake").

## 2. "No, X" corrections

- **`core/corrections.py` (new):** `parse(text)` → ("no" | "replace", X) for "no, X", "no X" (X ≥ 2 words or a
  known value), "I said X", "I meant X", "not that, X", "not X, Y", "actually X", "wrong, X"; plain "no" alone.
  `resolve(prev, X)`: when X is 1-3 words and sounds like words in the previous request (difflib ratio ≥ 0.5), the
  previous request with those words swapped ("theme Iren" + "no, Iron" → "theme Iron"); else X itself.
  `misheard(prev, full)`: one short swap of similar-sounding words = a mishearing.
- **`orrin.py` `_handle`:** before routing, if the previous turn acted (an entry in the action history since
  that turn began) less than 60 s ago and its reply wasn't a question: undo the previous action if it's
  reversible (silently), run the resolved X through the normal pipeline, and reply once: a short
  acknowledgement + X's reply ("My mistake. IRON, sir."). Plain "no" after an action: undo + "What did you mean?",
  and the follow-up window opens for the answer. After a question, "no" stays an answer (Stage 0: 4 such cases).
- **Learning:** the wrong mapping is demoted (router outcome `neg` with why `correction` for the previous words
  and the intent that ran, for any tier: fast path rules aren't touched, the router stops acting on those exact
  words); the right one is promoted (`router.learn(previous words, tool, args, source="correction")` when X
  resolved to one alchemos call); a mishearing goes to the hearing store.

## 3. Learning from mishearings (`core/hearing.py`)

- `hearing.learn(prev, resolved)` on every correction that's a short swap of similar-sounding words.
- **Threshold: 2 confirmations** (unchanged `CONFIRMS`): pairs are applied only between the same neighbouring
  words, so one more sighting is enough evidence; Stage 0's recurring pairs came 2-5 times a month, a threshold
  of 3 would never have caught Discord / suspend. A pair seen once is listed but not applied.
- `orrin hearing list` (alias of `review`) and `orrin hearing forget <id>`; both show the count and state.

## 4. Follow-up window after playback

- The window after Orrin's reply exists (Settings → ORRIN → Follow-up window, 8 s). A `play.end` trace event
  marks when speech ended, so the gap to listening is measured.
- **New setting `orrinFollowupMusic` (default ON, Settings → ORRIN → "Follow-up over music"):** after a play /
  skip / resume action the window gets 2 s more, so it covers the track starting. While music is playing (any
  tier), a follow-up is accepted only if it's command-shaped: a fast-path match, a router `local`/`ask`
  decision, undo, or a correction. Anything else (lyrics) is dropped silently: never sent to Claude, nothing
  said. Off: no follow-up window at all while music plays. Reuses the existing VAD, ducking (music at 20 %
  while listening) and the rule that the window opens only after Orrin's own voice has ended.

## 5. Confidence check only for irreversible actions

- Reversible = every step's tool has an inverse (table above).
- Router `ask` band (≤ 0.06 under the intent's threshold): reversible → runs at once, watched as a local action
  (undo / correction = negative, 30 s quiet = weak positive); irreversible → "Did you mean …?" as before.
- Whisper average logprob < −0.6 (Stage 0's measured cut) on a fast-path / router / local-model action that is
  irreversible and has no confirmation of its own → "Did you mean …?" first. Writes and sends keep their own
  spoken confirmation; Claude-chosen actions are unchanged (they already confirm writes).

## 6. Lines (`core/lines.py`)

New groups, ORRIN and SELENE variants each, no phrase under two keys: `undone` ("Undone, sir."),
`cant_undo` ("I can't undo that, sir."), `cant_unsend` ("That's already sent, sir. I can't take it back."),
`nothing_to_undo` ("There's nothing to undo, sir."), `undo_old` ("That was too long ago to undo, sir."),
`my_mistake` ("My mistake, sir."), `what_meant` ("What did you mean, sir?"). The old
"My mistake, sir. I won't take those words that way again." stays for "that's wrong" with nothing to undo.

## 7. Tests and eval

- `tests/test_undo.py`: history store (cap, age, cross-process file, inverse never recorded), each inverse with
  faked commands, undo of an irreversible action, both personas' lines, the fast-path phrases, dry run.
- `tests/test_corrections.py`: parse / resolve / misheard; through `Orrin.handle` with fake tools: "no, X" undoes +
  runs X with one reply, plain "no", "no" after a question, learning (router negative + promotion, hearing pair
  after 2 corrections, applied by `correct()` only then), both personas.
- Follow-up guard and confidence check in `tests/test_voice_routing.py`.
- `tools/eval_router.py`: undo phrases (fast path → `undo_last`), "undo the downloads sort" stays `downloads`,
  "no, X" forms never become an action by themselves.
