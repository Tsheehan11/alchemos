# Seasons

An optional layer that runs on top of whatever skin and theme are in use. WINTER is the first pack:
snow piles on the top edges of the visible windows, the desktop widgets and the HUD panels, falls when
a window closes and shakes off when it moves. It builds a snowbank along the bottom of each screen;
light snow falls on the desktop, frost gathers on the bar and the panels, and the cursor brushes
through the piles. It's off by default. Turned off, the snow melts away (about 3½ minutes) and then
nothing of the pack is left running.

## Turning it on

Seasons are hidden until unlocked, with a hidden phrase in the app search (`Super + R`) or from a
shell:

```sh
qs ipc call season set always     # off | auto | always (this also unlocks)
qs ipc call season pack winter
qs ipc call season status         # mode, active pack, why it's paused, caps / falling / bank per screen
qs ipc call season clear          # every snowball and snowman melts away (~1.2 s), on every screen, and isn't kept
qs ipc call season fill           # testing: every visible pile full at once
qs ipc call season stage          # testing: two snowmen and four balls on every screen
```

Unlocking also turns WINTER to ALWAYS; after that the phrase toggles ALWAYS ↔ OFF. Once unlocked,
Settings → APPEARANCE → SEASONS has:

| row | setting | default |
| --- | --- | --- |
| MODE: OFF / AUTO / ALWAYS | `seasonMode` (AUTO = the pack's own dates) | `off` |
| pack (only with more than one) | `seasonPack` | `winter` |
| Snowfall: NONE / LIGHT / STEADY / HEAVY | `seasonDensity` 0–3 (the desktop's falling snow) | 1 |
| Build-up speed ×0.25 … ×4 | `seasonBuildup` | 1 |
| Snow on windows: 6 / 10 / 14 / 20 / 28 PX | `seasonCapMax` (deepest pile on windows, widgets ×0.8, panels; px at 1440p, scaled per screen) | 14 |
| Snowbank: NONE / 20 / 40 / 60 / 80 PX | `seasonBankMax` (px at 1440p) | 40 |
| Mouse brush | `seasonBrush` | on |
| Snowballs (needs Mouse brush) | `seasonSnowballs` | on |
| Snowman lifetime: 1 H / 4 H / 12 H / UNTIL CLEARED | `seasonSnowmanHours` (0 = until cleared) | 4 |
| Ball melt (a loose ball left alone melts in ~15 min) | `seasonBallMelt` | on |
| CLEAR SNOW (click twice) | `Season.clearSnow()`, the same as `season clear` | |
| Season sounds | `seasonSounds` | off |
| Season lights (the Govee strip) | `seasonLights` | on |

`seasonUnlocked` records the unlock. All of them are in `settings.json`.

## When it pauses

`Season.pausedWhy` (also in `status`): combat mode, battery saver, locked (or the doors moving),
the screens settling after a monitor change (`Hotplug.qml`), the Super+Tab overview, a screenshot.
Per screen, it also pauses with a fullscreen window or a game on it. While paused, the overlay's
content is hidden, every timer stops and snow in the air drops straight into the bank.

## How it's built

| file | what |
| --- | --- |
| `Season.qml` | the engine: installed packs, mode, AUTO dates, the active pack's look for the current skin, pausing, the clock, unlock, IPC `season` |
| `SeasonWindows.qml` | where the windows are, per screen: the visible windows' uncovered top-edge spans, plus `closed` / `moved` / `switching` signals with the last known rects |
| `SeasonLayer.qml` | the overlay on each screen: a click-through Top-layer window (empty input mask, no keyboard, `alchemos-season` with no fade), created only while a season is on; hosts the pack's `overlay` |
| `SeasonFrost.qml` | the frost hook in `Bar.qml` and `HudFrame.qml` |
| `SeasonGround.qml` | the ground hook in `GridBackground.qml` (the desktop background, behind every window): a pack's `ground` effect, registered in `Season.grounds` by screen so its overlay can reach it |
| `SeasonPile.qml` | the pile hook in `WidgetCard.qml` (told `moving` while a card is dragged or resized; dragging itself is unchanged) and `HudFrame.qml`: a pack's `pile` effect on the host's top edge, drawn in the host's own window so windows cover it like the host; `screenPos()` from the PanelWindow's anchors and margins |
| `SeasonCursor.qml` | the cursor for the mouse brush: `j/cursorpos` over Hyprland's request socket (a Quickshell `Socket`, no process; our end closes first, so no peer-closed warnings), 4 Hz, ~30 Hz while an effect says the cursor is near its snow (`setHot`), off while paused or with the brush off |
| hooks | `GridBackground.qml` (the pack's `backdrop`), `SkinScene.qml` (its `lock`), `LockState.bgKey` / `lockPicture` (the season's lock pictures, docked only), `AppSearch.qml` (the phrase), `Govee.qml` (`season()`), `Osd` (`OsdState.note`) |

**Window geometry.** Quickshell's `HyprlandToplevel.lastIpcObject` (`at`, `size`, `floating`,
`fullscreen`, `focusHistoryID`, `pinned`, `workspace`) is read over the socket after window,
workspace and monitor events (80 ms debounce). The monitors' visible workspace and shown special
workspace come from `hyprctl monitors -j` after workspace and monitor events: Quickshell's own
monitor objects are empty here. Dragging or mouse-resizing a window sends no event, so a 2 s poll
runs while a floating window is visible: a dragged window's snow falls from where it was, up to 2 s
late. `closewindow` only names the address, so the last read rect is kept (5 s after a window
leaves the list).

**Visibility and stacking.** A screen's caps are its visible workspace's windows. When a special
workspace is shown over it, only that workspace's windows; never `special:peek*` (Peek's hidden
windows keep their snow and get it back). A screen with a fullscreen window has none. Hyprland's IPC
has no stacking order, so: tiled windows never overlap; floating ones are over tiled ones; pinned
over floating; among floating ones, the most recently focused (lowest `focusHistoryID`) is on top,
because focusing a floating window raises it. Each top edge is cut where a window above it covers
the snow's band. The known miss is a floating window kept on top without focus: its neighbour's snow
can show over it, at most 6 px.

