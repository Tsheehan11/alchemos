// Thin hologram bar across the top of each screen.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "Hypr.js" as Hypr

PanelWindow {
    id: bar
    required property var modelData
    screen: modelData

    readonly property bool isMain: Roles.role(modelData) === "main"
    // This screen's workspaces: its default set + any others currently on it
    readonly property var wsList: {
        const base = Roles.baseWorkspaces(modelData);
        const here = Hyprland.workspaces.values
            .filter(w => w.id > 0 && w.id <= 9 && w.monitor && w.monitor.name === modelData.name)
            .map(w => w.id);
        return Array.from(new Set(base.concat(here))).sort((a, b) => a - b);
    }

    readonly property color cyan: Theme.primary
    readonly property color dim: Theme.dim

    anchors { top: true; left: true; right: true }
    implicitHeight: 34
    color: "transparent"

    // ── Narrow screens (the iPad's 1180–1475 px): Style.barCompactBelow ──
    // Compact: the short clock; the right end's items by Style.barPriority while they fit beside the clock, the
    // rest behind "+N"; the left end drops the preset's name, then the screen's, before it reaches the clock.
    // Everything is measured from implicit widths (never from what's shown), so nothing loops. On a wider
    // bar `kept` is null and every item shows exactly as it always did.
    readonly property bool compact: width > 0 && width < Style.barCompactBelow
    readonly property int gap: 16                      // the least room kept on either side of the clock
    readonly property real sideRoom: width / 2 - clockText.implicitWidth / 2 - gap
    readonly property var kept: {
        if (!compact) return null;
        const items = [["orrin", orrinTxt], ["cpu", cpuStat], ["gpu", gpuStat], ["ram", ramStat], ["battery", batStat],
                       ["vpn", vpnTxt], ["vpn", vpnRow], ["ipad", ipadTxt], ["ipad", ipadRow], ["hyprfix", fixTxt],
                       ["saver", saverTxt], ["peek", peekTxt], ["combat", combatTxt], ["combat", combatRow]];
        const c = items.filter(e => e[1].want).map(e => ({ key: e[0], w: e[1].implicitWidth }));
        for (let i = 0; i < indicatorRep.count; i++) {
            const it = indicatorRep.itemAt(i);
            if (it && it.want) c.push({ key: it.modelData, w: it.implicitWidth });
        }
        const rank = k => { const i = Style.barPriority.indexOf(k); return i < 0 ? 1000 : i; };
        c.sort((a, b) => rank(a.key) - rank(b.key));
        // the stats button: its row + 24 px padding + 8 px from the edge
        const room = sideRoom - 32, sp = stats.spacing;
        const total = c.reduce((s, e, i) => s + e.w + (i ? sp : 0), 0);
        const show = {};
        let used = 0, n = 0;
        if (total <= room) n = c.length;
        else {
            const mark = sp + moreProbe.implicitWidth;
            while (n < c.length && used + (n ? sp : 0) + c[n].w + mark <= room) { used += (n ? sp : 0) + c[n].w; n++; }
        }
        for (let i = 0; i < n; i++) show[c[i].key] = true;
        return { show: show, folded: c.length - n };
    }
    function fits(key) { return !kept || kept.show[key] === true; }
    // the left end: its full width, without the preset's name (holo: the sign alone), without the screen's name
    readonly property real leftFull: 18 + (Style.engraved ? 29 : 0) + presetProbe.implicitWidth + 8
                                     + 18 + screenName.implicitWidth + 18 + wsRow.implicitWidth
    readonly property real leftNoPreset: leftFull - presetProbe.implicitWidth + (Style.engraved ? -7 : signProbe.implicitWidth)
    readonly property bool shortPreset: compact && leftFull > sideRoom
    readonly property bool hideScreenName: compact && leftNoPreset > sideRoom
    // something reaching into the clock's room (the skin check renders narrow bars and fails on it)
    readonly property bool crowded: leftEnd.x + leftEnd.width + gap > clockText.x
                                    || clockText.x + clockText.width + gap > statsBtn.x

    // Minute ticks in combat mode, and on a compact bar (no seconds shown), instead of a redraw every second
    SystemClock { id: clock; precision: GameMode.quiet || bar.compact ? SystemClock.Minutes : SystemClock.Seconds }

    Rectangle {
        visible: !Style.engraved
        anchors.fill: parent
        color: Theme.d(0.85)
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width; height: 1
            color: Theme.p(0.35)
        }
    }
    // engraved: a stone strip with grain and an engraved double line along its foot
    Item {
        id: strip
        visible: Style.engraved && !Style.painted
        anchors.fill: parent
        readonly property color stone: Theme.mix(Theme.bg, Theme.primary, 0.05)
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(strip.stone.r, strip.stone.g, strip.stone.b, 0.9) }
                GradientStop { position: 1; color: Theme.back(0.9) }
            }
        }
        Image { anchors.fill: parent; source: "assets/grain.png"; fillMode: Image.Tile; opacity: Style.grainNow; smooth: false }
        Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: 3; width: parent.width; height: 1; color: Theme.p(0.18) }
        Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: 1; width: parent.width; height: 1; color: Qt.rgba(0, 0, 0, 0.6) }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.p(0.5) }
    }

    // painted: a paper strip with a brush line of the skin's paints along its foot
    Rectangle {
        visible: Style.painted
        anchors.fill: parent
        color: Theme.d(0.94)
        Row {
            anchors.bottom: parent.bottom
            Repeater {
                model: Style.painted ? Style.paints.length * 2 : 0
                delegate: Rectangle {
                    required property int index
                    width: bar.width / (Style.paints.length * 2); height: 3
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Style.paint(index) }
                        GradientStop { position: 0.55; color: Style.paint(index) }
                        GradientStop { position: 1; color: Style.paint(index + 1) }
                    }
                }
            }
        }
    }

    SeasonFrost { edge: "bar" }        // a season's frost along the bar (Season.qml; nothing while off)

    // Left: name + workspace dots
    Row {
        id: leftEnd
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 18

        // The corner sign: the active preset's sign and name, on every bar, following each switch.
        // Engraved skins: a small medallion; the hologram: the skin's mark and the name as text.
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
            readonly property string sign: Theme.activeSign || Skin.text.mark || "◆"
            Rectangle {
                visible: Style.engraved
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 11
                color: Theme.back(0.6)
                border.color: Theme.p(0.7)
                Rectangle { anchors.fill: parent; anchors.margins: 2.5; radius: width / 2; color: "transparent"; border.color: Theme.p(0.25) }
                Text {
                    anchors.centerIn: parent
                    text: parent.parent.sign
                    color: Theme.primary
                    font.family: Style.fonts.signs; font.pixelSize: 13
                }
            }
            Text {
                id: presetName
                anchors.verticalCenter: parent.verticalCenter
                visible: !(bar.shortPreset && Style.engraved)      // compact: the medallion alone…
                text: bar.shortPreset ? parent.sign : presetProbe.text  // …or the sign alone
                color: bar.cyan
                font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking
                font.weight: Style.engraved ? Font.DemiBold : Font.Normal
            }
            // what the preset's name and sign measure in full (the left end's widths)
            Text { id: presetProbe; visible: false; text: (Style.engraved ? "" : parent.sign + " ") + Theme.activeName; font: presetName.font }
            Text { id: signProbe; visible: false; text: parent.sign; font: presetName.font }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 16; color: Theme.p(0.3) }
        }

        Text {
            id: screenName
            anchors.verticalCenter: parent.verticalCenter
            visible: !bar.hideScreenName
            text: bar.isMain ? Skin.text.os : bar.modelData.name
            color: bar.isMain ? bar.cyan : bar.dim
            font.family: bar.isMain ? Style.fonts.display : Style.fonts.label
            font.pixelSize: bar.isMain && Style.display !== Style.mono ? 15 : 13
            font.bold: bar.isMain
            font.letterSpacing: 2 * Style.tracking
        }

        Row {
            id: wsRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: bar.wsList
                delegate: Rectangle {
                    required property var modelData
                    readonly property int ws: modelData
                    readonly property bool active: Hyprland.focusedWorkspace?.id === ws

                    width: 22; height: 22; radius: 11
                    color: Style.painted ? (active ? Style.paint(ws - 1) : Theme.p(0.08)) : active ? Theme.p(0.25) : "transparent"
                    border.color: active ? bar.cyan : Theme.p(Style.painted ? 0.25 : 0.6)
                    border.width: 1
                    Rectangle {      // engraved: a second, inner ring (a little seal)
                        visible: Style.engraved && !Style.painted
                        anchors.fill: parent; anchors.margins: 3
                        radius: width / 2
                        color: "transparent"
                        border.color: parent.active ? Theme.p(0.5) : Theme.p(0.2)
                    }

                    Text {      // the skin's numerals (ALCHEMOS: Roman)
                        anchors.centerIn: parent
                        readonly property bool roman: Style.numerals === "roman"
                        text: Style.numeral(parent.ws)
                        color: parent.active ? Theme.text : Theme.textSoft
                        font.family: roman ? Style.fonts.label : Style.fonts.body
                        font.pixelSize: !roman ? 11 : text.length > 2 ? 8 : 10
                        font.weight: roman ? Font.DemiBold : Font.Normal
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Hyprland.dispatch(Hypr.workspace(parent.ws))
                    }
                }
            }
        }
    }

    // Center: clock
    NumText {
        id: clockText
        anchors.centerIn: parent
        text: Qt.formatDateTime(clock.date, bar.compact ? (Theme.cfg.clock24 ? Style.barCompactClock.h24 : Style.barCompactClock.h12)
                                          : GameMode.quiet ? (Theme.cfg.clock24 ? "hh:mm" : "h:mm AP")
                                                          : (Theme.cfg.clock24 ? "hh:mm:ss" : "h:mm:ss AP"))
        color: Theme.textSoft
        font.family: Style.fonts.numeric
        font.pixelSize: 13
        font.letterSpacing: 2 * Style.tracking
    }

    // Right: stats — click to open the control center
    Rectangle {
        id: statsBtn
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: stats.implicitWidth + 24
        height: 26
        color: statsMa.containsMouse || LauncherState.controlOpen ? Theme.p(0.14) : "transparent"
        radius: Style.round; border.color: statsMa.containsMouse || LauncherState.controlOpen ? Theme.p(0.5) : "transparent"
        border.width: 1

        Row {
            id: stats
            anchors.centerIn: parent
            spacing: 16
            Text {
                id: orrinTxt
                readonly property bool want: bar.isMain
                visible: want && bar.fits("orrin")
                // listening / starting / off glyphs and the name of the persona answering now (the skin's: ☉ ORRIN,
                // ☽ SELENE; legacy ◉ ◌ ○ JARVIS, ◈ ◇ FRIDAY), in its accent; then ON / OFF / ON (LAPTOP, …)
                text: (OrrinState.online ? OrrinState.glyph : OrrinState.toggleOn ? OrrinState.glyphStarting : OrrinState.glyphIdle) + " " + OrrinState.name + " " + OrrinState.stateLabel.toUpperCase()
                color: OrrinState.online ? (OrrinState.laptopMode ? Theme.secondary : OrrinState.accent) : Theme.faint
                font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 1 * Style.tracking
            }
            // readings: the skin's icon + label + value, or "CPU 34%" as always (BarStat.qml)
            BarStat { id: cpuStat; readonly property bool want: true; visible: bar.fits("cpu"); icon: "cpu"; label: "CPU"; value: Math.round(SysStats.cpu * 100) + "%"; color: bar.dim }
            BarStat { id: gpuStat; readonly property bool want: true; visible: bar.fits("gpu"); icon: "gpu"; label: "GPU"; value: SysStats.gpuAvailable ? Math.round(SysStats.gpu * 100) + "%" : "--"; color: bar.dim }
            BarStat { id: ramStat; readonly property bool want: true; visible: bar.fits("ram"); icon: "ram"; label: "RAM"; value: Math.round(SysStats.ram * 100) + "%"; color: bar.dim }
            BarStat {
                id: batStat; readonly property bool want: true; visible: bar.fits("battery")
                icon: "battery"; label: "BAT"; showLabel: false
                value: Math.round(SysStats.battery * 100) + "%"; level: SysStats.battery; charging: SysStats.charging
                color: SysStats.charging ? Theme.good : bar.dim
            }
            Text {
                id: vpnTxt
                readonly property bool want: (VPN.connected || VPN.busy || VPN.blocked) && !Style.hasIcon("vpn")
                visible: want && bar.fits("vpn")
                text: String.fromCodePoint(0xF0582) + " " + (VPN.blocked ? "VPN DOWN · BLOCKED" : VPN.busy ? "VPN…" : (VPN.current.countryCode || "VPN"))
                color: VPN.blocked ? "#ff5f5f" : VPN.busy ? Theme.secondary : bar.cyan
                font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking
            }
            Row {        // the skin's ward icon instead of the nerd glyph
                id: vpnRow
                readonly property bool want: (VPN.connected || VPN.busy || VPN.blocked) && Style.hasIcon("vpn")
                visible: want && bar.fits("vpn")
                spacing: 5
                readonly property color tone: VPN.blocked ? "#ff5f5f" : VPN.busy ? Theme.secondary : bar.cyan
                SkinIcon { anchors.verticalCenter: parent.verticalCenter; name: "vpn"; color: parent.tone; size: 15 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: VPN.blocked ? "DOWN · BLOCKED" : VPN.busy ? "…" : (VPN.current.countryCode || "VPN")
                    color: parent.tone; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking
                }
            }
            // The iPad screen (IPad.qml): "IPAD · LAN / LINK / LINK · 2.4G / TAILNET" while it's on,
            // "IPAD · DISCONNECTED" in the second colour while Moonlight isn't connected
            Text {
                id: ipadTxt
                readonly property bool want: (IPad.on || IPad.busy) && !Style.hasIcon("ipad")
                visible: want && bar.fits("ipad")
                text: IPad.busy ? "IPAD…" : IPad.title
                color: IPad.busy || IPad.disconnected ? Theme.secondary : bar.cyan
                font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking
            }
            Row {
                id: ipadRow
                readonly property bool want: (IPad.on || IPad.busy) && Style.hasIcon("ipad")
                visible: want && bar.fits("ipad")
                spacing: 5
                readonly property color tone: IPad.busy || IPad.disconnected ? Theme.secondary : bar.cyan
                SkinIcon { anchors.verticalCenter: parent.verticalCenter; name: "ipad"; color: parent.tone; size: 15 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: IPad.busy ? "…" : IPad.disconnected ? "DISCONNECTED" : (IPad.label || "IPAD")
                    color: parent.tone; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking
                }
            }
            // Hyprland 0.57 (the unplug-crash fix) out or installed: HyprFix.qml
            Text { id: fixTxt; readonly property bool want: bar.isMain && HyprFix.pending; visible: want && bar.fits("hyprfix"); text: HyprFix.label; color: Theme.secondary; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking }
            Text { id: saverTxt; readonly property bool want: PowerMode.saver; visible: want && bar.fits("saver"); text: "SAVER"; color: Theme.secondary; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking }
            Text { id: peekTxt; readonly property bool want: Peek.active; visible: want && bar.fits("peek"); text: "PEEK"; color: Theme.secondary; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking }
            // combat mode: the skin's combatOn icon and words (text.combat), else the crosshairs glyph
            Text {
                id: combatTxt
                readonly property bool want: GameMode.active && !Style.hasIcon("combatOn")
                visible: want && bar.fits("combat")
                text: String.fromCodePoint(0xF0170) + " " + (GameMode.batteryWarn ? Skin.combat.barBattery : Skin.combat.bar)
                color: GameMode.batteryWarn ? "#ff5f5f" : Theme.secondary
                font.family: Style.fonts.body; font.pixelSize: 12; font.bold: true; font.letterSpacing: 2 * Style.tracking
            }
            Row {
                id: combatRow
                readonly property bool want: GameMode.active && Style.hasIcon("combatOn")
                visible: want && bar.fits("combat")
                spacing: 5
                readonly property color tone: GameMode.batteryWarn ? "#ff5f5f" : Theme.secondary
                SkinIcon { anchors.verticalCenter: parent.verticalCenter; name: "combatOn"; color: parent.tone; size: 15 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: GameMode.batteryWarn ? Skin.combat.barBattery : Skin.combat.bar
                    color: parent.tone; font.family: Style.fonts.label; font.pixelSize: 12; font.bold: true; font.letterSpacing: 2 * Style.tracking
                }
            }
            // the skin's status icons (Style.barIndicators; none in the base look)
            Repeater {
                id: indicatorRep
                model: Style.barIndicators
                delegate: SkinIcon {
                    required property string modelData
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property var st: ({
                        wifi: { name: Indicators.wifi > 0 ? "wifi" : "wifi-off", level: Indicators.wifi, dim: Indicators.wifi <= 0 },
                        bluetooth: { name: "bluetooth", level: 1, dim: !Indicators.btConnected, hide: !Indicators.btOn },
                        volume: { name: Indicators.muted ? "volume-mute" : "volume", level: Indicators.volume, dim: Indicators.muted },
                        mic: { name: Indicators.micMuted ? "mic-off" : "mic", level: 1, dim: false, hide: !Indicators.micMuted },
                        bell: { name: "bell", level: 1, dim: Indicators.dnd }
                    }[modelData] || { name: modelData, level: 1, dim: false })
                    name: st.name; level: st.level
                    readonly property bool want: !st.hide
                    visible: want && bar.fits(modelData)
                    color: st.dim ? Theme.faint : Theme.textSoft
                    size: 16
                    Component.onCompleted: Indicators.show(modelData, 1)
                    Component.onDestruction: Indicators.show(modelData, -1)
                }
            }
            // compact: what didn't fit, folded into one mark (the control center has them all)
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !!bar.kept && bar.kept.folded > 0
                text: "+" + (bar.kept ? bar.kept.folded : 0)
                color: bar.dim
                font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 1 * Style.tracking
            }
        }
        Text { id: moreProbe; visible: false; text: "+99"; font.family: Style.fonts.label; font.pixelSize: 12; font.letterSpacing: 1 * Style.tracking }

        MouseArea {
            id: statsMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: LauncherState.toggleControl()
        }
    }
}
