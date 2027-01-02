// The theme editor page (Settings → APPEARANCE → the skin's editor title: CRUCIBLE / FABRICATOR). State and
// rules are in ThemeEdit.qml; this is the page: actions, preview card, name and sign, the tokens with a
// picker each, glow, contrast check, schemes from one base colour, per-target overrides, files.
import QtQuick

Column {
    id: ed
    spacing: 16

    readonly property var tx: Skin.editor
    readonly property var lab: Skin.editor.labels
    function label(k) { return ed.lab[k] || String(k).toUpperCase(); }
    function fill(s, k, v) { return String(s).replace("{" + k + "}", v); }
    readonly property int headSize: Style.display !== Style.mono ? 13 : 11

    property string openPath: ""                 // the colour row whose picker is open
    function toggle(p) { ed.openPath = ed.openPath === p ? "" : p; }
    property var openTargets: ({})               // target sections unfolded (all folded at first)
    function toggleTarget(t) { const o = Object.assign({}, ed.openTargets); o[t] = !o[t]; ed.openTargets = o; }
    property string base: ThemeEdit.draft.primary    // the generator's base colour (starts at the draft's main)
    property bool basePicking: false
    property bool importing: false
    readonly property var dr: ThemeEdit.draft
    // the name / sign fields follow the draft (undo, ↻, an import) without fighting the typing
    Connections {
        target: ThemeEdit
        function onDraftChanged() {
            const n = ThemeEdit.draft.name || "", g = ThemeEdit.draft.glyph || "";
            if (nameIn.text.toUpperCase() !== n.toUpperCase()) nameIn.text = n;
            if (glyphIn.text !== g) glyphIn.text = g;
        }
    }

    // ── Header ──
    Item {
        width: ed.width; height: 46
        Column {
            spacing: 4
            Text { text: ed.tx.title; color: Theme.text; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 20 : 16; font.letterSpacing: 4 * Style.tracking }
            Text {
                text: ThemeEdit.source !== "" ? ed.fill(ed.tx.editing, "name", ThemeEdit.source)
                    : ThemeEdit.duplicate ? ed.fill(ed.tx.duplicate, "name", ThemeEdit.origin) : ed.fill(ed.tx.newFrom, "name", ThemeEdit.origin)
                color: Theme.dim
                font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking
            }
        }
        Row {
            anchors.right: parent.right; anchors.top: parent.top
            spacing: 8
            SmallButton { text: "↶ " + ed.tx.undo; opacity: ThemeEdit.canUndo ? 1 : 0.4; onClicked: ThemeEdit.undo() }
            SmallButton { text: "↷ " + ed.tx.redo; opacity: ThemeEdit.canRedo ? 1 : 0.4; onClicked: ThemeEdit.redo() }
            SmallButton { text: "‹ " + ed.tx.back; onClicked: ThemeEdit.close() }
        }
    }
    Text { width: ed.width; wrapMode: Text.WordWrap; text: ed.tx.hint; color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 12 }

    // ── Actions: PREVIEW / SAVE, or KEEP / REVERT while a preview counts down ──
    Rectangle {
        width: ed.width; height: Math.max(52, actionText.implicitHeight + 16)
        color: ThemeEdit.pending ? Theme.s(0.08) : "transparent"
        radius: Style.round; border.color: ThemeEdit.pending ? Theme.secondary : Theme.p(0.2)
        Rectangle {
            visible: ThemeEdit.pending
            anchors.left: parent.left; anchors.bottom: parent.bottom
            height: 3; width: parent.width * ThemeEdit.countdown / ThemeEdit.confirmSeconds
            color: Theme.secondary
            Behavior on width { NumberAnimation { duration: 950 } }
        }
        Row {
            id: actionRow
            x: 10; anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            SmallButton { text: ed.tx.preview; active: !ThemeEdit.pending; onClicked: ThemeEdit.preview() }
            SmallButton { visible: ThemeEdit.pending; text: ed.tx.keep; active: true; onClicked: ThemeEdit.keep() }
            SmallButton { visible: ThemeEdit.pending; text: ed.tx.revert; onClicked: ThemeEdit.revert() }
            SmallButton { text: ed.tx.save; onClicked: ThemeEdit.save() }
        }
        Text {
            id: actionText
            anchors.left: actionRow.right; anchors.leftMargin: 10
            anchors.right: parent.right; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; textFormat: Text.PlainText
            text: ThemeEdit.pending ? ed.fill(ed.tx.revertIn, "s", ThemeEdit.countdown) : ThemeEdit.message
            color: ThemeEdit.pending ? Theme.text : ThemeEdit.message.charAt(0) === "✕" ? Theme.secondary : Theme.dim
            font.family: Style.fonts.body; font.pixelSize: 11
        }
    }

    // ── Preview card + name / sign ──
    Row {
        spacing: 18
        Rectangle {
            id: card
            width: 300; height: 168
            color: ed.dr.background
            radius: Style.round; border.color: ed.dr.primary
            Rectangle {
                x: 14; y: 14; width: parent.width - 28; height: parent.height - 28
                color: ThemeEdit.effective("tokens.deep")
                radius: Style.round; border.color: Qt.rgba(Qt.darker(ed.dr.primary, 1.0).r, Qt.darker(ed.dr.primary, 1.0).g, Qt.darker(ed.dr.primary, 1.0).b, 0.4)
                Column {
                    x: 14; y: 12; spacing: 6
                    Text { text: Theme.presetName(ed.dr.name) || "—"; color: ThemeEdit.effective("tokens.text"); font.family: Style.fonts.display; font.pixelSize: 15; font.letterSpacing: 3 * Style.tracking }
                    Text { text: "Body text reads like this."; color: ThemeEdit.effective("tokens.textSoft"); font.family: Style.fonts.body; font.pixelSize: 12 }
                    Text { text: "LABEL  ·  42 %"; color: ThemeEdit.effective("tokens.dim"); font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking }
                    Text { text: "a quiet hint"; color: ThemeEdit.effective("tokens.faint"); font.family: Style.fonts.body; font.pixelSize: 10 }
                    Row {
                        spacing: 6
                        Rectangle { width: 54; height: 6; color: ed.dr.primary }
                        Rectangle { width: 30; height: 6; color: ed.dr.secondary }
                    }
                }
                SigilText {
                    visible: (ed.dr.glyph || "") !== ""
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    text: ed.dr.glyph || ""
                    color: ed.dr.primary
                    font.pixelSize: 34
                    glow: 0.6 * Style.glow
                }
            }
        }
        Column {
            spacing: 8
            Text { text: ed.tx.name; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking }
            Row {
                spacing: 8
                Rectangle {
                    width: 220; height: 32
                    color: Theme.d(0.9)
                    radius: Style.round; border.color: nameIn.activeFocus ? Theme.primary : Theme.p(0.4)
                    TextInput {
                        id: nameIn
                        anchors.fill: parent; anchors.margins: 7
                        maximumLength: 14
                        text: ed.dr.name || ""
                        color: Theme.text
                        selectByMouse: true
                        font.family: Style.fonts.body; font.pixelSize: 14; font.letterSpacing: 2 * Style.tracking
                        font.capitalization: Font.AllUppercase
                        onTextEdited: ThemeEdit.set("name", text.toUpperCase(), "name")
                    }
                }
                SmallButton {
                    text: "↻"
                    onClicked: {
                        const s = ThemeEdit.suggestions();
                        if (!s.length) return;
                        const i = (s.findIndex(x => x.name === Theme.presetName(ed.dr.name)) + 1) % s.length;
                        ThemeEdit.setMany({ name: s[i].name, glyph: s[i].glyph }, "");
                    }
                }
            }
            Text { text: ed.tx.glyph; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking }
            Rectangle {
                width: 64; height: 32
                color: Theme.d(0.9)
                radius: Style.round; border.color: glyphIn.activeFocus ? Theme.primary : Theme.p(0.4)
                TextInput {
                    id: glyphIn
                    anchors.fill: parent; anchors.margins: 6
                    maximumLength: 2
                    text: ed.dr.glyph || ""
                    color: Theme.text
                    horizontalAlignment: TextInput.AlignHCenter
                    font.family: Style.fonts.glyph; font.pixelSize: 16
                    onTextEdited: ThemeEdit.set("glyph", text, "glyph")
                }
            }
            Text {
                text: ThemeEdit.saveNote
                color: ThemeEdit.saveNote === "built-in name" ? Theme.secondary : Theme.dim
                font.family: Style.fonts.body; font.pixelSize: 11
            }
        }
    }

    // ── Tokens ──
    Text { text: ed.tx.tokens; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking }
    Column {
        width: ed.width
        spacing: 4
        Repeater {
            model: ["primary", "secondary", "background"].concat(Theme.tokenKeys.map(k => "tokens." + k))
            delegate: ThemeColorRow {
                required property string modelData
                width: ed.width
                path: modelData
                label: ed.label(modelData.replace("tokens.", ""))
                fixed: modelData.indexOf(".") < 0
                open: ed.openPath === modelData
                onToggle: ed.toggle(modelData)
            }
        }
    }
    Slider {
        width: ed.width
        label: ed.tx.glow
        readonly property real g: typeof ed.dr.glow === "number" ? ed.dr.glow : 1
        valueText: "× " + g.toFixed(2)
        value: (g - 0.3) / 1.7
        onMoved: v => ThemeEdit.set("glow", Math.round((0.3 + v * 1.7) * 20) / 20, "glow")
    }

    // ── Contrast: a warning, never a block ──
    Text { text: ed.tx.contrast; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking }
    Flow {
        width: ed.width
        spacing: 10
        Repeater {
            model: ThemeEdit.contrastRows
            delegate: Rectangle {
                required property var modelData
                readonly property bool low: modelData.ratio < ThemeEdit.contrastNeed
                width: cr.implicitWidth + 24; height: 30
                color: low ? Theme.s(0.12) : "transparent"
                radius: Style.round; border.color: low ? Theme.secondary : Theme.p(0.2)
                Text {
                    id: cr
                    anchors.centerIn: parent
                    text: (parent.low ? "⚠ " : "✓ ") + ed.label(modelData.fg) + " / " + ed.label(modelData.on) + "  " + modelData.ratio.toFixed(1) + ":1"
                    color: parent.low ? Theme.text : Theme.textSoft
                    font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 1 * Style.tracking
                }
            }
        }
    }
    Text {
        visible: ThemeEdit.lowContrast
        text: ed.tx.contrastLow + " · under " + ThemeEdit.contrastNeed + ":1"
        color: Theme.secondary
        font.family: Style.fonts.body; font.pixelSize: 11
    }

    // ── From one base colour ──
    Text { text: ed.tx.generator; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking }
    Row {
        spacing: 12
        Rectangle {
            width: 38; height: 38
            color: ed.base
            radius: Style.round; border.color: ed.basePicking ? Theme.primary : Qt.rgba(1, 1, 1, 0.25)
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ed.basePicking = !ed.basePicking }
        }
        Column {
            spacing: 6
            Repeater {
                model: ThemeEdit.schemes(ed.base)
                delegate: Row {
                    required property var modelData
                    spacing: 6
                    Text {
                        width: 130; anchors.verticalCenter: parent.verticalCenter
                        text: ed.tx[modelData.id] || modelData.id.toUpperCase()
                        color: Theme.textSoft
                        font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking
                    }
                    Repeater {
                        model: [modelData.colors.primary, modelData.colors.secondary, modelData.colors["tokens.dim"] || "", modelData.colors.background]
                        delegate: Rectangle {
                            required property string modelData
                            visible: modelData !== ""
                            width: 26; height: 26
                            color: modelData || "transparent"
                            radius: Style.round; border.color: Qt.rgba(1, 1, 1, 0.25)
                        }
                    }
                    SmallButton { text: ed.tx.apply; onClicked: ThemeEdit.applyScheme(parent.modelData) }
                }
            }
        }
    }
    Loader {
        active: ed.basePicking
        visible: active
        sourceComponent: ColorPicker { value: ed.base; onPicked: hex => ed.base = hex }
    }

    // ── Per-target overrides (folded) ──
    Text { text: ed.tx.targets; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: ed.headSize; font.letterSpacing: 3 * Style.tracking }
    Text { text: ed.tx.targetsHint; color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11 }
    Column {
        width: ed.width
        spacing: 6
        Repeater {
            model: ["govee", "kitty", "cursor", "hyprlock", "vscode"]
            delegate: Column {
                id: sect
                required property string modelData
                readonly property bool unfolded: !!ed.openTargets[modelData]
                readonly property var own: (ed.dr.targets || {})[modelData] || ({})
                width: ed.width
                spacing: 4
                Rectangle {
                    width: ed.width; height: 36
                    color: hm.containsMouse ? Theme.p(0.06) : "transparent"
                    radius: Style.round; border.color: Theme.p(sect.unfolded ? 0.4 : 0.15)
                    Text {
                        x: 12; anchors.verticalCenter: parent.verticalCenter
                        text: (sect.unfolded ? "▾  " : "▸  ") + ed.label(sect.modelData)
                        color: Theme.text
                        font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        readonly property int n: Object.keys(sect.own).filter(k => k !== "palette").length
                                                 + ((sect.own.palette || []).filter(x => x !== "").length)
                        text: n > 0 ? n + " SET" : ed.tx.derived
                        color: n > 0 ? Theme.secondary : Theme.faint
                        font.family: Style.fonts.label; font.pixelSize: 9; font.letterSpacing: 2 * Style.tracking
                    }
                    MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ed.toggleTarget(sect.modelData) }
                }
                Column {
                    visible: sect.unfolded
                    x: 16; width: ed.width - 16
                    spacing: 4
                    Repeater {
                        model: sect.unfolded ? Theme.targetFields[sect.modelData] : []
                        delegate: ThemeColorRow {
                            required property string modelData
                            readonly property string full: "targets." + sect.modelData + "." + modelData
                            width: ed.width - 16
                            path: full
                            label: ed.label(modelData)
                            open: ed.openPath === full
                            onToggle: ed.toggle(full)
                        }
                    }
                    // kitty: the 16 ANSI colours (shared with VS Code's terminal)
                    Column {
                        visible: sect.modelData === "kitty" && sect.unfolded
                        spacing: 8
                        Text { text: ed.label("palette"); color: Theme.dim; font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking }
                        Grid {
                            columns: 8; spacing: 6
                            Repeater {
                                model: sect.modelData === "kitty" && sect.unfolded ? 16 : 0
                                delegate: Rectangle {
                                    required property int index
                                    readonly property string cell: "targets.kitty.palette." + index
                                    width: 34; height: 26
                                    color: ThemeEdit.effective(cell)
                                    radius: Style.round; border.color: ed.openPath === cell ? "#ffffff" : ThemeEdit.isSet(cell) ? Theme.secondary : Qt.rgba(1, 1, 1, 0.2)
                                    border.width: ed.openPath === cell ? 2 : 1
                                    Text { anchors.centerIn: parent; text: index; color: index === 0 || index === 8 ? "#ffffff" : "#000000"; font.family: Style.fonts.mono; font.pixelSize: 9 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ed.toggle(parent.cell) }
                                }
                            }
                        }
                        Row {
                            visible: ed.openPath.indexOf("targets.kitty.palette.") === 0
                            spacing: 12
                            Loader {
                                active: parent.visible
                                sourceComponent: ColorPicker {
                                    value: ThemeEdit.effective(ed.openPath)
                                    onPicked: hex => ThemeEdit.set(ed.openPath, hex)
                                }
                            }
                            SmallButton {
                                visible: ThemeEdit.isSet(ed.openPath)
                                text: ed.tx.reset
                                onClicked: ThemeEdit.reset(ed.openPath)
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Files: ~/.config/alchemos/themes ──
    Row {
        spacing: 10
        SmallButton { text: ed.tx.exportTheme; onClicked: ThemeEdit.exportDraft() }
        SmallButton { text: ed.tx.importTheme; active: ed.importing; onClicked: ed.importing = !ed.importing }
    }
    Flow {
        visible: ed.importing
        width: ed.width
        spacing: 8
        Repeater {
            model: ThemeEdit.themeFiles
            delegate: SmallButton {
                required property string modelData
                text: modelData.replace(/\.theme\.json$/, "")
                onClicked: { ThemeEdit.importToDraft(modelData); ed.importing = false; }
            }
        }
        Text {
            visible: ThemeEdit.themeFiles.length === 0
            text: ed.tx.noFiles
            color: Theme.faint
            font.family: Style.fonts.body; font.pixelSize: 11
        }
    }
    Item { width: 1; height: 8 }
}
