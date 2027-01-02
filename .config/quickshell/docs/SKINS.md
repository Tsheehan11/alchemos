# Skins

A skin changes how the HUD looks, never what it does. Every feature, keybind, IPC call, setting and
assistant tool lives in the main tree and works in every skin. A skin is a folder:

```
~/.config/quickshell/skins/<id>/
    skin.json          everything the skin says (all keys optional)
    *.qml              optional component overrides named in skin.json
    cursor/            optional busy-cursor templates
    baseline/          optional reference renders the skin check compares against
```

Anything a skin leaves out comes from the **base**: today's hologram look (`Skin.qml` `base`,
`Style.qml`) with neutral wording. So a skin that ships only `skin.json` is still a complete, working
desktop, and a feature added to the main tree shows up in every skin without touching any skin.

Installed now:

| id | where | |
| --- | --- | --- |
| `alchemos` | this repo | the default: metals, ORRIN / SELENE, engraved look |
| `legacy` | private repo `Tsheehan11/alchemos-legacy`, cloned into `skins/legacy` (ignored here) | STARK OS. `"hidden": true` |
| `gouache` | this repo | a light pastel skin in flat paint: a brushed ring clock, misty ridges, icons as loose prints (`paint.js` holds its brush) |
| `_template` | this repo | never listed (a leading `_`); copy it to start a skin |

## Make a skin

1. `cp -r ~/.config/quickshell/skins/_template ~/.config/quickshell/skins/nebula` and set `"id"` and `"label"`.
2. Fill in what you want to change. `_template/skin.json` lists every key with a note (`"//…"` keys are notes).
3. Switch to it: `qs ipc call skin set nebula`, or Settings → APPEARANCE → SKIN (shown once there is a choice).
4. Run the check: `~/.config/quickshell/tools/skincheck/check_skins.sh` (also part of `check_all.sh`
   and the pre-commit hook). It renders the skin's clock, lock scene, transition, the shared
   primitives and the HUD's own windows (background still and live, bar, launcher in two presets,
   carousel, OSD, control center with MORE shut, open and a custom pin set) offscreen and fails on any QML error or a missing file.
   `SKINCHECK_KEEP=<dir>` keeps the PNGs. The windows render as plain Items with fixed state:
   `tools/skincheck/pin.py` rewrites them in the check's temp copy (`PanelWindow` → `WinStub`,
   Hyprland and the state singletons → `mocks/`, `Math.random()` → a fixed value per call site,
   endless spins stopped), so a baseline only changes when the look does.

## Edit a skin in the HUD

Settings → APPEARANCE → **✎ FORGE** (with ◇ ADVANCED on; the skin's `skinEditor.title`, GOUACHE: STUDIO) edits the skin in use without touching
JSON: its name, the HUD's main wording, the personas' names, signs and colours, the ring / seal / corner /
divider signs, the surface tokens (frame, texture, gauges, numerals, metal rule, small caps, glow, surface,
grain, heading size) and four font roles. Every field shows what the skin sets, or the base's value when it
sets nothing; RESET takes the key back out of the file.

- **LIVE** (on at first) shows each change across the whole HUD at once, before anything is saved
  (`Skin.preview`). BACK (DISCARD CHANGES once something changed) puts the saved skin back; a HUD restart drops
  an unsaved draft too. hyprlock's own words follow at SAVE.
- A skin the editor didn't make (`alchemos`, the private `legacy`, one written by hand, the base) opens as a **copy**: SAVE AS NEW
  SKIN makes `skins/<folder>/` with the origin's files (component QML, icons, cursor; never its `.git` or
  `baseline/`), marks it `"user": true, "from": "<origin>"`, and switches to it keeping the colours and voices in
  use. The repo's own skin files never change; the new folder is yours (untracked, like any skin added by hand).
- A skin the editor made (`"user": true`) is edited in place: SAVE rewrites its `skin.json` (atomically, a temp
  file then a move), REVERT goes back to the last save. Keys the page doesn't show (presets, components, icons,
  `text.combat` / `sort` / `sd`, the `//` notes) are kept as they are.
