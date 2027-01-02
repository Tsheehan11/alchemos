.pragma library
// The skin editor's rules (SkinEdit.qml holds the state, SkinEditor.qml is the page). Pure functions, no
// QML: the skin check runs them (tools/skincheck/shell.qml checkSkinEdit) and so can node.
//
// A draft is a whole skin.json. The editor changes only the fields listed in FIELDS and keeps every other
// key as it was (presets, components, icons, text.combat …, the "//" notes), so a skin edited here still
// reads exactly as SKINS.md says. An empty field means "from the base": the key is taken out of the file.

// [section id, [field …]]. A field: { path, kind, max?, choices?, min?, maxv?, step?, base }
//   kind  text: a line of wording · glyph: one sign · glyphs: signs separated by spaces (a list in the file)
//         colour: #rrggbb · choice: one of choices · bool: on / off · number: min..maxv, step
//   base  what the HUD shows when the skin leaves the key out (Skin.qml BASE, Style.qml pick() defaults)
var FIELDS = [
    ["identity", [
        { path: "label", kind: "text", max: 16, base: "HUD" },
        { path: "osName", kind: "text", max: 24, base: "the desktop" }
    ]],
    ["wording", [
        { path: "text.os", kind: "text", max: 24, base: "HUD" },
        { path: "text.control", kind: "text", max: 32, base: "HUD // CONTROL" },
        { path: "text.settings", kind: "text", max: 32, base: "HUD // SETTINGS" },
        { path: "text.lockTitle", kind: "text", max: 32, base: "LOCKED" },
        { path: "text.lockMessage", kind: "text", max: 32, base: "LOCKING" },
        { path: "text.lockSub", kind: "text", max: 48, base: "" },
        { path: "text.unlockMessage", kind: "text", max: 32, base: "UNLOCKED" },
        { path: "text.unlockSub", kind: "text", max: 48, base: "WELCOME BACK, {name}" },
        { path: "text.lockPrompt", kind: "text", max: 40, base: "ENTER PASSPHRASE" },
        { path: "text.denied", kind: "text", max: 32, base: "TRY AGAIN" },
        { path: "text.powerTitle", kind: "text", max: 40, base: "POWER // SELECT" },
        { path: "text.transitionTitle", kind: "text", max: 32, base: "" },
        { path: "text.transitionSub", kind: "text", max: 48, base: "" }
    ]],
    ["personas", [
        { path: "personas.orrin.name", kind: "text", max: 16, base: "JARVIS" },
        { path: "personas.orrin.call", kind: "text", max: 16, base: "Jarvis" },
        { path: "personas.orrin.glyph", kind: "glyph", base: "◉" },
        { path: "personas.orrin.accent", kind: "colour", base: "" },
        { path: "personas.selene.name", kind: "text", max: 16, base: "FRIDAY" },
        { path: "personas.selene.call", kind: "text", max: 16, base: "Friday" },
        { path: "personas.selene.glyph", kind: "glyph", base: "◈" },
        { path: "personas.selene.accent", kind: "colour", base: "" }
    ]],
    ["signs", [
        { path: "glyphs.ring", kind: "glyphs", max: 12, base: [] },
        { path: "glyphs.sun", kind: "glyph", base: "" },
        { path: "text.mark", kind: "glyph", base: "◆" },
        { path: "text.lockGlyph", kind: "glyph", base: "◆" },
        { path: "style.corners", kind: "glyphs", max: 4, base: [] },
        { path: "style.divider", kind: "glyph", base: "" }
    ]],
    ["look", [
        { path: "style.frame", kind: "choice", choices: ["holo", "engraved", "painted"], base: "holo" },
        { path: "style.texture", kind: "choice", choices: ["holo", "grain", "none"], base: "holo" },
        { path: "style.gauge", kind: "choice", choices: ["ring", "astrolabe"], base: "ring" },
        { path: "style.numerals", kind: "choice", choices: ["arabic", "roman"], base: "arabic" },
        { path: "style.metalRule", kind: "bool", base: false },
        { path: "style.displayCaps", kind: "bool", base: false },
        { path: "style.glow", kind: "number", min: 0, maxv: 2, step: 0.05, base: 1 },
        { path: "style.surface", kind: "number", min: 0, maxv: 1, step: 0.05, base: 0 },
        { path: "style.grain", kind: "number", min: 0, maxv: 1, step: 0.05, base: 0 },
        { path: "style.grainDark", kind: "number", min: 0, maxv: 1, step: 0.05, base: 0 },
        { path: "style.displayScale", kind: "number", min: 0.8, maxv: 1.4, step: 0.05, base: 1 }
    ]],
    ["fonts", [
        { path: "style.display", kind: "text", max: 48, base: "JetBrainsMono Nerd Font" },
        { path: "style.fonts.label", kind: "text", max: 48, base: "JetBrainsMono Nerd Font" },
        { path: "style.fonts.numeric", kind: "text", max: 48, base: "JetBrainsMono Nerd Font" },
        { path: "style.fonts.body", kind: "text", max: 48, base: "JetBrainsMono Nerd Font" }
    ]]
];

