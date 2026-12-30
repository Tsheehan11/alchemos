// The photo picker's previous / next arrow beside a large photo (SdPicker.qml).
import QtQuick

Rectangle {
    id: ar
    property alias text: arText.text
    signal clicked()
    anchors.verticalCenter: parent.verticalCenter
    width: 44; height: 120
    color: arMa.containsMouse ? Theme.d(0.7) : "transparent"
    Text { id: arText; anchors.centerIn: parent; color: arMa.containsMouse ? Theme.primary : Theme.dim; style: Text.Outline; styleColor: Theme.d(0.9); font.family: Style.fonts.glyph; font.pixelSize: 40 }
    MouseArea { id: arMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ar.clicked() }
}
