# Keybinds

[← Back to the README](../README.md)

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
