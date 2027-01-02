// AlchemOS control center — quick settings in the hologram style.
// Open: CONTROL in the helix launcher, or Super + C. Pinned controls show at once, the rest fold into MORE.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "Hypr.js" as Hypr
import "ControlTiles.js" as CT
import Quickshell.Services.Pipewire

PanelWindow {
    id: cc
    required property var modelData
    screen: modelData

    visible: LauncherState.controlOpen && Hyprland.focusedMonitor?.name === modelData.name

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "alchemos-control"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    Binding { target: cc.contentItem; property: "opacity"; value: Shot.hiding ? 0 : 1 }   // out of screenshots (Shot.qml)

    readonly property color cyan: Theme.primary
    readonly property color amber: Theme.secondary
    readonly property color dim: Theme.dim

    // ── Live state ──
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real volume: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
    PwObjectTracker { objects: cc.sink ? [cc.sink] : [] }

    property bool wifiOn: false
    property string ssid: ""
    property bool btOn: false
    property real brightness: -1       // -1 = no backlight control
    property string powerProfile: ""   // "" = power-profiles not available

    function run(cmd) { Quickshell.execDetached(["sh", "-c", cmd]); refreshSoon.restart(); }
    function openApp(cmd) {
        if (cmd.startsWith("@settings")) { LauncherState.openSettings(cmd.split(":")[1] || ""); return; }
        Hyprland.dispatch(Hypr.exec(cmd));
        LauncherState.closeAll();
    }

    Process {
        id: poll
        command: ["sh", "-c", [
            "echo \"WIFI $(nmcli radio wifi 2>/dev/null)\"",
            "echo \"SSID $(nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes' | head -1 | cut -d: -f2-)\"",
            "echo \"BT $(bluetoothctl show 2>/dev/null | awk '/Powered:/ {print $2; exit}')\"",
            "echo \"BRI $(brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d %)\"",
            "echo \"PWR $(powerprofilesctl get 2>/dev/null)\""
        ].join("\n")]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.split("\n")) {
                    const key = line.split(" ")[0];
                    const val = line.slice(key.length + 1).trim();
                    if (key === "WIFI") cc.wifiOn = val === "enabled";
                    else if (key === "SSID") cc.ssid = val;
                    else if (key === "BT") cc.btOn = val === "yes";
                    else if (key === "BRI") cc.brightness = val === "" ? -1 : Number(val) / 100;
                    else if (key === "PWR") cc.powerProfile = val;
                }
            }
        }
    }
    Timer { interval: 3000; repeat: true; running: cc.visible; triggeredOnStart: true; onTriggered: poll.running = true }
    Timer { id: refreshSoon; interval: 700; onTriggered: poll.running = true }

    // Click outside to close
    MouseArea { anchors.fill: parent; onClicked: LauncherState.closeAll() }

    Item {
        anchors.fill: parent
        focus: cc.visible
        Keys.onEscapePressed: LauncherState.closeAll()
    }

    // ── Layout: pinned controls show at once, the rest fold into MORE (ControlTiles.js) ──
    // Right-click any control to pin / unpin it; a control in MORE also has a pin mark. Theme.cfg.ccPinned
    // keeps the pinned ids in pin order, Theme.cfg.ccMoreOpen whether MORE is open. Only where a control sits
    // changes: each one works the same pinned or in MORE (and follows its state singleton either way).
    readonly property var cs: Style.controlCenter
    readonly property var pins: CT.pinned(Theme.cfg.ccPinned, Theme.ccPinnedDefault)
    readonly property var moreIds: CT.more(Theme.cfg.ccPinned, Theme.ccPinnedDefault)
    readonly property bool moreOpen: Theme.cfg.ccMoreOpen === true
    readonly property real panelHeight: panel.height          // the skin check's fit test reads it
    function togglePin(id) { Theme.setCcPinned(CT.toggle(Theme.cfg.ccPinned, Theme.ccPinnedDefault, id)); }
    function isMore(id) { return cc.moreIds.indexOf(id) >= 0; }
    // a section's two-column tiles that show now (SKIN only once there is a choice)
    function halvesOf(ids) { return CT.halves(ids).filter(id => !(cc.tiles[id] || {}).hidden); }
    // snowmen and loose balls on every screen (the pack's status reports), for the season tile: "1 snowman · 3 balls"
    function snowText() {
        let men = 0, balls = 0;
        const r = Season.reports || {};
        for (const k in r) { men += Number(r[k].snowmen) || 0; balls += Number(r[k].balls) || 0; }
        const out = [];
        if (men) out.push(men + (men === 1 ? " snowman" : " snowmen"));
        if (balls) out.push(balls + (balls === 1 ? " ball" : " balls"));
        return out.join(" · ");
    }
    readonly property real halfW: (body.width - cs.gap) / 2

    // the two-column tiles, by id
    readonly property var tiles: ({
        wifi: { label: "WI-FI", icon: cc.wifiOn ? "wifi" : "wifi-off", sub: cc.wifiOn ? (cc.ssid || "on") : "off", on: cc.wifiOn,
                act: () => cc.run("nmcli radio wifi " + (cc.wifiOn ? "off" : "on")) },
        bluetooth: { label: "BLUETOOTH", icon: "bluetooth", sub: cc.btOn ? "on" : "off", on: cc.btOn,
                     act: () => cc.run("bluetoothctl power " + (cc.btOn ? "off" : "on")) },
        mute: { label: "MUTE", icon: cc.muted ? "volume-mute" : "volume", sub: cc.muted ? "muted" : "sound on", on: cc.muted,
                act: () => { if (cc.sink && cc.sink.audio) cc.sink.audio.muted = !cc.muted; } },
        orrin: { label: OrrinState.assistant, icon: OrrinState.toggleOn ? "mic" : "mic-off", on: OrrinState.toggleOn,
                 sub: !OrrinState.toggleOn ? (OrrinState.docked ? "off" : "off · laptop")
                    : OrrinState.laptopMode ? "on · laptop, until dock change"
                    : OrrinState.online ? "on · listening" : "on · starting…",
                 act: () => OrrinState.toggle() },
        lights: { label: "AMBIENT LIGHTS", on: Govee.mode !== "off", sub: Govee.mode,
                  act: () => Govee.setMode(Govee.mode === "off" ? "auto" : "off") },
        combat: { label: Skin.combat.tile, on: GameMode.active,
                  sub: GameMode.batteryWarn ? Skin.combat.tileOn + " · on battery"
                     : GameMode.active ? Skin.combat.tileOn + " · " + (GameMode.manual ? "manual" : (GameMode.games[0] || "gamemode"))
                     : Theme.cfg.gameAuto ? "auto-detect" : "off",
                  act: () => GameMode.toggle() },
        // the iPad as an extra screen (IPad.qml): "LAN · 192.168.…" / "LINK · 2.4G · 10.42.77.1" when on
        // failed: "FAILED · no hotspot" in the error colour (the card's Details has the rest)
        ipad: { label: "IPAD", icon: "ipad", on: IPad.on, sub: IPad.sub, failed: IPad.failed,
                act: () => IPad.toggle() },
        // the Downloads sorter (Sort.qml): tap pauses / resumes it
        downloads: { label: Skin.sortText("tile"), on: Sort.enabled && !Sort.paused,
                     sub: !Sort.enabled ? "off" : Sort.paused ? Skin.sortText("tilePaused")
                        : Sort.sortedToday > 0 ? Skin.sortText("today", { n: Sort.sortedToday }) : Skin.sortText("tileOn"),
                     act: () => Sort.togglePause() },
        // the other skin, once it's on offer (Skin.switchable; Super+Shift+K does the same)
        skin: { label: "SKIN", on: false, hidden: !Skin.switchable, sub: Skin.labelOf(Skin.current) + " → " + Skin.labelOf(Skin.other),
                act: () => { LauncherState.closeAll(); Skin.toggle(false); } },
        // the season (Season.qml), once unlocked: tap melts every snowball and snowman away (Season.clearSnow)
        season: { label: Season.nameOf(Season.shownId || Season.packId), on: Season.on, hidden: !Season.unlocked,
                  sub: !Season.present ? "off" : cc.snowText() !== "" ? cc.snowText() + " · tap to clear" : "nothing to clear",
                  act: () => Season.clearSnow() }
    })

    // ── Panel ──
    HudFrame {
        id: panel
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 24
        anchors.topMargin: 50
        width: cc.cs.width
        // never past the screen's bottom: the content scrolls then (MORE open on a short screen)
        height: Math.min(body.implicitHeight + 56, cc.height - 50 - 24)
        title: Skin.text.control
        detail: Qt.formatDateTime(new Date(), "hh:mm")

        opacity: cc.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        MouseArea { anchors.fill: parent }   // don't close when clicking inside

        Flickable {
            id: flick
            anchors.fill: parent
            contentWidth: width; contentHeight: body.implicitHeight
            interactive: contentHeight > height
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body
            width: flick.width
            spacing: cc.cs.section

            // Session: icon-only, the name shows beside them on hover
            Row {
                spacing: 8
                SmallButton { id: lockB; text: Skin.text.lockGlyph; onClicked: LockState.requestLock() }
                SmallButton { id: sleepB; text: "☾"; onClicked: { LauncherState.closeAll(); Quickshell.execDetached(["alchemos-govee", "suspend"]); } }
                SmallButton { id: powerB; text: "⏻"; onClicked: LauncherState.togglePower() }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 4
                    text: lockB.hovered ? "LOCK" : sleepB.hovered ? "SLEEP" : powerB.hovered ? "POWER" : ""
                    color: Theme.faint; font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
                }
            }

            // Pinned
            Column {
                width: parent.width
                spacing: cc.cs.section
                Flow {
                    width: parent.width
                    spacing: cc.cs.gap
                    readonly property int n: cc.halvesOf(cc.pins).length    // an odd last tile spans both columns
                    visible: n > 0
                    Repeater { model: cc.halvesOf(cc.pins); delegate: halfTile }
                }
                Repeater { model: CT.wides(cc.pins); delegate: wideSlot }
            }

            // MORE: the rest, folded open in place
            Item {
                id: moreHead
                visible: cc.moreIds.length > 0
                width: parent.width; height: moreText.implicitHeight + 4
                Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: Theme.p(0.2) }
                Text {
                    id: moreText
                    anchors.bottom: parent.bottom
                    text: cc.cs.fold[cc.moreOpen ? 1 : 0] + "  MORE"
                    color: moreMa.containsMouse ? Theme.text : cc.dim
                    font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
                }
                Text {
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    text: cc.moreOpen ? "right-click pins" : cc.moreIds.length + " more"
                    color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 10
                }
                MouseArea { id: moreMa; anchors.fill: parent; anchors.topMargin: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Theme.setCcMoreOpen(!cc.moreOpen) }
            }
            Column {
                visible: cc.moreOpen && cc.moreIds.length > 0
                width: parent.width
                spacing: cc.cs.section
                Flow {
                    width: parent.width
                    spacing: cc.cs.gap
                    readonly property int n: cc.halvesOf(cc.moreIds).length    // an odd last tile spans both columns
                    visible: n > 0
                    Repeater { model: cc.halvesOf(cc.moreIds); delegate: halfTile }
                }
                Repeater { model: CT.wides(cc.moreIds); delegate: wideSlot }
            }
        }
        }
    }

    // the pin mark on a control in MORE (click pins it); right-click anywhere on a control does the same
    component PinMark: Text {
        id: pm
        signal pin()
        text: Style.controlCenter.pin
        color: pmMa.containsMouse ? Theme.primary : Theme.faint
        font.family: Style.fonts.glyph; font.pixelSize: 12
        MouseArea { id: pmMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pm.pin() }
    }
    component PinClick: MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton           // left clicks go on to the control
    }

    // a two-column tile (cc.tiles)
    Component {
        id: halfTile
        Rectangle {
            id: tile
            required property string modelData
            required property int index
            readonly property var t: cc.tiles[modelData] || ({})
            // the last of an odd count takes the whole row: never an empty slot beside it
            readonly property bool lone: parent && parent.n % 2 === 1 && index === parent.n - 1
            width: lone ? body.width : cc.halfW; height: cc.cs.tile
            color: t.on ? (Style.painted ? Theme.mix(Style.paint(index), Theme.deep, 0.35) : Theme.p(0.2)) : Theme.d(0.9)
            radius: Style.round; border.color: t.on ? cc.cyan : Theme.p(0.3)
            border.width: 1
            // the skin's icon for the tile (none in the base look: the text keeps its place)
            SkinIcon {
                id: tileIcon
                anchors.left: parent.left; anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                name: tile.t.icon || ""
                size: cc.cs.icon
                color: tile.t.on ? cc.cyan : Theme.faint
            }
            Column {
                anchors.left: parent.left; anchors.leftMargin: 14 + (tileIcon.present ? tileIcon.size + 10 : 0)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Text { text: tile.t.label || ""; color: tile.t.on ? Theme.text : cc.dim; font.family: Style.fonts.label; font.pixelSize: 13; font.letterSpacing: 2 * Style.tracking }
                Text {
                    // one line, always: a tile never grows past its height
                    text: tile.t.sub || ""; width: tile.width - 28 - (tileIcon.present ? tileIcon.size + 10 : 0); elide: Text.ElideRight
                    maximumLineCount: 1; textFormat: Text.PlainText
                    color: tile.t.failed ? "#ff5f5f" : tile.t.on ? cc.cyan : Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
                }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tile.t.act() }
            PinMark { onPin: cc.togglePin(tile.modelData); visible: cc.isMore(tile.modelData); anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 3; anchors.rightMargin: 6; z: 11 }
            PinClick { onClicked: cc.togglePin(tile.modelData) }
        }
    }

    // a full-width row: VPN, screenshot, a slider, power profiles, links
    Component {
        id: wideSlot
        Item {
            id: slot
            required property string modelData
            readonly property bool inMore: cc.isMore(modelData)
            visible: modelData === "brightness" ? cc.brightness >= 0 : modelData === "power" ? cc.powerProfile !== "" : true
            width: body.width
            height: ld.item ? ld.item.height : 0
            Loader {
                id: ld
                width: parent.width
                sourceComponent: ({ vpn: vpnRow, screenshot: shotRow, volume: volumeRow, brightness: brightRow, power: powerRow, open: openRow })[slot.modelData] || null
            }
            // the pin mark: a tile's top-right corner, or after a row's heading
            PinMark {
                onPin: cc.togglePin(slot.modelData); visible: slot.inMore; z: 11
                x: slot.modelData === "vpn" || slot.modelData === "screenshot" ? slot.width - width - 4 : headMetric.implicitWidth + 8
                y: slot.modelData === "vpn" || slot.modelData === "screenshot" ? 1 : 0
            }
            Text {           // the width of the row's heading (where the pin mark goes)
                id: headMetric
                visible: false
                text: ({ volume: "VOLUME", brightness: "BRIGHTNESS", power: "POWER", open: "OPEN" })[slot.modelData] || ""
                font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
            }
            PinClick { onClicked: cc.togglePin(slot.modelData) }

            // VPN (VPN.qml): tap toggles the picked provider, chips pick one
            Component {
                id: vpnRow
                Rectangle {
                    id: vpnTile
                    readonly property bool on: VPN.connected
                    readonly property bool busy: VPN.busy
                    width: body.width; height: cc.cs.tile
                    color: VPN.blocked ? Qt.rgba(1, 0.37, 0.37, 0.14) : on ? Theme.p(0.2) : busy ? Theme.s(0.1) : Theme.d(0.9)
                    radius: Style.round; border.color: VPN.blocked ? "#ff5f5f" : on ? cc.cyan : busy ? cc.amber : Theme.p(0.3)
                    border.width: 1
                    // Scanning edge while the tunnel comes up / goes down
                    Rectangle {
                        visible: vpnTile.busy
                        width: parent.width * 0.3; height: 2
                        anchors.bottom: parent.bottom
                        color: cc.amber
                        NumberAnimation on x {
                            running: vpnTile.busy && cc.visible
                            from: 0; to: vpnTile.width * 0.7
                            duration: 900; loops: Animation.Infinite; easing.type: Easing.InOutSine
                        }
                    }
                    SkinIcon {
                        id: vpnIcon
                        anchors.left: parent.left; anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        name: "vpn"; size: cc.cs.icon
                        color: VPN.blocked ? "#ff5f5f" : vpnTile.on ? cc.cyan : vpnTile.busy ? cc.amber : Theme.faint
                    }
                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 14 + (vpnIcon.present ? vpnIcon.size + 10 : 0)
                        anchors.right: chips.left; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            text: "VPN · " + VPN.current.name
                            color: vpnTile.on ? Theme.text : cc.dim; font.family: Style.fonts.label; font.pixelSize: 13; font.letterSpacing: 2 * Style.tracking
                        }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: VPN.current.error ? "failed · " + VPN.current.error
                                : VPN.blocked ? "BLOCKED · tap to restore internet"
                                : VPN.state === "disabled" ? "not set up"
                                : VPN.state.toUpperCase() + (VPN.connected && VPN.where() ? " · " + VPN.where() : "")
                            color: VPN.current.error || VPN.blocked ? "#ff5f5f" : vpnTile.on ? cc.cyan : vpnTile.busy ? cc.amber : Theme.faint
                            font.family: Style.fonts.body; font.pixelSize: 11
                        }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (VPN.state !== "disabled") VPN.toggle(VPN.selected)
                    }
                    Row {
                        id: chips
                        anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        visible: VPN.providers.length > 1
                        Repeater {
                            model: VPN.providers
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool sel: VPN.selected === modelData.id
                                width: chipText.implicitWidth + 16; height: 24
                                color: sel ? Theme.p(0.22) : "transparent"
                                radius: Style.round; border.color: sel ? cc.cyan : Theme.p(0.3)
                                opacity: modelData.enabled ? 1 : 0.45
                                Text {
                                    id: chipText
                                    anchors.centerIn: parent
                                    text: modelData.name
                                    color: parent.sel ? Theme.text : cc.dim
                                    font.family: Style.fonts.body; font.pixelSize: 10; font.letterSpacing: 1 * Style.tracking
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    // Can't switch the pick away from a live tunnel; disconnect first
                                    onClicked: if (VPN.active === "") VPN.pick(modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // SCREENSHOT (Shot.qml): tap = region, chips = this monitor / focused window / region → annotate.
            // The panel closes itself first, so it's never in the shot.
            Component {
                id: shotRow
                Rectangle {
                    id: shotTile
                    width: body.width; height: cc.cs.tile
                    color: shotMa.containsMouse ? Theme.p(0.14) : Theme.d(0.9)
                    radius: Style.round; border.color: shotMa.containsMouse ? cc.cyan : Theme.p(0.3)
                    border.width: 1
                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 14
                        anchors.right: shotChips.left; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text { text: "SCREENSHOT"; color: shotMa.containsMouse ? Theme.text : cc.dim; font.family: Style.fonts.label; font.pixelSize: 13; font.letterSpacing: 2 * Style.tracking }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: Shot.last.ok ? "last · " + Shot.last.name.replace(/^(?:alchemos|stark)-|\.png$/g, "") : "tap · select a region"
                            color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
                        }
                    }
                    MouseArea { id: shotMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Shot.take("region") }
                    Row {
                        id: shotChips
                        anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Repeater {
                            model: [["SCREEN", "screen"], ["WINDOW", "window"], ["✎ MARK", "annotate"]]
                            delegate: Rectangle {
                                required property var modelData
                                width: chipLabel.implicitWidth + 16; height: 24
                                color: chipMa.containsMouse ? Theme.p(0.22) : "transparent"
                                radius: Style.round; border.color: chipMa.containsMouse ? cc.cyan : Theme.p(0.3)
                                Text {
                                    id: chipLabel
                                    anchors.centerIn: parent
                                    text: modelData[0]
                                    color: chipMa.containsMouse ? Theme.text : cc.dim
                                    font.family: Style.fonts.body; font.pixelSize: 10; font.letterSpacing: 1 * Style.tracking
                                }
                                MouseArea { id: chipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Shot.take(modelData[1]) }
                            }
                        }
                    }
                }
            }

            // Sliders
            Component {
                id: volumeRow
                Slider {
                    width: body.width
                    label: "VOLUME"
                    value: cc.volume
                    onMoved: v => { if (cc.sink && cc.sink.audio) cc.sink.audio.volume = v; }
                }
            }
            Component {
                id: brightRow
                Slider {
                    width: body.width
                    label: "BRIGHTNESS"
                    value: Math.max(0, cc.brightness)
                    accent: cc.amber
                    onMoved: v => { cc.brightness = v; Quickshell.execDetached(["brightnessctl", "set", Math.max(1, Math.round(v * 100)) + "%"]); }
                }
            }

            // Power profiles (only if available)
            Component {
                id: powerRow
                Column {
                    width: body.width
                    spacing: 8
                    Text { text: "POWER"; color: cc.dim; font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking }
                    Row {
                        spacing: 8
                        Repeater {
                            model: [["power-saver", "SAVER"], ["balanced", "BALANCED"], ["performance", "PERFORMANCE"]]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool on: cc.powerProfile === modelData[0]
                                width: (body.width - 16) / 3; height: 34
                                color: on ? Theme.s(0.2) : "transparent"
                                radius: Style.round; border.color: on ? cc.amber : Theme.p(0.3)
                                Text { anchors.centerIn: parent; text: modelData[1]; color: parent.on ? Theme.text : cc.dim; font.family: Style.fonts.body; font.pixelSize: 10; font.letterSpacing: 1 * Style.tracking }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Quickshell.execDetached(PowerMode.pickProfile(modelData[0])); refreshSoon.restart(); } }
                            }
                        }
                    }
                }
            }

            // Shortcuts
            Component {
                id: openRow
                Column {
                    width: body.width
                    spacing: 6
                    Text { text: "OPEN"; color: cc.dim; font.family: Style.fonts.label; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking }
                    Repeater {
                        model: [
                            [Skin.text.os + " settings", "@settings"],
                            ["Wi-Fi networks", "@settings:NETWORK"],
                            ["Bluetooth devices", "@settings:BLUETOOTH"],
                            ["Displays & monitors", "@settings:DISPLAY"],
                            ["Colors & theme", "@settings:APPEARANCE"],
                            ["Full KDE settings", "systemsettings"]
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: body.width; height: 34
                            color: ma.containsMouse ? Theme.p(0.14) : "transparent"
                            radius: Style.round; border.color: ma.containsMouse ? Theme.p(0.5) : "transparent"
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: "›  " + modelData[0]
                                color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 13
                            }
                            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cc.openApp(modelData[1]) }
                        }
                    }
                }
            }
        }
    }
}
