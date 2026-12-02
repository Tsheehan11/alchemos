// The iPad screen's words on the HUD, from alchemos-ipad's state.json: the pure part of IPad.qml, so the
// skin check's mock (tools/skincheck/mocks/IPad.qml) shows exactly what the real tile shows.
// A failure carries a code, a one-line summary ("iPad screen: couldn't start the hotspot") and a tile word
// ("no hotspot"); the raw error never reaches the HUD (`alchemos-ipad last-error` has it).
.pragma library

function state(s) { return (s && s.state) || "off"; }

// on, but Moonlight went away (alchemos-ipad follows Sunshine's log): its workspaces are parked on a
// screen you can see after a short grace, and come back when it reconnects
function disconnected(s) { return state(s) === "on" && s.link === "disconnected"; }

// a start that failed ends "off" with the reason kept, until the next try
function failed(s) { const st = state(s); return st === "error" || st === "off" && !!(s && s.error); }

// one line, never longer than n characters (an old state file can still hold a raw error)
function oneLine(t, n) {
    const l = String(t || "").split("\n")[0].trim();
    return l.length > n ? l.slice(0, n - 1) + "…" : l;
}

// The control center tile's second line
function sub(s) {
    const st = state(s);
    if (failed(s)) return "FAILED · " + (s.tile ? oneLine(s.tile, 13) : "see details");
    if (st === "starting") return oneLine(s.step || "starting…", 40);
    if (st === "stopping") return "stopping…";
    if (disconnected(s)) return "DISCONNECTED";        // Moonlight keeps the host: nothing to type again
    if (st === "on") return [s.label, s.path === "tailnet" && s.peer ? s.peer : "", s.address].filter(x => x).join(" · ");
    return "off";
}
