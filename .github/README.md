# AlchemOS

> *Solve et coagula*: dissolve, then bind.

An alchemy-of-metals desktop for **Hyprland** on Arch / CachyOS: a HUD of glowing, etched sigils built
with **Quickshell**, and **ORRIN**, a local-first voice assistant. It hears, understands and speaks
on the laptop itself, and only calls on **Claude** when a request needs real reasoning.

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

---

## ORRIN ☉ · SELENE ☽

One assistant with two voices, named for the two great metals of the work. **ORRIN**, the sun and gold,
is a dry, well-read butler who answers by default. **SELENE**, the moon and silver, is calm, brief and a
little cryptic. Same brain, tools and memory; "Hey Orrin" or "Hey Selene" wakes the one you call.

Most of what you ask never leaves the laptop. Each request goes down a ladder and stops at the first
step that can handle it:

```mermaid
flowchart LR
    W["'Hey Orrin'<br/>custom wake word"] --> S["speech to text<br/>faster-whisper, local"]
    S --> F{"fast path<br/>regex · 5–40 ms"}
    F -- no match --> R{"router<br/>local embeddings<br/>learns from you"}
    R -- unsure --> L{"local model<br/>Qwen3.5-9B on the iGPU<br/>optional"}
    L -- needs reasoning --> C["Claude<br/>Haiku / Sonnet"]
    F & R & L & C --> T["51 typed tools<br/>desk · music · lights · calendar"]
    T --> V["Pocket TTS<br/>original voices, local"]
```

- **Wake words trained from scratch.** "Hey Orrin" and "Hey Selene" are custom openWakeWord models,
  trained on about 200,000 generated clips. No one's real voice is in them.
- **Original voices.** Both were designed from written descriptions, then run locally with Pocket TTS.
  The voice effect follows the output: headphones, the laptop's speakers and a Bluetooth speaker each
  get their own.
- **A router that gets better with use.** Everyday phrasings ("give the music a rest", "louder voice
  please") are matched by meaning, on the laptop. When you correct a miss, it learns; when it isn't
  sure, it asks "Did you mean…?" instead of guessing.
- **A local model that earns its place.** The optional Qwen3.5-9B tier starts in shadow: it proposes,
  Claude acts, and the two are compared. Only the kinds of request where it keeps agreeing get handed over.
- **Claude for the hard part.** Through the Agent SDK on your own Pro / Max login (no API key): Haiku by
  default, Sonnet for planning and explaining. About 0.6–1 s from the end of your sentence to a reply on
  the fast path, 2–3 s through Claude.
- **It does real things.** Themes, screens, widgets, windows and workspaces; Spotify, with a DJ mode that
  builds sets from your listening; the Govee lights; the VPN; Google Calendar, Gmail and a university
  Outlook feed; a coursework tracker it can read and update.

→ [Everything Orrin can do](docs/ORRIN.md)

---

## The desktop

### One theme, everywhere

Six built-in metals (☉ Aurum ☽ Argent ♂ Iron ♀ Verdigris ☿ Mercury ♄ Lead) and as many of your own as you
like. Choosing one *ignites* it: the metal's sign flares across the HUD, and the change spreads to
**seven places at once**: the HUD, Hyprland's borders, a lock-screen picture for each monitor, every open
kitty window, VS Code, a cursor theme rebuilt in the new colour, and a Govee LED strip that wipes to it
segment by segment.

The **CRUCIBLE** theme editor goes further: every derived colour, the terminal's 16 ANSI colours, per-target
overrides, a WCAG contrast check, and a live preview with a 15-second keep-or-revert, like a display change.

### Two looks

**ALCHEMOS** is the etched, glowing one in the pictures above. **GOUACHE** is its opposite: flat pastel paint on
paper, with a brushed-ring clock, misty hills, and its own icons and cursors, in six themes that each come in
light and dark. Pick one in Settings; your own colours follow you into both, repainted to suit.

<table>
  <tr>
    <td><img src="screenshots/gouache.png" alt="The GOUACHE skin in light mode: a clock ringed with pink brush strokes over misty hills, the control center and notifications on warm paper"></td>
    <td><img src="screenshots/gouache-dark.png" alt="The same GOUACHE desktop in dark mode: dusk hills and chalky colours on deep plum"></td>
  </tr>
</table>

A skin is one folder, so you can [make your own](../.config/quickshell/docs/SKINS.md), or start from one of these in
the **FORGE** skin editor: its wording, signs, surfaces and lettering change across the whole HUD as you edit.

### A desk that rearranges itself

Screens get a job by position, not port name: an alchemical-circle clock, a diagnostics wall and an audio
deck with a visualizer. Dock or undock and everything moves to the right screen. Each setup (home desk,
laptop alone, a TV) remembers its own layout, mode and **theme**, so the laptop can be silver on the road
and gold at the desk. Windows never get stranded on a screen that's gone: a settle gate re-homes them
first. An **iPad** works as a wireless extra screen through Sunshine and Moonlight, over home Wi-Fi, a
hotspot the laptop makes, or Tailscale.

### The ATHANOR: gaming mode

The alchemist's furnace that keeps a steady fire. When a game window opens (Steam, or Epic through Heroic,
including games installed on the Windows side), the desk clears for it: blur and animations off, the
performance power profile, the HUD paused, the wake word paused, do-not-disturb on, and a telemetry wall
(load, clocks, temperatures, fans, power) on a screen the game isn't using. It all comes back when the
game closes.

### The small things

