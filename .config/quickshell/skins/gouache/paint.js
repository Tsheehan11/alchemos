.pragma library
// GOUACHE's brush: wobbly shapes filled with flat paint and a few drier strokes over them. Everything is
// seeded, so a picture is the same each time it is drawn (the lock pictures must match the live doors).

function rnd(seed) {
    let s = (seed * 9301 + 49297) % 233280;
    return () => { s = (s * 9301 + 49297) % 233280; return s / 233280; };
}
function rgba(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"; }

// a hand-drawn closed shape round (cx, cy): rx / ry with a slow wobble of `amp` (share of the radius)
function blob(ctx, cx, cy, rx, ry, seed, amp, rot) {
    const n = 56, a = amp === undefined ? 0.03 : amp, c = Math.cos(rot || 0), s = Math.sin(rot || 0);
    ctx.beginPath();
    for (let i = 0; i <= n; i++) {
        const t = i / n * 2 * Math.PI;
        const w = 1 + a * (Math.sin(t * 3 + seed * 1.7) * 0.6 + Math.sin(t * 5 + seed * 2.9) * 0.4);
        const x = Math.cos(t) * rx * w, y = Math.sin(t) * ry * w;
        ctx.lineTo(cx + x * c - y * s, cy + x * s + y * c);
    }
    ctx.closePath();
}
// brush strokes across the current path's fill: call between save() and restore(), after filling
function strokes(ctx, x, y, w, h, seed, light, dark, n, angle) {
    const r = rnd(seed + 11);
    ctx.clip();
    ctx.lineCap = "round";
    const dx = Math.cos(angle || 0), dy = Math.sin(angle || 0);
    for (let i = 0; i < n; i++) {
        const sx = x + r() * w, sy = y + r() * h, len = w * (0.12 + 0.3 * r());
        ctx.strokeStyle = r() > 0.5 ? light : dark;
        ctx.lineWidth = Math.max(1, h * (0.015 + 0.05 * r()));
        ctx.beginPath();
        ctx.moveTo(sx, sy);
        ctx.quadraticCurveTo(sx + dx * len / 2, sy + dy * len / 2 + h * 0.03 * (r() - 0.5), sx + dx * len, sy + dy * len);
        ctx.stroke();
    }
}
// one painted blob: flat colour, strokes, no outline
function dab(ctx, cx, cy, rx, ry, seed, color, n, rot, amp) {
    ctx.save();
    blob(ctx, cx, cy, rx, ry, seed, amp, rot);
    ctx.fillStyle = color;
    ctx.fill();
    strokes(ctx, cx - rx, cy - ry, rx * 2, ry * 2, seed, "rgba(255,255,255,0.20)", "rgba(120,80,130,0.045)", n === undefined ? 14 : n, rot || 0);
    ctx.restore();
}
// a ring of overlapping brush strokes round (cx, cy) between r0 and r1: three loose passes, each a little off
// the last, with bare paper showing at the ends of the strokes
function ring(ctx, cx, cy, r0, r1, colors, seed, dry) {
    const r = rnd(seed), w = r1 - r0, mid = (r0 + r1) / 2;
    ctx.lineCap = "round";
    for (let i = 0; i < 26; i++) {
        const a = i / 26 * 2 * Math.PI * 3 + r() * 0.5, len = 0.7 + 0.9 * r();
        ctx.strokeStyle = String(colors[i % colors.length]);
        ctx.globalAlpha = 0.34 + 0.3 * r();
        ctx.lineWidth = w * (0.26 + 0.3 * r());
        const rad = mid + (r() - 0.5) * (w - ctx.lineWidth) * 0.9;
        ctx.beginPath(); ctx.arc(cx, cy, rad, a, a + len); ctx.stroke();
    }
    for (let i = 0; i < 44; i++) {                       // dry bristle marks
        const a = r() * 2 * Math.PI, rad = r0 + w * (0.12 + 0.76 * r());
        ctx.strokeStyle = r() > 0.3 ? dry || "#ffffff" : String(colors[0]);
        ctx.globalAlpha = 0.12 + 0.2 * r();
        ctx.lineWidth = Math.max(1, w * (0.015 + 0.03 * r()));
        ctx.beginPath(); ctx.arc(cx, cy, rad, a, a + 0.15 + 0.5 * r()); ctx.stroke();
    }
    ctx.globalAlpha = 1;
}
// a ridge of hills filled down to the bottom
function hill(ctx, w, h, base, amp, seed, color, n, sheen) {
    ctx.save();
    ctx.beginPath(); ctx.moveTo(0, h);
    for (let i = 0; i <= 80; i++) ctx.lineTo(i / 80 * w, ridge(i / 80, h, base, amp, seed));
    ctx.lineTo(w, h); ctx.closePath();
    ctx.fillStyle = color; ctx.fill();
    strokes(ctx, 0, h * (base - amp), w, h * (1 - base + amp), seed, "rgba(255,255,255," + (sheen === undefined ? 0.16 : sheen) + ")", "rgba(110,90,140,0.04)", n === undefined ? 46 : n, 0.08 * Math.sin(seed));
    ctx.restore();
}
function ridge(u, h, base, amp, seed) {
    return h * (base - amp * (0.6 * Math.sin(u * 5.1 + seed) + 0.4 * Math.sin(u * 9.7 + seed * 2.3)));
}
// a wide sky over quiet ridges in mist, all in washes of the preset's colour.
// o: { top, mid, low, light, ridges: [far … near], mist }
function landscape(ctx, w, h, o) {
    const g = ctx.createLinearGradient(0, 0, 0, h);
    g.addColorStop(0, o.top); g.addColorStop(0.45, o.mid); g.addColorStop(0.72, o.low);
    ctx.fillStyle = g; ctx.fillRect(0, 0, w, h);
    const r = rnd(5);
    ctx.lineCap = "round";
    for (let i = 0; i < 90; i++) {                       // the sky: long dry strokes, fainter toward the top
        const y = (0.04 + 0.6 * r()) * h, x = (r() * 1.2 - 0.2) * w, len = w * (0.12 + 0.34 * r());
        ctx.strokeStyle = r() > 0.4 ? o.dry || "#ffffff" : o.light;
        ctx.globalAlpha = 0.05 + 0.13 * r() * (0.4 + y / h);
        ctx.lineWidth = h * (0.004 + 0.022 * r());
        ctx.beginPath(); ctx.moveTo(x, y); ctx.quadraticCurveTo(x + len / 2, y - h * 0.012, x + len, y + h * 0.004); ctx.stroke();
    }
    ctx.globalAlpha = 1;
    const n = o.ridges.length;
    for (let i = 0; i < n; i++) {
        const base = 0.62 + i * 0.092, amp = 0.05 - i * 0.006;
        hill(ctx, w, h, base, amp, 1.3 + i * 2.1, o.ridges[i], 26, o.sheen);
        if (i === n - 1) break;
        const m = ctx.createLinearGradient(0, h * (base + 0.01), 0, h * (base + 0.15));      // mist pooling before the next one
        m.addColorStop(0, String(o.mist0)); m.addColorStop(1, String(o.mist));
        ctx.save();
        ctx.beginPath(); ctx.moveTo(0, h);
        for (let k = 0; k <= 80; k++) ctx.lineTo(k / 80 * w, ridge(k / 80, h, base, amp, 1.3 + i * 2.1));
        ctx.lineTo(w, h); ctx.closePath(); ctx.clip();
        ctx.fillStyle = m; ctx.fillRect(0, 0, w, h);
        ctx.restore();
    }
}
