pragma Singleton
import QtQuick
import Quickshell
import "IPadText.js" as Txt
// The tile's words come from the real IPadText.js: set `s` (a state.json) to render a state
Singleton {
    property var s: ({ state: "off" })
    property bool on: false; property bool busy: false
    readonly property bool failed: Txt.failed(s)
    readonly property bool disconnected: Txt.disconnected(s)
    readonly property string state: Txt.state(s)
    property string path: ""; property string label: ""; property string address: ""
    property string title: "IPAD"
    readonly property string sub: Txt.sub(s)
    readonly property string error: Txt.oneLine(s.error, 60)
    function toggle() {} function turnOn(p) {} function turnOff() {} function status() { return ({ ok: true, state: "off" }); }
}
