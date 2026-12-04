# Installing AlchemOS

[← Back to the README](../README.md)

- [Quick install](#quick-install): one script, the recommended way
- [Manual install](#manual-install): the same steps by hand

---

## Quick install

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

## Manual install

The same steps by hand. You only need this if you'd rather not run the script.

### 1. Packages

```
hyprland quickshell hyprlock hypridle xdg-desktop-portal-hyprland polkit-kde-agent cava kitty fuzzel
brightnessctl playerctl jq ttf-jetbrains-mono-nerd noto-fonts networkmanager bluez-utils pipewire
wireplumber pipewire-pulse uv librsvg hyprcursor python python-pillow fish grim slurp satty wl-clipboard git
```

Hyprland 0.56 or newer: the config is Lua (`~/.config/hypr/hyprland.lua`, see
[Hyprland config](CUSTOMIZE.md#hyprland-config-lua)). hyprlock, hypridle and xdph still use their own `.conf` files (xdph's is written from a template in step 2).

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
  [Troubleshooting](TROUBLESHOOTING.md)).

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
