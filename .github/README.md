# AlchemOS

> *Solve et coagula*: dissolve, then bind.

An alchemy-of-metals desktop for **Hyprland** on Arch / CachyOS: a HUD of glowing, etched sigils built
with **Quickshell**, and a local voice assistant that runs everything through **Claude**.

The old alchemists worked in two motions. *Solve*: break a thing down to what it is made of.
*Coagula*: bind it back together, purified. The desktop follows that rule. Every colour, screen,
light and voice can be taken apart and changed, and every piece can drive every other one. Its two
voices are the two great metals of the work. **ORRIN** ☉, the sun and gold: a dry, well-read butler
who answers by default. **SELENE** ☽, the moon and silver: calm, brief and a little cryptic. They are
one assistant (the same brain, tools and memory) with two names, voices and manners. "Hey Orrin" or
"hey Selene" wakes the one you call.

Alchemical-circle clock · six metal themes (☉ Aurum ☽ Argent ♂ Iron ♀ Verdigris ☿ Mercury ♄ Lead) ·
workspace ring · radial app launcher · sealed-vault lock and shutdown animations · diagnostics wall ·
audio deck with visualizer · desktop widgets · Govee ambient lights · VPN switch · combat (gaming) mode ·
a self-sorting Downloads folder · voice control · skins.

> **Skins.** How the HUD looks is a skin (`quickshell/skins/<id>/`, see
> [docs/SKINS.md](../.config/quickshell/docs/SKINS.md)). ALCHEMOS is the default. A hidden LEGACY skin, the
> desktop's first look, is kept in a separate private repo and isn't part of this one.

<table>
  <tr><td colspan="2"><img src="screenshots/desk.png" alt="The desk across three screens in the ALCHEMOS skin with the AURUM preset: the alchemical-circle clock on the left, the diagnostics wall in the middle, the audio deck on the laptop playing a track with its visualizer"></td></tr>
  <tr>
    <td><img src="screenshots/clock.png" alt="The alchemical-circle clock: CPU, RAM, GPU and battery rings around the time, planetary signs on the outer ring"></td>
    <td><img src="screenshots/launcher.png" alt="The radial launcher (Super+Space): app nodes on rings around a central SUMMON CONTROL node"></td>
  </tr>
  <tr>
    <td><img src="screenshots/vault.png" alt="The sealed-vault lock screen: COAGULA above the great seal, the clock and date at its centre, the passphrase field and the fingerprint line below"></td>
    <td><img src="screenshots/orrin.png" alt="ORRIN answering &quot;What's the weather?&quot;, the spoken words lit as they are said"></td>
  </tr>
</table>

---

## Contents

