pragma Singleton
// The skin editor's state (the page is SkinEditor.qml in Settings → APPEARANCE; its name is the skin's
// skinEditor.title: FORGE in ALCHEMOS, SKIN EDITOR in the base). Rules: SkinLogic.js.
//
// It edits the skin in use. A skin the editor made itself ("user": true in its skin.json) is edited in
// place; any other (alchemos, the private legacy one, the base) opens as a copy under a new id, so the
// repo's own skin files never change. The draft is the whole skin.json: fields the page doesn't show
// (presets, components, icons, text.combat …) are kept as they are.
//
// LIVE (on at first) shows the draft across the whole HUD while the page is open (Skin.preview), with no
// file written; BACK without SAVE puts the saved skin back. SAVE writes skins/<id>/skin.json (a copy first
// gets the origin's folder: component QML, icons, cursor; never its .git or baseline/) and, for a new
// skin, switches to it with the current colours and voices kept. hyprlock's words follow on the next
// lock-screen push (SAVE asks for one).
//   qs ipc call skinedit open · close · save · status   (the handler is in shell.qml)
import QtQuick
import Quickshell
import Quickshell.Io
import "SkinLogic.js" as SL

Singleton {
    id: root

    property bool active: false            // the editor page is showing
    property var draft: ({})               // the skin.json being edited
    property var saved: ({})               // the draft as it was opened or last saved (REVERT, unsaved)
    property bool isNew: false             // a copy: SAVE makes skins/<newId>/
    property string fromId: ""             // the skin the draft started from
    property string targetId: ""           // the skin written in place (isNew false)
    property string newId: ""              // the folder a copy goes in (the page's ID field)
    property bool live: true               // the draft shows across the HUD while the page is open
    property string message: ""            // the last action's result, shown on the page
    property bool busy: false              // a save is being written
    readonly property bool dirty: isNew || !SL.same(draft, saved)
    readonly property string idProblem: isNew ? SL.idProblem(newId, takenIds()) : ""
    readonly property var sections: SL.FIELDS

    function takenIds() { return Object.keys(Skin.installed).concat([Skin.current, Skin.defaultSkin, Skin.hiddenSkin]); }

    // ── Open / close ────────────────────────────
    function open() {
        const r = Skin.resolved;
        const own = SL.copy(r.own) || {};
        root.fromId = r.id;
        if (r.id !== "base" && SL.editable(own)) {
            root.isNew = false;
            root.targetId = r.id;
            root.newId = "";
            root.draft = own;
        } else {
            const label = String(own.label || Skin.label || r.id).toUpperCase();
            const name = (label.length > 13 ? label.slice(0, 13).trim() : label) + " II";
            root.isNew = true;
            root.targetId = "";
            root.newId = SL.freeId(r.id === "base" ? "my-skin" : r.id, root.takenIds());
            root.draft = SL.newDraft(own, r.id, root.newId, name);
        }
        root.saved = SL.copy(root.draft);
        root.undoStack = []; root.redoStack = []; root.lastKey = "";
        root.message = "";
        if (ThemeEdit.active && !ThemeEdit.pending) ThemeEdit.close();
        root.active = true;
        root.sync();
        LauncherState.openSettings("APPEARANCE");
        return root.isNew ? "new skin from " + r.id + " (as " + root.newId + ")" : "editing " + root.targetId;
    }
    function close() {
        root.active = false;
        root.sync();
        return "closed";
    }

    // ── Live preview over the HUD ───────────────
    function sync() { Skin.preview = root.active && root.live ? root.draft : null; }
    function setLive(on) { root.live = !!on; root.sync(); }

    // ── Reading the draft ───────────────────────
    function shown(path) { return SL.shown(root.draft, path); }
    function isOwn(path) { return SL.isOwn(root.draft, path); }
    function field(path) { return SL.field(path); }

    // ── Editing, undo / redo ────────────────────
    property var undoStack: []
    property var redoStack: []
    property string lastKey: ""
    property real lastAt: 0
    readonly property bool canUndo: undoStack.length > 0
    readonly property bool canRedo: redoStack.length > 0
    // one undo step per gesture: changes to the same field within 0.8 s (typing, a slider drag) merge
    function record(key) {
        const now = Date.now();
        if (key !== "" && key === root.lastKey && now - root.lastAt < 800) { root.lastAt = now; return; }
        root.undoStack = root.undoStack.concat([JSON.stringify(root.draft)]).slice(-100);
        root.redoStack = [];
        root.lastKey = key; root.lastAt = now;
    }
    // path: a SkinLogic field; raw: what was typed / picked. → "" or why not
    function set(path, raw) {
        const f = SL.field(path);
        const r = SL.clean(f, raw);
        if (r.error) { root.message = "✕ " + root.labelOf(path) + ": " + r.error; return r.error; }
        const next = SL.put(root.draft, path, r.value);
        if (SL.same(next, root.draft)) return "";
        root.record(path);
        root.draft = next;
        root.message = "";
        root.sync();
        return "";
    }
    function reset(path) {
        if (SL.get(root.draft, path) === undefined) return;
        root.record("");
        root.draft = SL.put(root.draft, path, undefined);
        root.message = "";
        root.sync();
    }
    function undo() {
        if (!canUndo) return;
        root.redoStack = root.redoStack.concat([JSON.stringify(root.draft)]);
        root.draft = JSON.parse(root.undoStack[root.undoStack.length - 1]);
        root.undoStack = root.undoStack.slice(0, -1);
        root.lastKey = "";
        root.sync();
    }
    function redo() {
        if (!canRedo) return;
        root.undoStack = root.undoStack.concat([JSON.stringify(root.draft)]);
        root.draft = JSON.parse(root.redoStack[root.redoStack.length - 1]);
        root.redoStack = root.redoStack.slice(0, -1);
        root.lastKey = "";
        root.sync();
    }
    // back to what was opened / last saved (one undo step)
    function revert() {
        if (SL.same(root.draft, root.saved)) return;
        root.record("");
        root.draft = SL.copy(root.saved);
        root.message = "↶ back to the saved skin";
        root.sync();
    }
    function setNewId(s) {
        root.newId = SL.typingSlug(s);
        root.draft = Object.assign({}, root.draft, { id: root.newId });
        root.sync();
    }
    // the page's words for a field (skinEditor.labels, else the key's last part)
    function labelOf(path) {
        const lab = Skin.skinEditor.labels || {};
        return lab[path] || String(path).split(".").pop().toUpperCase();
    }

    // ── Save ────────────────────────────────────
    function save() {
        if (root.busy) return "busy";
        if (root.isNew && root.idProblem !== "") { root.message = "✕ " + root.idProblem; return root.idProblem; }
        const id = root.isNew ? root.newId : root.targetId;
        if (id === "") { root.message = "✕ nothing to save"; return "nothing to save"; }
        const d = SL.copy(root.draft);
        d.id = id;
        if (root.isNew) { d.user = true; d.from = root.fromId; }
        const dir = Quickshell.shellPath("skins/" + id);
        const from = root.isNew && root.fromId !== "base" ? Quickshell.shellPath("skins/" + root.fromId) : "";
        // a copy gets the origin's files first (never its .git or baseline/, never over an existing folder);
        // skin.json is written to a temp file and moved, so the HUD never reads half of one
        writer.command = ["sh", "-c",
            "set -e; if [ \"$4\" = new ]; then [ ! -e \"$2\" ] || { echo exists >&2; exit 3; }; mkdir -p \"$2\";" +
            " if [ -n \"$1\" ] && [ -d \"$1\" ]; then (cd \"$1\" && tar --exclude=./.git --exclude=./baseline --exclude=./skin.json -cf - .) | (cd \"$2\" && tar -xf -); fi; fi;" +
            " printf '%s' \"$3\" > \"$2/.skin.json.tmp\" && mv \"$2/.skin.json.tmp\" \"$2/skin.json\"",
            "sh", from, dir, SL.fileText(d), root.isNew ? "new" : "in-place"];
        writer.pending = { id: id, draft: d, isNew: root.isNew };
        root.busy = true;
        root.message = "… saving";
        writer.running = true;
        return "saving " + id;
    }
    Process {
        id: writer
        property var pending: null
        stderr: StdioCollector { id: writerErr }
        onExited: (code, status) => {
            const p = writer.pending;
            root.busy = false;
            if (code !== 0 || !p) {
                const why = code === 3 ? "a folder called " + (p ? p.id : "?") + " exists" : (writerErr.text.trim() || "couldn't write the file");
                root.message = "✕ " + why;
                return;
            }
            root.draft = p.draft;
            root.saved = SL.copy(p.draft);
            if (p.isNew) {
                root.isNew = false;
                root.targetId = p.id;
                root.newId = "";
                root.switchTo = p.id; root.switchTries = 0;
                switcher.start();                  // once the skin list has the new folder
                root.message = "✓ made " + (p.draft.label || p.id) + " · switching";
            } else {
                root.message = "✓ saved";
                Theme.syncLockConf();              // hyprlock's words
            }
            root.sync();
        }
    }
    property string switchTo: ""
    property int switchTries: 0
    Timer {
        id: switcher
        interval: 150; repeat: true
        onTriggered: {
            if (!Skin.installed[root.switchTo]) {
                if (++root.switchTries > 40) { stop(); root.message = "✓ saved · switch to it under SKIN (the list hasn't caught up)"; }
                return;
            }
            stop();
            // the copy starts with the look and voices in use now, not its first preset and default voices
            const sp = Object.assign({}, Theme.cfg.skinPresets || {});
            sp[root.switchTo] = Theme.lookRecord();
            Theme.cfg.skinPresets = sp;
            if (typeof Theme.voiceRecord === "function") {
                const sv = Object.assign({}, Theme.cfg.skinVoices || {});
                sv[root.switchTo] = Theme.voiceRecord();
                Theme.cfg.skinVoices = sv;
            }
            const why = Skin.set(root.switchTo, false);
            root.message = why !== "" ? "✕ " + why : "✓ made " + Skin.labelOf(root.switchTo) + " · now in use";
        }
    }

    function status() {
        return JSON.stringify({ active: root.active, isNew: root.isNew, from: root.fromId, id: root.isNew ? root.newId : root.targetId,
                                dirty: root.dirty, live: root.live, message: root.message });
    }
}
