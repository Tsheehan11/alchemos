pragma Singleton
import QtQuick
import Quickshell
// photos with drawn test pictures (Sd.qml reads alchemos-sd)
Singleton {
    id: root
    property var card; property var all: []; property var items: view === "fav" ? all.filter(m => stars[m.key]) : all
    property var cardItems: all.filter(m => m.card)
    property var albums: ["Trip", "Best of 2025"]; property string view: "library"
    property var stars: ({}); property var sent: ({}); property var thumbs: ({}); property var picked: ({})
    readonly property var pickedKeys: items.filter(m => picked[m.key]).map(m => m.key)
    property string phone: "Phone"; property bool autoBackup: true; property bool loading: false; property bool loaded: true; property bool thumbsPaused: false
    property string error: ""; property string ejected: ""; property string note: ""; property bool noteBad: false; property int undoable: 0; property int notBackedUp: 0
    property var job: ({ state: "" }); property bool sending; property bool backingUp; property bool backupBad: false; property real progress; property real backupProgress
    property string jobText; property string backupText
    readonly property int starred: all.filter(m => stars[m.key]).length
    readonly property int unsent: all.filter(m => stars[m.key] && !sent[m.key]).length
    signal aboutToChange()
    function countOf(l) { return l.filter(m => !m.video).length + " photos · " + l.filter(m => m.video).length + " videos"; }
    function indexOf(k) { return items.findIndex(m => m.key === k); }
    function reset() {
        view = "library"; card = { device: "/dev/test", label: "TEST CARD", size: 64e9, mount: "/test", read_only: true };
        const l = [], th = {};
        for (let i = 0; i < 48; i++) {
            const d = i < 17 ? "2026-01-01" : i < 40 ? "2025-12-26" : "2025-12-24";
            l.push({ key: "k" + i, pic: "k" + i, path: "/t/" + i, name: "TEST" + (1048 - i) + (i % 23 === 4 ? ".MOV" : ".JPG"), date: d, taken: d + " 10:08:30", video: i % 23 === 4, raw: i === 9,
                     card: i < 40, local: i !== 11 && i !== 10, deleted: i === 10, album: i === 1 ? "Trip" : "" });
            th["k" + i] = i === 13 ? "" : "full";
        }
        all = l; thumbs = th; stars = { k1: true, k2: true, k3: true, k8: true, k19: true }; sent = { k6: true, k20: true }; picked = {};
        job = { state: "" }; sending = false; progress = 0; jobText = ""; backingUp = false; backupProgress = 0; undoable = 0; note = "";
        backupText = Skin.sdText("safe", { n: 40 });
    }
    Component.onCompleted: reset()
    function thumbSource(m) {
        if (!m || !thumbs[m.key]) return "";
        const i = Number(m.key.slice(1)), h = (i * 47) % 360, y = 150 + (i * 37) % 70, w = i % 7 === 5 ? 225 : 400;
        return "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="' + w + '" height="300"><rect width="400" height="300" fill="'
            + Qt.hsla(h / 360, 0.35, 0.55, 1) + '"/><circle cx="' + (60 + (i * 53) % 280) + '" cy="70" r="28" fill="#f4e3b0"/><path d="M0 ' + y + ' L120 ' + (y - 60) + ' L230 ' + (y + 10)
            + ' L330 ' + (y - 40) + ' L400 ' + y + ' V300 H0 Z" fill="' + Qt.hsla(h / 360, 0.3, 0.25, 1) + '"/></svg>');
    }
    function fullSource(m) { return m && !m.video ? thumbSource(m) : ""; }
    function show(v) { view = v; } function want(k) {} function star(k, on) {} function pick(k, on) {} function pickAll() {} function clearPicked() {} function openPicker() {} function load(a) {}
    function send(k) {} function eject(f) {} function cancel() {} function setBackup(on) {} function runBackup() {} function readAgain() {} function rotate(k, w) {} function move(k, f) {} function copy(k, f) {}
    function undo() {} function del(k) {} function bringBack(k) {} function play(m) {} function openFolder(n) {}
}
