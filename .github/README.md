# AlchemOS

> *Solve et coagula*: dissolve, then bind.

An alchemy-of-metals desktop for **Hyprland** on Arch / CachyOS: a HUD of glowing, etched sigils built
with **Quickshell**, and a local voice assistant that runs everything through **Claude**.

The old alchemists worked in two motions. *Solve*: break a thing down to what it is made of.
*Coagula*: bind it back together, purified. This desktop follows that rule. Every colour, screen,
light and voice can be taken apart and changed, and every piece can drive every other one.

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

## What you get

- **The look:** an alchemical-circle clock, six metal themes (☉ Aurum ☽ Argent ♂ Iron ♀ Verdigris ☿ Mercury
  ♄ Lead) plus your own from a theme editor, and a sealed-vault lock screen. One theme change recolours
  everything: HUD, borders, lock screen, kitty, VS Code, the cursor and the room's LED strip.
- **The desk:** a radial app launcher, a 3D workspace overview, a control center, a diagnostics wall and an
  audio deck with a visualizer, each on the screen that suits it. Dock or undock and everything moves
  to the right place, with each setup remembering its own layout and theme.
- **The assistant:** say **"Hey Orrin"** ☉ (a dry, well-read butler) or **"Hey Selene"** ☽ (calm, brief, a
  little cryptic). One assistant with two voices: it runs the desk, music, lights and calendar, with
  everyday commands handled locally and the rest by Claude.
- **The extras:** desktop widgets, Govee light sync, a VPN switch, the ATHANOR (a gaming mode that clears
  the decks when a game starts), a Downloads folder that sorts itself, numpad workspace keys and the iPad
  as an extra screen.

## Install

On a fresh Arch or CachyOS install, as your own user (not root). Download the script, read it, then run it:

```sh
curl -fsSLo alchemos-install.sh https://raw.githubusercontent.com/Tsheehan11/alchemos/main/.local/share/alchemos/install.sh
less alchemos-install.sh && bash alchemos-install.sh
```

It asks before every optional part and every `sudo`, backs up anything it would replace, and
`alchemos-install --uninstall` puts it all back. Then log in to the **Hyprland** session (not the uwsm one).

**Needs:** Hyprland 0.56+ (Lua config), Quickshell 0.3, PipeWire. Orrin's Claude side is optional and uses
your `claude` CLI login (Pro / Max), with no API key.

→ **[Full install guide](docs/INSTALL.md)**: every flag and component, what it changes, and the manual steps.

## First five minutes

| Keys | Does |
| --- | --- |
| `Super + Space` | The radial launcher (type to search) |
| `Super + C` | Control center: Wi-Fi, Bluetooth, VPN, lights, Orrin… |
| `Super + ,` | Settings: nearly everything is a toggle here |
| `Super + Tab` | Workspace overview |
| `Super + Return` | Terminal (kitty) |
| `Super + 1…9` | Workspaces (the numpad works too, no modifier) |
| `Super + L` | Lock: the vault seals |
| "Hey Orrin…" | Try *"set the theme to Iron"*, *"timer for 10 minutes"*, *"DJ for me"* |

Something off? `alchemos-rescue status` (works from a TTY too) or the [troubleshooting guide](docs/TROUBLESHOOTING.md).

## Guides

| Guide | Read it when you want to… |
| --- | --- |
| [Install](docs/INSTALL.md) | install, uninstall, or set it up by hand |
| [Keybinds](docs/KEYBINDS.md) | see every shortcut |
| [Make it yours](docs/CUSTOMIZE.md) | change themes, screens, the launcher, widgets, lights, the iPad screen, seasons, the Downloads sorter |
| [The assistant](docs/ORRIN.md) | learn what Orrin and Selene can do, their voices, Spotify and DJ mode |
| [How it works](docs/HOW-IT-WORKS.md) | read the code, script it over IPC, or add a tool, widget or theme |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | fix the config, the lock screen, the fingerprint reader, the lid |
| [Skins](../.config/quickshell/docs/SKINS.md) · [Seasons](../.config/quickshell/docs/SEASONS.md) | make a new look, or a seasonal layer |

## Safety, briefly

Orrin never gets a shell. Claude only sees typed tools, and asks for a spoken yes before anything you
can't undo (power, closing windows, deleting, sending a message). Secrets live in the system keyring,
never in the repo. The installer never runs `sudo` without showing you the command first.

## Roadmap

Orrin's next step is from the desk to the house. Each of these is a new MCP server; the core loop doesn't change.

- [ ] **Mail:** drafts and sending, always with a spoken yes (calendar and mail reads already work)
- [ ] **Smart home:** Nest thermostat, more lights, scenes tied to theme presets
- [ ] **Phone** through KDE Connect, **remote** through Tailscale
- [ ] **Hardware:** ESP32 sensors and a physical sigil status light
- [ ] Proactive briefings: a morning summary at login, reminders spoken at the desk
- [ ] More skins, and a skin editor

## License

MIT (see [LICENSE](../LICENSE)), except the bundled Cinzel and Marcellus fonts (SIL OFL, licences in
their folders). Orrin's downloadable voice and wake-word files have their own terms, listed in the
[orrin-assets-1 release](https://github.com/Tsheehan11/alchemos/releases/tag/orrin-assets-1).

<sub>Sounds in `quickshell/sounds/` are synthesized from scratch. Built with help from Claude.</sub>
