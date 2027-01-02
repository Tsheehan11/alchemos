// Photos (Sd.qml has the data, alchemos-sd does the work): the library on the computer and the camera's SD card, by date
// taken, newest first. Look at them large, make favourites, select, move to albums, turn, send to the iPhone, eject.
// Opens from the "card detected" notification, the app search ("Photos"), `qs ipc call sd open`, or Orrin.
// Grid:  click / Enter opens · F or the star favourite · Space, the box, Ctrl-click select · Shift-click a range ·
//        Ctrl+A all · R / Shift+R turn · Delete to the trash · Ctrl+Z undo a move or delete · arrows move · Esc clears the selection, then closes
// Large: ← → browse · F · R · Delete · Space plays a video, else selects · Esc back                 (a send or backup goes on)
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
        width: Math.min(1640, win.width - 80); height: Math.min(1100, win.height - 80)
        active: win.visible
        focus: true
        sourceComponent: picker
    }

    Component {
        id: picker
        HudFrame {
            id: frame
            focus: true
            title: Skin.sdText("title", { label: Sd.card && Sd.card.mount && Sd.card.label ? Sd.card.label : "" }).replace(/[\s·\/]+$/, "")
            detail: Sd.items.length ? Sd.countOf(Sd.items) + (Sd.starred ? " · " + Skin.sdText("starred", { n: Sd.starred }) : "") : ""

            MouseArea { anchors.fill: parent }   // a click inside doesn't close it

            property int current: 0              // the keyboard's cell
            property int anchor: 0               // where a Shift-click's range starts
            property bool keys: false            // show the keyboard's cell once it's been used
            property string big: ""              // the photo shown large ("": the grid)
            property string ask: ""              // the question on top: "move" | "copy" (which folder) | "delete"
            readonly property int bigAt: big ? Sd.indexOf(big) : -1
            readonly property var shown: bigAt >= 0 ? Sd.items[bigAt] : null
            readonly property int picks: Sd.pickedKeys.length

            readonly property int cell: 208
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

            function open(i) { current = i; anchor = i; big = Sd.items[i] ? Sd.items[i].key : ""; }
            function closeBig() { big = ""; list.positionViewAtIndex(rowOf(current), ListView.Contain); forceActiveFocus(); }
            function click(i, mods) {
                const k = Sd.items[i].key;
                if (mods & Qt.ShiftModifier) Sd.pick(Sd.items.slice(Math.min(anchor, i), Math.max(anchor, i) + 1).map(x => x.key), true);
                else if (mods & Qt.ControlModifier) { Sd.pick([k], Sd.picked[k] !== true); anchor = i; }
                else { open(i); return; }
                current = i;
            }
            function fav(i) { const m = Sd.items[i]; if (m) Sd.star([m.key], Sd.stars[m.key] !== true); }
            // what R turns: the large photo, else the selection, else the keyboard's cell
            function target() { return big ? [big] : picks ? Sd.pickedKeys : keys && Sd.items[current] ? [Sd.items[current].key] : []; }
            readonly property var gone: big ? (shown && shown.deleted ? [big] : []) : Sd.items.filter(m => m.deleted && Sd.picked[m.key] === true).map(m => m.key)
            readonly property int deletable: big ? (shown && shown.local ? 1 : 0) : Sd.items.filter(m => m.local && Sd.picked[m.key] === true).length
            // one goes at once (UNDO brings it back), several after a yes
            function del() {
                const k = target();
                if (!big && deletable > 1) ask = "delete"; else Sd.del(k);
            }
            function step(d) {
                const i = Math.max(0, Math.min(Sd.items.length - 1, bigAt + d));
                if (Sd.items[i]) { current = i; anchor = i; big = Sd.items[i].key; }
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
            function show(v) { big = ""; Sd.show(v); current = 0; anchor = 0; keys = false; list.positionViewAtBeginning(); forceActiveFocus(); }

            // the list is replaced (a star in FAVOURITES, a move, a rotation, a finished backup): stay where we were
            property var stay: null
            Connections {
                target: Sd
                function onAboutToChange() {
                    if (frame.stay) return;
                    const at = list.indexAt(10, list.contentY + 1), r = frame.rows[at], it = list.itemAtIndex(at), now = Sd.items[frame.current];
                    frame.stay = { view: Sd.view, key: r && Sd.items[r.start] ? Sd.items[r.start].key : "", head: !!r && !r.n, off: it ? list.contentY - it.y : 0, top: list.contentY <= list.originY + 1,
                                   at: frame.current, now: now ? now.key : "", big: frame.big };
                    Qt.callLater(frame.settle);
                }
            }
            function settle() {
                const s = stay;
                stay = null;
                if (!s || s.view !== Sd.view) return;
                const i = Sd.indexOf(s.now);
                current = i >= 0 ? i : Math.max(0, Math.min(s.at, Sd.items.length - 1));
                anchor = current;
                if (s.big && Sd.indexOf(s.big) < 0) big = Sd.items[current] ? Sd.items[current].key : "";       // gone from this view: the next one
                const k = Sd.indexOf(s.key);
                if (s.top || k < 0) { if (s.top) list.positionViewAtBeginning(); else list.positionViewAtIndex(Math.max(0, rowOf(current)), ListView.Contain); return; }
                list.positionViewAtIndex(Math.max(0, rowOf(k) - (s.head ? 1 : 0)), ListView.Beginning);
                list.contentY = Math.max(list.originY, Math.min(list.contentY + s.off, list.originY + list.contentHeight - list.height));
            }

            Keys.onPressed: event => press(event)
            function press(event) {
                const ctrl = event.modifiers & Qt.ControlModifier, shift = event.modifiers & Qt.ShiftModifier;
                event.accepted = true;
                if (ask === "delete") {
                    if (event.key === Qt.Key_Escape) ask = "";
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) sure.yes();
                    return;
                }
                if (event.key === Qt.Key_Escape) {
                    if (big) closeBig(); else if (picks) Sd.clearPicked(); else LauncherState.closeAll();
                } else if (ctrl && event.key === Qt.Key_Z) Sd.undo();
                else if (!Sd.items.length) event.accepted = false;
                else if (event.key === Qt.Key_Delete) { if (!event.isAutoRepeat) del(); }
                else if (event.key === Qt.Key_F) fav(big ? bigAt : current);
                else if (event.key === Qt.Key_R) Sd.rotate(target(), shift ? "left" : "right");
                else if (big) {
                    if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_PageUp) step(-1);
                    else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_PageDown) step(1);
                    else if (event.key === Qt.Key_Home) step(-Sd.items.length);
                    else if (event.key === Qt.Key_End) step(Sd.items.length);
                    else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (shown && shown.video) Sd.play(shown); else if (event.key === Qt.Key_Space) Sd.pick([big], Sd.picked[big] !== true); else closeBig();
                    } else event.accepted = false;
                }
                else if (ctrl && event.key === Qt.Key_A) Sd.pickAll();
                else if (event.key === Qt.Key_Left) move(-1);
                else if (event.key === Qt.Key_Right) move(1);
                else if (event.key === Qt.Key_Up) moveRow(-1);
                else if (event.key === Qt.Key_Down) moveRow(1);
                else if (event.key === Qt.Key_PageDown) for (let i = 0; i < 4; i++) moveRow(1);
                else if (event.key === Qt.Key_PageUp) for (let i = 0; i < 4; i++) moveRow(-1);
                else if (event.key === Qt.Key_Home) move(-Sd.items.length);
                else if (event.key === Qt.Key_End) move(Sd.items.length);
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) open(current);
                else if (event.key === Qt.Key_Space) { keys = true; click(current, shift ? Qt.ShiftModifier : Qt.ControlModifier); }
                else event.accepted = false;
            }

            // ── tabs ──
            Item {
                id: tabs
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 4 }
                height: 32
                ListView {
                    anchors.fill: parent
                    orientation: ListView.Horizontal
                    spacing: 8; clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: {
                        const t = [{ id: "library", text: Skin.sdText("tabLibrary") + " · " + Sd.all.length }];
                        if (Sd.cardItems.length) t.push({ id: "card", text: Skin.sdText("tabCard") + " · " + Sd.cardItems.length });
                        t.push({ id: "fav", text: "★ " + Skin.sdText("tabFav") + " · " + Sd.starred });
                        return t.concat(Sd.albums.map(a => ({ id: "album:" + a, text: a })));
                    }
                    delegate: SmallButton {
                        required property var modelData
                        text: modelData.text; active: Sd.view === modelData.id
                        onClicked: frame.show(modelData.id)
                    }
                }
            }

            // nothing to show
            Column {
                visible: Sd.items.length === 0
                anchors.centerIn: parent
                spacing: 12
                readonly property bool noFav: Sd.view === "fav" && Sd.all.length > 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Sd.error ? Skin.sdText("unreadable") : Sd.loading && !Sd.loaded ? Skin.sdText("reading") : parent.noFav ? Skin.sdText("noFav") : Skin.sdText("none")
                    color: Theme.text; font.family: Style.fonts.display; font.pixelSize: 18; font.letterSpacing: 3 * Style.tracking
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, frame.width - 120); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
                    text: Sd.error || (Sd.loading && !Sd.loaded ? "" : parent.noFav ? Skin.sdText("noFavHint") : Skin.sdText("noneHint"))
                    visible: text !== ""; textFormat: Text.PlainText
                    color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 12
                }
            }

            // ── the grid ──
            ListView {
                id: list
                visible: !frame.big
                anchors { top: tabs.bottom; topMargin: 8; left: parent.left; right: parent.right; rightMargin: 12; bottom: foot.top; bottomMargin: 10 }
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
                        id: day
                        visible: !row.modelData.n
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                        text: row.modelData.n ? "" : frame.dateText(row.modelData.date)
                        color: dayMa.containsMouse ? Theme.text : Theme.primary; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking
                        MouseArea {                      // a day at once
                            id: dayMa
                            anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const k = Sd.items.slice(row.modelData.start, row.modelData.start + row.modelData.count).map(x => x.key);
                                Sd.pick(k, !k.every(x => Sd.picked[x] === true));
                            }
                        }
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
                visible: list.visible && list.contentHeight > list.height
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
                readonly property bool picked: Sd.picked[m.key] === true
                readonly property bool hover: ma.containsMouse || starMa.containsMouse || boxMa.containsMouse
                readonly property string thumb: Sd.thumbs[m.key] || ""
                width: frame.cellW; height: frame.cellW * 0.75
                color: Theme.d(0.9)
                border.width: picked ? 2 : 1
                radius: Style.round; border.color: picked ? Theme.secondary : hover || (frame.keys && frame.current === at) ? Theme.primary : Theme.p(0.18)

                Image {
                    anchors.fill: parent; anchors.margins: 2
                    source: c.m.key ? Sd.thumbSource(c.m) : ""
                    asynchronous: true; retainWhileLoading: true
                    fillMode: Image.PreserveAspectFit
                    opacity: c.picked ? 0.75 : 1
                }
                Text {
                    visible: c.thumb === "" || c.thumb === "none"
                    anchors.centerIn: parent
                    width: parent.width - 16; elide: Text.ElideMiddle; horizontalAlignment: Text.AlignHCenter
                    text: c.m.name
                    color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 10
                }
                Tag { visible: c.m.video === true; anchors { left: parent.left; bottom: parent.bottom; margins: 6 } text: "▶ " + Skin.sdText("video") }
                Tag { visible: c.m.raw === true; anchors { left: parent.left; bottom: parent.bottom; margins: 6 } text: "RAW" }
                Tag {
                    anchors { right: parent.right; bottom: parent.bottom; margins: 6 }
                    visible: Sd.sent[c.m.key] === true || c.m.local === false
                    readonly property string where: Skin.sdText(c.m.deleted === true ? "wasDeleted" : "cardOnly")
                    text: Sd.sent[c.m.key] === true ? "✓ " + Skin.sdText("wasSent") : where
                }
                MouseArea {
                    id: ma
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => frame.click(c.at, mouse.modifiers)
                }
                Text {
                    visible: c.starred || c.hover
                    x: 8; y: 4
                    text: c.starred ? "★" : "☆"
                    color: starMa.containsMouse ? Theme.text : Theme.secondary
                    style: Text.Outline; styleColor: Theme.d(0.9)
                    font.family: Style.fonts.glyph; font.pixelSize: 20
                    MouseArea { id: starMa; anchors.fill: parent; anchors.margins: -8; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: frame.fav(c.at) }
                }
                Rectangle {
                    visible: c.picked || c.hover || frame.picks > 0
                    anchors { right: parent.right; top: parent.top; margins: 8 }
                    width: 18; height: 18
                    color: c.picked ? Theme.secondary : Theme.d(0.75)
                    radius: Style.round; border.color: boxMa.containsMouse || c.picked ? Theme.secondary : Theme.p(0.7)
                    Text { visible: c.picked; anchors.centerIn: parent; text: "✓"; color: Theme.d(1); font.family: Style.fonts.glyph; font.pixelSize: 13; font.bold: true }
                    MouseArea {
                        id: boxMa
                        anchors.fill: parent; anchors.margins: -8; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => frame.click(c.at, mouse.modifiers & Qt.ShiftModifier ? Qt.ShiftModifier : Qt.ControlModifier)
                    }
                }
                // a sharp thumbnail once the cell has stayed on screen for a moment (not while scrolling past)
                Timer { interval: 180; running: c.m.key !== "" && c.thumb !== "full" && c.thumb !== "none"; onTriggered: Sd.want(c.m.key) }
            }
            component Tag: Rectangle {
                property alias text: tagText.text
                width: tagText.implicitWidth + 10; height: 16
                color: Theme.d(0.85)
                Text { id: tagText; anchors.centerIn: parent; color: Theme.textSoft; font.family: Style.fonts.label; font.pixelSize: 9; font.letterSpacing: 1 * Style.tracking }
            }

            // ── one photo, large ──
            Item {
                id: single
                visible: frame.big !== "" && !!frame.shown
                anchors.fill: list; anchors.rightMargin: -12
                readonly property var m: frame.shown || ({ key: "", name: "", taken: "", path: "" })
                readonly property size fit: Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round(height * Screen.devicePixelRatio))
                MouseArea { anchors.fill: parent; onWheel: wheel => frame.step(wheel.angleDelta.y > 0 ? -1 : 1) }
                Image {                                  // its thumbnail until it's read
                    anchors.fill: parent
                    visible: photo.status !== Image.Ready
                    source: single.visible ? Sd.thumbSource(single.m) : ""
                    asynchronous: true; fillMode: Image.PreserveAspectFit
                }
                Image {
                    id: photo
                    objectName: "photo"
                    anchors.fill: parent
                    source: single.visible ? Sd.fullSource(single.m) : ""
                    sourceSize: single.fit
                    asynchronous: true; autoTransform: true; fillMode: Image.PreserveAspectFit
                }
                Repeater {                               // its neighbours, so the arrows are instant
                    model: single.visible ? [1, -1] : []
                    Image {
                        required property int modelData
                        visible: false
                        source: photo.status === Image.Ready || single.m.video ? Sd.fullSource(Sd.items[frame.bigAt + modelData]) : ""
                        sourceSize: single.fit; asynchronous: true; autoTransform: true; fillMode: Image.PreserveAspectFit
                    }
                }
                Timer { interval: 100; running: single.visible && !!single.m.video && (Sd.thumbs[single.m.key] || "") !== "full"; onTriggered: Sd.want(single.m.key) }
                SmallButton { visible: single.m.video === true; anchors.centerIn: parent; text: "▶  " + Skin.sdText("play"); onClicked: Sd.play(single.m) }
                Text {
                    visible: photo.status === Image.Error
                    anchors.centerIn: parent; text: single.m.name; color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 13
                }
                SdArrow { anchors.left: parent.left; text: "‹"; visible: frame.bigAt > 0; onClicked: frame.step(-1) }
                SdArrow { anchors.right: parent.right; text: "›"; visible: frame.bigAt < Sd.items.length - 1; onClicked: frame.step(1) }
                Rectangle {
                    anchors { left: parent.left; bottom: parent.bottom; margins: 8 }
                    width: about.implicitWidth + 20; height: 26; color: Theme.d(0.85)
                    Text {
                        id: about
                        anchors.centerIn: parent; textFormat: Text.PlainText
                        text: single.m.name + "  ·  " + (single.m.taken || "").slice(0, 16) + (single.m.album ? "  ·  " + single.m.album : "") + "  ·  " + (frame.bigAt + 1) + " / " + Sd.items.length
                              + (Sd.sent[single.m.key] === true ? "  ·  ✓ " + Skin.sdText("wasSent") : "") + (single.m.local === false ? "  ·  " + Skin.sdText(single.m.deleted === true ? "wasDeleted" : "cardOnly") : "")
                        color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 12
                    }
                }
            }
            // ── status, progress, buttons ──
            Item {
                id: foot
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 74
                readonly property bool bad: Sd.jobText ? Sd.job.state === "failed" : Sd.note ? Sd.noteBad : Sd.error !== "" || Sd.backupBad

                Text {
                    anchors.left: parent.left; anchors.right: second.left; anchors.rightMargin: 20
                    elide: Text.ElideRight; textFormat: Text.PlainText
                    text: Sd.jobText || Sd.note || Sd.error || Sd.backupText || (Sd.thumbsPaused ? Skin.sdText("paused") : "")
                          || Skin.sdText(frame.big ? "hintBig" : "hint")
                    color: foot.bad ? "#ff5f5f" : Sd.jobText || Sd.note || Sd.backupText ? Theme.text : Theme.faint
                    font.family: Style.fonts.body; font.pixelSize: 12
                }
                Text {                                   // a send in the line above: the backup beside it; else the keys
                    id: second
                    anchors.right: parent.right
                    text: Sd.backingUp && (Sd.jobText || Sd.note) ? Sd.backupText : Sd.jobText || Sd.note || Sd.error || Sd.backupText ? Skin.sdText(frame.big ? "hintBig" : "hint") : ""
                    color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11; textFormat: Text.PlainText
                }
                HoloBar {
                    visible: Sd.sending || Sd.backingUp
                    anchors.left: parent.left; anchors.right: parent.right
                    y: 20; height: 10
                    value: Sd.sending ? Sd.progress : Sd.backupProgress
                }
                // the large photo's
                Row {
                    visible: single.visible
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    spacing: 10
                    SmallButton { visible: Sd.undoable > 0; text: Skin.sdText("undo"); onClicked: Sd.undo() }
                    SmallButton { visible: frame.gone.length > 0; text: Skin.sdText("bringBack"); onClicked: Sd.bringBack(frame.gone) }
                    SmallButton { text: Skin.sdText(Sd.view === "fav" ? "delPhoto" : "del"); opacity: frame.deletable ? 1 : 0.4; onClicked: frame.del() }
                    SmallButton { text: Skin.sdText("left"); onClicked: Sd.rotate([frame.big], "left") }
                    SmallButton { text: Skin.sdText("right"); onClicked: Sd.rotate([frame.big], "right") }
                    SmallButton { readonly property bool on: Sd.stars[frame.big] === true; text: Skin.sdText(on ? "favOn" : "favOff"); active: on; onClicked: frame.fav(frame.bigAt) }
                    SmallButton { visible: !Sd.sending; text: Skin.sdText("sendPicked"); onClicked: Sd.send([frame.big]) }
                    SmallButton { visible: Sd.sending; text: Skin.sdText("cancel"); onClicked: Sd.cancel() }
                    SmallButton { text: Skin.sdText("close"); onClicked: frame.closeBig() }
                }
                // the selection's
                Text {
                    visible: !single.visible && frame.picks > 0
                    anchors.left: parent.left; anchors.verticalCenter: forPicks.verticalCenter
                    text: Skin.sdText("selected", { n: frame.picks }); color: Theme.secondary; font.family: Style.fonts.label; font.pixelSize: 13; font.letterSpacing: 2 * Style.tracking
                }
                Row {
                    id: forPicks
                    visible: !single.visible && frame.picks > 0
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    spacing: 8
                    SmallButton { text: Skin.sdText("all"); onClicked: Sd.pickAll() }
                    SmallButton { text: Skin.sdText("clear"); onClicked: Sd.clearPicked() }
                    SmallButton { visible: frame.gone.length > 0; text: Skin.sdText("bringBack"); onClicked: Sd.bringBack(frame.gone) }
                    SmallButton { text: Skin.sdText(Sd.view === "fav" ? "delPhoto" : "del"); opacity: frame.deletable ? 1 : 0.4; onClicked: frame.del() }
                    SmallButton { text: Skin.sdText("left"); onClicked: Sd.rotate(Sd.pickedKeys, "left") }
                    SmallButton { text: Skin.sdText("right"); onClicked: Sd.rotate(Sd.pickedKeys, "right") }
                    SmallButton { text: Skin.sdText("fav"); onClicked: Sd.star(Sd.pickedKeys, true) }
                    SmallButton { text: Skin.sdText("unfav"); onClicked: Sd.star(Sd.pickedKeys, false) }
                    SmallButton { text: Skin.sdText("move"); onClicked: frame.ask = "move" }
                    SmallButton { text: Skin.sdText("copy"); onClicked: frame.ask = "copy" }
                    SmallButton { visible: !Sd.sending; text: Skin.sdText("sendPicked") + " · " + frame.picks; active: true; onClicked: Sd.send(Sd.pickedKeys) }
                    SmallButton { visible: Sd.sending; text: Skin.sdText("cancel"); onClicked: Sd.cancel() }
                }
                // everything else
                Row {
                    visible: !single.visible && frame.picks === 0
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    spacing: 10
                    SmallButton { text: Skin.sdText(Sd.autoBackup ? "backupOn" : "backupOff"); active: Sd.autoBackup; onClicked: Sd.setBackup(!Sd.autoBackup) }
                    SmallButton {
                        visible: !!Sd.card && !!Sd.card.mount && Sd.notBackedUp > 0 && !Sd.backingUp && (!Sd.autoBackup || Sd.backupBad)
                        text: Skin.sdText(Sd.backupBad ? "retry" : "backupNow"); onClicked: Sd.runBackup()
                    }
                    SmallButton { text: Skin.sdText("folder"); onClicked: Sd.openFolder(Sd.view === "fav" ? "Favorites" : Sd.view.indexOf("album:") === 0 ? Sd.view.slice(6) : "") }
                }
                Row {
                    visible: !single.visible && frame.picks === 0
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    spacing: 10
                    SmallButton { visible: Sd.undoable > 0; text: Skin.sdText("undo"); onClicked: Sd.undo() }
                    SmallButton { visible: Sd.items.length > 0; text: Skin.sdText("all"); onClicked: Sd.pickAll() }
                    SmallButton {
                        id: ej
                        property bool armed: false       // a backup runs: a second click stops it
                        visible: !!Sd.card && !Sd.sending
                        text: Skin.sdText(!Sd.card || !Sd.card.mount ? "again" : armed && Sd.backingUp ? "ejectAnyway" : "eject"); active: armed && Sd.backingUp
                        onClicked: {
                            if (!Sd.card.mount) Sd.readAgain();
                            else if (Sd.backingUp && !armed) { armed = true; disarm.restart(); }
                            else { Sd.eject(armed); armed = false; }
                        }
                        Timer { id: disarm; interval: 4000; onTriggered: ej.armed = false }
                    }
                    SmallButton { visible: Sd.sending; text: Skin.sdText("cancel"); onClicked: Sd.cancel() }
                    SmallButton {
                        visible: !Sd.sending
                        text: Skin.sdText("send") + (Sd.unsent ? " · " + Sd.unsent : "")
                        opacity: Sd.unsent ? 1 : 0.4
                        onClicked: Sd.send()
                    }
                }
            }

            // ── delete several? ──
            Rectangle {
                visible: frame.ask === "delete"
                anchors.fill: parent
                color: Theme.back(0.7)
                MouseArea { anchors.fill: parent; onClicked: frame.ask = "" }
                HudFrame {
                    id: sure
                    anchors.centerIn: parent
                    width: 520; height: 150
                    fill: 0.97
                    title: Skin.sdText("delTitle", { n: frame.deletable })
                    function yes() { frame.ask = ""; Sd.del(Sd.pickedKeys); }
                    MouseArea { anchors.fill: parent }
                    Text {
                        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 8 }
                        wrapMode: Text.Wrap; text: Skin.sdText("delHint")
                        color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 12
                    }
                    Row {
                        anchors { right: parent.right; bottom: parent.bottom }
                        spacing: 10
                        SmallButton { text: Skin.sdText("back"); onClicked: frame.ask = "" }
                        SmallButton { text: Skin.sdText("del") + " · " + frame.deletable; active: true; onClicked: sure.yes() }
                    }
                }
            }

            // ── which folder ──
            Rectangle {
                visible: frame.ask === "move" || frame.ask === "copy"
                anchors.fill: parent
                color: Theme.back(0.7)
                MouseArea { anchors.fill: parent; onClicked: question.close() }
                HudFrame {
                    id: question
                    anchors.centerIn: parent
                    width: 520; height: Math.min(parent.height - 40, 132 + Math.min(250, names.implicitHeight))
                    fill: 0.97
                    title: Skin.sdText(frame.ask === "copy" ? "copyTitle" : "moveTitle", { n: frame.picks })
                    function close() { frame.ask = ""; frame.forceActiveFocus(); }
                    function go(name) {
                        if (!name.trim()) return;
                        if (frame.ask === "copy") Sd.copy(Sd.pickedKeys, name.trim()); else Sd.move(Sd.pickedKeys, name.trim());
                        close();
                    }
                    Connections { target: frame; function onAskChanged() { if (frame.ask === "move" || frame.ask === "copy") { folderName.text = ""; folderName.focusInput(); } } }
                    MouseArea { anchors.fill: parent }
                    HudInput {
                        id: folderName
                        anchors { left: parent.left; right: ok.left; rightMargin: 10; top: parent.top; topMargin: 6 }
                        placeholder: Skin.sdText("album")
                        onAccepted: question.go(text)
                        onCancelled: question.close()
                    }
                    SmallButton { id: ok; anchors { right: no.left; rightMargin: 10; top: folderName.top } text: Skin.sdText("go"); onClicked: question.go(folderName.text) }
                    SmallButton { id: no; anchors { right: parent.right; top: folderName.top } text: Skin.sdText("back"); onClicked: question.close() }
                    Flickable {
                        anchors { left: parent.left; right: parent.right; top: folderName.bottom; topMargin: 12; bottom: parent.bottom }
                        contentHeight: names.implicitHeight; clip: true
                        Flow {
                            id: names
                            width: parent.width; spacing: 8
                            Repeater {
                                model: Sd.albums
                                SmallButton { required property string modelData; text: modelData; onClicked: question.go(modelData) }
                            }
                        }
                    }
                }
            }
        }
    }
}
