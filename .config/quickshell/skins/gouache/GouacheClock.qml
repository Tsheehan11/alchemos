// GOUACHE's clock: a loose ring of brush strokes round a paper disc that tells the time. The
// four crayon arcs round it are CPU, RAM, GPU and battery.
//   k resizes everything; t the effects clock; animated false in combat mode (see docs/SKINS.md, clock)
import QtQuick
import Quickshell
import "../.."
import "paint.js" as Paint
import "Land.js" as Land

Item {
    id: r
    property real k: Theme.cfg.reactorScale
    property real t: 0
    property bool animated: true
    width: 480 * k
    height: 560 * k

    SystemClock { id: clock; precision: SystemClock.Seconds }
    readonly property var stats: [
        { n: "CPU", v: SysStats.cpu, c: "#e88fa8" }, { n: "RAM", v: SysStats.ram, c: "#7fb6e0" },
        { n: "GPU", v: SysStats.gpuAvailable ? SysStats.gpu : 0, c: "#b296dd" }, { n: "BAT", v: SysStats.battery, c: "#7cc498" }
    ]

    Item {
        id: core
        width: 480 * r.k; height: 480 * r.k
        Canvas {
            anchors.fill: parent
            property var pots: Land.washes(Theme)
            onPotsChanged: requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                Paint.ring(ctx, width / 2, height / 2, width * 0.33, width * 0.475, pots, 4, Land.dry(Theme));
            }
        }
        Rectangle {        // the face, with its shadow
            x: (parent.width - width) / 2 + 3 * r.k; y: (parent.height - height) / 2 + 6 * r.k
            width: 330 * r.k; height: width; radius: width / 2
            color: Theme.mix(Theme.primary, Theme.bg, 0.5); opacity: 0.25
        }
        Rectangle {
            anchors.centerIn: parent
            width: 330 * r.k; height: width; radius: width / 2
            color: Theme.deep
            border.width: 2.5 * r.k; border.color: Theme.mix(Theme.primary, Theme.deep, 0.35)
        }
        Repeater {         // a quarter each, clockwise from the top
            model: r.stats
            delegate: Item {
                required property var modelData
                required property int index
                anchors.fill: parent
                Ring { anchors.centerIn: parent; radius: 142 * r.k; thickness: 13 * r.k; animated: false; value: 0.19; startAngle: -79 + index * 90
                       color: Theme.mix(modelData.c, Theme.deep, 0.74); trackColor: "transparent" }
                Ring { anchors.centerIn: parent; radius: 142 * r.k; thickness: 13 * r.k; animated: r.animated; value: 0.19 * modelData.v; startAngle: -79 + index * 90
                       color: modelData.c; trackColor: "transparent" }
            }
        }
        Item {             // seconds: a dot of paint going round the face
            anchors.fill: parent
            rotation: clock.date.getSeconds() * 6
            Behavior on rotation { enabled: r.animated; RotationAnimation { duration: 300; direction: RotationAnimation.Clockwise } }
            Rectangle {
                width: 11 * r.k; height: width; radius: width / 2
                x: (parent.width - width) / 2; y: parent.height / 2 - 165 * r.k - height / 2
                color: Theme.primary
            }
        }
        NumText {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 176 * r.k
            text: Qt.formatDateTime(clock.date, Theme.cfg.clock24 ? "hh:mm" : "h:mm")
            color: Theme.text
            font.family: Style.fonts.numeric; font.pixelSize: 74 * r.k; font.bold: true
            align: Text.AlignHCenter
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 264 * r.k
            text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
            color: Theme.dim
            font.family: Style.fonts.body; font.pixelSize: 16 * r.k
        }
    }

    Row {
        anchors.top: core.bottom; anchors.topMargin: 16 * r.k
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 8 * r.k
        Repeater {
            model: r.stats
            delegate: Rectangle {
                required property var modelData
                width: lab.implicitWidth + 22 * r.k; height: 28 * r.k; radius: height / 2
                color: Theme.d(0.92)
                border.width: 1.6 * r.k; border.color: modelData.c
                Text {
                    id: lab
                    anchors.centerIn: parent
                    text: modelData.n + " " + Math.round(modelData.v * 100) + "%" + (modelData.n === "BAT" && SysStats.charging ? " ⚡" : "")
                    color: Theme.textSoft
                    font.family: Style.fonts.body; font.pixelSize: 14 * r.k
                }
            }
        }
    }
}
