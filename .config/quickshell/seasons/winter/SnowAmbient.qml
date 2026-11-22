// WINTER: light snow falling on the desktop, behind the windows (hosted by GridBackground.qml).
// Three pre-drawn flake tiles (assets/flakes-*.png, made by tools/seasons/make_winter_assets.py) slide
// down at different speeds: a few property writes per tick, three textured quads on the GPU, no
// simulation. Density (Settings) = how many layers. It follows the backdrop's frozen-when-hidden clock
// and fades out while frozen (windows over it, locked, combat, battery saver) instead of leaving dots.
import QtQuick
import "../.."

Item {
    id: amb
    property var modelData
    property real t: 0
    property bool live: false
    property int density: 1
    clip: true

    // the clock, at most Season.fpsCap a second (lower undocked)
    property real tt: 0
    onTChanged: if (t - tt >= 1 / Season.fpsCap - 0.004 || t < tt) tt = t

    opacity: live ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 600 } }

    Repeater {
        model: [
            { src: "assets/flakes-far.png", v: 22, sway: 10, wind: 3, a: 0.55, s: 1.0 },
            { src: "assets/flakes-mid.png", v: 38, sway: 16, wind: 5, a: 0.7, s: 1.0 },
            { src: "assets/flakes-near.png", v: 62, sway: 24, wind: 8, a: 0.8, s: 1.0 }
        ]
        delegate: Image {
            required property var modelData
            required property int index
            visible: index < amb.density
            source: modelData.src
            fillMode: Image.Tile
            smooth: false
            opacity: modelData.a
            width: amb.width + 1024; height: amb.height + 1024
            x: -512 + ((Math.sin(amb.tt * 0.25 + index * 2.1) * modelData.sway + amb.tt * modelData.wind) % 512)
            y: -512 + ((amb.tt * modelData.v) % 512)
        }
    }
}
