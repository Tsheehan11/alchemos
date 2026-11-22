pragma Singleton
// Seasons: where the cursor is, for the mouse brush (the cursor pushing snow aside). The overlay stays
// fully click-through, so the position comes from Hyprland's request socket (`j/cursorpos`), read
// with a Socket: no process per poll. 4 polls a second normally, ~30 while the cursor is within reach
// of snow (a pack's effects say so with setHot), none while the season is paused or the brush is off
// (Settings → APPEARANCE → SEASONS → Mouse brush, cfg.seasonBrush).
// moved() fires only when the position changed: { screen, x, y } in that screen's coordinates, and
// vx / vy in px/s.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property bool active: Season.live && Theme.cfg.seasonBrush !== false
    property var hot: ({})                   // key → true while the cursor is near that key's snow
    function setHot(key, v) {
        if ((root.hot[key] === true) === !!v) return;
        const h = Object.assign({}, root.hot);
        if (v) h[key] = true; else delete h[key];
        root.hot = h;
    }
    // a real sweep: moving faster than sweepSpeed px/s. Effects only brush while sweeping; the fast poll
    // runs only while a sweep is near snow (hovering still drops back to the slow poll)
    readonly property real sweepSpeed: 150
    property bool sweeping: false
    readonly property int fastMs: 50
    readonly property bool fast: Object.keys(hot).length > 0 && (sweepSpeed <= 0 || sweeping)
    onActiveChanged: if (!active) { root.hot = ({}); root.screen = ""; }

    property string screen: ""
    property real x: -1e6                    // in that screen's coordinates
    property real y: -1e6
    property real vx: 0
    property real vy: 0
    property real gx: -1e9                   // layout coordinates, last reading
    property real gy: -1e9
    property double at: 0
    signal moved()

    Timer {
        interval: root.fast ? root.fastMs : 250
        repeat: true
        running: root.active
        onTriggered: if (!sock.connected) sock.connected = true
    }
    Socket {
        id: sock
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "/.socket.sock"
        onConnectedChanged: if (connected) { write("j/cursorpos"); flush(); }
        parser: SplitParser {
            splitMarker: "}"
            onRead: data => {
                sock.connected = false;      // close our end first: Hyprland closing it logs a warning
                const m = /"x":\s*(-?\d+)[\s\S]*"y":\s*(-?\d+)/.exec(data);
                if (m) root.take(Number(m[1]), Number(m[2]));
            }
        }
    }

    function take(gx, gy) {
        if (gx === root.gx && gy === root.gy) { root.sweeping = false; return; }   // still: no sweep
        const now = Date.now(), dt = Math.max(0.02, (now - root.at) / 1000);
        let name = "", lx = 0, ly = 0;
        const mons = SeasonWindows.mons;
        for (const n in mons) {
            const m = mons[n];
            if (gx >= m.x && gx < m.x + m.w && gy >= m.y && gy < m.y + m.h) { name = n; lx = gx - m.x; ly = gy - m.y; break; }
        }
        const same = name === root.screen && now - root.at < 500;
        root.vx = same ? (gx - root.gx) / dt : 0;
        root.vy = same ? (gy - root.gy) / dt : 0;
        root.gx = gx; root.gy = gy; root.at = now;
        root.screen = name; root.x = lx; root.y = ly;
        root.sweeping = same && Math.hypot(root.vx, root.vy) > root.sweepSpeed;
        if (name) root.moved();
    }
}