- Undo / redo per gesture, like the theme editor. `qs ipc call skinedit open | close | save | status`.

State: `SkinEdit.qml`; rules (fields, cleaning, the folder name, the file's layout): `SkinLogic.js`, run by
the skin check (`skinedit`), which also renders the page (`skin-editor`) and the bar under a live draft
(`skin-editor-live`).

## What a skin provides

| key | what | read by |
| --- | --- | --- |
| `label`, `hidden` | name on the SKIN row; listed only after unlocking | `Skin.listed` |
| `osName` | what the assistant calls the desktop ("AlchemOS") | `orrin/core/persona.py` |
| `presets`, `aliases` | built-in colour presets (`name`, `glyph`, `primary`, `secondary`, `background`) and other names for them | `Theme`, Orrin `set_theme` |
| `personas` | display `name` / `call` / `dotted` / `glyph` / `idle` / `starting` / `accent` for `orrin` and `selene` (ids, wake words and voices stay; a skin keyed by the pre-AlchemOS ids `jarvis` / `friday` reads the same, here and in `voices` / `voiceRouting`) | `OrrinState`, `persona.py` |
| `text` | the HUD's wording (`host`: the diagnostics wall's user@host name; the bar's corner sign shows the active preset's sign, else `mark`, and its name): bar, panel titles, lock / unlock / power-down messages (`{name}` = the greeting name), power menu title, hyprlock title, denied text, placeholder (`lockPrompt`) and fingerprint lines (`fprintReady`, `fprintPresent`), lock glyph, bar mark, transition title | everywhere via `Skin.text` |
| `text.combat` | combat (gaming) mode's wording, merged key by key over the base's (LEGACY's words): the toast (`toastOn`, `toastOff`, sub-lines `subOff` `subBattery` `subPower` `subEffects` `subSilent` `subIdle`), the bar's marker (`bar`, `barBattery`), the control center tile (`tile`, `tileOn`), the telemetry wall (`header` with `{screen}`, `session`, `cpu` with `{n}`, `heat`, `throttle`, `steady`, `gpu`, `gpuTemp`, `gpuThrottled`, `ram`, `ramShared`, `fans`, `noFans`, `power`, `disk` with `{disk}`). ALCHEMOS calls it the ATHANOR. Icons: `style.icons` `combatOn` / `combatOff` (toast badge, bar marker; none = the Nerd-font crosshairs / gamepad). Engraved skins also get astrolabe gauges for the CPU / iGPU load on the wall (still, never animated) | `GameToast.qml`, `Bar.qml`, `ControlCenter.qml`, `CombatTelemetry.qml` via `Skin.combat` / `Skin.combatText(key, fields)` |
| `text.sort` | the Downloads sorter's wording, merged key by key over the base's: the toast (`toast` with `{n}`, `into` with `{dest}`, `intoMany` with `{n}` `{dest}` `{more}`, `trashed`, `trashedTitle`) and the control center tile (`tile`, `tileOn`, `tilePaused`, `today`). ALCHEMOS distils ("DISTILLED · 3") | `Sort.qml`, `ControlCenter.qml` via `Skin.sortText(key, fields)` |
| `text.sd` | the photo picker's wording, merged key by key over the base's (every key is in `_template/skin.json`): the card's notification (`found`, `foundBackup`, `open`), the picker (`title` with `{label}`, the tabs `tabLibrary` / `tabCard` / `tabFav`, `starred`, `hint`, `hintBig`, the buttons), what an action did (`moved`, `copied`, `turned`, `deleted`, `undone`), a backup's steps (`backingUp`, `safe`, `backupFailed` …), a send's (`looking`, `waiting`, `sending`, `sent`, `failed` …), the empty states, the toast's title (`toast`). ALCHEMOS: THE PLATES, THE CHOSEN; LEGACY: OPTICAL ARCHIVE, FLAGGED | `Sd.qml`, `SdPicker.qml` via `Skin.sdText(key, fields)` |
| `glyphs` | `ring`: signs round the clock, lock seal and transition (any count, `[]` = bare); `sun`: the seal's centre; `own: true`: a custom preset's sign this skin doesn't have (not in `ring` or the namer) shows as its nearest one (`Namer.signOf`). The clock's ring (the preset wheel) also carries the custom presets' signs (`Theme.customSigns`: the 6 most recently saved + the one in use) | default clock / scene / transition |
| `style` | tokens for the shared components (below) | `Style.qml` |
| `components` | `clock`, `scene`, `transition`, `backdrop`, `launcherLook`, `carouselStage`, `carouselPanel`, `notifCard`, `shotEffect`, `plate`: QML files in the skin folder replacing the defaults | `Skin.component(name)` |
| `cursor` | a folder of cursor templates (placeholders as in `alchemos-cursor/src`): any file named as one there replaces it, just `wait.svg` / `progress.svg` or the whole set (`gouache`) | `alchemos-cursor/build.sh` |
| `namer` | how SAVE AS PRESET (and the theme editor) suggests a name and glyph for new colours | Settings, `ThemeEdit` |
| `editor` | the theme editor's wording: `title` (the APPEARANCE button and the page: ALCHEMOS CRUCIBLE, LEGACY FABRICATOR, base THEME EDITOR), section headings, buttons, the keep / revert banner (`confirm`, `revertIn` with `{s}`), `labels` for tokens, targets and their fields (merged key by key over the base's) | `ThemeEditor.qml`, `ThemeConfirm.qml` via `Skin.editor` |
| `skinEditor` | the skin editor's wording: `title` (its button and page: ALCHEMOS FORGE, base SKIN EDITOR), `hint`, the header lines (`editing`, `copyOf` with `{name}`, `copyNote` with `{name}` `{id}`), buttons, `sections` (the page's headings), `labels` (one per field path, as in `SkinLogic.js` FIELDS), merged key by key over the base's | `SkinEditor.qml`, `SkinFieldRow.qml` via `Skin.skinEditor` |
| `seasons` | per season pack, this skin's look over the pack's own: `{ "winter": { "colors": {…}, "params": {…}, "frostStyle": … } }` (colours `#hex` or `theme:<token>`). `text.seasonTitle` / `seasonOn` / `seasonOff`: the OSD when a season turns on or off (`{pack}` = its name). See `docs/SEASONS.md` | `Season.look`, the pack's effects |
| `voices` | default voice / speed / pitch / effect per persona | Theme, Settings |
| `voiceRouting` | what the AUTO effect picks per persona and output: `{ orrin: { headphones, speaker, btSpeaker }, selene: {…} }` (base: SUIT on headphones, HOLOGRAM on any speaker; ALCHEMOS: ORRIN CHAMBER / ALEMBIC / RESONANT, SELENE RESONANT / ALEMBIC / RESONANT) | `orrin/core/effects.py` routing(), Settings hint |

