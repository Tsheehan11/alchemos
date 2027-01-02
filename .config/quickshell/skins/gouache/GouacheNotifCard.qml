// GOUACHE's notification: a slip of paper with a paint dab behind its icon. Contract: HoloNotifCard.qml.
import QtQuick
import Quickshell
import "../.."

Item {
    id: card
    property var n: ({})
    property var ctl: null
    property bool closing: false
    property bool calm: false
    property int exitMs: 180
    property bool animated: true
    readonly property color tone: n.urgency === "critical" ? (Theme.night ? "#ee8795" : "#d9485f") : n.urgency === "low" ? Theme.dim : Theme.primary
    readonly property color pot: n.urgency === "critical" ? Style.pot("#f9b4ae") : n.persona === "orrin" ? Style.pot("#f8e1a0") : n.persona === "selene" ? Style.pot("#d5c3f2")
                               : Style.paint(String(n.app || "").length)
    readonly property string iconSource: {
        const i = n.image || n.icon || "";
        if (!i) return "";
        if (i.startsWith("/")) return "file://" + i;
        if (i.indexOf("://") >= 0) return i;
        return Quickshell.iconPath(i, true);
    }
    implicitHeight: Math.max(col.implicitHeight, 52) + 26

    property bool shown: !animated
    Component.onCompleted: shown = true
    opacity: closing || !shown ? 0 : 1
    scale: closing ? 0.94 : shown ? 1 : 0.9
    Behavior on opacity { enabled: card.animated; NumberAnimation { duration: 170 } }
    Behavior on scale { enabled: card.animated; NumberAnimation { duration: card.calm ? 120 : 260; easing.type: Easing.OutBack } }

    Engraving { anchors.rightMargin: 3; anchors.bottomMargin: 5; fillAlpha: 0.97; emberColor: card.tone }

    Item {
        x: 14; y: 11; width: 50; height: 50
        Rectangle { width: 48; height: 44; radius: 21; rotation: -14; y: 4; color: card.pot }
        Rectangle { width: 20; height: 18; radius: 9; x: 33; y: 1; color: card.pot; opacity: 0.6 }
        Image {
            id: pic
            anchors.centerIn: parent
            visible: card.iconSource !== "" && status === Image.Ready
            width: 32; height: 32; sourceSize: Qt.size(64, 64)
            fillMode: Image.PreserveAspectFit; asynchronous: true
            source: card.iconSource
        }
        SkinIcon { visible: !pic.visible && mark.text === ""; anchors.centerIn: parent; name: "bell"; size: 28; color: Theme.text }
        Text {
            id: mark
            visible: !pic.visible
            anchors.centerIn: parent
            text: card.n.persona === "orrin" ? Skin.data.personas.orrin.glyph : card.n.persona === "selene" ? Skin.data.personas.selene.glyph : ""
            color: Theme.text; font.family: Style.fonts.signs; font.pixelSize: 26
        }
    }
    Column {
        id: col
        x: 78; y: 11
        width: card.width - x - 34
        spacing: 2
        Text {
            width: parent.width; elide: Text.ElideRight
            text: (card.n.app || "") + (card.n.count > 1 ? "  ×" + card.n.count : "")
            color: card.tone; font.family: Style.fonts.label; font.pixelSize: 12
            textFormat: Text.PlainText
        }
        Text {
            width: parent.width
            text: card.n.summary || card.n.app || ""
            color: Theme.text; font.family: Style.fonts.display; font.pixelSize: 17; font.bold: true
            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            textFormat: Text.PlainText
        }
        Text {
            visible: text !== ""
            width: parent.width
            text: card.n.body || ""
            color: Theme.textSoft; font.family: Style.fonts.prose; font.pixelSize: 14
            wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight
            textFormat: Text.StyledText
        }
        Item { visible: acts.visible; width: 1; height: 4 }
        Row {
            id: acts
            visible: (card.n.actions || []).length > 0
            spacing: 8
            Repeater {
                model: card.n.actions || []
                delegate: Rectangle {
                    required property var modelData
                    width: lbl.implicitWidth + 24; height: 26; radius: 13
                    color: actHover.hovered ? card.pot : Theme.p(0.1)
                    border.width: 1.5; border.color: Theme.mix(card.tone, Theme.deep, 0.4)
                    Text { id: lbl; anchors.centerIn: parent; text: modelData.text; color: Theme.text; font.family: Style.fonts.body; font.pixelSize: 13 }
                    HoverHandler { id: actHover }
                    TapHandler { onTapped: if (card.ctl) card.ctl.invoke(card.n.nid, modelData.id) }
                }
            }
        }
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 18; y: 9
        text: "×"; color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 18
        TapHandler { onTapped: if (card.ctl) card.ctl.dismiss(card.n.nid) }
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: (ev, btn) => {
            if (!card.ctl) return;
            if (ev.position.x > card.width - 34 && ev.position.y < 34) return;                 // the ×
            if (acts.visible && ev.position.y >= col.y + acts.y - 4) return;                    // the buttons
            card.ctl.activate(card.n.nid);
        }
    }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (card.ctl) card.ctl.dismiss(card.n.nid) }
}
