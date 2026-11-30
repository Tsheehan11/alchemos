pragma Singleton
import QtQuick
import Quickshell
// combat mode: off unless a render turns it on (the combat- renders: the toast, the bar marker, the telemetry wall)
Singleton { property bool quiet: false; property bool active: false; property bool showing: false; property bool batteryWarn: false
            property bool manual: true; property var games: []; property var owns: ["power", "hypr"]; property real since: 0
            function toggle() {} function refresh() {} }
