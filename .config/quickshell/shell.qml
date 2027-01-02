// AlchemOS — Quickshell entry point
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // started here so it watches from login (FprintWatch.qml)
    readonly property bool fprintWatching: FprintWatch.watching
    // started here so the project tracker cache refreshes with or without a widget up (ProjectsFeed.qml)
    readonly property bool projectsAuto: ProjectsFeed.auto
    // started here so a crash's leftovers (hotspot, open port, Wi-Fi band) are undone at login (IPad.qml)
    readonly property string ipadState: IPad.state
    // started here so the numpad workspace binds follow the setting from login (Numpad.qml)
    readonly property bool numpadOn: Numpad.on
    // started here so a camera's SD card is noticed from login (Sd.qml)
    readonly property bool sdCard: Sd.card !== null

    // Animated hologram background, on every screen
    Variants {
        model: Quickshell.screens
        GridBackground {}
    }

    // Top bar on every screen
    Variants {
        model: Quickshell.screens
        Bar {}
    }

    // What each screen shows (Roles.shows: Settings → Display, Super+Shift+V). A panel only
    // exists on the screens showing it, so a NONE screen runs no timers / cava / stats for itself.
    Variants {
        model: Quickshell.screens
        Scope {
            id: slot
            required property var modelData
            readonly property string shows: Roles.shows(modelData)
            LazyLoader { active: slot.shows === "clock"; HudWindow { modelData: slot.modelData } }       // the skin's clock (Skin.clockUrl)
            LazyLoader {                                                                                  // diagnostics wall / combat telemetry
                active: slot.shows === "stats" || Perf.telemetryScreen === slot.modelData.name
                DiagPanel { modelData: slot.modelData }
            }
            LazyLoader { active: slot.shows === "music"; MediaPanel { modelData: slot.modelData } }       // audio deck
        }
    }

    // Desktop widgets: clocks, timers, now playing, stats, notes (Widgets.qml)
    Variants {
        model: Quickshell.screens
        WidgetLayer {}
    }
    Variants {                  // right-click the empty desktop → pick a widget
        model: Quickshell.screens
        WidgetMaker {}
    }

    // Seasons (Season.qml, docs/SEASONS.md): the pack's overlay over the windows, only while a season is on
    LazyLoader {
        active: Season.present             // stays while a turned-off season's snow melts
        Variants {
            model: Quickshell.screens
            SeasonLayer {}
        }
    }

    // The cursor trail (Trail.qml): only while it's switched on and docked
    LazyLoader {
        active: Trail.present
        Variants {
            model: Quickshell.screens
            CursorTrail {}
        }
    }

    // Overlays: radial launcher, app search, Orrin pop-up
    Variants {
        model: Quickshell.screens
        Launcher {}
    }
    Variants {
        model: Quickshell.screens
        AppSearch {}
    }
    Variants {
        model: Quickshell.screens
        OrrinToast {}
    }
    Variants {                  // ORRIN console (Super + J): conversations, typed requests, tasks
        model: Quickshell.screens
        OrrinApp {}
    }
    Variants {                  // the glow around a window Orrin is working (stage 4, core/control.py)
        model: Quickshell.screens
        OrrinControl {}
    }
    Variants {
        model: Quickshell.screens
        DisplayConfirm {}
    }
    Variants {
        model: Quickshell.screens
        ThemeConfirm {}             // theme editor PREVIEW: keep / revert in 15 s (ThemeEdit.qml)
    }
    Variants {
        model: Quickshell.screens
        Osd {}
    }
    Variants {
        model: Quickshell.screens
        GameToast {}
    }
    Variants {                  // screenshot shutter + "CAPTURE SAVED" toast (Shot.qml)
        model: Quickshell.screens
        ShotFlash {}
    }
    Variants {
        model: Quickshell.screens
        ShotToast {}
    }
    Variants {                  // desktop notifications (Notifications.qml), on the main-role screen
        model: Quickshell.screens
        NotifPopups {}
    }

    Variants {
        model: Quickshell.screens
        ControlCenter {}
    }
    Variants {                  // the camera's SD card → iPhone (Sd.qml)
        model: Quickshell.screens
        SdPicker {}
    }
    Variants {
        model: Quickshell.screens
        Settings {}
    }
    Variants {
        model: Quickshell.screens
        Overview {}
    }
    Variants {
        model: Quickshell.screens
        PowerMenu {}
    }
    Variants {
        model: Quickshell.screens
        SecurityDoors {}
    }
    Variants {                  // skin transitions and the preset ignite (IgniteState.qml)
        model: Quickshell.screens
        Ignite {}
    }

    //   qs ipc call widgets add clock diag top-right '{"tz":"America/New_York","label":"New York"}'
    //   qs ipc call widgets add timer current - '{"minutes":10,"label":"tea"}'
    //   qs ipc call widgets remove clock3 | clock | clock:diag
    //   qs ipc call widgets move weather "monitor 2" top-right -  |  move weather laptop 0.5 0.5  |  move clock - 1200 300
    //   qs ipc call widgets list | clear diag | clear all | pin clock true | resize stats huge | reset | types
    // Screens: main | diag | media / laptop | monitor N | a port or description | current; "-" keeps it.
    // move x y: a named position (y "-"), fractions 0–1 of the room on that screen, or pixels.
    IpcHandler {
        target: "widgets"
        function add(type: string, screen: string, position: string, params: string): string {
            let p = {};
            if (params && params !== "-") { try { p = JSON.parse(params); } catch (e) { return JSON.stringify({ ok: false, error: "params must be JSON" }); } }
            return JSON.stringify(Widgets.add(type, screen, position, p));
        }
        function remove(query: string): string { return JSON.stringify(Widgets.remove(query)) }
        function move(query: string, screen: string, x: string, y: string): string { return JSON.stringify(Widgets.move(query, screen, x, y)) }
        function reset(): string { return JSON.stringify(Widgets.reset()) }
        function pin(query: string, on: string): string { return JSON.stringify(Widgets.pin(query, on === "true" || on === "on" || on === "1")) }
        function resize(query: string, size: string): string { return JSON.stringify(Widgets.resize(query, size)) }   // small | normal | large | huge | bigger | smaller | 1.3
        function clear(screen: string): string { return JSON.stringify(Widgets.clear(screen)) }
        function list(): string { return JSON.stringify({ ok: true, docked: Roles.docked, current: Widgets.currentRole(), widgets: Widgets.list() }) }
        function types(): string { return JSON.stringify({ types: Widgets.types, positions: Widgets.positions, screens: Widgets.roles }) }
    }

    //   qs ipc call roles set tv music | set DP-6 clock | set "monitor 2" none | set laptop auto
    //   qs ipc call roles get | cycle   (cycle = the focused monitor, Super+Shift+V)
    IpcHandler {
        target: "roles"
        function set(screen: string, role: string): string { return JSON.stringify(Roles.setFor(screen, role)) }
        function get(): string { return JSON.stringify(Roles.status()) }
        function cycle(): string { return JSON.stringify(Roles.cycle()) }
    }

    //   qs ipc call shot region | screen | window | annotate   (Print, Shift+Print, Super+Shift+S; Shot.qml)
    //   qs ipc call shot output DP-6   (a given monitor)      status   (last shot as JSON)
    IpcHandler {
        target: "shot"
        function region(): string { return Shot.take("region") }
        function screen(): string { return Shot.take("screen") }
        function window(): string { return Shot.take("window") }
        function annotate(): string { return Shot.take("annotate") }
        function output(name: string): string { return Shot.take("screen", name) }
        function status(): string { return JSON.stringify({ busy: Shot.busy, last: Shot.last }) }
    }

    //   qs ipc call notifications dnd on|off|toggle|get     restore (the last one gone, back)   list   clear   status
    //   do-not-disturb: alchemos-game turns it on in combat mode; the bar's bell shows it (Indicators)
    IpcHandler {
        target: "notifications"
        function dnd(how: string): string {
            const h = String(how || "get").toLowerCase();
            if (h === "get") return Notifications.dnd ? "on" : "off";
            if (h === "on" || h === "off") return Notifications.setDnd(h === "on");
            if (h === "toggle") return Notifications.setDnd(!Notifications.dnd);
            return "dnd on | off | toggle | get";
        }
        function status(): string { return JSON.stringify({ serving: Notifications.ready, dnd: Notifications.dnd, held: Notifications.held,
                                                            doors: LockState.doors, popups: Notifications.popups.count }) }
        function restore(): string { return Notifications.restore() }
        function list(): string { return Notifications.list() }
        function clear(): string { return Notifications.clear() }
    }

    //   qs ipc call launcher toggle
    IpcHandler {
        target: "launcher"
        function toggle(): void { LauncherState.toggle() }
        function close(): void { LauncherState.closeAll() }
    }

    //   qs ipc call search toggle
    IpcHandler {
        target: "search"
        function toggle(): void { LauncherState.toggleSearch() }
    }

    //   qs ipc call control toggle
    IpcHandler {
        target: "control"
        function toggle(): void { LauncherState.toggleControl() }
    }

    //   qs ipc call overview toggle   (Super + Tab)
    IpcHandler {
        target: "overview"
        function toggle(): void { LauncherState.toggleOverview() }
    }

    //   qs ipc call osd brightness   (brightness keys)
    IpcHandler {
        target: "osd"
        function brightness(): void { OsdState.brightness() }
    }

    //   qs ipc call settings toggle
    IpcHandler {
        target: "settings"
        function toggle(): void { LauncherState.toggleSettings() }
        //   qs ipc call settings display   (Super+P)
        function display(): void { LauncherState.openSettings("DISPLAY") }
        //   qs ipc call settings open appearance
        function open(tab: string): void { LauncherState.openSettings(tab.toUpperCase()) }
    }

    //   used by ~/.config/hypr/alchemos-lock.sh
    IpcHandler {
        target: "alchemos"
        function lock(): void { LockState.requestLock() }            // Super + L
        function locked(): void { LockState.locked() }
        function unlocked(): void { LockState.unlocked() }
        function fingerprint(): void { LockState.fingerprint() }      // just before unlocked(): the finger matched
        function power(action: string): void { LockState.power(action) }   // shutdown | reboot | logout
        function menu(): void { LauncherState.togglePower() }        // power button / Super + Esc
    }

    //   Peek (Super + D is bound in hypr/alchemos/binds.lua; this is for scripts / Orrin)
    IpcHandler {
        target: "peek"
        function toggle(): void { Peek.toggle() }
        function restore(): void { Peek.restoreAll() }
        function status(): string { return JSON.stringify({ active: Peek.active, workspaces: Peek.peeked }) }
    }

    //   used by ~/.local/bin/alchemos-game after each state change
    IpcHandler {
        target: "game"
        function refresh(): void { GameMode.refresh() }
        function toggle(): void { GameMode.toggle() }
    }

    //   qs ipc call orrinapp toggle   (Super + J, hypr/alchemos/binds.lua)
    IpcHandler {
        target: "orrinapp"
        function toggle(): void { OrrinLink.toggle() }
        function open(): void { OrrinLink.show() }
        function close(): void { OrrinLink.open = false }
    }

    //   used by ~/.config/orrin/core/control.py while Orrin works a window; stop = the kill switch
    IpcHandler {
        target: "orrincontrol"
        function frame(scr: string, x: int, y: int, w: int, h: int, label: string): void { OrrinControlState.show(scr, x, y, w, h, label) }
        function hide(): void { OrrinControlState.hide() }
        function stop(): void { OrrinControlState.stop() }
    }

    //   used by ~/.config/orrin/orrin.py (core/hud.py)
    IpcHandler {
        target: "orrin"
        function online(): string { return OrrinState.beat() }          // heartbeat; "resync" → Orrin sends restore
        function offline(): void { OrrinState.goOffline() }
        function restore(state: string): void { OrrinState.restore(state) }   // JSON from core/hud.py after a qs restart
        function listening(): void { OrrinState.startListening() }
        function transcript(text: string): void { OrrinState.setTranscript(text) }
        function thinking(): void { OrrinState.thinking() }
        function tool(label: string): void { OrrinState.tool(label) }       // "THEME → MARK III"
        function reply(text: string): void { OrrinState.setReply(text) }
        function confirm(text: string): void { OrrinState.confirm(text) }
        function followup(): void { OrrinState.followup() }
        function idle(): void { OrrinState.idle() }
        function toast(title: string, text: string): void { OrrinState.alert(title, text) }   // timers / reminders
        function error(reason: string, text: string): void { OrrinState.fail(reason, text) }  // "NO NETWORK", spoken line
        function note(label: string): void { OrrinState.note(label) }
        function speak(start: int, end: int, total: int, ms: int): void { OrrinState.speak(start, end, total, ms) }
        function speechDone(): void { OrrinState.speechDone() }
        function paused(on: string): void { OrrinState.paused = on === "true" }
        function heard(msg: string): void { OrrinState.heard(msg) }
        function status(msg: string): void { OrrinState.status(msg) }
        // persona: `qs ipc call orrin persona friday` switches the default (Orrin announces it in the new
        // voice); `qs ipc call orrin whois` → the active one. answering: sent by Orrin per exchange ("" = default)
        function persona(name: string): string { return OrrinState.setPersona(name) }
        function whois(): string { return OrrinState.persona }
        function answering(who: string): void { OrrinState.answering = who }
    }

    //   qs ipc call vpn toggle proton | connect school | disconnect | status   (VPN.qml)
    IpcHandler {
        target: "vpn"
        function toggle(provider: string): void { VPN.toggle(provider) }
        function connect(provider: string): void { VPN.connect(provider) }
        function disconnect(): void { VPN.disconnect() }
        function killswitch(on: string): void { VPN.setKillSwitch(on === "on" || on === "true") }
        function status(): string {
            return JSON.stringify({ active: VPN.active, selected: VPN.selected, state: VPN.state,
                                    providers: VPN.providers.map(p => ({ id: p.id, state: p.state, server: p.server || "", country: p.country || "" })) })
        }
    }

    //   qs ipc call eq status | toggle | on | off | bass <dB|+N|-N|reset>
    //   (HeadphoneEq.qml: the AutoEq correction in front of the XM4, and the bass shelf on top of it)
    IpcHandler {
        target: "eq"
        function status(): string { return HeadphoneEq.status() }
        function toggle(): void { HeadphoneEq.toggle() }
        function on(): void { HeadphoneEq.setOn(true) }
        function off(): void { HeadphoneEq.setOn(false) }
        function bass(db: string): string { HeadphoneEq.setBassArg(db); return HeadphoneEq.status() }
    }

    //   qs ipc call ipad on | off | toggle | status   (IPad.qml: the iPad as an extra screen)
    IpcHandler {
        target: "ipad"
        function on(): string { IPad.turnOn(""); return JSON.stringify({ ok: true, result: "turning the iPad screen on" }) }
        function off(): string { IPad.turnOff(); return JSON.stringify({ ok: true, result: "turning the iPad screen off" }) }
        function toggle(): string { const was = IPad.on || IPad.busy; IPad.toggle(); return JSON.stringify({ ok: true, result: was ? "turning off" : "turning on" }) }
        function status(): string { return JSON.stringify(IPad.status()) }
    }

    //   qs ipc call hotplug park <screen>   (Hotplug.qml: its workspaces to a visible screen, through the settle gate;
    //   alchemos-ipad calls it for IPAD when Moonlight disconnects)
    IpcHandler {
        target: "hotplug"
        function park(name: string): string { return Hotplug.park(name) }
        function status(): string { return JSON.stringify({ settling: Hotplug.settling, parking: Hotplug.parking }) }
    }

    //   qs ipc call profiles status | recheck | theme '…'   (display profiles, see Profiles.qml)
    IpcHandler {
        target: "profiles"
        function status(): string { return Profiles.key + " · " + Profiles.name + " · " + Theme.cfg.displayLayout }
        function recheck(): void { Profiles.recheck(true) }
        // A profile's own theme (one quoted argument): 'get [profile]' | 'set <preset|follow> [profile]'
        //   qs ipc call profiles theme 'set argent laptop'    qs ipc call profiles theme 'set follow desk'
        function theme(args: string): string { return Profiles.ipcTheme(args) }
    }
    //   qs ipc call binds numpad on|off|status   (numpad → workspaces; Settings → SYSTEM, Numpad.qml)
    IpcHandler {
        target: "binds"
        function numpad(state: string): string {
            if (state === "on" || state === "off") Numpad.set(state === "on");
            else if (state !== "status") return "usage: numpad on|off|status";
            return Numpad.status();
        }
    }
    // Saved preferences from the shell: `qs ipc call theme set panelOpacity 0.9`
    IpcHandler {
        target: "theme"
        function get(key: string): string { return JSON.stringify(Theme.cfg[key]) }
        function set(key: string, value: string): string {
            const cur = Theme.cfg[key];
            if (cur === undefined || typeof cur === "object") return "unknown key " + key;
            Theme.cfg[key] = typeof cur === "number" ? Number(value) : typeof cur === "boolean" ? value === "true" : value;
            return key + " = " + JSON.stringify(Theme.cfg[key]);
        }
        //   qs ipc call theme presets   → ["AURUM","ARGENT",…] (the skin's built-ins + custom; Orrin validates against it)
        //   preset: the other skin's names work too (MARK III → IRON in ALCHEMOS, Skin.aliases)
        function presets(): string { return JSON.stringify([...new Set(Theme.allPresets.map(p => p.label || p.name).concat(Theme.allPresets.map(p => p.name)))]) }
        function preset(name: string): string {
            const p = Theme.findPreset(name);
            if (!p) return "no preset " + name;
            Theme.applyPreset(p);
            return "preset " + p.name;
        }
        // the theme editor (ThemeEdit.qml): `edit <name>` opens it on a preset (a built-in as a copy; "" = the
        // look in use), `editor` the same as `edit ""`. Files live in ~/.config/alchemos/themes/<name>.theme.json:
        // `exportTheme <name>` writes one ("" = the look in use), `importTheme <file>` validates one and saves it as
        // a custom preset (a taken name gets a numeral). `export` / `import` are JavaScript keywords, hence the names.
        function edit(name: string): string { return ThemeEdit.open(name) }
        function editor(): string { return ThemeEdit.open("") }
        function exportTheme(name: string): string { return ThemeEdit.exportPreset(name) }
        function importTheme(file: string): string { return ThemeEdit.importAndSave(file) }
        //   theme preview / keep / revert: the editor's draft (after `edit`), for scripts and tests
        function preview(): string { if (!ThemeEdit.active && !ThemeEdit.pending) return "open the editor first (theme edit <name>)"; ThemeEdit.preview(); return "previewing, " + ThemeEdit.countdown + " s"; }
        function keep(): string { if (!ThemeEdit.pending) return "nothing to keep"; ThemeEdit.keep(); return "kept"; }
        function revert(): string { if (!ThemeEdit.pending) return "nothing to revert"; ThemeEdit.revert(); return "reverted to " + Theme.cfg.preset; }
        function pending(): string { return ThemeEdit.pending ? String(ThemeEdit.countdown) : "no" }
    }
    // the skin editor (SkinEdit.qml): `open` on the skin in use (one it didn't make opens as a copy), `save`,
    // `close` (an unsaved draft is dropped), `status` as JSON. Here and not in SkinEdit, so it answers at start-up.
    IpcHandler {
        target: "skinedit"
        function open(): string { return SkinEdit.open() }
        function close(): string { return SkinEdit.close() }
        function save(): string { return SkinEdit.save() }
        function status(): string { return SkinEdit.status() }
    }
}
