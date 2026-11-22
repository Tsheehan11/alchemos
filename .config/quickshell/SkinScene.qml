// The skin's lock scene (Skin.sceneUrl: the doors that shut over every screen and, captured, the
// lock screen's background). SecurityDoors drives it; scenes share these properties. Anything
// extra a scene offers (inscribe, ignite, flare, dim: VaultScene) is passed only if it has it; the
// defaults are the shut, sealed picture.
import QtQuick

Item {
    id: wrap
    property real doorP: 1
    property real emblemOpacity: 1
    property bool isMain: true
    property string message: ""
    property string submessage: ""
    property real msgP: 0
    property real spin: 0
    property real inscribe: 1
    property real ignite: 0
    property real flare: 0
    property real dim: 0
    readonly property bool painted: loader.item ? loader.item.painted === true : false

    Loader {
        id: loader
        anchors.fill: parent
        source: Skin.sceneUrl
        onLoaded: {
            for (const k of ["doorP", "emblemOpacity", "isMain", "message", "submessage", "msgP", "spin", "inscribe", "ignite", "flare", "dim"])
                if (k in item) item[k] = Qt.binding(() => wrap[k]);
        }
    }
    // a season's touch on the lock scene (Season.qml): on the live doors and in the captured lock pictures
    Loader {
        id: seasonFx
        anchors.fill: parent
        active: Season.on && Season.effect("lock") !== ""
        source: active ? Season.effect("lock") : ""
        onLoaded: if ("doorP" in item) item.doorP = Qt.binding(() => wrap.doorP)
    }
}
