// Seasons: the frost hook in the shared frames (Bar.qml, HudFrame.qml). Hosts the active pack's "frost"
// effect over the frame's edges; with no season (or a pack without frost) it's an inactive Loader, so the
// frame renders exactly as it always did.
import QtQuick

Loader {
    id: hook
    property string edge: "panel"        // bar: the bar's lower edge · panel: a panel's inner edges
    anchors.fill: parent
    active: Season.on && Season.effect("frost") !== ""
    source: active ? Season.effect("frost") : ""
    onLoaded: item.edge = Qt.binding(() => hook.edge)
}
