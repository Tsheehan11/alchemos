// skincheck: renders the skin's components and the shared primitives offscreen, one PNG each, then
// quits. Run by check_skins.sh in a temp copy of the HUD with mocks/ over the state singletons.
//   SKINCHECK_SKIN  the skin to load      SKINCHECK_OUT  where the PNGs go
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "ControlTiles.js" as CT
import "SkinLogic.js" as SL

ShellRoot {
    id: root
    readonly property string out: Quickshell.env("SKINCHECK_OUT")
    function comp(name) {
        if (typeof Skin.component === "function") return Skin.component(name);
        return name === "clock" ? Skin.clockUrl : name === "scene" ? Skin.sceneUrl : null;     // before skins had component()
    }
    // [name, w, h, component url or inline Component, props]
    readonly property var gallery: [
        ["clock", 480, 560, root.comp("clock"), { t: 0, animated: false }],
        ["scene-shut", 1280, 800, root.comp("scene"), { doorP: 1, isMain: true }],
        ["scene-other", 1280, 800, root.comp("scene"), { doorP: 1, isMain: false }],
        ["scene-opening", 1280, 800, root.comp("scene"), { doorP: 0.6, msgP: 1, message: "WELCOME", submessage: "SKINCHECK", spin: 30, ignite: 0.5 }],
        ["transition", 900, 700, root.comp("transition"), { p: 0.5 }],
        ["primitives", 760, 560, primitives, {}],
        // Settings → AUDIO: the headphone EQ toggle and its Bass stepper (HeadphoneEqRows, mock HeadphoneEq)
        ["audio-eq", 560, 150, eqRows, {}],
        // the HUD's own windows (pin.py makes them Items): [.., props at creation, { arm, settle }]
        ["background", 1600, 1000, "GridBackground.qml", { modelData: root.screenOf(1600, 1000) }, {}],
        ["background-live", 1600, 1000, "GridBackground.qml", { modelData: root.screenOf(1600, 1000) },
            { arm: () => { Perf.time = 13.7; Perf.liveAll = true; }, settle: 1100 }],
        ["bar", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) }, {}],
        ["launcher", 1600, 940, "Launcher.qml", { modelData: root.screenOf(1600, 940) }, { arm: () => LauncherState.open = true, settle: 1500 }],
        ["launcher-alt", 1600, 940, "Launcher.qml", { modelData: root.screenOf(1600, 940) },
            { arm: () => { Theme.presetIndex = Math.min(5, Skin.presets.length - 1); LauncherState.open = true; }, settle: 1500 }],
        ["carousel", 1600, 1000, "Overview.qml", { modelData: root.screenOf(1600, 1000) }, { arm: () => LauncherState.overviewOpen = true, settle: 1200 }],
        ["bar-custom", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) }, { pre: () => Theme.presetIndex = -1, settle: 1000 }],
        // narrow bars (the iPad screen at scale 1.6 and 2): compact, every status item on, nothing may reach the clock
        ["bar-narrow-1475", 1475, 34, "Bar.qml", { modelData: root.screenOf(1475, 34) }, { pre: () => root.busyBar(), check: true }],
        ["bar-narrow-1180", 1180, 34, "Bar.qml", { modelData: root.screenOf(1180, 34) }, { pre: () => root.busyBar(), check: true }],
        ["bar-narrow-calm", 1180, 34, "Bar.qml", { modelData: root.screenOf(1180, 34) }, { check: true }],
        ["bar-narrow-many", 1180, 34, "Bar.qml", { modelData: root.screenOf(1180, 34) },
            { pre: () => { root.busyBar(); Roles.many = true; }, check: true }],
        ["clock-custom", 480, 560, root.comp("clock"), { t: 0, animated: false }, { pre: () => Theme.presetIndex = -1, settle: 1000 }],
        ["osd", 420, 96, "Osd.qml", { modelData: root.screenOf(420, 96) }, {}],
        ["notifications", 440, 560, notifs, { calm: false }],
        ["notifications-calm", 440, 560, notifs, { calm: true }],
        ["shot-trace", 900, 560, shotFx, { t: 0.22 }],
        ["shot-sweep", 900, 560, shotFx, { t: 0.55 }],
        ["shot-seal", 900, 560, shotFx, { t: 0.8 }],
        ["shot-calm", 900, 560, shotFx, { t: 0.5, calm: true }],
        // the control center: the default pins with MORE closed (must fit in 600 px), MORE open, a custom pin set
        // (with an unknown id, which is dropped)
        ["control", 900, 1000, "ControlCenter.qml", { modelData: root.screenOf(900, 1000), wifiOn: true, ssid: "HOME-5G", btOn: true, brightness: 0.7, powerProfile: "balanced" },
            { arm: () => LauncherState.controlOpen = true, fit: 600 }],
        ["control-more", 900, 1500, "ControlCenter.qml", { modelData: root.screenOf(900, 1500), wifiOn: true, ssid: "HOME-5G", btOn: true, brightness: 0.7, powerProfile: "balanced" },
            { pre: () => Theme.setCcMoreOpen(true), arm: () => LauncherState.controlOpen = true }],
        ["control-custom", 900, 1000, "ControlCenter.qml", { modelData: root.screenOf(900, 1000), wifiOn: true, ssid: "HOME-5G", btOn: true, brightness: 0.7, powerProfile: "balanced" },
            { pre: () => Theme.setCcPinned(["lights", "vpn", "gone-control", "screenshot", "wifi", "combat", "power"]), arm: () => LauncherState.controlOpen = true }],
        // the iPad screen failing: the tile (one red line) and its card for every code in failures.json, none
        // taller than a normal card (summary, two lines of body, one button)
        ["ipad-failed-control", 900, 1000, "ControlCenter.qml", { modelData: root.screenOf(900, 1000), wifiOn: true, ssid: "HOME-5G", btOn: true, brightness: 0.7, powerProfile: "balanced" },
            { pre: () => IPad.s = { state: "error", code: "tailnet_operator", tile: "Tailscale", error: "iPad screen: Tailscale needs operator rights" },
              arm: () => LauncherState.controlOpen = true }],
        ["ipad-failed-toast", 400, 900, ipadToasts, {}],
        // on but Moonlight gone: the tile and the bar say DISCONNECTED (workspaces parked meanwhile)
        ["ipad-disconnected-control", 900, 1000, "ControlCenter.qml", { modelData: root.screenOf(900, 1000), wifiOn: true, ssid: "HOME-5G", btOn: true, brightness: 0.7, powerProfile: "balanced" },
            { pre: () => { IPad.on = true; IPad.s = { state: "on", path: "lan", label: "LAN", address: "192.168.1.20", link: "disconnected", parked: ["10"] }; },
              arm: () => LauncherState.controlOpen = true }],
        ["ipad-disconnected-bar", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) },
            { pre: () => { IPad.on = true; IPad.title = "IPAD · DISCONNECTED"; IPad.label = "LAN";
                           IPad.s = { state: "on", path: "lan", label: "LAN", address: "192.168.1.20", link: "disconnected" }; } }],
        // photos (mocks/Sd.qml: drawn test pictures): the grid, a selection mid-send, one photo large, a backup, the folder question, nothing there
        ["sd-picker", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) }, { arm: () => LauncherState.sdOpen = true, settle: 1200 }],
        ["sd-sending", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) },
            { pre: () => { Sd.picked = { k2: true, k4: true, k5: true }; Sd.sending = true; Sd.progress = 0.42; Sd.jobText = Skin.sdText("sending", { done: 2, n: 5, mb: 13, of: 31 }); }, arm: () => LauncherState.sdOpen = true, settle: 1200 }],
        ["sd-large", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) }, { arm: () => { LauncherState.sdOpen = true; Qt.callLater(() => root.sdFrame().open(2)); }, settle: 1200 }],
        ["sd-backup", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) },
            { pre: () => { Sd.backingUp = true; Sd.backupProgress = 0.3; Sd.backupText = Skin.sdText("backingUp", { done: 281, n: 934, gb: "2.1", of: "7.0" }); }, arm: () => LauncherState.sdOpen = true, settle: 1200 }],
        ["sd-move", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) },
            { pre: () => Sd.picked = { k2: true, k4: true }, arm: () => { LauncherState.sdOpen = true; Qt.callLater(() => root.sdFrame().ask = "move"); }, settle: 1200 }],
        ["sd-delete", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) },
            { pre: () => { Sd.picked = { k2: true, k4: true, k10: true }; Sd.undoable = 1; }, arm: () => { LauncherState.sdOpen = true; Qt.callLater(() => root.sdFrame().ask = "delete"); }, settle: 1200 }],
        ["sd-none", 1440, 900, "SdPicker.qml", { modelData: root.screenOf(1440, 900) }, { pre: () => { Sd.all = []; Sd.card = null; Sd.backupText = ""; }, arm: () => LauncherState.sdOpen = true }],
        // Seasons: the WINTER pack on (mocks/Season.qml forced for every "season-" render), in this skin's look
        // combat mode: the toast (on / off), the bar's marker and the telemetry wall, in this skin's wording
        ["combat-toast", 520, 92, "GameToast.qml", { modelData: root.screenOf(520, 92) },
            { pre: () => { GameMode.active = true; GameMode.showing = true; }, settle: 900 }],
        ["combat-toast-off", 520, 92, "GameToast.qml", { modelData: root.screenOf(520, 92) },
            { pre: () => { GameMode.showing = true; }, settle: 900 }],
        ["combat-bar", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) }, { pre: () => { GameMode.active = true; }, settle: 900 }],
        ["combat-bar-battery", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) },
            { pre: () => { GameMode.active = true; GameMode.batteryWarn = true; }, settle: 900 }],
        ["combat-telemetry", 960, 920, "CombatTelemetry.qml", { screenName: "DP-1" }, { pre: () => { GameMode.active = true; Telemetry.cpuThrottling = false; }, settle: 900 }],
        ["combat-telemetry-hot", 960, 920, "CombatTelemetry.qml", { screenName: "DP-1" },
            { pre: () => { GameMode.active = true; Telemetry.cpuThrottling = true; Telemetry.gpuThrottling = true; Telemetry.gpuReasons = ["thermal"]; Telemetry.fans = []; }, settle: 900 }],
        ["season-bar", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) }, { settle: 900 }],
        ["season-frames", 760, 320, seasonFrames, {}],
        ["season-overlay", 1600, 1000, seasonOverlay, {}],
        ["season-burst", 1600, 1000, seasonBurst, { age: 0.45 }],
        ["season-dent", 700, 80, seasonDent, {}],
        ["season-ambient", 1600, 1000, "seasons/winter/SnowAmbient.qml", { t: 13.7, live: true, density: 3 }, { settle: 1200 }],
        ["season-lock", 1280, 800, "SkinScene.qml", { doorP: 1, isMain: true }, { settle: 1500 }],
        // the skin editor (Settings → APPEARANCE): its page on the skin in use (a copy for a repo skin), and the
        // bar while LIVE shows an unsaved draft (Skin.preview; disarm() closes the editor again)
        ["skin-editor", 900, 2400, skinEditorPage, {}],
        ["skin-editor-live", 1600, 34, "Bar.qml", { modelData: root.screenOf(1600, 34) },
            { pre: () => { SkinEdit.open(); SkinEdit.set("text.os", "SKINCHECK LIVE"); SkinEdit.set("style.frame", "engraved"); }, settle: 900 }]
    ]
    function screenOf(w, h) { return { name: "DP-1", x: 0, y: 0, width: w, height: h }; }
    // every status item the bar can show, at once (a narrow bar's worst case)
    function busyBar() {
        PowerMode.saver = true; Peek.active = true; GameMode.active = true;
        HyprFix.pending = true; HyprFix.label = "HYPRLAND 0.57 READY";
        IPad.on = true; IPad.title = "IPAD · LINK · 2.4G"; IPad.label = "LINK · 2.4G";
        VPN.blocked = true;
    }
    // put back what an entry's arm() changed
    function disarm() {
        Perf.liveAll = false; Perf.time = 0; Theme.presetIndex = 0;
        PowerMode.saver = false; Peek.active = false; GameMode.active = false; HyprFix.pending = false; HyprFix.label = "";
        IPad.on = false; IPad.title = "IPAD"; IPad.label = ""; IPad.s = { state: "off" }; VPN.blocked = false; Roles.many = false;
        GameMode.showing = false; GameMode.batteryWarn = false;
        Telemetry.cpuThrottling = false; Telemetry.gpuThrottling = false; Telemetry.gpuReasons = [];
        Telemetry.fans = [{ label: "CPU", rpm: 4120 }, { label: "GPU", rpm: 3870 }];
        if (typeof Season !== "undefined" && "forced" in Season) Season.forced = root.loading.indexOf("season-") === 0;
        LauncherState.open = false; LauncherState.overviewOpen = false; LauncherState.controlOpen = false; LauncherState.sdOpen = false;
        Sd.reset();
        if (typeof SkinEdit !== "undefined" && SkinEdit.active) SkinEdit.close();
        if (typeof Theme.resetControlCenter === "function") Theme.resetControlCenter();
    }
    function sdFrame() { const f = o => { if (o.moveRow) return o; for (const c of o.children || []) { const r = f(c); if (r) return r; } return null; }; return f(ld.item); }
    property int i: -1
    property string loading: ""
    function next() {
        i++;
        if (i >= gallery.length) { root.disarm(); root.checkNamer(); root.checkPins(); root.checkSkinEdit(); root.checkSwitch(() => { console.log("SKINCHECK done"); Qt.quit(); }); return; }
        const g = gallery[i];
        if (!g[3] || (Quickshell.env("SKINCHECK_SKIP") || "").split(",").indexOf(g[0]) >= 0) { console.log("SKINCHECK skip " + g[0]); next(); return; }
        root.loading = g[0];
        root.disarm();
        stage.width = g[1]; stage.height = g[2];
        const opt = g[5];
        settle.interval = opt && opt.settle ? opt.settle : 700;
        if (opt) {                    // a window: its required properties at creation, then arm() opens it
            ld.props = ({});
            ld.sourceComponent = undefined; ld.source = "";
            if (opt.pre) opt.pre();          // state set before the item exists (no recolour mid-animation)
            ld.setSource(typeof g[3] === "string" ? Qt.resolvedUrl(g[3]) : g[3], g[4]);
            if (opt.arm) Qt.callLater(opt.arm);
        } else {
            ld.props = g[4];
            // the same inline Component twice in a row (different props): unload first so it loads again
            if (ld.sourceComponent === g[3]) ld.sourceComponent = undefined;
            if (typeof g[3].createObject === "function") { ld.source = ""; ld.sourceComponent = g[3]; }
            else { ld.sourceComponent = undefined; ld.source = g[3]; }
        }
        settle.restart();
    }
    Timer { interval: 400; running: true; onTriggered: root.next() }
    // A skin switch shows the INCOMING skin's transition wording: the real IgniteState logic (copied in as
    // IgniteProbe by check_skins.sh) watches Skin.switched; switch to the other skin and read its title.
    property var afterSwitch: null
    property int switchTries: 0
    property string switchTo: ""
    function checkSwitch(after) {
        const from = Skin.current;
        const to = from === "legacy" ? "alchemos" : (Skin.installed.legacy ? "legacy" : "");
        if (typeof IgniteProbe === "undefined" || !to || !Skin.installed[to]) { console.log("SKINCHECK skip switch"); after(); return; }
        IgniteProbe.title = ""; IgniteProbe.mode = "";
        root.afterSwitch = after; root.switchTo = to; root.switchTries = 0;
        const why = Skin.set(to, true);
        if (why) { console.log("SKINCHECK FAIL switch: " + why); after(); return; }
        switchPoll.start();
    }
    Timer {
        id: switchPoll; interval: 100; repeat: true
        onTriggered: {
            const d = Skin.installed[root.switchTo] || {};
            const want = (d.text || {}).transitionTitle || Skin.base.text.transitionTitle || "";
            if (IgniteProbe.mode === "skin" || ++root.switchTries > 40) {
                stop();
                if (IgniteProbe.mode !== "skin") console.log("SKINCHECK FAIL switch: no transition played");
                else if (IgniteProbe.title !== want) console.log("SKINCHECK FAIL switch → " + root.switchTo + ": title \"" + IgniteProbe.title + "\", want \"" + want + "\" (the incoming skin's)");
                else console.log("SKINCHECK ok switch → " + root.switchTo + ": " + (want || "(no title)"));
                root.afterSwitch();
            }
        }
    }
    // the control center's pin rules (ControlTiles.js): unknown ids and repeats dropped, null = the default,
    // a new pin goes last, an unpin keeps the rest in order, a control nobody pinned is in MORE
    function checkPins() {
        const def = Theme.ccPinnedDefault, eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
        const cases = [
            ["null → default", CT.pinned(null, def), def],
            ["a saved list (array-like, as settings.json gives it back)", CT.pinned({ length: 2, 0: "vpn", 1: "lights" }, def), ["vpn", "lights"]],
            ["unknown + repeat dropped", CT.pinned(["wifi", "nope", "vpn", "wifi", 3], def), ["wifi", "vpn"]],
            ["pin goes last", CT.toggle(["vpn", "wifi"], def, "lights"), ["vpn", "wifi", "lights"]],
            ["unpin keeps order", CT.toggle(["vpn", "wifi", "mute"], def, "wifi"), ["vpn", "mute"]],
            ["unknown pin ignored", CT.toggle(["vpn"], def, "nope"), ["vpn"]],
            ["everything else in MORE", CT.more(["vpn"], def).length, CT.ALL.length - 1],
            ["default pins known", CT.pinned(def, []).length, def.length]
        ];
        const bad = cases.filter(c => !eq(c[1], c[2]));
        if (bad.length) console.log("SKINCHECK FAIL pins: " + bad.map(c => c[0] + " → " + JSON.stringify(c[1])).join("; "));
        else console.log("SKINCHECK ok pins");
    }
    // the skin editor's rules (SkinLogic.js) and its live preview: a draft shows at once, BACK puts the skin back
    function checkSkinEdit() {
        if (typeof SkinEdit === "undefined") return;
        const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
        const d0 = { id: "x", text: { os: "A" }, presets: [1], "//": "note" };
        const cases = [
            ["put sets a nested key", SL.put({}, "style.fonts.body", "Cinzel"), { style: { fonts: { body: "Cinzel" } } }],
            ["put undefined takes it out, and the emptied objects", SL.put({ style: { fonts: { body: "X" } }, a: 1 }, "style.fonts.body", undefined), { a: 1 }],
            ["put keeps other keys", SL.put(d0, "text.lockTitle", "SEAL"), { id: "x", text: { os: "A", lockTitle: "SEAL" }, presets: [1], "//": "note" }],
            ["shown falls back to the base", SL.shown({}, "style.frame"), "holo"],
            ["signs split on spaces", SL.clean(SL.field("glyphs.ring"), " ☉  ☽ ♂ ").value, ["☉", "☽", "♂"]],
            ["too many corners", !!SL.clean(SL.field("style.corners"), "a b c d e").error, true],
            ["numbers clamp and step", SL.clean(SL.field("style.glow"), "7").value, 2],
            ["colour gets its #", SL.clean(SL.field("personas.orrin.accent"), "FFC04A").value, "#ffc04a"],
            ["bad colour", !!SL.clean(SL.field("personas.orrin.accent"), "gold").error, true],
            ["choice must be listed", !!SL.clean(SL.field("style.frame"), "wood").error, true],
            ["slug", SL.slug("  Night Forge!! "), "night-forge"],
            ["taken id", SL.idProblem("alchemos", ["alchemos"]) !== "", true],
            ["free id", SL.freeId("alchemos", ["alchemos", "alchemos-2"]), "alchemos-3"],
            ["reserved id", SL.idProblem("template", []) !== "", true],
            ["a copy is the editor's, never hidden", (() => { const n = SL.newDraft({ hidden: true, label: "L", text: { os: "A" } }, "legacy", "mine", "mine");
                                                          return [n.id, n.label, n.user, n.from, n.hidden === undefined, n.text.os]; })(), ["mine", "MINE", true, "legacy", true, "A"]],
            ["repo skins aren't edited in place", [SL.editable({}), SL.editable({ user: true })], [false, true]],
            ["the file reads back the same", SL.same(JSON.parse(SL.fileText(Skin.resolved.own)), Skin.resolved.own), true],
            ["same ignores key order", SL.same({ a: 1, b: { c: 2, d: 3 } }, { b: { d: 3, c: 2 }, a: 1 }), true]
        ];
        const bad = cases.filter(c => !eq(c[1], c[2]));
        // live: an edit shows in Skin at once, closing puts the skin's own words back
        const before = Skin.text.os;
        SkinEdit.open();
        SkinEdit.set("text.os", "SKINCHECK PREVIEW");
        if (Skin.text.os !== "SKINCHECK PREVIEW") bad.push(["live preview", Skin.text.os]);
        SkinEdit.undo();
        if (Skin.text.os !== before) bad.push(["undo", Skin.text.os]);
        SkinEdit.set("text.os", "SKINCHECK PREVIEW");
        SkinEdit.close();
        if (Skin.text.os !== before || Skin.preview !== null) bad.push(["close restores", Skin.text.os]);
        if (bad.length) console.log("SKINCHECK FAIL skinedit: " + bad.map(c => c[0] + " → " + JSON.stringify(c[1])).join("; "));
        else console.log("SKINCHECK ok skinedit");
    }
    // the skin's preset namer: a suggestion for every colour, ≤ 14 characters, never a taken name
    function checkNamer() {
        if (typeof Namer === "undefined") return;
        const taken = Skin.presets.map(p => p.name).concat(Object.keys(Skin.aliases));
        for (const c of ["#d23a2a", "#2f6fd8", "#3fbf6a", "#ff6b8a", "#c8ccd2", "#9a5cff", "#ffc04a", "#1a1c22"]) {
            const s = Namer.suggest(c, "#ffb000", taken);
            const bad = !s.length ? "no suggestion" : s.find(x => x.name.length > 14 || taken.indexOf(x.name) >= 0);
            if (bad) { console.log("SKINCHECK FAIL namer " + c + ": " + JSON.stringify(bad)); return; }
        }
        console.log("SKINCHECK ok namer");
    }      // let the skin list settle first
    Timer {
        id: settle; interval: 700
        onTriggered: {
            if (ld.status === Loader.Error || !ld.item) { console.log("SKINCHECK FAIL " + root.loading + ": did not load"); root.next(); return; }
            const g = root.gallery[root.i];
            if (g[5] && g[5].fit) {
                if (!(ld.item.panelHeight <= g[5].fit)) console.log("SKINCHECK FAIL " + root.loading + ": the panel is " + ld.item.panelHeight + " px tall, must fit in " + g[5].fit);
                else console.log("SKINCHECK ok " + root.loading + " fits: " + ld.item.panelHeight + " px ≤ " + g[5].fit);
            }
            if (g[5] && g[5].check && ld.item.crowded !== false)
                console.log("SKINCHECK FAIL " + root.loading + ": the bar reaches into the clock's room (crowded " + ld.item.crowded + ")");
            stage.grabToImage(r => { r.saveToFile(root.out + "/" + root.loading + ".png"); console.log("SKINCHECK ok " + root.loading); root.next(); });
        }
    }

    // Seasons: frost on the shared frames
    Component {
        id: seasonFrames
        Row {
            x: 20; y: 40; spacing: 20
            Component.onCompleted: Qt.callLater(() => Season.fillRequested())     // piles full
            HudFrame { width: 340; height: 240; title: "FRAME"; detail: "frost" }
            HudFrame { width: 340; height: 240; title: "PANEL"; fill: 0.6 }
        }
    }
    // Seasons: the WINTER overlay over three stand-in windows (mocks/SeasonWindows.qml), caps filled, then one
    // window's snow falling and some already in the bank
    Component {
        id: seasonOverlay
        Item {
            Repeater {
                model: SeasonWindows.layout["DP-1"]
                delegate: Rectangle {
                    required property var modelData
                    x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
                    color: Theme.d(0.95); border.color: Theme.p(0.6); border.width: 2
                    z: modelData.floating ? 1 : 0
                }
            }
            Loader {                                  // the ground (bank, balls) behind the windows
                anchors.fill: parent
                z: -1
                source: "seasons/winter/SnowGround.qml"
                onLoaded: { item.screenName = "DP-1"; item.live = true; Season.setGround("DP-1", item); }
            }
            Loader {
                anchors.fill: parent
                z: 2
                source: "seasons/winter/SnowOverlay.qml"
                onLoaded: {
                    item.screenName = "DP-1"; item.live = true;
                    const ov = item;
                    Qt.callLater(() => {                      // once the ground has registered
                        ov.sync();
                        ov.fill();
                        Season.stageRequested();              // two snowmen (the skin's hat) and four balls
                        ov.fall("a2", { x: 792, y: 120, w: 792, h: 860 }, 1, 0);
                        ov.flush();
                    });
                }
            }
        }
    }
    // Seasons: a full pile with the mouse brush's dent mid-sweep (dent.frag)
    Component {
        id: seasonDent
        Item {
            Rectangle { x: 40; y: 40; width: 620; height: 30; color: Theme.d(0.95); border.color: Theme.p(0.6) }
            Loader {
                source: "seasons/winter/SnowCap.qml"
                onLoaded: {
                    item.capMax = 14; item.ov = 5; item.colW = 4; item.width = 155 * 4 + 10; item.x = 35;
                    item.y = 40 - item.base;
                    const h = [];
                    for (let i = 0; i < 155; i++) h.push(14 * (0.8 + 0.15 * Math.sin(i / 9)));
                    item.heights = h;
                    item.shown = true;
                    item.dentX0 = 250; item.dentX1 = 330; item.dentR = 12; item.denting = true;
                }
            }
        }
    }
    // Seasons: one burst of falling snow at a fixed moment
    Component {
        id: seasonBurst
        Item {
            id: sb
            property real age: 0.45
            Loader {
                anchors.fill: parent
                source: "seasons/winter/SnowBurst.qml"
                onLoaded: {
                    item.edgeY = 200; item.ground = 990; item.colW = 4; item.amount = 1; item.seed = 3;
                    item.spanList = [[100, 700], [900, 1500]];
                    item.snow = Season.color("snow", "#f4f8ff");
                    item.age = Qt.binding(() => sb.age);
                }
            }
        }
    }

    // the skin's screenshot effect at fixed moments, over a plain stage (no frozen frame)
    Component {
        id: shotFx
        Item {
            id: sf
            property real t: 0
            property bool calm: false
            Loader {
                anchors.fill: parent
                source: Skin.component("shotEffect")
                onLoaded: {
                    item.box = { x: 40, y: 40, w: 820, h: 480 };
                    item.last = { ok: true, width: 1640, height: 960 };
                    item.t = Qt.binding(() => sf.t);
                    item.calm = Qt.binding(() => sf.calm);
                }
            }
        }
    }
    // the skin's notification card in each urgency, a group, an ORRIN / SELENE message with actions
    Component {
        id: notifs
        Column {
            id: nc
            property bool calm: false
            padding: 20; spacing: 10
            Repeater {
                model: [
                    { nid: 1, app: "Orrin", summary: "Task finished", body: "Your week is summarized.", urgency: "normal",
                      actions: [{ id: "open", text: "Open" }, { id: "later", text: "Later" }], count: 1, persona: "orrin" },
                    { nid: 2, app: "Selene", summary: "Moonrise", body: "The tracker is up to date.", urgency: "low", actions: [], count: 1, persona: "selene" },
                    { nid: 3, app: "Battery", summary: "Battery critical", body: "5 % left, <b>plug in</b> now", urgency: "critical", actions: [], count: 1, persona: "" },
                    { nid: 4, app: "Discord", summary: "Message from a friend", body: "are we still on for tonight?", urgency: "normal", actions: [], count: 3, persona: "" }
                ]
                delegate: Loader {
                    required property var modelData
                    width: nc.width - nc.leftPadding - nc.rightPadding
                    source: Skin.component("notifCard")
                    onLoaded: { item.animated = false; item.calm = Qt.binding(() => nc.calm); item.n = modelData; }
                }
            }
        }
    }
    // alchemos-ipad's failure cards as NotifPopups shows them (376 px wide): title "iPad screen", the one line
    // (alchemos-ipad toast_body()), a Details button. Each must fit a normal card: the reference below.
    Component {
        id: ipadToasts
        Column {
            id: it
            padding: 12; spacing: 10
            readonly property int cardW: 376
            FileView {
                id: table
                path: Quickshell.env("HOME") + "/.config/alchemos-ipad/failures.json"
                blockLoading: true
            }
            readonly property var bodies: {
                let f = {};
                try { f = JSON.parse(table.text()); } catch (e) { console.log("SKINCHECK FAIL ipad-failed-toast: can't read failures.json"); }
                const out = Object.keys(f).filter(k => k[0] !== "_").map(k => {
                    const s = String(f[k].summary || "").replace(/^iPad screen: /, "");
                    return { code: k, body: s.charAt(0).toUpperCase() + s.slice(1) };
                });
                // the summary built for several failed paths (failure() in alchemos-ipad)
                out.push({ code: "all_paths (hotspot, Tailscale)", body: "No network path (hotspot, Tailscale failed)" });
                return out.sort((a, b) => b.body.length - a.body.length);
            }
            readonly property var details: [{ id: "details", text: "Details" }]
            Loader {
                id: ref
                width: it.cardW
                source: Skin.component("notifCard")
                onLoaded: { item.animated = false; item.n = { nid: 90, app: "Orrin", summary: "Task finished",
                            body: "Your week is summarized.<br>The tracker is up to date.", urgency: "normal",
                            actions: [{ id: "open", text: "Open" }], count: 1, persona: "" }; }
            }
            Repeater {
                id: cards
                model: it.bodies
                delegate: Loader {
                    required property var modelData
                    required property int index
                    width: it.cardW
                    visible: index < 4                     // the longest few are enough to look at
                    source: Skin.component("notifCard")
                    onLoaded: { item.animated = false; item.n = { nid: 100 + index, app: "AlchemOS", summary: "iPad screen",
                                body: modelData.body, urgency: "normal", actions: it.details, count: 1, persona: "" }; }
                }
            }
            Timer {
                running: true; interval: 300
                onTriggered: {
                    const max = ref.item ? ref.item.implicitHeight : 0;
                    let bad = 0;
                    for (let i = 0; i < cards.count; i++) {
                        const c = cards.itemAt(i), h = c && c.item ? c.item.implicitHeight : 1e9;
                        if (!(h <= max)) { bad++; console.log("SKINCHECK FAIL ipad-failed-toast: " + it.bodies[i].code + " card " + h + " px, a normal card is " + max + " px"); }
                    }
                    if (!max || cards.count < 10) console.log("SKINCHECK FAIL ipad-failed-toast: measured " + cards.count + " cards against " + max + " px");
                    else if (!bad) console.log("SKINCHECK ok ipad-failed-toast: " + cards.count + " cards, all ≤ " + max + " px");
                }
            }
        }
    }
    Component {
        id: skinEditorPage
        Item { Component.onCompleted: SkinEdit.open(); SkinEditor { x: 20; y: 20; width: 860 } }
    }
    Component {
        id: eqRows
        Item { HeadphoneEqRows { x: 20; y: 20; width: 520 } }
    }
    Component {
        id: primitives
        Item {
            Column {
                x: 20; y: 20; width: 340; spacing: 10
                HudFrame { width: 340; height: 120; title: "FRAME"; detail: "detail" }
                SmallButton { text: "BUTTON" }
                SmallButton { text: "ACTIVE"; active: true }
                Toggle { width: 340; label: "Toggle on"; hint: "a hint"; checked: true }
                Toggle { width: 340; label: "Toggle off"; hint: "a hint"; checked: false }
                Stepper { width: 340; label: "Stepper"; valueText: "VALUE" }
                Slider { width: 340; label: "Slider"; value: 0.6 }
            }
            Column {
                x: 390; y: 20; width: 340; spacing: 12
                HoloFrame { width: 340; height: 140; still: true; t: 0 }
                HoloBar { width: 340; height: 14; value: 0.6 }
                HoloButton { text: "HOLO BUTTON" }
                ConfirmButton { label: "CONFIRM" }
                Graph { width: 340; height: 80; values: [0.1, 0.3, 0.2, 0.6, 0.4, 0.8, 0.5, 0.7, 0.3, 0.9] }
                Ring { radius: 40; thickness: 6; value: 0.65; gauge: true }
            }
        }
    }

    PanelWindow {
        WlrLayershell.layer: WlrLayer.Overlay       // Background gets no frames under a fullscreen window
        WlrLayershell.namespace: "skincheck"
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        implicitWidth: 1; implicitHeight: 1
        mask: Region {}
        color: "transparent"
        Rectangle {
            id: stage
            x: 1
            color: Theme.bg
            Loader {
                id: ld
                anchors.fill: parent
                property var props: ({})
                onLoaded: { for (const k in props) if (k in item) item[k] = props[k]; }
            }
        }
    }
}