- [Install](#install)
- [Keybinds](#keybinds)
- [Make it yours: customization](#make-it-yours-customization)
- [How the pieces talk: integration](#how-the-pieces-talk-integration)
- [Extend it](#extend-it)
- [The assistant (ORRIN ☉ · SELENE ☽)](#the-assistant-orrin---selene-)
- [Troubleshooting: config, lock screen, fingerprint, lid](#troubleshooting-config-lock-screen-fingerprint-lid)
- [Roadmap](#roadmap)

---

## Install

### Quick install

On a fresh Arch or CachyOS install, as your own user (not root). Download the script, read it, then run it:

```sh
curl -fsSLo alchemos-install.sh https://raw.githubusercontent.com/Tsheehan11/alchemos/main/.local/share/alchemos/install.sh
less alchemos-install.sh && bash alchemos-install.sh
```

It asks before each optional part and before every `sudo` (it prints the exact command first). Running it
again is safe: each step checks first and only does what's missing. Afterwards it's on your PATH as
`alchemos-install` (`~/.local/bin/alchemos-install`).

| Flag | What it does |
| --- | --- |
| `--dry-run` | Prints every action, changes nothing |
| `--yes` | No questions (pacman's included): each part takes its default (below); `sudo` still asks for your password |
| `--only <list>` | Only these components, comma-separated (e.g. `--only monitors` after your first Hyprland login) |
| `--skip <list>` | Everything except these |
| `--no-packages` | Don't install packages (same as `--skip packages`) |
| `--uninstall` | Undo an install made by this script (see below) |
| `--help` | Usage and the component list |

| Component | Default | What it does |
| --- | --- | --- |
| `packages` | on | The packages in [step 1](#1-packages), with `pacman -Syu --needed`; anything not in your repos through paru / yay (it offers to build paru if neither is there) |
| `clone` | always | Bare-clones this repo into `~/.alchemos` and checks it out into your home folder (step 2) |
| `git` | always | Hooks, untracked files hidden, the VS Code filter, the local excludes (step 2) |
| `shell` | always | The `alc` command: fish has it from the repo; `~/.bashrc` / `~/.zshrc` get an alias |
| `templates` | always | Writes each tracked `*.in` file with your home path / user name filled in (step 2) |
| `caches` | always | `fc-cache -f` and the ALCHEMOS cursor theme in the default accent |
| `monitors` | on | Reads `hyprctl monitors` and writes your screens to `monitors.local.lua` (step 3); needs Hyprland running |
| `orrin` | on | The voice assistant ([step 4](#4-orrin)): venvs, wake words, voices, router (about 2.5 GB) |
| `llm` | off | Orrin's local model: llama.cpp + Vulkan and Qwen3.5-9B (about 5.7 GB) |
| `govee` | off | Govee strip sync (`govee/install.fish`, uses sudo) |
| `ipad` | off | The iPad as a screen (`hypr/ipad-install.fish`, uses sudo) |
| `sorter` | on | Enables the Downloads sorter (`alchemos-sort` user service) |
| `gamemode` | off | Feral GameMode (combat mode starts with it) and the `gamemode` group (uses sudo) |
| `vpn` | off | Proton VPN CLI + OpenConnect for `alchemos-vpn` (uses sudo) |
| `fprint` | off | Fingerprint unlock (`hypr/fprint-install.fish`: PAM, faillock, logind; uses sudo). Only offered when a reader is found |

**What it changes.** Files from the repo that were already in your home folder are moved (not overwritten)
to `~/.alchemos-backup-<time>/`, same paths, listed in its `MANIFEST`; files it edits (`~/.bashrc`, GTK cursor
settings, an existing `xdph.conf`) are copied there first. Everything it creates or moves is recorded in
`~/.local/state/alchemos/install.state`; the log is `~/.local/state/alchemos/install.log`. Theme files (kitty,
hyprlock, lock pictures) are written by the HUD the first time it starts.

**Undo.** `alchemos-install --uninstall` removes what the install created (files you changed since are moved to
`~/.alchemos-uninstall-<time>/` instead), puts back everything from the backup and deletes `~/.alchemos`. It only
runs on a home folder the script set up (it needs `install.state`). Packages stay installed, and so does what the
govee / ipad / fprint installers put under `/etc` (`fish ~/.config/hypr/ipad-install.fish uninstall` removes the iPad
part; the govee and fprint parts are removed by hand, see their installers).

**Then:** log out and pick the **Hyprland** session (not "Hyprland (uwsm-managed)"), Super+Space opens the
launcher, Super+comma opens Settings. Something off: `alchemos-rescue status` (works from a TTY too).

### Manual install

The same steps by hand.

### 1. Packages

```
hyprland quickshell hyprlock hypridle xdg-desktop-portal-hyprland polkit-kde-agent cava kitty fuzzel
brightnessctl playerctl jq ttf-jetbrains-mono-nerd noto-fonts networkmanager bluez-utils pipewire
wireplumber pipewire-pulse uv librsvg hyprcursor python python-pillow fish grim slurp satty wl-clipboard git
```

Hyprland 0.56 or newer: the config is Lua (`~/.config/hypr/hyprland.lua`, see
[Hyprland config](#hyprland-config-lua)). hyprlock, hypridle and xdph still use their own `.conf` files (xdph's is written from a template in step 2).

The AlchemOS headings use **Cinzel** (SIL OFL, `~/.local/share/fonts/cinzel/`, in this repo with its
licence; run `fc-cache -f` after cloning) and the alchemical signs use `noto-fonts` (Noto Sans Symbols / Symbols 2).

Optional: `xorg-xcursorgen` (the cursor build falls back to its own `xcursorgen.py`), `proton-vpn-cli` and
`networkmanager-openconnect` (for alchemos-vpn), `gamemode`.

### 2. Clone the dotfiles (bare repo)

The config lives in a **bare git repo** at `~/.alchemos` with `$HOME` as its work tree, driven
through an `alc` command:

```fish
# fish (add the function to ~/.config/fish/config.fish to keep it)
function alc; git --git-dir=$HOME/.alchemos --work-tree=$HOME $argv; end
```
```sh
# bash / zsh
alias alc='git --git-dir=$HOME/.alchemos --work-tree=$HOME'
```

```sh
git clone --bare https://github.com/Tsheehan11/alchemos.git ~/.alchemos
alc config status.showUntrackedFiles no
alc checkout            # move any conflicting files out of the way first
```

Turn on the tracked git hooks (`~/.config/alchemos-hooks/`). The pre-commit hook refuses any commit that
stages `.config/orrin/` files unless every Orrin test suite, the alchemos-ipad suite, the router eval
and the skin check pass (`~/.config/orrin/tools/check_all.sh`, a few minutes; it needs the Orrin venv from step 4):

```sh
alc config core.hooksPath "$HOME/.config/alchemos-hooks"
```

Then wire up the VS Code clean filter (tracked `settings.json` stays free of theme colours) and the
local excludes for files the HUD generates:

```sh
alc config filter.alchemos-code-theme.clean '$HOME/.local/bin/alchemos-code-settings-clean'
alc config filter.alchemos-code-theme.smudge cat
echo '.config/Code/User/settings.json filter=alchemos-code-theme' >> ~/.alchemos/info/attributes
printf '%s\n' .config/hypr/hyprlock.conf '.config/hypr/alchemos-lock-bg-*' .config/hypr/alchemos/display-profile.lua \
  .config/hypr/alchemos/monitors.local.lua .config/kitty/alchemos-theme.conf .config/govee/theme.json \
  .config/quickshell/display-profiles.json .config/quickshell/widgets.json .config/orrin/.venv/ >> ~/.alchemos/info/exclude
```

Some programs don't expand `~` or `$HOME` in their config, so those files are templates (`*.in`) with a
`@HOME@` / `@USER@` placeholder. Write the real file from each (they're ignored, so they never get committed;
`alc ls-files '*.in'` lists them, and the installer fills all of them):

```sh
sed "s|@HOME@|$HOME|g" ~/.config/hypr/xdph.conf.in > ~/.config/hypr/xdph.conf   # the screen-share picker
```

Day to day: `alc status`, `alc add -p …`, `alc commit`, `alc push` (straight to `main`).

### 3. Your hardware

- **Monitors:** `hypr/alchemos/monitors.lua` matches the two desk monitors by model + serial (`leftMon`,
  `midMon`). Your own screens go in `hypr/alchemos/monitors.local.lua` (untracked, git-ignored), which
  replaces that desk block when it's there; `alchemos-install --only monitors` writes it from `hyprctl monitors`,
  or by hand:
  ```lua
  return { monitors = {
      { output = "desc:<make model serial>", mode = "2560x1440@144", position = "0x0", scale = 1, workspaces = { 1, 2, 3 } },
      { output = "eDP-1", mode = "1920x1200@60", position = "2560x0", scale = 1, workspaces = { 4, 5, 6 } },
  } }
  ```
  It's read with `loadfile`, so Hyprland picks it up at the next `hyprctl reload` or login. Screen *roles*
  are worked out by position, so port names don't matter.
- **Display profiles:** the desk is detected in `quickshell/ProfileLogic.js`. Change the dock /
  monitor IDs there, or just use **SAVE CURRENT AS THIS PROFILE** in Settings → DISPLAY.
- **Govee strip:** `alchemos-govee setup` finds the strip on the LAN and saves its IP;
  `alchemos-govee home` remembers your home network. Power hook: `fish ~/.config/govee/install.fish`.
- **Fingerprint / lock PAM:** `fish ~/.config/hypr/fprint-install.fish` (see
  [Troubleshooting](#troubleshooting-config-lock-screen-fingerprint-lid)).

### 4. Orrin

The voice loop needs its venv, the wake words, the voices and the router's embeddings
(`alchemos-install --only orrin` does all of this and checks every download's SHA-256):

```sh
cd ~/.config/orrin && uv venv --python 3.11
uv pip install --python .venv openwakeword==0.6.0 faster-whisper claude-agent-sdk mcp piper-tts kokoro-onnx \
    pedalboard rapidfuzz keyring scipy onnxruntime tokenizers huggingface-hub
```

- **Voices:** Orrin and Selene speak with Pocket TTS (Kyutai, CC-BY-4.0), which needs PyTorch, so it has its
  own venv:
  ```sh
  uv venv --python 3.11 ~/.local/share/orrin/pocket-venv
  uv pip install --python ~/.local/share/orrin/pocket-venv/bin/python pocket-tts==4.0.1 \
      --extra-index-url https://download.pytorch.org/whl/cpu --index-strategy unsafe-best-match
  ```
  Their voice states (`orrin_2.safetensors`, `selene_1.safetensors`) go in `~/.local/share/orrin/voices/pocket/`,
  from the [`orrin-assets-1` release](https://github.com/Tsheehan11/alchemos/releases/tag/orrin-assets-1).
  Fallbacks: Kokoro (`kokoro-v1.0.int8.onnx` + `voices-v1.0.bin` from the kokoro-onnx releases,
  `model-files-v1.0`, in `~/.local/share/orrin/kokoro/`) and piper (`en_GB-alan-medium.onnx` + `.json` from
  rhasspy/piper-voices, in `~/.local/share/orrin/voices/`).
- **Wake words:** "hey Orrin" and "hey Selene" are trained openWakeWord models: `hey_orrin.onnx` / `.json` and
  `hey_selene.onnx` / `.json` from the same release, in `~/.local/share/orrin/wake/` (the `.json` holds the
  threshold and persona). "hey Jarvis" ships with openWakeWord.
- **First-run downloads** (Hugging Face cache): Whisper `base.en`, the router's embedding model (its intent
  vectors are cached in `~/.local/share/orrin/router-minilm.npz`) and Pocket's weights. They download on the
  first start, or ahead of time through the installer.
- **Local model (optional, off by default):** `llama-cpp` + `ggml-vulkan` and `Qwen3.5-9B-Q4_K_M.gguf`
  (unsloth/Qwen3.5-9B-GGUF, about 5.7 GB) in `~/.local/share/llama.cpp/models/`; `orrin-llm.service` runs it
  when Orrin wants it (`alchemos-install --only llm`).

Claude runs on your `claude` CLI login (Pro / Max), no API key. Without it Orrin still does the local commands.

Orrin runs as a systemd user service, `~/.config/systemd/user/orrin.service` (tracked; no
`enable` needed, the HUD starts it through `~/.config/orrin/orrinctl`). After cloning:

```sh
ln -s ~/.config/orrin/orrinctl ~/.local/bin/orrinctl
systemctl --user daemon-reload
```

Log out and back in: Hyprland starts `qs`, `alchemos-govee daemon`, `alchemos-game daemon` and the audio
watcher; the HUD starts Orrin (the service) when docked.

---

## Keybinds

| Keys | Action |
| --- | --- |
| `Super + Space` | Radial launcher (keys `1`–`9`, `0` launch the first ten; type to search) |
| `Super + R` | App search |
| `Super + Tab` | Workspace overview: hologram panels on a 3D ring, live previews |
| `Super + C` | Control center (Wi-Fi, Bluetooth, VPN, lights, ORRIN, combat mode…) |
| `Super + ,` | Settings |
| `Super + P` | Settings → DISPLAY |
| `Super + L` | Lock: the vault seals (its circle inscribes itself, the six signs light) |
| `Super + Escape` / power key | Power menu (shutdown plays a CRT power-off) |
| `Super + Return` | kitty |
| `Super + B` / `Super + E` | Zen browser / Dolphin |
| `Super + M` | Show / hide Spotify (relaunches it if closed) |
| `Super + D` | Peek: hide every window on this workspace to see the desktop; again to bring them back |
| `Super + Shift + R` | fuzzel (plain launcher) |
| `Super + Q` / `F` / `V` | Close / fullscreen / float window |
| `Super + Shift + Q` | Fully quit the focused app (`alchemos-quit`): Steam gets `steam -shutdown`, anything else SIGTERM, then SIGKILL after 3 s. Never touches Quickshell, Hyprland or Orrin |
| `Super + ←↑→↓` | Move focus (`+ Shift`: move window) |
| `Super + 1…9` | Workspace (`+ Shift`: send window there) |
| `Super + 0` | Workspace 10, the iPad screen's own (`+ Shift`: send window there) |
| `Numpad 1…9` | Workspace 1–9, no modifier, NumLock on or off (`+ Shift`: send window there) |
| `Numpad 0` | Workspace 10, the iPad's (`+ Shift`: send window there) |
| `Super + drag` | Left: move window · right: resize |
| `Super + Shift + M` | Exit Hyprland |
| Media / volume / brightness keys | wpctl / playerctl / brightnessctl, with the HUD's pop-up |
| "Hey Orrin…" / "Hey Selene…" | Everything else |

Docked, workspaces 1–3 live on the main monitor, 4–6 on the second and 7–9 on the laptop.

The numpad binds go by keycode, so NumLock doesn't matter; `/ * - + Enter .` stay normal keys. They
pause while combat mode (the ATHANOR) is on, since games use the numpad, and come back when it ends.
Settings → SYSTEM → **NUMPAD WORKSPACES** (or `qs ipc call binds numpad on|off|status`) turns them
off so the numpad types again; it applies live, no Hyprland reload.

---

## Make it yours: customization

Nearly everything is a toggle in **Settings** (`Super + ,`). Every Settings value is saved in
`~/.config/quickshell/settings.json` (`Theme.qml` holds the full list with defaults), and any plain
value can also be set from a shell:

```sh
qs ipc call theme set panelOpacity 0.9
qs ipc call theme get orrinVoice
qs ipc call settings open appearance     # open a Settings tab
```

### Where each setting lives

| What | Settings tab | File / command |
| --- | --- | --- |
| Theme presets + custom presets | APPEARANCE | `settings.json` → `preset`, `primary`, `secondary`, `background`, `customPresets` |
| Theme editor (tokens, targets, preview, files) | APPEARANCE → ✎ CRUCIBLE | `themeExtras`, `themePreview` · `~/.config/alchemos/themes/*.theme.json` |
| Panel opacity, effects frame rate, clock size | APPEARANCE | `panelOpacity`, `effectsFps`, `reactorScale` |
| Cursor size / opacity / animated busy cursor | APPEARANCE → CURSOR | `cursorSize`, `cursorOpacity`, `cursorAnimated` · `alchemos-cursor/build.sh` |
| Terminal glass (kitty transparency) | APPEARANCE | `terminalGlass` → `kitty/alchemos-theme.conf` |
| Govee mode + animation speed | APPEARANCE → AMBIENT LIGHTS | `govee/config.json` · `alchemos-govee mode / speed / level` |
| Which panels show on which screen | HUD | `showReactor`, `showDiag`, `showMedia`, `hideHudBehindWindows`, `osd` |
| Display layout + profiles | DISPLAY | `quickshell/display-profiles.json`, `ProfileLogic.js` |
| Audio outputs / inputs | AUDIO | PipeWire |
| Desktop widgets | WIDGETS | `quickshell/widgets.json` · `qs ipc call widgets …` |
| Orrin voice, effect, model, speaker, mic | ORRIN | `orrin*` keys · `orrin/effects.json` |
| Radial launcher entries | LAUNCHER | `settings.json` → `launcherApps` |
| Idle dim / lock / screen-off / sleep | SYSTEM | `idleDim`, `idleLock`, `idleScreenOff`, `idleSleep` |
| Numpad workspace keys | SYSTEM → KEYBOARD | `numpadWorkspaces` · `qs ipc call binds numpad on\|off\|status` |
| Battery saver | SYSTEM | `autoSaver`, `batteryFps`, `saverNoBlur`, `saverLowRefresh`, `saverStopOrrin` |
| Combat mode | Control center | `game*` keys · `alchemos-game/games.conf` (extra game window classes) |
| VPN providers | NETWORK → VPN | `alchemos-vpn/providers.json` |
| Downloads sorter | SYSTEM → DOWNLOADS · control center | `~/.config/alchemos/sort.json` over `alchemos-sort/defaults.json` |
| Seasons (once unlocked) | APPEARANCE → SEASONS | `season*` keys · `qs ipc call season …` · `quickshell/seasons/<pack>/` |
| Control center pins, MORE open / shut | right-click in the control center · HUD → RESET CONTROL CENTER | `ccPinned`, `ccMoreOpen` |

### Control center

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

### Themes and custom presets

Six built-in metals, each with its alchemical sign on its tile: **☉ AURUM** (gold, the default),
**☽ ARGENT** (silver), **♂ IRON** (deep red), **♀ VERDIGRIS** (copper-teal), **☿ MERCURY** (cool cyan)
and **♄ LEAD** (violet-grey). Choosing one ignites it: its sign flares across the HUD and the Govee
strip wipes to the new colour. Pick primary and accent swatches to make a **CUSTOM** theme, then give it
a name to save it as a preset (up to 14 characters). Custom presets sit next to the built-ins, show
up in `qs ipc call theme presets`, and the assistant can apply them by name ("set the theme to Midnight").
The glyphs use Noto Sans Symbols / Symbols 2 (`noto-fonts`), which the HUD's mono font lacks.

One theme change ripples out to everything (see [the theme fan-out](#the-theme-fan-out)):
HUD, Hyprland borders, lock screen pictures, kitty, VS Code, cursor and the Govee strip.

### Theme editor (CRUCIBLE)

Settings → APPEARANCE → **✎ CRUCIBLE** (FABRICATOR in the LEGACY skin; the name is the skin's `editor.title`)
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

### Cursor recolouring

`~/.config/alchemos-cursor/build.sh <rrggbb> [animated|static] [24|32|48] [20-90]` renders the SVG
templates in `src/` (`{{ACCENT}}`, `{{FILL_ALPHA}}`) into `~/.local/share/icons/ALCHEMOS`: an
XCursor theme in three sizes plus a hyprcursor theme, with a turning-sigil busy cursor.
`src/cursors.txt` lists every cursor's hotspot and aliases so nothing falls back to Adwaita. Builds
are cached per colour (about 1 s cold, 0.15 s cached).

`Theme.qml` rebuilds it 600 ms after the accent or a CURSOR setting changes. `build.sh` keeps
Hyprland's `env` lines, gsettings, GTK 3/4, xsettingsd, KDE and Xresources pointed at it, and
nudges GTK apps (Zen) to reload by briefly switching to an alias theme. XWayland apps (Steam,
Spotify) pick up a new colour on restart.

### kitty and VS Code theme sync

- **kitty:** the HUD writes `~/.config/kitty/alchemos-theme.conf` (16 ANSI colours tuned for contrast
  against the theme background, plus opacity from TERMINAL GLASS) and sends `SIGUSR1` to every kitty
  so open windows recolour live. `kitty.conf` just does `include alchemos-theme.conf`.
- **VS Code:** `alchemos-code-theme` merges `workbench.colorCustomizations` and the token colour keys
  into `~/.config/Code/User/settings.json` with `jq`, leaving every other setting alone. VS Code
  watches the file, so windows recolour without a reload. The terminal uses the same palette as
  kitty. The repo's clean filter (`alchemos-code-settings-clean`) strips those keys on commit.

### Radial launcher entries

Settings → LAUNCHER edits the ring: up to 16 apps (8 branches). Apps fill the ring in pairs: the
first of each pair sits by the core and carries the **branch** label (AI, NET, MEDIA…), the second
flows out from it. Each entry is:

```json
{ "id": "my-app", "name": "OBSIDIAN", "icon": "", "exec": "obsidian", "desktopId": "obsidian", "group": "NOTES" }
```

`desktopId` launches through the desktop entry (and borrows its icon); `exec` is a shell command
run through Hyprland (`~` works); `@control` and `@lock` are built-in actions. **RESET TO DEFAULTS**
reseeds from `LauncherApps.qml`.

### Per-monitor roles

`Roles.qml` gives each screen a job by position, never by port name:

| Setup | main | diag | media |
| --- | --- | --- | --- |
| Laptop only | laptop: clock, workspaces 1–5 | none | none |
| Docked | leftmost external: alchemical-circle clock, 1–3 | next external: diagnostics wall, 4–6 | laptop: audio deck, 7–9 |

Settings → HUD turns each panel on or off and hides panels on screens with open windows. Widgets
and Orrin use the same role names ("show a clock on the second monitor"), so undocking moves
everything to the laptop and docking puts it back.

### Display profiles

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

### iPad as an extra screen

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

### Hyprland config (Lua)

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

### Govee animations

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

### Seasons

An optional layer that runs over whatever skin and theme are in use. It stays hidden until it's
unlocked with a hidden phrase in the app search (`Super + R`) or with `qs ipc call season set …`.
After that, Settings → APPEARANCE → SEASONS has MODE (OFF, the default / AUTO = the pack's own
dates / ALWAYS), the pack, snowfall density, build-up speed, how deep snow gets on windows and in the
snowbank, MOUSE BRUSH, SNOWBALLS, sounds and lights. Using the phrase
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
hat (a hard push knocks its head off). 4 loose balls and 2 snowmen a screen, kept per monitor across
HUD restarts in `~/.local/state/alchemos/seasons.json`; `qs ipc call season clear` removes them.
Turned off, the snow (and the snowmen) melts away over about 3½ minutes. At most 6 bursts of falling snow
at once; more goes straight into the bank. Full piles cost nothing; measurements in
`quickshell/docs/SEASONS.md`.

### Orrin voice presets and settings

Settings → ORRIN: Claude model (`auto` = Haiku, Sonnet when needed · or haiku / sonnet / opus),
voice (Kokoro `bm_*`, or a piper model; `orrin-voices` auditions them all), volume, speech rate,
pitch, voice effect, Bluetooth speaker, **INPUT DEVICE** (the wake-word mic: AUTO = a wired / USB
headset mic while one is plugged in, else the laptop mic; Bluetooth headset mics only if you allow
them, since they drop the headphones to call quality), follow-up window, spoken replies, music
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

### Downloads sorter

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

### Desktop widgets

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

---

## How the pieces talk: integration

```mermaid
flowchart LR
    subgraph You
        K[Keybinds]
        V["'Hey Orrin' / 'Hey Selene'"]
        M[Mouse / Settings]
    end

    subgraph Hyprland
        H[hyprland.lua + alchemos/*.lua<br/>binds · rules · display-profile.lua]
        EV[(event socket<br/>monitoradded · workspace · openwindow)]
    end

    subgraph HUD["Quickshell HUD (~/.config/quickshell)"]
        IPC{{qs ipc targets<br/>launcher · search · control · overview · settings<br/>theme · widgets · vpn · profiles · orrin · game · alchemos · osd}}
        T[Theme.qml]
        R[Roles / Profiles]
        W[Widgets]
    end

    subgraph Orrin["Orrin (~/.config/orrin)"]
        EAR[wake word → whisper]
        FP[fast path]
        BR[Claude Agent SDK<br/>permission gate]
        MCP[MCP: alchemos_tools.py<br/>+ servers.json]
        VO[Kokoro / piper → effects]
    end

    G[alchemos-govee daemon] --> STRIP[(Govee strip)]
    VPN[alchemos-vpn] --> NM[(NetworkManager / Proton)]
    GAME[alchemos-game daemon]
    BT[(Bluetooth speaker)]

    K --> H --> IPC
    M --> IPC
    EV --> R & GAME
    V --> EAR --> FP --> MCP
    EAR --> BR --> MCP
    MCP -->|qs ipc call| IPC
    MCP --> G & VPN & H
    BR --> VO --> BT
    Orrin -.->|qs ipc call orrin …| IPC
    T --> H & G
    T --> KITTY[kitty alchemos-theme.conf]
    T --> CODE[alchemos-code-theme → VS Code]
    T --> CUR[alchemos-cursor build.sh]
    T --> LOCK[hyprlock.conf + lock pictures]
    IPC --> VPN & G
    VPN -.->|watch| IPC
    GAME -->|qs ipc call game refresh| IPC
    W --> G
```

### Quickshell IPC: the backbone

Everything goes through `qs ipc call <target> <function> [args]`, so keybinds, scripts and Orrin
all use the same entry points (`quickshell/shell.qml`):

| Target | Functions | Used by |
| --- | --- | --- |
| `launcher` / `search` / `control` / `overview` | `toggle` | Hyprland binds |
| `settings` | `toggle`, `display`, `open <tab>` | binds, scripts |
| `sort` | `status`, `run`, `pause`, `resume`, `undo`, `sorted <json>` (from the service: the toast) | Settings, control center, `alchemos-sort` |
| `theme` | `get <key>`, `set <key> <value>`, `presets`, `preset <name>`, `edit <name>` (`""` = the look in use), `editor`, `exportTheme <name>`, `importTheme <file>`, `preview` / `keep` / `revert` / `pending` | Orrin `set_theme`, scripts |
| `widgets` | `add`, `remove`, `move`, `pin`, `resize`, `clear`, `list`, `types` | Orrin widget tools, scripts |
| `vpn` | `toggle`, `connect`, `disconnect`, `killswitch`, `status` | Orrin `vpn`, control center |
| `profiles` | `status`, `recheck` | debugging |
| `alchemos` | `lock`, `locked`, `unlocked`, `power`, `menu` | `alchemos-lock.sh`, lid, power key |
| `game` | `refresh`, `toggle` | `alchemos-game` |
| `orrin` | `online` (heartbeat; a restarted HUD answers `resync`), `restore`, `listening`, `transcript`, `thinking`, `tool`, `reply`, `confirm`, `toast`, `error`… | `orrin/core/hud.py` → the Orrin toast |
| `osd` | `brightness` | brightness keys |
| `season` | `set off\|auto\|always`, `pack <id>`, `status`, `clear` (snowballs and snowmen), `fill` / `stage` (tests: full piles; two snowmen and four balls) | scripts, testing |

```sh
qs ipc call widgets add clock diag top-right '{"tz":"America/New_York"}'
qs ipc call vpn toggle proton
qs ipc call theme preset iron          # the old names work too ("mark iii" → IRON)
qs ipc call theme exportTheme aurum    # → ~/.config/alchemos/themes/aurum.theme.json
qs ipc call theme importTheme aurum    # saved as AURUM II (a taken name gets a numeral)
```

`export` and `import` are JavaScript keywords, so a QML IPC function can't take those names; hence
`exportTheme` / `importTheme`.

### The theme fan-out

A change to `primary` / `secondary` in `Theme.qml` restarts short debounce timers that push the
palette to:

| Sink | How |
| --- | --- |
| Hyprland | `hyprctl eval 'hl.config({ … })'` for borders, shadows and background |
| Lock screen | rewrites `hypr/hyprlock.conf` from `hyprlock.template.conf` and redraws one picture per monitor (`alchemos-lock-bg-<NAME>.png`) |
| kitty | `kitty/alchemos-theme.conf` + `SIGUSR1` |
| VS Code | `alchemos-code-theme '<json>'` |
| Cursor | `alchemos-cursor/build.sh <hex> …` |
| Govee | `alchemos-govee theme <primary> <accent>` (with `strip_overrides` applied by the daemon) |

A theme's `targets` (theme editor) replace what a sink gets: kitty / VS Code / lock / cursor / Govee colours.
While an editor preview counts down (`Theme.live`), the debounce becomes a 100 ms throttle (≤10 Hz), the
Govee push waits for a drag to settle and the cursor build waits for KEEP / SAVE.

### The helper daemons

- **alchemos-govee** (`~/.config/govee/alchemos-govee.py`, started by Hyprland) owns the strip and
  listens on `$XDG_RUNTIME_DIR/alchemos-govee.sock`. The HUD (`Govee.qml`, via the CLI) sends modes, speed and
  lock / unlock events; widgets send `alert`; Orrin sends `listen` and the `lights` tool's commands.
  `govee/system/alchemos-govee-power.service` (installed by `govee/install.fish`) covers shutdown.
- **alchemos-vpn** (`~/.config/alchemos-vpn/alchemos-vpn`) puts Proton VPN and NetworkManager VPNs (e.g.
  a school Cisco VPN) behind one CLI: `status | connect <id> | toggle <id> | disconnect |
  killswitch on|off | watch`. `VPN.qml` runs `watch` for live state; the control center tile, the
  bar, Settings → NETWORK and Orrin all act through it. Only one provider is up at a time.
- **alchemos-game** watches Hyprland for game windows (`steam_app_*`, gamescope, and the regexes in
  `alchemos-game/games.conf`) and switches to **combat mode**: blur / animations off, performance power
  profile, HUD paused, COMBAT TELEMETRY on the other screens, Orrin paused, do-not-disturb.
  Everything returns as it was when the last game closes. The ALCHEMOS skin calls combat (gaming) mode
  the **ATHANOR**, the alchemist's furnace that keeps a steady fire: "ATHANOR KINDLED / BANKED", its
  own toast and bar icons and telemetry wording (skin.json `text.combat`; LEGACY keeps the original
  words). By voice: "turn on combat mode", "light the athanor", "bank the athanor" (tool `combat`).

### Orrin ↔ everything

Orrin never gets a shell. Claude sees only MCP tools: the local **alchemos** server
(`orrin/mcp/alchemos_tools.py`, 26 typed tools, with the logic and validation in `alchemos_actions.py`)
plus whatever you add to `servers.json`. Those tools act through the same doors as you do:
`qs ipc call` for themes, widgets, VPN and lock; `hyprctl` for apps, windows and workspaces;
`alchemos-govee` for lights; `playerctl` / `wpctl` for media. Orrin reports its own state back with
`qs ipc call orrin …`, which drives the on-screen toast.

The same server works in the Claude Code CLI too:

```sh
claude mcp add alchemos -- ~/.config/orrin/.venv/bin/python ~/.config/orrin/mcp/alchemos_tools.py
```

### Audio devices

"Switch audio to my headphones", "back to the speakers", "use my headset mic", "audio on the TV":
fast-path commands (`mcp/audio_devices.py`, also `orrin audio list|output|input`) that move whatever
is playing with the output and ask "which one?" instead of guessing. "Speaker" means the Google Home
(connected on demand), "laptop" the built-in speakers / mic. A pick in Settings → AUDIO goes through
the same code. Your explicit choice wins over the Bluetooth-speaker rule below until a device is
plugged in or unplugged, and Orrin confirms on the new output.

### Bluetooth speaker

Set **Speaker without headphones** in Settings → ORRIN (stored as a MAC in `orrinSpeaker`). When
the output isn't headphones, Orrin connects the speaker as soon as it hears the wake word; if it
isn't up within 1.5 s, that reply plays on the laptop instead. Headphones, headsets and USB audio
always keep Orrin on them.

### Spotify and DJ mode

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

---

## Extend it

### Add a Orrin tool

1. Write the action in `orrin/mcp/alchemos_actions.py`. Validate input (raise `Invalid`), return a
   dict, and run commands through `_do(...)` so `--dry-run` works:

   ```python
   def set_night_light(on):
       """Warm the screens for the evening."""
       return _do(f"night light {'on' if on else 'off'}",
                  ["hyprctl", "hyprsunset", "temperature", "4000" if on else "6500"])
   ```

2. Declare it in `orrin/mcp/alchemos_tools.py`; the docstring is what Claude reads:

   ```python
   @mcp.tool(structured_output=False)
   def night_light(on: bool) -> str:
       """Turn the warm night-light filter on or off."""
       return out(A.set_night_light(on))
   ```

3. Optional: add a HUD label in `tool_label()` (`"NIGHT LIGHT → ON"`), a spoken "yes" in
   `confirmation_prompt()` if it's destructive, and a regex in `core/fastpath.py` so common phrasings
   skip Claude.
4. Try it without side effects: `orrin --text "turn on the night light" --dry-run`.

### Add a launcher entry

Settings → LAUNCHER → add, or edit `launcherApps` in `settings.json` (see
[the entry format](#radial-launcher-entries)). To change the first-run defaults, edit `defaults()`
in `quickshell/LauncherApps.qml`.

### Add a theme preset

- **For you:** pick swatches in Settings → APPEARANCE and save with a name, or build one in the
  [theme editor](#theme-editor-crucible). Stored in `customPresets`:
  `[{ "name": "MIDNIGHT", "primary": "#7aa2ff", "secondary": "#ff9e64", "background": "#05060f" }]`
  (plus optional `glyph`, `tokens`, `glow`, `targets`).
- **Built in for everyone:** add a line (with its `glyph`) to `presets` in `quickshell/Skin.qml`. Orrin picks it up
  automatically through `qs ipc call theme presets`.

### Add an MCP server (`servers.json`)

```json
"calendar": {
    "command": "{venv}/python",
    "args": ["-I", "{orrin}/mcp/calendar_tools.py"],
    "auto_allow": ["list_events"]
}
```

`{venv}` and `{orrin}` expand to the Orrin venv and folder. Any server without `"policy": "alchemos"`
is gated: every tool needs a spoken "Shall I…, sir?" yes unless it's in `auto_allow`. Set
`"enabled": false` to park one. Secrets go in gnome-keyring through `core/secrets.py`, never in
this file.

### Add a widget type or game

- Widget: one QML file in `quickshell/widgets/` (copy `Stopwatch.qml`). `Widgets.qml` picks up
  every file there as a type; add it to the `widget_add` tool's `Literal` if Orrin should make it.
- Game: a regex line in `~/.config/alchemos-game/games.conf` (`hyprctl clients | grep class`).

---

## The assistant (ORRIN ☉ · SELENE ☽)

ORRIN ☉ answers by default and SELENE ☽ is the second persona: one assistant, two names, voices and
manners ("switch to Selene"). **"Hey Orrin"** / **"hey Selene"** (custom openWakeWord models, `tools/wakeword/`;
openWakeWord's built-in "hey Jarvis" stays loaded as a fallback for both) → faster-whisper `base.en` → a regex **fast path** for everyday
commands (media, lights, workspaces, VPN, themes, timers, weather: 5–40 ms, no AI) → otherwise
**Claude** through the Agent SDK: Haiku by default, Sonnet for longer or "explain / plan" requests.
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
  "Hey Orrin"; follow-ups need no wake word for 8 s. Words base.en keeps mishearing are fixed after
  the fact, only where the misheard word can't be meant (`core/hearing.py`: "Theme item" → "Theme
  Iron", "Dean Argent" → "theme Argent", "suspense system" → "suspend system"). A store for
  mishearings learned from corrections, `~/.local/share/orrin/heard_pairs.json` (never committed;
  not filled by the voice loop yet), applies a pair after two confirmations, only between the same neighbouring words: `orrin hearing review`,
  `orrin hearing forget <id>`, `orrin hearing reset`.
- **Speech:** text is normalised first (`core/speech.py`: times, dates, units), the first sentence
  plays while the rest render, and stock lines are cached.
- **Fixed lines vary:** every stock line (confirmations, "didn't catch that", errors, DJ lines) has
  2-5 variants per persona in `core/lines.py`, never the same one twice running; names, numbers and
  times are the same in every variant. ORRIN says "sir" in about one in three; SELENE uses no titles.
  The same confirmation again within 20 s ("volume up" three times) is a short chime instead of words.
  Now and then a line gets a short opener: after midnight, the same request a third time in a few
  minutes, or the first exchange after four quiet hours (at most one an hour). Both personas' prompts
  carry example exchanges, and no two replies in a row open with the same words. Every variant of the
  common lines is pre-rendered for both voices (the cache holds 800 lines).
- **Memory:** "remember that…", reminders and facts live in `~/.local/share/orrin/orrin.db`.
- **Project tracker (read-only):** a second Google Sheet of personal projects, read from the cache
  `~/.cache/alchemos/projects.json` only. `project_status` answers "what's next on Orrin?" / "how far along
  is AlchemOS?" locally (fast path by project name, router intent `projects.status`; no Claude). The cache is
  written by `alchemos-projects refresh` (`mcp/projects.py`) through a Sheets client that can only send GET
  requests for that one sheet (`google_api.read_guard`); the SE tracker keeps its own guard and is the only
  sheet Orrin can write. Set it up with `alchemos-projects set-sheet <ID or URL>` (the id goes in the keyring).
- **CLI:** `orrin --text "…" [--dry-run]`, `--misses`, `--log`, `--facts`, `--reminders`,
  `--say "…"`, `--trace` (wake score, VAD, transcript, route, latency), `--record [MIN]`.

Try: *"set the theme to Iron and dim the lights"*, *"timer for 10 minutes on the second
monitor"*, *"connect the VPN"*, *"what's playing"*, *"move the clock to the top right"*,
*"play Discovery by Daft Punk"*, *"DJ for me"*, *"like this song"*.

---

## Troubleshooting: config, lock screen, fingerprint, lid

**Hyprland config won't load?** A broken module shows Hyprland's red error bar naming the file and
line; the other modules still load (`hyprland.lua` loads each one on its own). Fix the file, save,
and Hyprland reloads by itself (`hyprctl configerrors` lists what's left). If nothing loaded at all,
Hyprland's emergency binds are active: `Super + Q` terminal, `Super + R` run, `Super + M` exit. To
get back to the old desktop instead, log out, log in on a TTY (Ctrl+Alt+F3) and run
`alchemos-rescue config`, which runs `start-hyprland -- --config ~/.config/hypr.conf-backup/hyprland.conf`
(the pre-Lua config, kept with its own `monitors.conf`). In that session the HUD's colour pushes and
window commands don't work (they speak Lua); it's for fixing `hyprland.lua`, not for daily use.

**Locked out?** From a TTY (Ctrl+Alt+F3) run `alchemos-rescue` (`stark-rescue` is the same command). It clears faillock, thaws `user.slice`
if suspend left it frozen, turns the screens on, and unlocks hyprlock (or restarts a hung one under
`allow_session_lock_restore`). Back with Ctrl+Alt+F2.
`alchemos-rescue status` changes nothing: the Hyprland fix, the hotplug settle gate, and Orrin's service
(running / failed, mode, crash restarts, any stray voice loop outside it).

**Fingerprint and faillock.** hyprlock takes the password or the fingerprint, whichever comes
first. The stock PAM stack recorded every fingerprint unlock as a failed password (the aborted
prompt), so three unlocks locked the account. `hypr/system/hyprlock.pam` ends an aborted prompt
without a faillock record; wrong passwords still count (`deny = 5`). Never kill or restart fprintd
under a running hyprlock: the suspend hooks only reset a wedged reader once no lock is up.

| Installed file | Source in this repo |
| --- | --- |
| `/etc/pam.d/hyprlock` | `hypr/system/hyprlock.pam` |
| `/etc/security/faillock.conf` (`deny = 5`) | edited in place by the installer |
| `/usr/lib/systemd/system-sleep/alchemos-fprintd` | `hypr/system/alchemos-fprintd-sleep` |
| `/usr/lib/systemd/system-sleep/alchemos-thaw` | `hypr/system/alchemos-thaw-sleep` |
| `/etc/systemd/logind.conf.d/alchemos.conf` | `hypr/system/logind-alchemos.conf` |

Install with `fish ~/.config/hypr/fprint-install.fish` (keeps `.orig` backups; run while unlocked).

**Windows drive and SysRq.** The Windows NTFS partition (Steam / Heroic libraries) is automounted:
mounted on first access, unmounted after 60 s idle, so a hard power-off rarely catches it mounted
rw (Steam keeps it busy while it runs). There is no ntfs3 `force`, so a dirty volume keeps failing
to mount; the failure shows a notification to boot Windows and run `chkdsk /f`. Magic SysRq is
limited to the REISUB keys (`kernel.sysrq = 244`), the safe way out of a frozen session.

| Installed file | Source in this repo |
| --- | --- |
| `/etc/fstab` (the `/mnt/windows` line) | `hypr/system/fstab-windows` (fill in the UUID) |
| `/etc/sysctl.d/99-sysrq.conf` | `hypr/system/99-sysrq.conf` |
| `/etc/systemd/system/mnt-windows.mount.d/notify-on-failure.conf` | `hypr/system/mnt-windows-notify-on-failure.conf` |
| `/etc/systemd/system/windows-mount-notify.service` | `hypr/system/windows-mount-notify.service` |
| `/usr/local/bin/windows-mount-notify` (root-owned) | `hypr/system/windows-mount-notify` |

**Heroic (Epic games).** Heroic's settings aren't in this repo: they hold account data and this
machine's paths, and Heroic rewrites them itself. To set it up the same way, in Heroic: Settings →
Game Defaults → Wine/Proton → add `/usr/share/steam/compatibilitytools.d/proton-cachyos-slr/proton` as a
custom Proton (Heroic doesn't scan that folder) and make it the default; turn on Esync, Fsync,
GameMode (it starts combat mode, see `gamemode.ini`), DXVK and VKD3D auto-install; default install
path `/mnt/windows/Program Files/Epic Games`; prefixes under `~/Games/Heroic/Prefixes/<title>`. Games
already on the Windows drive are imported in place (Add Game → import). The HUD writes
`~/.config/heroic/themes/alchemos.css` with the theme colours: pick it under Settings → Appearance.
Under umu a game's window class is `steam_app_0`, which combat mode already recognises.

Installed by hand (`sudo install …`, then `systemctl daemon-reload` and `sysctl --system`).

**Lid.** Docked, closing the lid does nothing. Undocked, `hypr/lid.sh` shuts the doors, waits for
hyprlock, then turns the screen off; logind suspends and hypridle holds sleep until the lock is up.
While hyprlock opens the fingerprint reader (about half a second after it starts), `alchemos-lock.sh`
holds a `handle-lid-switch:sleep` block lock (3 s at most): a suspend that starts mid-open wedges the
Elan reader until a power-off, and logind suspends the moment the lock ends. If it wedges anyway:
`alchemos-fprint-reset` (the HUD says so).
Each monitor gets its own lock picture of the shut doors, so unlocking cuts seamlessly to the real
doors opening.

**Logs:** `journalctl -b | grep -E 'hyprlock|faillock'`, `~/.local/state/alchemos/hyprlock.log`,
`journalctl -u fprintd -b`, `journalctl --user -u orrin` (or `~/.local/share/orrin/orrin.log`), `alchemos-govee status`,
`alchemos-vpn status`.

---

## Roadmap

**Assistant phase 2: from desktop to house.** Each item is a new MCP server in `servers.json`; the core
loop doesn't change.

- [ ] **Calendar:** "what's on tomorrow", "move my 3 pm" (reads auto-allowed, writes confirmed)
- [ ] **Mail:** summaries and drafts; sending always needs a spoken yes
- [ ] **Smart home:** Nest thermostat, more lights, scenes tied to theme presets
- [ ] **Phone:** KDE Connect: notifications on the HUD, "find my phone", texts read aloud
- [ ] **Remote:** Tailscale, so Orrin can check on the desk from the laptop
- [ ] **Hardware:** ESP32 sensors and a physical sigil status light
- [ ] Proactive briefings: morning summary on login, reminders spoken at the desk

---

## License

MIT (see [LICENSE](../LICENSE)), except the bundled Cinzel and Marcellus fonts (SIL OFL, licences in their folders).

---

<sub>Sounds in `quickshell/sounds/` are synthesized from scratch. Built with help from Claude.</sub>
