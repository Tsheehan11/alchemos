// Display profiles: the pure decisions (no Quickshell), so they can be tested on their own.
// Profiles.qml does the I/O. A "monitor" is an entry of `hyprctl monitors all -j`.
.pragma library
.import "Hypr.js" as Hypr

var LAPTOP = "eDP-1";

// Home desk: the USB-C dock plus both Acers (by the serial in their description).
var DESK_MAIN = "16220214A4B00";   // left, main
var DESK_DIAG = "1622022294B00";   // middle, diagnostics
// The dock shows up as USB devices, not Thunderbolt. Any of these = docked at the desk:
// its card reader (by serial), or its Realtek LAN adapter.
var DOCK_USB = ["0bda:5350:202503061002", "0bda:8153:001000001"];

// Screens that aren't monitors: the iPad screen's headless output (alchemos-ipad). They're
// never an "external", never in a display profile, and arranged by their own tool.
var VIRTUAL = ["IPAD"];
function isVirtual(m) {
    var n = typeof m === "string" ? m : (m && m.name) || "";
    return VIRTUAL.indexOf(n) >= 0;
}
function real(mons) {
    return mons.filter(function (m) { return !isVirtual(m); });
}

function externals(mons) {
    return mons.filter(function (m) { return m.name !== LAPTOP && !isVirtual(m); });
}

function hasSerial(mons, serial) {
    return mons.some(function (m) {
        return (m.serial || "") === serial || (m.description || "").indexOf(serial) >= 0;
    });
}

// usb: list of "vid:pid:serial" strings for the connected USB devices
function dockPresent(usb) {
    return usb.some(function (u) { return DOCK_USB.indexOf(u) >= 0; });
}

function acersPresent(mons) {
    return hasSerial(mons, DESK_MAIN) && hasSerial(mons, DESK_DIAG);
}

// Profiles are keyed by what's connected: "laptop", "desk", or the external monitors'
// descriptions (sorted, so plug order doesn't matter).
function keyFor(mons, usb) {
    var ext = externals(mons);
    if (ext.length === 0) return "laptop";
    if (acersPresent(mons) && dockPresent(usb)) return "desk";
    return "ext:" + ext.map(function (m) { return m.description || m.name; }).sort().join("|");
}

function nameFor(key) {
    if (key === "desk") return "HOME DESK";
    if (key === "laptop") return "LAPTOP ONLY";
    return key.slice(4).split("|").map(function (d) {
        // "Make Model Serial" → "Make Model"; keep it short
        var w = d.split(" ");
        return (w.length > 2 ? w.slice(0, w.length - 1) : w).join(" ");
    }).join(" + ").toUpperCase();
}

function monKey(m) {
    return m.name === LAPTOP ? m.name : "desc:" + m.description;
}

// A profile: { rules: [hyprland monitor rules], layout, orrin, govee, saver, theme }
// theme: "follow" (the one global theme, as before profiles had one) or a preset name (resolved through the
// skin by Theme.findPreset: aliases and custom presets too; see themeFor)
function defaults(key, mons, goveeMode) {
    if (key === "desk") return {
        rules: [
            "desc:Acer Technologies MGB270U P2 " + DESK_MAIN + ",2560x1440@144.00,0x0,1,transform,0",
            "desc:Acer Technologies MGB270U P2 " + DESK_DIAG + ",2560x1440@59.95,2560x0,1,transform,0",
            LAPTOP + ",1920x1200@60.00,5120x120,1,transform,0"
        ],
        layout: "extend", orrin: true,
        govee: goveeMode && goveeMode !== "off" ? goveeMode : "theme",
        saver: true, theme: FOLLOW
    };
    if (key === "laptop") return {
        rules: [LAPTOP + ",preferred,0x0,1,transform,0"],
        layout: "extend", orrin: false, govee: "off", saver: true, theme: FOLLOW
    };
    // Anything else (a TV, a projector, someone's monitor): laptop on the left, the rest
    // to its right, best mode. Mirror etc. is whatever you save for it.
    var rules = [LAPTOP + ",preferred,0x0,1"];
    externals(mons).forEach(function (m) { rules.push(monKey(m) + ",preferred,auto-right,1"); });
    return { rules: rules, layout: "extend", orrin: false, govee: "off", saver: true, theme: FOLLOW };
}

