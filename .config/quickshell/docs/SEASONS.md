# Seasons

An optional layer that runs on top of whatever skin and theme are in use. WINTER is the first pack:
snow builds up on the top edges of the visible windows and falls when a window closes (shakes off
when it moves). It piles into a snowbank along the bottom of the screen that melts, light snow falls
on the desktop, and frost gathers on the bar and the HUD panels. It's off by default, and nothing of
a pack exists while it's off.

## Turning it on

Seasons are hidden until unlocked, with a hidden phrase in the app search (`Super + R`) or from a
shell:

```sh
qs ipc call season set always     # off | auto | always (this also unlocks)
qs ipc call season pack winter
qs ipc call season status         # mode, active pack, why it's paused, caps / falling / bank per screen
qs ipc call season fill           # testing: every visible window's snow full at once
```

Unlocking also turns WINTER to ALWAYS; after that the phrase toggles ALWAYS ↔ OFF. Once unlocked,
Settings → APPEARANCE → SEASONS has:

| row | setting | default |
| --- | --- | --- |
| MODE: OFF / AUTO / ALWAYS | `seasonMode` (AUTO = the pack's own dates) | `off` |
| pack (only with more than one) | `seasonPack` | `winter` |
| Snowfall: NONE / LIGHT / STEADY / HEAVY | `seasonDensity` 0–3 (the desktop's falling snow) | 1 |
| Build-up speed ×0.25 … ×4 | `seasonBuildup` | 1 |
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
| hooks | `GridBackground.qml` (the pack's `backdrop`), `SkinScene.qml` (its `lock`), `LockState.bgKey` (redraws the lock pictures when the season changes), `AppSearch.qml` (the phrase), `Govee.qml` (`season()`), `Osd` (`OsdState.note`) |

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

**Clock.** `Season.t` follows `Perf.time`, at most 30 updates a second docked (20 undocked), and only
while something `hold()`s it (snow in the air). With effects set to STATIC (`Perf.fps` 0), snow drops
into the bank without falling.

## WINTER (`seasons/winter/`)

`manifest.json`: AUTO 1 Dec – 10 Mar; effects `overlay` SnowOverlay, `backdrop` SnowAmbient,
`frost` Frost, `lock` LockSnow, `lights` twinkle, `sound` sounds/snow-soft.wav; params `capMax` 6,
`column` 4, `buildMinutes` 10, `bankMax` 36, `bankGap` 12, `meltSeconds` 180, `gravity` 900,
`frostDepth` 6; colours `snow`, `shade`, `frost`, `rime`; variants for `alchemos` (paler, finer
frost) and `legacy` (frost in the preset's colour).

| piece | how | cost |
| --- | --- | --- |
| snow on windows (`SnowCap`) | a heightfield per window, one column per 4 px, grows every 4 s (to 6 px in ~10 min at ×1) and is smoothed; a `Canvas` strip (w × 9 px) repainted only when a column changed by ½ px | nothing between repaints; a repaint is ~20 k px |
| falling snow (`SnowBurst`, `shaders/snowfall.frag`) | one `ShaderEffect` per close / shake. Every flake's path is closed-form (seed, column, k, t), so nothing is simulated on the CPU; the item covers only the band the flakes are in, a few hundred px tall | one uniform per tick while snow is in the air |
| snowbank (`SnowBank`) | a heightfield per screen fed by the landing times worked out at the start of a burst (queued, applied every 100 ms while snow is in the air), smoothed, ~6 % melt every 3 s, gone ~3 min after the last snow. Over windows that reach the bottom gap it stays inside the gap (12 px), elsewhere up to 36 px | repaints ≤10 Hz while snow lands, every 3 s while melting, then nothing |
| desktop snowfall (`SnowAmbient`) | 1–3 tiled flake layers (`assets/flakes-*.png`) slid by the backdrop's clock; fades out whenever the backdrop freezes (windows over it, locked, combat, saver) | a few property writes per tick, 1–3 textured quads |
| frost (`Frost`) | inner-edge gradients and a rime of small crystals along one edge, drawn once per size | none after the first paint |
| lock (`LockSnow`) | a frosted rim, a drift along the bottom and snow in the air that falls only while the doors move; it's part of the captured lock pictures | runs only during the door animation |
| lights | `alchemos-govee season twinkle`: sparkles over the theme colour (see the README's Govee section) | in the daemon, 10 fps |
| sound | `pw-play` of a soft whoosh when a burst has over 200 flakes, at most every 4 s, off by default | |

Measured 2026-11-22 on the Core Ultra 9 185H (Arc iGPU), docked, three screens, effects at 24 fps:
qs used 21.5–21.7 % of one core with the season OFF and 20.6–21.5 % with WINTER ALWAYS and every
cap full (30 s windows; the difference is noise). Closing 5 windows ~0.15 s apart took 26.0 % over
the 5 s around it (+4.5 % for those seconds). With a fullscreen window the screen does no season
work.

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
   - `frost` gets `edge` (`bar` | `panel`); `lock` gets `doorP`.
   - Read the look with `Season.param(k, default)`, `Season.color(k, default)`, `Season.look`.
   - Animate only off `Season.t` (call `Season.hold()` / `release()` around it) or the backdrop's `t`,
     never an animation of its own that runs at rest. Report counts with `Season.report(key, {...})`.
3. `lights`: the name of an `alchemos-govee` season animation; `sound`: a file in the folder.

**HALLOWEEN, with no engine change**: a `seasons/halloween/manifest.json` with
`"auto": [{ "from": "10-20", "to": "11-01" }]`, `overlay: Cobwebs.qml` (a web drawn once in the top
corners of each visible span from `SeasonWindows.layout`, torn with a short fade on `closed` /
`moved`), `backdrop: Bats.qml` (3–5 sprites on paths of `t` behind the windows) and `lights:
"flicker"` (one new daemon animation, added to `SEASON_LIGHTS`). No `frost` and no `lock`.
