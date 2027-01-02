// "Keep this theme?" banner on every screen while a theme editor PREVIEW counts down and Settings is closed
// (inside Settings the editor's own action bar shows it). Same flow as DisplayConfirm: 15 s, then REVERT.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: win
    required property var modelData
    screen: modelData

    visible: ThemeEdit.pending && !LauncherState.settingsOpen

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "alchemos-theme-confirm"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true }
    margins { top: 70 }
    implicitWidth: 620
    implicitHeight: 96
    color: "transparent"
    Binding { target: win.contentItem; property: "opacity"; value: Shot.hiding ? 0 : 1 }   // out of screenshots (Shot.qml)

    Rectangle {
        Engraving { visible: Style.engraved; fillAlpha: 0.96; corners: []; emberColor: Theme.secondary }
        anchors.fill: parent
        color: Style.engraved ? "transparent" : Theme.d(0.94)
        radius: Style.round; border.color: Style.engraved ? "transparent" : Theme.secondary
        border.width: 1
        focus: true
        Keys.onReturnPressed: ThemeEdit.keep()
        Keys.onEscapePressed: ThemeEdit.revert()

        Rectangle {
            anchors.left: parent.left; anchors.bottom: parent.bottom
            height: 3
            width: parent.width * ThemeEdit.countdown / ThemeEdit.confirmSeconds
            color: Theme.secondary
            Behavior on width { NumberAnimation { duration: 950 } }
        }
        Column {
            anchors.left: parent.left; anchors.leftMargin: 22
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text { text: Skin.editor.confirm; color: Theme.text; font.family: Style.fonts.label; font.pixelSize: 15; font.letterSpacing: 2 * Style.tracking }
            Text { text: Skin.editor.revertIn.replace("{s}", ThemeEdit.countdown); color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 11 }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            SmallButton { text: Skin.editor.keep; active: true; onClicked: ThemeEdit.keep() }
            SmallButton { text: Skin.editor.revert; onClicked: ThemeEdit.revert() }
        }
    }
}
