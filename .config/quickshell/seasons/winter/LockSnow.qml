// WINTER on the lock scene (through SkinScene.qml, so on the live doors and in the lock pictures):
// a drift along the bottom and a frosted rim, drawn once per size, plus snow in the air that falls only
// while the doors move. hyprlock shows the captured picture: the drift and the frozen flakes in it.
import QtQuick
import "../.."

Item {
    id: ls
    property real doorP: 1
    readonly property color snow: Season.color("snow", "#f4f8ff")
    readonly property color shade: Season.color("shade", "#b9c9e2")
    readonly property color ice: Season.color("frost", "#dbe9ff")

    // snow in the air: runs only while the doors close or open
    property real t: 3.2
    NumberAnimation on t { from: 0; to: 600; duration: 600000; loops: Animation.Infinite; running: LockState.doors === "closing" || LockState.doors === "opening" }

    // frosted rim
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 0
        Rectangle { width: parent.width; height: 26; gradient: Gradient { GradientStop { position: 0; color: Qt.rgba(ls.ice.r, ls.ice.g, ls.ice.b, 0.22) } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { width: 22; height: parent.height; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Qt.rgba(ls.ice.r, ls.ice.g, ls.ice.b, 0.18) } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { anchors.right: parent.right; width: 22; height: parent.height; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Qt.rgba(ls.ice.r, ls.ice.g, ls.ice.b, 0.18) } } }
    }

    // flakes
    Repeater {
        model: [
            { src: "assets/flakes-far.png", v: 30, a: 0.6 },
            { src: "assets/flakes-mid.png", v: 55, a: 0.75 },
            { src: "assets/flakes-near.png", v: 90, a: 0.85 }
        ]
        delegate: Image {
            required property var modelData
            required property int index
            source: modelData.src
            fillMode: Image.Tile
            smooth: false
            opacity: modelData.a
            width: ls.width + 512; height: ls.height + 512
            x: -256 + Math.sin(ls.t * 0.4 + index) * 12
            y: -512 + ((ls.t * modelData.v) % 512)
        }
    }

    // the drift: soft hills along the bottom
    Canvas {
        id: drift
        anchors.bottom: parent.bottom
        width: parent.width; height: Math.round(Math.min(90, parent.height * 0.07))
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections { target: ls; function onSnowChanged() { drift.requestPaint(); } }
        onPaint: {
            const g = getContext("2d");
            g.reset();
            const W = width, H = height;
            if (W < 2 || H < 2) return;
            const yAt = x => H * (0.42 + 0.16 * Math.sin(x / W * 9.1 + 0.6) + 0.1 * Math.sin(x / W * 23.7 + 2.1) + 0.05 * Math.sin(x / W * 61 + 1.3));
            const grad = g.createLinearGradient(0, 0, 0, H);
            grad.addColorStop(0, Qt.rgba(ls.snow.r, ls.snow.g, ls.snow.b, 0.95));
            grad.addColorStop(1, Qt.rgba(ls.shade.r, ls.shade.g, ls.shade.b, 0.92));
            g.fillStyle = grad;
            g.beginPath();
            g.moveTo(0, H);
            for (let x = 0; x <= W; x += 6) g.lineTo(x, yAt(x));
            g.lineTo(W, H);
            g.closePath();
            g.fill();
            g.strokeStyle = Qt.rgba(1, 1, 1, 0.55);
            g.lineWidth = 1.2;
            g.beginPath();
            for (let x = 0; x <= W; x += 6) { if (x === 0) g.moveTo(x, yAt(x) + 0.6); else g.lineTo(x, yAt(x) + 0.6); }
            g.stroke();
        }
    }
    readonly property bool painted: true
}
