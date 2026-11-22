pragma Singleton
// skincheck mock: no cursor, no socket
import QtQuick
import Quickshell
Singleton {
    readonly property bool active: false
    readonly property bool fast: false
    property bool sweeping: false
    property string screen: ""
    property real x: -1e6
    property real y: -1e6
    property real vx: 0
    property real vy: 0
    function setHot(k, v) {}
    signal moved()
}