### Style tokens

| token | base | meaning |
| --- | --- | --- |
| `mono` | JetBrainsMono Nerd Font | data, labels, body text |
| `display`, `displayCaps`, `displayScale` | mono, false, 1 | headings: face, small caps, size |
| `fonts` | every role = `mono` (display = `display`) | font roles: `display`, `numeric` (clocks, big numbers), `label` (short caps labels), `body` (running text), `mono` (data), `glyph` (a lone mark; base Noto Sans, the face Qt fell back to), `signs` / `signs2` (featured signs), `field` (hyprlock's password field; base Sans), `prose` (sentences people read: notification bodies; base = `body`). Every Text names one (`tools/fontcheck/fontcheck.py`, part of the skin check); hyprlock's labels take `label` / `numeric` |
| `numerals` | `arabic` | `arabic` · `roman`: workspace seals, launcher keys, carousel numbers (`Style.numeral(n)`); readouts stay Arabic |
| `icons` | `{}` | name → SVG in the skin folder (`SkinIcon.qml`: `currentColor` takes the colour; `{{l1}}`–`{{l3}}` level arcs, `{{fy}}` a fill's top, `{{on}}`, `{{chg}}`). Names: cpu gpu ram temp battery wifi wifi-off bluetooth volume volume-mute mic mic-off vpn bell power ipad combatOn combatOff. Without one, the base's text / glyph stays |
| `barIndicators` | `[]` | extra status icons at the bar's right end, in order: wifi bluetooth volume mic bell (live state: `Indicators.qml`) |
| `barCompactBelow` | `1500` | a bar narrower than this (logical px; the iPad screen) is compact: short clock, status items by priority, the rest behind one "+N" mark. Wider bars are unchanged |
| `barCompactClock` | `{ "h12": "h:mm AP", "h24": "hh:mm" }` | the compact bar's clock formats (Qt date format) |
| `barPriority` | `["orrin", "battery", "wifi", "vpn", "mic", "combat", "ipad", "saver", "volume", "hyprfix", "cpu", "ram", "gpu", "bell", "bluetooth", "peek"]` | which status items a compact bar keeps longest, first to last (unlisted ones last); the left end then drops the preset's name, then the screen's |
| `controlCenter` | `{ "width": 420, "tile": 62, "gap": 10, "section": 16, "icon": 20, "pin": "☆", "fold": ["▸", "▾"] }` | the control center's panel width, tile height, gap between tiles, space between sections, the pin mark on a control in MORE, MORE's fold mark (closed, open); keys left out keep the base value |
| `tabular` | false | the numeric face has proportional figures: `NumText` reserves the widest width so numbers don't shift |
| `frame` | `holo` | `holo` corner brackets · `engraved` double line with notched corners · `painted` flat paint: no metal or cut shadows (`Style.engraved` is true for both plate looks, `Style.painted` only here) |
| `round` | 0 | corner radius of buttons, tiles, rows and fields |
| `tracking` | 1 | multiplies the letter spacing of labels and headings |
| `paper` | false | a skin painted on paper: every preset shows on pale paper, or on a dark ground with Settings → APPEARANCE → Dark mode (`darkMode`), in the same hues (`paper.js`; the saved preset keeps its colours). `Theme.night` tells the two apart, `Style.pot(c)` dims a pastel for the dark one. `SKINCHECK_DARK=1` runs the skin check in dark mode |
| `trail` | `{ "width": 6, "opacity": 0.5 }` | the cursor trail's brush (Settings → APPEARANCE → Cursor trail): px at the cursor, strength 0..1, in the accent |
| `swatches` | `[]` | the colours Settings → APPEARANCE offers for a custom main / accent colour (`[]`: the twelve bright ones) |
| `paints` | `[]` | a painted skin's colours, in order (`Style.paint(i)`): workspaces, control tiles, launcher branches, the bar's foot |
| `texture` | `holo` | `holo` scanlines / grid · `grain` · `none` |
| `grain`, `grainDark` | 0, 0 | grain strength 0..1; `grainDark` applies on very dark presets |
| `glow` | 1 | halo multiplier (times the theme's own `glow`, 1 unless a theme sets it in the editor) |
| `corners` | `[]` | four glyphs for engraved corner notches (TL, TR, BL, BR) |
| `divider` | `""` | glyph at a divider's centre |
| `gauge` | `ring` | `ring` · `astrolabe` |
| `metalRule` | false | a brushed-metal rule beside headings, in the preset's colour |
| `surface` | 0 | 0 glass … 1 stone plate (opacity unchanged) |
| `lockLayout` | `{ title: 290, clock: 16, date: -34, field: -280, prompt: -335, battery: [-30, 20] }` | where hyprlock's words sit on the main screen: y offsets from its centre (up = +); `{ "outside": n }` = n px beyond the lock seal's outer ring (`Style.sealRadius(h) + sealRim`, the default scene's great circle), above (n > 0) or below (n < 0), so they keep clear of it at any screen height. `battery`: [x, y] from the bottom-right corner. Filled into `hyprlock.template.conf`'s `__Y_*__` / `__BATTERY_POS__` by Theme |

Components read `Style.<token>`; nothing outside `Style.qml`, `Skin.qml` and `skins/` names a skin.

### Component overrides

Start from the default (`AlchemCircle.qml`, `VaultScene.qml`, `TransmuteTransition.qml`,
`HoloBackdrop.qml`, `HoloLauncherLook.qml`, `HoloCarouselStage.qml`, `HoloCarouselPanel.qml`, `HoloNotifCard.qml`, `HoloShotEffect.qml`), keep its properties (they're how the HUD drives it), and add `import "../.."` under `import QtQuick` so it can
reach the HUD's singletons. Components are loaded through `Qt.resolvedUrl` inside the shell; never
build a `file://` URL to them (it would load a second copy of every singleton).

**Light skins.** A preset whose background is light (`Theme.light`) turns the derived colours round: text, labels, the
terminal, VS Code and the lock screen's words go toward a dark ink (`Theme.hi`) instead of white. Give such a preset a
`primary` dark enough to read on the background (about 4:1); its tints at low alpha are the pastels. In shared QML use
`Theme.hi` for "as bright as it gets", `Theme.hot(c, f)` for a hovered shade and `Theme.good` for charging.

**plate** (any solid panel; `Engraving.qml` hosts it when the skin has one) gets `fillAlpha`, `ember` (0 = none, more =
wants attention) and `emberColor`, and fills its parent. GOUACHE: `skins/gouache/GouachePlate.qml`.

**backdrop** (the desktop background, hosted by `GridBackground.qml` in a background-layer window)
gets `modelData` (the screen), `t` (seconds off the shared Perf clock, frozen while it shouldn't
animate: windows over it, locked, combat mode, battery saver), `live`, `res` (1, or 0.5 on the laptop
panel and in battery saver: draw textures at that scale, the iGPU's memory is system RAM) and
`activity` (0..1, the assistant at work, else CPU load). Draw anything heavy once into a texture and
only move it with `t`; never run an animation of its own. ALCHEMOS: `skins/alchemos/AlchemBackdrop.qml`.

**launcherLook** (what the Super+Space launcher draws; `Launcher.qml` keeps the keys, the branch
geometry, the spiral open, launching and the hit areas over the nodes) gets `win` (apps, selected,
current, spread, t, visible, branchOf / tierOf / nodeSize / branchCount) and `core` (cx, cy, nx(i),
ny(i): where app i is now) as required properties, and may set `openMs` / `openEasing` (how the spiral
opens) and `opened()` (called as it opens). ALCHEMOS: `skins/alchemos/AlchemLauncherLook.qml`.

**carouselStage** / **carouselPanel** (the Super+Tab carousel; `Overview.qml` keeps the ring geometry,
keys, clicks and the front panel's glow layer): the stage draws the floor and header under the panels
and gets `ov` (ids, n, pos, step, ringR, ringRy, panelW, cx, cy, appear, focusedHere, modelData = the
screen); a panel draws one workspace inside its placed, turned box and gets `ov` and `panel`
(modelData = workspace id, index, front, current, wins, peeked, mon, k), and may set `glowColor`,
`glowBlur`, `glowOpacity`. Put `CarouselWindows { ov; panel }` inside it for the window previews (it
holds the capture-safety rules). ALCHEMOS: `skins/alchemos/AlchemCarousel*.qml`.

**notifCard** (one desktop notification; `Notifications.qml` owns the D-Bus name, the queue, grouping,
timeouts, do-not-disturb and the lock hold, and `NotifPopups.qml` stacks the cards top-right on the
main-role screen) gets `n` (`nid`, `app`, `summary`, `body` in simple markup, `icon`, `image`, `urgency`
low / normal / critical, `actions` [{ id, text }], `count` for a group, `persona` orrin / selene / ""),
`ctl` (`activate(nid)` for a click, `invoke(nid, id)`, `dismiss(nid)`), `closing` (play the exit; the row
goes after the card's `exitMs`), `calm` (battery saver: no glow or blur, short motion) and `animated`
(false in the skin check: the settled look, no looping motion). It sizes its own `implicitHeight`. The
base is the look mako had (LEGACY). ALCHEMOS: `skins/alchemos/AlchemNotifCard.qml`: an engraved plate in
the urgency's metal (low quicksilver, normal the preset's metal, critical molten and breathing), a
medallion whose ring inscribes itself on arrival with ORRIN's ☉ / SELENE's ☽ for their own messages,
and a dissolve on the way out (`assets/dissolve.png` as a threshold mask). The skin check renders
`notifications` and `notifications-calm`.

**shotEffect** (what plays after a screenshot is saved; `Shot.qml` hides the HUD, `alchemos-shot`
captures, then `ShotFlash.qml` hosts this on every monitor the shot covers) gets `box` (this screen's part
of the shot, in its coordinates), `t` (0 → 1), `last` (the capture's JSON), `frame` (`source` + `clip`: the
saved PNG cropped to this screen, to play on a frozen image), `calm` (battery saver) and `main` (the
screen holding most of the shot), and sets `durationMs` and `calmMs` (0 = nothing in battery saver). The
capture is finished before it starts, so nothing it draws can end up in the shot or delay it. Draw with
GPU items (Rectangle, Shape, Image, gradients): a monitor-sized Canvas repaints on the GUI thread and
stalls. The base (LEGACY) is the hologram scan: flash, brackets, scan line, CAPTURED · W×H. ALCHEMOS:
`skins/alchemos/AlchemShotEffect.qml`: the region dims while a transmutation circle inscribes itself
(rim, corner element signs, inscribed circle), a molten-gold (warm presets) or quicksilver (cool) front
sweeps across and fixes the image (coagula), the preset's sign stamps a COAGULATUM seal, then the frozen
image gives way to the live screen; battery saver: the seal alone. The skin check renders `shot-trace`,
`shot-sweep`, `shot-seal` and `shot-calm`.

### Seasons in a skin

A season pack (`quickshell/seasons/<id>/`) draws over every skin. Its manifest can carry a variant per
skin id (`variants.alchemos`, `variants.legacy`); a skin the pack doesn't know can style it from its
own `skin.json` `seasons` entry, which wins over the variant. WINTER's snowman wears the skin's hat:
`hat` in the variant or the skin's `seasons.winter` (`plain`, the default and `_template`'s; `alchemist`,
ALCHEMOS's bent cone with a crescent and a star; `tech`, LEGACY's visor cap with a glowing band and an
antenna light), drawn in the theme's colours by `seasons/winter/SnowmanDeco.qml`, so the private LEGACY
repo needs no file for it. The hooks in the shared components are
inactive Loaders while no season is on, so a skin's renders (and LEGACY's baseline) don't change.
The skin check renders `season-bar`, `season-frames`, `season-overlay`, `season-burst`,
`season-ambient`, `season-lock` and `season-dent` for every skin (the overlay render with two staged
snowmen in the skin's hat), with WINTER forced on (`mocks/Season.qml`).

## How switching works

`cfg.skin` names the skin; the skin in use is read synchronously at start-up (no flicker), the list of
installed skins in the background. A missing skin falls back to `alchemos`, then to the base.
Switching saves the current look under the old skin (`cfg.skinPresets`), puts back the new skin's last
look, plays the new skin's transition, then pushes the theme to Hyprland, hyprlock (the lock pictures
are redrawn, their key includes the skin), kitty, VS Code, Heroic, the cursor and the Govee strip.
The assistant picks up the names on its next turn (a names tag, so its prompt cache stays warm).

`qs ipc call skin get | set <id> | toggle | swap | list` · Orrin `set_skin`. Once there's a second skin to pick (the hidden one after its first unlock:
`Skin.switchable`, the same rule as Settings' SKIN row): the control center's SKIN tile, the power
menu's SWITCH SKIN and Super+Shift+K (`skin swap`, which never unlocks) toggle too.

The transition plays once the incoming skin has landed (`Skin.current` is the new id), with its own
wording (`Skin.textOf(id)`); the skin check switches skins at the end of each run and fails if the
title isn't the incoming skin's. The assistant's reply names the incoming skin too.
