pragma Singleton
// Skins: the look of the HUD, never its behaviour. Every feature lives in the main tree and works in
// every skin; a skin is just a folder, skins/<id>/, holding skin.json and, optionally, files it names.
// See docs/SKINS.md and skins/_template/.
//
// A skin provides (all optional; anything left out comes from BASE below, today's hologram look):
//   presets + aliases   built-in colour presets (with glyphs) and other names for them
//   personas, text      names / glyphs / accents of the two personas, the HUD's wording
//   osName              what the assistant calls the desktop
//   glyphs              { ring: [...] signs round the clock, the lock seal and the skin transition; sun }
//   style               tokens read by the shared components (Style.qml)
//   components          overrides of the default clock / scene / transition (files in the skin's folder)
//   cursor              a folder of busy-cursor templates (wait.svg, progress.svg) for alchemos-cursor/build.sh
//   namer, voices       preset auto-namer (Settings → SAVE AS PRESET) and voice defaults
//   editor              the theme editor's wording (title, buttons, sections, labels)
//   skinEditor          the skin editor's wording (SkinEditor.qml: title, sections, buttons, labels)
//   text.combat         combat (gaming) mode's wording (toast, bar marker, telemetry wall, control tile)
//   text.sort           the Downloads sorter's toast and control center tile (Sort.qml)
//   text.sd             the photo picker and the SD card's notification (Sd.qml)
//   hidden              listed in Settings only once skins have been unlocked (the legacy skin)
//
//   alchemos   skins/alchemos (this repo; the default)
//   legacy     skins/legacy: the private overlay (its own repo, ignored here). Missing = no such skin.
//   _template  skins/_template: never listed; the starting point for a new skin
//
// The skin in use is read synchronously (no flicker at start-up); the list of installed skins is
// scanned in the background (Settings' SKIN row, `skin list`).
// Settings: cfg.skin, cfg.skinPresets (each skin's last look), cfg.skinUnlocked.
//   qs ipc call skin get | set <id> | toggle | list
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string defaultSkin: "alchemos"
    readonly property string hiddenSkin: "legacy"        // the app search's hidden word toggles to and from it

    // ── BASE: what a skin leaves out. Today's hologram look, neutral wording ──
    readonly property var base: ({
        id: "base",
        label: "HUD",
        osName: "the desktop",
        presets: [
            { name: "CYAN",    primary: "#4fd8ff", secondary: "#ffb347", background: "#05090f" },
            { name: "CRIMSON", primary: "#ff5a4d", secondary: "#ffd24d", background: "#0c0505" },
            { name: "VIOLET",  primary: "#b48cff", secondary: "#7fe0ff", background: "#08050f" },
            { name: "EMERALD", primary: "#4dff88", secondary: "#d4ff4d", background: "#030a05" },
            { name: "ICE",     primary: "#d6f1ff", secondary: "#6fa8ff", background: "#05080f" },
            { name: "AMBER",   primary: "#ffb347", secondary: "#ff6b8a", background: "#0c0705" }
        ],
        aliases: {},
        glyphs: { ring: [], sun: "" },
        components: {},
        seasons: {},            // per season pack: { "<pack>": { colors, params, … } } over the pack's own look (docs/SEASONS.md)
        cursor: "",
        personas: {
            orrin: { name: "JARVIS", call: "Jarvis", dotted: "J.A.R.V.I.S", glyph: "◉", idle: "○", starting: "◌", accent: "" },
            selene: { name: "FRIDAY", call: "Friday", dotted: "F.R.I.D.A.Y", glyph: "◈", idle: "◇", starting: "◇", accent: "" }
        },
        text: {
            os: "HUD", control: "HUD // CONTROL", settings: "HUD // SETTINGS",
            host: "stark",          // the diagnostics wall's user@host line (LEGACY reads this base value)
            seasonTitle: "SEASON", seasonOn: "{pack}", seasonOff: "OFF",    // the OSD when a season turns on / off ({pack} = its name)
            lockMessage: "LOCKING", lockSub: "", unlockMessage: "UNLOCKED", lockTitle: "LOCKED", denied: "TRY AGAIN",
            lockGlyph: "◆", mark: "◆", clockName: "Clock",
            // hyprlock's password box and fingerprint lines; the HUD's unlock / power words ({name} = greetName)
            lockPrompt: "ENTER PASSPHRASE", fprintReady: "PASSPHRASE OR FINGERPRINT", fprintPresent: "SCANNING…",
            unlockSub: "WELCOME BACK, {name}", powerTitle: "POWER // SELECT",
            shutdownMessage: "SHUTTING DOWN", rebootMessage: "REBOOTING", logoutMessage: "SIGNING OFF",
            powerSub: "SAVING STATE // POWERING DOWN SYSTEMS", logoutSub: "SEE YOU SOON, {name}",
            cursorHint: "The busy cursor turns while apps load · off shows a still frame",
            transitionTitle: "", transitionSub: "",
            profileTheme: "◆ {profile} keeps {preset}",     // Settings → APPEARANCE when the display profile keeps its own preset
            // combat (gaming) mode's wording: GameToast.qml, the bar's marker, CombatTelemetry.qml, the control
            // center tile. {screen} {n} {disk} are filled in. Its icons are the skin's combatOn / combatOff (Style.icons;
            // none = the Nerd-font crosshairs / gamepad).
            combat: {
                toastOn: "COMBAT MODE ENGAGED", toastOff: "COMBAT MODE DISENGAGED",
                subOff: "SYSTEMS RESTORED · HUD ONLINE", subBattery: "ON BATTERY · BALANCED PROFILE · PLUG IN FOR FULL POWER",
                subPower: "PERFORMANCE PROFILE", subEffects: "EFFECTS OFFLINE", subSilent: "HUD SILENT", subIdle: "STANDING BY FOR TARGETS",
                bar: "COMBAT", barBattery: "COMBAT · BATTERY",
                tile: "COMBAT MODE", tileOn: "engaged",
                header: "COMBAT TELEMETRY // {screen}", session: "ENGAGED",
                cpu: "PROCESSOR // {n} THREADS", heat: "PKG", throttle: "▲ THERMAL THROTTLE", steady: "● NO THROTTLING",
                gpu: "iGPU // INTEL ARC", gpuTemp: "TEMP: PKG SENSOR", gpuThrottled: "THROTTLED",
                ram: "MEMORY", ramShared: "SHARED WITH iGPU",
                fans: "COOLING", noFans: "NO FAN SENSOR",
                power: "POWER", disk: "GAME DISK // {disk}"
            },
            // photos (Sd.qml, SdPicker.qml): the SD card's notification, the picker, a backup's and a
            // send's steps; {label} {n} {phone} {done} {mb} {of} {gb} {p} {to}
            sd: {
                found: "Card detected", foundBackup: "Backing up {n} to the computer", open: "OPEN", title: "PHOTOS // {label}", starred: "{n} favourites",
                tabLibrary: "LIBRARY", tabCard: "SD CARD", tabFav: "FAVOURITES",
                hint: "CLICK OPENS   ·   F FAVOURITE   ·   SPACE / CTRL / SHIFT SELECT   ·   R ROTATE   ·   DEL DELETE",
                hintBig: "← → BROWSE   ·   F FAVOURITE   ·   R ROTATE   ·   DEL DELETE   ·   ESC BACK",
                send: "SEND FAVOURITES", cancel: "CANCEL", eject: "EJECT", ejectAnyway: "STOP BACKUP + EJECT?",
                backupOn: "AUTO BACKUP · ON", backupOff: "AUTO BACKUP · OFF", retry: "TRY AGAIN", backupNow: "BACK UP NOW", folder: "OPEN FOLDER",
                selected: "{n} selected", all: "SELECT ALL", clear: "CLEAR", sendPicked: "SEND TO IPHONE", fav: "★ ADD", unfav: "☆ UNSTAR",
                move: "MOVE TO…", copy: "COPY TO…", left: "↺", right: "↻", undo: "UNDO", del: "DELETE", delPhoto: "DELETE PHOTO", bringBack: "COPY BACK FROM CARD",
                moveTitle: "MOVE {n} TO", copyTitle: "COPY {n} TO", album: "album name", go: "OK", back: "CANCEL", play: "PLAY", close: "BACK",
                favOn: "★ FAVOURITE", favOff: "☆ FAVOURITE",
                moved: "{n} moved to {to}", copied: "{n} copied to {to}", turned: "{n} turned", undone: "{n} put back", lost: "{n} couldn't be put back", working: "Working…",
                delTitle: "DELETE {n} PHOTOS?", delHint: "They go to the Trash on this computer. The card isn't touched, and UNDO brings them back.",
                deleted: "{n} moved to the Trash", broughtBack: "{n} copied back", wasDeleted: "DELETED HERE", cardKeeps: "Only on the card: nothing is ever deleted there",
                waitSend: "Wait until the send is done", waitBackup: "Wait until the backup is done",
                onlyCard: "{n} not on the computer yet", cannot: "{n} left as they were",
                video: "VIDEO", wasSent: "SENT", cardOnly: "CARD ONLY",
                backupStart: "Checking what's new on the card…", backingUp: "Backing up {done} / {n} · {gb} of {of} GB", backupPaused: "Backup waits: battery below 20 %",
                backupFailed: "BACKUP STOPPED", backupMissed: "{n} not backed up", safe: "All {n} backed up · safe to eject", notBackedUp: "{n} on the card aren't on the computer yet",
                looking: "Looking for {phone}…", waiting: "Accept on {phone}…", sending: "Sending {done} / {n} · {mb} of {of} MB",
                sent: "{n} sent to {phone}", missed: "{n} not taken", failed: "NOT SENT", stopped: "stopped", allSent: "every favourite was sent already · select them to send again",
                noPhone: "no phone saved: open LocalSend on it, then alchemos-sd target set NAME",
                paused: "Battery below 20 %: thumbnails wait",
                none: "NO PHOTOS YET", noneHint: "Put the camera's SD card in the laptop's slot or the dock's reader",
                noFav: "NO FAVOURITES YET", noFavHint: "F or the star on a photo adds it, here and in Pictures/Camera/Favorites",
                reading: "READING PHOTOS…", unreadable: "CAN'T READ THE PHOTOS",
                ejected: "SAFE TO TAKE OUT", ejectedHint: "the card isn't in use any more", again: "READ THE CARD AGAIN",
                toast: "PHOTOS"
            },
            // the Downloads sorter (Sort.qml, alchemos-sort): its toast, the control center tile; {n} {dest}
            sort: {
                toast: "SORTED · {n}", into: "INTO {dest}", intoMany: "{n} INTO {dest} · +{more}", trashed: "{n} TO THE TRASH", trashedTitle: "CLEARED · {n}",
                tile: "DOWNLOADS", tileOn: "sorting", tilePaused: "paused", today: "{n} today"
            }
        },
        style: {},
        // the theme editor's wording (ThemeEditor.qml, ThemeConfirm.qml); labels: tokens, targets, their fields
        editor: {
            title: "THEME EDITOR", hint: "Edit a theme colour by colour. PREVIEW shows it everywhere for 15 s; KEEP or it reverts.",
            editing: "EDITING {name}", duplicate: "COPY OF {name}", newFrom: "NEW FROM {name}",
            tokens: "TOKENS", derived: "DERIVED", reset: "RESET", glow: "GLOW",
            generator: "FROM BASE COLOUR", apply: "APPLY", complementary: "COMPLEMENTARY", triad: "TRIAD", analogous: "ANALOGOUS",
            contrast: "CONTRAST", contrastLow: "LOW CONTRAST", contrastOk: "READABLE",
            targets: "TARGETS", targetsHint: "Overrides per target; empty = derived from the theme",
            name: "NAME", glyph: "SIGN", preview: "PREVIEW", keep: "KEEP", revert: "REVERT", save: "SAVE",
            exportTheme: "EXPORT", importTheme: "IMPORT", undo: "UNDO", redo: "REDO", back: "BACK",
            confirm: "KEEP THIS THEME?", revertIn: "Reverting in {s} s  ·  Enter = keep, Esc = revert",
            noFiles: "No .theme.json files in ~/.config/alchemos/themes yet",
            importFailed: "THEME IMPORT FAILED",
            labels: {
                primary: "MAIN", secondary: "ACCENT", background: "BACKGROUND", text: "TEXT", textSoft: "BODY TEXT",
                dim: "LABELS", faint: "HINTS", deep: "PANEL FILL",
                govee: "AMBIENT LIGHTS", kitty: "TERMINAL", cursor: "CURSOR", hyprlock: "LOCK SCREEN", vscode: "VS CODE",
                accent: "ACCENT", foreground: "FOREGROUND", color: "COLOUR", muted: "MUTED", palette: "ANSI PALETTE",
                keywords: "KEYWORDS", strings: "STRINGS", functions: "FUNCTIONS", numbers: "NUMBERS", types: "TYPES", comments: "COMMENTS"
            }
        },
        // the skin editor's wording (SkinEditor.qml); labels: one per field path (SkinLogic.js FIELDS)
        skinEditor: {
            title: "SKIN EDITOR", hint: "Edit the skin in use. LIVE shows every change across the HUD at once; SAVE writes it, BACK without saving puts it back.",
            editing: "EDITING {name}", copyOf: "NEW SKIN FROM {name}", copyNote: "{name} wasn't made in this editor, so it opens as a copy in skins/{id}/",
            id: "FOLDER", save: "SAVE", saveNew: "SAVE AS NEW SKIN", revert: "REVERT", live: "LIVE", undo: "UNDO", redo: "REDO", back: "BACK",
            discard: "DISCARD CHANGES", reset: "RESET", inherited: "FROM THE BASE", unsaved: "unsaved",
            sections: { identity: "NAME", wording: "WORDING", personas: "PERSONAS", signs: "SIGNS", look: "SURFACES", fonts: "FONTS" },
            labels: {
                label: "SKIN NAME", osName: "SPOKEN NAME", "text.os": "BAR NAME", "text.control": "CONTROL TITLE", "text.settings": "SETTINGS TITLE",
                "text.lockTitle": "LOCK TITLE", "text.lockMessage": "LOCKING", "text.lockSub": "LOCKING, SMALL", "text.unlockMessage": "UNLOCKED",
                "text.unlockSub": "WELCOME", "text.lockPrompt": "PASSWORD HINT", "text.denied": "WRONG PASSWORD", "text.powerTitle": "POWER MENU",
                "text.transitionTitle": "SWITCH TITLE", "text.transitionSub": "SWITCH, SMALL",
                "personas.orrin.name": "ORRIN · NAME", "personas.orrin.call": "ORRIN · SPOKEN", "personas.orrin.glyph": "ORRIN · SIGN", "personas.orrin.accent": "ORRIN · COLOUR",
                "personas.selene.name": "SELENE · NAME", "personas.selene.call": "SELENE · SPOKEN", "personas.selene.glyph": "SELENE · SIGN", "personas.selene.accent": "SELENE · COLOUR",
                "glyphs.ring": "RING SIGNS", "glyphs.sun": "SEAL CENTRE", "text.mark": "BAR MARK", "text.lockGlyph": "LOCK SIGN",
                "style.corners": "CORNER SIGNS", "style.divider": "DIVIDER SIGN",
                "style.frame": "FRAME", "style.texture": "TEXTURE", "style.gauge": "GAUGES", "style.numerals": "NUMERALS",
                "style.metalRule": "METAL RULE", "style.displayCaps": "SMALL CAPS", "style.glow": "GLOW", "style.surface": "SURFACE",
                "style.grain": "GRAIN", "style.grainDark": "GRAIN, DARK", "style.displayScale": "HEADING SIZE",
                "style.display": "HEADINGS", "style.fonts.label": "LABELS", "style.fonts.numeric": "NUMBERS", "style.fonts.body": "BODY"
            }
        },
        namer: null,
        voices: null,
        // AUTO's effect per output (core/effects.py BASE_ROUTING; skin.json voiceRouting per persona)
        voiceRouting: { orrin: { headphones: "SUIT", speaker: "HOLOGRAM", btSpeaker: "HOLOGRAM" },
                        selene: { headphones: "SUIT", speaker: "HOLOGRAM", btSpeaker: "HOLOGRAM" } },
        hidden: false
    })
    // Default implementations, used when a skin doesn't override them
    readonly property var defaults: ({ clock: "AlchemCircle.qml", scene: "VaultScene.qml", transition: "TransmuteTransition.qml",
                                      backdrop: "HoloBackdrop.qml", launcherLook: "HoloLauncherLook.qml",
                                      carouselStage: "HoloCarouselStage.qml", carouselPanel: "HoloCarouselPanel.qml",
                                      notifCard: "HoloNotifCard.qml", shotEffect: "HoloShotEffect.qml" })

    // ── The skin in use (read synchronously) ────
    function parse(text) {
        if (!text) return null;
        try { const d = JSON.parse(text); return d && typeof d === "object" ? normPersonas(d) : null; } catch (e) { return null; }
    }
    // A skin keyed by the pre-AlchemOS persona ids (jarvis / friday: the legacy skin, never edited) reads
    // as orrin / selene. Same rule as ~/.config/orrin/core/persona.py norm_skin().
    readonly property var personaAliases: ({ jarvis: "orrin", friday: "selene" })
    function normPersonas(d) {
        for (const k of ["personas", "voiceRouting", "voices"]) {
            const v = d[k];
            if (!v || typeof v !== "object" || Array.isArray(v)) continue;
            const out = {};
            for (const p of Object.keys(v)) out[root.personaAliases[p] || p] = v[p];
            d[k] = out;
        }
        return d;
    }
    readonly property string asked: String(Theme.cfg.skin || defaultSkin)
    // Each FileView remembers which file its last load came from: right after the path changes, text()
    // can still be the previous file's, and the new id must never be paired with the old skin's data.
    FileView {
        id: askedFile
        property string loadedPath: ""
        property var loadedData: null
        path: Quickshell.shellPath("skins/" + root.asked + "/skin.json")
        watchChanges: true; printErrors: false; blockLoading: true
        onFileChanged: reload()
        onLoaded: { loadedData = root.parse(text()); loadedPath = path; root.resolve(); }
        onLoadFailed: { loadedData = null; loadedPath = path; root.resolve(); }
    }
    FileView {
        id: defaultFile
        property string loadedPath: ""
        property var loadedData: null
        path: Quickshell.shellPath("skins/" + root.defaultSkin + "/skin.json")
        watchChanges: true; printErrors: false; blockLoading: true
        onFileChanged: reload()
        onLoaded: { loadedData = root.parse(text()); loadedPath = path; root.resolve(); }
        onLoadFailed: { loadedData = null; loadedPath = path; root.resolve(); }
    }
    onAskedChanged: resolve()
    Component.onCompleted: resolve()
    // The skin in use: { id, own (its skin.json) }, updated only once the asked skin's own file has been read
    property var resolved: ({ id: "base", own: {} })
    function resolve() {
        // compare with the path the asked id means now (the FileView's own path binding may not have
        // caught up yet when `asked` changes)
        const want = id => Quickshell.shellPath("skins/" + id + "/skin.json");
        const ownOf = (f, id) => f.loadedPath === want(id) ? f.loadedData : undefined;   // undefined: not read yet
        const hidden = root.asked.charAt(0) === "_" && root.asked !== Quickshell.env("SKINCHECK_SKIN");
        const a = hidden ? null : ownOf(askedFile, root.asked);
        const d = ownOf(defaultFile, root.defaultSkin);
        if (a === undefined) {
            Qt.callLater(() => { if (askedFile.loadedPath !== want(root.asked)) askedFile.reload(); else root.resolve(); });
            return;                                  // keep the skin as it is until the asked one is read
        }
        const next = a ? { id: root.asked, own: a } : d ? { id: root.defaultSkin, own: d } : { id: "base", own: {} };
        if (next.id !== root.resolved.id || JSON.stringify(next.own) !== JSON.stringify(root.resolved.own)) root.resolved = next;
    }
    readonly property string current: resolved.id
    // the skin editor's draft while its page is open with LIVE on (SkinEdit.sync): shown everywhere in place
    // of the skin's own file, which stays as it is. Components, icons and the cursor still come from the
    // skin in use's folder (resolved.id); nothing is written until SAVE.
    property var preview: null
    readonly property var own: preview !== null && typeof preview === "object" ? preview : resolved.own
    readonly property var data: merged(base, own)
    readonly property bool isLegacy: current === hiddenSkin

    // a skin's skin.json over BASE: objects merge a level deep, lists and values replace
    function merged(a, b) {
        const out = Object.assign({}, a, b);
        for (const k of ["text", "glyphs", "style", "components"]) out[k] = Object.assign({}, a[k], b[k] || {});
        out.personas = {
            orrin: Object.assign({}, a.personas.orrin, (b.personas || {}).orrin || {}),
            selene: Object.assign({}, a.personas.selene, (b.personas || {}).selene || {})
        };
        if (!Array.isArray(out.presets) || out.presets.length === 0) out.presets = a.presets;
        out.editor = Object.assign({}, a.editor, b.editor || {});
        out.editor.labels = Object.assign({}, a.editor.labels, (b.editor || {}).labels || {});
        out.skinEditor = Object.assign({}, a.skinEditor, b.skinEditor || {});
        out.skinEditor.sections = Object.assign({}, a.skinEditor.sections, (b.skinEditor || {}).sections || {});
        out.skinEditor.labels = Object.assign({}, a.skinEditor.labels, (b.skinEditor || {}).labels || {});
        out.text.combat = Object.assign({}, a.text.combat, (b.text || {}).combat || {});      // merged key by key, like editor
        out.text.sort = Object.assign({}, a.text.sort, (b.text || {}).sort || {});
        out.text.sd = Object.assign({}, a.text.sd, (b.text || {}).sd || {});
        return out;
    }

    readonly property var presets: data.presets
    readonly property var text: data.text
    readonly property var aliases: data.aliases || {}
    readonly property var glyphs: data.glyphs
    readonly property var style: data.style
    readonly property var editor: data.editor
    readonly property var skinEditor: data.skinEditor
    readonly property var combat: data.text.combat
    // a sorter line (text.sort) with its {fields} filled in
    function sortText(key, fields) {
        let t = String(data.text.sort[key] !== undefined ? data.text.sort[key] : base.text.sort[key] || "");
        for (const k in fields || {}) t = t.split("{" + k + "}").join(String(fields[k]));
        return t;
    }
    // an SD card line (text.sd) with its {fields} filled in
    function sdText(key, fields) {
        let t = String(data.text.sd[key] !== undefined ? data.text.sd[key] : base.text.sd[key] || "");
        for (const k in fields || {}) t = t.split("{" + k + "}").join(String(fields[k]));
        return t;
    }
    // a combat line with its {fields} filled in
    function combatText(key, fields) {
        let t = String(combat[key] !== undefined ? combat[key] : base.text.combat[key] || "");
        for (const k in fields || {}) t = t.split("{" + k + "}").join(String(fields[k]));
        return t;
    }
    readonly property string label: data.label
    readonly property string osName: data.osName

    // Components resolve inside the shell (qs:@/qs/…, like widgets/): a file:// URL would load a second
    // copy of every singleton the component imports. A skin's own file, else the default.
    function component(name) {
        const r = root.resolved;
        const file = (r.own.components || {})[name];
        if (file && r.id !== "base") return Qt.resolvedUrl("skins/" + r.id + "/" + file);
        return root.defaults[name] ? Qt.resolvedUrl(root.defaults[name]) : "";
    }
    readonly property url clockUrl: component("clock")
    readonly property url sceneUrl: component("scene")
    readonly property url transitionUrl: component("transition")
    // alchemos-cursor/build.sh: the skin's busy-cursor template folder ("" = the default art)
    readonly property string cursorDir: resolved.own.cursor && resolved.id !== "base" ? Quickshell.shellPath("skins/" + resolved.id + "/" + resolved.own.cursor) : ""

    // AUTO's effect per output for who: the skin's voiceRouting over the base's
    function voiceRouting(who) {
        const w = who === "selene" ? "selene" : "orrin";
        return Object.assign({}, base.voiceRouting[w], ((resolved.own.voiceRouting || {})[w]) || {});
    }
    // A skin's wording (its skin.json text over BASE) by id, whether or not it is the one in use yet
    function textOf(id) {
        const d = id === root.current ? root.own : (installed[id] || {});
        const t = Object.assign({}, base.text, d.text || {});
        t.combat = Object.assign({}, base.text.combat, (d.text || {}).combat || {});
        t.sort = Object.assign({}, base.text.sort, (d.text || {}).sort || {});
        t.sd = Object.assign({}, base.text.sd, (d.text || {}).sd || {});
        return t;
    }
    function persona(who) { return data.personas[who === "selene" ? "selene" : "orrin"]; }
    function glyphFor(presetName) {
        const p = presets.find(x => x.name === presetName);
        return p ? (p.glyph || "") : "";
    }

    // ── Installed skins (scanned in the background) ──
    FolderListModel {
        id: folders
        folder: "file://" + Quickshell.shellPath("skins")
        showDirs: true; showFiles: false; showDotAndDotDot: false
    }
    property var installed: ({})                         // id → skin.json data
    Instantiator {
        model: folders
        delegate: FileView {
            required property string fileName
            path: Quickshell.shellPath("skins/" + fileName + "/skin.json")
            watchChanges: true; printErrors: false
            onFileChanged: reload()
            onLoaded: root.note(fileName, root.parse(text()))
            onLoadFailed: root.note(fileName, null)
        }
    }
    function note(id, d) {
        const m = Object.assign({}, root.installed);
        if (d && id.charAt(0) !== "_") m[id] = d; else delete m[id];
        root.installed = m;
    }
    function has(id) { return !!root.installed[id] || id === root.current; }
    // what Settings lists: every skin, hidden ones once unlocked
    readonly property var listed: Object.keys(installed).filter(id => !installed[id].hidden || Theme.cfg.skinUnlocked)
        .sort((a, b) => (a === root.defaultSkin ? -1 : b === root.defaultSkin ? 1 : a.localeCompare(b)))
    // a second skin is on offer (the hidden one only after its first unlock): the same rule as Settings'
    // SKIN row. The control center's SKIN tile, the power menu's SWITCH SKIN and Super+Shift+K follow it.
    readonly property bool switchable: listed.length > 1
    // the skin a toggle goes to
    readonly property string other: isLegacy || !legacyAvailable ? defaultSkin : hiddenSkin
    function labelOf(id) { return (installed[id] && installed[id].label) || id.toUpperCase(); }
    // compatibility with the two-skin API
    readonly property bool legacyAvailable: !!installed[hiddenSkin] || current === hiddenSkin
    readonly property var legacyData: installed[hiddenSkin] || null
    // Every built-in name of every installed skin (custom presets can't take one)
    readonly property var reservedNames: {
        let names = presets.map(p => p.name).concat(Object.keys(aliases));
        for (const id in installed) {
            const d = installed[id];
            names = names.concat((d.presets || []).map(p => p.name)).concat(Object.keys(d.aliases || {}));
        }
        return names;
    }
    function presetsOf(id) {
        const d = id === root.current ? root.own : installed[id];
        return d && Array.isArray(d.presets) && d.presets.length ? d.presets : base.presets;
    }

    // ── Switching ───────────────────────────────
    signal switched(string to)          // Ignite.qml plays the new skin's transition

    // → "" on success, else why not
    function set(name, unlock) {
        const n = String(name || "").trim().toLowerCase();
        if (n.charAt(0) === "_" || !installed[n] && n !== current)
            return "skin " + n + " not installed (" + Object.keys(installed).join(" | ") + ")";
        if (unlock && !Theme.cfg.skinUnlocked) Theme.cfg.skinUnlocked = true;
        if (n === current) return "";
        Theme.switchSkin(current, n);
        root.switched(n);
        return "";
    }
    // the hidden skin and back (the app search's word, `skin toggle`, "switch skins")
    function toggle(unlock) { return set(isLegacy || !legacyAvailable ? defaultSkin : hiddenSkin, unlock); }

    // The app search's hidden word (Qt.md5 of it; the word itself isn't kept anywhere)
    readonly property string secretHash: "c08b2c550f28b9569e2bf83ffb37e2d1"
    function isSecret(q) { return q.length >= 8 && Qt.md5(q.trim().toLowerCase()) === secretHash; }

    IpcHandler {
        target: "skin"
        function get(): string { return root.current }
        function list(): string {
            return JSON.stringify({ current: root.current, asked: Theme.cfg.skin, available: Object.keys(root.installed).sort(),
                                    listed: root.listed });
        }
        // the reply names the skin switched to (the switch itself lands once that skin's file is read)
        function set(name: string): string {
            const why = root.set(name, true);
            return why || "skin " + root.asked;
        }
        function toggle(): string {
            const why = root.toggle(true);
            return why || "skin " + root.asked;
        }
        // Super+Shift+K: toggle, but only once there is a choice (never unlocks the hidden skin)
        function swap(): string {
            if (!root.switchable) return "no other skin yet";
            const why = root.toggle(false);
            return why || "skin " + root.asked;
        }
    }
}
