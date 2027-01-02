// Colour picker in the HUD's look (the theme editor): a saturation / value square, a hue strip and a hex
// field. picked("#rrggbb") while dragging and on Enter; it never opens a system dialog.
import QtQuick

Row {
    id: cp
    property string value: "#ffffff"
    signal picked(string hex)
    spacing: 14

    property real hue: 0
    property real sat: 0
    property real val: 1
    property bool dragging: false
    function sync() {
        if (cp.dragging) return;
        const c = Qt.darker(cp.value, 1.0);
        if (c.hsvHue >= 0) cp.hue = c.hsvHue;          // a grey has no hue: keep the strip where it was
        cp.sat = Math.max(0, c.hsvSaturation);
        cp.val = Math.max(0, c.hsvValue);
        if (!hexIn.activeFocus) hexIn.text = cp.value.toUpperCase();
    }
    onValueChanged: sync()
    Component.onCompleted: sync()
    function send() { cp.picked("#" + Theme.hex(Qt.hsva(cp.hue, cp.sat, cp.val, 1))); }

    // saturation (→) × value (↑)
    Rectangle {
        id: sq
        width: 220; height: 140
        color: Qt.hsva(cp.hue, 1, 1, 1)
        radius: Style.round; border.color: Theme.p(0.35)
        Rectangle {
            anchors.fill: parent; anchors.margins: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#ffffffff" }
                GradientStop { position: 1; color: "#00ffffff" }
            }
        }
        Rectangle {
            anchors.fill: parent; anchors.margins: 1
            gradient: Gradient {
                GradientStop { position: 0; color: "#00000000" }
                GradientStop { position: 1; color: "#ff000000" }
            }
        }
        Rectangle {                  // the knob: a white ring round a dark one, readable on any colour
            x: cp.sat * (sq.width - 2) + 1 - width / 2; y: (1 - cp.val) * (sq.height - 2) + 1 - height / 2
            width: 14; height: 14; radius: 7
            color: "transparent"; border.color: "#ffffff"; border.width: 2
            Rectangle { anchors.fill: parent; anchors.margins: 2; radius: width / 2; color: "transparent"; border.color: Qt.rgba(0, 0, 0, 0.6) }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.CrossCursor
            function at(m) {
                cp.sat = Math.max(0, Math.min(1, m.x / width));
                cp.val = Math.max(0, Math.min(1, 1 - m.y / height));
                cp.send();
            }
            onPressed: m => { cp.dragging = true; at(m); }
            onPositionChanged: m => { if (pressed) at(m); }
            onReleased: { cp.dragging = false; cp.sync(); }
        }
    }

    // hue
    Rectangle {
        id: strip
        width: 18; height: sq.height
        radius: Style.round; border.color: Theme.p(0.35)
        gradient: Gradient {
            GradientStop { position: 0 / 6; color: "#ff0000" }
            GradientStop { position: 1 / 6; color: "#ffff00" }
            GradientStop { position: 2 / 6; color: "#00ff00" }
            GradientStop { position: 3 / 6; color: "#00ffff" }
            GradientStop { position: 4 / 6; color: "#0000ff" }
            GradientStop { position: 5 / 6; color: "#ff00ff" }
            GradientStop { position: 6 / 6; color: "#ff0000" }
        }
        Rectangle {
            x: -3; width: parent.width + 6; height: 4
            y: cp.hue * (strip.height - height)
            color: "transparent"; border.color: "#ffffff"; border.width: 1
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function at(m) { cp.hue = Math.max(0, Math.min(0.9999, m.y / height)); cp.send(); }
            onPressed: m => { cp.dragging = true; at(m); }
            onPositionChanged: m => { if (pressed) at(m); }
            onReleased: { cp.dragging = false; cp.sync(); }
        }
    }

    // the colour, its hex
    Column {
        spacing: 8
        Rectangle {
            width: 96; height: 60
            color: cp.value
            radius: Style.round; border.color: Theme.p(0.35)
            Rectangle { visible: Style.engraved; anchors.fill: parent; anchors.margins: 2; color: "transparent"; radius: Style.round; border.color: Qt.rgba(0, 0, 0, 0.35) }
        }
        Rectangle {
            width: 96; height: 30
            color: Theme.d(0.9)
            radius: Style.round; border.color: hexIn.activeFocus ? Theme.primary : Theme.p(0.4)
            TextInput {
                id: hexIn
                anchors.fill: parent; anchors.margins: 7
                maximumLength: 7
                color: Theme.text
                selectByMouse: true
                font.family: Style.fonts.mono; font.pixelSize: 13; font.capitalization: Font.AllUppercase
                validator: RegularExpressionValidator { regularExpression: /#?[0-9a-fA-F]{0,6}/ }
                function commit() {
                    const t = text.replace("#", "");
                    if (t.length === 6) cp.picked("#" + t.toLowerCase());
                    else text = cp.value.toUpperCase();
                }
                Keys.onReturnPressed: commit()
                Keys.onEnterPressed: commit()
                onEditingFinished: commit()
            }
        }
        Text { text: "HSV " + Math.round(cp.hue * 360) + "° " + Math.round(cp.sat * 100) + " " + Math.round(cp.val * 100); color: Theme.faint; font.family: Style.fonts.mono; font.pixelSize: 10 }
    }
}
