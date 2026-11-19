// His project tracker: in-progress projects (Priority, then last worked on) with progress, next step, days to
// the target date, a blocker mark and "idle Nd" after two weeks untouched; the next to-do milestone underneath.
// Data: ProjectsFeed (the cache `alchemos-projects` writes; never the network). Click a row: its repo / link.
// Click the header: the sheet. Double-click: refresh now. Counts use the skin's numerals (roman in ALCHEMOS).
import QtQuick
import ".."

WidgetBody {
    id: w
    readonly property var all: ProjectsFeed.active
    readonly property int count: size === "huge" ? 10 : size === "large" ? 6 : size === "small" ? 2 : 4
    readonly property var items: all.slice(0, count)
    readonly property var c: ProjectsFeed.counts
    readonly property var ms: ProjectsFeed.nextMilestone
    readonly property int idleDays: 14
    title: "PROJECTS"
    detail: !ProjectsFeed.loaded ? "" : (ProjectsFeed.stale ? "STALE · " : "")
            + Style.numeral(c.in_progress || 0) + " ACTIVE · " + Style.numeral(c.on_hold || 0) + " HELD · "
            + Style.numeral(c.done || 0) + " DONE"

    implicitWidth: 340
    implicitHeight: col.height

    // a single click waits a moment, so a double-click (refresh) doesn't also open a link
    property string pendingUrl: ""
    property real quietUntil: 0
    Timer { id: opener; interval: 320; onTriggered: ProjectsFeed.openUrl(w.pendingUrl) }
    function clicked(p) {
        if (!p || Date.now() < quietUntil) return;
        let u = "";
        if (p.y < 0) u = ProjectsFeed.url;
        else {
            const r = rows.childAt(p.x - rows.x, p.y - rows.y - col.y);
            u = r && r.link ? r.link : "";
        }
        if (!u) return;
        pendingUrl = u;
        opener.restart();
    }
    function doubleClicked() { opener.stop(); quietUntil = Date.now() + 500; ProjectsFeed.refresh(); }

    function daysLabel(n) { return n === null ? "" : n < 0 ? (-n) + " D LATE" : n === 0 ? "TODAY" : n + " D"; }

    Column {
        id: col
        width: 340; spacing: 8

        Text {
            visible: w.all.length === 0
            width: parent.width; wrapMode: Text.WordWrap
            text: !ProjectsFeed.loaded ? (ProjectsFeed.busy ? "READING TRACKER…" : "NO TRACKER YET")
                  : ProjectsFeed.problem && !ProjectsFeed.projects.length ? ProjectsFeed.problem.toUpperCase()
                  : "NOTHING IN PROGRESS"
            color: Theme.faint; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2
        }

        Column {
            id: rows
            width: parent.width; spacing: 9
            Repeater {
                model: w.items
                delegate: Item {
                    id: row
                    required property var modelData
                    readonly property string link: modelData.link || ""
                    readonly property var daysLeft: ProjectsFeed.daysTo(modelData.target)
                    readonly property var since: ProjectsFeed.daysTo(modelData.last)
                    readonly property bool idle: since !== null && -since >= w.idleDays
                    readonly property bool blocked: (modelData.blocker || "") !== ""
                    width: 340; height: inner.height
                    Column {
                        id: inner
                        width: parent.width; spacing: 3
                        Item {
                            width: parent.width; height: name.height
                            Text {
                                id: name
                                width: parent.width - flags.width - 8; elide: Text.ElideRight
                                text: row.modelData.name + (row.link ? "  ↗" : "")
                                color: row.daysLeft !== null && row.daysLeft < 0 ? Theme.secondary : Theme.text
                                font.family: Style.fonts.body; font.pixelSize: 12
                            }
                            Row {
                                id: flags
                                anchors.right: parent.right; anchors.verticalCenter: name.verticalCenter; spacing: 8
                                Text {
                                    visible: row.idle
                                    text: "IDLE " + (-row.since) + "D"
                                    color: Theme.faint; opacity: 0.75
                                    font.family: Style.fonts.label; font.pixelSize: 9; font.letterSpacing: 1
                                }
                                Text {
                                    visible: row.daysLeft !== null
                                    text: w.daysLabel(row.daysLeft)
                                    color: row.daysLeft !== null && row.daysLeft <= 3 ? Theme.secondary : Theme.dim
                                    font.family: Style.fonts.numeric; font.pixelSize: 10; font.letterSpacing: 1
                                }
                                Text {
                                    visible: row.blocked
                                    text: "⊘"
                                    color: Theme.secondary
                                    font.family: Style.fonts.glyph; font.pixelSize: 12
                                }
                            }
                        }
                        Item {
                            width: parent.width; height: 10
                            HoloBar {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 40
                                value: row.modelData.progress === null || row.modelData.progress === undefined ? 0 : row.modelData.progress
                                color: row.blocked ? Theme.secondary : Theme.primary
                                animated: w.live
                            }
                            Text {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.progress === null || row.modelData.progress === undefined ? "—"
                                      : Math.round(row.modelData.progress * 100) + "%"
                                color: Theme.textSoft
                                font.family: Style.fonts.numeric; font.pixelSize: 10
                            }
                        }
                        Text {
                            visible: text !== ""
                            width: parent.width; elide: Text.ElideRight; maximumLineCount: 1
                            text: row.modelData.next || ""
                            color: Theme.dim; opacity: row.idle ? 0.6 : 1
                            font.family: Style.fonts.body; font.pixelSize: 10
                        }
                    }
                }
            }
        }

        Text {
            visible: w.all.length > w.count
            text: "+ " + (w.all.length - w.count) + " MORE"
            color: Theme.faint; font.family: Style.fonts.label; font.pixelSize: 9; font.letterSpacing: 2
        }

        // next to-do milestone
        Column {
            visible: !!w.ms
            width: parent.width; spacing: 3
            Rectangle { width: parent.width; height: 1; color: Theme.p(0.18) }
            Text {
                width: parent.width; elide: Text.ElideRight
                readonly property var d: w.ms ? ProjectsFeed.daysTo(w.ms.due) : null
                text: w.ms ? "NEXT ▸ " + w.ms.title + "  ·  " + w.ms.project.toUpperCase()
                             + (d !== null ? "  ·  " + w.daysLabel(d) : "") : ""
                color: d !== null && d < 0 ? Theme.secondary : Theme.textSoft
                font.family: Style.fonts.label; font.pixelSize: 10; font.letterSpacing: 1
            }
        }
    }
}
