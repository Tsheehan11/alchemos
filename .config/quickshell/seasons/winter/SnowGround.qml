// WINTER's ground on one screen (hosted by SeasonGround.qml in GridBackground: the desktop background,
// behind every window): the snowbank and the snowballs / snowmen sitting on it, so they show on the empty
// desktop and in the gaps and never over a window. The overlay (SnowOverlay) reaches them through
// Season.grounds[screen]: falling snow lands in this bank, the cursor brushes it and rolls the balls
// (also where a window covers them; they're just hidden behind it), the season's tick feeds and melts it.
// Hidden while the season is paused on this screen, like the overlay.
import QtQuick
import "../.."

Item {
    id: gr
    property string screenName: ""
    property bool live: true
    anchors.fill: parent
    opacity: live ? 1 : 0

    readonly property real colW: Season.param("column", 4)
    readonly property bool melting: Season.melting
    // the desktop snowfall landing: px a minute at a dune's top, by Settings → Snowfall (none = no feed)
    readonly property real feed: [0, 3, 5, 8][Math.max(0, Math.min(3, Theme.cfg.seasonDensity | 0))] * Season.bankPx(height) / 40

    Loader {
        id: bankLoader
        anchors.bottom: parent.bottom
        width: parent.width
        height: item ? item.height : 0
        source: "SnowBank.qml"
    }
    readonly property var bank: bankLoader.item
    Binding { target: bankLoader.item; property: "width"; value: gr.width; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "colW"; value: gr.colW; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "bankMax"; value: Season.bankPx(gr.height); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "meltSeconds"; value: Season.param("meltSeconds", 180); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "feed"; value: gr.melting ? 0 : gr.feed; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "melting"; value: gr.melting; when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "snow"; value: Season.color("snow", "#f4f8ff"); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "shade"; value: Season.color("shade", "#b9c9e2"); when: bankLoader.status === Loader.Ready }
    Binding { target: bankLoader.item; property: "live"; value: gr.live; when: bankLoader.status === Loader.Ready }
    Connections { target: Roles; function onDockedChanged() { if (gr.bank) gr.bank.clear(); } }

    // snowballs and snowmen on the bank (Snowballs.qml): only with the mouse brush, which rolls them
    Loader {
        id: ballsLoader
        anchors.fill: parent
        active: Season.toys
        source: "Snowballs.qml"
    }
    readonly property var balls: ballsLoader.item
    Binding { target: ballsLoader.item; property: "screenName"; value: gr.screenName; when: ballsLoader.status === Loader.Ready }
    Binding { target: ballsLoader.item; property: "bank"; value: gr.bank; when: ballsLoader.status === Loader.Ready }
    Binding { target: ballsLoader.item; property: "live"; value: gr.live; when: ballsLoader.status === Loader.Ready }
}
