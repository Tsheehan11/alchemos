// WINTER: the snow on one window's top edge, a static picture. It repaints only when its heights
// change (at most every few seconds while snow builds up), so a full cap costs nothing.
import QtQuick
import "../.."

Canvas {
    id: cap
    property var heights: []         // px per column
    property real colW: 4
    property real capMax: 6
    property real round: 4           // the window's corner radius + border: the cap thins out over it
    property bool shown: false
    property color snow: "#f4f8ff"
    property color shade: "#b9c9e2"

    height: capMax + 3
    renderStrategy: Canvas.Cooperative
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: cap.shown ? 250 : 0 } }
    onHeightsChanged: requestPaint()
    onWidthChanged: requestPaint()
    onSnowChanged: requestPaint()

    onPaint: {
        const g = getContext("2d");
        g.reset();
        const n = heights.length, H = height, W = width;
        if (!n || W <= 0) return;
        const taper = x => {
            const r = Math.max(1, cap.round + 1);
            const d = Math.min(x, W - x);
            return d >= r ? 1 : Math.sqrt(Math.max(0, d / r));
        };
        const grad = g.createLinearGradient(0, H - capMax - 1, 0, H);
        grad.addColorStop(0, Qt.rgba(snow.r, snow.g, snow.b, 0.97));
        grad.addColorStop(0.7, Qt.rgba(snow.r, snow.g, snow.b, 0.92));
        grad.addColorStop(1, Qt.rgba(shade.r, shade.g, shade.b, 0.9));
        g.fillStyle = grad;
        g.beginPath();
        g.moveTo(0, H);
        let any = false;
        for (let i = 0; i < n; i++) {
            const x = Math.min(W, (i + 0.5) * colW);
            const h = (heights[i] || 0) * taper(x);
            if (h > 0.2) any = true;
            g.lineTo(x, H - h);
        }
        g.lineTo(W, H);
        g.closePath();
        if (!any) return;
        g.fill();
        // a lit crest
        g.strokeStyle = Qt.rgba(1, 1, 1, 0.55);
        g.lineWidth = 0.8;
        g.beginPath();
        for (let i = 0; i < n; i++) {
            const x = Math.min(W, (i + 0.5) * colW);
            const h = (heights[i] || 0) * taper(x);
            if (i === 0) g.moveTo(x, H - h + 0.4); else g.lineTo(x, H - h + 0.4);
        }
        g.stroke();
    }
}
