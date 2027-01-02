// GOUACHE's desktop background: a wide sky over misty ridges in the preset's own colour. They are one picture
// drawn once; only the clouds move, off the shared clock (see docs/SKINS.md, backdrop).
import QtQuick
import "../.."
import "paint.js" as Paint
import "Land.js" as Land

Item {
    id: bg
    property var modelData
    property real t: 0
    property bool live: false
    property real res: 1
    property real activity: 0

    Rectangle { anchors.fill: parent; color: Theme.bg }
    Item {
        anchors.fill: parent
        visible: Theme.cfg.showGrid        // the background switch in Settings: off = plain paper

        Canvas {
            id: land
            width: bg.width * bg.res; height: bg.height * bg.res
            transformOrigin: Item.TopLeft; scale: 1 / bg.res
            property color tint: Theme.primary
            property color ground: Theme.bg
            onTintChanged: requestPaint()
            onGroundChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                if (width > 0 && height > 0) Paint.landscape(ctx, width, height, Land.colors(Theme, Style));
            }
        }
        Repeater {         // long brushed clouds drifting across
            model: [[0.08, 0.16, 1.0, 4], [0.42, 0.3, 0.7, 2.6], [0.68, 0.11, 0.85, 3.4], [0.92, 0.38, 0.6, 2]]
            delegate: Canvas {
                required property var modelData
                required property int index
                readonly property real s: bg.height * 0.15 * modelData[2]
                readonly property real span: bg.width + width
                property string tint: Land.dry(Theme)
                onTintChanged: requestPaint()
                opacity: Theme.night ? 0.16 : 1
                width: Math.ceil(s * 5.2); height: Math.ceil(s)
                x: ((modelData[0] * bg.width + width + bg.t * modelData[3]) % span) - width
                y: modelData[1] * bg.height
                onWidthChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d"), r = Paint.rnd(40 + index * 7);
                    ctx.reset();
                    ctx.lineCap = "round"; ctx.strokeStyle = tint;
                    for (let i = 0; i < 22; i++) {
                        const v = r(), len = width * (0.2 + 0.5 * r()) * (1 - 0.5 * Math.abs(v - 0.55)), x = (width - len) * (0.15 + 0.7 * r()), y = height * (0.15 + 0.7 * v);
                        ctx.globalAlpha = 0.12 + 0.22 * r();
                        ctx.lineWidth = height * (0.04 + 0.13 * r());
                        ctx.beginPath(); ctx.moveTo(x, y); ctx.quadraticCurveTo(x + len / 2, y - height * 0.06, x + len, y); ctx.stroke();
                    }
                }
            }
        }
    }
}
