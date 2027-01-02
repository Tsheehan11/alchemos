// Display profiles, keyed by what's connected (Settings → Display shows the active one).
//
//   HOME DESK    — the USB-C dock + both Acers: extend, left Acer / middle Acer / laptop,
//                  workspaces 1–3 / 4–6 / 7–9 (Roles), Orrin on, Govee strip on.
//   LAPTOP ONLY  — Orrin off, strip off, battery saver.
//   anything else (a TV over HDMI, …) — its own profile per set of monitors; starts as
//                  extend with Orrin and the strip off.
//
// Each profile remembers its own arrangement and layout mode (extend / mirror / …), so
// mirroring the TV never leaks into the desk. It can also keep its own theme preset (theme: a
// preset name; "follow" = the one global theme, the default): applied after the screens have
// settled, with a short tint instead of the ignite (none in combat mode or on battery saver), and
// never by reloading Hyprland. Picking a preset while such a profile is active saves it there. KEEP in Settings → Display saves into the
// active profile; switching profiles applies the saved one at once, without the 15 s
// keep-or-revert prompt.
//
// Switches happen on hotplug (Hyprland's monitoradded / monitorremoved, debounced: the
// dock brings its monitors up one at a time) and after a resume. While a switch is
// settling, Displays.enforce() stands still so the old layout mode isn't re-applied to
// the new screens. Saved in display-profiles.json next to this file.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "ProfileLogic.js" as Logic

