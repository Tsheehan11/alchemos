// WINTER: the snowbank along the bottom of one screen. A heightfield (one column per `colW` px) that
// falling snow lands on and that melts away within ~meltSeconds of the last snow. Static between
// changes: repainted at most 10 times a second while snow lands, then every 3 s while it melts.
// limits: px per column (low where a window reaches into the bottom gap, so it never covers content).
import QtQuick
import "../.."

Canvas {
    id: bank
    property real colW: 4
    property real bankMax: 36
    property var limits: []          // per column max height (filled by the overlay)
    property real meltSeconds: 180
    property color snow: "#f4f8ff"
    property color shade: "#b9c9e2"
    property bool live: true

    readonly property int cols: Math.max(1, Math.ceil(width / colW))
    property var levels: []
    property real peak: 0            // highest column, for status
    height: bankMax + 4
    renderStrategy: Canvas.Cooperative

    function ensure() {
        if (bank.levels.length !== bank.cols) {
            const a = new Array(bank.cols).fill(0);
            for (let i = 0; i < Math.min(a.length, bank.levels.length); i++) a[i] = bank.levels[i];
            bank.levels = a;
        }
    }
    function limitAt(i) { const l = bank.limits[i]; return typeof l === "number" ? l : bank.bankMax; }
    // amount px at screen x, spread over neighbouring columns
    function deposit(x, amount) {
        ensure();
        const c = Math.floor(x / colW);
        const w = [0.15, 0.2, 0.3, 0.2, 0.15];
        for (let k = -2; k <= 2; k++) {
            const i = c + k;
            if (i < 0 || i >= cols) continue;
            levels[i] = Math.min(limitAt(i), levels[i] + amount * w[k + 2]);
        }
        dirty = true;
        if (!throttle.running) throttle.start();
    }
    property bool dirty: false
    Timer { id: throttle; interval: 100; onTriggered: if (bank.dirty) { bank.relax(); bank.dirty = false; bank.requestPaint(); } }
    // heaps settle: no column stands more than 2 px over its neighbours' mean
    function relax() {
        for (let pass = 0; pass < 2; pass++)
            for (let i = 1; i < cols - 1; i++) {
                const m = (levels[i - 1] + levels[i + 1]) / 2;
                if (levels[i] > m + 2) { const e = (levels[i] - m - 2) / 3; levels[i] -= 2 * e; levels[i - 1] += e; levels[i + 1] += e; }
            }
        // and smooths out (1-2-1), so landing spots don't show as teeth
        const a = levels.slice();
        for (let i = 1; i < cols - 1; i++) levels[i] = 0.25 * a[i - 1] + 0.5 * a[i] + 0.25 * a[i + 1];
        let p = 0;
        for (let i = 0; i < cols; i++) { levels[i] = Math.min(levels[i], limitAt(i)); if (levels[i] > p) p = levels[i]; }
        bank.peak = p;
    }
    // over the limit after a window moved down into the gap: the extra melts at once
    onLimitsChanged: { if (bank.peak > 0) { relax(); requestPaint(); } }
    function clear() { bank.levels = []; bank.peak = 0; requestPaint(); }

    // melting: ~6 % a tick (at least 0.15 px), 3 s ticks → gone within about meltSeconds
    Timer {
        interval: 3000; repeat: true
        running: bank.live && bank.peak > 0
        onTriggered: {
            const k = 1 - Math.pow(0.03, 3 / Math.max(30, bank.meltSeconds));
            let p = 0;
            for (let i = 0; i < bank.levels.length; i++) {
                const v = bank.levels[i];
                if (v <= 0) continue;
                const n = Math.max(0, v - Math.max(0.15, v * k));
                bank.levels[i] = n;
                if (n > p) p = n;
            }
            bank.peak = p;
            bank.requestPaint();
        }
    }

    onPaint: {
        const g = getContext("2d");
        g.reset();
        const H = height, n = levels.length;
        if (!n || peak <= 0.2) return;
        const grad = g.createLinearGradient(0, H - bankMax, 0, H);
        grad.addColorStop(0, Qt.rgba(snow.r, snow.g, snow.b, 0.96));
        grad.addColorStop(0.6, Qt.rgba(snow.r, snow.g, snow.b, 0.9));
        grad.addColorStop(1, Qt.rgba(shade.r, shade.g, shade.b, 0.88));
        g.fillStyle = grad;
        g.beginPath();
        g.moveTo(0, H);
        for (let i = 0; i < n; i++) g.lineTo((i + 0.5) * colW, H - levels[i]);
        g.lineTo(width, H);
        g.closePath();
        g.fill();
        g.strokeStyle = Qt.rgba(1, 1, 1, 0.6);
        g.lineWidth = 1;
        g.beginPath();
        for (let i = 0; i < n; i++) { const y = H - levels[i] + 0.5; if (i === 0) g.moveTo(0, y); else g.lineTo((i + 0.5) * colW, y); }
        g.stroke();
    }
}
