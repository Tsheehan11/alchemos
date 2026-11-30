pragma Singleton
import QtQuick
import Quickshell
// the Downloads sorter, fixed (Sort.qml reads alchemos-sort's live status)
Singleton { property bool enabled: true; property bool paused: false; property int sortedToday: 3; property int leftovers: 0
            property real leftoverMb: 0; property int leftoverDays: 14; property int appimages: 0; property bool serviceUp: true
            property var preview: null; property bool busy: false; property string lastResult: ""; property bool cleanup: true
            function togglePause() {} function refresh() {} }
