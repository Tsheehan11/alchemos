pragma Singleton
import QtQuick
import Quickshell
// a card with drawn test pictures (Sd.qml reads alchemos-sd)
Singleton {
    id: root
    property var card; property var items; property var stars; property var sent; property var thumbs
    property string phone: "Phone"; property bool copy: true; property bool loading: false; property bool thumbsPaused: false
    property string error: ""; property string ejected: ""; property var job; property bool sending; property real progress; property string jobText
    readonly property int starred: Object.keys(stars).length
    readonly property string countText: "46 photos · 2 videos"
    readonly property string tileText: "46 photos · 2 videos"
    function reset() {
        card = { device: "/dev/test", label: "TEST CARD", size: 64e9, mount: "/test", read_only: true };
        const l = [], th = {};
        for (let i = 0; i < 48; i++) {
            l.push({ key: "k" + i, name: "TEST" + (1048 - i) + (i % 23 === 4 ? ".MOV" : ".JPG"), date: i < 17 ? "2026-01-01" : i < 40 ? "2025-12-26" : "2025-12-24", video: i % 23 === 4, raw: i === 9 });
            th["k" + i] = i === 13 ? "" : "full";
        }
        items = l; thumbs = th; stars = { k1: true, k2: true, k3: true, k8: true, k19: true }; sent = { k6: true, k20: true };
        job = { state: "" }; sending = false; progress = 0; jobText = "";
    }
    Component.onCompleted: reset()
    function thumbSource(m) {
        if (!thumbs[m.key]) return "";
        const i = Number(m.key.slice(1)), h = (i * 47) % 360, y = 150 + (i * 37) % 70, w = i % 7 === 5 ? 225 : 400;
        return "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="' + w + '" height="300"><rect width="400" height="300" fill="'
            + Qt.hsla(h / 360, 0.35, 0.55, 1) + '"/><circle cx="' + (60 + (i * 53) % 280) + '" cy="70" r="28" fill="#f4e3b0"/><path d="M0 ' + y + ' L120 ' + (y - 60) + ' L230 ' + (y + 10)
            + ' L330 ' + (y - 40) + ' L400 ' + y + ' V300 H0 Z" fill="' + Qt.hsla(h / 360, 0.3, 0.25, 1) + '"/></svg>');
    }
    function want(k) {} function star(k, on) {} function openPicker() {} function load(a) {} function send() {} function eject() {} function cancel() {} function setCopy(on) {}
}
