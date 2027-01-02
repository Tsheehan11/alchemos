// GOUACHE's screenshot effect: the shot becomes a snapshot, a white paper frame that closes round the region,
// tilts a touch and fades. Contract: docs/SKINS.md, shotEffect.
import QtQuick
import "../.."

Item {
    id: eff
    property var box: null
    property real t: 0
    property var last: ({})
    property var frame: null
    property bool calm: false
    property bool main: true
    property int durationMs: 900
    property int calmMs: 350
    function seg(a, b) { return Math.max(0, Math.min(1, (t - a) / (b - a))); }
    readonly property var b: box || { x: 0, y: 0, w: 0, h: 0 }
    visible: box !== null
    readonly property real edge: Math.min(26, Math.min(b.w, b.h) * 0.06)

    Rectangle {          // the flash
        x: eff.b.x; y: eff.b.y; width: eff.b.w; height: eff.b.h
        color: "#fffdf8"; opacity: 0.7 * (1 - eff.seg(0, 0.3))
    }
    Item {
        x: eff.b.x; y: eff.b.y; width: eff.b.w; height: eff.b.h
        opacity: 1 - eff.seg(0.7, 1)
        rotation: eff.calm ? 0 : -0.8 * eff.seg(0.25, 0.5)
        scale: 1.03 - 0.03 * eff.seg(0, 0.3)
        Rectangle {
            anchors.fill: parent; radius: 10
            color: "transparent"; border.width: eff.edge; border.color: "#fffdf8"
        }
        Rectangle {
            anchors.fill: parent; radius: 10
            color: "transparent"; border.width: 2; border.color: Theme.mix(Theme.primary, Theme.deep, 0.35)
        }
        Rectangle {      // a strip of washi tape
            visible: eff.main
            width: 120; height: 30; rotation: -4; y: -12
            anchors.horizontalCenter: parent.horizontalCenter
            color: Style.paint(0); opacity: 0.85 * eff.seg(0.3, 0.4)
        }
    }
}
