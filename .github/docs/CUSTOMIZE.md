# Make it yours

[← Back to the README](../README.md)

- [Where each setting lives](#where-each-setting-lives)
- [Control center](#control-center)
- [Themes and custom presets](#themes-and-custom-presets)
- [Theme editor (CRUCIBLE)](#theme-editor-crucible)
- [Cursor recolouring](#cursor-recolouring)
- [kitty and VS Code theme sync](#kitty-and-vs-code-theme-sync)
- [Radial launcher entries](#radial-launcher-entries)
- [Per-monitor roles](#per-monitor-roles)
- [Display profiles](#display-profiles)
- [iPad as an extra screen](#ipad-as-an-extra-screen)
- [Hyprland config (Lua)](#hyprland-config-lua)
- [Govee animations](#govee-animations)
- [Seasons](#seasons)
- [Downloads sorter](#downloads-sorter)
- [Desktop widgets](#desktop-widgets)

---

> **Skins.** How the HUD looks is a skin (`quickshell/skins/<id>/`, see
> [SKINS.md](../../.config/quickshell/docs/SKINS.md)). ALCHEMOS is the default. A hidden LEGACY skin, the
> desktop's first look, is kept in a separate private repo and isn't part of this one. GOUACHE is a light pastel
> skin in flat paint, with a **Dark mode** switch under its themes. Custom presets show in GOUACHE's own version of
> their colours, and ones named by another skin's namer get a GOUACHE name there (COCHINEAL-ALUM is RASPBERRY).
> Names you typed stay, the saved preset doesn't change, and either name works by voice or from a shell.

Nearly everything is a toggle in **Settings** (`Super + ,`). Every Settings value is saved in
`~/.config/quickshell/settings.json` (`Theme.qml` holds the full list with defaults), and any plain
value can also be set from a shell:

```sh
qs ipc call theme set panelOpacity 0.9
qs ipc call theme get orrinVoice
qs ipc call settings open appearance     # open a Settings tab
```

Settings starts short. **◇ ADVANCED** at the foot of its tabs (`advancedSettings`) shows the rest on every page:
saving and deleting presets, the custom colours, the theme editor, effect and battery tuning, combat mode's
details, config files. Saved presets can be picked either way, and nothing hidden is switched off.

## Where each setting lives

| What | Settings tab | File / command |
| --- | --- | --- |
| Theme presets + custom presets | APPEARANCE | `settings.json` → `preset`, `primary`, `secondary`, `background`, `customPresets` |
| Theme editor (tokens, targets, preview, files) | APPEARANCE → ✎ CRUCIBLE | `themeExtras`, `themePreview` · `~/.config/alchemos/themes/*.theme.json` |
| Panel opacity, effects frame rate, clock size | APPEARANCE | `panelOpacity`, `effectsFps`, `reactorScale` |
| Cursor size / opacity / animated busy cursor | APPEARANCE → CURSOR | `cursorSize`, `cursorOpacity`, `cursorAnimated` · `alchemos-cursor/build.sh` |
| Skin editor (wording, signs, surfaces, lettering) | APPEARANCE → ◇ ADVANCED → ✎ FORGE | `quickshell/skins/<id>/skin.json` · `qs ipc call skinedit open\|save\|close\|status` |
| Dark mode (GOUACHE) | APPEARANCE → THEME | `darkMode` |
| Cursor trail (docked only, off by default) | APPEARANCE → CURSOR | `cursorTrail` · look: the skin's `style.trail` |
| Terminal glass (kitty transparency) | APPEARANCE | `terminalGlass` → `kitty/alchemos-theme.conf` |
| Govee mode + animation speed | APPEARANCE → AMBIENT LIGHTS | `govee/config.json` · `alchemos-govee mode / speed / level` |
| Which panels show on which screen | HUD | `showReactor`, `showDiag`, `showMedia`, `hideHudBehindWindows`, `osd` |
| Display layout + profiles | DISPLAY | `quickshell/display-profiles.json`, `ProfileLogic.js` |
| Audio outputs / inputs | AUDIO | PipeWire |
| Headphone EQ (Sony WH-1000XM4), bass | AUDIO → Headphone EQ, Bass | `~/.config/alchemos/eq/sony-wh1000xm4.txt` · `alchemos-eq on\|off\|status\|bass N` |
| Desktop widgets | WIDGETS | `quickshell/widgets.json` · `qs ipc call widgets …` |
| Orrin voice, effect, model, speaker, mic | ORRIN | `orrin*` keys · `orrin/effects.json` |
| Orrin follow-ups (window, over music) | ORRIN | `orrinFollowup` (seconds, 0 = off) · `orrinFollowupMusic` (commands only while music plays; off = no window then) |
| Radial launcher entries | LAUNCHER | `settings.json` → `launcherApps` |
| Idle dim / lock / screen-off / sleep | SYSTEM | `idleDim`, `idleLock`, `idleScreenOff`, `idleSleep` |
| Numpad workspace keys | SYSTEM → KEYBOARD | `numpadWorkspaces` · `qs ipc call binds numpad on\|off\|status` |
| Battery saver | SYSTEM | `autoSaver`, `batteryFps`, `saverNoBlur`, `saverLowRefresh`, `saverStopOrrin` |
| Combat mode | Control center | `game*` keys · `alchemos-game/games.conf` (extra game window classes) |
| Wi-Fi networks and their passwords | NETWORK → WI-FI NETWORKS → CHANGE PASSWORD | NetworkManager's saved profiles · a refused password opens the field again by itself |
| VPN providers | NETWORK → VPN | `alchemos-vpn/providers.json` |
| Downloads sorter | SYSTEM → DOWNLOADS · control center | `~/.config/alchemos/sort.json` over `alchemos-sort/defaults.json` |
| Seasons (once unlocked) | APPEARANCE → SEASONS | `season*` keys · `qs ipc call season …` · `quickshell/seasons/<pack>/` |
| Control center pins, MORE open / shut | right-click in the control center · HUD → RESET CONTROL CENTER | `ccPinned`, `ccMoreOpen` |

## Control center

`Super + C` (or CONTROL in the launcher) opens it on the focused screen. Lock, sleep and the power menu
sit on top as three icon buttons (the name shows on hover). Below them are the **pinned** controls, and
everything else folds into **MORE**, which opens in place and stays as you left it.

- Pinned by default: Wi-Fi, Bluetooth, Mute, Orrin, iPad, VPN (with its provider chips), the volume and
  brightness sliders. In MORE: ambient lights, combat mode, Downloads sorter, skin (once there is a
  choice), screenshot (with its chips), power profiles, and the OPEN links to Settings pages.
- Right-click any control to pin or unpin it; a control in MORE also has a ☆ that pins it. Pinned
  controls keep their order and a new pin goes last. Two-column tiles come first, then the full-width rows.
- A control works the same wherever it sits, and IPC still drives it (`qs ipc call ipad toggle`, `vpn`,
  `sort`, `game`…): the tiles follow the same state either way.
- Saved in `settings.json` as `ccPinned` (pinned ids in order; `null` = the default set in `Theme.qml`)
  and `ccMoreOpen`. Unknown ids are ignored, and a control added later starts in MORE. Ids:
  `wifi bluetooth mute orrin ipad lights combat downloads skin vpn screenshot volume brightness power open`
  (`quickshell/ControlTiles.js`). Settings → HUD → **RESET CONTROL CENTER** puts back the defaults.
- With MORE open on a short screen the panel scrolls instead of running off the bottom. With MORE shut
  and the default pins it stays under 600 px tall (the skin check tests it).

## Themes and custom presets

Six built-in metals, each with its alchemical sign on its tile: **☉ AURUM** (gold, the default),
**☽ ARGENT** (silver), **♂ IRON** (deep red), **♀ VERDIGRIS** (copper-teal), **☿ MERCURY** (cool cyan)
and **♄ LEAD** (violet-grey). Choosing one ignites it: its sign flares across the HUD and the Govee
strip wipes to the new colour. Pick primary and accent swatches to make a **CUSTOM** theme, then give it
a name to save it as a preset (up to 14 characters). Custom presets sit next to the built-ins, show
up in `qs ipc call theme presets`, and the assistant can apply them by name ("set the theme to Midnight").
The glyphs use Noto Sans Symbols / Symbols 2 (`noto-fonts`), which the HUD's mono font lacks.

One theme change ripples out to everything (see [the theme fan-out](HOW-IT-WORKS.md#the-theme-fan-out)):
HUD, Hyprland borders, lock screen pictures, kitty, VS Code, cursor and the Govee strip.

## Theme editor (CRUCIBLE)

Settings → APPEARANCE → **✎ CRUCIBLE** (with ◇ ADVANCED on; FABRICATOR in the LEGACY skin; the name is the skin's `editor.title`)
opens the look in use for editing; a built-in opens as a copy under a new name from the skin's namer.

- **Tokens:** the main, accent and background colours, plus the HUD colours normally derived from them
  (text, body text, labels, hints, panel fill), each with its own picker (saturation / value square, hue
  strip, hex field). A derived token stays derived until you set it; RESET puts it back. GLOW scales the halo.
- **From base colour:** pick one colour and apply a complementary, triad or analogous scheme.
- **Contrast:** text, body text and labels against the background (and text against the panel fill) show
  their WCAG ratio, with a warning under 4.5:1. It never blocks a save.
- **Targets** (folded): overrides for the Govee strip (the colours sent instead of the theme's), kitty
  (foreground, background, cursor and the 16 ANSI colours, which VS Code's terminal shares), the cursor,
  the lock screen and VS Code (background, foreground, syntax colours). Anything left empty is derived as before.
- **PREVIEW** applies the draft everywhere (one ignite, one Govee wipe, one cursor build) and starts a 15 s
  KEEP / REVERT countdown, like a display change; no answer reverts. While it counts down, edits go out live
  (kitty, Hyprland, VS Code at most 10 times a second, the strip once a drag settles, the cursor on KEEP / SAVE)
  and restart the countdown. If the HUD stops mid-preview, the previous look comes back at the next start.
- **SAVE** stores a custom preset (an edited custom preset keeps its name; a new name saves a new one).
  Undo / redo cover the whole session. Presets saved before the editor existed load unchanged.
- **EXPORT / IMPORT:** `~/.config/alchemos/themes/<name>.theme.json`. Import validates the file (schema,
  version, every colour) and rejects a bad one with a toast.

```json
{ "schema": "alchemos-theme", "version": 1, "name": "AURUM", "glyph": "☉",
  "colors": { "primary": "#ffc04a", "secondary": "#ff8f3a", "background": "#0b0803", "dim": "#c9a86a" },
  "glow": 1.2,
  "targets": { "govee": { "primary": "#ffa020" }, "kitty": { "palette": ["", "#ff5555"] },
               "cursor": { "color": "#ffd27a" }, "hyprlock": { "muted": "#a08860" }, "vscode": { "comments": "#7a6a50" } } }
```

`colors` takes `text`, `textSoft`, `dim`, `faint` and `deep` besides the base three; kitty's `palette` is up to
16 entries, `""` = derived. In `settings.json` the same fields sit flat on each `customPresets` entry
(`tokens`, `glow`, `targets`), and the look in use keeps them in `themeExtras`.

## Cursor recolouring

`~/.config/alchemos-cursor/build.sh <rrggbb> [animated|static] [24|32|48] [20-90]` renders the SVG
templates in `src/` (`{{ACCENT}}`, `{{FILL_ALPHA}}`) into `~/.local/share/icons/ALCHEMOS`: an
XCursor theme in three sizes plus a hyprcursor theme, with a turning-sigil busy cursor.
`src/cursors.txt` lists every cursor's hotspot and aliases so nothing falls back to Adwaita. Builds
are cached per colour (about 1 s cold, 0.15 s cached).

`Theme.qml` rebuilds it 600 ms after the accent or a CURSOR setting changes. `build.sh` keeps
Hyprland's `env` lines, gsettings, GTK 3/4, xsettingsd, KDE and Xresources pointed at it, and
nudges GTK apps (Zen) to reload by briefly switching to an alias theme. XWayland apps (Steam,
Spotify) pick up a new colour on restart. A skin can bring its own art (`cursor` in its `skin.json`): ALCHEMOS
replaces the busy cursors, GOUACHE the whole set.

**Cursor trail** (`Trail.qml`, `CursorTrail.qml`): a short brush stroke behind the cursor in every skin. Only while
docked, and off on battery saver, in combat mode, while locked and under a fullscreen window. It reads the cursor
40 times a second while it moves and 8 while it rests, and draws nothing at rest.

## kitty and VS Code theme sync

- **kitty:** the HUD writes `~/.config/kitty/alchemos-theme.conf` (16 ANSI colours tuned for contrast
  against the theme background, plus opacity from TERMINAL GLASS) and sends `SIGUSR1` to every kitty
  so open windows recolour live. `kitty.conf` just does `include alchemos-theme.conf`.
- **VS Code:** `alchemos-code-theme` merges `workbench.colorCustomizations` and the token colour keys
  into `~/.config/Code/User/settings.json` with `jq`, leaving every other setting alone. VS Code
  watches the file, so windows recolour without a reload. The terminal uses the same palette as
  kitty. The repo's clean filter (`alchemos-code-settings-clean`) strips those keys on commit.

## Radial launcher entries

Settings → LAUNCHER edits the ring: up to 16 apps (8 branches). Apps fill the ring in pairs: the
first of each pair sits by the core and carries the **branch** label (AI, NET, MEDIA…), the second
flows out from it. Each entry is:

```json
{ "id": "my-app", "name": "OBSIDIAN", "icon": "", "exec": "obsidian", "desktopId": "obsidian", "group": "NOTES" }
```

`desktopId` launches through the desktop entry (and borrows its icon); `exec` is a shell command
run through Hyprland (`~` works); `@control` and `@lock` are built-in actions. **RESET TO DEFAULTS**
reseeds from `LauncherApps.qml`.

## Per-monitor roles

`Roles.qml` gives each screen a job by position, never by port name:

| Setup | main | diag | media |
| --- | --- | --- | --- |
| Laptop only | laptop: clock, workspaces 1–5 | none | none |
| Docked | leftmost external: alchemical-circle clock, 1–3 | next external: diagnostics wall, 4–6 | laptop: audio deck, 7–9 |

Settings → HUD turns each panel on or off and hides panels on screens with open windows. Widgets
and Orrin use the same role names ("show a clock on the second monitor"), so undocking moves
everything to the laptop and docking puts it back.

## Display profiles

What's plugged in picks a profile; each keeps its own arrangement, layout mode
(`extend | mirror | external | laptop`), Orrin, Govee, battery saver settings and theme:

| Profile | When | Gets | Theme |
| --- | --- | --- | --- |
| HOME DESK | the dock and both desk monitors | extend, three roles, Orrin on, strip on | follow |
| LAPTOP ONLY | no external monitor | Orrin off, strip off, battery saver | follow |
| anything else | keyed by the monitors' descriptions (e.g. a TV) | starts as extend; keeps what you save | follow |

**Theme** is `follow` (the one global theme from APPEARANCE) or a preset that profile always shows.
Pick it in Settings → DISPLAY → **DISPLAY THEME** (FOLLOW or a preset chip), by voice ("use argent on
the laptop", "the desk should follow the theme") or with
`qs ipc call profiles theme 'set argent laptop'` / `'set follow desk'` / `'get tv'` (one quoted
argument). The name is looked up in the skin in use, so aliases (SOLAR = AURUM) and custom presets
work; a preset the skin doesn't have falls back to follow and logs one line. A switch applies it once,
after the screens have settled and the profile's own Hyprland reload has landed (a theme never reloads
Hyprland), with a short tint instead of the ignite, and no animation at all in combat mode (the
ATHANOR) or on battery saver. Picking a preset in APPEARANCE while such a profile is active updates
that profile (APPEARANCE says so: "◆ HOME DESK IS BOUND TO AURUM"); RESET PROFILE puts it back to follow.

Switching happens on Hyprland's `monitoradded` / `monitorremoved` (debounced 2.5 s) and after
resume. Settings → DISPLAY: **APPLY + KEEP**, **SAVE CURRENT AS THIS PROFILE**, **RESET PROFILE**.
`~/.config/hypr/alchemos/display-profile.lua` is generated from the active profile (a list of
`hl.monitor` specs that `alchemos/monitors.lua` applies last). Hyprland doesn't watch that file, so
only the HUD decides when to reload, through its 20 s reload-loop guard. From a shell:
`qs ipc call profiles status | recheck | theme '…'`.

## iPad as an extra screen

The **IPAD** tile in the control center (`Super + C`), `qs ipc call ipad on | off | toggle | status`
or `alchemos-ipad on | off | toggle | status` add a
headless Hyprland output **IPAD** and streams it with Sunshine to the Moonlight app on an iPad (set up
for an iPad Air 11-inch: 2360x1640 at scale 1.6 = 1475x1025 logical; set Moonlight's resolution to
2360x1640, or 1640x2360 in portrait). It's capture-only on that output (`capture = wlr`, no portal) with VAAPI
encoding, and Sunshine's web UI answers on this machine only. IPAD gets workspace 10 (`Super + 0`),
a screen role keyed `name:IPAD` (AUTO = nothing; `qs ipc call roles set ipad clock`), and it isn't
part of any display profile or layout mode: it never counts as "docked". Turning it off removes the
output (its windows go to another screen through the settle gate), stops Sunshine, the hotspot and
tailscaled. Suspend turns it off.

- **Moonlight disconnects** (the iPad sleeps, the Wi-Fi drops, the app closes; `alchemos-ipad` follows
  Sunshine's `CLIENT CONNECTED / DISCONNECTED` log lines): after `disconnect_grace_s` (10 s) IPAD's
  workspaces with windows move to the laptop screen (else the first real screen) through the HUD's
  settle gate (`qs ipc call hotplug park IPAD`, logged under `alchemos-hud`). The output and Sunshine
  keep running. Workspace 10's rule is switched off meanwhile (Lua global `alchemos_ws10`, kept off
  across a reload), so `Super + 0` always reaches workspace 10 on a screen you can see. When the iPad
  reconnects, the workspaces that came from IPAD (and 10) move back. The tile and the bar say
  `DISCONNECTED` until then. This also covers a start where no client ever connects. After
  `idle_off_min` (10) minutes with no client the screen turns itself off, with a short card
  ("iPad screen off"). Both settings live in `~/.config/alchemos-ipad/config.json` (`idle_off_min: 0` =
  never). Sunshine's log level must stay `info` or `debug` for this.

| Path | When | Moonlight connects to |
| --- | --- | --- |
| **LAN** | the default gateway is a home router (the Govee gate's `home_gateways`) | the laptop's LAN address |
| **LINK** | elsewhere, Wi-Fi on a channel that can host an access point | hotspot `ALCHEMOS-LINK`, `10.42.77.1` |
| **LINK · 2.4G** | elsewhere, Wi-Fi on a channel that can't host one (DFS, "No IR", 6 GHz) | the same, after moving the connection to 2.4 GHz |
| **TAILNET** | the hotspot can't start | the laptop's Tailscale address (usually relayed on eduroam) |

- The Wi-Fi card (AX211) runs a station and an AP on **one** channel. The hotspot only uses a
  channel the phy lets it start on its own: 2.4 GHz or 5 GHz 149–165 with no "No IR", radar or
  disabled flag in `iw phy`. 6 GHz, DFS and "No IR" channels (5 GHz 36–48 here) go to the 2.4 GHz
  move, then Tailscale. The 2.4 GHz move is an in-memory NetworkManager
  change recorded in `~/.local/state/alchemos-ipad/band.json` and undone on off, suspend, logout and
  after a crash (the HUD runs `alchemos-ipad cleanup --stale` at login).
- On LINK Sunshine's bitrate is capped (`link_max_bitrate_kbps`, 20 Mbps), since the radio is shared.
- Firewall: Sunshine's ports are open only on `ap0` and `tailscale0` (ufw rules) and, while the
  screen is on over LAN, on the home subnet (runtime rules in their own iptables chain
  `ALCHEMOS-IPAD`, jumped to first from INPUT; gone on reboot, put back within 30 s if a
  `ufw reload` drops them; a NetworkManager dispatcher closes them if the network changes). Never on any other Wi-Fi.
- Orrin / Selene: "use the iPad as a screen", "turn off the iPad screen", "is the iPad screen on?"
  (tool `ipad_screen`), and the iPad as a screen-role target: "put the clock on the iPad".
- The tile and the bar show how it's connected (`IPAD · LAN`, `LINK`, `LINK · 2.4G`, `TAILNET`) and
  the address to give Moonlight.
- Failures are short. Each gets a code and a one-line summary from `~/.config/alchemos-ipad/failures.json`
  ("iPad screen: couldn't start the hotspot", "… Tailscale needs operator rights", "… no network path
  (hotspot, Tailscale failed)"). The tile shows `FAILED · no hotspot` in red. A card (title + that line)
  has a **Details** button that opens `alchemos-ipad last-error` in kitty: the code, a suggested fix
  and the raw error. Orrin says only the summary, and the bar shows nothing extra. The raw error is
  kept in the journal (`journalctl --user -u alchemos-ipad`), in `~/.local/state/alchemos-ipad/last-error.json`
  and in `alchemos-ipad status --verbose`, never on the HUD.
- **Settings → DISPLAY** always shows IPAD, marked in the skin's second colour (greyed and `IPAD · OFF`
  while it's off, with a TURN ON button; edits made then are saved for the next start): drag it to any
  side of a screen (it snaps, never overlapping), and pick its resolution (2360x1640, 1770x1230,
  1180x820), orientation (landscape / portrait, a portrait mode rather than a rotation) and scale
  (only those giving whole pixels at Hyprland's 1/120 steps: 1, 1.25, 1.6, 2 at 2360x1640). APPLY sets it at once, without the monitors' keep / revert, and
  it never touches the display profile. It's saved per setup (docked / laptop only) in
  `~/.local/state/alchemos-ipad/layout.json` as an anchor screen, a side and an offset, so it follows
  that screen; same from a shell: `alchemos-ipad layout get | set '{"side": "left", …}'`.
- Battery saver keeps IPAD's logical size (windows don't move) at a lower resolution and 30 Hz:
  2360x1640 at 1.6 → 1770x1230 at 1.2 (portrait 1230x1770), at 2 → 1770x1230 at 1.5.
  `saver_scale` in `~/.config/alchemos-ipad/config.json` is a scale or a list tried in order (default
  `[1.5, 1.2]`: the first below the screen's scale that keeps whole pixels); `saver_refresh` the Hz;
  `saver_scale: 1` for the lightest (1475x1025 at 1).
- On a screen narrower than 1500 logical px (the iPad) the bar is compact: the clock without seconds,
  the status items by priority (Orrin, battery, Wi-Fi, VPN, mic first) while they fit beside the
  clock, the rest behind one `+N` mark (click: the control center). Skin tokens `barCompactBelow`,
  `barCompactClock`, `barPriority` (`quickshell/docs/SKINS.md`). Wider bars are unchanged.
- Root work goes through `/usr/local/bin/alchemos-ipad-net`, whose fixed subcommands sudoers allows
  without a password. Install the system half with `fish ~/.config/hypr/ipad-install.fish`
  (`… uninstall` removes it). Pair once: Moonlight → **+** → the address above → it shows a PIN →
  `alchemos-ipad pin <PIN>`. Tailscale login, once: `alchemos-ipad tailnet-login`.

## Hyprland config (Lua)

Hyprland 0.56 reads `~/.config/hypr/hyprland.lua`, which only loads the modules in
`~/.config/hypr/alchemos/`:

| Module | What's in it |
| --- | --- |
| `monitors.lua` | desk monitors by `desc:`, workspace homes (1–3 left, 4–6 middle, 7–9 laptop), workspace 10 on the iPad screen (rule handle in the Lua global `alchemos_ws10`, off while the iPad is disconnected), then the HUD's `display-profile.lua` |
| `theme.lua` | cursor env (rewritten by `alchemos-cursor/build.sh`) and the start-up border / shadow / background colours |
| `looks.lua` | gaps, blur, shadows, animations, dwindle, input, misc (`anr_missed_pings`, lock restore) |
| `binds.lua` | every keybind. The numpad workspace binds keep their handles in the Lua global `alchemos_numpad`; `alchemos_numpad.set("pref"\|"combat", bool)` switches them live (from `Numpad.qml` and `alchemos-game`), and a reload rereads both from `settings.json` and the combat state file |
| `rules.lua` | window rules (no app maximize, Spotify on `special:music`) and the doors' layer rule |
| `peek.lua` | Super + D: moves the workspace's windows to `special:peek<id>` and back. Those workspaces are the only state, so reloads and HUD restarts can't lose windows; `quickshell/Peek.qml` brings them back on lock, dock change, a new window there, and HUD start (`qs ipc call peek status`) |
| `autostart.lua` | `QT_QPA_PLATFORM` and what starts once at login (`hl.on("hyprland.start")`) |

**Edit the modules in place.** Saving one makes Hyprland reload by itself. Never ship or unpack a
`hyprland.lua` from a zip over this setup: it replaces the loader, and the HUD-written
`alchemos/display-profile.lua` and the module split go with it. New binds go in `binds.lua`
(`bind("D", peek.toggle)` is Peek, a Lua function from `peek.lua`). Scripts that add autostart lines append an
`hl.on("hyprland.start", …)` block to `autostart.lua` (see `govee/install.fish`).

Runtime changes are Lua too; `hyprctl keyword` and the old `dispatch exec …` syntax are gone:

```sh
hyprctl eval 'hl.config({ decoration = { blur = { enabled = false } } })'   # an option
hyprctl eval 'hl.monitor({ output = "eDP-1", mode = "1920x1200@48", position = "0x0", scale = 1 })'
hyprctl dispatch 'hl.dsp.exec_cmd("kitty")'                                   # = hl.dispatch(…)
hyprctl dispatch 'hl.dsp.focus({ workspace = 3 })'
hyprctl getoption decoration:blur:enabled                                     # unchanged
```

`hyprctl reload` still throws runtime changes away and sends `configreloaded`, which is when the
HUD re-pushes the theme, battery saver and the layout mode, and `alchemos-game` its combat settings.
In QML, `quickshell/Hypr.js` builds these strings (`Hypr.config`, `Hypr.monitors`, `Hypr.exec`, …);
`hypr/alchemos-dpms.sh on|off` turns screens on and off under either config format.

The Lua API stubs are in `/usr/share/hypr/stubs`; `hypr/.luarc.json` points the Lua language server
at them, so VS Code (with the `sumneko.lua` extension) completes `hl.*` in `~/.config/hypr`.

## Govee animations

`alchemos-govee` drives an H618C strip over the LAN, per segment (15 segments at up to 30 fps through
the DreamView "razer" stream):

- **Modes:** `auto` (theme colour, switching to a music spectrum from cava while audio plays),
  `music`, `theme`, `manual`, `off`. In combat mode music sync pauses (game audio isn't music): the
  strip eases to the theme glow and picks the music back up when the game ends.
- **Music styles** (Settings → APPEARANCE → AMBIENT LIGHTS, or `alchemos-govee music-style`):
  `reactive` (default) = the spectrum bars plus accent-colour layers: a ripple runs down the strip on
  each kick, hi-hats spark single segments at the far end, a drop or chorus sends one wave out from the
  middle, and loud parts lean the whole strip toward the accent; `spectrum` = the bars only;
  `pulse` = the whole strip breathes with the bass, with the same accent layers on top.
  `alchemos-govee music-accent 0-1` sets their strength. Strobe guards: beats ≥ 0.18 s apart, drop
  waves ≥ 6 s apart, nothing from silence or a stalled cava (`tests/test_music_fx.py`).
- **Events:** boot, login, lock, unlock, logout, shutdown, sleep, wake, plus `alert` (a widget timer
  finished) and `listen` (Orrin heard the wake word).
- **Tuning** in `govee/config.json`: `idle_level`, `music_floor`, `music_gain`, `gamma`,
  `white_balance`, `segment_fps`, `anim_speed`, `require_docked`, `silence_seconds`, `music_style`,
  `music_accent`.
- **Colour overrides** for hues LEDs render badly: `alchemos-govee override "#ff5a4d" "#ff2000"`.
- **Seasons:** while a season with lights is on (Settings → APPEARANCE → SEASONS → Season lights), the
  HUD runs `alchemos-govee season twinkle`: in `theme` mode (and `auto` with no music playing), a few
  segments at a time sparkle white over the theme colour at 10 fps. Not while locked, asleep, parked
  or in combat mode. The state is in `$XDG_RUNTIME_DIR/alchemos-govee/season` (`season off` removes
  it); `alchemos-govee anim twinkle` plays 4 s of it.
- Test an animation with `alchemos-govee anim unlock`; see the rest with `alchemos-govee` (no args).

## Seasons

An optional layer that runs over whatever skin and theme are in use. It stays hidden until it's
unlocked with a hidden phrase in the app search (`Super + R`) or with `qs ipc call season set …`.
After that, Settings → APPEARANCE → SEASONS has MODE (OFF, the default / AUTO = the pack's own
dates / ALWAYS), the pack, snowfall density, build-up speed, how deep snow gets on windows and in the
snowbank, MOUSE BRUSH, SNOWBALLS, SNOWMAN LIFETIME, BALL MELT, CLEAR SNOW, sounds and lights. Using the phrase
again toggles ALWAYS ↔ OFF. With the mode OFF, nothing of a pack is created: no windows, timers or
polling.

A pack is a folder, `quickshell/seasons/<id>/`, with a `manifest.json` (name, AUTO date ranges, the
effects it has, its look and per-skin variants) and the QML its effects name. `Season.qml` is the
engine, and it knows nothing about any one pack. Effects pause in combat mode, in battery saver,
while locked, while the screens settle after a monitor change, in the overview and during
screenshots, and on any screen with a fullscreen window. `qs ipc call season status` says why.
See `quickshell/docs/SEASONS.md`.

**WINTER** (AUTO: 1 Dec – 10 Mar): snow piles on the top edges of the visible windows, the desktop
widgets and the HUD panels (14 px at 1440p by default, a dusting within ~20 s, most of the way in a few
minutes, with a drifting shape and a lip over each corner). It falls when a window closes and shakes
off when a window moves (up to 2 s late for a mouse drag, which sends no event); a dragged or resized
widget's snow slides off and drips over about a second. A snowbank builds along the bottom of each
screen from the desktop snowfall and everything that falls (up to 40 px), drawn behind the windows
so it only shows on the empty desktop and in the gaps. The bar and the panels get frost, the lock doors a drift and
falling snow (also in the lock-screen pictures). MOUSE BRUSH: the cursor sweeping through snow pushes
it aside and knocks some loose; the position comes from Hyprland's socket, so the overlay stays
click-through. SNOWBALLS (with the brush): sweep along the snowbank to roll a ball that grows as it
rolls; push a ball into one at least 20 % bigger to stack it; three make a snowman wearing the skin's
hat (a hard push knocks its head off). A fast sweep straight through a ball smashes it into the bank;
through a snowman it breaks the top piece (hat and head first), one a sweep. A loose ball left alone
melts away in about 15 minutes (BALL MELT); a snowman slowly melts over SNOWMAN LIFETIME (1 / 4 / 12 h,
default 4 h, or UNTIL CLEARED): its hat tips, its head sinks, its body sags, then a puddle that fades.
4 loose balls and 2 snowmen a screen, kept per monitor (melt progress included) across HUD restarts in
`~/.local/state/alchemos/seasons.json`. CLEAR SNOW in Settings, the season tile in the control center
(under MORE until pinned), `qs ipc call season clear` or asking Orrin ("clear the snow") melts them all
away in about a second.
Turned off, the snow (and the snowmen) melts away over about 3½ minutes. At most 6 bursts of falling snow
at once; more goes straight into the bank. Full piles cost nothing; measurements in
`quickshell/docs/SEASONS.md`.

## Downloads sorter

`alchemos-sort` keeps `~/Downloads` in order. The user service `alchemos-sort.service` watches the top level
of the folder with inotify (about 0 % CPU while nothing lands) and moves each finished download into a
folder made only when it's needed: `School/<COURSE NNN>/` first (a course code anywhere in the name, any
case, `CS137_a1.pdf`, `MATH 135`, `Lab_CHE102`), then Installers, Disk images, Torrents, Fonts,
`Archives/AlchemOS bundles` (zips of HUD / Orrin files), Documents, Images, Video, Audio, Archives, Code
and Other. Folders it made are removed again once empty; folders you made, dotfiles and symlinks are never
touched, and nothing outside the folder is.

- **Only finished files.** `.part`, `.crdownload`, `.tmp`, `.download` and empty files wait; a file must be
  unchanged for 5 s, open in no process, and at least 2 minutes old (so the browser's "open" still works
  right after a download). Browsers rename a file when it completes; the new name is picked up.
- **Never overwrites, never deletes.** A clash becomes `name (2).ext`. Clean-up goes to the normal Trash
  (`gio trash`), and only on proof: a `.pkg.tar.zst` whose package is installed at the same or a newer
  version, fonts whose every face `fc-list` knows, a zip whose unpacked folder sits beside it, an unpacked
  installer folder whose `install.sh` put a program on `$PATH`. AppImages are offered a move to
  `~/Applications` with a launcher entry. Windows installers, packages that aren't installed and AlchemOS
  bundles are only offered, after 14 days untouched, as **CLEAR LEFTOVERS** in Settings.
- **Undo.** Every action is in `~/.local/state/alchemos/sort.log` (JSONL); `alchemos-sort undo [N]` moves the
  last N batches back and restores what went to the Trash.
- **Commands:** `alchemos-sort run | dry-run | watch | undo [N] | status | pause | resume | clean-installers
  [--leftovers] | find WORDS | config get|set|init`. `qs ipc call sort status | run | pause | resume | undo`.
- **HUD:** Settings → SYSTEM → DOWNLOADS (on / off, pause, installer clean-up, leftovers age, edit rules,
  **SORT EXISTING FILES NOW** shows the dry run first, undo); the **DOWNLOADS** tile in the control center
  pauses it; a toast at most every 10 s ("SORTED · 3 / INTO School/MATH 135", ALCHEMOS "DISTILLED · 3";
  skin.json `text.sort`). Without the HUD it sends a desktop notification if a notification daemon answers.
- **Battery saver** stretches its checks (every 20 s instead of 5 s, rescans every 30 min); it never stops.
- **Orrin / Selene:** "tidy my downloads" (asks first, with the count), "where did that PDF go?",
  "undo the downloads sort", "pause the downloads sorter" (tool `downloads`).
- **Rules** are matched in order, first match wins: `ext` (longest suffix), `name_regex`, `regex` (its groups
  fill `dest`), `content` (`fontzip`, `bundle`), `cleanup`, `leftovers`. Your `~/.config/alchemos/sort.json`
  overrides any key (EDIT RULES creates it with a copy of the rules).

## SD card to iPhone

Photos from a camera's SD card: copied to the computer, looked through, and the good ones sent to an iPhone over the
local network, with [LocalSend](https://localsend.org) on the phone and `localgo` here (`paru -S --needed localgo-bin`).

- **Backup:** when a card goes in, what's new on it is copied to `~/Pictures/Camera/<date taken>/` (photos and
  videos). Each copy is read back and compared before it gets its name; nothing is overwritten (`A (2).JPG`) or ever
  deleted. It checks for room first (2 GB stay free), waits on battery below 20 % and goes on where it was after an
  interruption. Then the picker says "All … backed up · safe to eject". Toggle: AUTO BACKUP in the picker or
  Settings → SYSTEM → PHOTOS. A photo removed in another program is copied again while it's still on the card; one
  deleted in the picker isn't.
- **The picker:** search for **Photos** like any app (`Super + R`, or type while the radial launcher is open; "pictures",
  "camera" and "gallery" find it too), use the "Card detected" notification or `qs ipc call sd open`; it works without a
  card too. Tabs: LIBRARY (everything), SD CARD,
  FAVOURITES, and one per album.
- **Look:** click or `Enter` opens a photo large, `←` `→` browse, `Esc` goes back; `Space` or PLAY opens a video in the
  default player. `R` / `Shift + R` turn it.
- **Favourites:** the star on a photo or `F`. They're also in `~/Pictures/Camera/Favorites` as copies that take no extra
  space (btrfs reflinks; hard links on other disks). Removing the star removes only that entry.
- **Select:** the box on a photo, `Space` or `Ctrl` + click, `Shift` + click for a range, a date's heading for the day,
  `Ctrl + A` for all. Then send, favourite, turn, or move / copy to an album (a folder in `~/Pictures/Camera`, or a path in
  your home folder). UNDO or `Ctrl + Z` puts the last move back. Only the computer's copies are moved or turned.
- **Delete:** DELETE or the `Delete` key moves the computer's copy to the desktop's Trash, with its star and Favorites entry;
  several at once ask first. UNDO or `Ctrl + Z` puts them back with the star, and so does restoring them in Dolphin (without
  the star). Nothing on the card is ever deleted: there the photo shows as DELETED HERE and the backup skips it, also after the
  Trash is emptied; select it under SD CARD and COPY BACK FROM CARD to get it again. The Trash takes up space until it's
  emptied.
- **Turning** changes the orientation tag (JPG) or the track matrix (MOV, MP4), never the picture data or the date. HEIC,
  PNG and RAW can't be turned here.
- **Send:** SEND FAVOURITES sends the ones that weren't sent yet, SEND TO IPHONE the selection; accept on the phone. Closing
  the picker doesn't stop it. Sent ones are marked.
- **IPC:** `qs ipc call sd open | close | send | eject | backup | status` (`send`: like SEND FAVOURITES).
- **Set up once:** `localgo config set alias AlchemOS`, open LocalSend on the phone (Receive tab), then
  `alchemos-sd devices` and `alchemos-sd target set "Phone Name"`. The phone is remembered by its LocalSend
  fingerprint in `~/.config/alchemos/sd.json` (not in this repo).
- **Commands:** `alchemos-sd status | devices | target | mount | unmount [--force] | list [--latest N] | library |
  backup [on|off] | star KEY… | unstar KEY… | move FOLDER KEY… | copy FOLDER KEY… |
  delete KEY… | restore KEY… | undo | rotate left|right|half KEY… |
  send FILE… | send --latest N | send --starred | send --keys KEY… [--dry-run]` (keys: `library --json`).
- **Thumbnails** are kept in `~/.cache/alchemos/sd-thumbs` (at most 300 MB) and wait on battery below 20 %. Which photo is
  which is kept in `~/.local/state/alchemos/sd-library.db`, so a photo moved in Dolphin is still known.
- **The card is never written to.** It is mounted read-only, and refused if something else mounted it
  read-write. Only card readers count; USB sticks are left alone. If your reader isn't recognised, add its
  `lsusb` id to `sd.json`: `"readers": ["05e3:0749"]`.
- **RAW + JPG / HEIC pairs:** only the JPG / HEIC is copied and sent; a RAW on its own is too.
- **LAN only.** It refuses an address that would go through a router or a VPN, and doesn't scan networks
  bigger than a /22 (campus Wi-Fi).

## Headphone EQ

An [AutoEq](https://github.com/jaakkopasanen/AutoEq) correction for the Sony WH-1000XM4 (the oratory1990
over-ear measurement) that applies **only while the XM4 is the output**: laptop speakers, HDMI / the TV, the
Bluetooth room speaker and the iPad never go through it.

- **How:** `alchemos-eq.service` (a user unit started with PipeWire) runs a PipeWire filter-chain (`param_eq`)
  as a WirePlumber *smart filter* aimed at the XM4's A2DP sink. WirePlumber routes a stream through it only
  when the stream is going to the XM4, and never makes it the default output, so the HUD, the volume OSD,
  cava, Govee music sync and Orrin all still see the headphones themselves. While the XM4 is away the EQ
  waits unlinked; nothing about Bluetooth, the codec (AAC with multipoint) or the profile changes, and a
  call profile (HSP / HFP) is never matched.
  On a new machine enable it once: `systemctl --user enable --now alchemos-eq` (it isn't in `alchemos-install`).
- **On / off:** Settings → AUDIO → **Headphone EQ** (on by default; an **EQ** tag next to the output while
  it's in use), `qs ipc call eq status|toggle|on|off`, `alchemos-eq on|off|toggle|status [--json]`, or ask
  Orrin. Switching flips WirePlumber's `filter.smart.disabled` so playback moves without a gap; the choice
  is kept in `~/.local/state/alchemos-eq/state.json`.
- **Bass:** Settings → AUDIO → **Bass**, under the EQ toggle: a low shelf at 105 Hz (Q 0.7) on top of the
  correction, 0 to +10 dB in 1 dB steps, +6 by default. Also `qs ipc call eq bass <dB|+N|-N|reset>` (`eq status`
  includes it), `alchemos-eq bass [N|+N|-N|reset]`, or ask Orrin ("more bass", "bass to 5", "reset bass").
  A change is set live on the running EQ (`pw-cli set-param`), so nothing re-links and Spotify keeps playing;
  it's saved in the same `state.json` (`"bass"`). It's part of the EQ, so it's bypassed while the EQ is off.
  The −6.6 dB preamp still covers it: the summed curve peaks at −0.51 dB (2288 Hz) at any bass setting, and
  at +10 the bass region's own peak is −0.62 dB (44 Hz).
- **Profile:** `~/.config/alchemos/eq/sony-wh1000xm4.txt` (AutoEq's ParametricEQ format; its header names the
  source). The preamp is −6.6 dB, 0.5 dB more than AutoEq's, so the summed curve peaks at −0.5 dB and never
  clips. A new profile takes effect with `systemctl --user restart alchemos-eq` (that pauses Spotify once:
  it pauses whenever its output goes away).
- **Leave the Sony Headphones Connect app's EQ off / flat.** It's stored in the headphones and would stack
  with this correction.
- **Cost:** eleven biquads per channel (ten AutoEq + the bass shelf); see the troubleshooting guide for how to check it.

## Desktop widgets

Projected holograms on any screen, in one of nine slots: no solid cards, just corner brackets,
thin glowing strokes, a fill that fades out at the edges and faint scanlines (`HoloFrame.qml`).
They draw on when they appear and retract when closed; while effects run, a glint travels the edges,
the reticle's ticks turn and the odd micro-flicker passes over them, all from the shared Perf clock.
On battery saver, or wherever effects are paused, they stand still.

Types: clock (any time zone, analog or digital), timer (rings and flashes the lights), stopwatch,
now playing, system stats, sticky note, **agenda** (your main Google Calendar + the Outlook ICS
feed + SE tracker due dates, ◆ Google ◇ Outlook ▲ due, live countdowns), **due** (open tracker rows),
**orrin** (listening / thinking / speaking, the request in hand, background tasks, the last command;
click for the console), **claude usage** (tokens today / this session, Haiku vs Sonnet; Pro plan
limits only when the Claude CLI itself reported them), **weather**, **network** (VPN, Wi-Fi,
throughput), **dj deck** (now playing, the DJ set, its mood and next three, MORE / LESS / START) and
**projects** (in-progress projects from the project tracker by priority, then last worked on: progress,
next step, days to the target date, ⊘ blocked, "idle Nd" after two weeks; the next to-do milestone underneath;
click a row for its repo, the header for the sheet, double-click to refresh). Drag to snap, ◇ to pin above windows, × to close, right-click the empty desktop to
make one. A new type is one QML file in `quickshell/widgets/`.

Data comes to them, never polled: Orrin writes `$XDG_RUNTIME_DIR/orrin/status.json` when
something changes, and `orrin feed` (only while an agenda / due / weather widget is up) writes
`~/.local/share/orrin/feed/{agenda,weather}.json`: calendars every 3 min, the tracker every 15,
weather every 30, and at once after Orrin edits the calendar or tracker. No Claude calls.
The projects widget reads `~/.cache/alchemos/projects.json`; `ProjectsFeed.qml` runs `alchemos-projects refresh`
every 15 min while docked and not in battery saver (with or without the widget, so Orrin's answers stay current).
A failed refresh keeps the last good data and the card's header shows STALE.
