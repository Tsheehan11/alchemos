// Seasons: the ground hook in GridBackground (the desktop background, behind every window): hosts the
// active pack's "ground" effect (WINTER: the snowbank and the snowballs), so it only shows on the empty
// desktop and in the gaps between windows. Registered in Season.grounds by screen name, so the pack's
// overlay can reach it. An inactive Loader while no season is shown: the background renders as before.
import QtQuick

Loader {
    id: hook
    property string screenName: ""
    property bool live: false
    anchors.fill: parent
    active: Season.present && hook.screenName !== "" && Season.effect("ground") !== ""
    source: active ? Season.effect("ground") : ""
    onLoaded: {
        item.screenName = Qt.binding(() => hook.screenName);
        item.live = Qt.binding(() => hook.live);
        Season.setGround(hook.screenName, item);
    }
    onActiveChanged: if (!active) Season.setGround(hook.screenName, null)
    Component.onDestruction: Season.setGround(hook.screenName, null)
}
