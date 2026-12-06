pragma Singleton
import QtQuick
import Quickshell
// the headphone EQ, fixed: on, bass +6 (the audio-eq render)
Singleton {
    property bool enabled: true; property int bass: 6; property bool loaded: true; property bool active: true
    property string label: "WH-1000XM4"
    property string hint: "AutoEq correction for the WH-1000XM4 · active"
    property string bassHint: "Low shelf at 105 Hz on top of the correction"
    function isTarget(n) { return false; } function toggle() {} function setOn(on) {} function setBass(db) {} function setBassArg(a) {}
    function status() { return "{}"; }
}
