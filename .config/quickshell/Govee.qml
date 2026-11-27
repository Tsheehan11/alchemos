// Ambient lights — the Govee strip driven by ~/.local/bin/alchemos-govee (daemon
// started from hypr/alchemos/autostart.lua). The mode lives in ~/.config/govee/config.json.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string mode: "auto"          // auto | music | theme | off (| manual, set from the CLI)
    readonly property var modes: ["auto", "music", "theme", "off"]
    property real animSpeed: 1.0          // segment animation speed multiplier (0.5 - 2.0)
    // music look: reactive = bars + accent ripples / sparks / drop wave, spectrum = bars only, pulse = bass + accents
    property string musicStyle: "reactive"
    readonly property var musicStyles: ["reactive", "spectrum", "pulse"]
    property real musicAccent: 1.0        // accent effects strength (0 - 1)

    function setMode(m) {
        root.mode = m;                    // show it right away; the file watch confirms
        Quickshell.execDetached(["alchemos-govee", "mode", m]);
    }
    function setSpeed(v) {
        root.animSpeed = v;
        Quickshell.execDetached(["alchemos-govee", "speed", String(v)]);
    }
    function setMusicStyle(m) {
        root.musicStyle = m;
        Quickshell.execDetached(["alchemos-govee", "music-style", m]);
    }
    function setMusicAccent(v) {
        root.musicAccent = v;
        Quickshell.execDetached(["alchemos-govee", "music-accent", String(v)]);
    }
    function event(name) { Quickshell.execDetached(["alchemos-govee", "event", name]); }
    // a season's light animation while it's on ("twinkle"), "off" = none (Season.qml)
    function season(name) { Quickshell.execDetached(["alchemos-govee", "season", String(name || "off")]); }

    FileView {
        id: cfgFile
        path: Quickshell.env("HOME") + "/.config/govee/config.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const c = JSON.parse(text());
                if (c.mode) root.mode = c.mode;
                if (c.anim_speed) root.animSpeed = c.anim_speed;
                if (c.music_style) root.musicStyle = c.music_style;
                if (c.music_accent !== undefined) root.musicAccent = c.music_accent;
            } catch (e) {}
        }
    }
}
