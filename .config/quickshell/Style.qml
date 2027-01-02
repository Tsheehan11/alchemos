pragma Singleton
// Style tokens: how shared components look, from the skin (skin.json "style"). Every token here has a
// base value that is today's hologram look, so a skin that sets none looks exactly like that.
// Components read Style.x; nothing outside this file and skins/ names a skin. See docs/SKINS.md.
import QtQuick
import "paper.js" as Paper
import Quickshell

Singleton {
    id: root
    readonly property var t: Skin.style || ({})
    function pick(key, base) { return t[key] !== undefined && t[key] !== null ? t[key] : base; }

    // ── Type ──
    readonly property string mono: pick("mono", "JetBrainsMono Nerd Font")       // the base face (every role's default)
    readonly property string display: pick("display", mono)                        // panel / section headings
    // Font roles: every Text names one (Style.fonts.<role>; tools/fontcheck.py checks), so nothing falls
    // back to whatever face the system picks. A skin sets them under style.fonts; any it leaves out is
    // the base face (display: the display token), so the base look is all one mono face.
    //   display  headings, titles            numeric  clocks, big numbers, percentages
    //   label    short caps labels, buttons   body     running text, names, descriptions
    //   mono     data, code, hex, paths       glyph    a lone mark or arrow (♪ ▾ ◈): the face Qt fell back to
    //   signs    featured signs (☉ ☽ ♂ ♀ ☿ ♄, alchemical 🜁…; SigilText)     signs2  …☉ (Symbols has no ☉)
    //   field    the lock screen's password field (hyprlock's own default: Sans)
    //   prose    sentences people read (notification bodies); base = body
    readonly property var fonts: {
        const f = pick("fonts", {});
        return {
            display: f.display || display,
            numeric: f.numeric || mono,
            label: f.label || mono,
            body: f.body || mono,
            prose: f.prose || f.body || mono,
            mono: f.mono || mono,
            glyph: f.glyph || "Noto Sans",
            signs: f.signs || "Noto Sans Symbols",
            signs2: f.signs2 || "Noto Sans Symbols 2",
            field: f.field || "Sans"
        };
    }
    readonly property string symbols: fonts.signs
    // the numeric face has proportional figures: NumText lays digits in fixed cells so numbers don't jitter
    readonly property bool tabular: pick("tabular", false)
    readonly property bool displayCaps: pick("displayCaps", false)                 // headings in small caps (as typed) vs as is
    readonly property real displayScale: pick("displayScale", 1)                   // heading size multiplier

    // ── Surfaces ──
    readonly property string frame: pick("frame", "holo")           // holo: corner brackets | engraved: double line, notched corners | painted: soft plates in flat paint
    readonly property string texture: pick("texture", "holo")       // holo: scanlines / grid | grain | none
    readonly property real grain: pick("grain", 0)                  // grain strength 0..1 (texture "grain")
    readonly property real grainDark: pick("grainDark", grain)      // …on very dark backgrounds (it shows more there)
    readonly property real glow: pick("glow", 1) * (typeof Theme.glowScale === "number" ? Theme.glowScale : 1)   // halo / glow multiplier (the skin's × the theme's)
    readonly property var corners: pick("corners", [])              // glyphs in the four corner notches (TL, TR, BL, BR); [] = plain notches
    readonly property string divider: pick("divider", "")           // glyph at a section divider's centre ("" = a plain rule)
    readonly property string gauge: pick("gauge", "ring")           // ring | astrolabe
    readonly property bool metalRule: pick("metalRule", false)      // a brushed-metal rule beside headings
    readonly property real surface: pick("surface", 0)              // 0 = hologram glass, 1 = stone / ink plate (opacity unchanged)

    // ── Numerals and icons ──
    readonly property string numerals: pick("numerals", "arabic")    // arabic | roman: workspaces, launcher keys, the carousel
    function numeral(n) {
        n = Math.floor(Number(n));
        if (numerals !== "roman" || !(n > 0) || n > 3999) return String(n);
        const t = [[1000, "M"], [900, "CM"], [500, "D"], [400, "CD"], [100, "C"], [90, "XC"], [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]];
        let out = "";
        for (const [v, r] of t) while (n >= v) { out += r; n -= v; }
        return out;
    }
    // name → an SVG in the skin's folder (SkinIcon.qml recolours it). No entry = the base's text / glyph,
    // drawn as it always was. Names: cpu gpu ram temp battery wifi wifi-off bluetooth volume volume-mute
    // mic mic-off vpn bell power ipad combatOn combatOff
    readonly property var icons: pick("icons", ({}))
    function hasIcon(name) { return typeof icons[name] === "string" && icons[name] !== ""; }
    // extra status icons in the bar's right end, in order (wifi bluetooth volume mic bell); [] = none
    readonly property var barIndicators: pick("barIndicators", [])

    // ── Bar ──
    // A bar narrower than barCompactBelow logical px (the iPad screen) is compact: the clock in barCompactClock's
    // format (h12 / h24) and the status items at its right end kept in barPriority order (first = kept longest)
    // while they fit beside the clock; the rest fold into one "+N" mark (a click opens the control center, as
    // always). Items not listed come last. The left end gives way too: the preset's name, then the screen's.
    // Item keys: orrin battery wifi vpn mic combat ipad saver volume hyprfix cpu ram gpu bell bluetooth peek.
    // Bars at least barCompactBelow wide are exactly as they always were.
    readonly property int barCompactBelow: pick("barCompactBelow", 1500)
    readonly property var barCompactClock: Object.assign({ h12: "h:mm AP", h24: "hh:mm" }, pick("barCompactClock", {}))
    readonly property var barPriority: pick("barPriority", ["orrin", "battery", "wifi", "vpn", "mic", "combat", "ipad", "saver",
                                                            "volume", "hyprfix", "cpu", "ram", "gpu", "bell", "bluetooth", "peek"])

    // ── Control center ──
    // ControlCenter.qml's sizes and marks: panel width, tile height, the gap between tiles, the space between
    // sections, the pin mark on a control in MORE and MORE's fold mark (closed, open).
    readonly property var controlCenter: Object.assign({ width: 420, tile: 62, gap: 10, section: 16, icon: 20,
                                                         pin: "☆", fold: ["▸", "▾"] }, pick("controlCenter", {}))

    // ── Lock screen ──
    // The default lock scene's great circle (VaultScene) on a screen h px tall; its outermost ring is
    // sealRim px further out. hyprlock's text keeps clear of it through lockLayout.
    function sealRadius(h) { return Math.min(h / 2 * 0.86, 330); }
    readonly property int sealRim: 18
    // Where hyprlock puts its text on the main screen: y offsets from the screen's centre (up = +) for
    // title, clock, date, field (the password box's centre) and prompt (the fingerprint line). A number
    // is fixed; { "outside": n } is n px beyond the seal's outer ring, above (n > 0) or below (n < 0).
    // battery: [x, y] from the bottom-right corner (hyprlock's own sign: x < 0 = in from the right).
    readonly property var lockLayout: Object.assign({ title: 290, clock: 16, date: -34, field: -280, prompt: -335, battery: [-30, 20] },
                                                     pick("lockLayout", {}))
    function lockY(key, h) {
        const v = lockLayout[key];
        if (typeof v === "number") return Math.round(v);
        const rim = sealRadius(h) + sealRim, n = Number(v && v.outside) || 0;
        return Math.round(n >= 0 ? rim + n : -(rim - n));
    }

    // the background's darkness decides which grain strength applies
    readonly property real grainNow: Theme.luma(Theme.bg) < 0.004 ? grainDark : grain
    readonly property bool engraved: frame !== "holo"                // the panels are solid plates (engraved or painted), not light
    readonly property bool painted: frame === "painted"              // …in flat paint: no metal, no cut shadows
    readonly property real tracking: pick("tracking", 1)             // multiplies the letter spacing of labels and headings
    readonly property real round: pick("round", 0)                   // corner radius of buttons, tiles, rows and fields
    readonly property var paints: pick("paints", [])                 // a painted skin's pots, in order (the bar's foot, its own components)
    readonly property var trail: Object.assign({ width: 6, opacity: 0.5 }, pick("trail", {}))      // the cursor trail's brush: px at the cursor, 0..1
    readonly property var swatches: pick("swatches", [])             // the colours Settings offers for a custom look ([]: Swatches.qml's own)
    function paint(i) { return paints.length ? pot(paints[((i % paints.length) + paints.length) % paints.length]) : Theme.primary; }
    function pot(c) { return Theme.night ? Paper.dimmed(c) : c; }      // a pot of paint: in dark mode dimmed, so light words read on it
}
