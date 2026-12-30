pragma Singleton
// Photos from the camera's SD card to the iPhone: the HUD's side of alchemos-sd (~/.config/alchemos-sd), which does
// the work: finds and mounts the card (read-only, always), lists it, makes thumbnails, sends over the LAN.
// Here: `alchemos-sd watch` for cards coming and going, the "card detected" notification, the favourites (stars),
// a send's progress and the picker's data (SdPicker.qml). The wording is the skin's text.sd.
//   qs ipc call sd open | close | send | eject | status     (send: the starred ones, to the saved phone)
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var card: null                 // { device, label, size, mount, read_only }
    property string phone: ""               // the saved phone's name
    property bool copy: true                // sent favourites also go to ~/Pictures/Camera/<date>/
    property var items: []                  // alchemos-sd list --json, newest first
    property var stars: ({})                // key → true
    property var sent: ({})
    property var thumbs: ({})               // key → "quick" | "full" | "none"
    property bool loading: false
    property bool thumbsPaused: false       // battery below 20 %
    property string error: ""
    property string ejected: ""             // the device we let go: not mounted again by itself
    property var job: ({ state: "" })       // looking | waiting | sending | copying | done | failed
    readonly property bool sending: sendProc.running || job.state === "saving"
    readonly property int starred: Object.keys(stars).length
    readonly property int videos: items.filter(m => m.video).length
    readonly property int pictures: items.length - videos
    readonly property real progress: job.state === "sending" && job.total > 0 ? job.sent / job.total : job.state === "copying" ? 1 : 0
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/alchemos/sd-thumbs/"

    // "922 photos · 12 videos"
    readonly property string countText: {
        const out = [];
        if (pictures || !videos) out.push(pictures + (pictures === 1 ? " photo" : " photos"));
        if (videos) out.push(videos + (videos === 1 ? " video" : " videos"));
        return out.join(" · ");
    }
    // the control center tile's second line
    readonly property string tileText: sending ? Skin.sdText("tileSending", { p: Math.round(progress * 100) })
        : ejected ? Skin.sdText("ejected") : !card ? Skin.sdText("tileNone")
        : starred ? Skin.sdText("tileStars", { n: starred }) : countText
    // the picker's status line
    readonly property string jobText: {
        const j = job, w = Skin.sdText;
        switch (j.state) {
        case "saving": case "looking": return w("looking", { phone: phone });
        case "waiting": return w("waiting", { phone: phone });
        case "sending": return w("sending", { done: j.done, n: j.count, mb: Math.round(j.sent / 1e6), of: Math.round(j.total / 1e6) });
        case "copying": return w("copying");
        case "done": return w("sent", { n: j.count, phone: j.to }) + (j.missed ? " · " + w("missed", { n: j.missed }) : "")
                          + (j.copied ? " · " + w("kept", { n: j.copied }) : "") + (j.copyError ? " · " + w("notKept") : "");
        case "failed": return w("failed") + " · " + j.error;
        }
        return "";
    }

    function thumbSource(m) {
        const t = thumbs[m.key];
        return t === "full" ? "file://" + cacheDir + m.key + ".jpg" : t === "quick" ? "file://" + cacheDir + m.key + ".q.jpg" : "";
    }

    // ── alchemos-sd, one command after another (a star written before the send that reads it) ──
    property var queue: []
    function cli(args, then) { queue = queue.concat([{ args: args, then: then }]); step(); }
    function step() {
        if (cliProc.running || !queue.length) return;
        cliProc.job = queue[0]; queue = queue.slice(1);
        cliProc.command = ["alchemos-sd"].concat(cliProc.job.args);
        cliProc.running = true;
    }
    Process {
        id: cliProc
        property var job: null
        stdout: StdioCollector { id: cliOut }
        stderr: StdioCollector { id: cliErr }
        onExited: code => {
            const j = job;
            job = null;
            if (j && j.then) j.then(code === 0, cliOut.text, cliErr.text.trim().replace(/^alchemos-sd: /, ""));
            Qt.callLater(root.step);
        }
    }

    // ── cards ──
    Process {
        id: watch
        running: true
        command: ["alchemos-sd", "watch"]
        stdout: SplitParser { onRead: line => { try { root.take(JSON.parse(line)); } catch (e) { console.warn("sd: " + e); } } }
        onExited: watchAgain.start()
    }
    Timer { id: watchAgain; interval: 10000; onTriggered: watch.running = true }

    function take(st) {
        const c = st.cards.find(x => x.mount && x.read_only) || st.cards[0] || null;
        const was = card;
        phone = st.target ? st.target.alias : "";
        copy = st.copy;
        card = c;
        if (ejected && !st.cards.some(x => x.device === ejected)) ejected = "";
        if (st.inserted) ejected = "";
        if (!c || (was && was.device !== c.device)) clear();
        if (c && c.mount && c.read_only && (st.inserted || !items.length)) load(st.inserted ? true : false);
    }
    function clear() { thumbProc.ready = false; thumbProc.running = false; asked = {}; items = []; stars = {}; sent = {}; thumbs = {}; pending = {}; error = ""; }

    // what's on the card (mounts it if it isn't); announce: a card just went in
    function load(announce) {
        if (loading) return;
        loading = true; error = "";
        cli(["list", "--json"], (ok, out, err) => {
            loading = false;
            let l = null;
            try { l = JSON.parse(out); } catch (e) {}
            if (!ok || !Array.isArray(l)) { error = err || "alchemos-sd gave no answer"; return; }
            const st = {}, se = {}, th = {};
            for (const m of l) { if (m.star) st[m.key] = true; if (m.sent) se[m.key] = true; if (m.thumb) th[m.key] = m.thumb; }
            ejected = "";
            stars = st; sent = se; thumbs = th; items = l;
            if (l.length) runThumbs();
            if (announce && l.length) notify.show();
        });
    }
    function refresh(then) {
        cli(["status", "--json"], (ok, out) => { if (ok) try { take(JSON.parse(out)); } catch (e) {} if (then) then(); });
    }

    Process {
        id: notify
        function show() {
            running = false;
            command = ["notify-send", "-a", "AlchemOS", "-i", "media-flash-sd-mmc", "-t", "15000", "-A", "default=" + Skin.sdText("open"),
                       "-A", "open=" + Skin.sdText("open"), Skin.sdText("found"), root.countText];
            running = true;
        }
        stdout: StdioCollector { onStreamFinished: if (text.trim() !== "") root.openPicker() }
    }

    // ── thumbnails: the camera's small ones for everything as soon as a card is in; while the picker is open, sharp
    // ones for the cells on screen (want) ──
    Process {
        id: thumbProc
        command: ["alchemos-sd", "thumbs", "--serve"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                let d;
                try { d = JSON.parse(line); } catch (e) { return; }
                if (d.paused !== undefined) root.thumbsPaused = d.paused;
                else { root.fresh[d.key] = d.thumb; if (!freshTimer.running) freshTimer.start(); }
            }
        }
        property bool ready: false              // started, and not being replaced: it takes keys
        onStarted: {
            if (!LauncherState.sdOpen) { stdinEnabled = false; return; }
            ready = true;                       // what the cells asked for while it was starting (or another one was ending)
            for (const k in root.asked) if (root.thumbs[k] !== "full" && root.thumbs[k] !== "none") write(k + "\n");
        }
        // 1: the one before it still held the lock
        onExited: code => { ready = false; root.thumbsPaused = false; if (code === 1 && root.items.length && root.thumbTries++ < 5) thumbRetry.start(); }
    }
    property int thumbTries: 0
    property var fresh: ({})
    property var asked: ({})
    Timer { id: thumbRetry; interval: 700; onTriggered: root.startThumbs() }
    Timer {                                     // many arrive at once: into `thumbs` a few times a second
        id: freshTimer; interval: 200
        onTriggered: {
            const t = Object.assign({}, root.thumbs);
            for (const k in root.fresh) if (!(root.fresh[k] === "none" && t[k])) t[k] = root.fresh[k];
            root.fresh = {};
            root.thumbs = t;
        }
    }
    function runThumbs() { thumbTries = 0; thumbProc.ready = false; thumbProc.running = false; startThumbs(); }
    function startThumbs() {
        if (thumbProc.running) { thumbRetry.start(); return; }
        if (!card || !items.length || ejected) return;
        thumbProc.stdinEnabled = true;
        thumbProc.running = true;
    }
    function want(key) {
        if (asked[key]) return;
        asked[key] = true;
        if (thumbProc.ready) thumbProc.write(key + "\n");
    }
    Connections {
        target: LauncherState
        function onSdOpenChanged() {
            root.asked = {};
            if (LauncherState.sdOpen) root.runThumbs();
            else { thumbProc.ready = false; thumbProc.stdinEnabled = false; if (!root.sending) root.job = { state: "" }; }     // it finishes the small ones, then ends
        }
    }

    // ── favourites ──
    property var pending: ({})                   // key → on, not written yet
    function star(keys, on) {
        const s = Object.assign({}, stars), p = Object.assign({}, pending);
        for (const k of keys) { if (on) s[k] = true; else delete s[k]; p[k] = on; }
        stars = s; pending = p;
        if (!sending) job = { state: "" };
        starTimer.restart();
    }
    Timer { id: starTimer; interval: 400; onTriggered: root.writeStars() }
    function writeStars() {
        starTimer.stop();
        const on = Object.keys(pending).filter(k => pending[k]), off = Object.keys(pending).filter(k => !pending[k]);
        pending = {};
        if (on.length) cli(["star"].concat(on));
        if (off.length) cli(["unstar"].concat(off));
    }
    function setCopy(on) { copy = on; cli(["copy", on ? "on" : "off"]); }

    // ── sending ──
    function send() {
        if (sending) return "already sending";
        if (!card || !items.length) return "no card";
        if (!phone) { job = { state: "failed", error: Skin.sdText("noPhone") }; return "no phone saved"; }
        if (!starred) return "nothing starred";
        job = { state: "saving" };
        writeStars();
        cli(["copy"], () => { sendProc.running = true; });       // after the stars are written
        return "";
    }
    function cancel() { sendProc.running = false; }
    Process {
        id: sendProc
        command: ["alchemos-sd", "send", "--starred", "--json"]
        property bool ended: false
        onStarted: ended = false
        stdout: SplitParser {
            onRead: line => {
                let d;
                try { d = JSON.parse(line); } catch (e) { return; }
                if (d.state === "done" || d.state === "failed") { sendProc.ended = true; root.finish(d); } else root.job = d;
            }
        }
        onExited: if (!ended) root.finish({ state: "failed", error: Skin.sdText("stopped") })
    }
    function finish(d) {
        job = d;
        if (d.state === "done") {
            const s = Object.assign({}, stars), t = Object.assign({}, sent);
            for (const k of d.keys || []) { delete s[k]; t[k] = true; }
            stars = s; sent = t;
        }
        if (!LauncherState.sdOpen && !Notifications.dnd)
            OsdState.note(Skin.sdText("tile"), jobText);
    }

    // ── the picker, eject ──
    function openPicker() {
        LauncherState.openSd();
        if (!items.length) refresh(() => { if (card && !items.length && !ejected) load(false); });
    }
    function eject() {
        if (sending) return "still sending";
        if (!card) return "no card";
        if (!card.mount) return "";
        const dev = card.device;
        writeStars();
        thumbProc.running = false;
        cli(["unmount", dev], (ok, out, err) => {
            if (ok) { clear(); ejected = dev; refresh(); }
            else error = err;
        });
        return "";
    }

    function reply(why, extra) { return JSON.stringify(Object.assign(why ? { ok: false, error: why } : { ok: true }, extra || {})); }
    IpcHandler {
        target: "sd"
        function open(): string { root.openPicker(); return root.reply("") }
        function close(): string { LauncherState.sdOpen = false; return root.reply("") }
        function send(): string { const n = root.starred; return root.reply(root.send(), { count: n, phone: root.phone }) }
        function eject(): string { return root.reply(root.eject()) }
        function status(): string {
            return root.reply("", { card: root.card ? root.card.device : "", mounted: !!(root.card && root.card.mount), photos: root.pictures, videos: root.videos,
                                    starred: root.starred, phone: root.phone, sending: root.sending, job: root.job.state, error: root.error || root.job.error || "" });
        }
    }
}
