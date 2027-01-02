// Switching to GOUACHE: dabs of every paint land one after another round the middle, then a ring of brush strokes closes over them.
//   p 0..1 over the animation, tint the new colour, r0 the base radius (see docs/SKINS.md, transition)
import QtQuick
import "../.."
import "paint.js" as Paint
import "Land.js" as Land

Item {
    id: tr
    property real p: 0
    property color tint: Theme.primary
    property real r0: Math.min(width, height) / 2.6
    function seg(a, b) { return Math.max(0, Math.min(1, (p - a) / (b - a))); }
    function pop(x) { return x <= 0 ? 0 : 1 + 1.7 * Math.pow(x - 1, 3) + 0.7 * Math.pow(x - 1, 2); }      // overshoots a little

    Repeater {
        model: 10
        delegate: Canvas {
            required property int index
            readonly property real a: index * 2.399
            readonly property real d: tr.r0 * (0.5 + 0.55 * ((index * 0.37) % 1))
            width: Math.ceil(tr.r0 * (0.42 + 0.2 * (index % 3))); height: width
            x: tr.width / 2 + Math.cos(a) * d - width / 2
            y: tr.height / 2 + Math.sin(a) * d - height / 2
            scale: tr.pop(tr.seg(index * 0.035, 0.2 + index * 0.035))
            opacity: 0.85
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                Paint.dab(ctx, width / 2, height / 2, width * 0.44, width * 0.42, index + 1, String(Style.paint(index)), 14, a, 0.07);
            }
        }
    }
    Canvas {
        anchors.centerIn: parent
        width: Math.ceil(tr.r0 * 1.5); height: width
        scale: tr.pop(tr.seg(0.3, 0.6))
        rotation: 50 * (1 - tr.seg(0.3, 0.9))
        onWidthChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            Paint.ring(ctx, width / 2, height / 2, width * 0.27, width * 0.46, Land.washes(Theme), 4);
        }
    }
}
