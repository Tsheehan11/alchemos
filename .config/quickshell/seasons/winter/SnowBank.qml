// WINTER: the snowbank along the bottom of one screen. A heightfield (one column per `colW` px) built
// by the desktop's snowfall landing (`feed`: px a minute at the top of a dune, 0 = none) and by every
// close / shake-off; uneven (dunes that drift slowly, each column with its own ceiling up to bankMax).
// It holds while the season is on and melts within ~meltSeconds once it's turned off (`melting`).
// No timer of its own: the overlay calls feedTick / meltTick on Season.tick. Static between changes:
// repainted at most 10 times a second while snow lands, else only when a column changed by half a
// pixel; once full it stops entirely.
import QtQuick
import "../.."
import "snow.js" as Snow

Canvas {
    id: bank
    property real colW: 4
    property real bankMax: 40
    property real meltSeconds: 180
    property real feed: 0            // px per minute, dune tops (the desktop snowfall landing)
    property bool melting: false
    property color snow: "#f4f8ff"
    property color shade: "#b9c9e2"
    property bool live: true

    readonly property int cols: Math.max(1, Math.ceil(width / colW))
    property var levels: []
    property var painted: []
    property real peak: 0
    property real total: 0
    property real seedK: Math.random()
    height: Math.ceil(bankMax + 6)
    renderStrategy: Canvas.Cooperative

    function ensure() {
        if (bank.levels.length !== bank.cols) {
            const a = new Array(bank.cols).fill(0);
            for (let i = 0; i < Math.min(a.length, bank.levels.length); i++) a[i] = bank.levels[i];
            bank.levels = a;
        }
    }
    // each column's ceiling: dunes, so a full bank is uneven too
    function ceilingAt(i) { const x = i * colW; return bankMax * (0.74 + 0.16 * Math.sin(x / 173 + seedK * 6.3) + 0.1 * Math.sin(x / 61 + seedK * 19)); }
    function levelAt(x) { const i = Math.floor(x / colW); return i >= 0 && i < levels.length ? levels[i] : 0; }

    // amount px at screen x, spread over the neighbouring columns
    function deposit(x, amount) {
        ensure();
        const c = Math.floor(x / colW);
        const w = [0.15, 0.2, 0.3, 0.2, 0.15];
        for (let k = -2; k <= 2; k++) {
            const i = c + k;
            if (i < 0 || i >= cols) continue;
            levels[i] = Math.min(ceilingAt(i), levels[i] + amount * w[k + 2]);
        }
        dirty = true;
        if (!throttle.running) throttle.start();
    }
    // the brush: a dent at screen x, radius r; returns what it knocked loose (px, summed) for the overlay to toss
    function brush(x, r, vx) {
        ensure();
        const d = Snow.dent(levels, colW, x, r, vx, 0.45);
        if (!d) return 0;
        dirty = true;
        if (!throttle.running) throttle.start();
        return d.sum;
    }
    // a rolling snowball takes up to `depth` px from the columns under [xa, xb]; returns the area taken (px²)
    function scoop(xa, xb, depth) {
        ensure();
        const a = Math.max(0, Math.floor(Math.min(xa, xb) / colW)), z = Math.min(cols - 1, Math.floor(Math.max(xa, xb) / colW));
        let area = 0;
        for (let i = a; i <= z; i++) {
            const t = Math.min(levels[i], depth);
            levels[i] -= t;
            area += t * colW;
        }
        if (area > 0) { dirty = true; if (!throttle.running) throttle.start(); }
        return area;
    }
    property bool dirty: false
    Timer { id: throttle; interval: 100; onTriggered: if (bank.dirty) { bank.relax(); bank.dirty = false; bank.paintIfMoved(true); } }
    // heaps settle (no column more than 2 px over its neighbours' mean) and smooth out (1-2-1)
    function relax() {
        for (let i = 1; i < cols - 1; i++) {
            const m = (levels[i - 1] + levels[i + 1]) / 2;
            if (levels[i] > m + 2) { const e = (levels[i] - m - 2) / 3; levels[i] -= 2 * e; levels[i - 1] += e; levels[i + 1] += e; }
        }
        const a = levels.slice();
        for (let i = 1; i < cols - 1; i++) levels[i] = 0.25 * a[i - 1] + 0.5 * a[i] + 0.25 * a[i + 1];
        measure();
    }
    function measure() {
        let p = 0, t = 0;
        for (let i = 0; i < levels.length; i++) { if (levels[i] > p) p = levels[i]; t += levels[i]; }
        bank.peak = p; bank.total = t;
    }
    function paintIfMoved(force) {
        let diff = force ? 1 : 0;
        if (!force) for (let i = 0; i < levels.length && diff < 0.5; i++) diff = Math.max(diff, Math.abs(levels[i] - (painted[i] || 0)));
        if (diff < 0.5) return;
        painted = levels.slice();
        requestPaint();
    }
    function clear() { bank.levels = []; bank.painted = []; bank.peak = 0; bank.total = 0; requestPaint(); }

    // Season.tick (every 5 s, only while something grows or melts), from the overlay: the snowfall lands
    // (dunes drifting slowly; flakes landing on a full column just vanish), or the bank melts once the
    // season is off. Returns whether it still needs ticks: false = full (or melted), nothing more to do.
    property int tick: 0
    function feedTick(dt) {
        ensure();
        if (bank.feed <= 0) return false;
        bank.tick++;
        const per = bank.feed / 60 * dt, ph = bank.tick * 0.005;
        let room = false;
        for (let i = 0; i < bank.levels.length; i++) {
            const c = bank.ceilingAt(i), v = bank.levels[i];
            if (v >= c - 0.3) continue;              // full here: the flakes vanish on contact
            const x = i * bank.colW;
            const dune = 0.55 + 0.3 * Math.sin(x / 211 + bank.seedK * 5 + ph) + 0.15 * Math.sin(x / 47 + ph * 3);
            bank.levels[i] = Math.min(c, v + per * Math.max(0.1, dune));
            if (bank.levels[i] < c - 0.3) room = true;
        }
        bank.measure();
        bank.paintIfMoved(!room);                    // the last step up to full always shows
        return room;
    }
    function meltTick(dt) {
        ensure();
        const k = 1 - Math.pow(0.03, dt / Math.max(30, bank.meltSeconds));
        const left = Snow.melt(bank.levels, k, 0.12 * dt / 4);
        bank.measure();
        bank.paintIfMoved(left <= 0.05);
        return left > 0.05;
    }

    // the mouse brush's dent between commits (dent.frag): only while the cursor sweeps through the bank
    property bool denting: false
    property real dentX0: 0
    property real dentX1: 0
    property real dentR: 0
    layer.enabled: denting
    layer.effect: ShaderEffect {
        readonly property size size: Qt.size(bank.width, bank.height)
        readonly property vector4d seg: Qt.vector4d(bank.dentX0, 0, bank.dentX1, 0)
        readonly property real radius: bank.dentR
        readonly property real base: bank.height
        readonly property real depth: 0.45
        fragmentShader: "shaders/dent.frag.qsb"
    }

    onPaint: {
        const g = getContext("2d");
        g.reset();
        const H = height, n = levels.length;
        if (!n || peak <= 0.3) return;
        const xs = i => (i + 0.5) * colW;
        const grad = g.createLinearGradient(0, H - peak - 1, 0, H);
        grad.addColorStop(0, Qt.rgba(snow.r, snow.g, snow.b, 0.97));
        grad.addColorStop(0.55, Qt.rgba(snow.r, snow.g, snow.b, 0.92));
        grad.addColorStop(1, Qt.rgba(shade.r, shade.g, shade.b, 0.9));
        g.fillStyle = grad;
        g.beginPath();
        g.moveTo(0, H);
        g.lineTo(0, H - levels[0]);
        for (let i = 0; i < n - 1; i++) g.quadraticCurveTo(xs(i), H - levels[i], (xs(i) + xs(i + 1)) / 2, H - (levels[i] + levels[i + 1]) / 2);
        g.lineTo(width, H - levels[n - 1]);
        g.lineTo(width, H);
        g.closePath();
        g.fill();
        g.strokeStyle = Qt.rgba(1, 1, 1, 0.65);
        g.lineWidth = 1.2;
        g.beginPath();
        g.moveTo(0, H - levels[0] + 0.6);
        for (let i = 0; i < n - 1; i++) g.quadraticCurveTo(xs(i), H - levels[i] + 0.6, (xs(i) + xs(i + 1)) / 2, H - (levels[i] + levels[i + 1]) / 2 + 0.6);
        g.stroke();
    }
}
