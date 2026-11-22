// Seasons: the overlay on one screen, over the windows (docs/SEASONS.md). It hosts the active pack's
// "overlay" effect (WINTER: snow on the windows' top edges, falling snow, the snowbank).
//
// Click-through everywhere (an empty input mask, no keyboard), Top layer: under the doors, the OSD,
// notifications, the app search and the overview (all Overlay); a fullscreen window covers it. Never
// unmapped while the season is on (Hyprland fades layers out on unmap): pauses only hide the content.
// Created only while a season is on (shell.qml's LazyLoader).
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: win
    required property var modelData
    screen: modelData

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "alchemos-season"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region {}
    color: "transparent"

    readonly property bool live: Season.liveOn(modelData.name)
    // out of screenshots (Shot.qml), hidden while paused
    Binding { target: win.contentItem; property: "opacity"; value: win.live ? 1 : 0 }

    Loader {
        id: fx
        anchors.fill: parent
        active: Season.effect("overlay") !== ""
        source: Season.effect("overlay")
    }
    Binding { target: fx.item; property: "screenName"; value: win.modelData.name; when: fx.status === Loader.Ready }
    Binding { target: fx.item; property: "live"; value: win.live; when: fx.status === Loader.Ready }
}
