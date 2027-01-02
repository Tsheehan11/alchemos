// Settings → Display: layout mode (extend / mirror / one screen), per-screen
// resolution + refresh, scale, rotation, on/off and left-to-right order, and what each
// screen's HUD shows (Roles.qml: saved per monitor, applied at once, no keep/revert).
// The work (apply, 15 s keep-or-revert, saving) lives in Displays.qml; which profile
// (home desk, laptop only, the TV, …) the changes are saved to lives in Profiles.qml.
import QtQuick
import Quickshell
import Quickshell.Io
import "ProfileLogic.js" as Logic

Column {
    id: dp
    spacing: 16

    readonly property string laptop: "eDP-1"

    property var mons: []          // hyprctl monitors all -j
    property var edits: ({})       // name → { mode, scale, transform, enabled }
    property var order: []         // names, left → right
    property string layout: "extend"
    property string selName: ""
    property string status: ""
    property string loadedRules: ""   // rules() as loaded, so APPLY knows whether the monitors changed

    // The iPad screen (alchemos-ipad): always shown, greyed while it's off (its saved place, resolution,
    // orientation and scale stay editable, with an ON button). It's not part of the profile's
    // arrangement or layout mode: it sits against a side of one of these screens (drag it there), and
    // alchemos-ipad saves its resolution, orientation, scale and place per setup (docked / laptop only).
    readonly property string ipadName: "IPAD"
    property var ipadMon: null       // its hyprctl entry while it's on
    property var ipad: null          // `alchemos-ipad layout get` (works while it's off too)
    property var ipadEdit: null      // { resolution, orientation, scale, anchor, side, offset }
    readonly property bool ipadShown: ipadEdit !== null
    readonly property bool ipadOn: ipadMon !== null && ipadEdit !== null
    readonly property bool ipadSel: selName === ipadName

    readonly property var sel: mons.find(m => m.name === selName) || null
    readonly property var selEdit: edits[selName] || null
    readonly property bool hasExternal: mons.some(m => m.name !== laptop)

    readonly property var scales: [1, 1.25, 1.5, 1.6, 2]
    readonly property var rotations: ["NORMAL", "90°", "180°", "270°"]
    readonly property var layoutNames: ({ extend: "EXTEND", mirror: "MIRROR", external: "EXTERNAL ONLY", laptop: "LAPTOP ONLY" })

    onVisibleChanged: if (visible) refresh()
    function refresh() { poll.running = true; }

    // The iPad screen turning on or off: re-read (its box lights up or greys out)
    Connections {
        target: IPad
        function onOnChanged() { later.restart(); }
    }
    // Re-read after any change settles (revert, keep, plug/unplug)
    Connections {
        target: Displays
        function onPendingChanged() { if (!Displays.pending) later.restart(); }
    }
    Timer { id: later; interval: 1500; onTriggered: dp.refresh() }
    property alias later: later
    // A profile switch (hotplug) changes the screens under us
    Connections {
        target: Profiles
        function onKeyChanged() { later.restart(); }
    }

    Process {
        id: poll
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { dp.load(JSON.parse(text)); } catch (e) { dp.status = "Couldn't read monitors"; }
            }
        }
    }

    function modeOf(m) { return m.width + "x" + m.height + "@" + Number(m.refreshRate).toFixed(2); }
    function modesOf(m) {
        const out = [];
        for (const s of (m.availableModes || [])) {
            const v = s.replace("Hz", "");
            if (out.indexOf(v) < 0) out.push(v);
        }
        const cur = dp.edits[m.name] ? dp.edits[m.name].mode : modeOf(m);
        if (out.indexOf(cur) < 0) out.unshift(cur);
        return out;
    }
    function keyOf(m) { return m.name === dp.laptop ? m.name : "desc:" + m.description; }
    function prettyMode(mode) {
        const [res, hz] = mode.split("@");
        return res.replace("x", " × ") + "  @ " + Math.round(Number(hz)) + " Hz";
    }
    function aspect(mode) {
        const [w, h] = mode.split("@")[0].split("x").map(Number);
        const r = w / h;
        const known = [[16 / 9, "16:9"], [16 / 10, "16:10"], [4 / 3, "4:3"], [5 / 4, "5:4"], [21 / 9, "21:9"], [32 / 9, "32:9"], [3 / 2, "3:2"]];
        let best = known[0];
        for (const k of known) if (Math.abs(k[0] - r) < Math.abs(best[0] - r)) best = k;
        return Math.abs(best[0] - r) < 0.03 ? best[1] : r.toFixed(2) + ":1";
    }

    function load(list) {
        dp.ipadMon = list.find(m => Logic.isVirtual(m)) || null;
        ipadPoll.running = true;           // on or off: its saved layout for this setup
        list = Logic.real(list);    // the iPad screen keeps its own place (below), never in the profile
        dp.mons = list;
        const e = {};
        for (const m of list) {
            // A mirrored screen reports the source's geometry; use its own best mode instead
            const mirrored = m.mirrorOf !== undefined && m.mirrorOf !== "none" && m.mirrorOf !== "";
            e[m.name] = {
                mode: mirrored && m.availableModes && m.availableModes.length ? m.availableModes[0].replace("Hz", "") : modeOf(m),
                scale: m.scale, transform: m.transform,
                // Monitors switched off by "laptop only" still count as part of the arrangement
                enabled: m.name === dp.laptop ? true : !(m.disabled && Displays.active !== "laptop")
            };
        }
        dp.edits = e;
        dp.order = list.slice().sort((a, b) => a.x - b.x).map(m => m.name);
        dp.layout = Displays.active;
        if (!dp.sel && !dp.ipadSel) dp.selName = dp.order[0] || "";
        dp.loadedRules = JSON.stringify(dp.rules());
    }

    Process {
        id: ipadPoll
        command: ["alchemos-ipad", "layout", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const v = JSON.parse(text);
                    if (v.ok) { dp.ipad = v; dp.ipadEdit = Object.assign({}, v.layout); }
                } catch (e) {}
            }
        }
    }
    Process {
        id: ipadSet
        stdout: StdioCollector {
            onStreamFinished: {
                let v = {};
                try { v = JSON.parse(text); } catch (e) {}
                if (!v.ok) dp.status = "iPad screen: " + (v.error || "not applied");
                dp.later.restart();
            }
        }
    }

    // ── The iPad screen: size, place, snapping ──
    // Logical size (battery saver keeps it: alchemos-ipad lowers the resolution, not the size)
    function ipadRes() {
        const e = dp.ipadEdit;
        if (!e) return [0, 0];
        const [w, h] = e.resolution.split("x").map(Number);
        return e.orientation === "portrait" ? [h, w] : [w, h];
    }
    function ipadSize() { const [w, h] = dp.ipadRes(); return dp.ipadEdit ? [Math.round(w / dp.ipadEdit.scale), Math.round(h / dp.ipadEdit.scale)] : [0, 0]; }
    function rectOf(name, pos) { const s = dp.sizeOf(name); return [pos[name][0], pos[name][1], s[0], s[1]]; }
    function overlaps(a, b) { return a[0] < b[0] + b[2] && b[0] < a[0] + a[2] && a[1] < b[1] + b[3] && b[1] < a[1] + a[3]; }
    function keyOfName(n) { const m = dp.mons.find(x => x.name === n); return m ? dp.keyOf(m) : ""; }
    // Where it sits: the same rule as alchemos-ipad's place(): against its anchor screen's side,
    // moved along it by offset (still touching); no anchor or an overlap = right of the rightmost
    function ipadRect() {
        const e = dp.ipadEdit, pos = dp.positions(), on = Object.keys(pos);
        if (!e || !on.length) return null;
        const [w, h] = dp.ipadSize();
        const rects = on.map(n => dp.rectOf(n, pos));
        const right = rects.reduce((a, r) => r[0] + r[2] > a[0] + a[2] ? r : a);
        const an = on.find(n => e.anchor !== "" && dp.keyOfName(n) === e.anchor);
        const a = an ? dp.rectOf(an, pos) : right, side = an ? e.side : "right";
        let off = an ? e.offset : 0, x, y;
        if (side === "right" || side === "left") {
            off = Math.max(-(h - 1), Math.min(a[3] - 1, off));
            x = side === "right" ? a[0] + a[2] : a[0] - w; y = a[1] + off;
        } else {
            off = Math.max(-(w - 1), Math.min(a[2] - 1, off));
            x = a[0] + off; y = side === "top" ? a[1] - h : a[1] + a[3];
        }
        if (rects.some(r => dp.overlaps([x, y, w, h], r))) { x = right[0] + right[2]; y = right[1]; }
        return [x, y, w, h];
    }
    // Dropped with its corner at (x, y): the nearest spot touching a side of a screen, overlapping none
    function ipadSnap(x, y) {
        const pos = dp.positions(), on = Object.keys(pos);
        const [w, h] = dp.ipadSize();
        const rects = on.map(n => dp.rectOf(n, pos));
        let best = null;
        for (const n of on) {
            const a = dp.rectOf(n, pos);
            for (const side of ["right", "left", "top", "bottom"]) {
                const across = side === "right" || side === "left";
                let off = Math.round(across ? y - a[1] : x - a[0]);
                off = across ? Math.max(-(h - 1), Math.min(a[3] - 1, off)) : Math.max(-(w - 1), Math.min(a[2] - 1, off));
                const cx = across ? (side === "right" ? a[0] + a[2] : a[0] - w) : a[0] + off;
                const cy = across ? a[1] + off : (side === "top" ? a[1] - h : a[1] + a[3]);
                if (rects.some(r => dp.overlaps([cx, cy, w, h], r))) continue;
                const d = Math.hypot(cx - x, cy - y);
                if (!best || d < best.d) best = { d: d, anchor: dp.keyOfName(n), side: side, offset: off };
            }
        }
        if (best) dp.setIpad({ anchor: best.anchor, side: best.side, offset: best.offset });
    }
    function setIpad(patch) { dp.ipadEdit = Object.assign({}, dp.ipadEdit, patch); }
    function ipadScales(res) { return dp.ipad && dp.ipad.scales ? (dp.ipad.scales[res] || []) : []; }
    // off too: alchemos-ipad saves it for the next time it turns on
    function ipadIsDirty() { return dp.ipadShown && dp.ipad !== null && JSON.stringify(dp.ipadEdit) !== JSON.stringify(dp.ipad.layout); }
    // A new resolution keeps the scale when it gives whole pixels there, else the one whose logical size is
    // closest to today's (2360x1640 at 1.6 → 1770x1230 at 1.2: the same 1475x1025, so nothing moves)
    function ipadSetRes(res) {
        const sc = dp.ipadScales(res);
        const lw = Math.max(...dp.ipadSize()), w = Math.max(...String(res).split("x").map(Number));     // long sides (portrait too)
        const s = sc.indexOf(dp.ipadEdit.scale) >= 0 ? dp.ipadEdit.scale
                : sc.reduce((best, v) => Math.abs(w / v - lw) < Math.abs(w / best - lw) ? v : best, sc[sc.length - 1]);
        dp.setIpad({ resolution: res, scale: s });
    }

    function setEdit(name, patch) {
        const e = Object.assign({}, dp.edits);
        e[name] = Object.assign({}, e[name], patch);
        dp.edits = e;
    }
    function move(name, dir) {
        const o = dp.order.slice();
        const i = o.indexOf(name), j = i + dir;
        if (i < 0 || j < 0 || j >= o.length) return;
        o[i] = o[j]; o[j] = name;
        dp.order = o;
    }

    // Effective on-screen size (after scale + rotation)
    function sizeOf(name) {
        const ed = dp.edits[name];
        const [res] = ed.mode.split("@");
        let [w, h] = res.split("x").map(Number);
        if (ed.transform % 2 === 1) [w, h] = [h, w];
        return [Math.round(w / ed.scale), Math.round(h / ed.scale)];
    }
    function inLayout(name) { return !!dp.edits[name] && dp.edits[name].enabled; }
    function isOn(name) {
        if (!dp.edits[name]) return false;
        if (dp.layout === "external") return name !== dp.laptop && dp.edits[name].enabled;
        if (dp.layout === "laptop") return name === dp.laptop;
        return dp.edits[name].enabled;
    }
    // Left → right, vertically centred
    function positions() {
        const on = dp.order.filter(n => inLayout(n));
        const sizes = on.map(n => sizeOf(n));
        const maxH = Math.max(1, ...sizes.map(s => s[1]));
        const pos = {};
        let x = 0;
        on.forEach((n, i) => { pos[n] = [x, Math.round((maxH - sizes[i][1]) / 2)]; x += sizes[i][0]; });
        return pos;
    }
    // The saved arrangement (the layout mode is applied on top by Displays)
    function rules() {
        const pos = positions();
        return dp.order.map(n => {
            const m = dp.mons.find(x => x.name === n), ed = dp.edits[n];
            if (!inLayout(n)) return keyOf(m) + ",disable";
            return keyOf(m) + "," + ed.mode + "," + pos[n][0] + "x" + pos[n][1] + "," + ed.scale + ",transform," + ed.transform;
        });
    }

    // What a screen shows (Roles.qml), by its description so it works for screens that are off too
    function descFor(name) {
        if (Logic.isVirtual(name)) return "name:" + name;     // the iPad screen has no description (Roles.descOf)
        const m = dp.mons.find(x => x.name === name); return m ? m.description : "";
    }
    // The laptop has a second pick for when it's on its own (Roles.keyOf): "<desc>@solo"
    function keyFor(name) { const d = dp.descFor(name); return d && name === dp.laptop && !Roles.docked ? d + "@solo" : d; }
    function pickFor(name) { return Roles.pickOf(dp.keyFor(name)); }
    function roleRows(name) {
        const d = dp.descFor(name);
        if (name !== dp.laptop) return [{ label: "", key: d, now: true }];
        return [{ label: "DOCKED", key: d, now: Roles.docked }, { label: "UNDOCKED", key: d + "@solo", now: !Roles.docked }];
    }
    function showsFor(name) {
        const s = Quickshell.screens.find(x => x.name === name);
        const p = dp.pickFor(name);
        return s ? Roles.shows(s) : (p === "auto" ? "none" : p);
    }
    function roleLabel(name) { return (dp.pickFor(name) === "auto" ? "◇ " : "◆ ") + dp.showsFor(name).toUpperCase(); }

    function apply() {
        const ipadDirty = dp.ipadIsDirty();
        if (ipadDirty) { ipadSet.command = ["alchemos-ipad", "layout", "set", JSON.stringify(dp.ipadEdit)]; ipadSet.running = true; }
        // Only the iPad screen changed: it's applied at once, no keep / revert for the monitors
        if (ipadDirty && JSON.stringify(dp.rules()) === dp.loadedRules && dp.layout === Displays.active) { dp.status = ""; return; }
        if (!dp.order.some(n => dp.isOn(n))) { dp.status = "At least one screen has to stay on"; return; }
        dp.status = "";
        Displays.apply(dp.rules(), dp.layout);
    }

    // ── Active profile ──
    Text { text: "DISPLAY PROFILE"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
    Column {
        width: parent.width
        spacing: 6
        Text {
            width: parent.width; elide: Text.ElideRight
            text: Profiles.name + (Profiles.saved ? "" : "  ·  DEFAULTS")
            color: Theme.primary; font.family: Style.fonts.body; font.pixelSize: 15; font.letterSpacing: 2 * Style.tracking
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 12
            text: {
                const p = Profiles.current;
                if (!p) return "";
                return dp.layoutNames[p.layout] + "  ·  " + OrrinState.assistant + " " + (p.orrin ? "ON" : "OFF")
                    + "  ·  STRIP " + String(p.govee).toUpperCase() + "  ·  BATTERY SAVER " + (p.saver ? "ON" : "OFF");
            }
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
            text: "Chosen by what's plugged in, and applied by itself when that changes. APPLY + KEEP below saves into this profile only."
        }
    }
    // The profile's own theme: FOLLOW = the global one (APPEARANCE); a preset = this profile always shows it
    Text { visible: Theme.cfg.advancedSettings; text: "DISPLAY THEME"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
    Flow {
        visible: Theme.cfg.advancedSettings
        width: parent.width
        spacing: 10
        SmallButton {
            text: "FOLLOW"
            active: !Profiles.ownTheme          // also a saved preset this skin lacks (it follows)
            onClicked: Profiles.setTheme(Profiles.key, "follow")
        }
        Repeater {
            model: Theme.allPresets
            delegate: SmallButton {
                required property var modelData
                text: (modelData.glyph ? Namer.signOf(modelData) + " " : "") + (modelData.label || modelData.name)
                active: Profiles.ownTheme && Profiles.themeInfo.preset.name === modelData.name
                onClicked: Profiles.setTheme(Profiles.key, modelData.name)
            }
        }
    }
    Text {
        visible: Theme.cfg.advancedSettings
        width: parent.width; wrapMode: Text.WordWrap
        color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
        text: Profiles.ownTheme
            ? Profiles.name + " always shows " + Profiles.themeInfo.preset.name + ". Picking a preset in APPEARANCE while it's active changes this one."
            : Profiles.themeInfo.missing !== ""
            ? Profiles.name + " keeps " + Profiles.themeInfo.missing + ", which this skin doesn't have: it follows the theme here."
            : "Follows the theme picked in APPEARANCE."
    }
    Row {
        visible: Theme.cfg.advancedSettings
        spacing: 10
        SmallButton { text: "SAVE CURRENT AS THIS PROFILE"; onClicked: Profiles.saveCurrent() }
        ConfirmButton { label: "RESET PROFILE"; onConfirmed: { Profiles.reset(); dp.later.restart(); } }
    }
    Text {
        visible: Profiles.status !== ""
        width: parent.width; wrapMode: Text.Wrap
        text: Profiles.status
        color: Theme.secondary; font.family: Style.fonts.body; font.pixelSize: 12
    }

    // ── Layout mode ──
    Text { text: "WHAT THE SCREENS SHOW"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
    Row {
        spacing: 10
        visible: dp.hasExternal
        Repeater {
            model: ["extend", "mirror", "external", "laptop"]
            delegate: SmallButton {
                required property var modelData
                text: dp.layoutNames[modelData]
                active: dp.layout === modelData
                onClicked: dp.layout = modelData
            }
        }
    }
    Text {
        width: parent.width
        wrapMode: Text.WordWrap
        color: Theme.textSoft; font.family: Style.fonts.body; font.pixelSize: 12
        text: !dp.hasExternal ? "Only the laptop screen is connected. Plug in the monitors to get extend / mirror / external-only."
            : dp.layout === "extend" ? "Every screen is its own desktop. MOVE LEFT / RIGHT below sets the order."
            : dp.layout === "mirror" ? "Every screen shows the main monitor (same picture everywhere)."
            : dp.layout === "external" ? "Laptop screen turns off while docked — handy with the lid closed. It comes back the moment you unplug."
            : "Monitors turn off, laptop screen only."
    }

    // ── Arrangement preview (click a screen to edit it) ──
    Item {
        id: preview
        width: parent.width; height: 200
        readonly property var pos: dp.positions()
        readonly property var on: dp.order.filter(n => dp.isOn(n))
        readonly property bool mirror: dp.layout === "mirror"
        // the iPad screen, where it sits (not in mirror mode: it isn't mirrored)
        readonly property var ipadR: dp.ipadShown && !mirror ? dp.ipadRect() : null
        readonly property real minX: ipadR ? Math.min(0, ipadR[0]) : 0
        readonly property real minY: ipadR ? Math.min(0, ipadR[1]) : 0
        readonly property real totalW: Math.max(1, ...on.map(n => (mirror ? 0 : (pos[n] ? pos[n][0] : 0)) + dp.sizeOf(n)[0]), ipadR ? ipadR[0] + ipadR[2] : 0) - minX
        readonly property real totalH: Math.max(1, ...on.map(n => (mirror ? 0 : (pos[n] ? pos[n][1] : 0)) + dp.sizeOf(n)[1]), ipadR ? ipadR[1] + ipadR[3] : 0) - minY
        readonly property real k: Math.min((width - 40) / totalW, (height - 40) / totalH)
        readonly property real ox: 20 + (width - 40 - totalW * k) / 2     // where x = minX is drawn
        readonly property real oy: 20 + (height - 40 - totalH * k) / 2

        Rectangle { anchors.fill: parent; color: Theme.d(0.5); border.color: Theme.p(0.15) }

        Repeater {
            model: dp.order
            delegate: Rectangle {
                id: box
                required property var modelData
                readonly property bool on: dp.isOn(modelData)
                readonly property var sz: dp.edits[modelData] ? dp.sizeOf(modelData) : [0, 0]
                readonly property var pp: preview.pos[modelData] || [0, 0]
                readonly property int stack: preview.on.indexOf(modelData)
                visible: on
                x: preview.ox + (preview.mirror ? stack * 10 : (pp[0] - preview.minX) * preview.k)
                y: preview.oy + (preview.mirror ? stack * 10 : (pp[1] - preview.minY) * preview.k)
                width: Math.max(10, sz[0] * preview.k - 4); height: Math.max(10, sz[1] * preview.k - 4)
                color: dp.selName === modelData ? Theme.p(0.22) : Theme.d(0.92)
                border.color: dp.selName === modelData ? Theme.primary : Theme.p(0.45)
                border.width: dp.selName === modelData ? 2 : 1
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: box.modelData === dp.laptop ? "LAPTOP" : "MONITOR " + (dp.order.filter(n => n !== dp.laptop).indexOf(box.modelData) + 1); color: Theme.text; font.family: Style.fonts.body; font.pixelSize: 12 }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: dp.edits[box.modelData] ? dp.edits[box.modelData].mode.split("@")[0] + " · " + dp.aspect(dp.edits[box.modelData].mode) : ""; color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 10 }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: dp.roleLabel(box.modelData); color: Theme.secondary; font.family: Style.fonts.body; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: dp.selName = box.modelData }
            }
        }
        // The iPad screen: marked in the skin's second colour (and its icon); drag it to any side
        Rectangle {
            id: ipadBox
            visible: preview.ipadR !== null
            readonly property var r: preview.ipadR || [0, 0, 0, 0]
            x: preview.ox + (r[0] - preview.minX) * preview.k
            y: preview.oy + (r[1] - preview.minY) * preview.k
            width: Math.max(10, r[2] * preview.k - 4); height: Math.max(10, r[3] * preview.k - 4)
            color: dp.ipadSel ? Theme.s(0.2) : Theme.d(0.92)
            border.color: dp.ipadOn ? Theme.secondary : Theme.faint
            border.width: dp.ipadSel ? 2 : 1
            opacity: ipadDrag.drag.active ? 0.35 : dp.ipadOn ? 1 : 0.55     // greyed while it's off
            Behavior on x { enabled: !ipadDrag.drag.active; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: !ipadDrag.drag.active; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Column {
                anchors.centerIn: parent
                spacing: 2
                SkinIcon { anchors.horizontalCenter: parent.horizontalCenter; visible: present && ipadBox.height > 60; name: "ipad"; size: 14; color: Theme.secondary }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: dp.ipadOn ? "IPAD" : "IPAD · OFF"; color: dp.ipadOn ? Theme.secondary : Theme.dim; font.family: Style.fonts.body; font.pixelSize: 12; font.letterSpacing: 2 * Style.tracking }
                Text { anchors.horizontalCenter: parent.horizontalCenter; visible: ipadBox.height > 44; text: dp.ipadEdit ? dp.ipadRes().join("x") : ""; color: Theme.dim; font.family: Style.fonts.body; font.pixelSize: 10 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; visible: ipadBox.height > 58; text: dp.roleLabel(dp.ipadName); color: Theme.secondary; font.family: Style.fonts.body; font.pixelSize: 10; font.letterSpacing: 2 * Style.tracking }
            }
            MouseArea {
                id: ipadDrag
                anchors.fill: parent
                cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                drag.target: ipadGhost
                onPressed: { ipadGhost.x = ipadBox.x; ipadGhost.y = ipadBox.y; dp.selName = dp.ipadName; }
                onReleased: {
                    if (Math.abs(ipadGhost.x - ipadBox.x) < 2 && Math.abs(ipadGhost.y - ipadBox.y) < 2) return;   // a click
                    dp.ipadSnap((ipadGhost.x - preview.ox) / preview.k + preview.minX, (ipadGhost.y - preview.oy) / preview.k + preview.minY);
                }
            }
        }
        Rectangle {
            id: ipadGhost
            visible: ipadDrag.drag.active
            width: ipadBox.width; height: ipadBox.height
            color: Theme.s(0.15); border.color: Theme.secondary; border.width: 1
        }
        Text {
            anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: 8
            text: dp.ipadShown && !preview.mirror ? "CLICK A SCREEN TO EDIT IT  ·  DRAG THE IPAD TO ANY SIDE" : "CLICK A SCREEN TO EDIT IT"; color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 9; font.letterSpacing: 2 * Style.tracking
        }
    }

    // ── Selected screen ──
    Column {
        width: parent.width
        spacing: 10
        visible: dp.sel !== null && dp.selEdit !== null

        Text {
            text: dp.sel ? (dp.sel.name === dp.laptop ? "LAPTOP SCREEN" : dp.sel.description.toUpperCase()) + "  ·  " + dp.sel.name : ""
            color: Theme.primary; font.family: Style.fonts.body; font.pixelSize: 13; font.letterSpacing: 2 * Style.tracking
            width: parent.width; elide: Text.ElideRight
        }
        // What this screen's HUD shows: live, no APPLY / KEEP
        Text { text: "HUD ON THIS SCREEN  ·  APPLIES NOW"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
        Repeater {
            model: dp.roleRows(dp.selName)
            delegate: Row {
                id: roleRow
                required property var modelData
                spacing: 8
                Text {
                    visible: roleRow.modelData.label !== ""
                    width: 150; anchors.verticalCenter: parent.verticalCenter
                    text: roleRow.modelData.label + (roleRow.modelData.now ? "  · NOW" : "")
                    color: roleRow.modelData.now ? Theme.primary : Theme.dim
                    font.family: Style.fonts.body; font.pixelSize: 11; font.letterSpacing: 2 * Style.tracking
                }
                Repeater {
                    model: Roles.picks
                    delegate: SmallButton {
                        required property var modelData
                        text: modelData.toUpperCase()
                        active: Roles.pickOf(roleRow.modelData.key) === modelData
                        onClicked: Roles.setDesc(roleRow.modelData.key, modelData)
                    }
                }
            }
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
            text: (dp.layout === "mirror" ? "Mirrored screens show what the source screen is set to. " : "")
                + (dp.pickFor(dp.selName) === "auto"
                   ? "AUTO (◇) goes by position: left monitor CLOCK, middle STATS, laptop MUSIC, others NONE. Showing " + dp.showsFor(dp.selName).toUpperCase() + " now. "
                   : "Saved for this monitor wherever it's plugged in. ")
                + (dp.selName === dp.laptop ? "UNDOCKED is the laptop on its own (AUTO = CLOCK). " : "")
                + "Workspaces stay put."
        }
        Toggle {
            width: parent.width
            visible: dp.sel !== null && dp.sel.name !== dp.laptop && dp.layout !== "laptop"
            label: "Use this monitor"
            hint: "Off = this monitor stays dark"
            checked: dp.selEdit ? dp.selEdit.enabled : false
            onToggled: dp.setEdit(dp.selName, { enabled: !dp.selEdit.enabled })
        }
        Stepper {
            width: parent.width
            label: "Resolution & refresh"
            hint: dp.selEdit ? "Aspect ratio " + dp.aspect(dp.selEdit.mode) + " — lower resolution = bigger + softer" : ""
            valueText: dp.selEdit ? dp.prettyMode(dp.selEdit.mode) : ""
            onDec: { const l = dp.modesOf(dp.sel); dp.setEdit(dp.selName, { mode: l[Math.min(l.length - 1, l.indexOf(dp.selEdit.mode) + 1)] }); }
            onInc: { const l = dp.modesOf(dp.sel); dp.setEdit(dp.selName, { mode: l[Math.max(0, l.indexOf(dp.selEdit.mode) - 1)] }); }
        }
        Stepper {
            width: parent.width
            label: "Scale"
            hint: "Bigger = larger text and windows, same sharpness"
            valueText: dp.selEdit ? Math.round(dp.selEdit.scale * 100) + "%" : ""
            onDec: { const i = dp.scales.indexOf(dp.selEdit.scale); dp.setEdit(dp.selName, { scale: dp.scales[Math.max(0, (i < 0 ? 1 : i) - 1)] }); }
            onInc: { const i = dp.scales.indexOf(dp.selEdit.scale); dp.setEdit(dp.selName, { scale: dp.scales[Math.min(dp.scales.length - 1, i + 1)] }); }
        }
        Stepper {
            width: parent.width
            label: "Rotation"
            hint: "90° / 270° for a vertical monitor"
            valueText: dp.selEdit ? dp.rotations[dp.selEdit.transform % 4] : ""
            onDec: dp.setEdit(dp.selName, { transform: (dp.selEdit.transform + 3) % 4 })
            onInc: dp.setEdit(dp.selName, { transform: (dp.selEdit.transform + 1) % 4 })
        }
        Row {
            spacing: 10
            visible: dp.layout === "extend" || dp.layout === "external"
            SmallButton { text: "◀ MOVE LEFT"; onClicked: dp.move(dp.selName, -1) }
            SmallButton { text: "MOVE RIGHT ▶"; onClicked: dp.move(dp.selName, 1) }
        }
    }

    // ── The iPad screen, when it's picked ──
    Column {
        width: parent.width
        spacing: 10
        visible: dp.ipadSel && dp.ipadShown

        Text {
            width: parent.width; elide: Text.ElideRight
            text: "IPAD SCREEN  ·  " + (dp.ipadOn ? dp.ipadName : "OFF") + "  ·  SAVED FOR " + (dp.ipad && dp.ipad.setup === "docked" ? "DOCKED" : "LAPTOP ONLY")
            color: dp.ipadOn ? Theme.secondary : Theme.dim; font.family: Style.fonts.body; font.pixelSize: 13; font.letterSpacing: 2 * Style.tracking
        }
        // on / off from here too (the control center tile does the same)
        Row {
            spacing: 10
            SmallButton {
                text: IPad.busy ? "…" : IPad.on ? "TURN OFF" : "TURN ON"
                active: !IPad.on && !IPad.busy
                onClicked: if (!IPad.busy) IPad.toggle()
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: IPad.sub; color: IPad.failed ? "#ff5f5f" : IPad.on ? Theme.secondary : Theme.faint
                font.family: Style.fonts.body; font.pixelSize: 11; elide: Text.ElideRight; maximumLineCount: 1
                width: dp.width - 200
            }
        }
        Text { text: "HUD ON THIS SCREEN  ·  APPLIES NOW"; color: Theme.dim; font.family: Style.fonts.display; font.pixelSize: Style.display !== Style.mono ? 13 : 11; font.letterSpacing: 3 * Style.tracking }
        Row {
            spacing: 8
            Repeater {
                model: Roles.picks
                delegate: SmallButton {
                    required property var modelData
                    text: modelData.toUpperCase()
                    active: Roles.pickOf("name:" + dp.ipadName) === modelData
                    onClicked: Roles.setDesc("name:" + dp.ipadName, modelData)
                }
            }
        }
        Stepper {
            width: parent.width
            label: "Resolution"
            hint: "The iPad's own panel is the first; lower = lighter to stream, softer"
            valueText: dp.ipadEdit ? dp.ipadEdit.resolution.replace("x", " × ") : ""
            onDec: { const l = dp.ipad.resolutions; dp.ipadSetRes(l[Math.min(l.length - 1, l.indexOf(dp.ipadEdit.resolution) + 1)]); }
            onInc: { const l = dp.ipad.resolutions; dp.ipadSetRes(l[Math.max(0, l.indexOf(dp.ipadEdit.resolution) - 1)]); }
        }
        Stepper {
            width: parent.width
            label: "Orientation"
            hint: "How you hold the iPad"
            valueText: dp.ipadEdit ? dp.ipadEdit.orientation.toUpperCase() : ""
            onDec: dp.setIpad({ orientation: dp.ipadEdit.orientation === "portrait" ? "landscape" : "portrait" })
            onInc: dp.setIpad({ orientation: dp.ipadEdit.orientation === "portrait" ? "landscape" : "portrait" })
        }
        Stepper {
            width: parent.width
            label: "Scale"
            hint: "Only scales that give whole pixels at this resolution"
            valueText: dp.ipadEdit ? Math.round(dp.ipadEdit.scale * 100) + "%" : ""
            onDec: { const l = dp.ipadScales(dp.ipadEdit.resolution); dp.setIpad({ scale: l[Math.max(0, l.indexOf(dp.ipadEdit.scale) - 1)] }); }
            onInc: { const l = dp.ipadScales(dp.ipadEdit.resolution); dp.setIpad({ scale: l[Math.min(l.length - 1, l.indexOf(dp.ipadEdit.scale) + 1)] }); }
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            color: Theme.faint; font.family: Style.fonts.body; font.pixelSize: 11
            text: (dp.ipadOn ? "" : "It's off: APPLY saves these for the next time it turns on. ")
                + (preview.mirror ? "Mirror mode leaves the iPad screen out; it keeps its own place. " : "Drag it to any side of a screen. ")
                + "Set Moonlight's resolution to " + dp.ipadRes().join(" × ") + " (custom) to fill the iPad. "
                + "On battery saver it keeps this size at a lower resolution and 30 Hz. "
                + "APPLY changes it at once (no keep / revert); it never changes the display profile."
        }
    }

    // ── Apply ──
    Row {
        spacing: 10
        SmallButton { text: Displays.pending ? "KEEP (" + Displays.countdown + ")" : "APPLY"; active: true; onClicked: Displays.pending ? Displays.keep() : dp.apply() }
        SmallButton { visible: Displays.pending; text: "REVERT"; onClicked: Displays.revert() }
        SmallButton { visible: !Displays.pending; text: "UNDO EDITS"; onClicked: dp.refresh() }
    }
    Text {
        visible: dp.status !== ""
        width: parent.width; wrapMode: Text.Wrap
        text: dp.status
        color: Theme.secondary; font.family: Style.fonts.body; font.pixelSize: 12
    }
}
