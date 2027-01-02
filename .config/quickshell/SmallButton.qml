// Compact hologram button.
import QtQuick

Rectangle {
    id: b
    property string text: ""
    property bool active: false
    signal clicked()
    readonly property bool hovered: ma.containsMouse

    implicitWidth: label.implicitWidth + 28
    implicitHeight: 32
    width: implicitWidth; height: implicitHeight
    color: active ? Theme.s(0.2) : (ma.containsMouse ? Theme.p(0.16) : Theme.d(0.8))
    radius: Style.round; border.color: active ? Theme.secondary : (ma.containsMouse ? Theme.primary : Theme.p(0.35))

    Rectangle {          // engraved: the inner line of a double-line border
        visible: Style.engraved && !Style.painted
        anchors.fill: parent; anchors.margins: 2
        color: "transparent"
        radius: Style.round; border.color: b.active ? Theme.s(0.3) : Theme.p(0.14)
    }
    Text {
        id: label
        anchors.centerIn: parent
        text: b.text
        color: b.active ? Theme.text : Theme.textSoft
        font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
}
