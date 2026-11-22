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
//   qs ipc call season set off|auto|always · pack <id> · status · fill (test: every visible cap full)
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
    readonly property var manifest: activeId ? packs[activeId] : null
    readonly property bool on: !!manifest

    // An effect's QML in the active pack ("" = the pack has none of that kind)
    function effect(kind) {
        const e = root.manifest && root.manifest.effects ? root.manifest.effects[kind] : "";
        return typeof e === "string" && e !== "" && /\.qml$/.test(e) ? Qt.resolvedUrl("seasons/" + root.activeId + "/" + e) : "";
    }
    function effectValue(kind) { return root.manifest && root.manifest.effects ? root.manifest.effects[kind] || "" : ""; }

    // ── The look: manifest → its variant for this skin → the skin's own "seasons" entry ──
    readonly property var look: {
        const m = root.manifest || {};
        const v = (m.variants || {})[Skin.current] || {};
        const s = ((Skin.data && Skin.data.seasons) || {})[root.activeId] || {};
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
    readonly property string pausedWhy: !on ? "off"
        : GameMode.active ? "combat"
        : PowerMode.saver ? "battery saver"
        : LockState.doors !== "open" ? "locked"
        : Hotplug.settling ? "screens settling"
        : LauncherState.overviewOpen ? "overview"
        : Shot.hiding ? "screenshot" : ""
    readonly property bool live: on && pausedWhy === ""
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
        Quickshell.execDetached(["pw-play", "--volume", "0.5", Quickshell.shellPath("seasons/" + root.activeId + "/" + f)]);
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

    IpcHandler {
        target: "season"
        function set(mode: string): string { return root.setMode(mode) || root.status(); }
        function pack(id: string): string { return root.setPack(id) || root.status(); }
        function status(): string { return root.status(); }
        function fill(): string { root.fillRequested(); return "filled the visible caps"; }
    }
    // pack effects add what they know (caps per screen, flakes falling, bank height) through report()
    property var reports: ({})
    function report(key, v) { const r = Object.assign({}, root.reports); r[key] = v; root.reports = r; }
    function status() {
        return JSON.stringify({ unlocked: root.unlocked, mode: root.mode, pack: root.packId, active: root.activeId,
                                packs: root.listed, live: root.live, paused: root.pausedWhy,
                                fullscreen: SeasonWindows.fullscreen, effects: root.on ? root.reports : {} });
    }
    onOnChanged: if (!on) root.reports = ({})
}
