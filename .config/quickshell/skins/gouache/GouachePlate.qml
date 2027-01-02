// GOUACHE's panel (Engraving hosts it): warm paper, a soft painted shadow set off to one side, a coloured
// pencil line and one dab of paint in the corner.
import QtQuick
import "../.."

Item {
    id: p
    property real fillAlpha: 0.9
    property real ember: 0
    property color emberColor: Theme.primary
    readonly property real r: Math.min(18, height / 3)
    readonly property int pot: Math.round(width) % 6

    Rectangle {
        x: 3; y: 5; width: p.width; height: p.height; radius: p.r
        color: Theme.mix(p.emberColor, Theme.bg, 0.55)
        opacity: 0.38
    }
    Rectangle {
        anchors.fill: parent; radius: p.r
        color: Qt.rgba(Theme.deep.r, Theme.deep.g, Theme.deep.b, Math.max(0.93, p.fillAlpha))
    }
    // the dab, shaped to the paper's rounded corner
    Rectangle { width: 40; height: 25; x: p.width - 42; y: 2; topRightRadius: p.r - 2; bottomLeftRadius: 25; color: Style.paint(p.pot); opacity: 0.45 }
    Rectangle {
        anchors.fill: parent; radius: p.r
        color: "transparent"
        border.width: 2
        border.color: Theme.mix(p.emberColor, Theme.deep, Math.max(0, 0.42 - p.ember))
    }
}
