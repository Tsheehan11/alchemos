// Seasons: the pile hook on HUD surfaces, so a pack can put snow (or anything) on their top edge. It
// sits in the shared components, not each panel: WidgetCard.qml (every desktop widget, `moving` while
// it's dragged or resized) and HudFrame.qml (the diagnostics wall, the audio deck, combat telemetry…).
// It's drawn in the surface's own window, so windows cover it as they cover the surface. While no season
// is shown it's an inactive Loader: the host renders exactly as before.
// The pack's "pile" effect gets `hook`: this item (its size is the host's), screenName, origin() (the
// window's top-left on its screen, from the PanelWindow's anchors and margins), moving, above (drawn
// over windows: a pinned widget), key.
import QtQuick
import Quickshell

Item {
    id: hook
    property string key: ""
    property bool moving: false
    property bool above: false
    anchors.fill: parent

    readonly property var win: QsWindow.window
    readonly property var scr: win ? win.screen : null
    readonly property string screenName: scr ? scr.name : ""
    // the window's top-left on its screen (layer surfaces don't know their own position)
    function origin() {
        const w = hook.win, s = hook.scr;
        if (!w || !s) return { x: 0, y: 0 };
        const a = w.anchors || {}, m = w.margins || {};
        const x = a.left ? (m.left || 0) : a.right ? s.width - w.width - (m.right || 0) : (s.width - w.width) / 2;
        const y = a.top ? (m.top || 0) : a.bottom ? s.height - w.height - (m.bottom || 0) : (s.height - w.height) / 2;
        return { x: x, y: y };
    }
    // this item's top-left on its screen
    function screenPos() {
        const o = hook.origin(), p = hook.mapToItem(null, 0, 0);
        return { x: o.x + p.x, y: o.y + p.y };
    }

    Loader {
        id: fx
        anchors.fill: parent
        active: Season.present && hook.width > 24 && Season.effect("pile") !== ""
        source: active ? Season.effect("pile") : ""
        onLoaded: item.hook = hook
    }
}
