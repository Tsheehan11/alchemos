pragma Singleton
// skincheck mock: three fixed windows on the gallery's screen (DP-1, 1600×1000) for the WINTER overlay render:
// two tiled side by side and a floating one over the first, so its edge is cut where the float covers it.
import QtQuick
import Quickshell
Singleton {
    property int border: 2
    property int rounding: 4
    property bool anyFloating: true
    property var fullscreen: ({})
    property var wins: ({ a1: {}, a2: {}, a3: {} })
    property var layout: ({ "DP-1": [
        { addr: "a1", x: 16, y: 120, w: 760, h: 860, floating: false, ready: true, spans: [[14, 300], [700, 778]] },
        { addr: "a2", x: 792, y: 120, w: 792, h: 860, floating: false, ready: true, spans: [[790, 1586]] },
        { addr: "a3", x: 300, y: 80, w: 400, h: 300, floating: true, ready: true, spans: [[298, 702]] }
    ] })
    signal closed(string screen, string addr, var rect)
    signal moved(string screen, string addr, var from, var to)
    signal switching(string screen)
    signal changed()
}
