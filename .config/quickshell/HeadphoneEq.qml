pragma Singleton
// Headphone EQ — ~/.local/bin/alchemos-eq does the work: an AutoEq correction for the WH-1000XM4, run as a
// PipeWire "smart filter" that WirePlumber puts only in front of the headphones (never the default output,
// so Audio.sink stays the headphones themselves). On / off is saved in
// ~/.local/state/alchemos-eq/state.json (missing = on), which this follows; whether the EQ is loaded and
// which sink it sits in front of come straight from PipeWire, so there's no polling.
// Bass: a low shelf (105 Hz) on top of the correction, 0 … +10 dB, saved in the same state.json ("bass",
// missing = +6) and set live on the running EQ by `alchemos-eq bass N` (nothing re-links or pauses).
//   qs ipc call eq status | toggle | on | off | bass <dB|+N|-N|reset>   (shell.qml)
//   Settings → AUDIO → Headphone EQ + Bass (AudioPage)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Singleton {
    id: root

    property bool enabled: true
    readonly property int bassMin: 0
    readonly property int bassMax: 10
    readonly property int bassDefault: 6
    property int bass: root.bassDefault
    // WirePlumber's match for the headphones (`alchemos-eq status --json` .target), every key exact
    property var target: ({})
    property string label: "WH-1000XM4"

    readonly property var node: Pipewire.nodes.values.find(n => n.name === "alchemos_eq") || null
    readonly property bool loaded: root.node !== null
    function isTarget(n) {
        if (!n) return false;
        const p = n.properties || {};
        const keys = Object.keys(root.target);
        return keys.length > 0 && keys.every(k => String(p[k]) === String(root.target[k]));
    }
    readonly property bool headphones: Audio.outputs.some(n => root.isTarget(n))
    // What plays on the default output goes through the EQ right now
    readonly property bool active: root.enabled && root.loaded && root.isTarget(Audio.sink)

    readonly property string hint: !root.enabled ? "Off: the " + root.label + " plays uncorrected"
        : !root.loaded ? "Not running (alchemos-eq.service)"
        : root.active ? "AutoEq correction for the " + root.label + " · active"
        : root.headphones ? "AutoEq correction for the " + root.label + " · when it's the output"
        : "AutoEq correction for the " + root.label + " · waiting for it"

    readonly property string bassHint: root.enabled ? "Low shelf at 105 Hz on top of the correction"
                                                    : "Low shelf at 105 Hz · applies while the EQ is on"

    function clampBass(v) { return Math.max(root.bassMin, Math.min(root.bassMax, Math.round(v))); }
    function setBass(db) {
        const v = root.clampBass(Number(db));
        if (isNaN(v)) return;
        root.bass = v;                                   // the file confirms it
        root.run(["bass", String(v)]);
    }
    // "5", "+2", "-1", "up", "down", "reset" (the IPC's argument)
    function setBassArg(arg) {
        const a = String(arg).trim().toLowerCase().replace(/\s*db$/, "");
        if (a === "reset" || a === "default") root.setBass(root.bassDefault);
        else if (a === "up" || a === "more") root.setBass(root.bass + 1);
        else if (a === "down" || a === "less") root.setBass(root.bass - 1);
        else if (/^[+-]\d+(\.\d+)?$/.test(a)) root.setBass(root.bass + Number(a));
        else if (/^\d+(\.\d+)?$/.test(a)) root.setBass(Number(a));
    }
    function run(args) { Quickshell.execDetached(["alchemos-eq"].concat(args)); }
    function setOn(on) { root.enabled = on; root.run([on ? "on" : "off"]); }   // the file confirms it
    function toggle() { root.setOn(!root.enabled); }
    function status() {
        return JSON.stringify({ enabled: root.enabled, bass: root.bass, loaded: root.loaded, active: root.active,
                                headphones: root.headphones, label: root.label,
                                output: Audio.sink ? Audio.sink.name : "" });
    }

    FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/alchemos-eq/state.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.enabled = s.enabled !== false;
                root.bass = typeof s.bass === "number" ? root.clampBass(s.bass) : root.bassDefault;
            } catch (e) {}
        }
        onLoadFailed: { root.enabled = true; root.bass = root.bassDefault; }
    }
    Process {
        running: true
        command: ["alchemos-eq", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const s = JSON.parse(text);
                    root.target = s.target || {};
                    root.label = s.label || root.label;
                } catch (e) {}
            }
        }
    }
}
