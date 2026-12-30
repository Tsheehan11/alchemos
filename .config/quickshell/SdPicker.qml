// The SD card picker (Sd.qml has the data, alchemos-sd does the work): what's on the card by date, newest first; star
// the favourites, send them to the iPhone, eject. Opens from the "card detected" notification, the control center's
// tile, `qs ipc call sd open`, or Orrin.
// Click / Space star · Shift-click a range · arrows move · Esc closes (a send goes on)
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

PanelWindow {
    id: win
    required property var modelData
    screen: modelData

    visible: LauncherState.sdOpen && Hyprland.focusedMonitor?.name === modelData.name

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "alchemos-sd"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    Binding { target: win.contentItem; property: "opacity"; value: Shot.hiding ? 0 : 1 }   // out of screenshots (Shot.qml)

    Rectangle {
        anchors.fill: parent
        color: Theme.back(0.65)
        MouseArea { anchors.fill: parent; onClicked: LauncherState.closeAll() }
    }

    // only while it's open: the other screens' copies hold nothing
    Loader {
        anchors.centerIn: parent
        width: Math.min(1240, win.width - 80); height: Math.min(900, win.height - 100)
        active: win.visible
        focus: true
        sourceComponent: picker
    }

    Component {
        id: picker
        HudFrame {
            id: frame
            focus: true
            title: Skin.sdText("title", { label: Sd.card && Sd.card.label ? Sd.card.label : "" }).replace(/[\s·\/]+$/, "")
            detail: Sd.items.length ? Sd.countText + (Sd.starred ? " · " + Skin.sdText("starred", { n: Sd.starred }) : "") : ""

            MouseArea { anchors.fill: parent }   // a click inside doesn't close it

            property int current: 0              // the keyboard's cell
            property int anchor: 0               // where a Shift-click's range starts
            property bool keys: false            // show the keyboard's cell once it's been used

            readonly property int cell: 178
            readonly property int columns: Math.max(1, Math.floor((list.width + 8) / cell))
            readonly property real cellW: (list.width + 8) / columns - 8
            // the grid as rows: a date's heading, then its items `columns` at a time
            readonly property var rows: {
                const out = [], items = Sd.items, n = columns;
                for (let i = 0; i < items.length;) {
                    let end = i;
                    while (end < items.length && items[end].date === items[i].date) end++;
                    out.push({ date: items[i].date, count: end - i, start: i, n: 0 });
                    for (let k = i; k < end; k += n) out.push({ date: "", count: 0, start: k, n: Math.min(n, end - k) });
                    i = end;
                }
                return out;
            }
            function rowOf(i) { return rows.findIndex(r => r.n && i >= r.start && i < r.start + r.n); }
            function dateText(d) { const p = d.split("-"); return Qt.formatDate(new Date(p[0], p[1] - 1, p[2]), "ddd d MMM yyyy").toUpperCase(); }

            function click(i, shift) {
                const m = Sd.items[i];
                if (shift) {                     // the whole range becomes what its first cell is
                    const a = Math.min(anchor, i), b = Math.max(anchor, i);
                    Sd.star(Sd.items.slice(a, b + 1).map(x => x.key), Sd.stars[Sd.items[anchor].key] === true);
                } else {
                    Sd.star([m.key], Sd.stars[m.key] !== true);
                    anchor = i;
                }
                current = i;
            }
            function move(d) {
                keys = true;
                current = Math.max(0, Math.min(Sd.items.length - 1, current + d));
                list.positionViewAtIndex(rowOf(current), ListView.Contain);
            }
            // up / down: the same column of the next row, over a date's heading
            function moveRow(d) {
                const r = rowOf(current);
                let to = r + d;
                while (to >= 0 && to < rows.length && !rows[to].n) to += d;
                if (r < 0 || to < 0 || to >= rows.length) return;
                move(rows[to].start + Math.min(rows[to].n - 1, current - rows[r].start) - current);
            }
            Connections { target: Sd; function onItemsChanged() { frame.current = 0; frame.anchor = 0; } }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) LauncherState.closeAll();
                else if (!Sd.items.length) return;
                else if (event.key === Qt.Key_Left) move(-1);
                else if (event.key === Qt.Key_Right) move(1);
                else if (event.key === Qt.Key_Up) moveRow(-1);
                else if (event.key === Qt.Key_Down) moveRow(1);
                else if (event.key === Qt.Key_PageDown) for (let i = 0; i < 4; i++) moveRow(1);
                else if (event.key === Qt.Key_PageUp) for (let i = 0; i < 4; i++) moveRow(-1);
                else if (event.key === Qt.Key_Space) { keys = true; click(current, event.modifiers & Qt.ShiftModifier); }
                else return;
                event.accepted = true;
            }

            // nothing to show: no card, ejected, reading it, or why not
            Column {
                visible: Sd.items.length === 0
                anchors.centerIn: parent
                spacing: 12
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Sd.loading ? Skin.sdText("reading") : Sd.error ? Skin.sdText("unreadable") : Sd.ejected ? Skin.sdText("ejected")
                        : Sd.card && Sd.card.mount ? Skin.sdText("empty") : Skin.sdText("none")
                    color: Theme.text; font.family: Style.fonts.display; font.pixelSize: 18; font.letterSpacing: 3
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, frame.width - 120); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
                    text: Sd.loading ? "" : Sd.error || (Sd.ejected ? Skin.sdText("ejectedHint") : Sd.card ? "" : Skin.sdText("noneHint"))
                    visible: text !== ""; textFormat: Text.PlainText
                    color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 12
                }
                SmallButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !!Sd.card && !Sd.loading
                    text: Skin.sdText("again")
                    onClicked: Sd.load(false)
                }
            }

            ListView {
                id: list
                anchors { top: parent.top; topMargin: 6; left: parent.left; right: parent.right; rightMargin: 12; bottom: foot.top; bottomMargin: 12 }
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: frame.rows
                cacheBuffer: 400
                delegate: Item {
                    id: row
                    required property var modelData
                    width: ListView.view.width
                    height: modelData.n ? frame.cellW * 0.75 + 8 : 34
                    Text {
                        visible: !row.modelData.n
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                        text: row.modelData.n ? "" : frame.dateText(row.modelData.date)
                        color: Theme.primary; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2
                    }
                    Text {
                        visible: !row.modelData.n
                        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                        text: row.modelData.count
                        color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
                    }
                    Row {
                        spacing: 8
                        Repeater {
                            model: row.modelData.n
                            delegate: Cell { required property int index; at: row.modelData.start + index }
                        }
                    }
                }
            }
            Rectangle {                          // where we are in the list; drag to scrub
                visible: list.contentHeight > list.height
                anchors.right: parent.right
                y: list.y; width: 4; height: list.height
                color: Theme.p(0.08)
                Rectangle {
                    width: 4; height: Math.max(30, list.visibleArea.heightRatio * parent.height)
                    y: Math.min(parent.height - height, list.visibleArea.yPosition * parent.height)
                    color: Theme.p(0.5)
                }
                MouseArea {
                    anchors.fill: parent; anchors.margins: -5
                    cursorShape: Qt.PointingHandCursor
                    function go(y) { list.contentY = list.originY + Math.max(0, Math.min(1, y / height)) * (list.contentHeight - list.height); }
                    onPressed: mouse => go(mouse.y)
                    onPositionChanged: mouse => go(mouse.y)
                }
            }

            component Cell: Rectangle {
                id: c
                property int at: 0
                readonly property var m: Sd.items[at] || ({ key: "", name: "" })
                readonly property bool starred: Sd.stars[m.key] === true
                readonly property string thumb: Sd.thumbs[m.key] || ""
                width: frame.cellW; height: frame.cellW * 0.75
                color: Theme.d(0.9)
                border.width: starred ? 2 : 1
                border.color: starred ? Theme.secondary : ma.containsMouse || (frame.keys && frame.current === at) ? Theme.primary : Theme.p(0.18)

                Image {
                    anchors.fill: parent; anchors.margins: 2
                    source: c.m.key ? Sd.thumbSource(c.m) : ""
                    asynchronous: true; retainWhileLoading: true
                    fillMode: Image.PreserveAspectFit
                }
                Text {
                    visible: c.thumb === "" || c.thumb === "none"
                    anchors.centerIn: parent
                    width: parent.width - 16; elide: Text.ElideMiddle; horizontalAlignment: Text.AlignHCenter
                    text: c.m.name
                    color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 10
                }
                Text {
                    visible: c.starred || ma.containsMouse
                    x: 8; y: 5
                    text: c.starred ? "★" : "☆"
                    color: Theme.secondary
                    style: Text.Outline; styleColor: Theme.d(0.9)
                    font.family: Style.fonts.glyph; font.pixelSize: 20
                }
                Tag { visible: c.m.video === true; anchors { left: parent.left; bottom: parent.bottom; margins: 6 } text: "▶ " + Skin.sdText("video") }
                Tag { visible: c.m.raw === true; anchors { left: parent.left; bottom: parent.bottom; margins: 6 } text: "RAW" }
                Tag { visible: Sd.sent[c.m.key] === true; anchors { right: parent.right; bottom: parent.bottom; margins: 6 } text: "✓ " + Skin.sdText("wasSent") }
                MouseArea {
                    id: ma
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => frame.click(c.at, mouse.modifiers & Qt.ShiftModifier)
                }
                // a sharp thumbnail once the cell has stayed on screen for a moment (not while scrolling past)
                Timer { interval: 180; running: c.m.key !== "" && c.thumb !== "full" && c.thumb !== "none"; onTriggered: Sd.want(c.m.key) }
            }
            component Tag: Rectangle {
                property alias text: tagText.text
                width: tagText.implicitWidth + 10; height: 16
                color: Theme.d(0.85)
                Text { id: tagText; anchors.centerIn: parent; color: Theme.textSoft; font.family: Style.fonts.label; font.pixelSize: 9; font.letterSpacing: 1 }
            }

            Item {
                id: foot
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 62
                visible: Sd.items.length > 0

                Text {
                    anchors.left: parent.left; anchors.right: buttons.left; anchors.rightMargin: 20
                    elide: Text.ElideRight; textFormat: Text.PlainText
                    text: Sd.jobText || Sd.error || (Sd.thumbsPaused ? Skin.sdText("paused") : Skin.sdText("hint"))
                    color: Sd.job.state === "failed" || (Sd.error && !Sd.jobText) ? "#ff5f5f" : Sd.jobText ? Theme.text : Theme.faint
                    font.family: Style.fonts.body; font.pixelSize: 12
                }
                HoloBar {
                    visible: Sd.sending
                    anchors.left: parent.left; anchors.right: buttons.left; anchors.rightMargin: 20
                    y: 26; height: 10
                    value: Sd.progress
                }
                Row {
                    id: buttons
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    SmallButton {
                        text: Skin.sdText(Sd.copy ? "keepOn" : "keepOff"); active: Sd.copy
                        onClicked: Sd.setCopy(!Sd.copy)
                    }
                    SmallButton { visible: !Sd.sending; text: Skin.sdText("eject"); onClicked: Sd.eject() }
                    SmallButton { visible: Sd.sending; text: Skin.sdText("cancel"); onClicked: Sd.cancel() }
                    SmallButton {
                        visible: !Sd.sending
                        text: Skin.sdText("send") + (Sd.starred ? " · " + Sd.starred : "")
                        opacity: Sd.starred ? 1 : 0.4
                        onClicked: Sd.send()
                    }
                }
            }
        }
    }
}
