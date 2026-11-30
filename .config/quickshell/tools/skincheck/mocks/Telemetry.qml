pragma Singleton
import QtQuick
import Quickshell
// the combat telemetry wall's readings, fixed (Telemetry.qml polls sysfs)
Singleton {
    property bool active: false
    property var cores: [0.62, 0.31, 0.88, 0.12, 0.95, 0.44, 0.27, 0.71, 0.53, 0.18, 0.66, 0.39, 0.91, 0.22, 0.47, 0.58]
    property real clockAvgGhz: 3.12; property real clockMaxGhz: 4.71
    property real pkgTemp: 78; property bool cpuThrottling: false
    property real gpuMhz: 1650; property real gpuMaxMhz: 2250; property bool gpuThrottling: false; property var gpuReasons: []
    property var fans: [{ label: "CPU", rpm: 4120 }, { label: "GPU", rpm: 3870 }]
    property var temps: [{ label: "Ambient", c: 41 }, { label: "SODIMM", c: 52 }, { label: "Video", c: 63 }]
    property real powerW: 38.4; property real batteryHours: -1
    property string disk: "nvme0n1p3"; property string diskMount: "/mnt/windows"
    property real diskRead: 52000000; property real diskWrite: 3100000
    property var diskReadHistory: [0.1, 0.4, 0.2, 0.8, 0.5, 0.3, 0.9, 0.6, 0.2, 0.4, 0.7, 0.3]
    property var diskWriteHistory: [0.05, 0.1, 0.3, 0.1, 0.2, 0.15, 0.1, 0.4, 0.2, 0.1, 0.05, 0.2]
    property real diskUsedGb: 412; property real diskTotalGb: 953
    property string gameName: "Hollow Knight"; property double prevAt: 1767276000000
    function fmtSession(s) { s = Math.max(0, Math.floor(s)); const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), sec = s % 60;
                             return h + ":" + String(m).padStart(2, "0") + ":" + String(sec).padStart(2, "0"); }
}