A radial launcher and a 3D workspace carousel · desktop widgets you drag anywhere (calendar agenda,
coursework due, timers, weather, now playing, Claude usage) · a **Downloads** folder that sorts itself
and clears installers once they're installed · **Peek** to see the desktop without leaving a workspace ·
numpad workspace keys · a headphone EQ (AutoEq) that applies only to the Sony headphones · a screenshot tool with annotation · a sealed-vault lock with fingerprint unlock ·
an optional seasonal layer: in winter, snow piles on your windows and you can roll it into snowmen that slowly melt (or smash them with the cursor).

→ [Make it yours](docs/CUSTOMIZE.md)

---

## Under the hood

| | |
| --- | --- |
| **Size** | 250+ commits · about 25,000 lines of QML and 35,000 of Python |
| **Backbone** | Keybinds, scripts and Orrin all go through the same `qs ipc` calls, so nothing has a private side door |
| **Skins** | The whole look is a swappable folder: ALCHEMOS, GOUACHE or your own. Render tests check every skin on each commit that touches the HUD |
| **Safety net** | 32 test suites, a router evaluation (zero wrong actions allowed) and the skin renders run in a pre-commit hook |
| **Installer** | One script, tested end to end in a fresh Arch container: dry-run, backups and an exact uninstall |
| **Hyprland** | The newer Lua config, split into modules, with a rescue path from a TTY if one breaks |

```mermaid
flowchart LR
    You["Keys · voice · mouse"] --> IPC{{"qs ipc"}}
    Orrin["ORRIN<br/>MCP tools"] --> IPC
    IPC --> HUD["Quickshell HUD<br/>Theme · Roles · Profiles · Widgets"]
    HUD --> Sinks["Hyprland · lock screens · kitty<br/>VS Code · cursor · Govee strip"]
    Daemons["alchemos-govee · vpn · game · sort"] <--> IPC
```

→ [How the pieces talk, and how to add your own](docs/HOW-IT-WORKS.md)

---

## Install

On a fresh Arch or CachyOS install, as your own user (not root). Download the script, read it, then run it:

```sh
curl -fsSLo alchemos-install.sh https://raw.githubusercontent.com/Tsheehan11/alchemos/main/.local/share/alchemos/install.sh
less alchemos-install.sh && bash alchemos-install.sh
```

It asks before every optional part (Orrin, the local model, lights, iPad, fingerprint…) and before every
`sudo`, backs up anything it would replace, and `alchemos-install --uninstall` puts it all back. Then log
in to the **Hyprland** session (not the uwsm one).

**Needs:** Hyprland 0.56+, Quickshell 0.3, PipeWire. Claude is optional: without a `claude` login, Orrin
still does everything local.

→ [Full install guide](docs/INSTALL.md): every flag and component, what it changes, and the manual steps.

## First five minutes

| Keys | Does |
| --- | --- |
| `Super + Space` | The radial launcher (type to search) |
| `Super + C` | Control center: Wi-Fi, Bluetooth, VPN, lights, Orrin… |
| `Super + ,` | Settings: nearly everything is a toggle here |
| `Super + Tab` | Workspace carousel |
| `Super + Return` | Terminal (kitty) |
| `Super + 1…9` | Workspaces (the numpad works too, no modifier) |
| `Super + L` | Lock: the vault seals |
| "Hey Orrin…" | Try *"set the theme to Iron"*, *"timer for 10 minutes on the second monitor"*, *"DJ for me"* |

Something off? `alchemos-rescue status` (works from a TTY too) or [Troubleshooting](docs/TROUBLESHOOTING.md).

## Guides

| Guide | Read it when you want to… |
| --- | --- |
| [Install](docs/INSTALL.md) | install, uninstall, or set it up by hand |
| [Keybinds](docs/KEYBINDS.md) | see every shortcut |
| [Make it yours](docs/CUSTOMIZE.md) | change themes, screens, the launcher, widgets, lights, the iPad screen, seasons, the Downloads sorter |
| [The assistant](docs/ORRIN.md) | see what Orrin and Selene can do, their voices, Spotify and DJ mode |
| [How it works](docs/HOW-IT-WORKS.md) | read the code, script it over IPC, or add a tool, widget or theme |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | fix the config, the lock screen, the fingerprint reader, the lid |
| [Skins](../.config/quickshell/docs/SKINS.md) · [Seasons](../.config/quickshell/docs/SEASONS.md) | make a new look, or a seasonal layer |

## Safety

Orrin never gets a shell. Every model, local or Claude, only sees typed tools, and Orrin itself (not the
model) requires a spoken yes before anything you can't undo: power, closing windows, deleting, sending a
message. Tool output is treated as data, never as instructions. Secrets live in the system keyring, and
the local model only listens on the laptop itself, behind a key. The installer never runs `sudo` without
showing you the command first.

## Roadmap

Orrin's next step is from the desk to the house. Each of these is a new MCP server; the core loop doesn't change.

- [ ] **Mail:** drafts and sending, always with a spoken yes (calendar and mail reads already work)
- [ ] **Smart home:** Nest thermostat, more lights, scenes tied to theme presets
- [ ] **Phone** through KDE Connect, **remote** through Tailscale
- [ ] **Hardware:** ESP32 sensors and a physical sigil status light
- [ ] Proactive briefings: a morning summary at login, reminders spoken at the desk
- [ ] More skins

## License

MIT (see [LICENSE](../LICENSE)), except the bundled Cinzel and Marcellus fonts (SIL OFL, licences in
their folders). Orrin's downloadable voice and wake-word files have their own terms, listed in the
[orrin-assets-1 release](https://github.com/Tsheehan11/alchemos/releases/tag/orrin-assets-1).

<sub>Sounds in `quickshell/sounds/` are synthesized from scratch. Built with help from Claude.</sub>
