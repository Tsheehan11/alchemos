pragma Singleton
// skincheck mock: the theme editor, closed (SkinEdit asks before it takes the page over)
import QtQuick
import Quickshell
Singleton {
    property bool active: false
    property bool pending: false
    function close() { active = false; }
}
