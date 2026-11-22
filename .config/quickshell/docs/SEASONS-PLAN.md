# SEASONS: plan (phase A)

> Built 2026-11-22; the result is documented in `docs/SEASONS.md`. Answers to the questions at the end:
> A focus-order stacking, no plugin · B door snow + snow baked into the lock pictures, hyprlock stays ·
> C the 2 s poll only, `binds.lua` untouched · D desktop snowfall only · E docs say "a hidden phrase".
> Changes from this plan: the Govee season state lives in `$XDG_RUNTIME_DIR/alchemos-govee/season`
> (`govee/config.json` is tracked); the monitors come from `hyprctl monitors -j` (Quickshell's monitor
> objects are empty); fullscreen on / off only hides snow.

A hidden, optional layer that runs on top of whatever skin and theme are active. WINTER is the first
pack: snow builds up on the top edges of visible windows, falls when a window closes, piles into a
snowbank along the bottom of the screen and melts. Moving a window shakes its snow off. Off by
default, invisible until unlocked, and nothing runs while it is off.

What I checked before writing this (2026-11-22):

- `alc status`: your uncommitted changes are in `.config/Code/User/settings.json`, nine files under
  `.config/orrin/` and `.config/quickshell/settings.json`. I won't touch or stage any of them. No
  Orrin file is on the list below, so the commits will only trigger the skin check, not `check_all.sh`.
- Hyprland is **0.57.2** here (`hyprctl version`), not 0.57.0. The Hotplug settle gate stays as it is.
- Bar: top of every screen, `Top` layer, 34 px. `hyprctl monitors` shows `reserved [0, 34, 0, 0]`
  on all three screens, so the bottom edge is free and the snowbank sits at the real bottom.
- Looks: `gaps_out 14`, `border_size 2`, `rounding 4`. Animations: `windows` popin at speed 5,
  `windowsOut` at speed 4, `workspaces` slidefade at speed 5 (about 500 / 400 / 500 ms).
- Layers today: Background `alchemos-grid`; Bottom HUD panels and widgets; Top bar, pinned widgets
  and DiagPanel's strip; Overlay doors, OSD, notifications, search.
- Already in the code: `mask: Region {}` click-through (SecurityDoors, Osd, GameToast, DiagPanel);
  `Shot.hiding` hides overlays from screenshots; the secret word in `Skin.isSecret` (md5 only) is
  checked in `AppSearch.qml:171`; `Perf` (one clock, `busy`, `gameScreens`, `hidden()`, `fps = 0`
  while locked or in combat quiet); `GameMode.active/quiet`; `PowerMode.saver`; `LockState.doors`;
  `Hotplug.settling/settled()`; `Roles.docked`; `LauncherState.overviewOpen`; Peek's
  `special:peek<id>` names.
- Quickshell 0.3.2: `HyprlandToplevel` has `address`, `workspace`, `monitor`, `activated` and
  `lastIpcObject`. `Hyprland.refreshToplevels()` re-reads `j/clients` over the socket without
  starting a process. `qsb` exists at `/usr/lib/qt6/bin/qsb` (qt6-shadertools, already installed
  as a dependency of qt6-5compat). `QtQuick.Particles` is installed too.
- Hyprland emits **no event when a window is moved or resized by mouse drag** (floating drag,
  Super+RMB resize). `movewindowv2` means "moved to another workspace". The Lua event list in
  `/usr/share/hypr/stubs/hl.meta.lua` has nothing for geometry either. Item 2 covers how I'd handle it.

---

## 1. Overlay

- One `PanelWindow` per screen (`SeasonLayer.qml`, `Variants` over `Quickshell.screens`), all four
  anchors, `color: "transparent"`, `exclusionMode: Ignore`, `keyboardFocus: None`,
  namespace `alchemos-season`.
- **Clicks pass through everywhere**: `mask: Region {}`, the same pattern as SecurityDoors and Osd.
  The overlay never holds a MouseArea.
- **Layer: `Top`.** It sits above normal windows and below `Overlay` (doors, OSD, notifications,
  app search, overview). Hyprland draws fullscreen windows above the Top layer, so a fullscreen game
  hides the overlay by itself (and item 5 stops its work too). The session lock (hyprlock) is always
  above every layer, so the overlay can't cover it. The doors are on `Overlay`, so they cover it as
  well. While `LockState.doors !== "open"` the overlay is hidden anyway (contentItem opacity 0, no work).
