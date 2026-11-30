// Numpad workspace switching (hypr/alchemos/binds.lua): KP1–KP9 → workspaces 1–9, KP0 → 10 (iPad),
// Shift + key sends the window. This keeps Hyprland's binds in step with Settings → SYSTEM →
// NUMPAD WORKSPACES (cfg.numpadWorkspaces) without a reload: binds.lua leaves its bind handles in
// the Lua global alchemos_numpad, and "pref" flips them. Combat mode's pause is the other input;
// ~/.local/bin/alchemos-game sets it on engage / disengage. On a Hyprland reload binds.lua rereads
// both from settings.json and the combat state file.
//   qs ipc call binds numpad on|off|status   (shell.qml)
pragma Singleton
import QtQuick
import Quickshell
import "Hypr.js" as Hypr

Singleton {
    id: root

    readonly property bool enabled: Theme.cfg.numpadWorkspaces
    readonly property bool paused: GameMode.active          // the binds step aside for the game
    readonly property bool on: enabled && !paused

    function set(v) { Theme.cfg.numpadWorkspaces = !!v; }
    function status() { return JSON.stringify({ enabled: root.enabled, pausedForCombat: root.paused, live: root.on }); }

    function push() {
        if (!Theme.loaded) return;
        Quickshell.execDetached(Hypr.luaEval("if alchemos_numpad then alchemos_numpad.set(\"pref\", " + Hypr.lua(root.enabled) + ") end"));
    }
    onEnabledChanged: push()
    Connections { target: Theme; function onLoadedChanged() { root.push(); } }
    Component.onCompleted: push()
}
