.pragma library
// The control center's layout (ControlCenter.qml): every control has an id; the pinned ones show
// at once, the rest fold into MORE. Theme.cfg.ccPinned holds the pinned ids in the order they were
// pinned (null = Theme.ccPinnedDefault). Unknown ids are dropped, and a control added later is in
// MORE until someone pins it. The session row (lock / sleep / power) is always on top, not listed.

// every control, in the base order; "half" = a two-column tile, "wide" = a full-width row
var KIND = {
    wifi: "half", bluetooth: "half", mute: "half", orrin: "half", ipad: "half",
    lights: "half", combat: "half", downloads: "half", sd: "half", skin: "half", season: "half",
    vpn: "wide", screenshot: "wide", volume: "wide", brightness: "wide", power: "wide", open: "wide"
};
var ALL = Object.keys(KIND);

// a list as a JS array, or null. A list read back from settings.json (JsonAdapter) is a QML sequence,
// not an Array: Array.isArray() is false for it, which made the pins fall back to the default after a restart.
function asList(v) {
    if (Array.isArray(v)) return v;
    if (v && typeof v === "object" && typeof v.length === "number") return Array.prototype.slice.call(v);
    return null;
}

// the pinned ids: list (or the default when list isn't one) without unknown ids or repeats
function pinned(list, fallback) {
    var src = asList(list) || asList(fallback) || [];
    var out = [];
    for (var i = 0; i < src.length; i++) {
        var id = src[i];
        if (typeof id === "string" && KIND.hasOwnProperty(id) && out.indexOf(id) < 0) out.push(id);
    }
    return out;
}

// the ids in MORE: everything not pinned, in the base order
function more(list, fallback) {
    var p = pinned(list, fallback);
    return ALL.filter(function (id) { return p.indexOf(id) < 0; });
}

// a new pinned list with id pinned (at the end) or unpinned; unknown ids change nothing
function toggle(list, fallback, id) {
    var p = pinned(list, fallback);
    if (!KIND.hasOwnProperty(id)) return p;
    var i = p.indexOf(id);
    if (i >= 0) p.splice(i, 1); else p.push(id);
    return p;
}

// one section's ids split by kind, each in its list order: the tile grid first, then the rows
function halves(ids) { return ids.filter(function (id) { return KIND[id] === "half"; }); }
function wides(ids) { return ids.filter(function (id) { return KIND[id] === "wide"; }); }
