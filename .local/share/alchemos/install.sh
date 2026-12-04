#!/usr/bin/env bash
# alchemos-install: set up AlchemOS on a fresh Arch or CachyOS install, in one go.
#
#   bash install.sh [--dry-run] [--yes] [--only a,b] [--skip a,b] [--no-packages]
#   bash install.sh --uninstall
#   bash install.sh --help
#
# Bash on purpose: fish isn't installed yet on a fresh system. Safe to run twice: every step checks
# first and only does what's missing. Every action is logged to ~/.local/state/alchemos/install.log,
# and what the install created or moved is recorded in ~/.local/state/alchemos/install.state, which is
# the only thing --uninstall trusts. It never runs sudo without printing the command and asking first.
set -euo pipefail

REPO_URL=${ALCHEMOS_REPO_URL:-https://github.com/Tsheehan11/alchemos.git}
BRANCH=main
# Orrin's own models (the trained "hey orrin" / "hey selene" wake words, the Pocket voice states)
ASSETS_URL=${ALCHEMOS_ASSETS_URL:-https://github.com/Tsheehan11/alchemos/releases/download/orrin-assets-1}

GD=$HOME/.alchemos
STATE_DIR=$HOME/.local/state/alchemos
LOG=$STATE_DIR/install.log
STATE=$STATE_DIR/install.state
STATE_MAGIC="# alchemos-install state v1 (written by alchemos-install; --uninstall reads it)"
TS=$(date +%Y%m%d-%H%M%S)
RC_BEGIN="# >>> alchemos >>> (added by alchemos-install; --uninstall removes it)"
RC_END="# <<< alchemos <<<"
T='~'   # how paths in $HOME are shown

COMPONENTS=(packages clone git shell templates caches monitors orrin llm govee ipad sorter gamemode vpn fprint)
# y = on unless declined, n = off unless asked for (--only, or a yes at the prompt), core = always
declare -A DEFAULT=([packages]=y [clone]=core [git]=core [shell]=core [templates]=core [caches]=core
    [monitors]=y [orrin]=y [llm]=n [govee]=n [ipad]=n [sorter]=y [gamemode]=n [vpn]=n [fprint]=n)
declare -A ABOUT=(
    [packages]="the desktop's packages (pacman, plus the AUR for any not in your repos)"
    [clone]="the dotfiles, as a bare git repo in ~/.alchemos checked out into your home folder"
    [git]="repo settings: hooks, untracked files hidden, the VS Code filter, local excludes"
    [shell]="the alc command (fish has it already; bash / zsh get an alias)"
    [templates]="config files written from *.in templates (your home path filled in)"
    [caches]="font cache and the ALCHEMOS cursor theme"
    [monitors]="your screens, in an untracked monitors.local.lua (needs Hyprland running)"
    [orrin]="Orrin, the voice assistant: Python venvs, wake words, voices, router (about 2.5 GB)"
    [llm]="Orrin's local model, Qwen3.5-9B with llama.cpp on Vulkan (about 5.7 GB download)"
    [govee]="Govee light strip sync (runs ~/.config/govee/install.fish, uses sudo)"
    [ipad]="the iPad as a screen (runs ~/.config/hypr/ipad-install.fish, uses sudo)"
    [sorter]="the Downloads sorter (alchemos-sort user service)"
    [gamemode]="Feral GameMode, which starts combat mode with games (uses sudo)"
    [vpn]="the Proton VPN CLI and OpenConnect for alchemos-vpn (uses sudo)"
    [fprint]="fingerprint unlock for the lock screen (runs ~/.config/hypr/fprint-install.fish, PAM, uses sudo)"
)

# Packages (.github/docs/INSTALL.md → Manual install, step 1)
PKG_BASE=(git hyprland quickshell hyprlock hypridle xdg-desktop-portal-hyprland polkit-kde-agent cava kitty fuzzel
    brightnessctl playerctl jq ttf-jetbrains-mono-nerd noto-fonts networkmanager bluez-utils pipewire wireplumber
    pipewire-pulse uv librsvg hyprcursor python python-pillow fish grim slurp satty wl-clipboard)
PKG_OPTIONAL=(xorg-xcursorgen)
PKG_LLM=(llama-cpp ggml-vulkan)
PKG_GAMEMODE=(gamemode)
PKG_VPN=(proton-vpn-cli networkmanager-openconnect)
PKG_FPRINT=(fprintd usbutils)

# Orrin (.github/docs/INSTALL.md → 4. Orrin). Versions are the ones the test suites run against.
ORRIN_PIP=(openwakeword==0.6.0 faster-whisper==1.2.1 claude-agent-sdk==0.2.174 mcp==2.3.0 piper-tts==1.8.0
    kokoro-onnx==0.6.1 pedalboard==0.9.26 rapidfuzz==3.14.6 keyring==25.7.0 scipy==1.17.1 onnxruntime==1.31.0
    tokenizers==0.23.3 huggingface-hub==2.2.0 numpy==2.4.6)
POCKET_PIP=(pocket-tts==4.0.1)
# url|destination (relative to $HOME)|sha256. The $ASSETS_URL hashes are the release's SHA256SUMS (CC BY-NC-SA 4.0 wake
# words, CC BY 4.0 voices: ASSETS-LICENSE.md, saved next to them).
ORRIN_FILES=(
    "$ASSETS_URL/hey_orrin.onnx|.local/share/orrin/wake/hey_orrin.onnx|dcbf9885e4ebc187d66e65e214cd60077d939bf034c5110d014f0794a89ca1a8"
    "$ASSETS_URL/hey_orrin.json|.local/share/orrin/wake/hey_orrin.json|1aea4cbfd3d2d4a8f924013d92f5870609d7da33a28e868e1dfdb12da0692bf9"
    "$ASSETS_URL/hey_selene.onnx|.local/share/orrin/wake/hey_selene.onnx|32928ee50ab75f75c0d95a3d97c26d67e3cf4295193fd0aa0a35d82f11b7847a"
    "$ASSETS_URL/hey_selene.json|.local/share/orrin/wake/hey_selene.json|6eef4e556caa23b7cc7d9a495855db18b867b033644a0640e22c5675826a175e"
    "$ASSETS_URL/orrin_2.safetensors|.local/share/orrin/voices/pocket/orrin_2.safetensors|45bb6d1df673a7648e13ee394f301ba106fc33cf3837a201409e3d85c94daaee"
    "$ASSETS_URL/selene_1.safetensors|.local/share/orrin/voices/pocket/selene_1.safetensors|571ef3d470fe4288c5f7e392712aabf287fda184183c4f0955234457005f34a5"
    "$ASSETS_URL/ASSETS-LICENSE.md|.local/share/orrin/ASSETS-LICENSE.md|e04bcdbd860480b8be1e7cab2531b589ad9f177da869ede8ebb4e9e72ea96481"
    "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.int8.onnx|.local/share/orrin/kokoro/kokoro-v1.0.int8.onnx|6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb"
    "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/voices-v1.0.bin|.local/share/orrin/kokoro/voices-v1.0.bin|bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d"
    "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/alan/medium/en_GB-alan-medium.onnx|.local/share/orrin/voices/en_GB-alan-medium.onnx|0a309668932205e762801f1efc2736cd4b0120329622adf62be09e56339d3330"
    "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/alan/medium/en_GB-alan-medium.onnx.json|.local/share/orrin/voices/en_GB-alan-medium.onnx.json|c0f0d124e5895c00e7c03b35dcc8287f319a6998a365b182deb5c8e752ee8c1e"
)
# openWakeWord's own models (hey_jarvis + the feature models), checked here: its download_models() saves
# whatever GitHub answers, error pages included, and Orrin then fails at startup. In the venv, so a bad copy is replaced.
OWW_URL=https://github.com/dscripka/openWakeWord/releases/download/v0.5.1
OWW_DIR=.config/orrin/.venv/lib/python3.11/site-packages/openwakeword/resources/models
OWW_FILES=(
    "$OWW_URL/embedding_model.onnx|$OWW_DIR/embedding_model.onnx|70d164290c1d095d1d4ee149bc5e00543250a7316b59f31d056cff7bd3075c1f|replace"
    "$OWW_URL/embedding_model.tflite|$OWW_DIR/embedding_model.tflite|c0aea21eb84a4ce90a08c870da41b7a7173b45269e6a3207c71d67c40f3a59d8|replace"
    "$OWW_URL/melspectrogram.onnx|$OWW_DIR/melspectrogram.onnx|ba2b0e0f8b7b875369a2c89cb13360ff53bac436f2895cced9f479fa65eb176f|replace"
    "$OWW_URL/melspectrogram.tflite|$OWW_DIR/melspectrogram.tflite|96fa0adccb6e8cf95cb14465409a1a2898ee4a96a85bb9ed3c7eb0e68bf163e8|replace"
    "$OWW_URL/silero_vad.onnx|$OWW_DIR/silero_vad.onnx|a35ebf52fd3ce5f1469b2a36158dba761bc47b973ea3382b3186ca15b1f5af28|replace"
    "$OWW_URL/hey_jarvis_v0.1.onnx|$OWW_DIR/hey_jarvis_v0.1.onnx|94a13cfe60075b132f6a472e7e462e8123ee70861bc3fb58434a73712ee0d2cb|replace"
    "$OWW_URL/hey_jarvis_v0.1.tflite|$OWW_DIR/hey_jarvis_v0.1.tflite|14bff778604985e1b5c19f0f7bbe477a69cf281d8db34b232b3b972411f710e2|replace"
)
LLM_FILE="https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/main/Qwen3.5-9B-Q4_K_M.gguf|.local/share/llama.cpp/models/Qwen3.5-9B-Q4_K_M.gguf|03b74727a860a56338e042c4420bb3f04b2fec5734175f4cb9fa853daf52b7e8"

# Generated by the HUD or the install, never committed (alc's info/exclude)
EXCLUDES=(.config/hypr/hyprlock.conf .config/hypr/.hyprlock.tmp '.config/hypr/alchemos-lock-bg-*'
    .config/hypr/alchemos/display-profile.lua .config/hypr/alchemos/monitors.local.lua
    .config/kitty/alchemos-theme.conf .config/kitty/.alchemos-theme.tmp .config/govee/theme.json
    .config/quickshell/display-profiles.json .config/quickshell/widgets.json .config/heroic/themes/
    .config/orrin/.venv/)
ATTRIBUTES=('.config/Code/User/settings.json filter=alchemos-code-theme')

# ── options ──────────────────────────────────────────────────────────────────
ORIG_ARGS=("$@")
DRY=0 YES=0 UNINSTALL=0
ONLY=() SKIP=()
usage() {
    cat <<EOF
alchemos-install: set up AlchemOS (Hyprland + Quickshell HUD + Orrin) on Arch or CachyOS.

Usage: bash install.sh [options]

  --dry-run          print every action, change nothing
  --yes              no questions (each optional part takes its default); sudo still asks for
                     your password
  --only <list>      only these components (comma-separated), e.g. --only monitors
  --skip <list>      everything except these
  --no-packages      don't install packages (same as --skip packages)
  --uninstall        undo an install made by this script: put back what it moved aside,
                     remove what it created and the ~/.alchemos repo. Packages stay installed.
  --help             this text

Components (default in brackets: always / on / off):
EOF
    local c d
    for c in "${COMPONENTS[@]}"; do
        d=${DEFAULT[$c]}; [[ $d == core ]] && d=always; [[ $d == y ]] && d=on; [[ $d == n ]] && d=off
        printf '  %-10s [%-6s] %s\n' "$c" "$d" "${ABOUT[$c]}"
    done
    cat <<EOF

Log: ~/.local/state/alchemos/install.log   Record of changes: ~/.local/state/alchemos/install.state
EOF
}

split_list() { local IFS=,; read -r -a _out <<< "$1"; printf '%s\n' "${_out[@]}"; }
while (($#)); do
    case $1 in
        --dry-run) DRY=1 ;;
        --yes|-y) YES=1 ;;
        --only) [[ $# -ge 2 ]] || { echo "--only needs a list" >&2; exit 2; }; mapfile -t -O "${#ONLY[@]}" ONLY < <(split_list "$2"); shift ;;
        --only=*) mapfile -t -O "${#ONLY[@]}" ONLY < <(split_list "${1#*=}") ;;
        --skip) [[ $# -ge 2 ]] || { echo "--skip needs a list" >&2; exit 2; }; mapfile -t -O "${#SKIP[@]}" SKIP < <(split_list "$2"); shift ;;
        --skip=*) mapfile -t -O "${#SKIP[@]}" SKIP < <(split_list "${1#*=}") ;;
        --no-packages) SKIP+=(packages) ;;
        --uninstall) UNINSTALL=1 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done