- **Screenshots**: the same `Binding { target: contentItem; property: "opacity"; value: Shot.hiding ? 0 : 1 }`
  as the 11 overlay files. Overview thumbnails are per-toplevel captures and never include layers.
  **Can't exclude:** screen sharing of a whole output (xdph). `no_screen_share` draws black boxes
  instead, so I'm not using it. Workaround: a `season set off` before sharing.
- Unmap fades: a `no_anim` layer rule for `alchemos-season` in `hypr/alchemos/rules.lua` (edited in
  place, next to the doors and shot rules). The overlay stays mapped while the season runs, and it
  hides by opacity, never by unmap.
- **OFF = no windows.** The `Variants` sits inside a `LazyLoader { active: Season.on }`, so with the
  season off nothing is created: no windows, timers, polling or event handlers. The `Season` singleton
  itself only reads `cfg` and has one hourly timer for AUTO dates.

## 2. Window geometry

**Source.** `SeasonWindows.qml` (singleton, created only while the season is on) keeps
`addr → { x, y, w, h, ws, wsName, mon, floating, fs, pinned, order }` in layout coordinates, plus
the monitors (`x, y, w, h, scale, activeWorkspace, specialWorkspace`). It updates from:

- `Hyprland.rawEvent`: `openwindow`, `closewindow`, `movewindowv2`, `changefloatingmode`,
  `fullscreen`, `workspacev2`, `activespecialv2`, `focusedmonv2`, `activewindowv2`, `monitoradded*`,
  `monitorremoved*`, `configreloaded`.
- Each relevant event starts a short (80 ms) debounced refresh, so a burst of events gives one read.
  The read is `Hyprland.refreshToplevels()` plus `toplevel.lastIpcObject` (`at`, `size`,
  `floating`, `fullscreen`, `focusHistoryID`, `pinned`, `workspace`) over the socket, with no process.
  **Step one of phase B checks** that `lastIpcObject` really has `at` / `size` in 0.3.2. Monitor
  descriptions were empty there (see Roles). If those fields are missing, the fallback is one
  `hyprctl clients -j` per refresh (Perf already does that).
- **closewindow** only gives the address, so the cache's last known geometry is the source of the
  falling snow. Entries go 5 s after the close.
- **No-event moves (drag / mouse resize)**: a **2 s poll**, only while at least one capped
  **floating** window is visible and nothing is paused. Tiled windows only change size through
  events (open, close, float toggle, fullscreen) or a Super+RMB drag. The poll also catches that drag,
  up to 2 s late. When the poll sees a changed rect, the snow falls from the **old** rect (cached),
  so it looks right even though it is late. Optional, if you want it faster: in `binds.lua`, the
  drag and resize binds also send `qs ipc call season nudge`. That gives a 10 Hz poll until the
  geometry has held still for 300 ms. Your call (question C).

**Which windows get caps.** Per monitor:

- Only windows on its active workspace. If a special workspace is shown on that monitor
  (`specialWorkspace.name` not empty), only windows on that special workspace get caps, and the normal
  workspace's caps fade out (the special dims and covers them).
- `special:peek*` is never "visible": Peek'd windows lose their caps visually. Their snow is kept by
  address and comes back when Peek restores them. Peek is not a shake.
- `fullscreen === 2` (real fullscreen): no caps on that monitor at all, and that monitor's overlay
  does no work (item 5). `fullscreen === 1` (maximised) is treated as a normal window.
- `mapped === false` / `hidden === true`: skipped. Windows on no monitor (`monitor: -1`) are skipped.

**Overlap clipping.** `hyprctl clients` has **no stacking order**. My approximation: tiled windows
never overlap each other, and every floating window is drawn above every tiled one. Among floating
windows, the lower `focusHistoryID` (focused more recently) is on top, because Hyprland raises a
floating window when it gains focus. `pinned` windows go above the other floating ones. Each window's
top edge `[x, x + w]` is then cut by the rects of every window above it that covers that edge's y,
which leaves a list of visible spans. Snow only builds on visible spans. When the covering window
moves away, the hidden part starts empty and builds up again.

