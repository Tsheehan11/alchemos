// GOUACHE's lock scene: the painted ridges on two doors, sky above and hills below, with a ring of brush strokes
// across the seam. It tightens to lock and the two halves slide apart to open. Inputs as in VaultScene.qml;
// every default is the shut, sealed picture, which is also the lock screen's background.
import QtQuick
import "../.."
import "paint.js" as Paint
import "Land.js" as Land

Item {
    id: scene
    property real doorP: 1
    property real emblemOpacity: 1
    property bool isMain: true
    property string message: ""
    property string submessage: ""
    property real msgP: 0
    property real spin: 0
    property real inscribe: 1
    property real ignite: 0
    property real flare: 0
    property real dim: 0
    readonly property bool painted: upperDoor.painted && lowerDoor.painted
    readonly property real halfH: height / 2
    readonly property real bigR: Style.sealRadius(height)

    component Door: Item {
        id: door
        property bool upper: true
        property bool painted: false
        readonly property real seamY: upper ? height : 0
        clip: true
        Canvas {
            id: plate
            width: scene.width; height: scene.height
            y: door.upper ? 0 : door.height - height
            property color tint: Theme.primary
            property color ground: Theme.bg
            function again() { door.painted = false; requestPaint(); }
            onTintChanged: again()
            onGroundChanged: again()
            onWidthChanged: again()
            onHeightChanged: again()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                if (width > 0 && height > 0) Paint.landscape(ctx, width, height, Land.colors(Theme, Style));
            }
            onPainted: door.painted = true
        }
        Item {         // this door's half of the ring
            width: scene.bigR * 2 + 20; height: width / 2
            x: (door.width - width) / 2
            y: door.upper ? door.height - height : 0
            clip: true
            Wash { y: door.upper ? 0 : -parent.height }
        }
    }
    component Wash: Item {
        width: scene.bigR * 2 + 20; height: width
        opacity: Math.max(0, 1 - scene.dim)
        Canvas {
            anchors.fill: parent
            rotation: scene.spin * 0.5
            scale: 0.55 + 0.45 * scene.inscribe + 0.05 * Math.sin(Math.PI * scene.ignite)
            property var pots: Land.washes(Theme)
            onPotsChanged: requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                Paint.ring(ctx, width / 2, height / 2, 118, Math.min(scene.bigR, 205), pots, 4, Land.dry(Theme));
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 250; height: 250; radius: 125
            color: Theme.deep          // solid: hyprlock draws the clock on it
            border.width: 3; border.color: Theme.mix(Theme.primary, Theme.deep, 0.35)
        }
        Rectangle {                    // a fingerprint's flash
            anchors.centerIn: parent
            visible: scene.flare > 0
            width: 250 + 260 * (1 - scene.flare); height: width; radius: width / 2
            color: "transparent"; border.width: 6; border.color: "#fbe3a0"; opacity: scene.flare
        }
        Text {
            anchors.centerIn: parent
            visible: !scene.isMain
            text: Skin.glyphs.sun || ""
            color: Theme.primary
            font.family: Style.fonts.signs; font.pixelSize: 110
        }
        Column {
            anchors.centerIn: parent
            width: 210; spacing: 6
            visible: scene.isMain && scene.msgP > 0
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12
                text: scene.message
                opacity: Math.min(1, scene.msgP * 1.6)
                color: Theme.text
                font.family: Style.fonts.display; font.pixelSize: 30; font.bold: true
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                text: scene.submessage
                opacity: Math.max(0, (scene.msgP - 0.5) * 2)
                color: Theme.dim
                font.family: Style.fonts.body; font.pixelSize: 12
            }
        }
    }

    Door { id: upperDoor; upper: true;  width: scene.width; height: scene.halfH + 1; y: -scene.halfH + scene.doorP * scene.halfH - 1 }
    Door { id: lowerDoor; upper: false; width: scene.width; height: scene.halfH + 1; y: scene.height - scene.doorP * scene.halfH - 1 }
}
