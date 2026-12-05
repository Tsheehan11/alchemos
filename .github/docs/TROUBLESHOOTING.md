# Troubleshooting

[← Back to the README](../README.md)

**First stop for anything:** `alchemos-rescue status` (changes nothing, works from a TTY too).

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

**Headphone EQ.** `alchemos-eq status` says whether it's on, running, and in front of the XM4
(`pw-link -l | grep -A2 alchemos_eq` shows the links; `journalctl --user -u alchemos-eq` the log).
"Waiting for the WH-1000XM4" with the headphones connected means the match failed: it looks for an A2DP
sink whose description is exactly `WH-1000XM4`, so renaming the headphones in Bluetooth settings breaks it
(rename them back, or change `TARGET` in `~/.local/bin/alchemos-eq`). Sound odd? Check the Sony app's EQ is
off / flat. A WirePlumber restart restarts the EQ too (the unit is `PartOf` it), which pauses Spotify once.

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
