pragma Singleton
// The Downloads sorter's face in the HUD (alchemos-sort, its service does the work and runs without the HUD):
// status for Settings → SYSTEM → DOWNLOADS and the control center tile, the batched toast ("SORTED · 3",
// ALCHEMOS "DISTILLED · 3"; the skin's text.sort), and the one-click actions.
//   qs ipc call sort status | run | pause | resume | undo | sorted <json>   (sorted: from the service)
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var st: ({})
    readonly property bool enabled: st.enabled !== false
    readonly property bool paused: st.paused === true
    readonly property bool cleanup: st.cleanup !== false
    readonly property int sortedToday: st.sortedToday || 0
    readonly property int leftovers: st.leftovers || 0
    readonly property real leftoverMb: (st.leftoverBytes || 0) / 1e6
    readonly property int leftoverDays: st.leftoverDays || 14
    readonly property int appimages: st.appimages || 0
    property bool serviceUp: false
    property var preview: null              // the dry run shown before "sort existing files now"
    property bool busy: false
    property string lastResult: ""

    function cli(args, then) {
        const p = runner.createObject(root, { command: ["alchemos-sort"].concat(args) });
        p.done.connect(out => { let d = null; try { d = JSON.parse(out); } catch (e) {} if (then) then(d, out); p.destroy(); root.refresh(); });
        p.running = true;
    }
    Component {
        id: runner
        Process {
            signal done(string out)
            stdout: StdioCollector { onStreamFinished: parent.done(text) }
        }
    }
    function refresh() { statusProc.running = true; svcProc.running = true; }
    Process {
        id: statusProc
        command: ["alchemos-sort", "status", "--json"]
        stdout: StdioCollector { onStreamFinished: { try { root.st = JSON.parse(text); } catch (e) {} } }
    }
    Process {
        id: svcProc
        command: ["systemctl", "--user", "is-active", "alchemos-sort"]
        stdout: StdioCollector { onStreamFinished: root.serviceUp = text.trim() === "active" }
    }
    Timer { interval: 300000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    function setOpt(key, value) { cli(["config", "set", key, String(value)]); }
    function setEnabled(on) {
        setOpt("enabled", on);
        Quickshell.execDetached(["systemctl", "--user", on ? "start" : "stop", "alchemos-sort"]);
    }
    function togglePause() { cli([paused ? "resume" : "pause", "--json"]); }
    function undo() { cli(["undo", "1", "--json"], d => root.lastResult = d ? d.restored + " restored" : "undo failed"); }
    function dryRun() { busy = true; cli(["dry-run", "--json"], d => { root.preview = d; root.busy = false; }); }
    function runNow() { preview = null; busy = true; cli(["run", "--json"], d => { root.busy = false; root.lastResult = d ? d.actions.length + " done" : "failed"; }); }
    function clearLeftovers() { cli(["clean-installers", "--leftovers", "--json"], d => root.lastResult = d ? d.trashed + " to the Trash" : "failed"); }
    function installAppImages() { cli(["appimages", "--install", "--json"], d => root.lastResult = d ? d.installed + " installed" : "failed"); }
    function editRules() {
        cli(["config", "init"], () => Quickshell.execDetached(["kitty", "-e", "sh", "-c", "${EDITOR:-nano} \"$HOME/.config/alchemos/sort.json\""]));
    }

    // ── the toast: at most one per 10 s; anything in between joins the next one ──
    property var held: ({ moved: 0, trashed: 0, top: "", topCount: 0, folders: 0 })
    property double lastToast: 0
    function sorted(payload) {
        let d = {};
        try { d = JSON.parse(payload); } catch (e) { return; }
        const h = Object.assign({}, held);
        h.moved += d.moved || 0; h.trashed += d.trashed || 0; h.folders = Math.max(h.folders, d.folders || 0);
        if ((d.topCount || 0) >= h.topCount) { h.top = d.top || h.top; h.topCount = d.topCount || 0; }
        held = h;
        const wait = 10000 - (Date.now() - lastToast);
        if (wait <= 0) flush(); else { toastTimer.interval = wait; toastTimer.restart(); }
        refresh();
    }
    Timer { id: toastTimer; onTriggered: root.flush() }
    function flush() {
        const h = held;
        if (!h.moved && !h.trashed) return;
        lastToast = Date.now();
        held = { moved: 0, trashed: 0, top: "", topCount: 0, folders: 0 };
        const w = Skin.sortText;
        const title = h.moved ? w("toast", { n: h.moved }) : w("trashedTitle", { n: h.trashed });
        const into = h.folders > 1 ? w("intoMany", { n: h.topCount, dest: h.top, more: h.folders - 1 }) : w("into", { dest: h.top });
        const line = h.moved ? (into + (h.trashed ? " · " + w("trashed", { n: h.trashed }) : ""))
                             : w("trashed", { n: h.trashed });
        if (!Notifications.dnd) OsdState.note(title, line);
    }

    IpcHandler {
        target: "sort"
        function status(): string { root.refresh(); return JSON.stringify(Object.assign({ service: root.serviceUp }, root.st)) }
        function run(): string { root.runNow(); return "sorting" }
        function pause(): string { if (!root.paused) root.togglePause(); return "paused" }
        function resume(): string { if (root.paused) root.togglePause(); return "resumed" }
        function undo(): string { root.undo(); return "undoing the last batch" }
        function sorted(payload: string): string { root.sorted(payload); return "ok" }
    }
}
