// The skin editor page (Settings → APPEARANCE → the skin's skinEditor.title: FORGE in ALCHEMOS). State and
// rules are in SkinEdit.qml / SkinLogic.js; this is the page: header, actions, the folder a copy goes in,
// then one section per group of fields (SkinFieldRow each).
import QtQuick
import "SkinLogic.js" as SL

Column {
    id: ed
    spacing: 16

    readonly property var tx: Skin.skinEditor
    function fill(s, k, v) { return String(s).split("{" + k + "}").join(String(v)); }
    readonly property int headSize: Style.display !== Style.mono ? 13 : 11
    readonly property string originLabel: SkinEdit.fromId === "base" ? "THE BASE" : Skin.labelOf(SkinEdit.fromId)

    // ── Header ──
    Item {
        width: ed.width; height: 46
        Column {
            spacing: 4
            Text { text: ed.tx.title; color: Theme.text; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 20 : 16; font.letterSpacing: 4 * Style.tracking }
            Text {
                text: (SkinEdit.isNew ? ed.fill(ed.tx.copyOf, "name", ed.originLabel) : ed.fill(ed.tx.editing, "name", Skin.labelOf(SkinEdit.targetId)))
                      + (SkinEdit.dirty && !SkinEdit.isNew ? "  ·  " + ed.tx.unsaved : "")
                color: Theme.dim
                font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking
            }
        }
        Row {
            anchors.right: parent.right; anchors.top: parent.top
            spacing: 8
            SmallButton { text: "↶ " + ed.tx.undo; opacity: SkinEdit.canUndo ? 1 : 0.4; onClicked: SkinEdit.undo() }
            SmallButton { text: "↷ " + ed.tx.redo; opacity: SkinEdit.canRedo ? 1 : 0.4; onClicked: SkinEdit.redo() }
            // unsaved changes: BACK asks once (they'd be lost)
            SmallButton { visible: !SkinEdit.dirty || SkinEdit.isNew && !SkinEdit.canUndo; text: "‹ " + ed.tx.back; onClicked: SkinEdit.close() }
            ConfirmButton { visible: SkinEdit.dirty && !(SkinEdit.isNew && !SkinEdit.canUndo); label: "‹ " + ed.tx.discard; onConfirmed: SkinEdit.close() }
        }
    }
    Text { width: ed.width; wrapMode: Text.WordWrap; text: ed.tx.hint; color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 12 }

    // ── Actions: SAVE (or SAVE AS NEW SKIN), REVERT, LIVE ──
    Rectangle {
        width: ed.width; height: Math.max(52, actionText.implicitHeight + 16)
        color: "transparent"; radius: Style.round
        border.color: SkinEdit.dirty ? Theme.secondary : Theme.p(0.2)
        Row {
            id: actionRow
            x: 10; anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            SmallButton {
                text: SkinEdit.isNew ? ed.tx.saveNew : ed.tx.save
                active: SkinEdit.dirty && SkinEdit.idProblem === ""
                opacity: SkinEdit.busy ? 0.4 : 1
                onClicked: SkinEdit.save()
            }
            SmallButton { visible: !SkinEdit.isNew; text: ed.tx.revert; opacity: SkinEdit.dirty ? 1 : 0.4; onClicked: SkinEdit.revert() }
            SmallButton { text: (SkinEdit.live ? "● " : "○ ") + ed.tx.live; active: SkinEdit.live; onClicked: SkinEdit.setLive(!SkinEdit.live) }
        }
        Text {
            id: actionText
            anchors.left: actionRow.right; anchors.leftMargin: 10
            anchors.right: parent.right; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; textFormat: Text.PlainText
            text: SkinEdit.message
            color: SkinEdit.message.charAt(0) === "✕" ? Theme.secondary : Theme.dim
            font.family: Style.fonts.body; font.pixelSize: 11
        }
    }

    // ── A copy: the folder it goes in ──
    Column {
        visible: SkinEdit.isNew
        width: ed.width
        spacing: 8
        Text {
            width: ed.width; wrapMode: Text.WordWrap
            text: ed.fill(ed.fill(ed.tx.copyNote, "name", ed.originLabel), "id", SkinEdit.newId || "…")
            color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 11
        }
        Row {
            spacing: 12
            Text { anchors.verticalCenter: parent.verticalCenter; text: ed.tx.id; color: Theme.textSoft; font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking }
            HudInput {
                id: idIn
                width: 260
                maximumLength: 24
                text: SkinEdit.newId
                placeholder: "my-skin"
                onTextChanged: if (text !== SkinEdit.newId) SkinEdit.setNewId(text)
                Connections {
                    target: SkinEdit
                    function onNewIdChanged() { if (SL.typingSlug(idIn.text) !== SkinEdit.newId) idIn.text = SkinEdit.newId; }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: SkinEdit.idProblem !== "" ? "✕ " + SkinEdit.idProblem : "skins/" + SkinEdit.newId + "/"
                color: SkinEdit.idProblem !== "" ? Theme.secondary : Theme.faint
                font.family: Style.fonts.mono; font.pixelSize: 11
            }
        }
    }

    // ── The fields, one section each ──
    Repeater {
        model: SkinEdit.sections
        delegate: Column {
            id: sec
            required property var modelData
            width: ed.width
            spacing: 6
            Item {
                width: sec.width; height: 24
                Text {
                    anchors.bottom: parent.bottom
                    text: (ed.tx.sections || {})[sec.modelData[0]] || String(sec.modelData[0]).toUpperCase()
                    color: Theme.dim
                    font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking
                }
            }
            Repeater {
                model: sec.modelData[1]
                delegate: SkinFieldRow {
                    required property var modelData
                    width: sec.width
                    path: modelData.path
                }
            }
        }
    }
}
