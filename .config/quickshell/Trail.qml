pragma Singleton
// The cursor trail: a short brush stroke that follows the cursor, in the skin's own look (Style.trail).
// Off by default (Settings → APPEARANCE → Cursor trail, cfg.cursorTrail), only while docked, and never on
// battery saver, in combat mode or behind the lock. A fullscreen window covers it (Top layer).
// Like SeasonCursor.qml the position comes from Hyprland's request socket, so there is no process per
// read: 8 a second while the cursor rests, 40 while it moves or the stroke is still drying. Nothing is
// drawn while it rests. CursorTrail.qml draws `pts` on the screen named `screen`.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property bool present: Theme.cfg.cursorTrail === true && Roles.docked && Theme.loaded
    readonly property bool active: present && !PowerMode.saver && !GameMode.active && !Perf.locked
    readonly property int fastMs: 25
    readonly property int restMs: 125
    readonly property int life: 260                 // ms a point stays in the stroke

    property string screen: ""
    property var pts: []                            // newest first: [{ x, y, at }] in that screen's coordinates
    property real gx: NaN
    property real gy: NaN
    readonly property bool moving: pts.length > 0
    onActiveChanged: { root.pts = []; root.gx = NaN; }

    Timer {
        interval: root.moving ? root.fastMs : root.restMs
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
                sock.connected = false;             // close our end first: Hyprland closing it logs a warning
                const m = /"x":\s*(-?\d+)[\s\S]*"y":\s*(-?\d+)/.exec(data);
                if (m && root.active) root.take(Number(m[1]), Number(m[2]), Date.now());
            }
        }
    }

    function take(gx, gy, now) {
        const still = gx === root.gx && gy === root.gy;
        if (still && !root.pts.length) return;
        const first = isNaN(root.gx);
        root.gx = gx; root.gy = gy;
        if (first) return;
        let s = null;
        for (const q of Quickshell.screens)
            if (gx >= q.x && gx < q.x + q.width && gy >= q.y && gy < q.y + q.height) { s = q; break; }
        if (!s) { root.pts = []; return; }
        const keep = s.name === root.screen ? root.pts.filter(p => now - p.at < root.life) : [];
        root.screen = s.name;
        if (!still) keep.unshift({ x: gx - s.x, y: gy - s.y, at: now });
        root.pts = keep;
    }
}
