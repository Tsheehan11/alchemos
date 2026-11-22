pragma Singleton
// Seasons: where the windows are, for a pack's overlay (docs/SEASONS.md). Only works while a season
// is shown (Season.present: on, or melting after it was turned off); otherwise it holds nothing.
//
// Geometry: Hyprland.toplevels' lastIpcObject (at, size, floating, fullscreen, focusHistoryID,
// pinned, workspace) re-read over the socket after window / workspace events (80 ms debounce), plus a
// 2 s poll while a floating window is visible (dragging or mouse-resizing a window sends no event).
// Monitors (the visible workspace, a shown special workspace): `hyprctl monitors -j` after workspace /
// monitor events; Quickshell's own monitor objects are empty here.
//
// For each screen, `layout[name]` lists the windows whose top edge a pack may draw on, in that screen's
// coordinates: { addr, x, y, w, h, floating, ready, spans: [[x0, x1], …] }. Only the visible workspace
// (or the special workspace shown over it), never special:peek*, never a screen with a fullscreen window
// (fullscreen[name] = true). spans: the parts of the top edge not covered by a window above it.
// There is no stacking order in Hyprland's IPC, so: tiled windows never overlap; floating ones are over
// tiled ones; pinned over floating; among floating ones the most recently focused (lowest
// focusHistoryID) is on top, since focusing a floating window raises it.
// ready: false until the window has held still for settleMs (its open / move animation is over).
//
// Signals, with rects in the screen's coordinates as they were last seen:
//   closed(screen, addr, rect)       the window closed (closewindow only gives the address: the cache)
//   moved(screen, addr, from, to)    moved / resized while visible, or sent to another workspace or
//                                    screen (to = null). Peek (special:peek*) and workspace switches
//                                    aren't moves: the window is only hidden.
//   switching(screen)                its workspace is changing: hide at once, show again when ready
// Nothing is read while the screens are settling (Hotplug.qml); after settled() everything is re-read.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root

    readonly property bool active: Season.present
    readonly property int settleMs: 600
    property int border: 2
    property int rounding: 4

    property var mons: ({})          // name → { id, x, y, w, h, ws, special }
    property var wins: ({})          // addr → { x, y, w, h, ws, wsName, mon, floating, fs, pinned, fh } (layout coordinates)
    property var layout: ({})        // screen name → [{ addr, x, y, w, h, floating, ready, spans }]
    property var fullscreen: ({})    // screen name → true
    property var changedAt: ({})     // addr → ms of its last geometry / visibility change
    property var switchingAt: ({})   // screen name → ms of its last workspace change
    property bool anyFloating: false

    signal closed(string screen, string addr, var rect)
    signal moved(string screen, string addr, var from, var to)
    signal switching(string screen)
    signal changed()

    onActiveChanged: {
        if (active) { optProbe.running = true; root.refresh(); }
        else { root.wins = ({}); root.layout = ({}); root.fullscreen = ({}); root.changedAt = ({}); root.switchingAt = ({}); root.anyFloating = false; }
    }
    Component.onCompleted: if (active) { optProbe.running = true; root.refresh(); }

    // ── Reading ──
    property bool monsDirty: true
    function refresh(withMonitors) {
        if (!root.active) return;
        if (withMonitors) root.monsDirty = true;
        debounce.restart();
    }
    Timer {
        id: debounce; interval: 80
        onTriggered: {
            if (!root.active || Hotplug.settling) return;
            if (root.monsDirty) { root.monsDirty = false; monProbe.running = true; }
            else { Hyprland.refreshToplevels(); readTimer.restart(); }
        }
    }
    Process {
        id: monProbe
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try { list = JSON.parse(text); } catch (e) { return; }
                const m = {};
                for (const x of list) {
                    if (x.disabled) continue;
                    m[x.name] = { id: x.id, x: x.x, y: x.y, w: Math.round(x.width / (x.scale || 1)), h: Math.round(x.height / (x.scale || 1)),
                                  ws: x.activeWorkspace ? x.activeWorkspace.id : -1, special: x.specialWorkspace ? String(x.specialWorkspace.name || "") : "" };
                }
                root.mons = m;
                Hyprland.refreshToplevels();
                readTimer.restart();
            }
        }
    }
    Process {
        id: optProbe
        command: ["sh", "-c", "hyprctl getoption general:border_size -j; echo '@@@'; hyprctl getoption decoration:rounding -j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = text.split("@@@");
                    root.border = Number(JSON.parse(p[0]).int) || 0;
                    root.rounding = Number(JSON.parse(p[1]).int) || 0;
                } catch (e) {}
            }
        }
    }
    Timer { id: readTimer; interval: 60; onTriggered: root.read() }

    // Dragging / mouse-resizing sends nothing: look again every 2 s while a floating window is visible
    Timer {
        interval: 2000; repeat: true
        running: root.active && Season.live && root.anyFloating
        onTriggered: root.refresh()
    }
    // re-publish once windows have held still for settleMs
    Timer { id: readyTimer; interval: root.settleMs + 40; onTriggered: root.publish() }

    function monName(id) { for (const n in root.mons) if (root.mons[n].id === id) return n; return ""; }
    function visibleOn(n, w) {
        const m = root.mons[n];
        if (!m) return false;
        if (/^special:peek/.test(w.wsName)) return false;
        if (m.special !== "") return w.wsName === m.special;
        return w.ws === m.ws && w.ws >= 0;
    }

    function read() {
        if (!root.active || Hotplug.settling) return;
        const now = Date.now();
        const next = {};
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject;
            if (!o || !o.at || !o.size || o.mapped === false || o.hidden === true) continue;
            const ws = o.workspace || {};
            next[t.address] = { x: o.at[0], y: o.at[1], w: o.size[0], h: o.size[1], ws: Number(ws.id), wsName: String(ws.name || ""),
                                mon: root.monName(o.monitor), floating: !!o.floating, fs: Number(o.fullscreen) || 0,
                                pinned: !!o.pinned, fh: Number(o.focusHistoryID) || 0 };
        }
        const prev = root.wins;
        const ch = Object.assign({}, root.changedAt);
        for (const a in next) {
            const n = next[a], p = prev[a];
            if (!p) { ch[a] = now; continue; }
            const pv = root.lastVisible[a] === true, nv = n.mon && root.visibleOn(n.mon, n);
            const same = Math.abs(p.x - n.x) < 2 && Math.abs(p.y - n.y) < 2 && Math.abs(p.w - n.w) < 2 && Math.abs(p.h - n.h) < 2;
            if (pv && nv && p.mon === n.mon && !same && n.fs !== 2 && p.fs !== 2) {     // fullscreen on / off only hides
                ch[a] = now;
                root.moved(p.mon, a, root.local(p), root.local(n));
            } else if (pv && !nv) {
                // hidden: by a workspace switch / special / Peek (keep the snow), or sent elsewhere (shake)
                const sentAway = p.ws !== n.ws && !/^special:peek/.test(n.wsName) || p.mon !== n.mon;
                if (sentAway) root.moved(p.mon, a, root.local(p), null);
                ch[a] = now;
            } else if (!pv && nv) ch[a] = now;
        }
        for (const a in ch) if (!next[a] && !prev[a]) delete ch[a];
        root.wins = next;
        root.changedAt = ch;
        root.publish();
        // the cache keeps closed windows for 5 s (closewindow can arrive before or after a read)
        for (const a in prev) if (!next[a]) root.gone[a] = { w: prev[a], at: now };
        for (const a in root.gone) if (now - root.gone[a].at > 5000) delete root.gone[a];
    }
    property var gone: ({})          // addr → { w, at }: windows that left the list, for a late closewindow
    property var lastVisible: ({})   // addr → true if it was in the last published layout

    function local(w) {
        const m = root.mons[w.mon] || { x: 0, y: 0 };
        return { x: w.x - m.x, y: w.y - m.y, w: w.w, h: w.h, floating: w.floating };
    }

    function publish() {
        const now = Date.now();
        const lay = {}, fsc = {};
        let floating = false, pending = false;
        for (const n in root.mons) {
            const vis = [];
            for (const a in root.wins) {
                const w = root.wins[a];
                if (w.mon !== n || !root.visibleOn(n, w)) continue;
                if (w.fs === 2) fsc[n] = true;
                vis.push({ addr: a, w: w, z: w.pinned ? 3000 - w.fh : w.floating ? 2000 - w.fh : 0 });
            }
            if (fsc[n]) { lay[n] = []; continue; }
            const b = root.border, out = [];
            for (const v of vis) {
                const L = root.local(v.w);
                const x0 = L.x - b, x1 = L.x + L.w + b, top = L.y - b;
                let spans = [[x0, x1]];
                for (const u of vis) {
                    if (u.z <= v.z) continue;
                    const U = root.local(u.w);
                    const ux0 = U.x - b, ux1 = U.x + U.w + b, uy0 = U.y - b, uy1 = U.y + U.h + b;
                    if (uy0 > top + 2 || uy1 < top - 12) continue;     // doesn't reach this edge's snow band
                    spans = root.cut(spans, ux0, ux1);
                }
                spans = spans.filter(s => s[1] - s[0] >= 8);
                if (v.w.floating) floating = true;
                const since = now - (root.changedAt[v.addr] || 0);
                const sw = now - (root.switchingAt[n] || 0);
                const ready = since >= root.settleMs && sw >= root.settleMs;
                if (!ready) pending = true;
                out.push({ addr: v.addr, x: L.x, y: L.y, w: L.w, h: L.h, floating: v.w.floating, ready: ready, spans: spans });
            }
            lay[n] = out;
        }
        const seen = {};
        for (const n in lay) for (const e of lay[n]) seen[e.addr] = true;
        root.lastVisible = seen;
        root.layout = lay;
        root.fullscreen = fsc;
        root.anyFloating = floating;
        if (pending) readyTimer.restart();
        root.changed();
    }
    function cut(spans, a, b) {
        const out = [];
        for (const s of spans) {
            if (b <= s[0] || a >= s[1]) { out.push(s); continue; }
            if (a > s[0]) out.push([s[0], a]);
            if (b < s[1]) out.push([b, s[1]]);
        }
        return out;
    }

    // ── Events ──
    Connections {
        target: Hyprland
        enabled: root.active
        function onRawEvent(event) {
            const n = event.name;
            if (n === "closewindow") {
                const a = String(event.data);
                const w = root.wins[a] || (root.gone[a] && root.gone[a].w);
                if (w && w.mon && root.lastVisible[a] === true && !root.fullscreen[w.mon]) root.closed(w.mon, a, root.local(w));
                const m = Object.assign({}, root.wins); delete m[a]; root.wins = m;
                delete root.gone[a];
                root.publish();
                root.refresh();
            } else if (n === "workspacev2" || n === "activespecialv2" || n === "focusedmonv2") {
                const mon = n === "activespecialv2" ? String(event.data).split(",")[2] : n === "focusedmonv2" ? String(event.data).split(",")[0]
                          : (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "");
                if (n !== "focusedmonv2" && mon) {
                    const s = Object.assign({}, root.switchingAt); s[mon] = Date.now(); root.switchingAt = s;
                    root.switching(mon);
                }
                root.refresh(true);
            } else if (n.startsWith("monitoradded") || n.startsWith("monitorremoved") || n === "configreloaded") {
                if (n === "configreloaded") optProbe.running = true;
                root.refresh(true);
            } else if (n === "openwindow" || n === "movewindowv2" || n === "changefloatingmode" || n === "fullscreen"
                       || n === "activewindowv2" || n === "pin" || n === "moveworkspacev2") {
                root.refresh(n === "moveworkspacev2");
            }
        }
    }
    Connections {
        target: Hotplug
        enabled: root.active
        function onSettlingChanged() { if (Hotplug.settling) { root.layout = ({}); root.changed(); } }
        function onSettled() { root.refresh(true); }
    }
    Connections {
        target: Season
        function onLiveChanged() { if (Season.live) root.refresh(true); }
    }
}
