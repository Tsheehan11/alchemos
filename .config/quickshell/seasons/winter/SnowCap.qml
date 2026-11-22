// WINTER: the snow on one edge (a window's top, a widget's, a panel's), a static picture. It repaints
// only when its heights change, so a full pile costs nothing. The canvas reaches `ov` px past each end
// for the lip that hangs over the corners; its bottom `ov` px hang below the surface line.
import QtQuick
import "../.."
import "snow.js" as Snow

Canvas {
    id: cap
    property var heights: []         // px per column
    property real colW: 4
    property real capMax: 14
    property real ov: 5              // overhang room each side (and below the surface)
    property bool shown: false
    property color snow: "#f4f8ff"
    property color shade: "#b9c9e2"
    readonly property real base: height - ov    // the surface's line in the canvas

    height: Math.ceil(capMax + 4 + ov)
    renderStrategy: Canvas.Cooperative
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: cap.shown ? 300 : 0 } }
    onHeightsChanged: requestPaint()
    onWidthChanged: requestPaint()
    onSnowChanged: requestPaint()
    onPaint: Snow.paint(getContext("2d"), heights, colW, width, base, ov, snow, shade)

    // the mouse brush's dent between commits (dent.frag): only while the cursor sweeps through this pile
    property bool denting: false
    property real dentX0: 0
    property real dentX1: 0
    property real dentR: 0
    property real dentDepth: 0.75
    layer.enabled: denting
    layer.effect: ShaderEffect {
        readonly property size size: Qt.size(cap.width, cap.height)
        readonly property vector4d seg: Qt.vector4d(cap.dentX0, 0, cap.dentX1, 0)
        readonly property real radius: cap.dentR
        readonly property real base: cap.base
        readonly property real depth: cap.dentDepth
        fragmentShader: "shaders/dent.frag.qsb"
    }
}