Where this is wrong: a floating window that stays on top without focus (an always-on-top rule, or
focus changed without a raise). Then its snow can show over the window that is really on top, at
most 6 px, until the next focus change. **This is question A**: is that approximation good enough?
The only way to get the real order is a Hyprland plugin, and I'd rather not go there.

**Coordinates.** Local = `(at − monitor.xy)`, all in logical px (`monitor.width / scale`; every
screen is scale 1 today). The cap sits on the border: `y = at.y − border_size − capH`, from
`x = at.x − border_size` to `x + w + 2·border_size`. Both ends are rounded off over `rounding + border`
px, so the cap follows the corners. `border_size` and `rounding` are read once with
`hyprctl getoption -j` and again on `configreloaded`.

## 3. Animations (IPC geometry is the end state)

- **Open**: the cap of a new window starts empty and builds up anyway, so nothing can show early.
  It only becomes visible once the window's rect has held still for `settleMs` (600 ms: the 500 ms
  popin plus margin).
- **Move / float toggle / fullscreen off**: the old cap falls as a shake (item 4) right away, from
  the old rect, while Hyprland animates the window. The new cap fades in 600 ms after the last change.
- **Workspace switch** (`workspacev2`, `activespecialv2` on a monitor): that monitor's caps snap to
  opacity 0 within 80 ms (the slide takes 500 ms). The new workspace's caps (snow kept per address)
  fade in over 250 ms, 600 ms after the last switch event. Nothing falls. The workspace fade uses the
  Perf clock only while it's running, through a single opacity on the caps' parent: one property and
  no repaints.
- **Close**: `windowsOut` shrinks the window over about 400 ms. The snow starts falling from the
  cached rect at once, which reads as the window shrinking out from under its snow.
- **Monitor change / dock / undock**: while `Hotplug.settling`, every cap hides and no new work
  starts. Falling snow in flight finishes or is dropped. After `Hotplug.settled()`: a fresh read, then
  caps come back. A changed `Roles.docked` clears the snowbank (screens changed size).

## 4. Simulation and rendering

**Cap heightfield (per window)**: a `Float32Array` with one column per 4 px (a 1280 px window has
320 columns). Every `accumTick` (4 s at build-up speed 1) each visible column grows by
`rate · (0.6 + 0.8·noise(col, t))`, then gets one smoothing pass (a column never stands more than
1.5 px above its neighbours). Max **6 px** per column (`manifest.capMax`). At speed 1 it takes about
10 min from empty to full. Settings scale that from ×0.25 to ×4. A window wider than the snow
reaching it isn't simulated any finer: 4 px columns are the resolution.

**Close → falling snow**: each column with height `h` turns into `ceil(h / 2)` flakes, at most 3
(a full 1280 px cap is 960 flakes). Each flake gets a deterministic seed (address, column, k), a
start delay of 0–250 ms, a start velocity of 0–40 px/s, a sideways drift of ±12 px/s with a gentle
sway, and gravity of 900 px/s². Flakes fall straight down to the bank: they don't land on windows
below, which keeps the maths closed-form. **Shake** (move / resize) = the same, with up to 40 %
fewer flakes and a sideways kick in the direction of the move.

