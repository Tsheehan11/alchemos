pragma Singleton
// iPad screen — ~/.local/bin/alchemos-ipad does the work: a headless Hyprland output IPAD,
// streamed by Sunshine to Moonlight on the iPad, over the home LAN, the ALCHEMOS-LINK hotspot
// (LINK, or LINK · 2.4G when the Wi-Fi had to move to 2.4 GHz) or Tailscale (TAILNET).
// This follows its state file ($XDG_RUNTIME_DIR/alchemos-ipad/state.json); everything is off
// when the screen is off. Battery saver switches it to the "saver" mode (same logical size,
// 30 fps). IPC: qs ipc call ipad on|off|toggle|status (shell.qml).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var s: ({ state: "off" })
    readonly property string state: s.state || "off"     // off | starting | on | stopping | error
    readonly property bool on: state === "on"
    readonly property bool busy: state === "starting" || state === "stopping"
    // a start that failed ends "off" with the reason kept, until the next try
    readonly property bool failed: state === "error" || state === "off" && !!s.error
    readonly property string path: s.path || ""           // lan | link | link24 | tailnet
    readonly property string label: s.label || ""         // LAN | LINK | LINK · 2.4G | TAILNET
    readonly property string address: s.address || ""     // what Moonlight connects to
    readonly property string error: s.error || ""
    // "IPAD · LAN" for the bar
    readonly property string title: "IPAD" + (on && label ? " · " + label : "")
    // The tile's second line
    readonly property string sub: failed ? "failed · " + error
        : state === "starting" ? (s.step || "starting…")
        : state === "stopping" ? "stopping…"
        : on ? [label, path === "tailnet" && s.peer ? s.peer : "", address].filter(x => x).join(" · ")
        : "off"

    function run(args) {
        Quickshell.execDetached(["alchemos-ipad"].concat(args));
        poll.restart();
    }
    // The resolution follows battery saver; the path is chosen by alchemos-ipad unless given
    function turnOn(path) {
        Quickshell.execDetached(["sh", "-c", "alchemos-ipad mode " + (PowerMode.saver ? "saver" : "full")
                                 + " && exec alchemos-ipad on " + (["lan", "link", "tailnet"].indexOf(path) >= 0 ? path : "")]);
        poll.restart();
    }
    function turnOff() { run(["off"]); }
    function toggle() { if (root.on || root.busy) turnOff(); else turnOn(""); }
    function status() {
        return { ok: true, state: root.state, path: root.path, label: root.label, address: root.address,
                 port: s.port || 47989, mode: s.mode || "", peer: s.peer || "", error: root.error };
    }

    Connections {
        target: PowerMode
        function onSaverChanged() { if (root.on || root.busy) root.run(["mode", PowerMode.saver ? "saver" : "full"]); }
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/alchemos-ipad/state.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.read(text())
        onLoadFailed: root.s = { state: "off" }
    }
    function read(t) {
        let v;
        try { v = JSON.parse(t); } catch (e) { return; }
        root.s = v;
    }
    // The file is replaced atomically, which a file watch can miss: look again often while it's
    // changing, now and then while it's on, and not at all while it's off.
    property int burst: 0          // fast looks left after a command
    Timer {
        interval: root.burst > 0 || root.busy ? 1000 : 5000
        running: root.burst > 0 || root.busy || root.on
        repeat: true
        onTriggered: { if (root.burst > 0) root.burst--; file.reload(); }
    }
    QtObject { id: poll; function restart() { root.burst = 40; } }

    // A crash (or a logout mid-stream) can leave a hotspot, an open port or the Wi-Fi on 2.4 GHz:
    // undo it at login. Does nothing if there's nothing to undo.
    Component.onCompleted: Quickshell.execDetached(["alchemos-ipad", "cleanup", "--stale"])
}
