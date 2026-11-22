// WINTER: snow piled on a desktop widget's or a HUD panel's top edge (through SeasonPile.qml in
// WidgetCard / HudFrame). It's drawn in the surface's own window, so windows cover it like the card.
// Grows like the window caps (a little lower); dragging or resizing the widget makes it slide toward the
// trailing side and drip off over about a second (Season.spill → the overlay's falling snow and the
// bank) instead of dropping at once; the cursor brushes it like the rest. Melts once the season is off.
import QtQuick
import "../.."
import "snow.js" as Snow

Item {
    id: pile
    property var hook: null
    anchors.fill: parent

    readonly property string screenName: hook ? hook.screenName : ""
    readonly property string key: "pile:" + (hook ? hook.key || "" : "") + ":" + screenName
    readonly property real colW: Season.param("column", 4)
    readonly property real lip: 5
    readonly property real capMax: Season.capPx(hook && hook.scr ? hook.scr.height : 1440) * 0.8
    readonly property real tau: Season.param("buildSeconds", 60) / Season.buildup
    readonly property int cols: Math.max(1, Math.ceil(width / colW))
    readonly property bool live: !!hook && Season.live && Season.liveOn(screenName)
    readonly property bool melting: Season.melting
    property var heights: []
    property var tgt: []
    property bool growing: true

    onColsChanged: reshape()
    Component.onCompleted: reshape()
    // keep the snow (stretched) when the card is resized
    function reshape() {
        let old = pile.heights;
        const n = pile.cols, a = new Array(n).fill(0);
        if (!old.length && pile.hook) old = Season.kept(pile.key) || [];      // a re-created host: its snow back
        if (old.length) for (let i = 0; i < n; i++) a[i] = old[Math.min(old.length - 1, Math.floor(i * old.length / n))];
        pile.heights = a;
        pile.tgt = Snow.targets(n, pile.colW, Snow.seed(pile.key));
        pile.growing = a.some((v, i) => v < pile.capMax * pile.tgt[i] - 0.01);
        pile.paint(true);
    }

    Loader {
        id: capLoader
        source: "SnowCap.qml"
        onLoaded: { item.ov = pile.lip; item.shown = true; pile.paint(true); }
    }
    Binding { target: capLoader.item; property: "capMax"; value: pile.capMax; when: capLoader.status === Loader.Ready }
    Binding { target: capLoader.item; property: "colW"; value: pile.colW; when: capLoader.status === Loader.Ready }
    Binding { target: capLoader.item; property: "width"; value: pile.cols * pile.colW + 2 * pile.lip; when: capLoader.status === Loader.Ready }
    Binding { target: capLoader.item; property: "x"; value: -pile.lip; when: capLoader.status === Loader.Ready }
    Binding { target: capLoader.item; property: "y"; value: capLoader.item ? -capLoader.item.base : 0; when: capLoader.status === Loader.Ready }
    Binding { target: capLoader.item; property: "snow"; value: Season.color("snow", "#f4f8ff"); when: capLoader.status === Loader.Ready }
    Binding { target: capLoader.item; property: "shade"; value: Season.color("shade", "#b9c9e2"); when: capLoader.status === Loader.Ready }
    property var painted: []
    function paint(force) {
        const c = capLoader.item;
        if (!c) return;
        let diff = force ? 1 : 0;
        if (!force) for (let i = 0; i < pile.heights.length && diff < 0.5; i++) diff = Math.max(diff, Math.abs(pile.heights[i] - (pile.painted[i] || 0)));
        if (diff < 0.5) return;
        pile.painted = pile.heights.slice();
        c.heights = pile.painted;
        if (pile.hook) Season.keep(pile.key, pile.painted);
    }

    // Season.tick (every 5 s for everything, only while something grows or melts): build-up (not while it's
    // moving), melting once the season is off. A full pile unregisters and costs nothing.
    readonly property bool wantsTicks: pile.melting || (pile.growing && !pile.sliding)
    // registered only once the hook (and so the key and screen) is known; a key that changes is dropped first
    property string regKey: ""
    readonly property int uid: Math.floor(Math.random() * 1e9)
    function register() {
        const k = pile.hook && pile.screenName ? pile.key + "#" + pile.uid : "";   // per instance: an old and a new host can overlap
        if (pile.regKey && pile.regKey !== k) Season.growing(pile.regKey, false);
        pile.regKey = k;
        if (k) Season.growing(k, pile.wantsTicks);
    }
    onWantsTicksChanged: register()
    onKeyChanged: {
        if (pile.hook && !pile.heights.some(v => v > 0)) pile.reshape();      // the key is known now: its kept snow
        register();
    }
    Connections {
        target: Season
        enabled: pile.live && !!pile.hook
        function onTick() {
            const dt = Season.tickMs / 1000;
            if (pile.melting) {
                const left = Snow.melt(pile.heights, 1 - Math.pow(0.88, dt / 2), 0.08 * dt / 2), key = pile.key;
                pile.paint(left <= 0.05);
                Qt.callLater(() => Season.melted(key, left));     // may end the season: this pile goes with it
                return;
            }
            if (pile.sliding) return;
            const was = pile.growing;
            pile.growing = Snow.grow(pile.heights, pile.tgt, pile.capMax, dt, pile.tau, null) > 0.001;
            pile.paint(was && !pile.growing);            // the last step up to full always shows, once
        }
    }
    Connections { target: Season; function onFillRequested() { for (let i = 0; i < pile.heights.length; i++) pile.heights[i] = pile.capMax * pile.tgt[i]; pile.paint(true); } }

    // ── dragged / resized: the snow slides toward the trailing side and drips off, ~1 s after it stops ──
    property int slideLeft: 0
    readonly property bool sliding: slideLeft > 0 || (!!hook && hook.moving)
    property var lastPos: null
    property int dir: -1
    property real dripEdge: 0
    property real dripAll: 0
    property int slideTick: 0
    Timer {
        interval: 120; repeat: true
        running: pile.live && pile.sliding
        onTriggered: pile.slide()
    }
    function slide() {
        const pos = pile.hook.screenPos();
        const dx = pile.lastPos ? pos.x - pile.lastPos.x : 0;
        pile.lastPos = pos;
        if (pile.hook.moving) pile.slideLeft = 8; else pile.slideLeft--;
        if (dx > 1.5) pile.dir = -1; else if (dx < -1.5) pile.dir = 1;
        const h = pile.heights, n = h.length;
        // one column toward the trailing side; the end column goes over the edge
        if (pile.dir < 0) { pile.dripEdge += h[0]; for (let i = 0; i < n - 1; i++) h[i] = h[i + 1]; h[n - 1] *= 0.6; }
        else { pile.dripEdge += h[n - 1]; for (let i = n - 1; i > 0; i--) h[i] = h[i - 1]; h[0] *= 0.6; }
        // and some loosens all along it
        for (let i = 0; i < n; i++) { const t = h[i] * 0.07; h[i] -= t; pile.dripAll += t; }
        pile.paint(true);
        if (++pile.slideTick % 3 === 0 || pile.slideLeft <= 0) {
            const edgeX = pile.dir < 0 ? pos.x - 2 : pos.x + pile.width + 2;
            if (pile.dripEdge > 0.5) Season.spill(pile.screenName, edgeX - 8, edgeX + 8, pos.y, pile.dripEdge / 4, -dx * 2);
            if (pile.dripAll > 2) Season.spill(pile.screenName, pos.x, pos.x + pile.width, pos.y, pile.dripAll / n, -dx * 2);
            pile.dripEdge = 0; pile.dripAll = 0;
        }
        if (pile.slideLeft <= 0 && !pile.hook.moving) { pile.lastPos = null; pile.growing = true; }   // refills from here
    }

    // ── the mouse brush: the dent is drawn by dent.frag while the cursor sweeps through, written into the
    // heights (one repaint, one toss) at most every 250 ms and when the cursor leaves ──
    readonly property real reach: 40
    readonly property real brushR: 12 * (hook && hook.scr ? hook.scr.height : 1440) / 1440
    property var path: []            // cursor x, pile coordinates, since the last commit
    Timer { id: commitTimer; interval: 250; onTriggered: pile.commitBrush() }
    Connections {
        target: SeasonCursor
        enabled: pile.live && !pile.sliding
        function onMoved() { pile.brush(); }
    }
    Component.onDestruction: { SeasonCursor.setHot(pile.key, false); if (pile.regKey) Season.growing(pile.regKey, false); }
    function covered(x, y) {
        if (pile.hook.above) return false;
        return (SeasonWindows.layout[pile.screenName] || []).some(e => x >= e.x && x < e.x + e.w && y >= e.y && y < e.y + e.h);
    }
    function brush() {
        if (SeasonCursor.screen !== pile.screenName || !pile.visible) { SeasonCursor.setHot(pile.key, false); pile.endBrush(); return; }
        const pos = pile.hook.screenPos();
        const lx = SeasonCursor.x - pos.x, ly = SeasonCursor.y - pos.y, r = pile.brushR;
        const near = lx > -pile.lip - pile.reach && lx < pile.width + pile.lip + pile.reach
                  && ly > -pile.capMax - pile.reach && ly < pile.reach && !pile.covered(SeasonCursor.x, SeasonCursor.y);
        SeasonCursor.setHot(pile.key, near);
        const inside = near && SeasonCursor.sweeping && lx >= -pile.lip && lx <= pile.width + pile.lip && ly >= -pile.capMax - r * 0.5 && ly <= 3;
        if (!inside) { pile.endBrush(); return; }
        pile.path.push(lx);
        const c = capLoader.item;
        if (c) { c.dentX0 = pile.path[0] + pile.lip; c.dentX1 = lx + pile.lip; c.dentR = r; c.denting = true; }
        if (!commitTimer.running) commitTimer.start();
    }
    function commitBrush() {
        const pts = pile.path;
        pile.path = [];
        if (!pts.length) return;
        const r = pile.brushR, vx = SeasonCursor.vx, loose = new Array(pile.heights.length).fill(0);
        let last = -1e9;
        for (let k = 0; k < pts.length; k++) {
            const x = pts[k];
            if (Math.abs(x - last) < r * 0.5 && k !== pts.length - 1) continue;
            last = x;
            const d = Snow.dent(pile.heights, pile.colW, x, r, vx, 0.75);
            if (d) for (let i = 0; i < d.loose.length; i++) loose[d.x0 + i] += d.loose[i];
        }
        let sum = 0, a = -1, z = -1;
        for (let i = 0; i < loose.length; i++) if (loose[i] > 0.05) { sum += loose[i]; if (a < 0) a = i; z = i; }
        if (sum > 0.2) {
            const pos = pile.hook.screenPos();
            Season.spill(pile.screenName, pos.x + a * pile.colW, pos.x + (z + 1) * pile.colW, pos.y, sum / (z - a + 1), vx * 0.15);
        }
        pile.growing = true;
        pile.paint(true);
        if (capLoader.item) capLoader.item.dentR = 0;     // it's in the picture now
    }
    function endBrush() {
        commitTimer.stop();
        pile.commitBrush();
        if (capLoader.item) capLoader.item.denting = false;
    }
}
