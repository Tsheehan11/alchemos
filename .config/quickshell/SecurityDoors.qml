// Blast doors that close over every screen when locking / shutting down and
// slide open onto the desktop after unlocking. Driven by LockState.
// Always click-through, so it can never trap you.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: dw
    required property var modelData
    screen: modelData

    visible: LockState.doors !== "open"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "alchemos-doors"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region {}
    color: "transparent"

    readonly property bool isMain: Roles.role(modelData) === "main"

    // Everything that makes up the closed-doors picture (captured for the lock screen)
    SkinScene {
        id: scene
        anchors.fill: parent
        isMain: dw.isMain
        doorP: Math.min(1.05, LockState.doorPos)
        emblemOpacity: Math.max(0, Math.min(1, (LockState.doorPos - 0.85) / 0.15)) * (1 - LockState.crt)
        message: LockState.message
        submessage: LockState.submessage
        msgP: LockState.msgP
        spin: LockState.spin
        inscribe: LockState.inscribe
        ignite: LockState.ignite
        flare: LockState.flare
        dim: LockState.crt
    }

    // ── This screen's lock screen backgrounds ──
    // Pictures of these doors, shut (LockState.bgPath): the plain one, always, and while a season's
    // lock touch is on and docked (LockState.seasonLock()) the season's too, so a dock change only swaps
    // which one hyprlock.conf names. The stamp next to each records the key it was drawn with; when the
    // theme, size or role changes (or it's stale at startup) it's redrawn offscreen, without showing
    // it. (The window is unmapped while the doors are open, so the size comes from the screen.)
    readonly property int screenW: dw.modelData.width
    readonly property int screenH: dw.modelData.height
    readonly property int screenIndex: Quickshell.screens.indexOf(dw.modelData)

    Repeater {
        id: pictures
        model: [false, true]        // [plain, season]
        delegate: Item {
            id: pic
            required property bool modelData
            readonly property bool season: modelData
            readonly property bool wanted: !pic.season || LockState.seasonLock()
            onWantedChanged: { if (pic.season) Theme.syncLockConf(); checkBg(); }     // docked ↔ laptop: hyprlock.conf swaps pictures
            readonly property string bgPath: LockState.bgPath(dw.modelData.name, pic.season)
            readonly property string bgKey: LockState.bgKey(dw.screenW + "x" + dw.screenH, dw.isMain, pic.season)
            readonly property string savedKey: savedKeyOverride !== "" ? savedKeyOverride : stamp.text().trim()
            property string savedKeyOverride: ""
            FileView { id: stamp; path: pic.bgPath + ".key"; blockLoading: true; printErrors: false }
            onBgPathChanged: savedKeyOverride = ""

            // the season's picture exists: hyprlock.conf may name it (LockState.lockPicture)
            readonly property bool ready: pic.season && pic.wanted && pic.savedKey !== ""
            onReadyChanged: LockState.setSeasonReady(dw.modelData.name, pic.ready)
            Component.onDestruction: if (pic.season) LockState.setSeasonReady(dw.modelData.name, false)

            // Live captures write straight to the file (hyprlock starts right after);
            // offscreen renders go through a temp file so a lock never reads half a PNG.
            function saveBg(result, key, atomic) {
                const target = atomic ? pic.bgPath + ".tmp.png" : pic.bgPath;
                if (!result.saveToFile(target)) { console.warn("lock bg: could not save " + target); return; }
                pic.savedKeyOverride = key;
                Quickshell.execDetached(["sh", "-c", (atomic ? 'mv -f "$1" "$2" && ' : "") + 'printf "%s\\n" "$3" > "$2.key"',
                    "sh", target, pic.bgPath, key]);
            }
            // Super+L: capture the live doors into this picture if it's stale
            function capture() {
                const key = pic.bgKey;
                if (key === pic.savedKey) { LockState.captureDone(); return; }
                if (!scene.grabToImage(function(result) { pic.saveBg(result, key, false); LockState.captureDone(); }))
                    LockState.captureDone();
            }

            function checkBg() {
                if (pic.wanted && dw.screenW > 0 && Theme.loaded && pic.bgKey !== pic.savedKey) bgCheck.restart();
            }
            onBgKeyChanged: checkBg()
            onSavedKeyChanged: checkBg()
            Connections { target: Theme; function onLoadedChanged() { pic.checkBg(); } }
            Component.onCompleted: { checkBg(); if (pic.ready) LockState.setSeasonReady(dw.modelData.name, true); }
            // Redraws never run during an animation (saving the PNG blocks the UI thread for a moment), and the
            // pictures take turns: each screen waits its index × 1.5 s after things are quiet, its season
            // picture 0.75 s after its plain one.
            Timer {
                id: bgCheck
                interval: 2000 + Math.max(0, dw.screenIndex) * 1500 + (pic.season ? 750 : 0)   // let a burst of colour / monitor changes settle
                onTriggered: {
                    if (IgniteState.busy || LockState.doors !== "open" && LockState.doors !== "closed") { restart(); return; }
                    if (pic.wanted && pic.bgKey !== pic.savedKey) bgRender.active = true;
                }
            }
            // The window is 1×1 and the scene sits just outside it, so nothing reaches the screen;
            // grabToImage renders the whole scene regardless.
            LazyLoader {
                id: bgRender
                active: false
                PanelWindow {
                    screen: dw.modelData
                    WlrLayershell.layer: WlrLayer.Background
                    WlrLayershell.namespace: "alchemos-lock-render"
                    exclusionMode: ExclusionMode.Ignore
                    anchors { top: true; left: true }
                    implicitWidth: 1; implicitHeight: 1
                    mask: Region {}
                    color: "transparent"

                    SkinScene {
                        id: still
                        x: 1     // outside the 1×1 window
                        width: dw.screenW; height: dw.screenH
                        isMain: dw.isMain
                        season: pic.season
                    }
                    Timer {
                        interval: 150; running: still.painted   // a few frames after the canvases paint
                        onTriggered: {
                            const key = pic.bgKey;
                            still.grabToImage(function(result) {
                                pic.saveBg(result, key, true);
                                bgRender.active = false;
                                pic.checkBg();     // changed mid-render? go again
                            });
                        }
                    }
                }
            }
        }
    }

    // Super+L: the doors are shut on every screen right now. The picture they match (the season's while
    // the live doors show it, else the plain one) is captured from them if it's still stale (e.g. the
    // theme changed a moment ago); current ones are left alone, since rewriting a picture just before
    // hyprlock starts made it show the lock screen's widgets on a blank background for a few frames.
    Connections {
        target: LockState
        function onCaptureRequested() {
            const pic = pictures.itemAt(scene.seasonShown ? 1 : 0);
            if (pic) pic.capture(); else LockState.captureDone();
        }
    }

    // Power-off "CRT collapse": the picture squeezes to a line, then a dot, then black
    Rectangle {
        anchors.fill: parent
        visible: LockState.crt > 0
        color: "black"
        opacity: Math.min(1, LockState.crt * 3)
    }
    Rectangle {
        visible: LockState.crt > 0 && LockState.crt < 1
        anchors.centerIn: parent
        readonly property real c: LockState.crt
        width: c < 0.55 ? dw.width : Math.max(4, dw.width * (1 - (c - 0.55) / 0.35))
        height: c < 0.55 ? Math.max(3, dw.height * (1 - c / 0.55)) : 3
        radius: c > 0.85 ? 2 : 0
        color: Theme.text
        opacity: c > 0.9 ? (1 - c) * 10 : 0.95
    }
}