function field(path) {
    for (var i = 0; i < FIELDS.length; i++)
        for (var j = 0; j < FIELDS[i][1].length; j++)
            if (FIELDS[i][1][j].path === path) return FIELDS[i][1][j];
    return null;
}

function copy(v) { return v === undefined ? undefined : JSON.parse(JSON.stringify(v)); }

function get(obj, path) {
    var o = obj, ks = String(path).split(".");
    for (var i = 0; i < ks.length; i++) { if (o === null || o === undefined || typeof o !== "object") return undefined; o = o[ks[i]]; }
    return o;
}

// put v at path in a copy of obj; undefined takes the key out (and any object it leaves empty). clean()
// turns an emptied field into undefined; a "" already in a file (ALCHEMOS's text.mark: "the preset's sign")
// stays until the field is edited.
function put(obj, path, v) {
    var out = copy(obj) || {};
    var ks = String(path).split("."), o = out, chain = [];
    for (var i = 0; i < ks.length - 1; i++) {
        if (o[ks[i]] === undefined || o[ks[i]] === null || typeof o[ks[i]] !== "object" || Array.isArray(o[ks[i]])) {
            if (v === undefined) return out;    // nothing there to take out
            o[ks[i]] = {};
        }
        chain.push([o, ks[i]]);
        o = o[ks[i]];
    }
    var last = ks[ks.length - 1];
    if (v === undefined) delete o[last]; else o[last] = copy(v);
    for (var k = chain.length - 1; k >= 0; k--) {
        var parent = chain[k][0], key = chain[k][1];
        if (Object.keys(parent[key]).length === 0) delete parent[key]; else break;
    }
    return out;
}

// what the field shows: the draft's own value, else the base (the same value the HUD draws)
function shown(draft, path) {
    var v = get(draft, path);
    if (isOwn(draft, path)) return v;
    var f = field(path);
    return f ? f.base : undefined;
}
// the skin sets this key itself (any value, "" and false included)
function isOwn(draft, path) { var v = get(draft, path); return v !== undefined && v !== null; }

// a typed value for a field → what goes in the file (undefined = back to the base), or { error }
function clean(f, raw) {
    if (!f) return { error: "unknown field" };
    if (f.kind === "bool") return { value: raw === true || raw === "true" };
    if (f.kind === "number") {
        var n = Number(raw);
        if (raw === "" || raw === undefined || raw === null) return { value: undefined };
        if (!isFinite(n)) return { error: "not a number" };
        n = Math.min(f.maxv, Math.max(f.min, n));
        return { value: Math.round(n * 100) / 100 };       // − / + move by f.step from wherever it is
    }
    if (f.kind === "choice") {
        if (raw === "" || raw === undefined) return { value: undefined };
        return f.choices.indexOf(raw) >= 0 ? { value: raw } : { error: "one of " + f.choices.join(", ") };
    }
    if (f.kind === "glyphs") {
        var list = Array.isArray(raw) ? raw.map(String) : splitGlyphs(raw);
        if (list.length > f.max) return { error: "at most " + f.max + " signs" };
        return { value: list.length ? list : undefined };
    }
    var s = String(raw === undefined || raw === null ? "" : raw).replace(/[\r\n\t]+/g, " ");
    if (f.kind === "colour") {
        s = s.trim();
        if (s === "") return { value: undefined };
        if (/^[0-9a-fA-F]{6}$/.test(s)) s = "#" + s;
        return /^#[0-9a-fA-F]{6}$/.test(s) ? { value: s.toLowerCase() } : { error: "a colour like #ffc04a" };
    }
    if (f.kind === "glyph") {
        s = s.trim();
        if (Array.from(s).length > 3) return { error: "one sign" };
        return { value: s === "" ? undefined : s };
    }
    if (f.max && s.length > f.max) s = s.slice(0, f.max);
    return { value: s === "" ? undefined : s };
}
// "☉ ☽  ♂" → ["☉", "☽", "♂"]
function splitGlyphs(s) { return String(s || "").split(/\s+/).filter(function (x) { return x !== ""; }); }
function joinGlyphs(v) { return Array.isArray(v) ? v.join(" ") : String(v || ""); }