for c in "${ONLY[@]}" "${SKIP[@]}"; do
    [[ -n ${DEFAULT[$c]+x} ]] || { echo "unknown component: $c (see --help)" >&2; exit 2; }
done

# ── output, logging, prompts ─────────────────────────────────────────────────
if [[ -t 1 ]]; then B=$'\e[1m' Y=$'\e[33m' R=$'\e[31m' G=$'\e[32m' N=$'\e[0m'; else B='' Y='' R='' G='' N=''; fi
# Until the log is open (after the preflight), output is also kept here and written into it then.
PRE=()
out()  { printf '%s\n' "$1"; ((LOGGING)) || PRE+=("$1"); }
LOGGING=0
say()  { out "$*"; }
step() { out ""; out "$B:: $*$N"; }
ok()   { out "   $G✓$N $*"; }
warn() { out "   $Y! $*$N" >&2; }
die()  { printf '%salchemos-install: %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
WARNINGS=()
later() { WARNINGS+=("$*"); warn "$*"; }

# run <cmd…>: print it, and run it unless --dry-run
run() {
    # the banner goes to stderr, so it still shows when the command's own output is discarded
    if ((DRY)); then printf '   [dry] %s\n' "$(quote "$@")" >&2; return 0; fi
    printf '   $ %s\n' "$(quote "$@")" >&2
    "$@"
}
quote() { local a out=(); for a in "$@"; do out+=("$(printf '%q' "$a")"); done; printf '%s' "${out[*]}"; }

# ask "question" y|n → 0 for yes. --yes takes the default; no terminal → the default.
ask() {
    local q=$1 def=${2:-y} hint reply
    [[ $def == y ]] && hint="[Y/n]" || hint="[y/N]"
    if ((YES)) || [[ ! -t 0 ]]; then
        printf '   %s %s %s\n' "$q" "$hint" "$([[ $def == y ]] && echo yes || echo no)"
        [[ $def == y ]]; return
    fi
    read -r -p "   $q $hint " reply || reply=""
    reply=${reply,,}
    [[ -z $reply ]] && reply=$def
    [[ $reply == y || $reply == yes ]]
}

# run_sudo <cmd…>: the only way this script uses sudo. Shows the command and asks first (with --yes it
# doesn't ask, but sudo itself still wants your password).
run_sudo() {
    say "   needs sudo: sudo $(quote "$@")"
    if ((DRY)); then printf '   [dry] sudo %s\n' "$(quote "$@")"; return 0; fi
    if ((!YES)); then ask "Run it?" y || { later "skipped: sudo $(quote "$@")"; return 1; }; fi
    sudo "$@"
}

# ── the record of what the install did (install.state) ──────────────────────
# Tab-separated, one line per thing:
#   file <sha256 or L:<link target>> <path>   created by the install (removed again by --uninstall if unchanged)
#   dir <path>                                created by the install (removed if empty)
#   tree <path>                               a folder the install created and filled (venvs): removed
#   saved <path>                              existed before and was changed: the original is in the backup
#   rcblock <sha256> <path>                   the alc alias block added to a shell rc file
#   unit <name>                               a user unit the install enabled
#   backup <dir>                              where moved-aside files went
# Paths are relative to $HOME.
state_add() {
    ((DRY)) && return 0
    local IFS=$'\t'; printf '%s\n' "$*" >> "$STATE"
}
state_has() { [[ -f $STATE ]] && grep -qxF -- "$(IFS=$'\t'; printf '%s' "$*")" "$STATE"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }
fingerprint() { if [[ -L $1 ]]; then printf 'L:%s' "$(readlink "$1")"; else sha "$1"; fi; }

# mkdirs <abs dir>: mkdir -p, recording each folder it creates (inside $HOME)
mkdirs() {
    local d=$1 missing=()
    while [[ $d == "$HOME"/* && ! -e $d ]]; do missing=("$d" "${missing[@]}"); d=$(dirname "$d"); done
    ((${#missing[@]})) || return 0
    if ((DRY)); then printf '   [dry] mkdir -p %q\n' "$1"; return 0; fi
    mkdir -p "$1"
    for d in "${missing[@]}"; do state_add dir "${d#"$HOME"/}"; done
}

# note_new <rel>: a folder some program is about to create (a cache, a venv). If it isn't there yet,
# record it (and the parents it needs) so --uninstall removes it; if it's there, it's yours and stays.
note_new() {
    [[ -e $HOME/$1 ]] && return 0
    ((DRY)) && return 0
    mkdirs "$(dirname "$HOME/$1")"
    state_has tree "$1" || state_add tree "$1"
}

BACKUP=""
backup_dir() {
    if [[ -z $BACKUP ]]; then
        BACKUP=$(awk -F'\t' '$1=="backup"{print $2; exit}' "$STATE" 2>/dev/null || true)
        if [[ -z $BACKUP ]]; then
            BACKUP=.alchemos-backup-$TS
            state_add backup "$BACKUP"
        fi
    fi
}
# set_aside <rel> [copy]: move (or copy) $HOME/<rel> into the backup, same relative path, listed in MANIFEST
set_aside() {
    local rel=$1 how=${2:-move} b
    backup_dir; b=$HOME/$BACKUP
    if ((DRY)); then printf '   [dry] %s ~/%s → %s/%s\n' "$how" "$rel" "${b/#$HOME/\~}" "$rel"; return 0; fi
    mkdir -p "$b/$(dirname "$rel")"
    if [[ $how == copy ]]; then cp -a "$HOME/$rel" "$b/$rel"; else mv "$HOME/$rel" "$b/$rel"; fi
    printf '%s\t%s\n' "$how" "$rel" >> "$b/MANIFEST"
    say "   moved aside: ~/$rel → ${b/#$HOME/\~}/$rel ($how)"
}

# write_file <rel> <content file>: write $HOME/<rel> if missing or different. A different file that was
# there before the install goes into the backup first.
write_file() {
    local rel=$1 src=$2 dst=$HOME/$1
    if [[ -f $dst ]] && cmp -s "$src" "$dst"; then ok "$T/$rel is up to date"; return 0; fi
    if [[ -e $dst || -L $dst ]]; then
        if grep -q -P "^file\t[^\t]*\t\Q$rel\E$" "$STATE" 2>/dev/null; then
            : # the install wrote it before: just rewrite it
        else
            set_aside "$rel" copy
            state_add saved "$rel"
        fi
    fi
    mkdirs "$(dirname "$dst")"
    if ((DRY)); then printf '   [dry] write ~/%s\n' "$rel"; return 0; fi
    cp "$src" "$dst.alchemos-tmp" && mv "$dst.alchemos-tmp" "$dst"
    state_add file "$(sha "$dst")" "$rel"
    ok "wrote ~/$rel"
}

alc() { git --git-dir="$GD" --work-tree="$HOME" "$@"; }
have() { command -v "$1" >/dev/null 2>&1; }

# ── component selection ──────────────────────────────────────────────────────
in_list() { local x=$1; shift; local y; for y in "$@"; do [[ $x == "$y" ]] && return 0; done; return 1; }
declare -A WANT=()
choose() {
    local c=$1
    if in_list "$c" "${SKIP[@]}"; then return 1; fi
    if ((${#ONLY[@]})); then in_list "$c" "${ONLY[@]}"; return; fi
    case ${DEFAULT[$c]} in
        core) return 0 ;;
        y) ask "Set up $c: ${ABOUT[$c]}?" y ;;
        n) ask "Set up $c: ${ABOUT[$c]}?" n ;;
    esac
}

# ── preflight ────────────────────────────────────────────────────────────────
preflight() {
    step "Checking this system"
    ((EUID != 0)) || die "run it as your own user, not root (it asks for sudo when it needs it)"
    local id="" like=""
    if [[ -r /etc/os-release ]]; then
        id=$(. /etc/os-release; printf '%s' "${ID:-}")
        like=$(. /etc/os-release; printf '%s' "${ID_LIKE:-}")
    fi
    [[ " $id $like " == *" arch "* || $id == arch ]] \
        || die "AlchemOS needs Arch Linux or an Arch-based system like CachyOS (this is '${id:-unknown}')"
    ok "Arch-based: $id"
    have pacman || die "pacman is missing"
    if ! have git; then
        say "   git is missing (needed to fetch the dotfiles)"
        if ((DRY)); then say "   [dry] sudo pacman -S --needed git"
        else run_sudo pacman -S --needed --noconfirm git || die "git is needed: sudo pacman -S git, then run this again"; fi
    fi
    if compgen -G "/dev/dri/card*" >/dev/null || compgen -G "/dev/dri/renderD*" >/dev/null; then
        ok "a GPU (/dev/dri) for Hyprland"
    else
        later "no /dev/dri: Hyprland needs a GPU with a DRM driver (fine for a container or a VM without 3D; the desktop won't start there)"
    fi
    if ! have git; then
        say "   (dry run without git: the network check needs it)"
    elif timeout 30 git ls-remote --heads "$REPO_URL" "$BRANCH" >/dev/null 2>&1; then
        ok "can reach $REPO_URL"
    else
        die "can't reach $REPO_URL (network?)"
    fi
    AUR=""
    if have paru; then AUR=paru; elif have yay; then AUR=yay; fi
    if [[ -n $AUR ]]; then ok "AUR helper: $AUR"; else say "   no AUR helper (paru / yay); only needed if a package isn't in your repos"; fi
    [[ ${XDG_SESSION_TYPE:-} == wayland || -n ${WAYLAND_DISPLAY:-} ]] && say "   running in a Wayland session"
    return 0
}

# ── packages ─────────────────────────────────────────────────────────────────
# install_pkgs <label> <pkg…>: only the missing ones; repo packages with pacman, the rest through the AUR helper
install_pkgs() {
    local label=$1; shift
    local missing repo=() aur=() p
    mapfile -t missing < <(pacman -T "$@" 2>/dev/null || true)
    if ((${#missing[@]} == 0)); then ok "$label: all installed"; return 0; fi
    for p in "${missing[@]}"; do
        if pacman -Si -- "$p" >/dev/null 2>&1; then repo+=("$p"); else aur+=("$p"); fi
    done
    say "   $label, missing: ${missing[*]}"
    # --yes means no questions: pacman takes its defaults too (otherwise it asks its own [Y/n] and provider choices)
    local confirm=(); ((YES)) && confirm=(--noconfirm)
    if ((${#repo[@]})); then run_sudo pacman -Syu --needed "${confirm[@]}" -- "${repo[@]}" || return 1; fi
    if ((${#aur[@]})); then
        say "   not in your repos (AUR): ${aur[*]}"
        [[ -z $AUR ]] && offer_paru
        if [[ -n $AUR ]]; then
            if ((DRY)) || ((YES)) || ask "Install ${aur[*]} with $AUR?" y; then
                run "$AUR" -S --needed "${confirm[@]}" -- "${aur[@]}" || { later "$AUR failed for: ${aur[*]}"; return 1; }
            fi
        else
            later "skipped (no AUR helper): ${aur[*]}"
        fi
    fi
    return 0
}
offer_paru() {
    ask "Build paru (an AUR helper) from the AUR now? It needs base-devel." y || return 0
    run_sudo pacman -S --needed -- base-devel git || return 0
    local tmp
    if ((DRY)); then say "   [dry] git clone https://aur.archlinux.org/paru-bin.git && makepkg -si"; AUR=paru; return 0; fi
    tmp=$(mktemp -d)
    if git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$tmp/paru-bin" && (cd "$tmp/paru-bin" && makepkg -si --noconfirm); then
        AUR=paru; ok "paru installed"
    else
        later "paru build failed; AUR packages skipped"
    fi
    rm -rf "$tmp"
    return 0
}
comp_packages() {
    step "Packages"
    say "   base: ${PKG_BASE[*]}"
    say "   optional: ${PKG_OPTIONAL[*]} (the cursor build falls back to its own xcursorgen.py)"
    install_pkgs "base" "${PKG_BASE[@]}" || later "base packages not installed: the desktop needs them"
    if ((${#ONLY[@]} == 0)) && pacman -T "${PKG_OPTIONAL[@]}" >/dev/null 2>&1; then return 0; fi
    ask "Also install the optional packages (${PKG_OPTIONAL[*]})?" y && { install_pkgs "optional" "${PKG_OPTIONAL[@]}" || true; }
    return 0
}

# ── clone ────────────────────────────────────────────────────────────────────
comp_clone() {
    step "Dotfiles (bare repo ~/.alchemos)"
    if [[ -e $GD ]]; then
        [[ $(git --git-dir="$GD" rev-parse --is-bare-repository 2>/dev/null) == true ]] \
            || die "$T/.alchemos exists and isn't a bare git repo; move it away first"
        ok "$T/.alchemos is already there ($(git --git-dir="$GD" rev-parse --short HEAD 2>/dev/null || echo '?')); not cloning again"
        return 0
    fi
    if ! have git; then
        ((DRY)) || die "git is missing"
        say "   [dry] git clone --bare $REPO_URL ~/.alchemos, move files in the way to ~/.alchemos-backup-$TS, check out"
        return 0
    fi
    local tmp
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/alchemos-clone.XXXXXX")
    # shellcheck disable=SC2064
    trap "rm -rf '$tmp'" EXIT
    say "   cloning $REPO_URL"
    git clone --quiet --bare --branch "$BRANCH" "$REPO_URL" "$tmp/repo" || die "clone failed"

    # What's in the way: every tracked path that already exists (moved aside, never overwritten), and
    # every folder the checkout will create (so --uninstall can take it away again).
    local -a paths conflicts=() newdirs=()
    local -A seen=()
    mapfile -d '' -t paths < <(git --git-dir="$tmp/repo" ls-tree -r -z --name-only HEAD)
    local p d
    for p in "${paths[@]}"; do
        d=$(dirname "$p")
        while [[ $d != . ]]; do
            if [[ -z ${seen[$d]+x} ]]; then
                seen[$d]=1
                if [[ -L $HOME/$d ]]; then
                    die "$T/$d is a symlink; git can't check files out through it. Replace it with a real folder first."
                elif [[ -e $HOME/$d && ! -d $HOME/$d ]]; then
                    conflicts+=("$d"); newdirs+=("$d")     # a file where a folder goes: moved aside, folder made
                elif [[ ! -e $HOME/$d ]]; then
                    newdirs+=("$d")
                fi
            fi
            d=$(dirname "$d")
        done
        [[ -e $HOME/$p || -L $HOME/$p ]] && conflicts+=("$p")
    done
    say "   ${#paths[@]} files to check out, ${#conflicts[@]} already in the way"

    if ((DRY)); then
        for p in "${conflicts[@]}"; do printf '   [dry] move ~/%s → ~/.alchemos-backup-%s/%s\n' "$p" "$TS" "$p"; done
        say "   [dry] move the clone to ~/.alchemos and check out ${#paths[@]} files"
        return 0
    fi
    # record the folders first (deepest last), then set things aside, then check out
    local sorted
    mapfile -t sorted < <(printf '%s\n' "${newdirs[@]}" | awk 'NF' | sort -u)
    for d in "${sorted[@]}"; do state_add dir "$d"; done
    for p in "${conflicts[@]}"; do
        [[ -e $HOME/$p || -L $HOME/$p ]] && set_aside "$p"
    done
    mv "$tmp/repo" "$GD"
    rm -rf "$tmp"; trap - EXIT
    state_add gitdir ".alchemos"
    git --git-dir="$GD" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
    configure_git quiet
    alc checkout -f -q || die "checkout failed (the repo is in ~/.alchemos; files that were in the way are in ~/$BACKUP)"
    for p in "${paths[@]}"; do
        [[ -e $HOME/$p || -L $HOME/$p ]] && state_add file "$(fingerprint "$HOME/$p")" "$p"
    done
    git --git-dir="$GD" fetch --quiet origin || true
    git --git-dir="$GD" branch --quiet --set-upstream-to="origin/$BRANCH" "$BRANCH" 2>/dev/null || true
    ok "checked out ${#paths[@]} files$( ((${#conflicts[@]})) && printf ', moved %d aside into ~/%s' "${#conflicts[@]}" "$BACKUP")"
}

# ── git settings ─────────────────────────────────────────────────────────────
set_config() {
    local key=$1 val=$2
    [[ $(git --git-dir="$GD" config --get "$key" 2>/dev/null) == "$val" ]] && return 0
    run git --git-dir="$GD" config "$key" "$val"
}
add_lines() {   # add_lines <file> <line…>: append the lines that aren't there yet
    local f=$1 l; shift
    for l in "$@"; do
        grep -qxF -- "$l" "$f" 2>/dev/null && continue
        if ((DRY)); then printf '   [dry] add to %s: %s\n' "${f/#$HOME/\~}" "$l"; continue; fi
        mkdir -p "$(dirname "$f")"; printf '%s\n' "$l" >> "$f"
    done
}
configure_git() {
    [[ ${1:-} == quiet ]] || step "Repo settings"
    if [[ ! -d $GD ]]; then ((DRY)) && say "   [dry] (after the clone) hooks, filter, excludes"; return 0; fi
    set_config status.showUntrackedFiles no
    set_config core.hooksPath "$HOME/.config/alchemos-hooks"
    # shellcheck disable=SC2016  # $HOME is for git's shell, not this one
    set_config filter.alchemos-code-theme.clean '$HOME/.local/bin/alchemos-code-settings-clean'
    set_config filter.alchemos-code-theme.smudge cat
    add_lines "$GD/info/attributes" "${ATTRIBUTES[@]}"
    add_lines "$GD/info/exclude" "${EXCLUDES[@]}"
    [[ ${1:-} == quiet ]] || ok "hooks, untracked files hidden, VS Code filter, excludes"
    return 0
}

# ── shell ────────────────────────────────────────────────────────────────────
comp_shell() {
    step "The alc command"
    [[ -f $HOME/.config/fish/functions/alc.fish ]] && ok "fish: alc comes with the dotfiles"
    local rc rel block tmp
    block=$(printf '%s\n%s\n%s' "$RC_BEGIN" "alias alc='git --git-dir=\$HOME/.alchemos --work-tree=\$HOME'" "$RC_END")
    for rel in .bashrc .zshrc; do
        rc=$HOME/$rel
        [[ -f $rc ]] || continue
        if grep -qxF -- "$RC_BEGIN" "$rc"; then ok "$T/$rel has the alias"; continue; fi
        if ((DRY)); then printf '   [dry] add the alc alias to ~/%s\n' "$rel"; continue; fi
        set_aside "$rel" copy
        tmp=$(mktemp); cat "$rc" > "$tmp"
        [[ -s $tmp && $(tail -c1 "$tmp" | od -An -c | tr -d ' ') != '\n' ]] && printf '\n' >> "$tmp"
        printf '%s\n' "$block" >> "$tmp"
        cat "$tmp" > "$rc"; rm -f "$tmp"
        state_add rcblock "$(sha "$rc")" "$rel"
        ok "added the alc alias to ~/$rel"
    done
    return 0
}

# ── templates ────────────────────────────────────────────────────────────────
comp_templates() {
    step "Templates (*.in)"
    if [[ ! -d $GD ]]; then ((DRY)) && say "   [dry] (after the clone) fill every tracked *.in"; return 0; fi
    local -a tpls; local t out tmp user
    user=$(id -un)
    mapfile -t tpls < <(alc ls-files '*.in')
    for t in "${tpls[@]}"; do
        [[ -f $HOME/$t ]] || continue
        if ! grep -qE '@(HOME|USER)@' "$HOME/$t"; then say "   ~/$t has no @HOME@ / @USER@: its own program fills it"; continue; fi
        out=${t%.in}
        alc check-ignore -q --no-index "$out" || later "$T/$out (from ~/$t) isn't git-ignored: add it to .gitignore"
        tmp=$(mktemp)
        sed -e "s|@HOME@|$HOME|g" -e "s|@USER@|$user|g" "$HOME/$t" > "$tmp"
        write_file "$out" "$tmp"
        rm -f "$tmp"
    done
    return 0
}

# ── caches ───────────────────────────────────────────────────────────────────
comp_caches() {
    step "Fonts and cursor"
    if have fc-cache; then
        note_new .cache/fontconfig
        run fc-cache -f >/dev/null; ok "font cache"
    else later "fc-cache missing (fontconfig): fonts appear after the packages step"; fi
    local build=$HOME/.config/alchemos-cursor/build.sh skin=$HOME/.config/quickshell/skins/alchemos accent=""
    [[ -f $skin/skin.json ]] && have python3 && accent=$(python3 -I -c \
        'import json,sys; print(json.load(open(sys.argv[1]))["presets"][0]["primary"].lstrip("#"))' "$skin/skin.json" 2>/dev/null || true)
    if [[ ! -f $build ]]; then ((DRY)) && say "   [dry] (after the clone) build the cursor"; return 0; fi
    if [[ -z $accent ]] || ! have rsvg-convert || ! have hyprcursor-util; then
        say "   cursor: built by the HUD on its first start (needs librsvg + hyprcursor)"; return 0
    fi
    local icons=$HOME/.local/share/icons
    if [[ -f $icons/ALCHEMOS/.alchemos-build ]]; then ok "cursor theme ALCHEMOS is built"; return 0; fi
    # build.sh also points GTK, xsettingsd, KDE and ~/.icons/default at it: keep the originals
    local rel
    for rel in .config/gtk-3.0/settings.ini .config/gtk-4.0/settings.ini .config/xsettingsd/xsettingsd.conf \
               .icons/default/index.theme .config/kcminputrc .config/dconf/user; do
        if [[ -f $HOME/$rel ]]; then
            state_has saved "$rel" || { set_aside "$rel" copy; state_add saved "$rel"; }
        else
            state_add file "-" "$rel"       # created by the build (if it is): removed again
        fi
    done
    # (gsettings writes the dconf database: ~/.config/dconf through dconf-service, ~/.cache/dconf without it)
    for rel in .local/share/icons/ALCHEMOS .local/share/icons/ALCHEMOS-reload .cache/alchemos-cursor .icons/default \
               .config/dconf .cache/dconf; do
        note_new "$rel"
    done
    mkdirs "$icons"
    run bash "$build" "$accent" animated 24 >/dev/null || { later "cursor build failed: the HUD retries on its first start"; return 0; }
    ok "cursor theme ALCHEMOS (#$accent)"
    say "   kitty, hyprlock and the lock backgrounds are written by the HUD's theme (Theme.qml) the first time it starts"
    return 0
}

# ── monitors ─────────────────────────────────────────────────────────────────
MON_REL=.config/hypr/alchemos/monitors.local.lua
comp_monitors() {
    step "Your screens (monitors.local.lua)"
    if [[ -f $HOME/$MON_REL ]]; then
        say "   ~/$MON_REL already exists:"; sed 's/^/     /' "$HOME/$MON_REL"
        ask "Keep it?" y && return 0
    fi
    if [[ -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] || ! have hyprctl || ! have jq; then
        say "   Hyprland isn't running here, so the screens can't be read."
        say "   Until then monitors.lua applies: screens it doesn't know get their preferred mode, placed automatically."
        later "screens: log into Hyprland, then run: alchemos-install --only monitors"
        return 0
    fi
    local json; json=$(hyprctl -j monitors all 2>/dev/null) || { later "hyprctl monitors failed; run alchemos-install --only monitors later"; return 0; }
    local -a rows
    mapfile -t rows < <(jq -r 'sort_by(.x) | .[] | select(.name != "IPAD") |
        [.name, (.description // ""), "\(.width)x\(.height)@\(.refreshRate * 100 | round / 100)", "\(.x)x\(.y)", (.scale|tostring), (.width / .scale | floor | tostring)] | @tsv' <<< "$json")
    ((${#rows[@]})) || { later "no screens reported; run alchemos-install --only monitors later"; return 0; }
    say "   Screens, left to right:"
    local i=1 r name desc mode pos scale lw
    for r in "${rows[@]}"; do
        IFS=$'\t' read -r name desc mode pos scale lw <<< "$r"
        printf '     %d) %-8s %-48s %s at %s, scale %s\n' "$i" "$name" "${desc:-(no description)}" "$mode" "$pos" "$scale"
        i=$((i + 1))
    done
    local order=() reorder=0
    for ((i = 1; i <= ${#rows[@]}; i++)); do order+=("$i"); done
    if ((!YES)) && [[ -t 0 ]] && ((${#rows[@]} > 1)) && ! ask "Is that left-to-right order right?" y; then
        local reply
        read -r -p "   Numbers left to right (e.g. 2 1 3): " reply
        read -r -a order <<< "$reply"
        local n
        for n in "${order[@]}"; do
            if ! [[ $n =~ ^[0-9]+$ ]] || ((n < 1 || n > ${#rows[@]})); then later "bad order '$reply'; screens skipped"; return 0; fi
        done
        ((${#order[@]} == ${#rows[@]})) || { later "order must list every screen; screens skipped"; return 0; }
        reorder=1
    fi
    # Workspaces: three per screen, left to right (1–3, 4–6, 7–9; a fourth screen gets 10). A laptop panel
    # is matched by its port name (eDP-1 doesn't move); other screens by make + model + serial.
    local tmp x=0 ws=1 out list k
    tmp=$(mktemp)
    {
        printf -- '-- This machine'"'"'s screens, written by alchemos-install (redo: alchemos-install --only monitors).\n'
        printf -- '-- Untracked. Replaces the desk block in monitors.lua; delete it to go back to that.\n'
        printf 'return {\n    monitors = {\n'
        for n in "${order[@]}"; do
            IFS=$'\t' read -r name desc mode pos scale lw <<< "${rows[$((n - 1))]}"
            if [[ $name == eDP* || $name == LVDS* || -z $desc ]]; then out=$name; else out="desc:$desc"; fi
            ((reorder)) && pos="${x}x0"
            x=$((x + lw))
            list=""
            for ((k = 0; k < 3 && ws <= 10; k++)); do list+="${list:+, }$ws"; ws=$((ws + 1)); done
            printf '        { output = "%s", mode = "%s", position = "%s", scale = %s, workspaces = { %s } },\n' \
                "${out//\"/\\\"}" "$mode" "$pos" "$scale" "$list"
        done
        printf '    },\n}\n'
    } > "$tmp"
    say "   It would write:"; sed 's/^/     /' "$tmp"
    if ask "Write ~/$MON_REL?" y; then
        write_file "$MON_REL" "$tmp"
        say "   Hyprland reads it at the next reload or login (it isn't watched): hyprctl reload, when you're ready"
    fi
    rm -f "$tmp"
    return 0
}

# ── downloads ────────────────────────────────────────────────────────────────
# fetch "<url>|<rel>|<sha256>[|replace]": download to $HOME/<rel> unless it's already there with that hash.
# A different file already there is kept (it may be yours), unless the entry says replace (a cache in a venv).
fetch() {
    local url rel want mode dst got
    IFS='|' read -r url rel want mode <<< "$1"
    dst=$HOME/$rel
    if [[ -f $dst ]]; then
        got=$(sha "$dst")
        if [[ $got == "$want" ]]; then ok "$T/$rel"; return 0; fi
        if [[ $mode != replace ]]; then
            later "$T/$rel is there but differs from the expected file; kept as it is"
            return 0
        fi
        say "   $T/$rel is damaged (not the expected file): downloading it again"
    fi
    mkdirs "$(dirname "$dst")"
    if ((DRY)); then printf '   [dry] download %s → ~/%s\n' "$url" "$rel"; return 0; fi
    say "   downloading $(basename "$rel")"
    local progress=(-sS); [[ -t 2 ]] && progress=(--progress-bar)    # no bar in the log
    if ! curl -fL --retry 3 -C - "${progress[@]}" -o "$dst.part" "$url"; then
        later "download failed: $url"; return 1
    fi
    got=$(sha "$dst.part")
    if [[ $got != "$want" ]]; then
        rm -f "$dst.part"; later "checksum mismatch for $(basename "$rel") (got $got); not installed"; return 1
    fi
    mv "$dst.part" "$dst"
    state_has file "$want" "$rel" || state_add file "$want" "$rel"
    ok "$T/$rel"
}

# ── orrin ────────────────────────────────────────────────────────────────────
comp_orrin() {
    step "Orrin (voice assistant)"
    local od=$HOME/.config/orrin data=$HOME/.local/share/orrin
    [[ -d $od ]] || { ((DRY)) && say "   [dry] (after the clone) set up Orrin"; return 0; }
    have uv || { later "Orrin skipped: uv is missing (install the packages first)"; return 0; }
    have curl || { later "Orrin skipped: curl is missing"; return 0; }
    # caches uv and Hugging Face create on the way (only recorded if they're new)
    # (onnxruntime keeps a small telemetry id in ~/.cache/Microsoft)
    local c; for c in .cache/uv .local/share/uv .cache/huggingface .cache/Microsoft; do note_new "$c"; done
    # 1. the Orrin venv
    if [[ ! -x $od/.venv/bin/python ]]; then
        note_new .config/orrin/.venv
        run uv venv --quiet --python 3.11 "$od/.venv" || { later "Orrin venv failed"; return 0; }
    fi
    if pins_met "$od/.venv/bin/python" "${ORRIN_PIP[@]}"; then
        ok "Orrin venv has its packages"
    else
        run uv pip install --quiet --python "$od/.venv/bin/python" "${ORRIN_PIP[@]}" || { later "Orrin packages failed"; return 0; }
    fi
    # 2. the Pocket TTS venv (PyTorch, CPU): Orrin's and Selene's voices
    local pv=$data/pocket-venv
    if [[ ! -x $pv/bin/python ]]; then
        note_new .local/share/orrin/pocket-venv
        run uv venv --quiet --python 3.11 "$pv" || { later "Pocket venv failed (voices fall back to Kokoro)"; }
    fi
    if pins_met "$pv/bin/python" "${POCKET_PIP[@]}"; then
        ok "Pocket TTS venv"
    else
        run uv pip install --quiet --python "$pv/bin/python" "${POCKET_PIP[@]}" \
            --extra-index-url https://download.pytorch.org/whl/cpu --index-strategy unsafe-best-match \
            || later "Pocket TTS install failed (voices fall back to Kokoro)"
    fi
    # 3. wake words (openWakeWord's own + the trained ones), voices, fallbacks
    local f
    for f in "${OWW_FILES[@]}" "${ORRIN_FILES[@]}"; do fetch "$f" || true; done
    # 4. models fetched by their libraries into the Hugging Face cache: Whisper base.en, the router's embedding
    #    model (and its intent vectors, router-minilm.npz), Pocket's weights
    say "   warming up the models (downloads into ~/.cache/huggingface once)"
    if ((DRY)); then
        say "   [dry] Whisper base.en, the router embeddings, Pocket TTS weights"
    else
        [[ -e $data/router-minilm.npz ]] || state_add file "-" .local/share/orrin/router-minilm.npz
        local hub=$HOME/.cache/huggingface/hub
        if cached "$hub/models--Systran--faster-whisper-base.en"; then ok "Whisper base.en"
        else warm "Whisper base.en" "Whisper base.en failed to download (Orrin retries on start)" \
            "$od/.venv/bin/python" -c 'from faster_whisper import WhisperModel; WhisperModel("base.en", device="cpu", compute_type="int8")'; fi
        if [[ -s $data/router-minilm.npz ]] && cached "$hub/models--sentence-transformers--all-MiniLM-L6-v2"; then ok "router embeddings"
        else warm "router embeddings" "router embeddings failed (Orrin builds them on start)" \
            "$od/.venv/bin/python" -c 'import sys; sys.path[:0] = ["mcp", "."]
from core import config as C, router_local as R
R.LocalRouter(C.Config(), record=False).warm()'; fi
        if [[ -x $pv/bin/python ]]; then
            if cached "$hub/models--kyutai--pocket-tts-without-voice-cloning"; then ok "Pocket TTS weights"
            else warm "Pocket TTS weights" "Pocket TTS weights failed to download (voices fall back to Kokoro)" \
                "$pv/bin/python" -I -c 'from pocket_tts import TTSModel; TTSModel.load_model()'; fi
        fi
    fi
    # 5. orrinctl on PATH, the service known to systemd
    local link=$HOME/.local/bin/orrinctl
    if [[ ! -e $link && ! -L $link ]]; then
        mkdirs "$HOME/.local/bin"
        run ln -s ../../.config/orrin/orrinctl "$link"
        ((DRY)) || state_add file "L:../../.config/orrin/orrinctl" .local/bin/orrinctl
    fi
    user_daemon_reload
    say "   Orrin's brain is Claude through your Claude Code login (Pro / Max, no API key): install Claude Code and"
    say "   run 'claude' once to log in. Optional: without it Orrin still does the local commands."
    return 0
}
# warm <done text> <failed text> <cmd…>: run in ~/.config/orrin (the router imports core/ from there)
warm() {
    local done=$1 failed=$2; shift 2
    if (cd "$HOME/.config/orrin" && PYTHONDONTWRITEBYTECODE=1 "$@") >/dev/null 2>&1; then ok "$done"; else later "$failed"; fi
}
# cached <hub model dir>: a Hugging Face download that finished (a snapshot with files in it)
cached() { [[ -n $(find "$1/snapshots" -mindepth 2 -print -quit 2>/dev/null) ]]; }
# pins_met <python> <name==version…>: every pinned package is installed at that version (read-only check)
pins_met() {
    local py=$1; shift
    [[ -x $py ]] || return 1
    "$py" -I -c '
import sys
from importlib.metadata import version, PackageNotFoundError
for pin in sys.argv[1:]:
    name, want = pin.split("==")
    try:
        have = version(name)
    except PackageNotFoundError:
        sys.exit(1)
    if have.split("+")[0] != want:
        sys.exit(1)' "$@" 2>/dev/null
}
user_daemon_reload() {
    if systemctl --user show-environment >/dev/null 2>&1; then
        run systemctl --user daemon-reload
    else
        say "   (no systemd user manager here: units load at your next login)"
    fi
    return 0
}

comp_llm() {
    step "Orrin's local model (Qwen3.5-9B, llama.cpp + Vulkan)"
    install_pkgs "llama.cpp" "${PKG_LLM[@]}" || { later "local model skipped: llama.cpp not installed"; return 0; }
    have curl || { later "local model skipped: curl is missing"; return 0; }
    say "   about 5.7 GB; resumes if interrupted"
    fetch "$LLM_FILE" || return 0
    user_daemon_reload
    say "   orrin-llm.service runs only while Orrin wants it; it starts in shadow mode (.github/docs/INSTALL.md → 4. Orrin → Local model)"
    return 0
}

# ── optional parts that have their own installers ────────────────────────────
run_fish_installer() {
    local f=$1 what=$2
    have fish || { later "$what skipped: fish is missing (install the packages first)"; return 0; }
    [[ -f $f ]] || { ((DRY)) && printf '   [dry] fish %s\n' "${f/#$HOME/\~}"; return 0; }
    say "   this runs ${f/#$HOME/\~}, which asks for sudo itself"
    ((DRY)) || ((YES)) || ask "Run it now?" y || { later "$what skipped: run fish ${f/#$HOME/\~} later"; return 0; }
    run fish "$f" || later "$what installer failed: see above, then run fish ${f/#$HOME/\~} again"
    return 0
}
comp_govee()  { step "Govee lights"; run_fish_installer "$HOME/.config/govee/install.fish" govee; return 0; }
comp_ipad()   { step "iPad screen"; run_fish_installer "$HOME/.config/hypr/ipad-install.fish" ipad; return 0; }
comp_sorter() {
    step "Downloads sorter"
    if systemctl --user is-enabled alchemos-sort.service >/dev/null 2>&1; then ok "alchemos-sort is enabled"; return 0; fi
    if ! systemctl --user show-environment >/dev/null 2>&1; then
        later "sorter: no systemd user manager here; after login run: systemctl --user enable --now alchemos-sort"; return 0
    fi
    run systemctl --user daemon-reload
    if run systemctl --user enable --now alchemos-sort.service; then
        ((DRY)) || state_add unit alchemos-sort.service
    else
        later "alchemos-sort didn't start: journalctl --user -u alchemos-sort"
    fi
    return 0
}
comp_gamemode() {
    step "GameMode"
    install_pkgs "gamemode" "${PKG_GAMEMODE[@]}" || return 0
    if ! id -nG | tr ' ' '\n' | grep -qx gamemode && getent group gamemode >/dev/null; then
        run_sudo usermod -aG gamemode "$(id -un)" && say "   group change takes effect at your next login"
    fi
    return 0
}
comp_vpn() {
    step "VPN"
    install_pkgs "vpn" "${PKG_VPN[@]}" || return 0
    if ((!DRY)) && [[ -x $HOME/.local/bin/alchemos-vpn ]]; then
        if "$HOME/.local/bin/alchemos-vpn" status >/dev/null 2>&1; then ok "alchemos-vpn answers"; else later "alchemos-vpn status failed"; fi
    fi
    say "   Proton: sign in once with 'protonvpn signin'. Other VPNs: ~/.config/alchemos-vpn/providers.json"
    return 0
}
fprint_reader() {
    # Known fingerprint vendors (Elan, Synaptics, Goodix, Validity, Upek, LighTuning, FPC, Focaltech, AuthenTec)
    have lsusb || return 1
    lsusb 2>/dev/null | grep -qiE 'ID (04f3:0c|06cb:00|27c6:|138a:|147e:|1c7a:|10a5:|2808:|08ff:)|fingerprint'
}
comp_fprint() {
    step "Fingerprint unlock"
    install_pkgs "fingerprint" "${PKG_FPRINT[@]}" || return 0
    run_fish_installer "$HOME/.config/hypr/fprint-install.fish" fprint
    return 0
}

# ── uninstall ────────────────────────────────────────────────────────────────
uninstall_check() {
    [[ -f $STATE ]] || die "this home folder wasn't set up by alchemos-install (no ~/.local/state/alchemos/install.state), so there's nothing it may undo. Nothing was changed."
    [[ $(head -n1 "$STATE") == "$STATE_MAGIC" ]] || die "install.state wasn't written by alchemos-install; nothing was changed"
    grep -qP '^gitdir\t\.alchemos$|^backup\t' "$STATE" || grep -qP '^file\t' "$STATE" \
        || die "install.state records nothing to undo; nothing was changed"
    # every path must stay inside $HOME
    if awk -F'\t' '$1!~/^#/ && $1!="id" && $1!="started" { p=$NF; if (p ~ /^\// || p ~ /(^|\/)\.\.(\/|$)/ || p=="") bad=1 } END { exit !bad }' "$STATE"; then
        die "install.state has a path outside your home folder; refusing"
    fi
    grep -qP '^id\t[0-9a-f]{16}$' "$STATE" || die "install.state has no install id; nothing was changed"
}

rm_dirs() {   # the created folders in $dirs (deepest first) that are empty now
    local d
    for d in "${dirs[@]}"; do
        [[ -d $HOME/$d && ! -L $HOME/$d ]] || continue
        # Python's bytecode cache from running the repo's code (git-ignored): only .pyc inside, or it stays
        if [[ -d $HOME/$d/__pycache__ ]] && [[ -z $(find "$HOME/$d/__pycache__" -mindepth 1 ! -name '*.pyc' -print -quit) ]]; then
            if ((DRY)); then printf '   [dry] rm -r %s/%s/__pycache__\n' "$T" "$d"; else rm -rf "${HOME:?}/$d/__pycache__"; fi
        fi
        if ((DRY)); then printf '   [dry] rmdir ~/%s (if empty)\n' "$d"; else rmdir "$HOME/$d" 2>/dev/null || true; fi
    done
    return 0
}

uninstall() {
    step "Uninstall"
    local backup; backup=$(awk -F'\t' '$1=="backup"{print $2; exit}' "$STATE")
    say "   This removes the files alchemos-install created (unchanged ones; changed ones are kept aside),"
    say "   puts back what it moved into ~/${backup:-(no backup)}, and deletes ~/.alchemos."
    say "   Packages and anything the govee / ipad / fprint installers put under /etc stay."
    ((DRY)) || ((YES)) || ask "Go ahead?" n || die "cancelled; nothing was changed"

    local kept=$HOME/.alchemos-uninstall-$TS keptn=0 type a b rel cur d
    local -a dirs
    # folders it created, deepest first (removed at the end, if empty)
    mapfile -t dirs < <(awk -F'\t' '$1=="dir"{print $2}' "$STATE" | awk '{print gsub("/","/"), $0}' | sort -rn | cut -d' ' -f2-)
    # 0. units it enabled
    while IFS=$'\t' read -r type a; do
        [[ $type == unit ]] || continue
        run systemctl --user disable --now "$a" || true
    done < "$STATE"
    # 1. files it created: removed if unchanged, kept aside if you changed them
    while IFS=$'\t' read -r type a b; do
        case $type in
            file)
                rel=$b
                [[ -e $HOME/$rel || -L $HOME/$rel ]] || continue
                cur=$(fingerprint "$HOME/$rel")
                if [[ $a == "-" || $cur == "$a" ]]; then
                    run rm -f "$HOME/$rel"
                else
                    say "   changed since the install, kept: ~/$rel → ${kept/#$HOME/\~}/$rel"
                    ((DRY)) || { mkdir -p "$kept/$(dirname "$rel")"; mv "$HOME/$rel" "$kept/$rel"; }
                    keptn=$((keptn + 1))
                fi ;;
            tree)
                [[ -e $HOME/$a ]] && run rm -rf "${HOME:?}/$a" ;;
            rcblock)
                rel=$b
                [[ -f $HOME/$rel ]] || continue
                if [[ $(sha "$HOME/$rel") == "$a" && -f $HOME/$backup/$rel ]]; then
                    : # unchanged since: the original comes back from the backup below
                    run rm -f "$HOME/$rel"
                else
                    say "   ~/$rel changed since the install: removing only the alc block"
                    ((DRY)) || sed -i "/^$(printf '%s' "$RC_BEGIN" | sed 's/[]\/$*.^[]/\\&/g')\$/,/^$(printf '%s' "$RC_END" | sed 's/[]\/$*.^[]/\\&/g')\$/d" "$HOME/$rel"
                    # keep the edited file: don't restore the backup over it
                    ((DRY)) || sed -i "/^copy\t$(printf '%s' "$rel" | sed 's/[]\/$*.^[]/\\&/g')\$/d" "$HOME/$backup/MANIFEST" 2>/dev/null || true
                fi ;;
            saved)
                # changed by the install (templates, cursor settings): the original comes back below
                [[ -e $HOME/$a ]] && run rm -f "$HOME/$a" ;;
        esac
    done < "$STATE"
    # 2. the repo
    if [[ -d $GD ]] && grep -qP '^gitdir\t\.alchemos$' "$STATE"; then
        [[ $(git --git-dir="$GD" rev-parse --is-bare-repository 2>/dev/null) == true ]] && run rm -rf "$GD"
    fi
    # 3. folders it created, if they're empty now (a file it moved aside may need the path back)
    rm_dirs
    # 4. everything it moved aside comes back
    if [[ -n $backup && -f $HOME/$backup/MANIFEST ]]; then
        local how
        while IFS=$'\t' read -r how rel; do
            [[ -e $HOME/$backup/$rel || -L $HOME/$backup/$rel ]] || continue
            if [[ -e $HOME/$rel || -L $HOME/$rel ]]; then
                warn "$T/$rel exists again; its original stays in ~/$backup/$rel"; continue
            fi
            if ((DRY)); then printf '   [dry] restore ~/%s\n' "$rel"; continue; fi
            mkdir -p "$HOME/$(dirname "$rel")"
            mv "$HOME/$backup/$rel" "$HOME/$rel"
        done < "$HOME/$backup/MANIFEST"
        if ((!DRY)); then
            rm -f "$HOME/$backup/MANIFEST"
            find "$HOME/$backup" -depth -type d -empty -delete 2>/dev/null || true
            [[ -e $HOME/$backup ]] && warn "some originals couldn't go back; they're in ~/$backup"
        fi
    fi
    # 5. the record itself (a copy of the log goes to /tmp), then the folders it created
    if ((!DRY)); then
        local copy="${TMPDIR:-/tmp}/alchemos-uninstall-$TS.log"
        ((keptn)) && say "   $keptn changed file(s) kept in ${kept/#$HOME/\~}"
        say "   log: $copy"
        cp "$LOG" "$copy" 2>/dev/null || true
        rm -f "$STATE" "$LOG"
        rm_dirs
    fi
    ok "uninstalled"
}

# ── main ─────────────────────────────────────────────────────────────────────
start_log() {
    ((DRY)) && return 0
    local had_state=0 d missing=()
    [[ -f $STATE ]] && had_state=1
    d=$STATE_DIR
    while [[ $d == "$HOME"/* && ! -e $d ]]; do missing=("$d" "${missing[@]}"); d=$(dirname "$d"); done
    mkdir -p "$STATE_DIR"
    if ((!had_state)) && ((!UNINSTALL)); then
        printf '%s\n' "$STATE_MAGIC" > "$STATE"
        state_add id "$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
        state_add started "$TS"
        for d in "${missing[@]}"; do state_add dir "${d#"$HOME"/}"; done
    fi
    printf '\n===== alchemos-install %s, %s =====\n' "$TS" "$*" >> "$LOG"
    printf '%s\n' "${PRE[@]}" >> "$LOG"
    exec > >(tee -a "$LOG") 2>&1
    LOGGING=1
}

finish() {
    step "Done"
    ((DRY)) && say "   (dry run: nothing was changed)"
    if ((${#WARNINGS[@]})); then
        say "   Still to do:"
        local w; for w in "${WARNINGS[@]}"; do say "     • $w"; done
    fi
    cat <<EOF

   Next:
     1. Log out, and at the login screen pick the "Hyprland" session (not "Hyprland (uwsm-managed)").
     2. Super+Space opens the launcher; Super+comma opens Settings.
     3. If something's off: alchemos-rescue status   (from a TTY too: Ctrl+Alt+F3)
     Undo all of this: alchemos-install --uninstall
     Log: ~/.local/state/alchemos/install.log
EOF
    [[ -n $BACKUP ]] && say "     Files that were in the way: ~/$BACKUP"
    return 0
}

main() {
    if ((UNINSTALL)); then
        uninstall_check
        if ((!DRY)); then
            exec > >(tee -a "$LOG") 2>&1
            LOGGING=1
            printf '\n===== alchemos-install --uninstall %s =====\n' "$TS"
        fi
        uninstall
        return
    fi
    preflight
    if ((!DRY)); then start_log "$(quote "${ORIG_ARGS[@]}")"; fi
    ((DRY)) && say "   dry run: printing what would happen, changing nothing"
    local c
    for c in "${COMPONENTS[@]}"; do
        if [[ $c == fprint ]] && ! in_list fprint "${ONLY[@]}" && ! fprint_reader; then
            WANT[$c]=0; continue
        fi
        if choose "$c"; then WANT[$c]=1; else WANT[$c]=0; fi
    done
    for c in "${COMPONENTS[@]}"; do
        ((WANT[$c])) || continue
        case $c in
            git) configure_git ;;
            *) "comp_$c" ;;
        esac
    done
    finish
}
main
