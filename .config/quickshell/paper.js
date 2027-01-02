.pragma library
// Colours for a skin painted on paper (skin.json style.paper), by day on pale paper and by night (Settings →
// APPEARANCE → Dark mode) on a dark ground. A preset from the other one is shown in the same hues; the saved
// preset stays as it is.
var PAPER = "#fffdf8";

function col(c) { return Qt.darker(c, 1.0); }          // a "#rrggbb" string → color
function hex(c) { return "#" + c.toString().replace("#", "").slice(-6); }
function luma(c) {
    const f = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}
function contrast(a, b) {
    const x = luma(a), y = luma(b);
    return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
}
// c as paint that reads on the ground: deep on pale paper, chalky on a dark one
function ink(c, ground, need) {
    c = col(c); ground = col(ground);
    const night = luma(ground) < 0.35, h = Math.max(0, c.hslHue);
    const s = night ? Math.min(0.62, Math.max(0, c.hslSaturation) * 0.9) : Math.max(0, c.hslSaturation) * 0.55, step = night ? 0.01 : -0.01;
    let l = night ? Math.max(0.68, Math.min(0.78, c.hslLightness)) : Math.min(0.55, c.hslLightness), out = c;
    do { out = Qt.hsla(h, s, l, 1); l += step; } while (l > 0.1 && l < 0.95 && contrast(out, ground) < (need || (night ? 5.5 : 4.3)));
    return hex(out);
}
// a dark ground leans to blue, so that the warm presets don't go brown
function dusk(c) { return Qt.rgba(c.r * 0.45 + 0.068, c.g * 0.45 + 0.072, c.b * 0.45 + 0.125, 1); }
// a pastel as its dark-mode self: the same paint in low light, light words read on it
function dimmed(c) { c = col(c); return Qt.hsla(Math.max(0, c.hslHue), Math.min(0.36, c.hslSaturation * 0.5), 0.36, 1); }
// A preset as it looks by day or by night. One already on the right kind of ground stays as it is; near-black (the
// other skins' dark presets) is repainted by night too. repainted: this is not the saved preset itself.
function look(p, night) {
    const b = col(p.background);
    if (night ? b.hslLightness > 0.09 && b.hslLightness < 0.3 : luma(b) > 0.35) return p;
    const h = Math.max(0, col(p.primary).hslHue);
    const ground = night ? dusk(Qt.hsla(h, 0.34, 0.16, 1)) : Qt.hsla(h, 0.68, 0.955, 1);
    const out = { repainted: true, name: p.name, glyph: p.glyph || "",
                  primary: ink(p.primary, ground), secondary: ink(p.secondary, ground), background: hex(ground) };
    if (p.custom) out.custom = true;
    if (p.label) out.label = p.label;
    return out;
}
