// WINTER: snowballs and snowmen on one screen's snowbank (hosted by SnowOverlay), all driven by the
// cursor sweeping (the mouse brush; no clicks, the overlay stays click-through):
//   rolling    sweeping along the bank one way for ~150 px scoops up a ball that rolls on in that
//              direction, growing as it takes snow out of the bank (up to ~60 px across at 1440p);
//              friction stops it once the push stops; the screen's edges stop it.
//   pushing    sweeping into a ball (or a stack of two) from one side pushes it along.
//   stacking   a single ball pushed into one at least 20 % bigger goes on top; three in decreasing
//              size make a snowman (face, stick arms and the skin's hat: SnowmanDeco). Pushing hard
//              into a snowman knocks its head off.
//   limits     4 loose balls and 2 snowmen a screen; past that, new rolls don't start.
// Kept per monitor (Roles.keyOf, positions as fractions) through Season.persist, so they come back after
// a HUD restart; they melt with the bank when the season is turned off; `season clear` removes them.
// Cost: a ball at rest is a static picture; the physics runs on the Season clock only while something
// moves.
import QtQuick
import Quickshell
import "../.."

Item {
    id: sb
    property string screenName: ""
    property var bank: null              // SnowBank
    property bool live: true
    anchors.fill: parent

    readonly property real k: height / 1440                 // scale: 1 at 1440p
    readonly property real rMax: 30 * k
    readonly property real rStart: 7 * k
    readonly property real rollStart: 150 * k
    readonly property int maxLoose: 4
    readonly property int maxSnowmen: 2
    readonly property color snow: Season.color("snow", "#f4f8ff")
    readonly property color shade: Season.color("shade", "#b9c9e2")
    readonly property string hat: String(Season.look.hat || "plain")
    readonly property var scr: Quickshell.screens.find(s => s.name === sb.screenName) || null
    readonly property string saveKey: scr ? "balls:" + Roles.keyOf(scr) : ""

    // { x, v, angle, rs: [base, middle, head], snowman, pushT, item }
    property var stacks: []
    readonly property Component ballComp: Qt.createComponent(Qt.resolvedUrl("SnowBall.qml"))
    readonly property Component decoComp: Qt.createComponent(Qt.resolvedUrl("SnowmanDeco.qml"))
    Component { id: stackComp; Item { property var balls: []; property var deco: null } }

    function looseCount() { let n = 0; for (const st of sb.stacks) if (!st.snowman) n += st.rs.length; return n; }
    function snowmenCount() { return sb.stacks.filter(st => st.snowman).length; }
    function groundAt(x, r) { return sb.height - Math.max(0, (sb.bank ? sb.bank.levelAt(x) : 0) - r * 0.35); }
    function centres(st) {
        const ys = [], r = st.rs;
        let y = sb.groundAt(st.x, r[0]) - r[0];
        for (let i = 0; i < r.length; i++) {
            if (i > 0) y -= (r[i - 1] + r[i]) * 0.85;             // each sits a little into the one below
            ys.push(y);
        }
        return ys;
    }
    function topOf(st) { const ys = sb.centres(st); return ys[ys.length - 1] - st.rs[st.rs.length - 1]; }

    // ── pictures ──
    function make(st) {
        st.item = stackComp.createObject(sb);
        sb.refit(st);
    }
    function refit(st) {
        const it = st.item;
        while (it.balls.length > st.rs.length) it.balls.pop().destroy();
        while (it.balls.length < st.rs.length) it.balls.push(sb.ballComp.createObject(it, { snow: sb.snow, shade: sb.shade }));
        if (st.snowman && !it.deco) it.deco = sb.decoComp.createObject(it, { hat: Qt.binding(() => sb.hat) });
        if (!st.snowman && it.deco) { it.deco.destroy(); it.deco = null; }
        sb.place(st);
        if (it.deco) it.deco.requestPaint();
    }
    function place(st) {
        const ys = sb.centres(st), it = st.item;
        for (let i = 0; i < st.rs.length; i++) {
            const b = it.balls[i];
            b.cx = st.x; b.cy = ys[i]; b.r = st.rs[i];
            b.angle = i === 0 ? st.angle : st.angle * 0.15;        // stacked balls barely turn
        }
        if (it.deco) {
            const r1 = st.rs[1], w = r1 * 6 + 20, top = ys[2] - st.rs[2] * 3.4, bottom = ys[1] + r1;
            it.deco.x = st.x - w / 2; it.deco.y = top;
            it.deco.width = w; it.deco.height = bottom - top;
            const ny = ys.map(y => y - top), nr = st.rs.slice();
            if (JSON.stringify(it.deco.rs) !== JSON.stringify(nr) || it.deco.cx !== w / 2 || JSON.stringify(it.deco.ys) !== JSON.stringify(ny)) {
                it.deco.cx = w / 2; it.deco.ys = ny; it.deco.rs = nr;
            }
        }
    }
    function remove(st) {
        if (st.item) st.item.destroy();
        sb.stacks = sb.stacks.filter(s => s !== st);
    }
    function add(x, rs, snowman, v, angle) {
        const st = { x: x, v: v || 0, angle: angle || 0, rs: rs, snowman: !!snowman, pushT: 0, item: null };
        sb.stacks = sb.stacks.concat([st]);
        sb.make(st);
        return st;
    }

    // ── the cursor (from SnowOverlay.brushAt): true when it's busy with a ball (the bank isn't brushed then) ──
    property real travel: 0
    property int travelDir: 0
    property real lastX: NaN
    property real prevX: NaN
    property real vs: 0
    function cursor(x, y, vx, sweeping) {
        const key = "balls:" + sb.screenName;
        const near = sb.stacks.some(st => Math.abs(x - st.x) < st.rs[0] + 40 * sb.k && y > sb.topOf(st) - 40 * sb.k);
        SeasonCursor.setHot(key, near);
        const px = isNaN(sb.prevX) ? x : sb.prevX;
        sb.prevX = x;
        // the sampled speed jitters with the poll's timing: push with a smoothed one, a little under the
        // cursor's, so the cursor stays just behind the ball and keeps pushing it
        sb.vs = Math.sign(vx) === Math.sign(sb.vs) ? 0.5 * sb.vs + 0.5 * vx : vx;
        vx = sb.vs;
        if (!sweeping || !sb.live) { sb.travel = 0; sb.lastX = NaN; return false; }
        const now = Date.now();
        for (const st of sb.stacks) {
            const r = st.rs[0];
            // touched: close to it, or the path since the last sample (~30 px at 20 Hz) went through it
            const crossed = (px - st.x) * (x - st.x) <= 0 && Math.abs(x - px) > 0;
            if ((Math.abs(x - st.x) > r + 6 * sb.k && !crossed) || y < sb.topOf(st) - 4 || y > sb.height) continue;
            const dir = crossed ? Math.sign(x - px) : (Math.sign(st.x - x) || Math.sign(vx));
            if (st.snowman) {
                if (Math.abs(vx) > 600 && Math.sign(vx) === dir) sb.knock(st, vx);
                return true;
            }
            if (Math.sign(vx) === dir && Math.abs(vx) > 30) {
                st.v = Math.max(-1400, Math.min(1400, vx * 0.8));
                st.pushT = now;
                st.x = dir > 0 ? Math.max(st.x, x + r + 1) : Math.min(st.x, x - r - 1);
                sb.wake();
            }
            return true;
        }
        // rolling one: one direction along the bank for rollStart px
        const inBank = sb.bank && y > sb.height - sb.bank.levelAt(x) - 6 * sb.k;
        if (!inBank) { sb.travel = 0; sb.lastX = NaN; return false; }
        const d = Math.sign(vx);
        if (d !== sb.travelDir) { sb.travel = 0; sb.travelDir = d; }
        // chasing a ball that's rolling just ahead isn't rolling up a new one
        if (sb.stacks.some(st => st.v !== 0 && (st.x - x) * d > 0 && Math.abs(st.x - x) < 200 * sb.k)) { sb.travel = 0; sb.lastX = x; return false; }
        if (!isNaN(sb.lastX)) sb.travel += Math.abs(x - sb.lastX);
        sb.lastX = x;
        if (sb.travel >= sb.rollStart && d !== 0 && sb.looseCount() < sb.maxLoose && sb.bank.levelAt(x) > 4 * sb.k) {
            sb.travel = 0;
            const st = sb.add(Math.max(sb.rStart, Math.min(sb.width - sb.rStart, x + d * (sb.rStart + 2))), [sb.rStart], false, vx * 0.8, 0);
            st.pushT = now;
            sb.bank.scoop(x - sb.rStart, x + sb.rStart, sb.rStart);
            sb.wake();
            return true;
        }
        return false;
    }
    function knock(st, v) {
        const head = st.rs.pop();
        st.snowman = false;
        sb.refit(st);
        const s = Math.sign(v) || 1;
        const nx = Math.max(head, Math.min(sb.width - head, st.x + s * (st.rs[0] + head + 2)));
        const h = sb.add(nx, [head], false, v * 0.4, 0);
        h.pushT = 0;
        sb.wake();
    }

    // ── physics, on the Season clock, only while something moves ──
    property bool moving: false
    property real lastT: 0
    function wake() {
        if (sb.moving) return;
        sb.moving = true;
        sb.lastT = Season.t;
        Season.hold();
    }
    function sleep() {
        if (!sb.moving) return;
        sb.moving = false;
        Season.release();
        sb.save();
    }
    Connections {
        target: Season
        enabled: sb.moving
        function onTChanged() {
            const dt = Math.max(0, Math.min(0.05, Season.t - sb.lastT));
            sb.lastT = Season.t;
            if (dt > 0) sb.step(dt);
        }
    }
    onLiveChanged: if (!live) { for (const st of sb.stacks) st.v = 0; sb.sleep(); }
    Component.onDestruction: { if (sb.moving) Season.release(); SeasonCursor.setHot("balls:" + sb.screenName, false); }

    function step(dt) {
        const now = Date.now();
        let any = false;
        for (const st of sb.stacks.slice()) {
            if (st.snowman || st.v === 0) continue;
            if (now - st.pushT > 150) st.v *= Math.exp(-2.6 * dt);              // friction once the push stops
            if (Math.abs(st.v) < 8 * sb.k) { st.v = 0; sb.place(st); continue; }
            any = true;
            const r = st.rs[0];
            let x1 = st.x + st.v * dt;
            if (x1 < r) { x1 = r; st.v = 0; }
            if (x1 > sb.width - r) { x1 = sb.width - r; st.v = 0; }
            // a single ball grows as it rolls: the snow under its path, by area
            if (st.rs.length === 1 && r < sb.rMax && sb.bank) {
                const area = sb.bank.scoop(st.x, x1, Math.min(3 * sb.k, r * 0.15));
                if (area > 0) st.rs[0] = Math.min(sb.rMax, Math.sqrt(r * r + area / Math.PI));
            }
            st.angle += (x1 - st.x) / st.rs[0] * 57.2958;
            st.x = x1;
            sb.collide(st);
            if (sb.stacks.indexOf(st) >= 0) sb.place(st);
        }
        if (!any) sb.sleep();
    }
    function collide(a) {
        for (const b of sb.stacks) {
            if (b === a) continue;
            const ra = a.rs[0], rb = b.rs[0], gap = Math.abs(a.x - b.x) - (ra + rb) + 1;
            if (gap >= 0) continue;
            const s = Math.sign(b.x - a.x) || 1;
            if (Math.sign(a.v) !== s) continue;                                   // moving away
            const top = b.rs[b.rs.length - 1];
            const canStack = a.rs.length === 1 && !b.snowman && b.rs.length < 3 && top >= 1.2 * a.rs[0]
                          && !(b.rs.length === 2 && sb.snowmenCount() >= sb.maxSnowmen);
            if (canStack) {
                b.rs.push(a.rs[0]);
                if (b.rs.length === 3) b.snowman = true;
                b.v = 0;
                sb.remove(a);
                sb.refit(b);
                return;
            }
            if (b.snowman) {
                if (Math.abs(a.v) > 500) sb.knock(b, a.v);
                a.v = -a.v * 0.25;
            } else {
                b.v = a.v * 0.7; b.pushT = 0;
                a.v *= 0.3;
            }
            a.x = b.x - s * (ra + rb);
            return;
        }
    }

    // ── melting (the season turned off), from SnowOverlay's tick: returns what's left (px of radius) ──
    function meltTick(dt) {
        let left = 0;
        for (const st of sb.stacks.slice()) {
            st.rs = st.rs.map(r => r * Math.pow(0.82, dt / 5) - 0.4 * sb.k * dt / 5);
            while (st.rs.length && st.rs[st.rs.length - 1] < 2 * sb.k) st.rs.pop();
            if (!st.rs.length) { sb.remove(st); continue; }
            if (st.rs.length < 3) st.snowman = false;
            sb.refit(st);
            for (const r of st.rs) left += r;
        }
        sb.save();
        return left;
    }

    // ── kept across HUD restarts, per monitor ──
    function save() {
        if (!sb.saveKey || Season.melting) return;
        const W = Math.max(1, sb.width), H = Math.max(1, sb.height);
        Season.persist(sb.saveKey, sb.stacks.length ? sb.stacks.map(st => ({ fx: st.x / W, rs: st.rs.map(r => r / H), snowman: st.snowman, angle: Math.round(st.angle) })) : null);
    }
    function load() {
        const d = sb.saveKey ? Season.persisted(sb.saveKey) : null;
        if (!Array.isArray(d) || sb.stacks.length || sb.width <= 0) return;
        for (const s of d) {
            const rs = (s.rs || []).map(f => Math.min(sb.rMax, f * sb.height)).filter(r => r > 1).slice(0, 3);
            if (rs.length) sb.add(Math.max(rs[0], Math.min(sb.width - rs[0], (Number(s.fx) || 0) * sb.width)), rs, s.snowman && rs.length === 3, 0, s.angle || 0);
        }
    }
    Timer { id: loadLater; interval: 300; onTriggered: sb.load() }
    onSaveKeyChanged: loadLater.restart()
    Component.onCompleted: loadLater.restart()
    // the bank settles under a ball after a restart: put them back on it once it's there
    Connections {
        target: sb.bank
        function onPeakChanged() { if (!sb.moving) for (const st of sb.stacks) sb.place(st); }
    }

    Connections {
        target: Season
        function onClearRequested() { for (const st of sb.stacks.slice()) sb.remove(st); sb.sleep(); }
        // test: two snowmen and four balls on this screen
        function onStageRequested() {
            for (const st of sb.stacks.slice()) sb.remove(st);
            const R = sb.rMax;
            sb.add(sb.width * 0.25, [R, R * 0.74, R * 0.52], true, 0, 0);
            sb.add(sb.width * 0.72, [R * 0.9, R * 0.66, R * 0.46], true, 0, 0);
            [0.08, 0.42, 0.55, 0.92].forEach((f, i) => sb.add(sb.width * f, [R * (0.45 + 0.15 * i)], false, 0, i * 40));
            sb.save();
        }
    }
}
