pragma Singleton
// Photos: the camera's SD card, the library on the computer (~/Pictures/Camera) and the iPhone. The HUD's side of
// alchemos-sd (~/.config/alchemos-sd), which does the work: mounts the card (read-only, always), backs it up, lists,
// makes thumbnails, moves, rotates, sends over the LAN.
// Here: `alchemos-sd watch` for cards coming and going, the backup it starts, the "card detected" notification,
// favourites, the selection, a send's progress and the picker's data (SdPicker.qml). The wording is the skin's text.sd.
//   qs ipc call sd open | close | send | eject | backup | status     (send: favourites not sent yet, to the saved phone)
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var card: null                 // { device, label, size, mount, read_only }
    property string phone: ""               // the saved phone's name
    property bool autoBackup: true          // a card is copied to ~/Pictures/Camera when it goes in
    property var every: []                  // the library and the card, each once
    property var going: ({})                // being deleted: out of sight at once
    readonly property var all: every.filter(m => !m.deleted && !going[m.key])         // deleted ones can still be on the card
    property var albums: []
    property int undoable: 0                // how many photos the last move took along
    property var stars: ({})                // key → true
    property var sent: ({})
    property var picked: ({})               // the selection (nothing to do with stars)
    property var thumbs: ({})               // key → "quick" | "full" | "none"
    property bool loaded: false
    property bool loading: false
    property bool thumbsPaused: false       // battery below 20 %
    property string error: ""
    property string note: ""                // the last action's result
    property bool noteBad: false
    property string ejected: ""             // the device we let go: not mounted again by itself
    property var job: ({ state: "" })       // a send: looking | waiting | sending | done | failed
    property var backup: ({ state: "" })    // backup | backedup | failed
    readonly property bool sending: sendProc.running || job.state === "saving"
    readonly property bool backingUp: backupProc.running
    readonly property real progress: job.state === "sending" && job.total > 0 ? job.sent / job.total : 0
    readonly property real backupProgress: backup.state === "backup" && backup.total > 0 ? backup.bytes / backup.total : 0
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/alchemos/sd-thumbs/"

    // ── what the picker shows: "library" (everything), "card", "fav" or "album:<folder>" ──
    property string view: "library"
    readonly property var items: view === "card" ? cardItems : view === "fav" ? every.filter(m => stars[m.key] === true)
                                 : view.indexOf("album:") === 0 ? all.filter(m => m.album === view.slice(6)) : all
    readonly property var cardItems: every.filter(m => m.card && !going[m.key])
    readonly property int notBackedUp: cardItems.filter(m => !m.local && !m.deleted).length
    readonly property bool safe: !!card && !!card.mount && cardItems.length > 0 && notBackedUp === 0 && !backingUp
    readonly property int starred: every.filter(m => stars[m.key] === true).length
    readonly property int unsent: every.filter(m => stars[m.key] === true && sent[m.key] !== true).length
    readonly property var pickedKeys: items.filter(m => picked[m.key] === true).map(m => m.key)
    function show(v) { view = v; picked = {}; note = ""; }
    signal aboutToChange()                  // the lists are replaced: the picker remembers where it was

    // "922 photos · 12 videos"
    function countOf(l) {
        const v = l.filter(m => m.video).length, p = l.length - v, out = [];
        if (p || !v) out.push(p + (p === 1 ? " photo" : " photos"));
        if (v) out.push(v + (v === 1 ? " video" : " videos"));
        return out.join(" · ");
    }
    // the picker's status line: a send, else what was just done, else the backup
    readonly property string jobText: {
        const j = job, w = Skin.sdText;
        switch (j.state) {
        case "saving": case "looking": return w("looking", { phone: phone });
        case "waiting": return w("waiting", { phone: phone });
        case "sending": return w("sending", { done: j.done, n: j.count, mb: Math.round(j.sent / 1e6), of: Math.round(j.total / 1e6) });
        case "done": return w("sent", { n: j.count, phone: j.to }) + (j.missed ? " · " + w("missed", { n: j.missed }) : "");
        case "failed": return w("failed") + " · " + j.error;
        }
        return "";
    }
    readonly property string backupText: {
        const b = backup, w = Skin.sdText;
        if (backingUp && b.paused) return w("backupPaused");
        if (backingUp) return b.count ? w("backingUp", { done: b.done, n: b.count, gb: (b.bytes / 1e9).toFixed(1), of: (b.total / 1e9).toFixed(1) }) : w("backupStart");
        if (b.state === "failed") return w("backupFailed") + " · " + b.error;
        if (b.failed && b.failed.length) return w("backupMissed", { n: b.failed.length }) + " · " + b.failed[0];
        if (ejected) return w("ejected") + " · " + w("ejectedHint");
        if (safe) return w("safe", { n: cardItems.filter(m => m.local).length });
        return card && card.mount && notBackedUp ? w("notBackedUp", { n: notBackedUp }) : "";
    }
    readonly property bool backupBad: !backingUp && (backup.state === "failed" || !!(backup.failed && backup.failed.length))

    function fileUrl(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }
    function thumbSource(m) {
        const t = thumbs[m.key];
        return t === "full" ? "file://" + cacheDir + m.pic + ".jpg" : t === "quick" ? "file://" + cacheDir + m.pic + ".q.jpg" : "";
    }
    // the picture itself; pic changes when it's turned, so a turned one is read again
    function fullSource(m) { return m && m.path && !m.video ? fileUrl(m.path) + "?" + m.pic : ""; }
    function indexOf(key) { return items.findIndex(m => m.key === key); }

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
        const was = card && card.mount ? card.device : "", now = c && c.mount && c.read_only ? c.device : "";
        phone = st.target ? st.target.alias : "";
        autoBackup = st.backup;
        card = c;
        if (ejected && (now === ejected || !st.cards.some(x => x.device === ejected))) ejected = "";
        if (now !== was) { backup = { state: "" }; if (view === "card" && !now) show("library"); }
        if (!loaded || now !== was) load(() => {
            if (now && now !== was) {
                if (st.inserted && cardItems.length) { show("card"); notify.show(); }
                if (autoBackup && notBackedUp) runBackup();
            }
        });
    }

    // everything there is; keeps the selection and what's on screen
    function load(then) {
        loading = true;
        cli(["library", "--json"], (ok, out, err) => {
            loading = false;
            let l = null;
            try { l = JSON.parse(out); } catch (e) {}
            if (!ok || !l) { error = err || "alchemos-sd gave no answer"; return; }
            const st = {}, se = {}, th = {};
            for (const m of l.items) { if (m.star) st[m.key] = true; if (m.sent) se[m.key] = true; if (m.thumb) th[m.key] = m.thumb; }
            for (const k in pending) { if (pending[k]) st[k] = true; else delete st[k]; }        // starred just now, not written yet
            error = ""; loaded = true;
            aboutToChange();
            stars = st; sent = se; thumbs = th; fresh = {}; asked = {}; albums = l.albums; undoable = l.undo;
            every = l.items;
            if (view.indexOf("album:") === 0 && albums.indexOf(view.slice(6)) < 0) { picked = {}; view = "library"; }     // the album is gone; the note stays
            runThumbs();
            if (then) then();
        });
    }
    function refresh(then) {
        cli(["status", "--json"], (ok, out) => { if (ok) try { take(JSON.parse(out)); } catch (e) {} if (then) then(); });
    }
    // after an eject, the card is still in: read it again
    function readAgain() { cli(["mount"], (ok, out, err) => { if (ok) { ejected = ""; refresh(); } else say(err, true); }); }

    Process {
        id: notify
        function show() {
            running = false;
            command = ["notify-send", "-a", "AlchemOS", "-i", "media-flash-sd-mmc", "-t", "15000", "-A", "default=" + Skin.sdText("open"),
                       "-A", "open=" + Skin.sdText("open"), Skin.sdText("found"),
                       root.countOf(root.cardItems) + (root.autoBackup && root.notBackedUp ? "\n" + Skin.sdText("foundBackup", { n: root.notBackedUp }) : "")];
            running = true;
        }
        stdout: StdioCollector { onStreamFinished: if (text.trim() !== "") root.openPicker() }
    }

    // ── backup ──
    function runBackup() {
        if (backingUp) return "already backing up";
        if (!card || !card.mount) return "no card";
        backup = { state: "" };
        backupProc.ended = false;
        backupProc.running = true;
        return "";
    }
    function setBackup(on) { autoBackup = on; cli(["backup", on ? "on" : "off"]); if (on && notBackedUp) runBackup(); }
    Process {
        id: backupProc
        command: ["alchemos-sd", "backup", "run", "--json"]
        property bool ended: false
        stdout: SplitParser {
            onRead: line => {
                let d;
                try { d = JSON.parse(line); } catch (e) { return; }
                if (d.state !== "backup") backupProc.ended = true;
                root.backup = d.paused === undefined ? d : Object.assign({}, root.backup, d);
            }
        }
        onExited: {
            if (!ended) root.backup = { state: "failed", error: Skin.sdText("stopped") };
            root.load();
            if (!LauncherState.sdOpen && !Notifications.dnd && (root.backup.new || root.backupBad)) backupNote.start();
        }
    }
    Timer { id: backupNote; interval: 1500; onTriggered: OsdState.note(Skin.sdText("toast"), root.backupText) }       // once the list is read again

    // ── thumbnails: the camera's small ones for everything as soon as the list is read; while the picker is open, sharp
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
                else if (thumbProc.current) { root.fresh[d.key] = d.thumb; if (!freshTimer.running) freshTimer.start(); }
            }
        }
        property bool ready: false              // started, and not being replaced: it takes keys
        property bool current: false            // it knows the list we show (not the one before a rotation)
        onStarted: {
            current = true;
            if (!LauncherState.sdOpen) { stdinEnabled = false; return; }
            ready = true;                       // what the cells asked for while it was starting (or another one was ending)
            for (const k in root.asked) if (root.thumbs[k] !== "full" && root.thumbs[k] !== "none") write(k + "\n");
        }
        // 1: the one before it still held the lock
        onExited: code => { ready = false; root.thumbsPaused = false; if (code === 1 && root.all.length && root.thumbTries++ < 5) thumbRetry.start(); }
    }
    property int thumbTries: 0
    property var fresh: ({})
    property var asked: ({})
    Timer { id: thumbRetry; interval: 250; onTriggered: root.startThumbs() }
    Timer {                                     // many arrive at once: into `thumbs` a few times a second
        id: freshTimer; interval: 200
        onTriggered: {
            const t = Object.assign({}, root.thumbs);
            for (const k in root.fresh) if (!(root.fresh[k] === "none" && t[k])) t[k] = root.fresh[k];
            root.fresh = {};
            root.thumbs = t;
        }
    }
    function runThumbs() { thumbTries = 0; thumbProc.ready = false; thumbProc.current = false; thumbProc.running = false; startThumbs(); }
    function startThumbs() {
        if (thumbProc.running) { thumbRetry.start(); return; }
        if (!every.length) return;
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
            if (LauncherState.sdOpen) { root.note = ""; root.load(); }          // photos may have been moved with another program
            else {                                                              // it finishes the small ones, then ends
                thumbProc.ready = false; thumbProc.stdinEnabled = false;
                root.picked = {};
                if (!root.sending) root.job = { state: "" };
            }
        }
    }

    // ── favourites ──
    property var pending: ({})                   // key → on, not written yet
    function star(keys, on) {
        const s = Object.assign({}, stars), p = Object.assign({}, pending);
        for (const k of keys) { if (on) s[k] = true; else delete s[k]; p[k] = on; }
        aboutToChange();
        stars = s; pending = p;
        if (!sending) job = { state: "" };
        starTimer.restart();
    }
    Timer { id: starTimer; interval: 400; onTriggered: root.writeStars() }
    function writeStars() {
        starTimer.stop();
        const p = pending, write = (cmd, on) => {
            const keys = Object.keys(p).filter(k => p[k] === on);
            if (keys.length) cli([cmd].concat(keys), (ok, out, err) => {
                for (const k of keys) if (pending[k] === on) delete pending[k];       // a list read from now on has it
                if (!ok) say(err, true);
            });
        };
        write("star", true); write("unstar", false);
    }

    // ── the selection and what can be done with it ──
    function pick(keys, on) {
        const p = Object.assign({}, picked);
        for (const k of keys) { if (on) p[k] = true; else delete p[k]; }
        picked = p;
    }
    function pickAll() { pick(items.map(m => m.key), true); }
    function clearPicked() { picked = {}; }
    function say(text, bad) { note = text; noteBad = bad === true; }
    // move / copy / rotate / undo: alchemos-sd answers { count, missing (only on the card), failed }
    function change(args, word, fields, less, then) {           // less: the word for the missing ones
        if (!sending) job = { state: "" };
        say(Skin.sdText("working"));
        cli(args, (ok, out, err) => {
            let r = null;
            try { r = JSON.parse(out); } catch (e) {}
            if (!ok || !r) say(err || "alchemos-sd gave no answer", true);
            else {
                const bad = r.failed && r.failed.length ? r.failed.length : 0;
                say(Skin.sdText(word, Object.assign({ n: r.count }, fields || {})) + (r.missing ? " · " + Skin.sdText(less || "onlyCard", { n: r.missing }) : "")
                    + (bad ? " · " + Skin.sdText("cannot", { n: bad }) + " (" + r.failed[0] + ")" : ""), bad > 0);
            }
            load(then);
        });
    }
    function find(key) { return every.find(m => m.key === key); }
    // the computer's copies to the trash; the card is never written to
    function del(keys) {
        if (sending) { say(Skin.sdText("waitSend"), true); return; }
        const mine = keys.filter(k => { const m = find(k); return !!m && m.local && !going[k]; });
        if (!mine.length) { if (keys.length && !keys.every(k => going[k])) say(Skin.sdText("cardKeeps"), true); return; }
        writeStars();
        pick(keys, false);
        aboutToChange();
        const g = Object.assign({}, going);
        for (const k of mine) g[k] = true;
        going = g;
        change(["delete"].concat(mine), "deleted", {}, "onlyCard", () => {
            const left = Object.assign({}, going);
            for (const k of mine) delete left[k];
            aboutToChange();
            going = left;
        });
    }
    // deleted here, still on the card: copy them again
    function bringBack(keys) {
        if (backingUp) { say(Skin.sdText("waitBackup"), true); return; }
        if (keys.length) change(["restore"].concat(keys), "broughtBack");
    }
    function move(keys, folder) { if (keys.length) change(["move", "--", folder].concat(keys), "moved", { to: folder }); }
    function copy(keys, folder) { if (keys.length) change(["copy", "--", folder].concat(keys), "copied", { to: folder }); }
    function rotate(keys, way) { if (keys.length) change(["rotate", way].concat(keys), "turned"); }
    function undo() { if (undoable) change(["undo"], "undone", {}, "lost"); }
    function play(m) { LauncherState.closeAll(); Quickshell.execDetached(["xdg-open", m.path]); }
    function openFolder(name) {
        LauncherState.closeAll();
        Quickshell.execDetached(["dolphin", Quickshell.env("HOME") + "/Pictures/Camera" + (name ? "/" + name : "")]);
    }

    // ── sending ──
    // no keys: the favourites that weren't sent yet
    function send(keys) {
        if (sending) return "already sending";
        if (!phone) { job = { state: "failed", error: Skin.sdText("noPhone") }; return "no phone saved"; }
        if (!keys && !unsent) {
            if (starred) { job = { state: "failed", error: Skin.sdText("allSent") }; return "all sent"; }
            return "nothing starred";
        }
        if (keys && !keys.length) return "nothing selected";
        job = { state: "saving" };
        note = "";
        writeStars();
        sendProc.command = ["alchemos-sd", "send", "--json"].concat(keys ? ["--keys"].concat(keys) : ["--starred"]);
        cli(["status"], () => { sendProc.running = true; });       // after the stars are written
        return "";
    }
    function cancel() { sendProc.running = false; }
    Process {
        id: sendProc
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
            const t = Object.assign({}, sent);
            for (const k of d.keys || []) t[k] = true;
            sent = t;
            if (!d.missed) picked = {};
        }
        if (!LauncherState.sdOpen && !Notifications.dnd)
            OsdState.note(Skin.sdText("toast"), jobText);
    }

    // ── the picker, eject ──
    function openPicker() { LauncherState.openSd(); }
    // force: stops a running backup (it goes on when the card is back)
    function eject(force) {
        if (sending) return "still sending";
        if (!card) return "no card";
        if (!card.mount) return "";
        if (backingUp && !force) return "still backing up";
        const dev = card.device;
        writeStars();
        cli(["unmount", dev].concat(force ? ["--force"] : []), (ok, out, err) => {
            if (ok) { ejected = dev; refresh(); }
            else { say(err, true); runThumbs(); }
        });
        return "";
    }

    function reply(why, extra) { return JSON.stringify(Object.assign(why ? { ok: false, error: why } : { ok: true }, extra || {})); }
    IpcHandler {
        target: "sd"
        function open(): string { root.openPicker(); return root.reply("") }
        function close(): string { LauncherState.sdOpen = false; return root.reply("") }
        function send(): string { const n = root.unsent; return root.reply(root.send(), { count: n, phone: root.phone }) }
        function eject(): string { return root.reply(root.eject(false)) }
        function backup(): string { return root.reply(root.runBackup()) }
        function status(): string {
            const v = root.cardItems.filter(m => m.video).length;
            return root.reply("", { card: root.card ? root.card.device : "", mounted: !!(root.card && root.card.mount), photos: root.cardItems.length - v, videos: v,
                                    library: root.all.filter(m => m.local).length, not_backed_up: root.notBackedUp, backup: root.backingUp ? "running" : root.backup.state,
                                    safe: root.safe, starred: root.starred, unsent: root.unsent, phone: root.phone, sending: root.sending, job: root.job.state,
                                    error: root.error || root.job.error || root.backup.error || "" });
        }
    }
}
