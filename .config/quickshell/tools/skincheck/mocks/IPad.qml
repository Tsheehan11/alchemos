pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property bool on: false; property bool busy: false; property bool failed: false
    property string state: "off"; property string path: ""; property string label: ""; property string address: ""
    property string title: "IPAD"; property string sub: "off"; property string error: ""
    function toggle() {} function turnOn(p) {} function turnOff() {} function status() { return ({ ok: true, state: "off" }); }
}
