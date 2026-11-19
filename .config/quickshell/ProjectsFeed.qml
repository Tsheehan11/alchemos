pragma Singleton
// His project tracker (a Google Sheet) for the projects widget, read only from the cache
// ~/.cache/alchemos/projects.json, which `alchemos-projects refresh` (~/.config/orrin/mcp/projects.py) writes.
// The HUD never reads the sheet itself. Refresh: every 15 min while docked and not in battery saver (Orrin's
// project_status reads the same cache, so this runs with or without a widget up), once on start / dock /
// saver off when the cache is older than that, and on demand (refresh(): double-click the widget).
// A failed refresh keeps the last good data; `stale` says so.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    readonly property string home: Quickshell.env("HOME")
    readonly property int everyMs: 15 * 60 * 1000
    readonly property int staleMs: 45 * 60 * 1000

    property var data: ({})
    readonly property bool loaded: (data.version || 0) > 0
    readonly property var projects: data.projects || []
    readonly property var active: projects.filter(p => (p.status || "").toLowerCase() === "in progress")
    readonly property var counts: data.counts || ({ in_progress: 0, on_hold: 0, done: 0 })
    readonly property var nextMilestone: data.next_milestone || null
    readonly property string url: data.url || ""
    readonly property real fetched: (data.fetched || 0) * 1000
    readonly property bool auto: OrrinState.docked && !PowerMode.saver
    readonly property bool busy: job.running
    // stale: the last refresh failed, or (while it should be refreshing) the data is old
    readonly property bool stale: loaded && (data.ok === false || (auto && fetched > 0 && now - fetched > staleMs))
    readonly property string problem: data.ok === false ? (data.error || "") : ""

    // day-resolution clock for days left / idle (ticks only while a projects widget is up)
    property real now: Date.now()
    readonly property bool shown: Widgets.items.some(i => i.type === "projects")
    Timer { interval: 60000; repeat: true; running: root.shown; onTriggered: root.now = Date.now() }
    onShownChanged: if (shown) now = Date.now()

    // ISO date → whole days from today (negative = past), or null
    function daysTo(iso) {
        if (!iso) return null;
        const p = String(iso).split("-").map(Number);
        const d = new Date(p[0], p[1] - 1, p[2]);
        const t = new Date(now); t.setHours(0, 0, 0, 0);
        return Math.round((d.getTime() - t.getTime()) / 86400000);
    }

    FileView {
        id: file
        path: root.home + "/.cache/alchemos/projects.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.data = JSON.parse(text()); } catch (e) {} }
    }

    Process {
        id: job
        command: ["setpriv", "--no-new-privs", root.home + "/.local/bin/alchemos-projects", "refresh", "-q"]
        onExited: file.reload()
    }
    function refresh() { if (!job.running) job.running = true; }
    function refreshIfOld() { if (auto && Date.now() - fetched > everyMs) refresh(); }

    Timer { interval: root.everyMs; repeat: true; running: root.auto; onTriggered: root.refresh() }
    Timer { id: startup; interval: 20000; running: true; onTriggered: root.refreshIfOld() }   // let the session settle
    onAutoChanged: if (auto && !startup.running) refreshIfOld()

    function openUrl(u) {
        if (/^https?:\/\/[^\s"'<>]+$/.test(u || "")) Quickshell.execDetached(["zen-browser", u]);
    }
}