// ── Theme per profile ──
var FOLLOW = "follow";
// A profile's theme value: "follow" or an upper-case preset name (anything else empty → follow)
function themeValue(v) {
    var s = String(v === undefined || v === null ? "" : v).trim();
    if (s === "" || s.toLowerCase() === FOLLOW) return FOLLOW;
    return s.toUpperCase();
}
// What a profile's theme comes to in the skin in use. find: Theme.findPreset (name → preset or null).
// → { preset: the preset to apply, or null to follow the global theme; missing: the saved name when
//     this skin has no such preset (it then follows, and Profiles logs it once) }
function themeFor(profile, find) {
    var v = themeValue(profile && profile.theme);
    if (v === FOLLOW) return { preset: null, missing: "" };
    var p = find(v);
    return p ? { preset: p, missing: "" } : { preset: null, missing: v };
}

// A profile named on the command line or by Orrin → its key, or "" if none fits.
//   desk | home | home desk · laptop | laptop only | undocked · tv | external | projector (the external
//   profile in use, else the last one used, else the only saved one) · current | here | "" (the active one) ·
//   a key, or a profile's shown name (HOME DESK, LG TV SSCR2…)
function profileKey(spoken, active, savedKeys, lastExt) {
    var t = String(spoken || "").trim().toLowerCase().replace(/^(?:the|my|on the|for the|at the)\s+/, "");
    if (t === "" || t === "current" || t === "here" || t === "this" || t === "this one") return active || "";
    if (/^(?:desk|home|home desk|the desk|docked|dock)$/.test(t)) return "desk";
    if (/^(?:laptop|laptop only|undocked|the laptop|laptop screen)$/.test(t)) return "laptop";
    var exts = (savedKeys || []).filter(function (k) { return k.indexOf("ext:") === 0; });
    if (/^(?:tv|the tv|television|external|projector|monitor|other screen)$/.test(t)) {
        if (active && active.indexOf("ext:") === 0) return active;
        if (lastExt) return lastExt;
        return exts.length === 1 ? exts[0] : "";
    }
    var keys = ["desk", "laptop"].concat(exts);
    if (active && keys.indexOf(active) < 0) keys.push(active);
    for (var i = 0; i < keys.length; i++) {
        if (keys[i].toLowerCase() === t || nameFor(keys[i]).toLowerCase() === t) return keys[i];
    }
    for (var j = 0; j < keys.length; j++) {
        if (keys[j].indexOf("ext:") === 0 && nameFor(keys[j]).toLowerCase().indexOf(t) >= 0) return keys[j];
    }
    return "";
}

function mirrored(m) {
    var v = m.mirrorOf;
    return v !== undefined && v !== null && String(v) !== "none" && String(v) !== "";
}

// The current arrangement as rules (for "save current"). Mirroring and "one screen only"
// are the layout mode, applied on top by Displays, so they're not baked into the rules.
function rulesFromMonitors(mons, layout) {
    return real(mons).sort(function (a, b) { return a.x - b.x; }).map(function (m) {
        var k = monKey(m);
        if (mirrored(m)) return k + ",preferred,auto,1";
        if (m.disabled) {
            // switched off by the layout mode → keep it in the arrangement
            if (layout === "laptop" || layout === "external") return k + ",preferred,auto,1";
            return k + ",disable";
        }
        return k + "," + m.width + "x" + m.height + "@" + Number(m.refreshRate).toFixed(2)
             + "," + m.x + "x" + m.y + "," + m.scale + ",transform," + m.transform;
    });
}

// ~/.config/hypr/alchemos/display-profile.lua: the rules as hl.monitor specs, read by
// alchemos/monitors.lua after its own monitor rules (so these win)
function confText(key, rules) {
    var s = "-- AlchemOS — screen arrangement for the \"" + nameFor(key) + "\" display profile.\n";
    s += "-- Written by the HUD (Profiles.qml) from ~/.config/quickshell/display-profiles.json;\n";
    s += "-- edit it in Settings → Display. Applied by alchemos/monitors.lua, after its own rules.\n";
    s += "return {\n";
    rules.forEach(function (r) { s += "    " + Hypr.lua(Hypr.monitorSpec(r)) + ",\n"; });
    return s + "}\n";
}
