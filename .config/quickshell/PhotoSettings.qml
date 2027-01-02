// Settings → SYSTEM → PHOTOS: the camera card's automatic backup (Sd.qml, alchemos-sd). Nothing in the library is
// ever deleted by it.
import QtQuick

Column {
    spacing: 10
    Text { text: "PHOTOS"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
    Toggle {
        width: parent.width; label: "Back up the camera's SD card"
        hint: "New photos and videos to ~/Pictures/Camera/<date taken> when a card goes in · the card is only read"
        checked: Sd.autoBackup; onToggled: Sd.setBackup(!Sd.autoBackup)
    }
    Row {
        spacing: 10
        SmallButton { text: "OPEN PHOTOS"; onClicked: Sd.openPicker() }
        SmallButton { text: "OPEN FOLDER"; onClicked: Sd.openFolder("") }
        Text { anchors.verticalCenter: parent.verticalCenter; text: Sd.backupText; color: Sd.backupBad ? "#ff5f5f" : Theme.dim; font.family: Style.fonts.body; font.pixelSize: 11; textFormat: Text.PlainText }
    }
}
