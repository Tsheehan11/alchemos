// WINTER: the snow maths shared by window caps (SnowOverlay), widget / panel piles (WinterPile) and
// the snowbank: drift targets, growth, melting, the mouse brush's dent, and drawing a pile.
.pragma library

// a number 0..1 from a string (a window address, a widget id): each pile gets its own drift shape
function seed(s) {
    s = String(s || "");
    let h = 2166136261;
    for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); }
    return ((h >>> 0) % 100000) / 100000;
}
function noise(i, k) { const v = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return v - Math.floor(v); }

// per column, how full this pile gets (0.55 … 1): two slow waves and a little grain, so it drifts
function targets(n, colW, sd) {
    const out = new Array(n);
    const p1 = sd * 6.283, p2 = sd * 17.1;
    for (let i = 0; i < n; i++) {
        const x = i * colW;
        const v = 0.78 + 0.13 * Math.sin(x / 41 + p1) + 0.07 * Math.sin(x / 13.7 + p2) + 0.04 * (noise(i, sd * 97) - 0.5);
        out[i] = Math.max(0.5, Math.min(1, v));
    }
    return out;
}

// one growth step toward max · target: eases out (quick dusting, then slower), tau seconds at ×1.
// on(i) = false: that column is covered, it starts again from nothing. Returns the largest change.
function grow(h, tgt, max, dt, tau, on) {
    const k = 1 - Math.exp(-dt / Math.max(5, tau));
    let moved = 0;
    for (let i = 0; i < h.length; i++) {
        if (on && !on(i)) { if (h[i] > 0) { moved = Math.max(moved, h[i]); h[i] = 0; } continue; }
        const want = max * (tgt[i] || 0.8);
        if (h[i] >= want) continue;
        const d = Math.max(0.04, (want - h[i]) * k);
        const n = Math.min(want, h[i] + d);
        moved = Math.max(moved, n - h[i]);
        h[i] = n;
    }
    return moved;
}

// melting: f of it a step, at least m px. Returns what's left in total.
function melt(h, f, m) {
    let left = 0;
    for (let i = 0; i < h.length; i++) {
        if (h[i] <= 0) continue;
        h[i] = Math.max(0, h[i] - Math.max(m, h[i] * f));
        left += h[i];
    }
    return left;
}

// The brush: the cursor at column-space x (px from the pile's first column) with radius r pushes a dent.
// Some of what it takes is pushed aside (to the side it's moving to, or both), the rest is knocked
// loose: returned as { loose: [per column px], x0: first column index, sum }.
function dent(h, colW, x, r, vx, depth) {
    const c0 = Math.max(0, Math.floor((x - r) / colW)), c1 = Math.min(h.length - 1, Math.ceil((x + r) / colW));
    if (c1 < c0) return null;
    const loose = [];
    let pushed = 0, sum = 0;
    for (let i = c0; i <= c1; i++) {
        const d = Math.abs((i + 0.5) * colW - x);
        const f = Math.max(0, 1 - d / r);
        const take = h[i] * depth * f;
        h[i] -= take;
        pushed += take * 0.45;
        loose.push(take * 0.55);
        sum += take * 0.55;
    }
    // aside: just past the dent's rim, on the side the cursor moves to (both sides when it's slow)
    const sides = Math.abs(vx) < 40 ? [-1, 1] : [vx > 0 ? 1 : -1];
    const share = pushed / sides.length;
    for (const s of sides) {
        const a = s > 0 ? c1 + 1 : c0 - 3, b = a + 2;
        for (let i = Math.max(0, a); i <= Math.min(h.length - 1, b); i++) h[i] += share / 3;
    }
    return { loose: loose, x0: c0, sum: sum };
}

// Draw a pile: heights per column over a base line, soft crest, and a lip hanging over each end.
// ov = px of overhang canvas on each side, base = the y of the surface it sits on.
function paint(g, h, colW, W, base, ov, snow, shade) {
    g.reset();
    const n = h.length;
    if (!n) return;
    let any = false;
    for (let i = 0; i < n; i++) if (h[i] > 0.3) { any = true; break; }
    if (!any) return;
    const xs = i => ov + (i + 0.5) * colW;
    const hl = h[0] || 0, hr = h[n - 1] || 0;
    const lipL = Math.min(ov - 0.5, 0.8 + hl * 0.35), lipR = Math.min(ov - 0.5, 0.8 + hr * 0.35);
    const dropL = Math.min(ov, hl * 0.3), dropR = Math.min(ov, hr * 0.3);
    const top = base - Math.max(...h) - 1;
    const grad = g.createLinearGradient(0, top, 0, base + ov);
    grad.addColorStop(0, Qt.rgba(snow.r, snow.g, snow.b, 0.98));
    grad.addColorStop(0.65, Qt.rgba(snow.r, snow.g, snow.b, 0.94));
    grad.addColorStop(1, Qt.rgba(shade.r, shade.g, shade.b, 0.92));
    g.fillStyle = grad;
    g.beginPath();
    g.moveTo(ov + 1, base);
    // left lip: out past the edge and hanging a little over it
    g.quadraticCurveTo(ov - lipL, base + dropL * 0.4, ov - lipL, base + dropL);
    g.quadraticCurveTo(ov - lipL - 0.6, base - hl * 0.55, xs(0), base - hl);
    for (let i = 0; i < n - 1; i++) {
        const mx = (xs(i) + xs(i + 1)) / 2, my = base - (h[i] + h[i + 1]) / 2;
        g.quadraticCurveTo(xs(i), base - h[i], mx, my);
    }
    g.lineTo(xs(n - 1), base - hr);
    // right lip
    g.quadraticCurveTo(W - ov + lipR + 0.6, base - hr * 0.55, W - ov + lipR, base + dropR);
    g.quadraticCurveTo(W - ov + lipR, base + dropR * 0.4, W - ov - 1, base);
    g.closePath();
    g.fill();
    // a lit crest and a faint shadow where it meets the surface
    g.strokeStyle = Qt.rgba(1, 1, 1, 0.6);
    g.lineWidth = 1;
    g.beginPath();
    g.moveTo(xs(0), base - hl + 0.5);
    for (let i = 0; i < n - 1; i++) {
        const mx = (xs(i) + xs(i + 1)) / 2, my = base - (h[i] + h[i + 1]) / 2 + 0.5;
        g.quadraticCurveTo(xs(i), base - h[i] + 0.5, mx, my);
    }
    g.stroke();
    g.strokeStyle = Qt.rgba(shade.r * 0.6, shade.g * 0.6, shade.b * 0.7, 0.35);
    g.beginPath();
    for (let i = 0; i < n; i++) {                  // only under snow, not across a covered stretch
        if (h[i] <= 0.3) continue;
        g.moveTo(xs(i) - colW / 2, base - 0.5); g.lineTo(xs(i) + colW / 2, base - 0.5);
    }
    g.stroke();
}
