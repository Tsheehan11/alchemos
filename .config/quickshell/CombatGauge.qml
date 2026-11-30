// CombatTelemetry's load gauge on engraved skins (Style.engraved): a still astrolabe Ring (no animation in combat
// mode) with the number at its centre. Takes no room on other skins, so their layout is unchanged.
import QtQuick

Item {
    id: g
    property real value: 0
    property string label: ""
    visible: Style.engraved
    width: 150; height: Style.engraved ? 72 : 0
    Ring {
        id: ring
        x: 4; anchors.verticalCenter: parent.verticalCenter
        radius: 30; thickness: 4; gauge: true; animated: false
        value: Math.max(0.001, Math.min(1, g.value))
        color: g.value > 0.9 ? Theme.secondary : Theme.primary
    }
    NumText {
        anchors.centerIn: ring
        text: g.label
        color: Theme.text; font.family: Style.fonts.numeric; font.pixelSize: 17; align: Text.AlignHCenter
    }
}