**Animations.** IPC geometry is the end state, so a window's cap shows only once its rect has held
still for 600 ms (the open / move animation is over). A workspace switch hides that screen's caps at
once and shows the new workspace's 600 ms after the last switch event. Peek, a workspace switch and
fullscreen on / off only hide snow; a close drops it; a move, resize, float toggle or sending the
window elsewhere shakes most of it off.

**Off, melting.** Turning the season off (or AUTO's dates ending) keeps the last pack `present` and
`melting`: frost, desktop snowfall and the lock touch go at once; the overlay and the piles melt and
report what's left (`Season.melted`), and the overlay goes once every screen reported nothing left
(15 minutes at most).

**Burst budget.** At most `Season.maxBursts` (6) falling-snow bursts at once on all screens; a close,
shake or spill beyond that goes straight into the bank, so a logout or a mass close can't spike.

**Clock.** `Season.t` follows `Perf.time`, at most 30 updates a second docked (20 undocked), and only
while something `hold()`s it (snow in the air). With effects set to STATIC (`Perf.fps` 0), snow drops
into the bank without falling.

## WINTER (`seasons/winter/`)

`manifest.json`: AUTO 1 Dec – 10 Mar; effects `overlay` SnowOverlay, `backdrop` SnowAmbient,
`frost` Frost, `lock` LockSnow, `pile` WinterPile, `lights` twinkle, `sound` sounds/snow-soft.wav;
params `capMax` 14 and `bankMax` 40 (defaults for the Settings rows), `column` 4, `buildSeconds` 60,
`meltSeconds` 180, `gravity` 900,
`frostDepth` 6; colours `snow`, `shade`, `frost`, `rime`; variants for `alchemos` (paler, finer
frost) and `legacy` (frost in the preset's colour).

| piece | how | cost |
| --- | --- | --- |
| snow on windows (`SnowCap`, `snow.js`) | a heightfield per window, one column per 4 px, growing every 2 s toward its own drift shape (two slow waves per pile, 55–100 % of the max) with an ease-out (τ 60 s at ×1: a dusting within ~20 s, ~10 px in 2 minutes, 14 px at 1440p); drawn as a soft crest with a lip hanging over each corner; a `Canvas` strip repainted only when a column changed by ½ px | nothing between repaints |
| widget / panel piles (`WinterPile`) | the same, on every desktop widget card and HUD frame (0.8 × the window max). Dragged or resized, the snow slides toward the trailing side a column every 120 ms and drips off the edge and along the top (`Season.spill` → the overlay's falling snow) for about a second after it stops | grows like the caps; slides only while moving |
| snowballs (`Snowballs`, `SnowBall`, `SnowmanDeco`, in `SnowGround`) | sweeping along the bank one way for ~150 px rolls a ball that grows as it rolls, by the area of bank snow under its path (up to ~60 px across at 1440p); sweeping into a ball or a stack of two pushes it (a swept test: a fast cursor can't skip a small ball), friction stops it, the screen's edges stop it. A single ball pushed into one at least 20 % bigger goes on top; three make a snowman: face, stick arms, buttons and the skin's hat (`look.hat`: `plain`, `alchemist` for ALCHEMOS, `tech` for LEGACY). A hard push (> 500–600 px/s, a ball or the cursor) knocks the head off. **Smashing**: a sweep faster than `smashSpeed` (2 × `SeasonCursor.sweepSpeed`, 300 px/s) that goes straight through a ball (outside it at one cursor reading, past its middle at the next) breaks it into snow that falls into the bank (`Season.spill`, so the 6-burst cap applies); through a snowman or a stack it breaks the top piece (the head takes the hat), one piece a sweep (350 ms apart). A push keeps the cursor behind the ball, so it never smashes. 4 loose balls and 2 snowmen a screen. **Melting**: a loose ball or stack of two left alone shrinks (to a fifth, flattening a little) and is gone after 15 min (`ballLife`; a push or roll starts it again; Ball melt off = never). A snowman melts over its lifetime (Snowman lifetime, `snowmanLife`): from 15 % the hat tips and slides down the head's side, from 40 % the head sinks and the body sags and shrinks, from 85 % a puddle that fades, gone at 100 %; UNTIL CLEARED freezes it where it is. The clocks run while the season is live, so not while paused (locked, combat…). Kept per monitor (`Roles.keyOf`, positions as fractions, melt progress) in `$XDG_STATE_HOME/alchemos/seasons.json` (`Season.persist`), back after a HUD restart as they were (a melted ball stays gone); they melt with the bank when the season is turned off. **Clearing** (`Season.clearSnow`: `season clear`, Settings → CLEAR SNOW, the control center's season tile, Orrin's `clear_snow`): every stack sags into the bank and fades in 1.2 s on every screen, and nothing of them is kept. (`season clear <monitor>` isn't offered: a Quickshell IPC function has a fixed argument list, so `clear` can't take an optional one) | a ball at rest is a picture painted once (scaled and turned on the GPU); the physics runs on the Season clock only while something moves; melting is one step every 30 s per screen (GPU transforms, a snowman's face and hat repainted once), then a save; nothing per frame |
| mouse brush | the cursor (radius 12 px at 1440p) dents caps, piles and the bank: 45 % of what it takes is pushed past the dent's rim (toward where it's moving), the rest is knocked loose as a small burst (bank snow pops up first), at most one toss per 180 ms per surface; dents refill as snow keeps building | the cursor read at 4 Hz, ~30 Hz near snow; repaints while brushing |
| falling snow (`SnowBurst`, `shaders/snowfall.frag`) | one `ShaderEffect` per close / shake / spill / toss (up to 5 flakes per column, `lift` for snow knocked up out of the bank). Every flake's path is closed-form (seed, column, k, t), so nothing is simulated on the CPU; the item covers only the band the flakes are in, a few hundred px tall | one uniform per tick while snow is in the air |
| snowbank (`SnowBank`, in `SnowGround`) | a heightfield per screen, drawn in the desktop background behind the windows (so it shows on the empty desktop and in the gaps, never over a window), built by the desktop snowfall landing (Snowfall LIGHT / STEADY / HEAVY: 3 / 5 / 8 px a minute at a dune's top) and by every close, shake and toss (landing times worked out at the start of a burst, applied every 100 ms while snow is in the air); dunes that drift slowly, each column with its own ceiling up to the Snowbank height (40 px at 1440p), smoothed. It holds while the season is on and melts within ~3½ minutes once it's off. The cursor still brushes it where a window covers it, but tosses no snow into the air there | repaints ≤10 Hz while snow lands, else when a column changed by ½ px |
| desktop snowfall (`SnowAmbient`) | 1–3 tiled flake layers (`assets/flakes-*.png`) slid by the backdrop's clock; fades out whenever the backdrop freezes (windows over it, locked, combat, saver) | a few property writes per tick, 1–3 textured quads |
| frost (`Frost`) | inner-edge gradients and a rime of small crystals along one edge, drawn once per size | none after the first paint |
| lock (`LockSnow`) | a frosted rim, a drift along the bottom and snow in the air that falls only while the doors move; it's part of the season's lock pictures. **Lock-screen snow is docked-only**: in laptop mode the doors move without it and hyprlock shows the plain pictures (`LockState.seasonLock`; both sets are kept, a dock change only swaps the path) | runs only during the door animation |
| lights | `alchemos-govee season twinkle`: sparkles over the theme colour (see the README's Govee section) | in the daemon, 10 fps |
| sound | `pw-play` of a soft whoosh when a burst has over 200 flakes, at most every 4 s, off by default | |

Measured 2026-11-22 on the Core Ultra 9 185H (Arc iGPU), docked, three screens, effects at 24 fps,
qs % of one core in 30 s windows (10 s for the sweeps, against a baseline taken right before):

| state | qs CPU |
| --- | --- |
| season OFF | 15.6–16.0 % |
| WINTER, every pile full, snowfall NONE, brush off | 16.0 % (no measurable cost: nothing ticks or repaints) |
| WINTER, every pile full, defaults (snowfall LIGHT on two empty desktops, cursor read at 4 Hz) | 16.2–16.5 % (+0.4–0.6) |
| sweeping the cursor along a snowbank for 10 s | +5.0–5.6 (shader dents, 20 Hz; was +7.7–8.8 repainting at 30 Hz) |
| closing 5 windows ~0.15 s apart | +3.5 over the 5 s around it, +1.1 over 30 s |
| every pile full + 2 snowmen and 4 balls on each screen, idle (measured later the same day: OFF 15.9–16.1) | 16.1–16.4 % (+0.26 on average) |
| rolling a ball along a snowbank for 10 s (push it, come back, push it the other way) | +4.5–5.6 (the physics on the Season clock while it moves; ≤ 10 bank repaints a second) |

What made a full desktop cost ~2 % before: the bank re-fed and re-smoothed itself every 4 s, every full
widget / panel pile repainted on every tick, two growers registered under empty keys kept the tick
running, the diagnostics wall's MEMORY / STORAGE / WI-FI frames were re-created (with their frost and
piles) on every stats refresh, and each panel's frost was five items redrawn with every frame of a host
that animates. Now a full pile unregisters and nothing ticks, piles keep their snow across a re-created
host (`Season.keep`), and frost is one cached texture.

Tests: the skin check renders every piece for every skin, and `tools/seasons/test_snowballs.sh` (run by
the skin check) tests the snowballs offscreen: rolling, stacking into a snowman, knocking its head off,
the limits, `clear`, the restore after a restart, melting (a ball after `ballLife`, a push restarting it, a
snowman's stages and its progress across a re-create, the puddle, UNTIL CLEARED and Ball melt off; driven
through `ageTick(seconds)`, so nothing waits), smashing (a fast sweep breaks a ball, a slower one pushes it,
a snowman loses one piece a sweep) and the clear's collapse (gone within 1.5 s).

Rebuild the shader with `tools/seasons/build_shaders.sh` (qsb, from qt6-shadertools; the `.qsb` is
committed). The flake tiles and the sound come from `tools/seasons/make_winter_assets.py`
(standard library only, the same files every run).

## Make a pack

1. `quickshell/seasons/<id>/manifest.json`: `id`, `name`, `priority` (AUTO tie-break), `auto`
   (`[{ "from": "MM-DD", "to": "MM-DD" }]`, a range may wrap the year end), `effects`, `params`,
   `colors`, `variants` (per skin id). An effect left out or `false` isn't loaded.
2. Effect QML files in the folder, with `import "../.."` under `import QtQuick` for the HUD's
   singletons. Quickshell doesn't resolve sibling types inside a pack folder, so load the pack's own
   files by URL (`Qt.createComponent(Qt.resolvedUrl("X.qml"))` or a `Loader { source: "X.qml" }`).
   - `overlay` gets `screenName` and `live`; reads `SeasonWindows.layout[screenName]` and its signals.
   - `backdrop` gets `modelData` (the screen), `t`, `live`, `density`.
   - `frost` gets `edge` (`bar` | `panel`); `lock` gets `doorP`; `pile` gets `hook` (SeasonPile);
     `ground` gets `screenName` and `live` and is drawn behind the windows (reach it with `Season.grounds`).
   - What should survive a HUD restart: `Season.persist(key, value)` / `persisted(key)`; cleared by
     `season clear` (`clearRequested`) and once a turned-off season has melted.
   - Falling snow beyond the overlay: `Season.spill(screen, x0, x1, y, depth, drift)`; respect
     `Season.takeBurst()` / `endBurst()` for anything that animates; melt while `Season.melting` and
     report with `Season.melted(key, left)`; the brush: `SeasonCursor.moved` / `setHot`.
   - Read the look with `Season.param(k, default)`, `Season.color(k, default)`, `Season.look`.
   - Animate only off `Season.t` (call `Season.hold()` / `release()` around it) or the backdrop's `t`,
     never an animation of its own that runs at rest. Report counts with `Season.report(key, {...})`.
3. `lights`: the name of an `alchemos-govee` season animation; `sound`: a file in the folder.

**HALLOWEEN, with no engine change**: a `seasons/halloween/manifest.json` with
`"auto": [{ "from": "10-20", "to": "11-01" }]`, `overlay: Cobwebs.qml` (a web drawn once in the top
corners of each visible span from `SeasonWindows.layout`, torn with a short fade on `closed` /
`moved`), `backdrop: Bats.qml` (3–5 sprites on paths of `t` behind the windows) and `lights:
"flicker"` (one new daemon animation, added to `SEASON_LIGHTS`). No `frost` and no `lock`.
