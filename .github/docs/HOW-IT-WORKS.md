# How the pieces talk

[← Back to the README](../README.md)

Everything (keybinds, scripts, Orrin) goes through the same doors, mostly `qs ipc call`. This page is for reading the code or adding to it; you don't need it to use the desktop.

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
        VO[Pocket TTS / Kokoro → effects]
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

## Quickshell IPC: the backbone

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
| `season` | `set off\|auto\|always`, `pack <id>`, `status`, `clear` (snowballs and snowmen melt away on every screen), `fill` / `stage` (tests: full piles; two snowmen and four balls) | scripts, testing |

```sh
qs ipc call widgets add clock diag top-right '{"tz":"America/New_York"}'
qs ipc call vpn toggle proton
qs ipc call theme preset iron          # the old names work too ("mark iii" → IRON)
qs ipc call theme exportTheme aurum    # → ~/.config/alchemos/themes/aurum.theme.json
qs ipc call theme importTheme aurum    # saved as AURUM II (a taken name gets a numeral)
```

`export` and `import` are JavaScript keywords, so a QML IPC function can't take those names; hence
`exportTheme` / `importTheme`.

## The theme fan-out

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

## The helper daemons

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

## Orrin ↔ everything

Orrin never gets a shell. Claude sees only MCP tools: the local **alchemos** server
(`orrin/mcp/alchemos_tools.py`, 51 typed tools, with the logic and validation in `alchemos_actions.py`)
plus whatever you add to `servers.json`. Those tools act through the same doors as you do:
`qs ipc call` for themes, widgets, VPN and lock; `hyprctl` for apps, windows and workspaces;
`alchemos-govee` for lights; `playerctl` / `wpctl` for media. Orrin reports its own state back with
`qs ipc call orrin …`, which drives the on-screen toast.

The same server works in the Claude Code CLI too:

```sh
claude mcp add alchemos -- ~/.config/orrin/.venv/bin/python ~/.config/orrin/mcp/alchemos_tools.py
```

---

# Extend it

## Add an Orrin tool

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

## Add a launcher entry

Settings → LAUNCHER → add, or edit `launcherApps` in `settings.json` (see
[the entry format](CUSTOMIZE.md#radial-launcher-entries)). To change the first-run defaults, edit `defaults()`
in `quickshell/LauncherApps.qml`.

## Add a theme preset

- **For you:** pick swatches in Settings → APPEARANCE and save with a name, or build one in the
  [theme editor](CUSTOMIZE.md#theme-editor-crucible). Stored in `customPresets`:
  `[{ "name": "MIDNIGHT", "primary": "#7aa2ff", "secondary": "#ff9e64", "background": "#05060f" }]`
  (plus optional `glyph`, `tokens`, `glow`, `targets`).
- **Built in for everyone:** add a line (with its `glyph`) to `presets` in `quickshell/Skin.qml`. Orrin picks it up
  automatically through `qs ipc call theme presets`.

## Add an MCP server (`servers.json`)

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

## Add a widget type or game

- Widget: one QML file in `quickshell/widgets/` (copy `Stopwatch.qml`). `Widgets.qml` picks up
  every file there as a type; add it to the `widget_add` tool's `Literal` if Orrin should make it.
- Game: a regex line in `~/.config/alchemos-game/games.conf` (`hyprctl clients | grep class`).
