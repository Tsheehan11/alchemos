// One field of the skin editor's draft (SkinEdit.qml): its label, an input for its kind (text, sign, signs,
// colour, choice, on / off, number) and RESET while the skin sets it; left empty, it shows what the base
// draws. path: a SkinLogic.js field path ("text.lockTitle", "style.frame", "personas.orrin.accent").
import QtQuick
import "SkinLogic.js" as SL

Rectangle {
    id: row
    property string path: ""
    readonly property var f: SL.field(row.path) || ({ kind: "text", base: "" })
    readonly property var shown: SkinEdit.shown(row.path)
    readonly property bool own: SkinEdit.isOwn(row.path)
    readonly property var tx: Skin.skinEditor
    readonly property bool typed: f.kind === "text" || f.kind === "glyph" || f.kind === "glyphs" || f.kind === "colour"

    width: parent ? parent.width : 600
    height: 42
    radius: Style.round
    color: own ? Theme.p(0.05) : "transparent"
    border.color: own ? Theme.p(0.25) : Theme.p(0.1)

    Text {
        id: name
        x: 12; anchors.verticalCenter: parent.verticalCenter
        width: 170; elide: Text.ElideRight
        text: SkinEdit.labelOf(row.path)
        color: row.own ? Theme.text : Theme.textSoft
        font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking
    }

    // ── what the value is edited with ──
    Item {
        id: slot
        anchors.left: name.right; anchors.leftMargin: 10
        anchors.right: tail.left; anchors.rightMargin: 10
        anchors.top: parent.top; anchors.bottom: parent.bottom

        // text, sign, signs, colour: a field that shows the base's value as its hint when empty
        HudInput {
            id: input
            visible: row.typed
            anchors.verticalCenter: parent.verticalCenter
            width: row.f.kind === "glyph" ? 90 : row.f.kind === "colour" ? 130 : parent.width
            maximumLength: row.f.kind === "glyphs" ? 80 : (row.f.max || 64)
            placeholder: {
                const b = row.f.kind === "glyphs" ? SL.joinGlyphs(row.f.base) : String(row.f.base === undefined ? "" : row.f.base);
                return b !== "" ? b : row.tx.inherited;
            }
            function fromDraft() {
                const v = SL.get(SkinEdit.draft, row.path);
                return v === undefined ? "" : row.f.kind === "glyphs" ? SL.joinGlyphs(v) : String(v);
            }
            // what's typed already says what the draft holds ("☉ ☽ " while typing the next sign): leave it be
            function matches() { return SL.same(SL.clean(row.f, input.text).value, SL.get(SkinEdit.draft, row.path)); }
            text: fromDraft()
            onTextChanged: if (row.typed && row.f.kind !== "colour" && !matches()) SkinEdit.set(row.path, text)
            onAccepted: if (row.f.kind === "colour") SkinEdit.set(row.path, text)
            Connections {
                target: SkinEdit
                function onDraftChanged() { if (!input.matches()) input.text = input.fromDraft(); }
            }
        }
        Rectangle {
            visible: row.f.kind === "colour"
            anchors.left: input.right; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 22; radius: Style.engraved ? 11 : 2
            color: /^#[0-9a-f]{6}$/i.test(String(row.shown)) ? row.shown : "transparent"
            border.color: Theme.light ? Theme.p(0.25) : Qt.rgba(1, 1, 1, 0.25)
        }
        Text {
            visible: row.f.kind === "colour"
            x: input.width + 42; anchors.verticalCenter: parent.verticalCenter
            text: "Enter sets it"
            color: Theme.faint
            font.family: Style.fonts.body; font.pixelSize: 10
        }

        // choice: one button per value
        Row {
            visible: row.f.kind === "choice"
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: row.f.kind === "choice" ? row.f.choices : []
                delegate: SmallButton {
                    required property string modelData
                    height: 26
                    text: modelData.toUpperCase()
                    active: row.shown === modelData
                    onClicked: SkinEdit.set(row.path, modelData)
                }
            }
        }

        // on / off
        Row {
            visible: row.f.kind === "bool"
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            SmallButton { height: 26; text: "ON"; active: row.shown === true; onClicked: SkinEdit.set(row.path, true) }
            SmallButton { height: 26; text: "OFF"; active: row.shown !== true; onClicked: SkinEdit.set(row.path, false) }
        }

        // number: − value +, in the field's steps
        Row {
            visible: row.f.kind === "number"
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            readonly property real v: Number(row.shown)
            SmallButton { height: 26; text: "−"; onClicked: SkinEdit.set(row.path, parent.v - row.f.step) }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 52; horizontalAlignment: Text.AlignHCenter
                text: isFinite(parent.v) ? parent.v.toFixed(2) : "—"
                color: row.own ? Theme.text : Theme.dim
                font.family: Style.fonts.numeric; font.pixelSize: 13
            }
            SmallButton { height: 26; text: "+"; onClicked: SkinEdit.set(row.path, parent.v + row.f.step) }
            // where it sits in its range
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 120; height: 4
                color: Theme.p(0.15)
                Rectangle {
                    height: parent.height
                    width: parent.width * Math.max(0, Math.min(1, (Number(row.shown) - row.f.min) / ((row.f.maxv - row.f.min) || 1)))
                    color: row.own ? Theme.primary : Theme.dim
                }
            }
        }
    }

    // ── RESET while the skin sets it, else where the value comes from ──
    Item {
        id: tail
        anchors.right: parent.right; anchors.rightMargin: 8
        anchors.top: parent.top; anchors.bottom: parent.bottom
        width: 110
        SmallButton {
            visible: row.own
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            height: 24
            text: row.tx.reset
            onClicked: SkinEdit.reset(row.path)
        }
        Text {
            visible: !row.own
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: row.tx.inherited
            color: Theme.faint
            font.family: Style.fonts.label; font.pixelSize: 8; font.letterSpacing: 2 * Style.tracking
        }
    }
}