// ── New skins ───────────────────────────────
// a folder name from anything typed: "Night Forge!" → "night-forge"
function slug(s) {
    return String(s || "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 24).replace(/-+$/, "");
}
// the folder name as it's being typed: like slug, but a trailing - stays (the next letter may follow)
function typingSlug(s) {
    return String(s || "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+/, "").slice(0, 24);
}
// "" if id can be a new skin's folder, else why not
function idProblem(id, taken) {
    if (!id) return "give it a name";
    if (id !== slug(id)) return "letters, digits and - only";
    if (id === "base" || id === "template") return "a reserved name";
    if ((taken || []).indexOf(id) >= 0) return "a skin called " + id + " exists";
    return "";
}
// the first free id from a name: "forge", "forge-2", …
function freeId(name, taken) {
    var b = slug(name) || "skin";
    if (idProblem(b, taken) === "") return b;
    for (var i = 2; i < 100; i++) {
        var c = (b.slice(0, 21) + "-" + i);
        if (idProblem(c, taken) === "") return c;
    }
    return "";
}
// a copy of a skin's own skin.json as a new user skin: its id and label, marked as the editor's, never hidden
function newDraft(own, fromId, id, label) {
    var d = copy(own) || {};
    delete d.hidden;
    d.id = id;
    d.label = String(label || id).toUpperCase().slice(0, 16);
    d.user = true;
    d.from = fromId;
    return d;
}
// a skin the editor may write in place: one it made (user: true). The repo's own skins (alchemos, the
// private legacy one) open as a copy, so the tracked files never change under the person's feet.
function editable(own) { return !!own && own.user === true; }

// the same data, key order aside (undo and "unsaved" compare with this)
function canon(v) {
    if (Array.isArray(v)) return "[" + v.map(canon).join(",") + "]";
    if (v && typeof v === "object") return "{" + Object.keys(v).sort().map(function (k) { return JSON.stringify(k) + ":" + canon(v[k]); }).join(",") + "}";
    return JSON.stringify(v);
}
function same(a, b) { return canon(a) === canon(b); }

// skin.json as the repo writes it by hand: four spaces, and a list or object that fits in 100 characters on one line
function inline(v) {
    if (v === null || typeof v !== "object") return JSON.stringify(v);
    if (Array.isArray(v)) return "[" + v.map(inline).join(", ") + "]";
    var ks = Object.keys(v);
    return ks.length ? "{ " + ks.map(function (k) { return JSON.stringify(k) + ": " + inline(v[k]); }).join(", ") + " }" : "{}";
}
function pretty(v, pad) {
    pad = pad || "";
    var one = inline(v);
    if (v === null || typeof v !== "object" || one.length + pad.length <= 100) return one;
    var inner = pad + "    ";
    if (Array.isArray(v)) return "[\n" + v.map(function (x) { return inner + pretty(x, inner); }).join(",\n") + "\n" + pad + "]";
    return "{\n" + Object.keys(v).map(function (k) { return inner + JSON.stringify(k) + ": " + pretty(v[k], inner); }).join(",\n") + "\n" + pad + "}";
}
function fileText(draft) { return pretty(draft, "") + "\n"; }
