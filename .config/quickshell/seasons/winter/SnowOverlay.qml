// WINTER's overlay on one screen (hosted by SeasonLayer.qml): snow piles on the top edges of the
// visible windows, falls when a window closes or moves, and lands in a snowbank along the bottom that
// the desktop's snowfall builds up too. The cursor brushes through it (SeasonCursor). Widget and panel
// piles (WinterPile) drop their snow here (Season.spill). Window data: SeasonWindows.
//
// Cost: caps are static pictures (SnowCap) grown every 2 s and repainted only when a column changed by
// half a pixel; falling snow is a shader per burst (SnowBurst) on the Season clock, at most
// Season.maxBursts at once on all screens (the rest goes straight into the bank); the bank repaints while
// snow lands. With everything built up, nothing moving and the cursor away, nothing here redraws.
import QtQuick
import "../.."
import "snow.js" as Snow

Item {
    id: ov
    property string screenName: ""
    property bool live: true

    readonly property real colW: Season.param("column", 4)
    readonly property real capMax: Season.capPx(height)
    readonly property real tau: Season.param("buildSeconds", 60) / Season.buildup
    readonly property real gravity: Season.param("gravity", 900)
    readonly property bool melting: Season.melting
    readonly property color snow: Season.color("snow", "#f4f8ff")
    readonly property color shade: Season.color("shade", "#b9c9e2")
    readonly property var entries: SeasonWindows.layout[screenName] || []
    readonly property real lipRoom: 5          // SnowCap.ov

    property var caps: ({})          // addr → { heights, tgt, item, entry }
    property bool switchHide: false

    // ── Caps ──
    Item {
        id: capLayer
        anchors.fill: parent
        opacity: ov.switchHide ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: ov.switchHide ? 60 : 250 } }
    }
    // pack files load by URL: Quickshell doesn't resolve sibling types inside a pack folder
    readonly property Component capComp: Qt.createComponent(Qt.resolvedUrl("SnowCap.qml"))

    function colsFor(e) { return Math.max(1, Math.ceil((e.w + 2 * SeasonWindows.border) / ov.colW)); }
    function x0Of(e) { return e.x - SeasonWindows.border; }
    function sync() {
        const seen = {};
        let allReady = true;
        const b = SeasonWindows.border;
        for (const e of ov.entries) {
            seen[e.addr] = true;
            if (!e.ready) allReady = false;
            let c = ov.caps[e.addr];
            const cols = ov.colsFor(e);
            if (!c || c.heights.length !== cols) {
                const keep = c ? c.item : null;
                c = { heights: new Array(cols).fill(0), tgt: Snow.targets(cols, ov.colW, Snow.seed(e.addr)), item: keep, entry: e };
                ov.caps[e.addr] = c;
            }
            c.entry = e;
            const fresh = !c.item;
            if (fresh) c.item = ov.capComp.createObject(capLayer, { colW: ov.colW, capMax: ov.capMax, ov: ov.lipRoom });
            const it = c.item;
            it.capMax = ov.capMax;
            it.x = e.x - b - ov.lipRoom;
            it.width = cols * ov.colW + 2 * ov.lipRoom;
            it.y = e.y - b - it.base;
            it.snow = ov.snow; it.shade = ov.shade;
            it.shown = e.ready;
            ov.mask(c, fresh);
        }
        // windows no longer shown here: hide the picture, keep the snow while the window exists
        for (const a in ov.caps) {
            if (seen[a]) continue;
            const c = ov.caps[a];
            if (c.item) { c.item.destroy(); c.item = null; }
            if (!SeasonWindows.wins[a]) delete ov.caps[a];
        }
        if (allReady) ov.switchHide = false;
        ov.growing = ov.roomLeft();
        ov.report();
    }
    function visibleCol(e, i) {
        const x = ov.x0Of(e) + (i + 0.5) * ov.colW;
        return e.spans.some(s => x >= s[0] && x < s[1]);
    }
    // snow only on the visible spans; a covered part starts again from nothing
    function mask(c, force) {
        for (let i = 0; i < c.heights.length; i++) if (!ov.visibleCol(c.entry, i)) c.heights[i] = 0;
        ov.paint(c, force === true);
    }
    function paint(c, force) {
        if (!c.item) return;
        let diff = force ? 1 : 0;
        const p = c.painted || [];
        if (!force) for (let i = 0; i < c.heights.length && diff < 0.5; i++) diff = Math.max(diff, Math.abs(c.heights[i] - (p[i] || 0)));
        if (diff < 0.5 && !force) return;
        c.painted = c.heights.slice();
        c.item.heights = c.painted;
    }

    // Season.tick (every 5 s for everything, only while something grows or melts): a dusting within ~20 s,
    // most of the way in a few minutes (×1); melting once off. This overlay is a grower only while a cap
    // or the bank still has room: full, it unregisters and nothing here runs.
    property bool growing: true          // a cap can still grow
    property bool bankRoom: true         // the bank can still take the snowfall
    readonly property bool wantsTicks: ov.melting || (ov.growing && ov.entries.length > 0) || (ov.bankRoom && ov.feed > 0)
    // registered under "ov:<screen>" only once the screen is known; a key that changes is dropped first
    property string regKey: ""
    function register() {
        const k = ov.screenName ? "ov:" + ov.screenName : "";
        if (ov.regKey && ov.regKey !== k) Season.growing(ov.regKey, false);
        ov.regKey = k;
        if (k) Season.growing(k, ov.wantsTicks);
    }
    onWantsTicksChanged: register()
    onScreenNameChanged: register()
    Connections {
        target: Season
        function onTick() {
            const dt = Season.tickMs / 1000;
            if (ov.melting) {
                ov.meltCaps();
                const bankLeft = (ov.bank ? (ov.bank.meltTick(dt), ov.bank.total) : 0) + (ov.balls ? ov.balls.meltTick(dt) : 0);
                const key = ov.screenName, left = ov.capsLeft + bankLeft + ov.queue.length + ov.bursts.length;
                Qt.callLater(() => Season.melted(key, left));    // may end the season: this overlay goes with it
                return;
            }
            if (ov.growing && ov.entries.length > 0) ov.grow(dt);
            if (ov.bankRoom && ov.bank) ov.bankRoom = ov.bank.feedTick(dt);
        }
    }
    function grow(dt) {
        let any = false;
        for (const e of ov.entries) {
            const c = ov.caps[e.addr];
            if (!c || !e.ready) { any = true; continue; }
            const moved = Snow.grow(c.heights, c.tgt, ov.capMax, dt, ov.tau, i => ov.visibleCol(e, i));
            if (moved > 0.001) any = true;
            ov.paint(c, false);
        }
        ov.growing = any;
        ov.report();
    }
    function meltCaps() {
        let left = 0;
        for (const a in ov.caps) {
            const c = ov.caps[a];
            left += Snow.melt(c.heights, 0.12, 0.08);
            ov.paint(c, false);
        }
        ov.capsLeft = left;
        ov.report();
    }
    property real capsLeft: 0
    // does any shown cap still have room to grow (or a window still settling)?
    function roomLeft() {
        for (const e of ov.entries) {
            const c = ov.caps[e.addr];
            if (!c || !e.ready) return true;
            for (let i = 0; i < c.heights.length; i++)
                if (c.heights[i] < ov.capMax * c.tgt[i] - 0.01 && ov.visibleCol(e, i)) return true;
        }
        return false;
    }
    function fill() {
        for (const e of ov.entries) {
            const c = ov.caps[e.addr];
            if (!c) continue;
            for (let i = 0; i < c.heights.length; i++) c.heights[i] = ov.capMax * c.tgt[i];
            ov.mask(c, true);
        }
        if (ov.bank) {
            ov.bank.ensure();
            for (let i = 0; i < ov.bank.levels.length; i++) ov.bank.levels[i] = ov.bank.ceilingAt(i);
            ov.bank.measure();
            ov.bank.paintIfMoved(true);
        }
        ov.report();
    }

    // ── Falling snow ──
    Item { id: burstLayer; anchors.fill: parent }
    readonly property Component burstComp: Qt.createComponent(Qt.resolvedUrl("SnowBurst.qml"))
    property var bursts: []
    property int flakesInAir: 0
    property real seedN: 1
    property int merged: 0           // drops that went straight to the bank (burst budget full)

    // Drop snow: heights h (px per column, colW apart) starting at screen x x0, sitting on y. share: how
    // much of it falls (the rest is lost), kick: px/s sideways, lift: px/s up (snow knocked out of the bank).
    // The bank gets what lands, when it lands; over the burst budget it goes straight there.
    function drop(x0, y, h, share, kick, lift) {
        let sum = 0, n = 0;
        const spans = [];
        let cur = null;
        for (let i = 0; i < h.length; i++) {
            const x = x0 + i * ov.colW;
            if (h[i] > 0.3) { sum += h[i]; n++; if (!cur) { cur = [x, x + ov.colW]; spans.push(cur); } else cur[1] = x + ov.colW; }
            else cur = null;
        }
        if (!n) return;
        const ground = ov.height - 2;
        const tl = 0.15 + (lift || 0) / ov.gravity + Math.sqrt(2 * Math.max(1, ground - y) / ov.gravity);
        const now = Date.now();
        const animate = Season.animated && ov.live && Season.takeBurst();
        for (let i = 0; i < h.length; i += 2) {
            if (h[i] <= 0.3) continue;
            const x = x0 + (i + 1) * ov.colW + kick * tl;
            const at = animate ? now + tl * 1000 + Snow.noise(i, ov.seedN) * 250 : now;
            ov.queue.push({ at: at, x: x, amt: (h[i] + (h[i + 1] || 0)) * share * 0.9 });
        }
        ov.queue.sort((p, q) => p.at - q.at);
        depositTimer.start();
        if (!animate) { ov.merged++; ov.report(); return; }
        let sp = spans.slice();
        while (sp.length > 4) {
            let best = 0, gap = 1e9;
            for (let k = 0; k < sp.length - 1; k++) { const g = sp[k + 1][0] - sp[k][1]; if (g < gap) { gap = g; best = k; } }
            sp.splice(best, 2, [sp[best][0], sp[best + 1][1]]);
        }
        const amount = Math.min(1, sum / n / ov.capMax) * share * Season.flakeScale;
        const fl = Math.round(n * amount * 5 * 0.8);
        ov.seedN = (ov.seedN * 1.618 + 0.37) % 97;
        if (ov.bursts.length === 0) Season.hold();
        const item = ov.burstComp.createObject(burstLayer, { edgeY: y, ground: ground, colW: ov.colW, amount: amount, drift: kick,
                                                             lift: lift || 0, seed: ov.seedN, gravity: ov.gravity, spanList: sp, snow: ov.snow });
        ov.bursts = ov.bursts.concat([{ item: item, t0: Season.t, flakes: fl }]);
        ov.flakesInAir += fl;
        if (fl > 200) Season.sound();
        ov.report();
    }
    // a window's cap: what's on it falls (share of it), the cap starts again
    function fall(addr, rect, share, kick) {
        const c = ov.caps[addr];
        if (!c) return;
        const h = c.heights.slice();
        for (let i = 0; i < c.heights.length; i++) c.heights[i] = 0;
        ov.paint(c, true);
        ov.drop(rect.x - SeasonWindows.border, rect.y - SeasonWindows.border, h, share, kick, 0);
    }
    Connections {
        target: Season
        enabled: ov.bursts.length > 0
        function onTChanged() {
            const keep = [];
            for (const b of ov.bursts) {
                b.item.age = Math.max(0, Season.t - b.t0);
                if (b.item.done) { b.item.destroy(); ov.flakesInAir -= b.flakes; Season.endBurst(); }
                else keep.push(b);
            }
            if (keep.length !== ov.bursts.length) {
                ov.bursts = keep;
                if (!keep.length) { Season.release(); ov.flakesInAir = 0; ov.report(); }
            }
        }
    }
    function dropBursts() {
        for (const b of ov.bursts) { b.item.destroy(); Season.endBurst(); }
        if (ov.bursts.length) Season.release();
        ov.bursts = [];
        ov.flakesInAir = 0;
        ov.flush();
    }
    onLiveChanged: if (!live) dropBursts()
    Component.onDestruction: {
        if (ov.regKey) Season.growing(ov.regKey, false);
        for (const b of ov.bursts) { b.item.destroy(); Season.endBurst(); }
        if (ov.bursts.length) Season.release();
        SeasonCursor.setHot("ov:" + ov.screenName, false);
    }

    // ── Snowbank ──
    property var queue: []
    Timer {
        id: depositTimer; interval: 100; repeat: true
        onTriggered: {
            const now = Date.now();
            let k = 0;
            while (k < ov.queue.length && ov.queue[k].at <= now) { if (ov.bank) ov.bank.deposit(ov.queue[k].x, ov.queue[k].amt); k++; }
            if (k) ov.bankRoom = true;          // smoothing after a landing can leave room for the snowfall
            if (k) ov.queue.splice(0, k);
            if (!ov.queue.length) { stop(); ov.report(); }
        }
    }
    function flush() {
        if (ov.bank) for (const d of ov.queue) ov.bank.deposit(d.x, d.amt);
        ov.queue = [];
        depositTimer.stop();
    }
    Loader {
        id: bankLoader
        anchors.bottom: parent.bottom
        width: parent.width
        height: item ? item.height : 0
        source: "SnowBank.qml"
    }
    readonly property var bank: bankLoader.item
    // the desktop snowfall landing: px a minute at a dune's top, by Settings → Snowfall (none = no feed)
    readonly property real feed: [0, 3, 5, 8][Math.max(0, Math.min(3, Theme.cfg.seasonDensity | 0))] * Season.bankPx(height) / 40
    Binding { target: bankLoader.item; property: "width"; value: ov.width; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "colW"; value: ov.colW; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "bankMax"; value: Season.bankPx(ov.height); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "meltSeconds"; value: Season.param("meltSeconds", 180); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "feed"; value: ov.melting ? 0 : ov.feed; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "melting"; value: ov.melting; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "snow"; value: ov.snow; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "shade"; value: ov.shade; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "live"; value: ov.live; when: bankLoader.status === Loader.Ready }
    Connections { target: Roles; function onDockedChanged() { if (ov.bank) ov.bank.clear(); } }

    // ── Snowballs and snowmen on the bank (Snowballs.qml): only with the mouse brush, which rolls them ──
    Loader {
        id: ballsLoader
        anchors.fill: parent
        active: Season.toys
        source: "Snowballs.qml"
    }
    readonly property var balls: ballsLoader.item
    Binding { target: ballsLoader.item; property: "screenName"; value: ov.screenName; when: ballsLoader.status === Loader.Ready }
    Binding { target: ballsLoader.item; property: "bank"; value: ov.bank; when: ballsLoader.status === Loader.Ready }
    Binding { target: ballsLoader.item; property: "live"; value: ov.live; when: ballsLoader.status === Loader.Ready }

    // melting (the season turned off): the tick above tells Season what's left, so the overlay goes once it's gone
    onMeltingChanged: if (melting) { ov.capsLeft = 1; ov.growing = false; }

    // ── Spills from widgets / panels (WinterPile) ──
    Connections {
        target: Season
        function onSpill(screen, x0, x1, y, depth, drift) {
            if (screen !== ov.screenName || x1 <= x0) return;
            const n = Math.max(1, Math.round((x1 - x0) / ov.colW));
            const h = [];
            for (let i = 0; i < n; i++) h.push(depth * (0.7 + 0.6 * Snow.noise(i, ov.seedN)));
            ov.drop(x0, y, h, 1, drift, 0);
        }
    }

    // ── The mouse brush: the cursor pushes snow aside and knocks some loose; dents refill as snow builds ──
    // While the cursor sweeps through a cap or the bank, the dent is only drawn (dent.frag on that picture,
    // over the path since the last commit); it's written into the heights, with one toss of loose snow, at
    // most every 250 ms and when the cursor leaves.
    readonly property real reach: 40
    readonly property real brushR: 12 * height / 1440
    property var btarget: null       // { kind: "cap", addr } | { kind: "bank" }
    property var path: []            // cursor x (screen) since the last commit
    Timer { id: commitTimer; interval: 250; onTriggered: ov.commitBrush() }
    Connections {
        target: SeasonCursor
        enabled: ov.live
        function onMoved() { ov.brushAt(SeasonCursor.screen === ov.screenName); }
    }
    function brushAt(here) {
        const key = "ov:" + ov.screenName;
        if (!here) { SeasonCursor.setHot(key, false); if (ov.balls) SeasonCursor.setHot("balls:" + ov.screenName, false); ov.endBrush(); return; }
        const x = SeasonCursor.x, y = SeasonCursor.y;
        // a ball being pushed (or one being rolled up) takes the cursor; the bank isn't brushed then
        if (ov.balls && ov.balls.cursor(x, y, SeasonCursor.vx, SeasonCursor.sweeping)) { ov.endBrush(); return; }
        const b = SeasonWindows.border, r = ov.brushR;
        let near = false, hit = null;
        if (ov.bank && ov.bank.peak > 0.5 && y > ov.height - ov.bank.peak - ov.reach) {
            near = true;
            if (y > ov.height - ov.bank.levelAt(x) - 3) hit = { kind: "bank" };
        }
        for (const e of ov.entries) {
            const c = ov.caps[e.addr];
            if (!c || !e.ready || !c.item) continue;
            const x0 = ov.x0Of(e) - ov.lipRoom, x1 = e.x + e.w + b + ov.lipRoom, base = e.y - b;
            if (x < x0 - ov.reach || x > x1 + ov.reach || y < base - ov.capMax - ov.reach || y > base + ov.reach) continue;
            near = true;
            if (x >= x0 && x <= x1 && y >= base - ov.capMax - r * 0.5 && y <= base + 3) hit = { kind: "cap", addr: e.addr };
        }
        SeasonCursor.setHot(key, near);
        if (!hit || !SeasonCursor.sweeping) { ov.endBrush(); return; }
        if (!ov.btarget || ov.btarget.kind !== hit.kind || ov.btarget.addr !== hit.addr) { ov.endBrush(); ov.btarget = hit; }
        ov.path.push(x);
        const pic = ov.brushPic(hit);
        if (pic) {
            const off = hit.kind === "cap" ? pic.x : 0;
            pic.dentX0 = ov.path[0] - off; pic.dentX1 = x - off; pic.dentR = hit.kind === "cap" ? r : r * 1.3;
            pic.denting = true;
        }
        if (!commitTimer.running) commitTimer.start();
    }
    function brushPic(t) {
        if (!t) return null;
        if (t.kind === "bank") return ov.bank;
        const c = ov.caps[t.addr];
        return c ? c.item : null;
    }
    // write the path's dents into the heights; one toss of what came loose
    function commitBrush() {
        const t = ov.btarget, pts = ov.path;
        ov.path = [];
        if (!t || !pts.length) return;
        const r = ov.brushR, vx = SeasonCursor.vx;
        const pick = [];
        for (const x of pts) if (!pick.length || Math.abs(x - pick[pick.length - 1]) >= r * 0.5) pick.push(x);
        if (pick[pick.length - 1] !== pts[pts.length - 1]) pick.push(pts[pts.length - 1]);
        const pic = ov.brushPic(t);
        if (t.kind === "cap") {
            const c = ov.caps[t.addr], e = c ? c.entry : null;
            if (!c || !e) return;
            const x0 = ov.x0Of(e), loose = new Array(c.heights.length).fill(0);
            for (const x of pick) {
                const d = Snow.dent(c.heights, ov.colW, x - x0, r, vx, 0.75);
                if (d) for (let i = 0; i < d.loose.length; i++) loose[d.x0 + i] += d.loose[i];
            }
            ov.paint(c, true);
            ov.growing = true;
            ov.drop(x0, e.y - SeasonWindows.border, loose, 1, vx * 0.15, 30);
        } else if (ov.bank) {
            let sum = 0;
            for (const x of pick) sum += ov.bank.brush(x, r * 1.3, vx);
            ov.bankRoom = true;
            const xl = pts[pts.length - 1];
            if (sum > 0.3) {
                const n = Math.max(1, Math.round(r * 2.6 / ov.colW));
                ov.drop(xl - r * 1.3, ov.height - ov.bank.levelAt(xl), new Array(n).fill(sum / n * 0.8), 1, vx * 0.2, 160);
            }
        }
        if (pic) pic.dentR = 0;              // it's in the picture now
    }
    function endBrush() {
        commitTimer.stop();
        ov.commitBrush();
        const pic = ov.brushPic(ov.btarget);
        if (pic) pic.denting = false;
        ov.btarget = null;
    }

    // ── Window events ──
    Connections {
        target: SeasonWindows
        function onChanged() { ov.growing = ov.roomLeft(); }
        function onClosed(screen, addr, rect) { if (screen === ov.screenName) { ov.fall(addr, rect, 1, 0); ov.forget(addr); } }
        function onMoved(screen, addr, from, to) {
            if (screen !== ov.screenName) return;
            const kick = to ? Math.max(-30, Math.min(30, (to.x - from.x) * 0.1)) : 0;
            ov.fall(addr, from, 0.75, kick);
        }
        function onSwitching(screen) { if (screen === ov.screenName) ov.switchHide = true; }
    }
    function forget(addr) {
        const c = ov.caps[addr];
        if (c && c.item) c.item.destroy();
        delete ov.caps[addr];
    }
    Connections { target: Season; function onFillRequested() { ov.fill(); } }
    Component.onCompleted: sync()
    onEntriesChanged: Qt.callLater(ov.sync)
    onCapMaxChanged: Qt.callLater(ov.sync)

    function report() {
        if (!ov.screenName) return;
        let top = 0;
        for (const e of ov.entries) { const c = ov.caps[e.addr]; if (c) for (const v of c.heights) if (v > top) top = v; }
        Season.report(ov.screenName, { caps: ov.entries.filter(e => ov.caps[e.addr] && ov.caps[e.addr].heights.some(v => v > 0.4)).length,
                                       windows: ov.entries.length, capTop: Math.round(top * 10) / 10, falling: ov.flakesInAir,
                                       bursts: ov.bursts.length, merged: ov.merged,
                                       bank: ov.bank ? Math.round(ov.bank.peak * 10) / 10 : 0, queued: ov.queue.length, hidden: ov.switchHide,
                                       balls: ov.balls ? ov.balls.looseCount() : 0, snowmen: ov.balls ? ov.balls.snowmenCount() : 0,
                                       rolling: ov.balls ? ov.balls.moving : false });
    }
}