**Snowbank (per screen)**: a heightfield with one column per 4 px (640 columns at 2560 px). Since
every flake follows a closed-form path, its landing column and landing time are known at the moment
it is emitted. Deposits are put in a queue sorted by time, and one timer adds whatever has landed
every 100 ms, but only while a burst is in the air. Melting: each column drops by
`max(0.02, h·k)` px every 3 s, so a full bank is gone within **~3 min** of the last deposit; then
the timer stops. Height: up to **12 px** where windows reach the bottom gap (`gaps_out` 14, so the
bank stays in the gap and doesn't cover window content), up to **36 px** where nothing tiled reaches
the bottom of that column. A column's limit follows the same window rects as item 2.

**Ambient snow**: drawn on the **desktop background** (behind windows), not in the overlay. The
background host (`GridBackground.qml`) gets one optional `Loader` for the pack's `backdrop` effect.
It uses `Perf.live(screen)`, so it freezes behind windows, while locked, in combat mode, in battery
saver and with STATIC effects. While frozen it fades out instead of leaving dots in the gaps.
Snow over windows would mean redrawing a fullscreen overlay at effect fps all the time, the opposite
of "costs nothing when idle". If you want it over windows too, it can be a setting (question D),
off by default.

**Rendering choice**: numbers are per screen at 2560×1440, on the Arc iGPU:

| what | option | CPU per frame | GPU per frame | verdict |
| --- | --- | --- | --- | --- |
| caps | one `Canvas` strip per window, (w+8) × 8 px, repainted only when a column changes by ≥0.5 px (at most every 4 s) | ~0.05 ms per repaint (20 k px), **0 between repaints** | one small textured quad per window, only when the overlay redraws | **pick**: static textures |
| bank | one `Canvas` strip, 2560 × 40 px | ~0.3 ms per repaint (100 k px + 400 KB upload), ≤10 Hz during a burst, every 3 s while melting | one quad | **pick** |
| falling snow | full-screen `Canvas` with every flake | ~3–6 ms (clear + 1–3 k fillRects, software raster, 3.7 M px upload of 14 MB) | upload-bound | **no**: 30 fps × ~5 ms = ~15 % of a core |
| falling snow | `QtQuick.Particles` (`Emitter.burst`, `ImageParticle`) | low (the GPU computes the paths), but it runs on Qt's own animation clock (~63 Hz here), **not Perf**, and can't be capped | 1 draw call | fallback |
| falling snow | **one `ShaderEffect` per burst**, sized to the swept box (window width + drift × fall height); the fragment shader works out flakes from (seed, column, k, t) in closed form, checking 3 columns × 3 flakes per pixel; `time` = Perf clock | **0** (one uniform per tick) | 1280×1000 box ≈ 1.3 M px × 9 tests ≈ 12 M ops ≈ **<0.3 ms** | **pick** |
| ambient | 3 tiled flake textures (512 px tiles drawn once by a Canvas at start-up), y offset = speed·t mod tile, x sway = A·sin(t) | 6 property writes per tick | 3 fullscreen alpha quads ≈ 11 M px fill ≈ <0.5 ms | **pick** (no shader needed) |

The shader: `seasons/winter/shaders/snowfall.frag` (source) plus the `.qsb` built from it, both
committed. `tools/seasons/build_shaders.sh` rebuilds it with the `qsb` that is already installed.
Nothing new is needed at run time. If the `.qsb` route fails (shader errors, or a driver problem on
Arc), I fall back to Particles and tell you: then the burst runs at ~63 Hz and isn't capped.

## 5. Performance

- **Idle with snow built up**: no running animation or Canvas repaint, so Qt draws no frames for the
  overlay and Hyprland gets no commits from it. Timers: the 4 s build-up tick (stops when every
  visible cap is full or hidden) and the 2 s floating poll (only while a capped floating window is
  visible; socket read, no process). Target **<1 % CPU** for qs, measured as in VERIFICATION.
- **Close burst**: the shader quads plus one 100 ms deposit timer plus bank repaints at ≤10 Hz,
  while flakes are in the air (~1.5 s per burst), then the 3 s melt tick. Target **<5 % CPU**
  across 5 quick closes.
- **Clock**: falling snow and ambient snow read `Season.t`, which follows `Perf.time` with an fps
  cap of its own: `min(Perf.fps, 30)` docked and `min(Perf.fps, 20)` undocked. When Perf.fps is 0
  (STATIC effects), a close drops the snow onto the bank without animation.
- **Paused** (overlay content opacity 0, every timer stopped, falling snow dropped):
  `GameMode.active` (any combat mode, not only `quiet`), `PowerMode.saver`, `LockState.doors !== "open"`,
  `Hotplug.settling`, `LauncherState.overviewOpen`, `Shot.hiding`. **Per screen**: a fullscreen
  window on it, or `Perf.gameScreens[name]`. The build-up keeps no clock while paused: it just
  doesn't tick.
- **Undocked**: half the flakes per column (max 2), ambient at 2 layers, 20 fps cap.
- Budget check in phase B: the first working commit (caps + bank + one burst) gets measured before
  frost, lock and lights go on. If it misses the target, I stop and propose cuts: in order, ambient
  off by default, 6 px columns, no cap clipping on floating windows, no bank deposits under 0.5 px.

## 6. Pack architecture

```
quickshell/
  Season.qml            singleton: cfg, AUTO dates, the active pack + its manifest, gating (on, live, liveOn(screen)), t, IPC
  SeasonWindows.qml     singleton: geometry cache, visible top-edge spans per screen, events (opened, closed, moved, wsSwitching, settled)
  SeasonLayer.qml       the per-screen overlay window; hosts the pack's "overlay" effect
  SeasonFrost.qml       hook item for Bar / HudFrame; hosts the pack's "frost" effect
  seasons/
    winter/
      manifest.json
      SnowOverlay.qml   caps + bank + bursts (uses SeasonWindows)
      SnowCap.qml, SnowBank.qml, SnowBurst.qml, SnowAmbient.qml, Frost.qml, LockSnow.qml
      shaders/snowfall.frag, snowfall.frag.qsb
      assets/flake.png (generated), sounds/snow-soft.wav (synthesized with the Python stdlib)
```

`manifest.json`:

```json
{
  "id": "winter",
  "name": "WINTER",
  "auto": [{ "from": "12-01", "to": "03-10" }],
  "effects": { "overlay": "SnowOverlay.qml", "backdrop": "SnowAmbient.qml", "frost": "Frost.qml",
               "lock": "LockSnow.qml", "lights": "twinkle", "sound": "sounds/snow-soft.wav" },
  "params": { "capMax": 6, "column": 4, "bankMax": 36, "bankGap": 12, "meltSeconds": 180 },
  "colors": { "snow": "#f4f8ff", "shade": "#c9d6ea", "frost": "#dbe9ff", "tint": 0 },
  "variants": {
    "alchemos": { "colors": { "frost": "theme:secondary" }, "frostStyle": "engraved" },
    "legacy":   { "colors": { "frost": "theme:primary" },   "frostStyle": "holo" }
  }
}
```

- An effect left out (or `false`) is simply not loaded. AUTO = any range contains today (a range that
  wraps the year end is fine). Several packs with AUTO: the first whose range matches, in manifest
  `priority` order. Colours accept `#hex` or `theme:<token>`.
- **How the look is resolved**, from lowest to highest priority: the manifest's base → its
  `variants[Skin.current]` → the skin's own `skin.json` `"seasons": { "<pack>": { … } }`. That last
  part is the season hook in `skins/_template` and `docs/SKINS.md`, so a new skin can style any pack
  without the pack knowing about it. Wording (the unlock toast, the Settings labels of the pack's
  options) comes from the skin's `text.season*` keys, falling back to the base.
- The engine knows nothing about snow. It hands the pack's QML `screen`, `t`, `live`, `params`,
  `colors` and `SeasonWindows` (spans per screen plus the signals `opened(addr, rect)`,
  `closed(addr, lastRect, spans)`, `moved(addr, from, to)`, `hiding(screen)`, `showing(screen)`).
- **HALLOWEEN, with no engine change**: `seasons/halloween/manifest.json` with
  `auto: [{from:"10-20", to:"11-01"}]`. Its `overlay: Cobwebs.qml` draws a static web in the top
  corners of each visible span from the same `SeasonWindows` data, and tears it on `closed`/`moved`
  with a short fade. `backdrop: Bats.qml` = 3–5 sprites on paths driven by `t` on the desktop layer.
  `lights: "flicker"` (one new daemon animation), and no `frost` or `lock`.

## 7. WINTER extras

- **Frost** (bar and HUD panels): `SeasonFrost {}` goes into the **shared frames only**: `Bar.qml`
  and `HudFrame.qml`. HudFrame covers the diagnostics wall, combat telemetry, the widget maker and
  the media deck. No panel is edited one by one. It's an inner-edge gradient (2–6 px, white-blue at
  20–30 % alpha) with a sparse rime of tiny crystals along the top edge, drawn once into a
  texture. With the season off it is an inactive `Loader`, so nothing renders and the LEGACY baseline
  stays pixel-identical.