Singleton {
    id: root

    property string key: ""
    readonly property string name: key === "" ? "…" : Logic.nameFor(key)
    readonly property bool saved: key !== "" && !!(store.profiles || {})[key]
    readonly property var current: key === "" ? null : profileFor(key, root.mons)
    property bool settling: true          // until the first detection
    property var mons: []
    property int retries: 0
    property bool force: false
    property string status: ""

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.config/quickshell/display-profiles.json"
        watchChanges: true
        onFileChanged: reload()
        // Deferred: writeAdapter() run inside this signal drops a var property assigned later in the
        // same function (applyTheme's followLook came back as the old look, on screen and on disk)
        onAdapterUpdated: Qt.callLater(file.writeAdapter)
        onLoadFailed: error => writeAdapter()

        JsonAdapter {
            id: store
            property var profiles: ({})     // key → { rules, layout, orrin, govee, saver, theme }
            property string active: ""      // the profile last applied
            property string deskGovee: ""   // the strip mode last used at the desk
            property string themeBy: ""     // the profile whose own theme is on screen ("" = the global one)
            property var followLook: ({})   // the global look to come back to: { skin, look: Theme.lookRecord() }
            property string lastExt: ""     // the external (TV…) profile used last, for "the TV"
        }
    }

    function profileFor(k, mons) {
        const saved = (store.profiles || {})[k];
        const def = Logic.defaults(k, mons, store.deskGovee || Govee.mode);
        return saved ? Object.assign({}, def, saved) : def;
    }

    // Remember the strip mode picked at the desk, so coming back from the laptop / TV
    // profile (strip off) turns it back on in that mode
    Connections {
        target: Govee
        function onModeChanged() {
            if (root.key === "desk" && !root.settling && Govee.mode !== "off") store.deskGovee = Govee.mode;
        }
    }

    // ── Detection ──
    function recheck(forceApply) {
        root.settling = true;
        if (forceApply) root.force = true;
        settle.restart();
    }
    // Detect only once the screens have settled (Hotplug.qml: orphaned windows re-homed),
    // so a profile is never applied to screens that are still coming or going
    property bool detectAfterSettle: false
    Timer {
        id: settle; interval: 2500
        onTriggered: { if (Hotplug.settling) root.detectAfterSettle = true; else detect.running = true; }
    }
    Connections {
        target: Hotplug
        function onSettled() {
            if (!root.detectAfterSettle || settle.running) return;
            root.detectAfterSettle = false;
            detect.running = true;
        }
    }
    Component.onCompleted: settle.restart()

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            if (n === "monitoradded" || n === "monitoraddedv2" || n === "monitorremoved" || n === "monitorremovedv2")
                root.recheck(false);
        }
    }

    // Resume from suspend: timers don't run while the session is frozen, so a long gap
    // between ticks means we just woke up (maybe somewhere else).
    property double lastTick: Date.now()
    Timer {
        interval: 2000; running: true; repeat: true
        onTriggered: {
            const now = Date.now();
            if (now - root.lastTick > 10000) root.recheck(false);
            root.lastTick = now;
        }
    }

    // ALCHEMOS_PROFILES_MOCK=<file>: read the monitors and USB devices from that file instead (the same
    // text: monitors JSON, @@@, one vid:pid:serial per line). Only for testing profile switches.
    readonly property string mockFile: Quickshell.env("ALCHEMOS_PROFILES_MOCK") || ""
    Process {
        id: detect
        command: root.mockFile !== "" ? ["cat", root.mockFile] : ["sh", "-c",
            "hyprctl monitors all -j; echo '@@@'; " +
            "for d in /sys/bus/usb/devices/*; do [ -f $d/idVendor ] && " +
            "echo \"$(cat $d/idVendor):$(cat $d/idProduct):$(cat $d/serial 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("@@@");
                let mons = [];
                try { mons = JSON.parse(parts[0]); } catch (e) { root.settling = false; return; }
                const usb = (parts[1] || "").split("\n").map(s => s.trim()).filter(s => s);
                root.decide(mons, usb);
            }
        }
    }

    function decide(mons, usb) {
        // Both Acers but the dock's USB devices not up yet? Give it a moment before
        // treating this as some other setup.
        if (Logic.acersPresent(mons) && !Logic.dockPresent(usb) && root.retries < 2) {
            root.retries++;
            settle.restart();
            return;
        }
        root.retries = 0;
        root.mons = mons;
        const k = Logic.keyFor(mons, usb);
        root.key = k;
        if (k === "desk" && store.active === "desk" && !store.deskGovee && Govee.mode !== "off")
            store.deskGovee = Govee.mode;
        if (k !== store.active || root.force) root.apply(k);
        else { root.settling = false; Displays.enforce(); }
        root.force = false;
    }

    // ── Apply ──
    function apply(k) {
        const p = profileFor(k, root.mons);
        console.log("Profiles: " + Logic.nameFor(k) + (store.profiles[k] ? "" : " (defaults)") + ", " + p.layout);
        Displays.cancelPending();
        Theme.cfg.displayLayout = p.layout;
        Theme.cfg.orrinDocked = p.orrin;
        Theme.cfg.autoSaver = p.saver;
        if (p.govee && Govee.mode !== p.govee) Govee.setMode(p.govee);
        store.active = k;
        if (k.indexOf("ext:") === 0) store.lastExt = k;
        Displays.writeConf(Logic.confText(k, p.rules));
        root.settling = false;
        Displays.reloadWhenAllowed();       // configreloaded → enforce() puts the layout mode on top
        arrange.restart();
        root.themePending = k;              // the profile's theme, once the reload has landed
        themeSoon.restart();
    }
    // Workspaces back to their home screens once the new arrangement is in place
    Timer { id: arrange; interval: 2500; onTriggered: Roles.arrangeWorkspaces() }

    // ── Theme ──
    // The active profile's own preset (null = it follows the global theme), resolved in the skin in use
    readonly property var themeInfo: Logic.themeFor(current, n => Theme.findPreset(n))
    readonly property bool ownTheme: !!themeInfo.preset
    // What the active profile has saved: "follow" or a preset name (Settings → DISPLAY THEME)
    readonly property string themeSetting: Logic.themeValue((current || {}).theme)
    // Settings → APPEARANCE: "◆ HOME DESK keeps AURUM" (the skin's wording, text.profileTheme)
    readonly property string themeNote: ownTheme
        ? String(Skin.text.profileTheme || "◆ {profile} keeps {preset}").split("{profile}").join(name).split("{preset}").join(themeInfo.preset.label || themeInfo.preset.name)
        : ""
    // No animation in combat mode or on battery saver, a brief tint otherwise (never the full ignite)
    function themeStyle() { return GameMode.active || PowerMode.saver ? "none" : "short"; }

    // Applied after the switch's reload (or right away if none is waiting), so it never lands on screens
    // that are still changing and never asks Hyprland for a reload of its own (Theme pushes with eval).
    property string themePending: ""
    property real themeAsked: 0
    property bool applyingTheme: false
    Timer {
        id: themeSoon; interval: 1200
        onRunningChanged: if (running && root.themeAsked === 0) root.themeAsked = Date.now()
        onTriggered: {
            const waited = Date.now() - root.themeAsked;
            if ((Displays.reloadPending || Hotplug.settling || root.settling) && waited < 30000) { restart(); return; }
            root.themeAsked = 0;
            const k = root.themePending;
            root.themePending = "";
            if (k !== "" && k === root.key) root.applyTheme(k, root.themeStyle());
        }
    }
    // Put profile k's theme on screen: its own preset, or back to the global look when it follows.
    function applyTheme(k, style) {
        const info = Logic.themeFor(profileFor(k, root.mons), n => Theme.findPreset(n));
        if (info.missing !== "")
            console.log("Profiles: " + Logic.nameFor(k) + " keeps " + info.missing + ", which the " + Skin.label + " skin doesn't have; following the global theme");
        root.applyingTheme = true;
        if (info.preset) {
            if (store.themeBy === "")                        // leaving the global look: remember it
                store.followLook = { skin: Skin.current, look: Theme.lookRecord() };
            store.themeBy = k;
            if (Theme.cfg.preset !== info.preset.name || Theme.cfg.primary !== Theme.filled(info.preset).primary) {
                console.log("Profiles: " + Logic.nameFor(k) + " theme " + info.preset.name + (style ? " (" + style + ")" : ""));
                Theme.applyPreset(info.preset, false, style);
            }
        } else if (store.themeBy !== "") {                 // a profile's own look is up: the global one comes back
            const f = store.followLook || {};
            store.themeBy = "";
            const r = f.look || null;
            if (r && r.name && r.name !== Theme.cfg.preset) {
                const back = Theme.findPreset(r.name);
                console.log("Profiles: " + Logic.nameFor(k) + " follows the global theme, " + r.name + (style ? " (" + style + ")" : ""));
                if (back) Theme.applyPreset(back, false, style);
                else if (f.skin === Skin.current) Theme.restoreLook(r);   // hand-mixed (CUSTOM) look of this skin
            }
        }
        root.applyingTheme = false;
    }
    // A preset picked by hand (Settings, the wheel, Orrin, `qs ipc call theme preset`) while the active
    // profile keeps its own: it becomes that profile's preset. On a follow profile it's the global theme.
    Connections {
        target: Theme
        function onPresetApplied(p, style) {
            if (root.applyingTheme || root.settling || root.key === "" || !root.ownTheme) return;
            if (p.name === root.themeInfo.preset.name) return;
            root.putTheme(root.key, p.name);
            store.themeBy = root.key;
        }
    }
    // A skin switch: the profile's preset is looked up again in the new skin (aliases map it), no animation
    // of its own (the skin's transition is playing). Missing there → follow, logged once.
    Connections {
        target: Skin
        function onCurrentChanged() { if (!root.settling && root.key !== "" && Theme.loaded) skinRetheme.restart(); }
    }
    Timer { id: skinRetheme; interval: 2500; onTriggered: if (Logic.themeValue((root.current || {}).theme) !== Logic.FOLLOW) root.applyTheme(root.key, "none") }

    // Profile k's theme := value ("follow" or a preset name). The active profile shows it at once.
    // → "" or the reason it can't
    function setTheme(k, value) {
        if (k === "") return "no such profile";
        let v = Logic.themeValue(value);
        if (v !== Logic.FOLLOW) {
            const p = Theme.findPreset(v);
            if (!p) return "no preset " + value + " in the " + Skin.label + " skin";
            v = p.name;
        }
        putTheme(k, v);
        if (k === root.key && !root.settling) applyTheme(k, themeStyle());
        return "";
    }
    // Saves the theme alone (the arrangement file isn't rewritten: nothing for Hyprland to reload)
    function putTheme(k, v) {
        const all = Object.assign({}, store.profiles || {});
        all[k] = Object.assign({}, profileFor(k, k === root.key ? root.mons : []), all[k] || {}, { theme: v });
        store.profiles = all;
    }
    // qs ipc call profiles theme 'get [profile]' | 'set <preset|follow> [profile]'   (one argument: qs ipc
    // takes a fixed number). profile: desk | laptop | tv | current | a profile's name; default the active one.
    function ipcTheme(args) {
        const w = String(args || "").trim().split(/\s+/).filter(x => x);
        const verb = (w[0] || "get").toLowerCase();
        const keys = Object.keys(store.profiles || {});
        const find = rest => Logic.profileKey(rest, root.key, keys, store.lastExt);
        const report = k => {
            const p = profileFor(k, k === root.key ? root.mons : []);
            const v = Logic.themeValue(p.theme);
            const info = Logic.themeFor(p, n => Theme.findPreset(n));
            return { ok: true, profile: Logic.nameFor(k), key: k, active: k === root.key, theme: v,
                     applies: info.preset ? info.preset.name : "follow", missing: info.missing };
        };
        if (verb === "get") {
            const k = find(w.slice(1).join(" "));
            return JSON.stringify(k ? report(k) : { ok: false, error: "no profile " + w.slice(1).join(" ") });
        }
        if (verb === "set" && w.length >= 2) {
            // the preset is the longest run of words that names one ("MARK III", a custom "DEEP SEA"); the rest is the profile
            let n = 1;
            for (let i = w.length; i > 1; i--) {
                const cand = w.slice(1, i).join(" ");
                if (Logic.themeValue(cand) === Logic.FOLLOW || Theme.findPreset(cand.toUpperCase())) { n = i - 1; break; }
            }
            const name = w.slice(1, 1 + n).join(" ");
            const rest = w.slice(1 + n).join(" ");
            const k = find(rest);
            if (!k) return JSON.stringify({ ok: false, error: rest === "tv" || rest === "the tv" ? "no TV profile yet: plug it in once" : "no profile " + rest });
            const err = setTheme(k, name);
            return JSON.stringify(err ? { ok: false, error: err } : report(k));
        }
        return JSON.stringify({ ok: false, error: "usage: theme 'get [profile]' | 'set <preset|follow> [profile]'" });
    }

    // ── Saving ──
    // Saves into profile k and writes its arrangement to alchemos/display-profile.lua
    function put(k, patch) {
        const all = Object.assign({}, store.profiles || {});
        all[k] = Object.assign({}, profileFor(k, root.mons), patch);
        store.profiles = all;               // new object → JsonAdapter notices and saves
        Displays.writeConf(Logic.confText(k, all[k].rules));
    }
    // KEEP in Settings → Display
    function saveLayout(rules, layout) {
        if (root.key !== "") put(root.key, { rules: rules, layout: layout });
    }
    // "Save current as this profile": the arrangement on screen right now plus the
    // current Orrin / strip / battery-saver settings
    function saveCurrent() { if (root.key !== "") snap.running = true; }
    Process {
        id: snap
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let mons = [];
                try { mons = JSON.parse(text); } catch (e) { root.status = "Couldn't read monitors"; return; }
                const layout = Theme.cfg.displayLayout || "extend";
                root.put(root.key, {
                    rules: Logic.rulesFromMonitors(mons, layout), layout: layout,
                    orrin: Theme.cfg.orrinDocked, govee: Govee.mode, saver: Theme.cfg.autoSaver
                });
                root.status = "Saved as the " + root.name + " profile";
            }
        }
    }
    // Forget what was saved for this profile and put its defaults back (its theme follows again)
    function reset() {
        if (root.key === "") return;
        const all = Object.assign({}, store.profiles || {});
        delete all[root.key];
        store.profiles = all;
        root.status = root.name + " is back to its defaults";
        root.apply(root.key);
    }
}
