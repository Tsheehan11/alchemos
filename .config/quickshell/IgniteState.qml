pragma Singleton
// Drives Ignite.qml on every screen: one animation at a time.
//   skin(to)          the incoming skin's transition component (Skin.component("transition"))
//   preset(p, style)  the ignite flare in the preset's colour, with its glyph; style "short" = a brief tint
//                     (a display profile's theme), "none" = nothing
import QtQuick
import Quickshell

Singleton {
    id: root
    property bool playing: false
    // busy: playing, or just finished (a short tail so the last frames and the window unmapping are smooth).
    // Theme's external pushes and the lock-picture redraws wait for it.
    readonly property bool busy: playing || tail.running
    readonly property bool moving: run.running          // the motion itself (after the warm start)
    Timer { id: tail; interval: 250 }
    property string mode: ""
    property real p: 0
    property color color: Theme.primary
    property string glyph: ""
    property string title: ""
    property string sub: ""
    // 0 fps (battery saver at static, or locked), or a brief one (preset(p, "short")): only a short tint
    property bool brief: false
    readonly property bool lite: Perf.fps === 0 || brief

    // to: the incoming skin. Its wording, by id (never Skin.text: that is still the outgoing skin's until
    // the incoming skin's file has been read)
    function skin(to) {
        if (GameMode.quiet) return;
        const t = Skin.textOf(to || Skin.current);
        root.mode = "skin";
        root.brief = false;
        root.color = Theme.primary;
        root.title = t.transitionTitle || "";
        root.sub = t.transitionSub || "";
        root.glyph = "";
        run.duration = root.lite ? 350 : 1900;
        root.arm();
    }
    function preset(p, style) {
        if (style === "none") return;
        if (GameMode.quiet || (run.running && root.mode !== "ignite")) return;   // a skin switch is showing
        root.mode = "ignite";
        root.brief = style === "short";
        root.color = p.primary;
        root.glyph = p.glyph || "";
        root.title = ""; root.sub = "";
        run.duration = root.brief ? 450 : root.lite ? 300 : 1000;
        root.arm();
    }

    // Warm start: map the overlay windows (p = 0 draws nothing) and let the recolour and the windows'
    // first frames land, then start the motion, so their one-off cost never shows as a stutter.
    function arm() {
        run.stop();
        root.p = 0;
        root.playing = true;
        warm.ticks = 0;
        warm.start();
    }
    FrameAnimation {
        id: warm
        property int ticks: 0
        property real spent: 0
        onRunningChanged: if (running) spent = 0
        onTriggered: {
            spent += frameTime * 1000;
            if (++ticks >= 3) { stop(); console.log("ignite warm start: " + spent.toFixed(0) + " ms before the motion"); run.start(); }
        }
    }
    NumberAnimation {
        id: run
        target: root; property: "p"; from: 0; to: 1
        easing.type: Easing.Linear
        onFinished: { root.playing = false; root.p = 0; tail.restart(); }
    }
    // A switch plays once the incoming skin has landed (Skin.current === to: its colours, its transition
    // component, its wording), not when it is asked for: Skin.switched fires before its file is read.
    property string pending: ""
    Connections {
        target: Skin
        function onSwitched(to) {
            root.pending = to;
            if (Skin.current === to) Qt.callLater(root.land); else landLate.restart();
        }
        function onCurrentChanged() { if (root.pending !== "" && Skin.current === root.pending) Qt.callLater(root.land); }
    }
    function land() {
        if (root.pending === "") return;
        const to = root.pending;
        root.pending = ""; landLate.stop();
        root.skin(to);
    }
    Timer { id: landLate; interval: 1500; onTriggered: root.land() }     // the file never came: play anyway
    Connections {
        target: Theme
        function onPresetApplied(p, style) { root.preset(p, style); }
    }
}