- **Lock screen**: hyprlock is its own client, drawn above every layer, so **the HUD can't animate
  anything on it while it's up**. What's possible:
  1. Snow falling over the **doors** while they close and open (`SecurityDoors.qml` gets one
     `Loader` for the pack's `lock` effect over `SkinScene`, for both skins).
  2. A settled layer of snow (a drift along the doors' bottom, a dusting on the seal) **baked into the
     lock pictures** (`alchemos-lock-bg-*.png`). The same item is in the offscreen still, and
     `LockState.bgKey` gets the season id, so the pictures redraw when the season changes.
  hyprlock itself shows that still picture. **Question B**: is that enough, or do you want snow that
  falls the whole time you're locked? That would need a Quickshell lock (`WlSessionLock`) instead of
  hyprlock: a big change to PAM, fingerprint and faillock, and out of scope here.
- **Govee `twinkle`**: in `alchemos-govee.py`, a new `anim_twinkle` (2–4 segments at a time ease
  toward white and back over ~1.2 s, over the theme colour, at 10 fps). A new command,
  `alchemos-govee season <winter|off>`, keeps it in `config.json`. While it is set, the daemon plays
  twinkle as its idle frame in `theme` mode (and `auto` when no music is playing), only when not
  parked (docked + home: the daemon's own gate), not locked, not asleep and not in combat. Music,
  events and `off` still win. `alchemos-govee anim twinkle` plays it once for testing. The HUD calls
  `Govee.season(id)` when the active pack or the mode changes. 10 fps on the stream, against the 30
  it supports, keeps the daemon's CPU low (measured in phase B).
- **Sound** (off by default): `pw-play` of a soft synthesized whoosh when a burst holds more than
  200 flakes, at most once every 4 s. Never while combat, saver or locked.

## 8. Unlock and settings

- **Secret phrase**: `Season.isSecret(q)` works like `Skin.isSecret`: only the md5 of
  `"let it snow"` is in the code, never the words. That's one more line in `AppSearch.qml`'s
  `onTextChanged`, next to the skin check. The first time it sets `cfg.seasonUnlocked = true` and
  turns WINTER to ALWAYS, with an OSD line in the skin's wording. After that, the phrase toggles
  ALWAYS ↔ OFF (question E).
- **Settings → APPEARANCE → SEASONS**: rendered only when `cfg.seasonUnlocked`. Before that the
  section doesn't exist at all: no row, label or greyed-out control. Rows: MODE `OFF / AUTO / ALWAYS`;
  PACK (every `seasons/*/manifest.json`, only when there's more than one); SNOWFALL (ambient density
  `0–3`, 0 = none); BUILD-UP (`0.25×–4×`); SOUNDS toggle; LIGHTS toggle (twinkle, on).
- **New settings** (defaults in `Theme.qml`): `seasonUnlocked: false`, `seasonMode: "off"`,
  `seasonPack: "winter"`, `seasonDensity: 1`, `seasonBuildup: 1.0`, `seasonSounds: false`,
  `seasonLights: true`. They save through the normal JsonAdapter. Your `settings.json` changes stay
  unstaged; I won't commit that file.
- **IPC** (`IpcHandler { target: "season" }` in `Season.qml`):
  `set off|auto|always` (this also unlocks, like `skin set`), `pack <id>`, `status` (JSON: mode, pack,
  active, why paused, caps per screen, flakes in the air, bank height), and `nudge` (for the
  optional drag binds).
  Orrin: no tool now (that would be an Orrin change and the full gate). It can come later.

## 9. Risks and how each one gets tested

| risk | test |
| --- | --- |
| `lastIpcObject` has no `at`/`size` in 0.3.2 | probe it first in a scratch `qs -p`. Fallback: `hyprctl clients -j` |
| the overlay eats clicks | `mask: Region {}`, then `memory/vptr.py` clicks and a drag through a cap, the bank and the area of a falling burst on each screen; also Super+drag a floating window under a cap |
| wrong stacking on overlapping floating windows | manual: three overlapping kitty floats, focus each one, check the caps. Known limit in item 2 |
| stale caps after Peek, overview, lock, dock and battery saver | for each: build caps (`season status` + the debug speed `seasonBuildup 4`), trigger, `grim -o` every screen, compare with `season status` |
| capturing a monitorless window | the overlay captures nothing. Only `hyprctl` reads, and no reads while `Hotplug.settling`. Nested Hyprland mirror-unplug repro (the hotplug memory's recipe) with the season ALWAYS |
| fullscreen game | `season status` shows the screen as paused; `top` while a fullscreen game runs; `Perf.gameScreens` |
| LEGACY baseline drifts | the hooks are inactive Loaders while the season is off; `check_skins.sh` stays green. New gallery renders `season-caps`, `season-bank`, `season-frost` and `season-lock` for each skin (QML errors fail the check; no new baseline, so the private repo isn't touched) |
| QML warnings | `qs log` after `pkill qs; qs -d` (via `~/.config/hypr/alchemos-hud.sh`), grep `WARN` and `Failed to load` |
| shader won't compile or render on Arc | the skin check renders `season-burst` offscreen. The Particles fallback is documented |
| CPU budget | `top -b -n 5 -p $(pgrep -x qs)` idle after caps are full, and while 5 kitty windows close within 2 s (`hyprctl dispatch` loop), season ALWAYS, docked |
| the daemon's twinkle keeps the strip busy or blocks events | `alchemos-govee anim twinkle`, then `event lock`/`unlock` during twinkle; the strip has to follow the events. Live test needed docked |
| a qs restart wipes the caps | accepted: state is in memory only. Caps build up again |
| screen sharing shows snow | documented; `season set off` |

**Files** (new = `alc add`):

- New: `Season.qml`, `SeasonWindows.qml`, `SeasonLayer.qml`, `SeasonFrost.qml`,
  `seasons/winter/{manifest.json, SnowOverlay.qml, SnowCap.qml, SnowBank.qml, SnowBurst.qml,
  SnowAmbient.qml, Frost.qml, LockSnow.qml, shaders/snowfall.frag, shaders/snowfall.frag.qsb,
  sounds/snow-soft.wav}`, `tools/seasons/build_shaders.sh`, `tools/skincheck/mocks/Season.qml`,
  `docs/SEASONS.md`.
- Changed: `shell.qml` (the LazyLoader + Variants), `Theme.qml` (defaults), `Settings.qml`
  (SEASONS section), `AppSearch.qml` (one line), `Bar.qml` and `HudFrame.qml` (one hook each),
  `GridBackground.qml` (backdrop hook), `SecurityDoors.qml` + `LockState.qml` (lock hook, `bgKey`),
  `Govee.qml` (`season()`), `tools/skincheck/{pin.py, shell.qml}` (mock and gallery entries),
  `skins/_template/skin.json` (`seasons`, `text.season*`), `docs/SKINS.md`, `~/.github/README.md`
  (a Seasons section), `~/.config/govee/alchemos-govee.py` (twinkle + `season`),
  `~/.config/hypr/alchemos/rules.lua` (one `no_anim` layer rule).
- Not touched: `hyprland.lua`, Orrin, your uncommitted files.

**Commits** (in your style, the repo's noreply identity, no push):

1. Seasons engine: Season + SeasonWindows + empty overlay, settings, IPC, hidden unlock
2. WINTER: caps, falling snow, snowbank (+ shader, skin-check renders)
3. WINTER: ambient snow on the desktop
4. WINTER: frost on the bar and HUD frames, snow on the lock doors and pictures
5. Govee: twinkle while a season is on
6. Docs: SEASONS.md and the SKINS.md hooks, written in full

Each commit that adds a setting or a behaviour also updates its part of the README Seasons section,
because the repo's CLAUDE.md asks for README changes in the same commit.

## Questions before "go"

- **A. Stacking**: is focus order (`focusHistoryID`, floating above tiled, pinned on top) good
  enough for clipping overlapping floating windows? If not, the only real source is a Hyprland
  plugin, and I'd suggest not doing that.
- **B. Lock screen**: falling snow only while the doors move, plus settled snow baked into the
  hyprlock pictures. Is that OK? Snow that falls the whole time you're locked would mean replacing
  hyprlock.
- **C. Drag shake latency**: is a 2 s poll fine (snow falls from the old spot, up to 2 s late), or
  should I also add the `season nudge` call to the drag / resize binds in `binds.lua` for an
  immediate shake?
- **D. Ambient snow**: only on the desktop behind windows (my recommendation, zero cost behind
  windows), or also an "over windows" option (off by default)?
- **E. The phrase**: the first time it unlocks and turns WINTER to ALWAYS, then toggles ALWAYS ↔ OFF.
  And should the public README and SEASONS.md name the phrase, or only say "a hidden phrase in the
  app search"? The skin's word is kept out of the code.
