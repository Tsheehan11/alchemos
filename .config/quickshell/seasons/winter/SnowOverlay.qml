// WINTER's overlay on one screen (hosted by SeasonLayer.qml): snow builds up on the top edges of the
// visible windows, falls when a window closes or moves, and lands in a snowbank along the bottom that
// melts. Window data: SeasonWindows (layout, closed, moved, switching).
//
// Cost: caps are static pictures (SnowCap), grown every 4 s and repainted only when a column changed by
// half a pixel; falling snow is a shader per burst (SnowBurst) on the Season clock, held only while
// something falls; the bank repaints while snow lands and every 3 s while it melts. With everything
// built up and nothing moving, nothing here redraws.
import QtQuick
import "../.."

Item {
    id: ov
    property string screenName: ""
    property bool live: true

    readonly property real colW: Season.param("column", 4)
    readonly property real capMax: Season.param("capMax", 6)
    readonly property real buildMinutes: Season.param("buildMinutes", 10)
    readonly property real gravity: Season.param("gravity", 900)
    readonly property color snow: Season.color("snow", "#f4f8ff")
    readonly property color shade: Season.color("shade", "#b9c9e2")
    readonly property var entries: SeasonWindows.layout[screenName] || []

    property var caps: ({})          // addr → { heights, painted, item, entry }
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
    function sync() {
        const seen = {};
        let allReady = true;
        const b = SeasonWindows.border;
        for (const e of ov.entries) {
            seen[e.addr] = true;
            if (!e.ready) allReady = false;
            let c = ov.caps[e.addr];
            const cols = ov.colsFor(e);
            if (!c) {
                c = { heights: new Array(cols).fill(0), painted: [], item: null, entry: e };
                ov.caps[e.addr] = c;
            }
            if (c.heights.length !== cols) {           // resized without an event we caught: start again
                c.heights = new Array(cols).fill(0);
                c.painted = [];
            }
            c.entry = e;
            const fresh = !c.item;
            if (fresh) c.item = ov.capComp.createObject(capLayer, { colW: ov.colW, capMax: ov.capMax });
            const it = c.item;
            it.x = e.x - b;
            it.width = cols * ov.colW;
            it.y = e.y - b - it.height;
            it.round = SeasonWindows.rounding + b;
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
        ov.report();
    }
    // snow only on the visible spans; a covered part starts again from nothing
    function mask(c, force) {
        const e = c.entry, x0 = e.x - SeasonWindows.border;
        for (let i = 0; i < c.heights.length; i++) {
            const x = x0 + (i + 0.5) * ov.colW;
            if (!e.spans.some(s => x >= s[0] && x < s[1])) c.heights[i] = 0;
        }
        ov.paint(c, force === true);
    }
    // repaint only when a column changed by half a pixel since the last paint
    function paint(c, force) {
        if (!c.item) return;
        let diff = force ? 1 : 0;
        if (!force) for (let i = 0; i < c.heights.length && diff < 0.5; i++) diff = Math.max(diff, Math.abs(c.heights[i] - (c.painted[i] || 0)));
        if (diff < 0.5 && !force) return;
        c.painted = c.heights.slice();
        c.item.heights = c.painted;
    }
    function noise(i, k) { const v = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return v - Math.floor(v); }

    // build-up: every 4 s, full in about buildMinutes at speed 1
    property int tick: 0
    property bool growing: true
    Timer {
        interval: 4000; repeat: true
        running: ov.live && ov.growing && ov.entries.length > 0
        onTriggered: ov.grow(1)
    }
    function grow(f) {
        ov.tick++;
        const speed = Math.max(0.25, Math.min(4, Number(Theme.cfg.seasonBuildup) || 1));
        const rate = ov.capMax / (ov.buildMinutes * 60 / 4) * speed * f;
        let any = false;
        for (const e of ov.entries) {
            const c = ov.caps[e.addr];
            if (!c || !e.ready) continue;
            const hs = c.heights, x0 = e.x - SeasonWindows.border;
            for (let i = 0; i < hs.length; i++) {
                const x = x0 + (i + 0.5) * ov.colW;
                if (!e.spans.some(s => x >= s[0] && x < s[1])) { hs[i] = 0; continue; }
                if (hs[i] >= ov.capMax) continue;
                hs[i] = Math.min(ov.capMax, hs[i] + rate * (0.6 + 0.8 * ov.noise(i, ov.tick)));
                any = true;
            }
            for (let i = 1; i < hs.length - 1; i++) {      // no column more than 1.5 px over its neighbours
                const m = Math.min(hs[i - 1], hs[i + 1]) + 1.5;
                if (hs[i] > m && hs[i - 1] > 0 && hs[i + 1] > 0) hs[i] = m;
            }
            ov.paint(c, false);
        }
        ov.growing = any;
        ov.report();
    }
    function fill() {
        for (const e of ov.entries) {
            const c = ov.caps[e.addr];
            if (!c) continue;
            for (let i = 0; i < c.heights.length; i++) c.heights[i] = ov.capMax * (0.82 + 0.18 * ov.noise(i, 7));
            ov.mask(c, true);
        }
        ov.report();
    }

    // ── Falling snow ──
    Item { id: burstLayer; anchors.fill: parent }
    readonly property Component burstComp: Qt.createComponent(Qt.resolvedUrl("SnowBurst.qml"))
    property var bursts: []
    property int flakesInAir: 0
    property real seedN: 1

    // rect: the window as last seen (screen coordinates); share: how much of its snow falls (a shake
    // leaves less than a close), kick: px/s sideways
    function fall(addr, rect, share, kick) {
        const c = ov.caps[addr];
        if (!c) return;
        const b = SeasonWindows.border, x0 = rect.x - b, top = rect.y - b;
        const hs = c.heights;
        let sum = 0, n = 0;
        const spans = [];
        let cur = null;
        for (let i = 0; i < hs.length; i++) {
            const on = hs[i] > 0.4;
            const x = x0 + i * ov.colW;
            if (on) { sum += hs[i]; n++; if (!cur) { cur = [x, x + ov.colW]; spans.push(cur); } else cur[1] = x + ov.colW; }
            else cur = null;
        }
        // reset the cap: it starts again from nothing
        for (let i = 0; i < hs.length; i++) hs[i] = 0;
        ov.paint(c, true);
        if (!n) return;
        const amount = Math.min(1, sum / n / ov.capMax) * share * Season.flakeScale;
        // the bank gets what lands, when it lands
        const ground = ov.height - 2;
        const tl = 0.15 + Math.sqrt(2 * Math.max(1, ground - top) / ov.gravity);
        const now = Date.now();
        for (let i = 0; i < hs.length; i += 2) {
            const x = x0 + (i + 1) * ov.colW + kick * tl;
            if (!spans.some(s => x - kick * tl >= s[0] && x - kick * tl < s[1])) continue;
            ov.queue.push({ at: now + tl * 1000 + ov.noise(i, ov.seedN) * 250, x: x, amt: (sum / n) * share * 2 * 0.9 });
        }
        ov.queue.sort((p, q) => p.at - q.at);
        depositTimer.start();
        if (!Season.animated || !ov.live) { ov.flush(); return; }
        // spans: merge into at most 4
        let sp = spans.slice();
        while (sp.length > 4) {
            let best = 0, gap = 1e9;
            for (let k = 0; k < sp.length - 1; k++) { const g = sp[k + 1][0] - sp[k][1]; if (g < gap) { gap = g; best = k; } }
            sp.splice(best, 2, [sp[best][0], sp[best + 1][1]]);
        }
        const fl = Math.round(n * amount * 3 * 0.8);
        ov.seedN = (ov.seedN * 1.618 + 0.37) % 97;
        if (ov.bursts.length === 0) Season.hold();
        const item = ov.burstComp.createObject(burstLayer, { edgeY: top, ground: ground, colW: ov.colW, amount: amount, drift: kick,
                                                          seed: ov.seedN, gravity: ov.gravity, spanList: sp, snow: ov.snow });
        ov.bursts = ov.bursts.concat([{ item: item, t0: Season.t, flakes: fl }]);
        ov.flakesInAir += fl;
        if (fl > 200) Season.sound();
        ov.report();
    }
    Connections {
        target: Season
        enabled: ov.bursts.length > 0
        function onTChanged() {
            const keep = [];
            for (const b of ov.bursts) {
                b.item.age = Math.max(0, Season.t - b.t0);
                if (b.item.done) { b.item.destroy(); ov.flakesInAir -= b.flakes; }
                else keep.push(b);
            }
            if (keep.length !== ov.bursts.length) {
                ov.bursts = keep;
                if (!keep.length) { Season.release(); ov.flakesInAir = 0; ov.report(); }
            }
        }
    }
    function dropBursts() {
        for (const b of ov.bursts) b.item.destroy();
        if (ov.bursts.length) Season.release();
        ov.bursts = [];
        ov.flakesInAir = 0;
        ov.flush();
    }
    onLiveChanged: if (!live) dropBursts()
    Component.onDestruction: { for (const b of ov.bursts) b.item.destroy(); if (ov.bursts.length) Season.release(); }

    // ── Snowbank ──
    property var queue: []
    Timer {
        id: depositTimer; interval: 100; repeat: true
        onTriggered: {
            const now = Date.now();
            let k = 0;
            while (k < ov.queue.length && ov.queue[k].at <= now) { if (ov.bank) ov.bank.deposit(ov.queue[k].x, ov.queue[k].amt); k++; }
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
    Binding { target: bankLoader.item; property: "width"; value: ov.width; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "colW"; value: ov.colW; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "bankMax"; value: Season.param("bankMax", 36); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "meltSeconds"; value: Season.param("meltSeconds", 180); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "snow"; value: ov.snow; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "shade"; value: ov.shade; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "live"; value: ov.live; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "limits"; value: ov.bankLimits; when: bankLoader.status === Loader.Ready }
    // low where a window reaches into the bottom gap, so the bank stays in the gap
    readonly property var bankLimits: {
        const max = Season.param("bankMax", 36);
        const n = Math.max(1, Math.ceil(ov.width / ov.colW)), lim = new Array(n).fill(max);
        const gap = Season.param("bankGap", 12), H = ov.height;
        for (const e of ov.entries) {
            if (e.y + e.h + SeasonWindows.border < H - gap - 2) continue;
            const room = Math.max(0, H - (e.y + e.h + SeasonWindows.border) - 2);
            const a = Math.max(0, Math.floor((e.x - SeasonWindows.border) / ov.colW)), z = Math.min(n, Math.ceil((e.x + e.w + SeasonWindows.border) / ov.colW));
            for (let i = a; i < z; i++) lim[i] = Math.min(lim[i], Math.max(gap * 0.5, Math.min(gap, room)));
        }
        return lim;
    }
    Connections { target: Roles; function onDockedChanged() { if (ov.bank) ov.bank.clear(); } }

    // ── Window events ──
    Connections {
        target: SeasonWindows
        function onChanged() { ov.growing = true; }
        function onClosed(screen, addr, rect) { if (screen === ov.screenName) { ov.fall(addr, rect, 1, 0); ov.forget(addr); } }
        function onMoved(screen, addr, from, to) {
            if (screen !== ov.screenName) return;
            const kick = to ? Math.max(-30, Math.min(30, (to.x - from.x) * 0.1)) : 0;
            ov.fall(addr, from, 0.65, kick);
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

    function report() {
        if (!ov.screenName) return;
        Season.report(ov.screenName, { caps: ov.entries.filter(e => ov.caps[e.addr] && ov.caps[e.addr].heights.some(v => v > 0.4)).length,
                                       windows: ov.entries.length, falling: ov.flakesInAir, bank: ov.bank ? Math.round(ov.bank.peak * 10) / 10 : 0,
                                       queued: ov.queue.length, hidden: ov.switchHide });
    }
}
