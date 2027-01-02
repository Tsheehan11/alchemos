.pragma library
// The cursor trail's outline: pts (newest first) → a closed polygon [{ x, y }], `width` wide at the cursor and
// tapering to nothing at the tail. The corners are rounded off first (Chaikin), so a fast turn stays a curve.
function smooth(pts) {
    let p = pts;
    for (let n = 0; n < 2 && p.length > 2; n++) {
        const q = [p[0]];
        for (let i = 0; i < p.length - 1; i++) {
            const a = p[i], b = p[i + 1];
            q.push({ x: a.x * 0.75 + b.x * 0.25, y: a.y * 0.75 + b.y * 0.25 }, { x: a.x * 0.25 + b.x * 0.75, y: a.y * 0.25 + b.y * 0.75 });
        }
        q.push(p[p.length - 1]);
        p = q;
    }
    return p;
}
function outline(pts, width) {
    const p = smooth(pts.filter((q, i) => i === 0 || Math.hypot(q.x - pts[i - 1].x, q.y - pts[i - 1].y) > 0.5));
    if (p.length < 2) return [];
    const left = [], right = [];
    for (let i = 0; i < p.length; i++) {
        const a = p[Math.max(0, i - 1)], b = p[Math.min(p.length - 1, i + 1)];
        const dx = b.x - a.x, dy = b.y - a.y, len = Math.hypot(dx, dy) || 1;
        const t = i / (p.length - 1), w = width / 2 * Math.min(1, t * 6 + 0.35) * (1 - t);
        left.push({ x: p[i].x - dy / len * w, y: p[i].y + dx / len * w });
        right.push({ x: p[i].x + dy / len * w, y: p[i].y - dx / len * w });
    }
    return left.concat(right.reverse());
}
