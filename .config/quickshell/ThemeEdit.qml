pragma Singleton
// The theme editor's state (the page is ThemeEditor.qml in Settings → APPEARANCE; its name is the skin's
// editor.title: CRUCIBLE in ALCHEMOS, FABRICATOR in LEGACY, THEME EDITOR in the base).
//
// The draft is a preset entry, the same shape customPresets keeps (Theme.qml "Theme schema"):
//   { name, glyph, primary, secondary, background, tokens?, glow?, targets? }
// Edits change only the draft (and the editor's own preview card) until PREVIEW: that applies it everywhere
// (one ignite, one Govee wipe, one cursor build) and starts a 15 s KEEP / REVERT countdown, the same as a
// display change; no answer = REVERT. While the countdown runs, edits stream out live (Theme.live: ≤10 Hz to
// kitty / Hyprland / VS Code, the strip once a drag settles, the cursor at KEEP / SAVE) and restart it.
// SAVE stores the draft as a custom preset and applies it. A built-in opens as a copy under a new name.
// The look from before a preview is kept in settings.json (themePreview) until KEEP / REVERT, so a HUD that
// dies mid-preview puts it back at start-up.
//
// Files: ~/.config/alchemos/themes/<name>.theme.json (Theme.themeFile / entryOfFile validate the format).
//   qs ipc call theme edit <name|"">  · theme editor  · theme exportTheme <name>  · theme importTheme <file>
// (`export` / `import` are JavaScript keywords, so the IPC names can't be those words.)
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool active: false            // the editor page is showing
    property var draft: ({ name: "", glyph: "", primary: "#ffc04a", secondary: "#ff8f3a", background: "#0b0803" })   // open() fills it
    property string source: ""             // the custom preset being edited ("" = a new one)
    property string origin: ""             // what the draft started from (the page's subtitle)
    property bool duplicate: false         // opened from a built-in: saves as a new preset
    property string message: ""            // the last action's result, shown on the page
    readonly property var derived: Theme.derivedOf(draft)
    readonly property string themesDir: Quickshell.env("HOME") + "/.config/alchemos/themes"
    readonly property int confirmSeconds: 15

    // ── Open / close ────────────────────────────
    // name: a preset (built-in, custom, another skin's alias), "" or "current" = the look in use. → result line
    function open(name) {
        const n = String(name || "").trim();
        let p = null;
        if (n !== "" && n.toLowerCase() !== "current") {
            p = Theme.findPreset(n);
            if (!p) return "no preset " + n;
        } else {
            p = Theme.allPresets.find(x => x.name === Theme.cfg.preset) || null;
        }
        const e = p ? JSON.parse(JSON.stringify(p)) : Theme.lookRecord();
        delete e.custom;
        const mine = !!p && !!p.custom && !p.repainted;      // repainted: this skin's version of a dark one, so a copy
        delete e.repainted; delete e.label;
        root.duplicate = !!p && !mine;
        root.source = mine ? p.name : "";
        root.origin = p ? (p.label || p.name) : (Theme.cfg.preset || "CUSTOM");
        if (!mine) {                 // a built-in or a hand-mixed look: a new name from the skin's namer
            const s = Namer.suggest(e.primary, e.secondary, Theme.takenNames());
            e.name = s.length ? s[0].name : "";
            e.glyph = s.length ? s[0].glyph : (e.glyph || "");
        }
        e.name = e.name || "";
        e.glyph = e.glyph || "";
        root.draft = e;
        root.undoStack = []; root.redoStack = []; root.lastKey = "";
        root.message = "";
        root.active = true;
        Quickshell.execDetached(["mkdir", "-p", root.themesDir]);
        LauncherState.openSettings("APPEARANCE");
        return "editing " + (root.source || ("new theme from " + root.origin));
    }
    function close() { root.active = false; }     // a preview still waiting for KEEP keeps its countdown (ThemeConfirm)

    // ── Reading the draft ───────────────────────
    // path: "primary", "glyph", "glow", "tokens.dim", "targets.kitty.cursor", "targets.kitty.palette.3"
    function get(obj, path) {
        let o = obj;
        for (const k of String(path).split(".")) { if (o === null || o === undefined) return undefined; o = o[k]; }
        return o;
    }
    function value(path) { return get(root.draft, path); }
    // what a colour path shows: the draft's own value, else the derived one (tokens / targets)
    function effective(path) {
        const v = value(path);
        if (Theme.isHex(v)) return v;
        const d = get(root.derived, path.replace(/^targets\./, ""));
        return Theme.isHex(d) ? d : "#000000";
    }
    function isSet(path) { return Theme.isHex(value(path)); }

    // ── Editing, undo / redo ────────────────────
    property var undoStack: []
    property var redoStack: []
    property string lastKey: ""
    property real lastAt: 0
    readonly property bool canUndo: undoStack.length > 0
    readonly property bool canRedo: redoStack.length > 0
    // one undo step per gesture: changes to the same field within 0.8 s (a drag, typing) merge
    function record(key) {
        const now = Date.now();
        if (key !== "" && key === root.lastKey && now - root.lastAt < 800) { root.lastAt = now; return; }
        root.undoStack = root.undoStack.concat([JSON.stringify(root.draft)]).slice(-100);
        root.redoStack = [];
        root.lastKey = key; root.lastAt = now;
    }
    function put(e, path, v) {
        const ks = String(path).split(".");
        let o = e;
        for (let i = 0; i < ks.length - 1; i++) {
            const k = ks[i];
            if (o[k] === undefined || o[k] === null || typeof o[k] !== "object") o[k] = /^\d+$/.test(ks[i + 1]) ? [] : {};
            o = o[k];
        }
        const last = ks[ks.length - 1];
        if (v === undefined || v === "") {
            if (Array.isArray(o)) o[Number(last)] = ""; else delete o[last];
        } else o[last] = v;
    }
    // set many paths at once (one undo step): { path: value } (undefined / "" = back to derived)
    function setMany(changes, key) {
        root.record(key === undefined ? "" : key);
        const e = JSON.parse(JSON.stringify(root.draft));
        for (const p in changes) put(e, p, changes[p]);
        const clean = Object.assign({ name: e.name || "", glyph: e.glyph || "", primary: e.primary, secondary: e.secondary,
                                      background: e.background }, Theme.extrasOf(e));
        root.draft = clean;
        root.message = "";
        if (root.pending) root.applyLive();
    }
    function set(path, v, key) { const c = {}; c[path] = v; setMany(c, key === undefined ? path : key); }
    function reset(path) { set(path, undefined, ""); }
    function undo() {
        if (!canUndo) return;
        root.redoStack = root.redoStack.concat([JSON.stringify(root.draft)]);
        root.draft = JSON.parse(root.undoStack[root.undoStack.length - 1]);
        root.undoStack = root.undoStack.slice(0, -1);
        root.lastKey = "";
        if (root.pending) root.applyLive();
    }
    function redo() {
        if (!canRedo) return;
        root.undoStack = root.undoStack.concat([JSON.stringify(root.draft)]);
        root.draft = JSON.parse(root.redoStack[root.redoStack.length - 1]);
        root.redoStack = root.redoStack.slice(0, -1);
        root.lastKey = "";
        if (root.pending) root.applyLive();
    }
    function suggestions() { return Namer.suggest(root.draft.primary, root.draft.secondary, Theme.takenNames()); }

    // ── From one base colour ────────────────────
    // [{ id, colors: { primary, secondary, background, dim? } }]: the base as the primary, its partner hues as
    // the accent (and, for three-colour schemes, the labels), a near-black of the base hue as the background
    function hx(c) { return "#" + Theme.hex(c); }
    function schemes(base) {
        const c = Qt.darker(base, 1.0);
        const h = Math.max(0, c.hslHue), s = Math.max(0, c.hslSaturation);
        const l = Math.max(0.5, Math.min(0.72, c.hslLightness));
        const at = (dh, ds, dl) => hx(Qt.hsla(((h + dh / 360) % 1 + 1) % 1, Math.min(1, s * ds), dl, 1));
        const back = at(0, 0.6, 0.035);
        const prim = hx(Qt.hsla(h, s, l, 1));
        return [
            { id: "complementary", colors: { primary: prim, secondary: at(180, 1, Math.min(0.7, l + 0.04)), background: back } },
            { id: "triad", colors: { primary: prim, secondary: at(120, 1, l), background: back, "tokens.dim": at(240, 0.45, 0.68) } },
            { id: "analogous", colors: { primary: prim, secondary: at(32, 1, Math.min(0.72, l + 0.05)), background: back, "tokens.dim": at(-32, 0.45, 0.68) } }
        ];
    }
    function applyScheme(sc) {
        const ch = Object.assign({}, sc.colors);
        if (ch["tokens.dim"] === undefined) ch["tokens.dim"] = undefined;      // a two-colour scheme: labels derived again
        setMany(ch, "");
    }

    // ── Contrast (WCAG ratio; warns under 4.5, never blocks) ──
    readonly property real contrastNeed: 4.5
    readonly property var contrastRows: {
        const bgc = Qt.darker(root.draft.background, 1.0), deep = Qt.darker(root.effective("tokens.deep"), 1.0);
        return [["text", "background", root.effective("tokens.text"), bgc], ["textSoft", "background", root.effective("tokens.textSoft"), bgc],
                ["dim", "background", root.effective("tokens.dim"), bgc], ["text", "deep", root.effective("tokens.text"), deep]]
            .map(r => ({ fg: r[0], on: r[1], ratio: Theme.contrast(Qt.darker(r[2], 1.0), r[3]) }));
    }
    readonly property bool lowContrast: contrastRows.some(r => r.ratio < contrastNeed)

    // ── Preview: apply everywhere, KEEP / REVERT in 15 s ──
    property bool pending: false
    property int countdown: 0
    // the draft as the look in use: named CUSTOM until it's saved, so a preset's tile never claims colours it doesn't have
    function asLook() { return Object.assign({}, root.draft, { name: "CUSTOM" }); }
    function preview() {
        if (!root.pending) {
            Theme.cfg.themePreview = Theme.lookRecord();
            root.pending = true;
        }
        Theme.releaseCursor();                 // this apply builds the cursor once…
        Theme.applyPreset(asLook(), true);     // …and ignites, and wipes the strip, once
        Theme.live = true;
        Theme.holdCursor = true;               // …later edits wait for KEEP / SAVE
        root.countdown = root.confirmSeconds;
        tick.restart();
        root.message = "";
    }
    function applyLive() {
        const e = asLook();
        Theme.cfg.primary = e.primary; Theme.cfg.secondary = e.secondary; Theme.cfg.background = e.background;
        Theme.cfg.preset = "CUSTOM";
        const ex = Theme.extrasOf(e);
        if (JSON.stringify(Theme.cfg.themeExtras || {}) !== JSON.stringify(ex)) Theme.cfg.themeExtras = ex;
        root.countdown = root.confirmSeconds;
        tick.restart();
    }
    function finish() {
        tick.stop();
        root.pending = false;
        root.countdown = 0;
        Theme.live = false;
        Theme.cfg.themePreview = null;
    }
    function keep() {
        if (!root.pending) return;
        finish();
        Theme.releaseCursor();
        root.message = "✓ kept";
    }
    function revert() {
        if (!root.pending) return;
        const r = Theme.cfg.themePreview;
        finish();
        Theme.releaseCursor();
        Theme.restoreLook(r);                  // no ignite: the look from before comes straight back
        root.message = "↶ reverted to " + (r && r.name ? r.name : "the previous look");
    }
    Timer {
        id: tick
        interval: 1000; repeat: true
        onTriggered: { root.countdown--; if (root.countdown <= 0) root.revert(); }
    }

    // ── Save ────────────────────────────────────
    // a new preset (or the custom one being edited, under its own name); applied right away. "" or the reason
    function save() {
        const e = JSON.parse(JSON.stringify(root.draft));
        e.name = Theme.presetName(e.name);
        const why = Theme.saveEntry(e);
        if (why !== "") { root.message = "✕ " + why; return why; }
        const saved = Theme.allPresets.find(x => x.custom && x.name === e.name);
        if (root.pending) {                    // already showing: just take the name, no second ignite
            finish();
            Theme.restoreLook(saved);
        } else Theme.applyPreset(saved);
        Theme.releaseCursor();
        root.source = e.name; root.duplicate = false; root.origin = e.name;
        root.draft = Object.assign({}, root.draft, { name: e.name });
        root.message = "✓ saved " + e.name;
        return "";
    }
    readonly property string saveNote: {
        const n = Theme.presetName(root.draft.name);
        if (n === "") return "";
        if (Theme.isBuiltin(n) || n === "CUSTOM") return "built-in name";
        if (root.source !== "" && n !== root.source) return "new preset · " + root.source + " stays";
        return (Theme.cfg.customPresets || []).some(c => c.name === n) ? "overwrites " + n : "";
    }

    // ── Export / import ─────────────────────────
    function fileName(name) {
        const base = String(name).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");
        return (base || "theme") + ".theme.json";
    }
    function writeFile(entry) {
        const path = root.themesDir + "/" + fileName(entry.name);
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && printf '%s\\n' \"$2\" > \"$3.tmp\" && mv \"$3.tmp\" \"$3\"",
                                 "sh", root.themesDir, JSON.stringify(Theme.themeFile(entry), null, 2), path]);
        return path;
    }
    // a preset by name ("" = the look in use) → its file; the path, or why not
    function exportPreset(name) {
        const n = String(name || "").trim();
        const p = n === "" || n.toLowerCase() === "current" ? Theme.lookRecord() : Theme.findPreset(n);
        if (!p) return "no preset " + n;
        if (Theme.presetName(p.name) === "" || p.name === "CUSTOM") return "save the look as a preset first (or give it a name in the editor)";
        return "exported " + writeFile(p);
    }
    function exportDraft() {
        const n = Theme.presetName(root.draft.name);
        if (n === "") { root.message = "✕ give it a name first"; return; }
        root.message = "✓ exported " + writeFile(Object.assign({}, root.draft, { name: n })).replace(Quickshell.env("HOME"), "~");
    }
    // file: a name in the themes folder (with or without .theme.json) or a path inside it
    function resolveFile(file) {
        let f = String(file || "").trim();
        if (f === "") return "";
        if (f.startsWith("~/")) f = Quickshell.env("HOME") + f.slice(1);
        if (f.indexOf("/") < 0) f = root.themesDir + "/" + f;
        if (!/\.theme\.json$/.test(f)) f += ".theme.json";
        if (!f.startsWith(root.themesDir + "/") || f.slice(root.themesDir.length + 1).indexOf("/") >= 0) return "";
        return f;
    }
    Component { id: reader; FileView { blockLoading: true; printErrors: false } }
    // → { entry, error }; never throws
    function readFile(file) {
        const path = resolveFile(file);
        if (path === "") return { entry: null, error: "only .theme.json files in ~/.config/alchemos/themes" };
        const f = reader.createObject(root, { path: path });
        const text = f.text(), ok = f.loaded;
        f.destroy();
        if (!ok) return { entry: null, error: "can't read " + path.split("/").pop() };
        if (text.length > 262144) return { entry: null, error: "file too large" };
        let d = null;
        try { d = JSON.parse(text); } catch (e) { return { entry: null, error: "not valid JSON" }; }
        return Theme.entryOfFile(d);
    }
    // a name no preset has yet: the file's own, else with a numeral (AURUM → AURUM II)
    function freeName(name) {
        const taken = Theme.takenNames();
        const n = Theme.presetName(name);
        if (taken.indexOf(n) < 0) return n;
        for (const r of ["II", "III", "IV", "V", "VI", "VII", "VIII", "IX"]) {
            const c = (n.slice(0, 14 - r.length - 1).trim() + " " + r);
            if (taken.indexOf(c) < 0) return c;
        }
        return "";
    }
    function toast(title, body) { Quickshell.execDetached(["notify-send", "-a", Skin.editor.title, title, body]); }
    // IPC: validate and save as a custom preset (renamed when the name is taken). → result line
    function importAndSave(file) {
        const r = readFile(file);
        if (r.error !== "") { toast(Skin.editor.importFailed, String(file) + ": " + r.error); return "rejected: " + r.error; }
        const e = r.entry;
        const from = e.name;
        e.name = freeName(e.name);
        if (e.name === "") { toast(Skin.editor.importFailed, from + ": every name taken"); return "rejected: every name taken"; }
        const why = Theme.saveEntry(e);
        if (why !== "") { toast(Skin.editor.importFailed, why); return "rejected: " + why; }
        return "imported " + e.name + (e.name !== from ? " (" + from + " was taken)" : "");
    }
    // the page: load a file into the editor as a new, unsaved draft
    function importToDraft(file) {
        const r = readFile(file);
        if (r.error !== "") { toast(Skin.editor.importFailed, String(file) + ": " + r.error); root.message = "✕ " + r.error; return; }
        root.record("");
        const e = r.entry;
        const from = e.name;
        e.name = freeName(e.name) || e.name;
        root.draft = Object.assign({ glyph: "" }, e);
        root.source = ""; root.duplicate = false; root.origin = from;
        root.message = "✓ loaded " + String(file).split("/").pop();
        if (root.pending) root.applyLive();
    }
    FolderListModel {
        id: files
        folder: "file://" + root.themesDir
        nameFilters: ["*.theme.json"]
        showDirs: false
        sortField: FolderListModel.Name
    }
    readonly property var themeFiles: {
        const out = [];
        for (let i = 0; i < files.count; i++) out.push(files.get(i, "fileName"));
        return out;
    }
}
