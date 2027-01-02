// One colour of the theme editor's draft: swatch, name, hex, DERIVED or RESET; a click opens its picker.
// path: a ThemeEdit path ("primary", "tokens.dim", "targets.kitty.cursor"). fixed: the base three, never derived.
import QtQuick

Column {
    id: row
    property string path: ""
    property string label: ""
    property bool fixed: false
    property bool open: false
    signal toggle()
    spacing: 8

    readonly property string shown: ThemeEdit.effective(row.path)
    readonly property bool own: ThemeEdit.isSet(row.path)

    Rectangle {
        width: row.width; height: 38
        color: row.open ? Theme.p(0.1) : (ma.containsMouse ? Theme.p(0.06) : "transparent")
        radius: Style.round; border.color: row.open ? Theme.p(0.45) : Theme.p(0.12)
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.toggle() }
        Rectangle {
            id: chip
            x: 10; anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 22; radius: Style.engraved ? 11 : 2
            color: row.shown
            border.color: Qt.rgba(1, 1, 1, 0.25)
        }
        Text {
            anchors.left: chip.right; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
            text: row.label
            color: row.own || row.fixed ? Theme.text : Theme.textSoft
            font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
            spacing: 12
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: row.shown.toUpperCase()
                color: row.own || row.fixed ? Theme.text : Theme.dim
                font.family: Style.fonts.mono; font.pixelSize: 12
            }
            Text {
                visible: !row.fixed && !row.own
                anchors.verticalCenter: parent.verticalCenter
                text: Skin.editor.derived
                color: Theme.faint
                font.family: Style.fonts.label; font.pixelSize: 9; font.letterSpacing: 2 * Style.tracking
            }
            SmallButton {
                visible: !row.fixed && row.own
                height: 24
                text: Skin.editor.reset
                onClicked: ThemeEdit.reset(row.path)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: row.open ? "▾" : "▸"
                color: Theme.dim
                font.family: Style.fonts.glyph; font.pixelSize: 12
            }
        }
    }
    Loader {                         // only the open row builds a picker
        active: row.open
        visible: active
        x: 10
        sourceComponent: ColorPicker {
            value: row.shown
            onPicked: hex => ThemeEdit.set(row.path, hex)
        }
    }
}
