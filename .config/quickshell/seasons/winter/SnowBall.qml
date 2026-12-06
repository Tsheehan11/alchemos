// WINTER: one snowball's picture, painted once at 96 px and then only scaled and turned (GPU transforms),
// so a ball that grows, rolls or melts never repaints, and one at rest costs nothing. Centre at (cx, cy).
import QtQuick
import "../.."

Item {
    id: ball
    property real cx: 0
    property real cy: 0
    property real r: 8
    property real angle: 0               // degrees, from rolling
    property real squash: 0              // melting: flattened to r × (1 - squash) tall (a GPU transform, no repaint)
    property color snow: "#f4f8ff"
    property color shade: "#b9c9e2"
    x: cx - 48
    y: cy - 48
    width: 96; height: 96
    transform: Scale { origin.x: 48; origin.y: 48; xScale: 1 + ball.squash * 0.45; yScale: 1 - ball.squash }

    Canvas {
        id: pic
        anchors.fill: parent
        scale: ball.r / 46
        rotation: ball.angle
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const g = getContext("2d");
            g.reset();
            const c = 48, R = 46, s = ball.snow, d = ball.shade;
            const grad = g.createRadialGradient(c - 14, c - 16, 4, c, c, R);
            grad.addColorStop(0, Qt.rgba(1, 1, 1, 1));
            grad.addColorStop(0.55, Qt.rgba(s.r, s.g, s.b, 1));
            grad.addColorStop(1, Qt.rgba(d.r * 0.92, d.g * 0.92, d.b * 0.95, 1));
            g.fillStyle = grad;
            g.beginPath(); g.arc(c, c, R, 0, Math.PI * 2); g.fill();
            // a few packed-snow marks, so the roll shows
            g.fillStyle = Qt.rgba(d.r * 0.75, d.g * 0.78, d.b * 0.85, 0.55);
            for (const [mx, my, mr] of [[30, 58, 3.2], [62, 34, 2.4], [58, 66, 2.8], [40, 30, 1.8], [70, 52, 1.6]]) {
                g.beginPath(); g.arc(mx, my, mr, 0, Math.PI * 2); g.fill();
            }
            g.strokeStyle = Qt.rgba(1, 1, 1, 0.5);
            g.lineWidth = 1.5;
            g.beginPath(); g.arc(c, c, R - 1, Math.PI * 1.05, Math.PI * 1.55); g.stroke();
        }
        Component.onCompleted: requestPaint()
    }
    onSnowChanged: pic.requestPaint()
}
