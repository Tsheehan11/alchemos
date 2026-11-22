// WINTER: one window's snow falling (a close, or a shake when it moves). The flakes are drawn by
// shaders/snowfall.frag from closed-form paths; this item only follows the band they're in, so the
// GPU shades a strip a few hundred px tall, not the screen. Coordinates: the screen's.
import QtQuick
import "../.."

ShaderEffect {
    id: fx
    property real age: 0             // seconds since it began (the overlay sets it off Season.t)
    property real edgeY: 0
    property real ground: 1000
    property real colW: 4
    property real amount: 1
    property real drift: 0
    property real seed: 0
    property real gravity: 900
    property real lift: 0            // px/s upward at the start (snow knocked up out of the bank)
    property var spanList: []        // [[x0, x1], …] up to 4
    property color snow: "#f4f8ff"

    readonly property real rise: lift * lift / (2 * gravity)        // how high lifted flakes go
    readonly property real life: 0.3 + lift / gravity + Math.sqrt(2 * Math.max(1, ground - edgeY + rise) / gravity)
    readonly property bool done: age >= life
    readonly property real sx0: spanList.length ? spanList[0][0] : 0
    readonly property real sx1: spanList.length ? spanList[spanList.length - 1][1] : 0
    readonly property real reach: 18 + (Math.abs(drift) + 7) * age

    // the band the flakes are in right now
    readonly property real te0: Math.max(0, age - 0.25)
    x: Math.floor(sx0 - reach)
    y: Math.floor(lift > 0 ? edgeY - 10 - rise : edgeY - 10 + 0.5 * gravity * te0 * te0)
    width: Math.ceil(sx1 - sx0 + 2 * reach)
    height: Math.max(1, Math.ceil(Math.min(ground + 2, edgeY + 4 + 40 * age + 0.5 * gravity * age * age) - y))

    // uniforms
    readonly property size size: Qt.size(width, height)
    readonly property point origin: Qt.point(x, y)
    readonly property real t: age
    readonly property var sp: {
        const s = spanList.slice(0, 4);
        while (s.length < 4) s.push([0, 0]);
        return s;
    }
    readonly property vector4d spanA: Qt.vector4d(sp[0][0], sp[0][1], sp[1][0], sp[1][1])
    readonly property vector4d spanB: Qt.vector4d(sp[2][0], sp[2][1], sp[3][0], sp[3][1])
    readonly property color color: Qt.rgba(snow.r, snow.g, snow.b, 0.95)

    blending: true
    fragmentShader: "shaders/snowfall.frag.qsb"
}
