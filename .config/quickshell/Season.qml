pragma Singleton
// Seasons: an optional layer over whatever skin and theme are in use (docs/SEASONS.md). A season is
// a pack, a folder quickshell/seasons/<id>/ with manifest.json and the QML its effects name. This
// file is the engine side that knows nothing about any one pack: which pack is on (mode OFF / AUTO /
// ALWAYS, the pack's dates), when its effects must pause, its look for the current skin, the clock
// its animations read, and the `season` IPC target.
//
// Hidden until unlocked: a phrase in the app search (isSecret) or `qs ipc call season set …`.
// Off (the default), nothing of a pack is created: shell.qml's overlay, the frost and lock hooks
// and the desktop hook are all inactive Loaders.
// Turned off, the pack's overlay stays (`present`, `melting`) until its snow has melted (melted()).
//   qs ipc call season set off|auto|always · pack <id> · status · clear (what a pack keeps: snowballs…,
//                      melted away on every screen: clearSnow())
//                      fill (test: every visible pile full) · stage (test: a pack's showpiece, e.g. snowmen)
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root

    readonly property bool unlocked: Theme.cfg.seasonUnlocked === true
    readonly property string mode: unlocked ? String(Theme.cfg.seasonMode || "off") : "off"
    readonly property string packId: String(Theme.cfg.seasonPack || "winter")

    // ── Installed packs (seasons/*/manifest.json) ──
    FolderListModel {
        id: folders
        folder: "file://" + Quickshell.shellPath("seasons")
        showDirs: true; showFiles: false; showDotAndDotDot: false
    }
    property var packs: ({})                 // id → manifest
    Instantiator {
        model: folders
        delegate: FileView {
            required property string fileName
            path: Quickshell.shellPath("seasons/" + fileName + "/manifest.json")
            watchChanges: true; printErrors: false
            onFileChanged: reload()
            onLoaded: { let d = null; try { d = JSON.parse(text()); } catch (e) { console.warn("season " + fileName + ": bad manifest.json"); } root.note(fileName, d); }
            onLoadFailed: root.note(fileName, null)
        }
    }
    function note(id, d) {
        const m = Object.assign({}, root.packs);
        if (d && id.charAt(0) !== "_") m[id] = d; else delete m[id];
        root.packs = m;
    }
    readonly property var listed: Object.keys(packs).sort()
    function nameOf(id) { return (packs[id] && packs[id].name) || String(id).toUpperCase(); }

    // ── AUTO: the pack's date ranges ("MM-DD"; a range may wrap the year end) ──
    property date today: new Date()
    Timer { interval: 3600000; repeat: true; running: root.mode === "auto"; onTriggered: root.today = new Date() }
    function inSeason(m, d) {
        const md = (d.getMonth() + 1) * 100 + d.getDate();
        const num = s => { const p = String(s || "").split("-"); return Number(p[0]) * 100 + Number(p[1]); };
        return (m && Array.isArray(m.auto) ? m.auto : []).some(r => {
            const a = num(r.from), b = num(r.to);
            if (!(a > 0) || !(b > 0)) return false;
            return a <= b ? md >= a && md <= b : md >= a || md <= b;
        });
    }
    // AUTO: the chosen pack if it's in season, else the first in season by manifest "priority"
    readonly property string autoId: {
        if (root.packs[root.packId] && root.inSeason(root.packs[root.packId], root.today)) return root.packId;
        const ids = Object.keys(root.packs).filter(id => root.inSeason(root.packs[id], root.today))
            .sort((a, b) => (Number(root.packs[b].priority) || 0) - (Number(root.packs[a].priority) || 0));
        return ids.length ? ids[0] : "";
    }
    readonly property string activeId: mode === "always" ? (packs[packId] ? packId : "") : mode === "auto" ? autoId : ""
    readonly property bool on: !!(activeId && packs[activeId])

    // Turned off (or switched to another pack), the last pack stays while its snow melts: `present` and
    // `melting` until every overlay reports nothing left (melted()), at most 15 minutes
    property string lingerId: ""
    property bool lingering: false
    onActiveIdChanged: {
        if (root.activeId) { root.lingering = false; root.lingerId = root.activeId; root.left = ({}); }
        else if (root.lingerId) { root.lingering = true; root.left = ({}); lingerLimit.restart(); }
    }
    Timer { id: lingerLimit; interval: 900000; onTriggered: root.lingering = false }
    readonly property string shownId: activeId || (lingering ? lingerId : "")
    readonly property var manifest: shownId ? packs[shownId] || null : null
    readonly property bool present: !!manifest
    readonly property bool melting: present && !on
    property var left: ({})                  // screen → snow still there (px, summed), while melting
    // done once every screen's overlay has reported and nothing anyone reported is left (a pile with no
    // snow reporting first mustn't end it)
    function melted(key, amount) {
        const l = Object.assign({}, root.left); l[key] = amount; root.left = l;
        if (!root.melting || Object.keys(SeasonWindows.mons).some(n => !(n in l))) return;
        if (Object.keys(l).every(k => !(l[k] > 0.05))) { root.lingering = false; root.forgetAll(); }   // melted: nothing kept
    }

    // An effect's QML in the shown pack ("" = the pack has none of that kind)
    function effect(kind) {
        const e = root.manifest && root.manifest.effects ? root.manifest.effects[kind] : "";
        return typeof e === "string" && e !== "" && /\.qml$/.test(e) ? Qt.resolvedUrl("seasons/" + root.shownId + "/" + e) : "";
    }
    function effectValue(kind) { return root.manifest && root.manifest.effects ? root.manifest.effects[kind] || "" : ""; }

    // Heights from Settings (px on a 1440 px tall screen, scaled to the screen it's on)
    function capPx(screenH) { return Math.max(2, Number(Theme.cfg.seasonCapMax) || root.param("capMax", 14)) * (screenH || 1440) / 1440; }
    function bankPx(screenH) { const v = Number(Theme.cfg.seasonBankMax); return Math.max(0, isNaN(v) ? root.param("bankMax", 40) : v) * (screenH || 1440) / 1440; }
    readonly property real buildup: Math.max(0.25, Math.min(4, Number(Theme.cfg.seasonBuildup) || 1))

    // ── Growth / melt clock: one tick every 5 s for every pile on every screen (their updates land in the
    // same frame), only while something still grows or melts. A pile that is full unregisters and costs
    // nothing until something (a dent, a new window) makes it grow again.
    property var growers: ({})
    function growing(key, v) {
        if ((root.growers[key] === true) === !!v) return;
        const g = Object.assign({}, root.growers);
        if (v) g[key] = true; else delete g[key];
        root.growers = g;
    }
    readonly property bool anyGrowing: Object.keys(growers).length > 0
    // A pile's state by key, for hosts that get re-created (a Repeater whose model is rebuilt on every stats
    // refresh): the new pile picks up where the old one was. Plain object, nothing binds to it.
    property var store: ({})
    function keep(key, v) { root.store[key] = v; }
    function kept(key) { return root.store[key]; }
    readonly property int tickMs: 5000
    signal tick()
    Timer { interval: root.tickMs; repeat: true; running: root.live && (root.anyGrowing || root.melting); onTriggered: root.tick() }

    // Each screen's ground (SeasonGround in the desktop background: WINTER's bank and snowballs), by name
    property var grounds: ({})
    function setGround(name, item) {
        if (!name) return;
        if (!item && !root.grounds[name]) return;
        const g = Object.assign({}, root.grounds);
        if (item) g[name] = item; else delete g[name];
        root.grounds = g;
    }

    // At most maxBursts falling-snow bursts at once on all screens; the rest goes straight to the bank
    readonly property int maxBursts: 6
    property int bursts: 0
    function takeBurst() { if (root.bursts >= root.maxBursts) return false; root.bursts++; return true; }
    function endBurst() { root.bursts = Math.max(0, root.bursts - 1); }
    // Snow coming off something the overlay doesn't own (a widget, a panel): screen coordinates, the span
    // [x0, x1] at y, about `depth` px of snow along it, drifting `drift` px/s. The screen's overlay drops it.
    signal spill(string screen, real x0, real x1, real y, real depth, real drift)

    // ── The look: manifest → its variant for this skin → the skin's own "seasons" entry ──
    readonly property var look: {
        const m = root.manifest || {};
        const v = (m.variants || {})[Skin.current] || {};
        const s = ((Skin.data && Skin.data.seasons) || {})[root.shownId] || {};
        const out = { params: Object.assign({}, m.params || {}, v.params || {}, s.params || {}),
                      colors: Object.assign({}, m.colors || {}, v.colors || {}, s.colors || {}) };
        for (const k of Object.keys(v).concat(Object.keys(s)))
            if (k !== "params" && k !== "colors") out[k] = s[k] !== undefined ? s[k] : v[k];
        return out;
    }
    function param(k, d) { const v = root.look.params[k]; return v === undefined || v === null ? d : v; }
    // a colour from the look: "#hex", or "theme:<token>" (primary, secondary, text, …)
    function color(k, d) {
        const v = root.look.colors[k];
        if (typeof v !== "string" || v === "") return Qt.darker(d || "#ffffff", 1.0);
        if (v.indexOf("theme:") === 0) { const c = Theme[v.slice(6)]; return c !== undefined ? Qt.darker(c, 1.0) : Qt.darker(d || "#ffffff", 1.0); }
        return Qt.darker(v, 1.0);
    }

    // ── When effects pause (overlay hidden, timers stopped, nothing falling) ──
    readonly property string pausedWhy: !present ? "off"
        : GameMode.active ? "combat"
        : PowerMode.saver ? "battery saver"
        : LockState.doors !== "open" ? "locked"
        : Hotplug.settling ? "screens settling"
        : LauncherState.overviewOpen ? "overview"
        : Shot.hiding ? "screenshot" : ""
    readonly property bool live: present && pausedWhy === ""
    // per screen: also a fullscreen window or a game on it (SeasonWindows.fullscreen, Perf.gameScreens)
    function liveOn(screenName) {
        return root.live && SeasonWindows.fullscreen[screenName] !== true && Perf.gameScreens[screenName] !== true;
    }

    // ── Clock: Perf.time, at most fpsCap updates a second, only while something asks (hold/release) ──
    readonly property int fpsCap: Roles.docked ? 30 : 20
    readonly property bool animated: Perf.fps > 0         // STATIC effects: snow drops without falling
    property real t: 0
    property int holds: 0
    function hold() { root.holds++; root.t = Perf.time; }
    function release() { root.holds = Math.max(0, root.holds - 1); }
    Connections {
        target: Perf
        enabled: root.holds > 0
        function onTimeChanged() { if (Perf.time - root.t >= 1 / root.fpsCap - 0.004 || Perf.time < root.t) root.t = Perf.time; }
    }
    // undocked: fewer flakes
    readonly property real flakeScale: Roles.docked ? 1 : 0.6

    // ── Lights and sound ──
    readonly property string lights: on && Theme.cfg.seasonLights !== false ? String(effectValue("lights")) : ""
    onLightsChanged: lightsPush.restart()
    Timer { id: lightsPush; interval: 500; onTriggered: Govee.season(root.lights || "off") }
    Component.onCompleted: lightsPush.restart()
    property double lastSound: 0
    function sound() {
        const f = root.effectValue("sound");
        if (!Theme.cfg.seasonSounds || !f || !root.live || Date.now() - root.lastSound < 4000) return;
        root.lastSound = Date.now();
        Quickshell.execDetached(["pw-play", "--volume", "0.5", Quickshell.shellPath("seasons/" + root.shownId + "/" + f)]);
    }

    // ── Unlock: a phrase in the app search (Qt.md5 of it; the phrase isn't kept anywhere) ──
    readonly property string secretHash: "33fd68cffe8b96686ec44d7d7d1e3d31"
    function isSecret(q) { return q.length >= 8 && Qt.md5(q.trim().toLowerCase()) === secretHash; }
    // first use: unlock and turn the pack ALWAYS on; after that ALWAYS ↔ OFF
    function secret() {
        const first = !root.unlocked;
        if (first) Theme.cfg.seasonUnlocked = true;
        root.setMode(first || root.mode === "off" ? "always" : "off");
        root.announce();
    }
    function announce() {
        const w = Skin.text;
        const name = root.nameOf(root.packId);
        OsdState.note(w.seasonTitle || "SEASON", root.mode === "off" ? (w.seasonOff || "OFF") : String(w.seasonOn || "{pack}").replace("{pack}", name));
    }
    function setMode(m) {
        m = String(m || "").trim().toLowerCase();
        if (["off", "auto", "always"].indexOf(m) < 0) return "mode must be off | auto | always";
        if (!root.unlocked) Theme.cfg.seasonUnlocked = true;
        Theme.cfg.seasonMode = m;
        return "";
    }
    function setPack(id) {
        id = String(id || "").trim().toLowerCase();
        if (!root.packs[id]) return "no season pack " + id + " (" + root.listed.join(" | ") + ")";
        Theme.cfg.seasonPack = id;
        return "";
    }
    signal fillRequested()
    signal clearRequested()
    signal stageRequested()
    // remove what the pack keeps (snowballs, snowmen) on every screen: they melt / collapse away (~1.2 s), and
    // nothing of them is kept for the next start. `season clear`, Settings → SEASONS, the control center, Orrin.
    function clearSnow() { root.clearRequested(); root.forgetAll(); }

    // Snowballs (the pack's toys): only with the mouse brush, which drives them (Settings → SEASONS)
    readonly property bool toys: Theme.cfg.seasonBrush !== false && Theme.cfg.seasonSnowballs !== false

    // ── What a pack keeps across HUD restarts (snowballs, snowmen), by key (e.g. a monitor's description):
    // $XDG_STATE_HOME/alchemos/seasons.json, written 2 s after the last change. Cleared by `season clear`
    // and once a turned-off season has melted.
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/alchemos/seasons.json"
    property var saved: ({})
    FileView {
        id: stateFile
        path: root.statePath
        blockLoading: true
        printErrors: false
        onLoaded: { try { root.saved = JSON.parse(text()) || {}; } catch (e) { root.saved = ({}); } }
    }
    function persisted(key) { return root.saved[key]; }
    function persist(key, value) {
        const s = Object.assign({}, root.saved);
        if (value === undefined || value === null) delete s[key]; else s[key] = value;
        root.saved = s;
        saveTimer.restart();
    }
    function forgetAll() { root.saved = ({}); saveTimer.restart(); }
    Timer {
        id: saveTimer; interval: 2000
        onTriggered: Quickshell.execDetached(["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf "%s\n" "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"',
                                              "sh", root.statePath, JSON.stringify(root.saved)])
    }

    IpcHandler {
        target: "season"
        function set(mode: string): string { return root.setMode(mode) || root.status(); }
        function pack(id: string): string { return root.setPack(id) || root.status(); }
        function status(): string { return root.status(); }
        function fill(): string { root.fillRequested(); return "filled the visible piles"; }
        function clear(): string { root.clearSnow(); return "cleared"; }
        function stage(): string { root.stageRequested(); return root.toys ? "staged" : "snowballs are off (they need the mouse brush)"; }
    }
    // pack effects add what they know (caps per screen, flakes falling, bank height) through report()
    property var reports: ({})
    function report(key, v) { const r = Object.assign({}, root.reports); r[key] = v; root.reports = r; }
    function status() {
        return JSON.stringify({ unlocked: root.unlocked, mode: root.mode, pack: root.packId, active: root.activeId,
                                packs: root.listed, live: root.live, paused: root.pausedWhy, melting: root.melting,
                                bursts: root.bursts, growing: Object.keys(root.growers), brush: SeasonCursor.active ? (SeasonCursor.fast ? Math.round(1000 / SeasonCursor.fastMs) + " Hz" : "4 Hz") : "off",
                                fullscreen: SeasonWindows.fullscreen, effects: root.present ? root.reports : {} });
    }
    onPresentChanged: if (!present) { root.reports = ({}); root.bursts = 0; root.growers = ({}); }
}
