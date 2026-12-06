pragma Singleton
// skincheck mock: the real Season's API with no state, timers or side effects. Off unless the gallery
// sets `forced` (the season-* renders), then the WINTER pack is on with its look for the skin under test.
import QtQuick
import Quickshell
import Quickshell.Io
Singleton {
    id: root
    property bool forced: false
    readonly property bool unlocked: forced
    readonly property string mode: forced ? "always" : "off"
    readonly property string packId: "winter"
    readonly property string activeId: forced ? "winter" : ""
    readonly property bool on: forced
    readonly property bool present: forced
    readonly property bool melting: false
    readonly property string shownId: activeId
    readonly property real buildup: 1
    readonly property int maxBursts: 6
    property int bursts: 0
    function capPx(h) { return 14 * (h || 1440) / 1440; }
    function bankPx(h) { return 40 * (h || 1440) / 1440; }
    function growing(k, v) {}
    function keep(k, v) {} function kept(k) { return undefined; }
    readonly property int tickMs: 5000
    signal tick()
    function takeBurst() { return true; } function endBurst() {} function melted(k, a) {}
    signal spill(string screen, real x0, real x1, real y, real depth, real drift)
    readonly property bool live: forced
    readonly property string pausedWhy: forced ? "" : "off"
    readonly property var listed: ["winter"]
    readonly property int fpsCap: 30
    readonly property bool animated: true
    readonly property real flakeScale: 1
    property real t: 0
    readonly property var manifest: { try { return JSON.parse(mf.text()); } catch (e) { return {}; } }
    FileView { id: mf; path: Quickshell.shellPath("seasons/winter/manifest.json"); blockLoading: true }
    function nameOf(id) { return "WINTER"; }
    function effect(kind) {
        const e = forced && manifest.effects ? manifest.effects[kind] : "";
        return typeof e === "string" && /\.qml$/.test(e) ? Qt.resolvedUrl("seasons/winter/" + e) : "";
    }
    function effectValue(kind) { return manifest.effects ? manifest.effects[kind] || "" : ""; }
    readonly property var look: {
        const m = manifest || {};
        const v = (m.variants || {})[Skin.current] || {};
        const s = ((Skin.data && Skin.data.seasons) || {}).winter || {};
        const out = { params: Object.assign({}, m.params || {}, v.params || {}, s.params || {}),
                      colors: Object.assign({}, m.colors || {}, v.colors || {}, s.colors || {}) };
        for (const k of Object.keys(v).concat(Object.keys(s))) if (k !== "params" && k !== "colors") out[k] = s[k] !== undefined ? s[k] : v[k];
        return out;
    }
    function param(k, d) { const v = look.params[k]; return v === undefined || v === null ? d : v; }
    function color(k, d) {
        const v = look.colors[k];
        if (typeof v !== "string" || v === "") return Qt.darker(d || "#ffffff", 1.0);
        if (v.indexOf("theme:") === 0) { const c = Theme[v.slice(6)]; return c !== undefined ? Qt.darker(c, 1.0) : Qt.darker(d || "#ffffff", 1.0); }
        return Qt.darker(v, 1.0);
    }
    function liveOn(n) { return forced; }
    function hold() {} function release() {} function sound() {} function report(k, v) {}
    function isSecret(q) { return false; } function secret() {} function setMode(m) { return ""; } function setPack(id) { return ""; }
    signal fillRequested()
    signal clearRequested()
    property var reports: ({})
    function clearSnow() { clearRequested(); forgetAll(); }
    property var grounds: ({})
    function setGround(n, item) { const g = Object.assign({}, grounds); if (item) g[n] = item; else delete g[n]; grounds = g; }
    signal stageRequested()
    readonly property bool toys: true
    function persisted(k) { return undefined; } function persist(k, v) {} function forgetAll() {}
}
