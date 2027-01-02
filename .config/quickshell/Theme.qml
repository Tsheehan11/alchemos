// HUD theme + preferences. Everything here is saved to settings.json
// (next to this file) and edited from the Settings screen (Super + ,).
pragma Singleton
import QtQuick
import "paper.js" as Paper
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Hypr.js" as Hypr

Singleton {
    id: root

    // ── Saved preferences ──────────────────────
    property alias cfg: adapter

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.config/quickshell/settings.json"
        watchChanges: true
        onFileChanged: reload()
        // One write per batch of changes: applying a preset sets several fields, and writing
        // after each one let the change watcher reload a half-written file over the rest.
        onAdapterUpdated: saveTimer.restart()
        onLoaded: { root.migrateNames(text()); root.loaded = true; }
        onLoadFailed: error => { writeAdapter(); root.loaded = true; }   // first run: create the file with defaults

        JsonAdapter {
            id: adapter
            property string preset: "AURUM"
            property string primary: "#ffc04a"
            property string secondary: "#ff8f3a"
            property string background: "#0b0803"
            property bool animatedBg: true
            property bool showGrid: true
            property bool showReactor: true
            property bool showDiag: true
            property bool showMedia: true
            property bool clock24: true
            property real reactorScale: 1.45
            property bool unlockSound: true
            property string greetName: "TREVOR"
            property int effectsFps: 24             // 0 = static, 12 eco, 24 balanced, 40 smooth
            property bool pauseBehindWindows: true
            property bool autoSaver: true            // battery saver when unplugged
            property int batteryFps: 0               // effects frame rate on battery (0 = static)
            property bool saverNoBlur: true
            property bool saverLowRefresh: true      // laptop screen 60 → 48 Hz on battery
            property bool saverStopOrrin: false
            property bool orrinDocked: true          // Orrin listens when docked
            property bool orrinLaptop: false         // …and when it's just the laptop
            // Read by ~/.config/orrin (core/config.py); edited in Settings → ORRIN
            property string orrinModel: "auto"       // auto (haiku, sonnet when needed) | haiku | sonnet | opus
            property string orrinVoice: "bm_george"  // Kokoro voice (bm_*), or piper model[:speaker] in ~/.local/share/orrin/voices
            property real orrinSpeed: 1.0            // speech rate
            property string orrinPersona: "orrin"   // orrin | selene: who answers by default (~/.config/orrin/core/persona.py)
            property string seleneVoice: "bf_emma"    // SELENE's Kokoro voice (orrin-voices --selene to audition)
            property real seleneSpeed: 1.15           // SELENE's speech rate (ORRIN keeps orrinSpeed / orrinPitch)
            property real selenePitch: 0.0
            property string seleneEffect: ""          // SELENE's own effect preset; "" = the same as orrinEffect
            property int orrinVoiceVolume: 60        // VOICE VOLUME 0–100 %: Orrin's voice + chime, a gain after its effects; other audio untouched
            property int orrinSpeakerVolume: -1      // own level on the Bluetooth speaker, 0–100 %; -1 = same as VOICE VOLUME
            property real orrinPitch: 0.0            // semitones, on top of the effect preset
            property string orrinEffect: "AUTO"      // AUTO = the skin's pick for the output (skin.json voiceRouting); presets in ~/.config/orrin/effects.json
            property bool orrinSpeak: true           // spoken replies (the toast shows them either way)
            property bool orrinDuck: true            // lower the music while Orrin talks
            property int orrinFollowup: 8            // seconds to listen for a follow-up without the wake word (0 = off)
            property bool orrinFollowupMusic: true   // follow-ups while music plays: commands only (lyrics dropped), +2 s after a play / skip; off = no window then
            property string orrinSpeaker: ""         // Bluetooth MAC: speaker for Orrin when not on headphones ("" = off)
            property string orrinMic: "auto"         // wake-word mic: auto (headset mic if plugged in, else the laptop DMIC) | default | a PipeWire source node.name
            property bool orrinMicBluetooth: false   // AUTO may pick a Bluetooth headset mic (the headphones drop to call quality while Orrin listens)
            property string orrinPlace: "Waterloo, Ontario"   // home town for "what's the weather"
            property bool orrinAutoAddAssignments: false   // LEARN sync writes to the "STARK – Assignments" calendar without asking (that calendar only)
            property bool orrinAutoUpdateTracker: false    // grade notices / new LEARN work / moved deadlines write to the SE tracker sheet without asking
            property string orrinAssignmentsAccount: "google"   // where that calendar lives: google | microsoft
            property string orrinDecisions: "local"   // local = fast path → local router → Claude | claude = fast path → Claude
            property real orrinRouterThreshold: 0.70  // similarity the local router needs to act (~/.config/orrin/tools/eval_router.py)
            property bool orrinRouterAsk: true        // local router: "Did you mean …?" on near misses (~/.config/orrin/core/router_local.py)
            property int orrinWatchInterval: 10      // seconds between a watcher's captures (~/.config/orrin/core/watch.py)
            property string orrinDjChatter: "rare"   // DJ mode lines between tracks: off | rare (every 4–5) | normal (every 2–3) (~/.config/orrin/core/dj.py)
            property var orrinCaptureBlocklist: ["bank", "banking", "rbc royal", "td canada", "scotiabank", "cibc", "bmo", "tangerine", "wealthsimple", "paypal", "interac", "password", "1password", "bitwarden", "keepass", "lastpass", "proton pass", "authenticator", "2fa", "credit card"]   // titles / apps Orrin never reads or watches (lock screen + password prompts always refused)
            property string displayLayout: "extend"  // extend | mirror | external | laptop
            property var screenRoles: ({})            // monitor description → clock | stats | music | none (missing = auto; Roles.qml)
            property bool hideHudBehindWindows: true  // clock / panels hide when windows are open
            property bool osd: true                   // volume / brightness pop-up
            property bool showWidgets: true           // desktop widgets (Widgets.qml; the list itself is in widgets.json)
            property int idleDim: 3                  // minutes (0 = never)
            property int idleLock: 5
            property int idleScreenOff: 10
            property int idleSleep: 20
            property bool terminalGlass: false         // kitty background_opacity 0.85 instead of solid
            property int cursorSize: 24                // ALCHEMOS cursor: 24 | 32 | 48
            property bool cursorAnimated: true         // spinning arc-reactor busy cursor (static frame when off)
            property bool cursorTrail: false           // a brush stroke behind the cursor, docked only (Trail.qml)
            property int cursorOpacity: 45             // cursor body fill, % (20–90)
            property real panelOpacity: 0.85           // HUD panel backgrounds: settings, control center, search (0.5–1)
            property var customPresets: []             // user presets: [{ name, glyph, primary, secondary, background, tokens?, glow?, targets? }] (extras: themeSchema)
            property var themeExtras: ({})             // the look's own extras: { tokens, glow, targets } (the theme editor; {} = everything derived)
            property var themePreview: null            // the look before a theme PREVIEW, until KEEP / REVERT; put back at start-up if the HUD died mid-preview
            // Combat mode (GameMode.qml); the alchemos-game daemon reads these too
            property bool gameAuto: true                // engage when a game window opens / gamemode starts
            property bool gameHypr: true                // blur, shadows, animations off + tearing for the game
            property bool gameNoVfr: false              // also debug:vfr off (Hyprland advises against it)
            property bool gamePower: true               // performance profile on AC, balanced on battery
            property bool gameHud: true                 // HUD effects / panels pause, stats refresh slowly
            property bool gameKeepPanels: true          // …but panels stay (lightweight) on screens without the game
            property bool gameKeepMedia: true           //   audio deck: controls work, visualizer frozen, cava off
            property bool gameKeepDiag: true            //   diagnostics: stats every 2.5 s, no animations
            property bool gameTelemetry: true           //   …as the expanded COMBAT TELEMETRY layout
            property bool gameTelemetryBeside: true     //   …which stays up with windows open, tiling them beside it
            property bool gameOrrin: true              // pause Orrin (frees the mic)
            property bool gameNotify: true              // do-not-disturb on the notification daemon
            property bool numpadWorkspaces: true        // numpad 1–9 / 0 switch workspaces, Shift sends the window (Numpad.qml, binds.lua)
            property var launcherApps: []               // radial launcher (LauncherApps.qml); seeded on first run
            property string vpnProvider: "proton"       // VPN the tile / Settings act on (VPN.qml, alchemos-vpn providers.json)
            // Control center (ControlCenter.qml, ControlTiles.js): the pinned controls, in pin order (null = ccPinnedDefault;
            // right-click a control or its ☆ to change), and whether MORE is folded open
            property var ccPinned: null
            property bool ccMoreOpen: false
            // Skins (Skin.qml): the look only, never behaviour
            property string skin: "alchemos"            // alchemos | legacy (needs the private skins/legacy overlay)
            property bool advancedSettings: false       // Settings shows everything: custom themes, editors, fine tuning
            property bool darkMode: false               // a paper skin (GOUACHE) on a dark ground; the other skins are dark already
            property bool skinUnlocked: false           // the SKIN row shows in Settings → APPEARANCE
            property var skinPresets: ({})              // each skin's last look: { skin: { name, primary, secondary, background } }
            property int skinVersion: 0                 // 1 = STARK OS presets moved to their metals; 2 = voices per skin; 3 = ALCHEMOS voice picks; 4 = ALCHEMOS Pocket voices, Orrin/Selene designed (migrateSkins)
            property var skinVoices: ({})               // each skin's last voices: { skin: { orrinVoice, orrinSpeed, … } } (voiceKeys)
            // Seasons (Season.qml, docs/SEASONS.md): hidden until unlocked, off by default
            property bool seasonUnlocked: false         // Settings → APPEARANCE → SEASONS shows
            property string seasonMode: "off"           // off | auto (the pack's dates) | always
            property string seasonPack: "winter"        // a folder in quickshell/seasons/
            property int seasonDensity: 1               // ambient snowfall on the desktop: 0 none … 3 heavy
            property real seasonBuildup: 1.0            // how fast snow builds up on windows (0.25 – 4)
            property int seasonCapMax: 14               // snow on windows, widgets and panels: px at 1440p (scaled per screen)
            property int seasonBankMax: 40              // the snowbank along the bottom: px at 1440p (0 = none)
            property bool seasonBrush: true             // the cursor pushes snow aside (cursor read from Hyprland's socket)
            property bool seasonSnowballs: true         // …and rolls snowballs along the snowbank (needs seasonBrush)
            property int seasonSnowmanHours: 4          // a snowman melts away over this many hours: 1 | 4 | 12 | 0 (until cleared)
            property bool seasonBallMelt: true          // a loose snowball left alone melts away (~15 min)
            property bool seasonSounds: false           // a soft sound when a lot of snow falls
            property bool seasonLights: true            // the Govee strip twinkles while a season is on
        }
    }
    property bool loaded: false   // settings.json has been read at least once
    // the control center's pinned controls until someone pins or unpins one (ids: ControlTiles.js)
    readonly property var ccPinnedDefault: ["wifi", "bluetooth", "mute", "orrin", "ipad", "vpn", "volume", "brightness"]
    function setCcPinned(list) { adapter.ccPinned = list.slice(); }      // a new array → saved
    function setCcMoreOpen(open) { adapter.ccMoreOpen = open; }
    function resetControlCenter() { adapter.ccPinned = null; adapter.ccMoreOpen = false; }   // Settings → HUD
    Timer { id: saveTimer; interval: 50; onTriggered: file.writeAdapter() }

    // ── Presets ─────────────────────────────────
    // The built-ins come from the skin (Skin.qml); each has a glyph shown on its tile
    readonly property var presets: Skin.presets.map(p => onPaper(p, canDark))
    // Sets every colour field, so nothing from the previous preset survives.
    // presetApplied: Ignite.qml flares the new colour over the HUD ("ignite"); not for a skin switch,
    // which plays its own transition. style: "" = the ignite, "short" = a brief tint (a display profile's
    // own theme coming in), "none" = no animation (Profiles.qml in combat mode / battery saver).
    signal presetApplied(var preset, string style)
    property bool switchingSkin: false
    // force: ignite even when the name and primary stay (the theme editor's PREVIEW of an edited look)
    function applyPreset(p, force, style) {
        const changed = force === true || adapter.preset !== p.name || adapter.primary !== filled(p).primary;
        adapter.preset = p.name;
        const ex = extrasOf(p);
        p = filled(p);
        for (const k of presetFields) adapter[k] = p[k];
        if (JSON.stringify(adapter.themeExtras || {}) !== JSON.stringify(ex)) adapter.themeExtras = ex;
        if (changed && !switchingSkin && loaded) presetApplied(p, style || "");
    }
    // A saved look put back exactly as it was (a theme preview's REVERT, a crash mid-preview): no ignite
    function restoreLook(r) {
        if (!r || !r.name) return;
        adapter.preset = r.name;
        for (const k of presetFields) if (isHex(r[k])) adapter[k] = r[k];
        adapter.themeExtras = extrasOf(r);
    }

    // ── Custom presets ──────────────────────────
    // Built-ins first, then the user's (tagged custom: true). Colour fields are
    // whatever a built-in defines, so new fields get saved automatically.
    readonly property var presetFields: ["primary", "secondary", "background"]
    readonly property var allPresets: presets.concat(customLooks(canDark))
    function customLooks(paper) { return (adapter.customPresets || []).map(c => {
        const own = ownLabels[c.name];      // another skin's wording: this skin's name and sign for it (Namer.labels)
        return onPaper(filled(Object.assign({ custom: true }, c, own ? { label: own.name } : {})), paper);
    }); }
    readonly property var ownLabels: Namer.labels(adapter.customPresets || [])
    // what a preset is called on screen; its saved name stays the key everywhere else
    function shownName(name) { return ownLabels[name] ? ownLabels[name].name : name; }
    // A custom preset saved before a field existed (or hand-edited) gets its own accent for the
    // secondary and STARK's value for anything else, so nothing reads undefined → black
    function filled(p) {
        const out = Object.assign({}, p);
        for (const k of presetFields)
            if (typeof out[k] !== "string" || out[k] === "") out[k] = k === "secondary" && p.primary ? p.primary : presets[0][k];
        return out;
    }
    // A skin painted on paper (skin.json style.paper) shows every preset on pale paper, or on a dark ground in dark
    // mode, in the same hues (paper.js). Only how it looks here: the saved preset stays as it is for the other skins.
    readonly property bool canDark: (Skin.data.style || {}).paper === true
    readonly property bool night: canDark && adapter.darkMode
    function onPaper(p, paper) { return paper ? Paper.look(p, adapter.darkMode === true) : p; }
    // Dark mode switched: the preset in use in its other colours. Hand-mixed ones are kept (unmixed) so that
    // switching back gives them as they were.
    property var unmixed: null
    Connections {
        target: adapter
        function onDarkModeChanged() { if (root.loaded && root.canDark) Qt.callLater(root.repaint); }
    }
    function repaint() {
        const p = allPresets.find(x => x.name === adapter.preset);
        if (p) { applyPreset(p, false, "short"); return; }
        const now = lookRecord(), same = x => x && presetFields.every(k => x[k] === now[k]);
        const to = unmixed && same(unmixed.shown) ? unmixed.from : onPaper(now, true);
        unmixed = { from: now, shown: to };
        applyPreset(to, false, "short");
    }
    // The preset wheel (the clock's ring of signs): the skin's signs, then the signs of the custom presets,
    // the 6 most recently saved plus the one in use, each once. signFor: a preset's sign, built-in or custom.
    readonly property int customSignMax: 6
    readonly property var customSigns: {
        const ring = Skin.glyphs.ring || [];
        const list = (adapter.customPresets || []).filter(c => c.glyph);
        let pick = list.slice(-customSignMax);
        const cur = list.find(c => c.name === adapter.preset);
        if (cur && pick.indexOf(cur) < 0) pick = pick.slice(1).concat([cur]);
        const out = [];
        for (const c of pick) { const g = Namer.signOf(c); if (ring.indexOf(g) < 0 && out.indexOf(g) < 0) out.push(g); }
        return out;
    }
    function signFor(name) {
        const b = Skin.glyphFor(name);
        if (b) return b;
        const c = (adapter.customPresets || []).find(x => x.name === name);
        return Namer.signOf(c);
    }
    readonly property string activeSign: signFor(adapter.preset)
    readonly property string activeName: shownName(adapter.preset) || "CUSTOM"
    function presetName(raw) { return (raw || "").trim().toUpperCase().slice(0, 14); }
    // Every name a new preset can't take: built-ins of every installed skin and the saved custom ones
    function takenNames() { return Skin.reservedNames.concat((adapter.customPresets || []).map(c => c.name)).concat(Object.keys(ownLabels).map(k => ownLabels[k].name)).concat(["CUSTOM"]); }
    function isBuiltin(name) { return presets.some(b => b.name === name) || Skin.reservedNames.indexOf(name) >= 0; }
    // By name, case-insensitive; the other skin's names map through the skin's aliases (MARK III → IRON)
    function findPreset(raw) {
        const n = presetName(raw);
        const hit = allPresets.find(x => x.name === n) || allPresets.find(x => x.label === n);
        if (hit) return hit;
        const alias = Skin.aliases[n];
        return alias ? allPresets.find(x => x.name === alias) || null : null;
    }

    // ── Skins ───────────────────────────────────
    // Each skin keeps its own last look; switching saves the one being left and puts the other back.
    function lookRecord() {
        return Object.assign({ name: adapter.preset, primary: adapter.primary, secondary: adapter.secondary, background: adapter.background },
                             adapter.themeExtras || {});
    }
    // r: a saved look; builtins: the skin's own presets (passed in: during a switch Theme.presets may still
    // be the old skin's); fallback: what an empty record gets
    function applyRecord(r, fallback, builtins, paper) {
        if (!r || !r.name) { applyPreset(fallback); return; }
        const built = (builtins || presets).find(x => x.name === r.name) || customLooks(paper).find(x => x.name === r.name);
        if (built) { applyPreset(built); return; }      // built-in / custom: its current colours
        adapter.preset = r.name;                        // CUSTOM (hand-mixed): the colours as they were
        const as = onPaper(filled(r), paper);           // mixed by day, back by night (or the other way)
        for (const k of presetFields) adapter[k] = typeof as[k] === "string" && as[k] ? as[k] : fallback[k];
        adapter.themeExtras = extrasOf(r);
    }
    // Once: settings from before skins. A STARK OS preset in use becomes its metal (MARK III → IRON) and is
    // kept as the legacy skin's look; a custom look stays as it is, for both skins.
    // One-time rename (AlchemOS): the pre-AlchemOS jarvis* / friday* keys (and saverStopJarvis, gameJarvis)
    // become orrin* / selene*. The adapter only writes the keys it declares, so the old values are read from
    // the file's raw text here, before anything saves, and the old keys are gone after the next write.
    // A copy of the file as it was is kept as settings.json.alchemos-bak. ~/.config/orrin/core/config.py
    // reads the old names too, for the moment before the HUD has run this.
    function newKeyOf(k) {
        if (k === "saverStopJarvis") return "saverStopOrrin";
        if (k === "gameJarvis") return "gameOrrin";
        if (/^jarvis[A-Z]/.test(k)) return "orrin" + k.slice(6);
        if (/^friday[A-Z]/.test(k)) return "selene" + k.slice(6);
        return "";
    }
    function migrateNames(raw) {
        let d = null;
        try { d = JSON.parse(raw); } catch (e) { return; }
        if (!d || typeof d !== "object") return;
        const old = Object.keys(d).filter(k => newKeyOf(k) !== "");
        if (old.length === 0) return;
        Quickshell.execDetached(["cp", "-n", file.path, file.path + ".alchemos-bak"]);
        const personaId = v => ({ jarvis: "orrin", friday: "selene" })[v] || v;
        for (const k of old) {
            const n = newKeyOf(k);
            if (n in d || !(n in adapter)) continue;          // already set under the new name, or no such setting
            adapter[n] = n === "orrinPersona" ? personaId(d[k]) : d[k];
        }
        adapter.orrinPersona = personaId(adapter.orrinPersona);
        console.log("settings: renamed " + old.length + " pre-AlchemOS keys (jarvis*/friday* → orrin*/selene*)");
        saveTimer.restart();
    }
    function migrateSkins() {
        if (adapter.skinVersion === 3) {
            // v4: ALCHEMOS moved to Pocket TTS (pocket/orrin_2, pocket/selene_1, speed 1): drop its saved record so
            // the new defaults apply; Kokoro speeds tuned for the old voices would rush the new ones
            const sv = Object.assign({}, adapter.skinVoices || {});
            delete sv.alchemos;
            adapter.skinVoices = sv;
            adapter.skinVersion = 4;
            applySkinVoiceDefaults();
            return;
        }
        if (adapter.skinVersion === 2) {
            // v3: ALCHEMOS's voices were picked (audition): drop the record saved for it before there were any
            // (and a stray one under "base"), so its defaults apply
            const sv = Object.assign({}, adapter.skinVoices || {});
            delete sv.alchemos; delete sv.base;
            adapter.skinVoices = sv;
            adapter.skinVersion = 4;
            applySkinVoiceDefaults();
            return;
        }
        if (adapter.skinVersion < 2) {
            // v2: voices became part of the skin. The voices set until now stay the legacy skin's, as they are.
            const sv = Object.assign({}, adapter.skinVoices || {});
            if (!sv.legacy) sv.legacy = voiceRecord();
            adapter.skinVoices = sv;
            if (adapter.skinVersion >= 1) { adapter.skinVersion = 4; applySkinVoiceDefaults(); return; }
        }
        if (adapter.skinVersion >= 1) { applySkinVoiceDefaults(); return; }
        const alch = Skin.current === "alchemos" ? Skin.own : (Skin.installed.alchemos || {});
        const al = alch.aliases || {};
        const sp = Object.assign({}, adapter.skinPresets || {});
        const old = lookRecord();
        if (al[old.name]) {
            sp.legacy = old;
            const metal = Skin.presetsOf("alchemos").find(x => x.name === al[old.name]);
            sp.alchemos = { name: metal.name, primary: metal.primary, secondary: metal.secondary, background: metal.background };
            switchingSkin = true;             // no flare for a migration
            if (Skin.current === "alchemos") applyPreset(metal);
            switchingSkin = false;
        } else {
            if (!sp.legacy || al[sp.legacy.name] === undefined) sp.legacy = old;
            sp.alchemos = old;
        }
        adapter.skinPresets = sp;
        adapter.skinVersion = 4;
        applySkinVoiceDefaults();
    }
    // ── Voices per skin ─────────────────────────
    // A skin's skin.json "voices" ({ orrin: { voice, speed, pitch }, friday: {…}, effect }) are its defaults;
    // what's set in Settings is remembered per skin (skinVoices) and comes back with the skin.
    readonly property var voiceKeys: ["orrinVoice", "orrinSpeed", "orrinPitch", "seleneVoice", "seleneSpeed", "selenePitch",
                                      "orrinEffect", "seleneEffect"]
    function voiceRecord() {
        const r = {};
        for (const k of voiceKeys) r[k] = adapter[k];
        return r;
    }
    function voiceDefaults(v) {          // skin.json voices → settings keys (only the ones it gives)
        const r = {};
        if (!v) return r;
        for (const who of ["orrin", "selene"]) {
            const p = v[who] || {};
            if (p.voice) r[who + "Voice"] = p.voice;
            if (typeof p.speed === "number") r[who + "Speed"] = p.speed;
            if (typeof p.pitch === "number") r[who + "Pitch"] = p.pitch;
            if (typeof p.effect === "string") r[who + "Effect"] = p.effect;     // per persona
        }
        if (v.effect && !r.orrinEffect) r.orrinEffect = v.effect;               // one for both
        if (v.effect && r.seleneEffect === undefined) r.seleneEffect = "";
        return r;
    }
    function applyVoices(r) {
        if (r.seleneEffect === undefined) r = Object.assign({ seleneEffect: "" }, r);   // records from before it existed: SAME
        for (const k of voiceKeys) if (r[k] !== undefined && adapter[k] !== r[k]) adapter[k] = r[k];
    }
    // The skin in use has no remembered voices yet but brings defaults: apply them once and remember them
    function applySkinVoiceDefaults() {
        const r = Skin.resolved;              // the id and its skin.json together (never one skin's id with another's data)
        if (r.id === "base") return;
        const sv = adapter.skinVoices || {};
        if (sv[r.id]) return;
        const d = voiceDefaults(r.own.voices);
        if (Object.keys(d).length === 0) return;
        applyVoices(d);
        adapter.skinVoices = Object.assign({}, sv, { [r.id]: voiceRecord() });
    }
    Connections { target: Skin; function onResolvedChanged() { if (root.loaded && adapter.skinVersion >= 3) root.applySkinVoiceDefaults(); } }

    function switchSkin(from, to) {
        const sv = Object.assign({}, adapter.skinVoices || {});
        sv[from] = voiceRecord();
        adapter.skinVoices = sv;
        if (sv[to]) applyVoices(sv[to]);       // else the new skin's defaults, once its file is read (onDataChanged)

        const sp = Object.assign({}, adapter.skinPresets || {});
        sp[from] = lookRecord();
        adapter.skinPresets = sp;
        adapter.skin = to;                    // Skin.presets follows once the skin's file is read
        const paper = ((Skin.installed[to] || {}).style || {}).paper === true;
        const builtins = Skin.presetsOf(to).map(p => onPaper(p, paper));
        switchingSkin = true;
        applyRecord(sp[to], builtins[0], builtins, paper);
        switchingSkin = false;
    }


    // Saves the colours currently applied (with an optional glyph, e.g. the namer's). "" on success, else the reason.
    function savePreset(raw, glyph) {
        const name = presetName(raw);
        if (name === "") return "Give it a name";
        if (isBuiltin(name) || name === "CUSTOM") return name + " is a built-in name";
        const entry = { name: name };
        if (glyph) entry.glyph = String(glyph);
        for (const k of presetFields) entry[k] = adapter[k];
        Object.assign(entry, extrasOf(adapter.themeExtras));      // the editor's tokens / targets go with it
        const list = (adapter.customPresets || []).filter(c => c.name !== name);
        list.push(entry);
        adapter.customPresets = list;     // new array → JsonAdapter notices and saves
        adapter.preset = name;
        return "";
    }
    function deletePreset(name) {
        adapter.customPresets = (adapter.customPresets || []).filter(c => c.name !== name);
        if (adapter.preset === name) adapter.preset = "CUSTOM";   // colours stay as they are
    }
    // Saves a whole preset entry (the theme editor's SAVE, an import): { name, glyph, primary, secondary,
    // background, tokens?, glow?, targets? }. Same name rules as savePreset. "" on success, else the reason.
    function saveEntry(e) {
        const name = presetName(e && e.name);
        if (name === "") return "Give it a name";
        if (isBuiltin(name) || name === "CUSTOM") return name + " is a built-in name";
        for (const k of presetFields) if (!isHex(e[k])) return "bad colour " + k;
        const entry = { name: name };
        if (e.glyph) entry.glyph = String(e.glyph).slice(0, 4);
        for (const k of presetFields) entry[k] = e[k].toLowerCase();
        Object.assign(entry, extrasOf(e));
        const list = (adapter.customPresets || []).filter(c => c.name !== name);
        list.push(entry);
        adapter.customPresets = list;
        return "";
    }

    // ── Theme schema ────────────────────────────
    // A theme = the three base colours plus optional extras; anything an extra leaves out stays derived the
    // way it always was, so a preset without extras (every built-in, every custom preset saved before the
    // editor) looks exactly as before. Stored flat in customPresets / themeExtras:
    //   tokens   { text, textSoft, dim, faint, deep }    HUD colours derived from the base colours otherwise
    //   glow     0.3..2                                  halo multiplier on top of the skin's (Style.glow)
    //   targets  { govee: { primary, accent }, kitty: { foreground, background, cursor, palette: [16] },
    //              cursor: { color }, hyprlock: { primary, secondary, background, muted },
    //              vscode: { background, foreground, keywords, strings, functions, numbers, types, comments } }
    // Exported as ~/.config/alchemos/themes/<name>.theme.json (themeFile / entryOfFile):
    //   { schema: "alchemos-theme", version: 1, name, glyph, colors: { primary, secondary, background, …tokens },
    //     glow, targets }
    readonly property string themeSchema: "alchemos-theme"
    readonly property int themeVersion: 1
    readonly property var tokenKeys: ["text", "textSoft", "dim", "faint", "deep"]
    readonly property var targetFields: ({
        govee: ["primary", "accent"],
        kitty: ["foreground", "background", "cursor"],
        cursor: ["color"],
        hyprlock: ["primary", "secondary", "background", "muted"],
        vscode: ["background", "foreground", "keywords", "strings", "functions", "numbers", "types", "comments"]
    })
    function isHex(v) { return typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v); }
    // Only the valid parts of a record's extras, empties dropped: { tokens?, glow?, targets? }
    function extrasOf(src) {
        const out = {};
        if (!src || typeof src !== "object") return out;
        const tk = {};
        for (const k of tokenKeys) if (src.tokens && isHex(src.tokens[k])) tk[k] = src.tokens[k].toLowerCase();
        if (Object.keys(tk).length) out.tokens = tk;
        if (typeof src.glow === "number" && isFinite(src.glow) && Math.abs(src.glow - 1) > 0.001)
            out.glow = Math.round(Math.max(0.3, Math.min(2, src.glow)) * 100) / 100;
        const tg = {};
        const st = src.targets && typeof src.targets === "object" ? src.targets : {};
        for (const t in targetFields) {
            const o = st[t] && typeof st[t] === "object" ? st[t] : {};
            const r = {};
            for (const f of targetFields[t]) if (isHex(o[f])) r[f] = o[f].toLowerCase();
            if (t === "kitty" && Array.isArray(o.palette) && o.palette.some(isHex))
                r.palette = Array.from({ length: 16 }, (_, i) => isHex(o.palette[i]) ? o.palette[i].toLowerCase() : "");
            if (Object.keys(r).length) tg[t] = r;
        }
        if (Object.keys(tg).length) out.targets = tg;
        return out;
    }
    // preset entry → the exported file
    function themeFile(e) {
        const ex = extrasOf(e);
        const f = { schema: themeSchema, version: themeVersion, name: presetName(e.name), glyph: e.glyph || "",
                    colors: Object.assign({ primary: e.primary, secondary: e.secondary, background: e.background }, ex.tokens || {}) };
        if (ex.glow !== undefined) f.glow = ex.glow;
        if (ex.targets) f.targets = ex.targets;
        return f;
    }
    // an exported file (parsed JSON) → { entry, error }: never throws; a bad colour anywhere is an error, not
    // silently dropped, so a typo in a hand-edited file says where it is
    function entryOfFile(d) {
        const bad = why => ({ entry: null, error: why });
        if (!d || typeof d !== "object" || Array.isArray(d)) return bad("not a theme file");
        if (d.schema !== themeSchema) return bad("not an " + themeSchema + " file");
        if (typeof d.version !== "number" || Math.floor(d.version) !== d.version || d.version < 1) return bad("no version");
        if (d.version > themeVersion) return bad("made by a newer version (" + d.version + ")");
        if (typeof d.name !== "string" || presetName(d.name) === "") return bad("no name");
        const c = d.colors;
        if (!c || typeof c !== "object") return bad("no colors");
        for (const k of presetFields) if (!isHex(c[k])) return bad("colors." + k + " is not #rrggbb");
        for (const k of tokenKeys) if (c[k] !== undefined && !isHex(c[k])) return bad("colors." + k + " is not #rrggbb");
        if (d.glow !== undefined && (typeof d.glow !== "number" || !isFinite(d.glow))) return bad("glow is not a number");
        const tg = d.targets;
        if (tg !== undefined && (typeof tg !== "object" || tg === null || Array.isArray(tg))) return bad("targets is not an object");
        for (const t in (tg || {})) {
            if (!targetFields[t]) continue;                  // unknown target: ignored (a later version's)
            const o = tg[t] || {};
            for (const f of targetFields[t]) if (o[f] !== undefined && o[f] !== "" && !isHex(o[f])) return bad("targets." + t + "." + f + " is not #rrggbb");
            if (t === "kitty" && o.palette !== undefined
                && (!Array.isArray(o.palette) || o.palette.length > 16 || o.palette.some(x => x !== "" && !isHex(x))))
                return bad("targets.kitty.palette: up to 16 #rrggbb (\"\" = derived)");
        }
        const tokens = {};
        for (const k of tokenKeys) if (isHex(c[k])) tokens[k] = c[k];
        const e = Object.assign({ name: presetName(d.name), glyph: typeof d.glyph === "string" ? d.glyph.slice(0, 4) : "",
                                  primary: c.primary.toLowerCase(), secondary: c.secondary.toLowerCase(), background: c.background.toLowerCase() },
                                extrasOf({ tokens: tokens, glow: d.glow, targets: tg }));
        return { entry: e, error: "" };
    }

    // ── Colors ──────────────────────────────────
    // Anything that isn't a colour (hand-edited settings.json, an old custom preset) falls back
    // to the accent / STARK instead of turning into black
    readonly property color rawPrimary: adapter.primary || ""
    readonly property color rawSecondary: adapter.secondary || ""
    readonly property color rawBg: adapter.background || ""
    readonly property color primary: rawPrimary.valid ? rawPrimary : presets[0].primary
    readonly property color secondary: rawSecondary.valid ? rawSecondary : primary
    readonly property color bg: rawBg.valid ? rawBg : presets[0].background

    function mix(a, b, t) {
        a = Qt.darker(a, 1.0); b = Qt.darker(b, 1.0);   // turns "#rrggbb" strings into colors
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }
    // A light theme (a pastel or white background): whatever goes toward white on a dark theme goes toward a dark ink instead
    readonly property bool light: luma(bg) > 0.35
    readonly property string lightInk: "#33263f"
    readonly property color hi: light ? lightInk : "#ffffff"
    readonly property color good: light ? "#2f8a66" : "#7cf5c1"      // charging
    function hot(c, f) { return light ? Qt.darker(c, 1 + (f - 1) * 0.5) : Qt.lighter(c, f); }     // a hovered / brightest shade
    // The HUD colours derived from the base three; a theme's tokens (themeExtras.tokens) replace any of them
    function deriveTokens(pc, sc, bc) {
        if (typeof pc === "string") pc = Qt.darker(pc, 1.0);          // "#rrggbb" → color (colours pass as they are)
        if (luma(Qt.darker(bc, 1.0)) > 0.35) return lightTokens(pc, bc);
        return {
            text: mix(pc, "#ffffff", 0.88),                                                 // bright text
            textSoft: mix(pc, "#ffffff", 0.7),                                              // body text
            dim: Qt.hsla(pc.hslHue, Math.min(1, pc.hslSaturation) * 0.38, 0.68, 1),         // labels
            faint: Qt.hsla(pc.hslHue, Math.min(1, pc.hslSaturation) * 0.25, 0.42, 1),       // hints
            deep: mix(bc, pc, 0.09)                                                         // panel fill
        };
    }
    function lightTokens(pc, bc) {
        const sat = Math.min(1, pc.hslSaturation);
        return {
            text: mix(pc, lightInk, 0.86), textSoft: mix(pc, lightInk, 0.66),
            dim: Qt.hsla(pc.hslHue, sat * 0.34, 0.4, 1), faint: Qt.hsla(pc.hslHue, sat * 0.3, 0.52, 1),
            deep: mix(bc, "#ffffff", 0.6)
        };
    }
    readonly property var extras: adapter.themeExtras || ({})
    readonly property var baseTokens: deriveTokens(primary, secondary, bg)
    function tokenOr(k, fallback) { const t = (extras.tokens || {})[k]; return isHex(t) ? t : fallback; }
    readonly property color text: tokenOr("text", baseTokens.text)
    readonly property color textSoft: tokenOr("textSoft", baseTokens.textSoft)
    readonly property color dim: tokenOr("dim", baseTokens.dim)
    readonly property color faint: tokenOr("faint", baseTokens.faint)
    readonly property color deep: tokenOr("deep", baseTokens.deep)
    readonly property real glowScale: typeof extras.glow === "number" ? extras.glow : 1     // Style.glow multiplies by it
    readonly property real panelAlpha: Math.max(0.5, Math.min(1, adapter.panelOpacity))   // HudFrame / search panel background
    // a target's override (themeExtras.targets.<target>.<field>) as a color, else the derived one
    function over(target, field, fallback) {
        const o = ((extras.targets || {})[target] || {})[field];
        return isHex(o) ? Qt.darker(o, 1.0) : fallback;
    }

    function p(a)  { return Qt.rgba(primary.r, primary.g, primary.b, a); }
    function s(a)  { return Qt.rgba(secondary.r, secondary.g, secondary.b, a); }
    function d(a)  { return Qt.rgba(deep.r, deep.g, deep.b, a); }
    function back(a) { return Qt.rgba(bg.r, bg.g, bg.b, a); }

    // CSS-style strings for Canvas drawing
    function css(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"; }
    function pc(a)  { return css(primary, a); }
    function sc(a)  { return css(secondary, a); }
    function lc(a)  { return css(mix(primary, hi, 0.6), a); }
    function slc(a) { return css(mix(secondary, hi, 0.5), a); }
    function hex(c) { return c.toString().replace("#", "").slice(-6); }

    // Keep Hyprland's window borders in the theme colors
    function pushToHyprland() {
        const p = hex(primary);
        Quickshell.execDetached(Hypr.config({
            general: { col: {
                active_border: { colors: ["rgba(" + p + "ee)", "rgba(" + p + "55)"], angle: 45 },
                inactive_border: "rgba(" + p + "22)"
            } },
            decoration: { shadow: { color: "rgba(" + p + "40)" } },
            misc: { background_color: "rgb(" + hex(bg) + ")" }
        }));
        pushLockConf();
    }

    // ── Lock screen ─────────────────────────────
    // hyprlock.conf = hyprlock.template.conf with the theme colours, one background block per
    // monitor (that screen's picture of its shut doors, LockState.lockPicture) and the clock /
    // password on the main screen. Rewritten when the colours or the monitors change.
    FileView { id: lockTemplate; path: Quickshell.env("HOME") + "/.config/hypr/hyprlock.template.conf"; watchChanges: true; onFileChanged: { reload(); hyprSync.restart(); } }
    readonly property string lockMonitors: Quickshell.screens.map(s => s.name + ":" + Roles.role(s) + ":" + s.height).join(" ") + " " + Skin.current
    onLockMonitorsChanged: hyprSync.restart()
    function syncLockConf() { hyprSync.restart(); }     // a screen's picture changed (LockState.lockPicture: a dock change swaps them)
    function lockConf() {
        const t = lockTemplate.text();
        if (!t) return "";
        const back = "rgb(" + hex(over("hyprlock", "background", bg)) + ")";
        const blocks =["background {\n    monitor =\n    color = " + back + "\n}"];
        let main = "", mainH = 0;
        for (const s of Quickshell.screens) {
            if (Roles.role(s) === "main") { main = s.name; mainH = s.height; }
            blocks.push("background {\n    monitor = " + s.name + "\n    path = " + LockState.lockPicture(s.name) +
                        "\n    color = " + back + "\n}");
        }
        // One pass, so a colour that's swapped in (SOLAR's primary is STARK's secondary)
        // isn't swapped again. 8fb4c4 = muted text (placeholder, battery) → the HUD's label colour.
        // __Y_*__: where the words sit on the main screen (Style.lockLayout: clear of the skin's seal there;
        // with no main screen they show on every screen, so the smallest decides).
        const h = mainH || Math.min(...Quickshell.screens.map(s => s.height));
        const txt = Skin.text;
        const swap = { "4fd8ff": hex(over("hyprlock", "primary", primary)), "ffb347": hex(over("hyprlock", "secondary", secondary)),
                       "05090f": hex(over("hyprlock", "background", bg)), "8fb4c4": hex(over("hyprlock", "muted", dim)),
                       "e8faff": light ? hex(text) : "e8faff",
                       "__HOME__": Quickshell.env("HOME"), "__BACKGROUNDS__": blocks.join("\n"), "__MAIN__": main,
                       "__LOCKTITLE__": txt.lockTitle, "__DENIED__": txt.denied,
                       "__FONT_LABEL__": Style.fonts.label, "__FONT_NUMERIC__": Style.fonts.numeric, "__FONT_FIELD__": Style.fonts.field,
                       "__LOCKPROMPT__": txt.lockPrompt, "__FP_READY__": txt.fprintReady, "__FP_PRESENT__": txt.fprintPresent,
                       "__Y_TITLE__": Style.lockY("title", h), "__Y_CLOCK__": Style.lockY("clock", h), "__Y_DATE__": Style.lockY("date", h),
                       "__Y_FIELD__": Style.lockY("field", h), "__Y_PROMPT__": Style.lockY("prompt", h),
                       "__BATTERY_POS__": Style.lockLayout.battery.join(", ") };
        return t.replace(new RegExp(Object.keys(swap).join("|"), "g"), m => String(swap[m]));
    }
    function pushLockConf() {
        const conf = lockConf();
        if (conf === "") return;
        Quickshell.execDetached(["sh", "-c",
            "d=~/.config/hypr; printf '%s' \"$1\" > $d/.hyprlock.tmp && mv $d/.hyprlock.tmp $d/hyprlock.conf",
            "sh", conf]);
    }
    // ── Kitty ───────────────────────────────────
    // Writes ~/.config/kitty/alchemos-theme.conf (included from kitty.conf) and
    // SIGUSR1s every kitty so open windows recolor live.
    function luma(c) {
        const f = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    }
    function contrast(a, b) {
        const x = luma(a), y = luma(b);
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
    }
    // Lighten an HSL color (on a light ground: darken it) until it reads at `need`:1 against `under`
    function readable(hue, sat, light, need, under) {
        let c = Qt.hsla(((hue % 360) + 360) % 360 / 360, sat, light, 1);
        const step = luma(under) > 0.35 ? -0.01 : 0.01;
        while (contrast(c, under) < need && light < 0.95 && light > 0.05) {
            light += step;
            c = Qt.hsla(((hue % 360) + 360) % 360 / 360, sat, light, 1);
        }
        return c;
    }
    readonly property color termBack: mix(bg, primary, 0.06)
    // 16 ANSI colours tuned to the theme — shared by kitty and VS Code's terminal. A theme's
    // targets.kitty.palette replaces any of them ("" = this derived one).
    function termPalette() {
        const pal = basePalette(primary, termBack);
        const ov = ((extras.targets || {}).kitty || {}).palette || [];
        for (let i = 0; i < 16; i++) if (isHex(ov[i])) pal[i] = Qt.darker(ov[i], 1.0);
        return pal;
    }
    function basePalette(pc, back) {
        if (typeof pc === "string") pc = Qt.darker(pc, 1.0);
        if (typeof back === "string") back = Qt.darker(back, 1.0);
        const hue = Math.max(0, pc.hslHue) * 360;
        const sat = Math.min(1, pc.hslSaturation);
        const pal = [];
        const day = luma(back) > 0.35;              // a light terminal: "white" is the ink
        pal[0] = Qt.hsla(hue / 360, sat * 0.35, day ? 0.3 : 0.16, 1);
        pal[7] = Qt.hsla(hue / 360, sat * 0.2, day ? 0.36 : 0.78, 1);
        pal[8] = readable(hue, sat * 0.18, 0.45, 4.0, back);          // fish autosuggestions, comments
        pal[15] = Qt.hsla(hue / 360, sat * 0.3, day ? 0.2 : 0.93, 1);
        // red green yellow blue magenta cyan — nudged ≤8° toward the theme hue so they stay distinct
        [355, 125, 48, 215, 300, 182].forEach((h, i) => {
            const d = ((hue - h + 540) % 360) - 180;
            const h2 = h + Math.max(-8, Math.min(8, d * 0.15));
            pal[i + 1] = readable(h2, 0.68, 0.58, 5.0, back);
            pal[i + 9] = readable(h2, 0.85, 0.72, 7.5, back);
        });
        return pal;
    }
    function kittyConf() {
        const back = over("kitty", "background", termBack);
        const pal = termPalette();
        const c = x => "#" + hex(x);
        const lines = [
            "# Generated by quickshell/Theme.qml — edits are overwritten on theme change",
            "foreground " + c(over("kitty", "foreground", mix(primary, hi, 0.85))),
            "background " + c(back),
            "background_opacity " + (adapter.terminalGlass ? "0.85" : "1.0"),
            "selection_foreground " + c(back),
            "selection_background " + c(primary),
            "cursor " + c(over("kitty", "cursor", primary)),
            "cursor_text_color " + c(back),
            "url_color " + c(secondary),
            "active_border_color " + c(primary),
            "inactive_border_color " + c(mix(back, primary, 0.3)),
            "tab_bar_background " + c(back),
            "active_tab_foreground " + c(back),
            "active_tab_background " + c(primary),
            "inactive_tab_foreground " + c(dim),
            "inactive_tab_background " + c(mix(back, primary, 0.15))
        ];
        for (let i = 0; i < 16; i++) lines.push("color" + i + " " + c(pal[i]));
        return lines.join("\n") + "\n";
    }
    function pushToKitty() {
        Quickshell.execDetached(["sh", "-c",
            "d=~/.config/kitty; mkdir -p $d && printf '%s' \"$1\" > $d/.alchemos-theme.tmp && mv $d/.alchemos-theme.tmp $d/alchemos-theme.conf && pkill -USR1 -x kitty",
            "sh", kittyConf()]);
    }

    // ── Heroic ──────────────────────────────────
    // Writes ~/.config/heroic/themes/alchemos.css (Heroic's custom theme "alchemos",
    // customThemesPath = that folder). Heroic reads it on its next launch.
    function heroicCss() {
        const c = x => "#" + hex(x);
        const back = bg;
        const vars = {
            "accent": c(secondary), "accent-overlay": c(mix(secondary, hi, 0.4)), "navbar-accent": c(primary),
            "background": c(back), "body-background": "var(--background)", "background-darker": c(light ? mix(back, primary, 0.12) : mix(back, "#000000", 0.4)),
            "current-background": "var(--body-background)",
            "navbar-background": c(mix(back, primary, 0.06)), "navbar-active-background": c(mix(back, primary, 0.14)),
            "gradient-body-background": "linear-gradient( 90deg, var(--background-darker) -32px, var(--body-background) 64px, var(--body-background) 100% )",
            "input-background": c(mix(back, primary, 0.09)), "modal-background": c(mix(back, primary, 0.04)), "modal-border": c(primary) + "55",
            "success": c(secondary), "success-hover": c(mix(secondary, "#000000", 0.15)),
            "primary": c(primary), "primary-hover": c(mix(primary, "#000000", 0.15)), "danger": c(termPalette()[9]),
            "text-title": c(mix(primary, hi, 0.85)), "text-default": c(textSoft), "text-secondary": c(hi),
            "osk-background": "var(--body-background)", "osk-button-background": "var(--input-background)", "osk-button-border": "var(--navbar-background)",
            "action-icon": c(dim), "action-icon-hover": "var(--accent)", "action-icon-active": "var(--text-default)",
            "download-button": c(primary), "success-button": c(secondary), "secondary-button": c(primary),
            "titlebar-color": c(back), "titlebar-symbol-color": c(primary)
        };
        return "/* Generated by quickshell/Theme.qml — edits are overwritten on theme change */\nbody.alchemos {\n"
            + Object.keys(vars).map(k => "  --" + k + ": " + vars[k] + ";").join("\n") + "\n}\n";
    }
    function pushToHeroic() {
        Quickshell.execDetached(["sh", "-c",
            "d=~/.config/heroic; [ -d $d ] || exit 0; mkdir -p $d/themes && printf '%s' \"$1\" > $d/themes/.alchemos.tmp && mv $d/themes/.alchemos.tmp $d/themes/alchemos.css",
            "sh", heroicCss()]);
    }

    // ── VS Code ─────────────────────────────────
    // alchemos-code-theme merges just these two keys into ~/.config/Code/User/settings.json;
    // VS Code watches that file, so open windows recolor live. Overlays use alpha,
    // every background stays solid.
    function ink(c, under) {          // lighten toward white (on a light ground: darken) until it reads at 4.5:1
        const to = luma(under) > 0.35 ? Qt.darker(lightInk, 1.0) : Qt.rgba(1, 1, 1, 1);
        let x = c;
        for (let t = 0.05; contrast(x, under) < 4.5 && t <= 1; t += 0.05) x = mix(c, to, t);
        return x;
    }
    function codeTheme() {
        const back = over("vscode", "background", termBack);
        const side = mix(bg, primary, 0.035);              // title / activity / side bars
        const raised = mix(back, primary, 0.1);            // inputs, menus, widgets
        const line = mix(back, primary, 0.22);
        const fg = over("vscode", "foreground", mix(primary, hi, 0.85));
        const pal = termPalette();
        const c = x => "#" + hex(x);
        const a = (x, alpha) => c(x) + alpha;
        const on = x => contrast(x, back) >= contrast(x, Qt.rgba(1, 1, 1, 1)) ? c(back) : "#ffffff";
        const P = c(primary), S = c(secondary);
        // Syntax colours — shared by TextMate tokens, semantic tokens and bracket pairs (a theme's
        // targets.vscode replaces any of them)
        const syn = codeSyntax(primary, secondary, back);
        const kw = over("vscode", "keywords", syn.keywords), fn = over("vscode", "functions", syn.functions),
              str = over("vscode", "strings", syn.strings), num = over("vscode", "numbers", syn.numbers),
              typ = over("vscode", "types", syn.types), cmt = over("vscode", "comments", pal[8]);
        const wb = {
            "focusBorder": P, "foreground": c(fg), "descriptionForeground": c(dim), "icon.foreground": c(textSoft),
            "selection.background": a(primary, "66"), "widget.shadow": light ? a(primary, "33") : "#00000080",
            "editor.background": c(back), "editor.foreground": c(fg), "editorGutter.background": c(back),
            "editorCursor.foreground": P, "editorCursor.background": c(back),
            "editor.selectionBackground": a(primary, "4d"), "editor.inactiveSelectionBackground": a(primary, "26"),
            "editor.selectionHighlightBackground": a(primary, "26"), "editor.selectionHighlightBorder": a(primary, "80"),
            "editor.wordHighlightBackground": a(primary, "1f"), "editor.wordHighlightStrongBackground": a(primary, "33"),
            "editor.findMatchBackground": a(secondary, "55"), "editor.findMatchBorder": S, "editor.findMatchHighlightBackground": a(secondary, "26"),
            "editor.lineHighlightBackground": c(mix(back, primary, 0.04)), "editor.lineHighlightBorder": c(mix(back, primary, 0.04)),
            "editorLineNumber.foreground": c(faint), "editorLineNumber.activeForeground": P,
            "editorIndentGuide.background1": a(primary, "1a"), "editorIndentGuide.activeBackground1": a(primary, "66"),
            "editorBracketMatch.border": P, "editorBracketMatch.background": a(primary, "1a"),
            "editorWidget.background": c(raised), "editorWidget.border": c(line),
            "editorSuggestWidget.background": c(raised), "editorSuggestWidget.border": c(line),
            "editorSuggestWidget.selectedBackground": a(primary, "33"), "editorSuggestWidget.highlightForeground": P,
            "editorHoverWidget.background": c(raised), "editorHoverWidget.border": c(line),
            "editorGroup.border": c(line), "editorGroupHeader.tabsBackground": c(side),
            "tab.activeBackground": c(back), "tab.activeForeground": c(fg), "tab.activeBorderTop": P, "tab.activeBorder": c(back),
            "tab.inactiveBackground": c(side), "tab.inactiveForeground": c(dim), "tab.border": c(side), "tab.hoverBackground": c(raised),
            "titleBar.activeBackground": c(side), "titleBar.activeForeground": c(fg), "titleBar.border": c(line),
            "titleBar.inactiveBackground": c(side), "titleBar.inactiveForeground": c(dim),
            "activityBar.background": c(side), "activityBar.foreground": P, "activityBar.inactiveForeground": c(dim),
            "activityBar.activeBorder": P, "activityBar.border": c(line),
            "activityBarBadge.background": P, "activityBarBadge.foreground": on(primary),
            "sideBar.background": c(side), "sideBar.foreground": c(textSoft), "sideBar.border": c(line), "sideBarTitle.foreground": P,
            "sideBarSectionHeader.background": c(side), "sideBarSectionHeader.foreground": c(dim), "sideBarSectionHeader.border": c(line),
            "list.activeSelectionBackground": a(primary, "33"), "list.activeSelectionForeground": c(fg),
            "list.inactiveSelectionBackground": a(primary, "1f"), "list.hoverBackground": a(primary, "14"),
            "list.focusOutline": P, "list.highlightForeground": P,
            "statusBar.background": P, "statusBar.foreground": on(primary), "statusBar.border": P, "statusBar.noFolderBackground": P,
            "statusBar.debuggingBackground": S, "statusBar.debuggingForeground": on(secondary),
            "statusBarItem.remoteBackground": S, "statusBarItem.remoteForeground": on(secondary),
            "button.background": P, "button.foreground": on(primary), "button.hoverBackground": c(mix(primary, "#ffffff", 0.2)),
            "button.secondaryBackground": c(raised), "button.secondaryForeground": c(fg),
            "badge.background": P, "badge.foreground": on(primary), "progressBar.background": P,
            "input.background": c(raised), "input.border": c(line), "input.foreground": c(fg), "inputOption.activeBorder": P,
            "dropdown.background": c(raised), "dropdown.border": c(line), "checkbox.border": c(line),
            "menu.background": c(raised), "menu.border": c(line), "menu.selectionBackground": a(primary, "33"),
            "quickInput.background": c(raised), "quickInputList.focusBackground": a(primary, "33"),
            "notifications.background": c(raised), "notifications.border": c(line),
            "textLink.foreground": S, "textLink.activeForeground": S,
            "scrollbarSlider.background": a(primary, "26"), "scrollbarSlider.hoverBackground": a(primary, "40"),
            "scrollbarSlider.activeBackground": a(primary, "66"),
            "panel.background": c(back), "panel.border": c(line),
            "panelTitle.activeBorder": P, "panelTitle.activeForeground": c(fg), "panelTitle.inactiveForeground": c(dim),
            "terminal.background": c(back), "terminal.foreground": c(fg), "terminalCursor.foreground": P,
            "terminal.selectionBackground": a(primary, "4d"), "terminal.border": c(line), "sash.hoverBorder": P,
            // Errors / git / diffs keep their meaning but use the terminal's theme-nudged hues
            "editorError.foreground": c(pal[9]), "editorWarning.foreground": c(pal[11]), "editorInfo.foreground": c(pal[12]),
            "gitDecoration.addedResourceForeground": c(pal[10]), "gitDecoration.untrackedResourceForeground": c(pal[14]),
            "gitDecoration.modifiedResourceForeground": c(str), "gitDecoration.deletedResourceForeground": c(pal[9]),
            "gitDecoration.conflictingResourceForeground": c(pal[13]), "gitDecoration.ignoredResourceForeground": c(faint),
            "editorGutter.addedBackground": c(pal[2]), "editorGutter.modifiedBackground": S, "editorGutter.deletedBackground": c(pal[1]),
            "diffEditor.insertedTextBackground": a(pal[2], "33"), "diffEditor.removedTextBackground": a(pal[1], "33"),
            "diffEditor.insertedLineBackground": a(pal[2], "14"), "diffEditor.removedLineBackground": a(pal[1], "14"),
            "editorOverviewRuler.border": c(line), "editorOverviewRuler.selectionHighlightForeground": a(primary, "99"),
            "editorOverviewRuler.findMatchForeground": a(secondary, "99"), "editorOverviewRuler.modifiedForeground": S,
            "editorOverviewRuler.addedForeground": c(pal[2]), "editorOverviewRuler.deletedForeground": c(pal[1]),
            "editorOverviewRuler.errorForeground": c(pal[9]), "editorOverviewRuler.warningForeground": c(pal[11]),
            "editorBracketHighlight.unexpectedBracket.foreground": c(pal[9])
        };
        ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"].forEach((n, i) => {
            wb["terminal.ansi" + n] = c(pal[i]);
            wb["terminal.ansiBright" + n] = c(pal[i + 8]);
        });
        // Nested brackets cycle through the accent variations; their guides are dimmer copies
        [kw, str, fn, num, typ, dim].forEach((x, i) => {
            wb["editorBracketHighlight.foreground" + (i + 1)] = c(x);
            wb["editorBracketPairGuide.activeBackground" + (i + 1)] = a(x, "99");
            wb["editorBracketPairGuide.background" + (i + 1)] = a(x, "33");
        });
        const tok = {
            "comments": c(cmt), "keywords": c(kw), "functions": c(fn), "strings": c(str),
            "numbers": c(num), "types": c(typ), "variables": c(textSoft)
        };
        // Python / C++ extensions colour code semantically, which would bypass the rules above
        const sem = { "enabled": true, "rules": {
            "keyword": c(kw), "function": c(fn), "method": c(fn), "macro": c(fn),
            "class": c(typ), "struct": c(typ), "type": c(typ), "interface": c(typ), "enum": c(typ),
            "typeParameter": c(typ), "namespace": c(mix(typ, hi, 0.3)),
            "string": c(str), "number": c(num), "enumMember": c(num), "comment": c(cmt),
            "variable": c(textSoft), "parameter": c(mix(textSoft, secondary, 0.25)),
            "property": c(mix(textSoft, primary, 0.25)), "variable.readonly": c(num), "*.decorator": c(str)
        } };
        return JSON.stringify({ "workbench.colorCustomizations": wb, "editor.tokenColorCustomizations": tok,
                                "editor.semanticTokenColorCustomizations": sem });
    }
    function codeSyntax(pc, sc, back) {
        const to = luma(Qt.darker(back, 1.0)) > 0.35 ? lightInk : "#ffffff";
        return { keywords: ink(pc, back), functions: ink(mix(pc, to, 0.45), back),
                 strings: ink(sc, back), numbers: ink(mix(sc, to, 0.35), back), types: ink(mix(pc, sc, 0.5), back) };
    }
    // What every token and target would be for a preset entry with no overrides (the theme editor shows these
    // as the "derived" values and as the starting point of an override), "#rrggbb"
    function derivedOf(e) {
        const col = v => Qt.darker(v, 1.0);
        const hx = c => "#" + hex(c);
        const pc = col(e.primary), sc = col(e.secondary), bc = col(e.background);
        const bt = deriveTokens(pc, sc, bc);
        const dimNow = e.tokens && isHex(e.tokens.dim) ? col(e.tokens.dim) : bt.dim;
        const tb = mix(bc, pc, 0.06);
        const vb = e.targets && e.targets.vscode && isHex(e.targets.vscode.background) ? col(e.targets.vscode.background) : tb;
        const pal = basePalette(pc, tb);          // as termPalette(): against the derived terminal background
        const syn = codeSyntax(pc, sc, vb);
        const fg = mix(pc, luma(bc) > 0.35 ? lightInk : "#ffffff", 0.85);
        const tokens = {};
        for (const k of tokenKeys) tokens[k] = hx(bt[k]);
        return {
            tokens: tokens,
            govee: { primary: hx(pc), accent: hx(sc) },
            kitty: { foreground: hx(fg), background: hx(tb), cursor: hx(pc), palette: pal.map(hx) },
            cursor: { color: hx(pc) },
            hyprlock: { primary: hx(pc), secondary: hx(sc), background: hx(bc), muted: hx(dimNow) },
            vscode: { background: hx(tb), foreground: hx(fg), keywords: hx(syn.keywords), strings: hx(syn.strings),
                      functions: hx(syn.functions), numbers: hx(syn.numbers), types: hx(syn.types),
                      comments: hx(pal[8]) }
        };
    }
    function pushToCode() {
        Quickshell.execDetached(["alchemos-code-theme", codeTheme()]);
    }

    // ── Ambient lights (Govee strip) ────────────
    function pushToGovee() {
        Quickshell.execDetached(["alchemos-govee", "theme", hex(over("govee", "primary", primary)), hex(over("govee", "accent", secondary))]);
    }

    // ── Cursor ──────────────────────────────────
    // ~/.config/alchemos-cursor/build.sh renders the ALCHEMOS cursor theme in the accent
    // (cached per colour) and applies it with `hyprctl setcursor`. One build at a time;
    // a change mid-build runs once more afterwards with whatever is current then.
    readonly property bool cursorAnimated: adapter.cursorAnimated
    readonly property var cursorSizes: [24, 32, 48]
    function cursorFill() { return Math.max(20, Math.min(90, Math.round(adapter.cursorOpacity / 5) * 5)); }   // 5% steps keep the cache useful
    function cursorStep(dir) {
        const i = cursorSizes.indexOf(adapter.cursorSize);
        return cursorSizes[Math.max(0, Math.min(cursorSizes.length - 1, (i < 0 ? 0 : i) + dir))];
    }
    property bool cursorPending: false
    function pushCursor() {
        if (!root.loaded) return;
        if (cursorBuild.running) { cursorPending = true; return; }
        cursorBuild.command = [Quickshell.env("HOME") + "/.config/alchemos-cursor/build.sh", hex(over("cursor", "color", night ? Paper.ink(primary, Paper.PAPER, 3.4) : primary)),      // its edge is paper, also in dark mode
            cursorAnimated ? "animated" : "static", String(cursorStep(0)), String(cursorFill()),
            Skin.cursorDir];          // the skin's busy-cursor templates ("" = the default art)
        cursorBuild.running = true;
    }
    Process {
        id: cursorBuild
        onExited: if (root.cursorPending) { root.cursorPending = false; root.pushCursor(); }
    }

    // live: the theme editor's preview is on and its edits stream out. Then the external pushes run at most
    // every 100 ms while a slider is dragged (≤10 Hz, instead of waiting for it to stop), the Govee strip gets
    // the colour once a drag settles (its wipe plays per change, not per frame), and the cursor (a ~1 s
    // build) waits for releaseCursor() at PREVIEW / SAVE / KEEP / REVERT.
    property bool live: false
    property bool holdCursor: false
    property bool cursorDirty: false
    function kick(t) { if (live) { if (!t.running) t.start(); } else t.restart(); }
    function syncCursor() { if (holdCursor) cursorDirty = true; else cursorSync.restart(); }
    function releaseCursor() {
        holdCursor = false;
        if (cursorDirty) { cursorDirty = false; cursorSync.restart(); }
    }
    function syncAll() { kick(hyprSync); kick(kittySync); kick(heroicSync); kick(codeSync); goveeSync.restart(); syncCursor(); }
    onPrimaryChanged: syncAll()
    onBgChanged: { kick(hyprSync); kick(kittySync); kick(heroicSync); kick(codeSync); }
    onSecondaryChanged: { kick(hyprSync); kick(kittySync); kick(heroicSync); kick(codeSync); goveeSync.restart(); }
    // tokens and targets reach kitty, VS Code, hyprlock, Govee and the cursor too (only on a real change: the
    // file watcher's reload hands the adapter an equal object after every save)
    property string extrasJson: "{}"
    onExtrasChanged: {
        const j = JSON.stringify(extras);
        if (j === extrasJson) return;
        extrasJson = j;
        syncAll();
    }
    Connections {
        target: adapter
        function onTerminalGlassChanged() { kittySync.restart(); }
        function onCursorSizeChanged() { cursorSync.restart(); }
        function onCursorOpacityChanged() { cursorSync.restart(); }
    }
    onCursorAnimatedChanged: cursorSync.restart()
    Connections { target: Skin; function onCursorDirChanged() { cursorSync.restart(); } }
    onLoadedChanged: { if (loaded) { migrateSkins(); restorePreview(); } cursorSync.restart(); }
    // the HUD stopped during a theme PREVIEW (no KEEP): the look from before it comes back, like a
    // display change nobody confirmed
    function restorePreview() {
        const r = adapter.themePreview;
        if (!r || !r.name) return;
        restoreLook(r);
        adapter.themePreview = null;
        console.log("theme: a preview was never kept; put back " + r.name);
    }
    // External pushes wait for a skin / ignite animation to end (IgniteState.busy), then go out one
    // after another (pushQueue), so a theme change never stalls the animation: hyprctl, kitty's
    // SIGUSR1, VS Code reloading its settings and the cursor build all compete for the CPU. The Govee
    // command goes at once: the strip's own wipe should run alongside the HUD's.
    property var pushQueue: []
    function push(fn) {
        if (pushQueue.indexOf(fn) < 0) pushQueue = pushQueue.concat([fn]);
        if (!IgniteState.busy && !pushRunner.running) pushRunner.start();
    }
    Timer {
        id: pushRunner
        interval: 120                 // a little air between pushes
        repeat: true
        onTriggered: {
            if (IgniteState.busy) { stop(); return; }
            if (root.pushQueue.length === 0) { stop(); return; }
            const fn = root.pushQueue[0];
            root.pushQueue = root.pushQueue.slice(1);
            fn();
        }
    }
    Connections { target: IgniteState; function onBusyChanged() { if (!IgniteState.busy && root.pushQueue.length) pushRunner.start(); } }
    Timer { id: hyprSync; interval: root.live ? 100 : 300; onTriggered: root.push(root.pushToHyprland) }
    Timer { id: kittySync; interval: root.live ? 100 : 300; onTriggered: root.push(root.pushToKitty) }
    Timer { id: heroicSync; interval: root.live ? 100 : 300; onTriggered: root.push(root.pushToHeroic) }
    Timer { id: codeSync; interval: root.live ? 100 : 300; onTriggered: root.push(root.pushToCode) }
    Timer { id: goveeSync; interval: root.live ? 400 : 300; onTriggered: root.pushToGovee() }
    Timer { id: cursorSync; interval: 600; onTriggered: root.push(root.pushCursor) }   // longer: a cold build is ~1 s
    Component.onCompleted: { hyprSync.restart(); kittySync.restart(); heroicSync.restart(); codeSync.restart(); goveeSync.restart(); }
    // `hyprctl reload` resets border colors → push them again
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded") { hyprSync.restart(); cursorSync.restart(); } }
    }
}
