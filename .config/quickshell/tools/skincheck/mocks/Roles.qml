pragma Singleton
import QtQuick
import Quickshell
Singleton { property bool docked: true; function role(s) { return "main"; } function shows(s) { return "clock"; } property bool many: false; function baseWorkspaces(s) { return many ? [1, 2, 3, 4, 5, 6, 7, 8, 9] : [1, 2, 3]; } function isVirtual(s) { return false; }
            readonly property string laptopName: "eDP-1" }
