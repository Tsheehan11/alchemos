// WINTER: snowballs and snowmen on one screen's snowbank (hosted by SnowOverlay), all driven by the
// cursor sweeping (the mouse brush; no clicks, the overlay stays click-through):
//   rolling    sweeping along the bank one way for ~150 px scoops up a ball that rolls on in that
//              direction, growing as it takes snow out of the bank (up to ~60 px across at 1440p);
//              friction stops it once the push stops; the screen's edges stop it.
//   pushing    sweeping into a ball (or a stack of two) from one side pushes it along.
//   stacking   a single ball pushed into one at least 20 % bigger goes on top; three in decreasing
//              size make a snowman (face, stick arms and the skin's hat: SnowmanDeco). Pushing hard
//              into a snowman knocks its head off.
//   smashing   a fast sweep (over smashSpeed, 2× SeasonCursor's sweep speed) straight through a ball breaks
//              it into snow that falls into the bank (Season.spill: the burst cap applies); through a
//              snowman or a stack it breaks the top piece (hat + head first), one piece a sweep.
//   limits     4 loose balls and 2 snowmen a screen; past that, new rolls don't start.
//   melting    a loose ball (or stack of two) left alone shrinks and melts away over ballLife (15 min;
//              pushing it starts that again; Settings → SEASONS → Ball melt). A snowman melts over
//              snowmanLife (Settings → Snowman lifetime: 1 / 4 / 12 h or until cleared): its hat tilts and
//              slides, the head sinks and the body sags, then a puddle that fades. The clock runs while the
//              season is live (not while paused) and the look changes once every ageMs (30 s): a static
//              picture in between.
//   clearing   `season clear` (Season.clearSnow: Settings, the control center, Orrin) collapses them all
//              in ~1.2 s, on every screen.
// Kept per monitor (Roles.keyOf, positions as fractions, melt progress) through Season.persist, so they come
// back after a HUD restart as they were; they melt with the bank when the season is turned off.
// Cost: a ball at rest is a static picture; the physics runs on the Season clock only while something
// moves; melting is one update every 30 s (GPU transforms, a snowman's face repainted once).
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
    // smashing: a sweep this fast straight through a ball breaks it
    readonly property real smashSpeed: 2 * (Number(SeasonCursor.sweepSpeed) || 150)
    // melting (settable: the tests set their own): seconds a loose ball lasts untouched (0 = never melts),
    // a snowman's lifetime (0 = until cleared); the look changes once every ageMs
    property real ballLife: Theme.cfg.seasonBallMelt === false ? 0 : 900
    property real snowmanLife: { const h = Theme.cfg.seasonSnowmanHours; return (h === undefined || h === null ? 4 : Math.max(0, Number(h) || 0)) * 3600; }
    readonly property int ageMs: 30000

    // { x, v, angle, rs: [base, middle, head], snowman, pushT, item,
    //   melt (a snowman's progress 0..1), idle (s untouched, loose), rs0 (radii when last touched, loose), smashT }
    property var stacks: []
    readonly property Component ballComp: Qt.createComponent(Qt.resolvedUrl("SnowBall.qml"))
    readonly property Component decoComp: Qt.createComponent(Qt.resolvedUrl("SnowmanDeco.qml"))
    // one stack's pictures; collapse() is the clear: it sags into the bank and fades (~1.2 s), then goes
    Component {
        id: stackComp
        Item {
            id: stk
            property var balls: []
            property var deco: null
            property alias puddle: pud
            property real gone: 0
            property real ox: 0
            property real oy: 0
            transform: Scale { origin.x: stk.ox; origin.y: stk.oy; xScale: 1 + 0.5 * stk.gone; yScale: 1 - 0.92 * stk.gone }
            opacity: 1 - stk.gone * stk.gone
            function collapse(x, y) { stk.ox = x; stk.oy = y; fade.start(); }
            NumberAnimation { id: fade; target: stk; property: "gone"; to: 1; duration: 1200; easing.type: Easing.InQuad; onFinished: stk.destroy() }
            Rectangle { id: pud; visible: false; radius: height / 2 }       // a melted snowman's puddle
        }
    }

    function looseCount() { let n = 0; for (const st of sb.stacks) if (!st.snowman) n += st.rs.length; return n; }
    function snowmenCount() { return sb.stacks.filter(st => st.snowman).length; }
    function groundAt(x, r) { return sb.height - Math.max(0, (sb.bank ? sb.bank.levelAt(x) : 0) - r * 0.35); }
    // how far melted a stack looks: tilt (the hat), sink (the head into the body), sag (0..1: balls flatten),
    // shrink (radius factor), puddle (0..1: the last stage, a puddle fading)
    function meltOf(st) {
        const ramp = (p, a, b) => Math.max(0, Math.min(1, (p - a) / (b - a)));
        if (st.snowman) {
            const p = st.melt || 0, b = ramp(p, 0.4, 0.85);
            return { tilt: ramp(p, 0.15, 0.5), sink: b, sag: b, shrink: 1 - 0.3 * b, puddle: ramp(p, 0.85, 1) };
        }
        const p = sb.ballLife > 0 ? Math.min(1, (st.idle || 0) / sb.ballLife) : 0;
        return { tilt: 0, sink: 0, sag: 0.5 * p, shrink: 1, puddle: 0 };
    }
    // a ball's flattening (its height is r × (1 - squash)): the body sags, the head hardly
    function squashOf(st, m, i) { return m.sag * (st.snowman && i === 2 ? 0.1 : 0.4); }
    function radii(st, m) { return st.rs.map(r => r * m.shrink); }
    function centres(st) {
        const m = sb.meltOf(st), ys = [], r = sb.radii(st, m);
        const rv = r.map((v, i) => v * (1 - sb.squashOf(st, m, i)));
        let y = sb.groundAt(st.x, r[0]) - rv[0];
        for (let i = 0; i < r.length; i++) {
            // each sits a little into the one below; a melting snowman's head sinks in further
            if (i > 0) y -= (rv[i - 1] + rv[i]) * (st.snowman && i === 2 ? 0.85 - 0.3 * m.sink : 0.85);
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
        const m = sb.meltOf(st), ys = sb.centres(st), rs = sb.radii(st, m), it = st.item;
        const pooled = m.puddle > 0;
        for (let i = 0; i < st.rs.length; i++) {
            const b = it.balls[i];
            b.cx = st.x; b.cy = ys[i]; b.r = rs[i];
            b.squash = sb.squashOf(st, m, i);
            b.visible = !pooled;
            b.angle = i === 0 ? st.angle : st.angle * 0.15;        // stacked balls barely turn
        }
        // the last stage: a puddle where it stood, fading
        const pud = it.puddle;
        pud.visible = pooled;
        if (pooled) {
            const w = st.rs[0] * 2.4, h = Math.max(3, st.rs[0] * 0.28);
            pud.width = w; pud.height = h;
            pud.x = st.x - w / 2; pud.y = sb.groundAt(st.x, st.rs[0]) - h * 0.7;
            pud.color = Qt.rgba((sb.snow.r + sb.shade.r) / 2, (sb.snow.g + sb.shade.g) / 2, (sb.snow.b + sb.shade.b) / 2, 1);
            pud.opacity = 0.8 * (1 - m.puddle);
        }
        if (it.deco) {
            it.deco.visible = !pooled;
            const r1 = rs[1], w = r1 * 6 + 20, top = ys[2] - rs[2] * 3.4, bottom = ys[1] + r1;
            it.deco.x = st.x - w / 2; it.deco.y = top;
            it.deco.width = w; it.deco.height = bottom - top;
            const ny = ys.map(y => y - top), nr = rs.slice();
            if (JSON.stringify(it.deco.rs) !== JSON.stringify(nr) || it.deco.cx !== w / 2 || JSON.stringify(it.deco.ys) !== JSON.stringify(ny)) {
                it.deco.cx = w / 2; it.deco.ys = ny; it.deco.rs = nr;
            }
            it.deco.tilt = m.tilt;
        }
    }
    // pushed, rolled or stacked: a loose one's melt starts again from its size now
    function touch(st) { st.idle = 0; st.rs0 = st.rs.slice(); }
    function remove(st) {
        if (st.item) st.item.destroy();
        sb.stacks = sb.stacks.filter(s => s !== st);
    }
    function add(x, rs, snowman, v, angle) {
        const st = { x: x, v: v || 0, angle: angle || 0, rs: rs, snowman: !!snowman, pushT: 0, item: null,
                     melt: 0, idle: 0, rs0: rs.slice(), smashT: 0 };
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
        const raw = vx;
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
            // a fast sweep straight through (from outside it to past its middle in one reading): it breaks
            if (crossed && Math.abs(raw) > sb.smashSpeed && Math.sign(raw) === dir && Math.abs(px - st.x) >= st.rs[0] * 0.9) {
                if (now - st.smashT > 350) sb.smash(st, raw);
                return true;
            }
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
    // the top piece breaks into snow that falls into the bank (a snowman's head takes its hat with it)
    function smash(st, v) {
        const m = sb.meltOf(st), ys = sb.centres(st), i = st.rs.length - 1, r = st.rs[i] * m.shrink;
        Season.spill(sb.screenName, st.x - r, st.x + r, ys[i] - r * 0.3, r * 0.8, Math.max(-60, Math.min(60, v * 0.08)));
        if (st.rs.length === 1) { sb.remove(st); sb.save(); return; }
        st.rs = sb.radii(st, m);
        st.rs.pop();
        st.snowman = false;
        st.melt = 0;
        st.smashT = Date.now();
        sb.touch(st);
        sb.refit(st);
        sb.stacks = sb.stacks.slice();          // say it changed (status)
        sb.save();
    }
    function knock(st, v) {
        st.rs = sb.radii(st, sb.meltOf(st));     // a melting snowman's balls keep the size they have
        const head = st.rs.pop();
        st.snowman = false;
        st.melt = 0;
        sb.touch(st);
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
            sb.touch(st);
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
                if (b.rs.length === 3) { b.snowman = true; b.melt = 0; }
                b.v = 0;
                sb.touch(b);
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

    // ── melting while the season is on: one step every ageMs while it's live and there's something to melt ──
    function ageTick(dt) {
        if (Season.melting) return;
        let changed = false;
        for (const st of sb.stacks.slice()) {
            if (st.snowman) {
                if (sb.snowmanLife <= 0) continue;                     // until cleared
                st.melt = Math.min(1, (st.melt || 0) + dt / sb.snowmanLife);
            } else {
                if (sb.ballLife <= 0) continue;
                if (st.v !== 0) { sb.touch(st); continue; }
                st.idle = (st.idle || 0) + dt;
                const p = Math.min(1, st.idle / sb.ballLife);
                st.rs = st.rs0.map(r => r * (1 - 0.8 * p));               // down to a fifth, then gone
            }
            changed = true;
            if ((st.snowman ? st.melt : st.idle / sb.ballLife) >= 1) sb.remove(st);
            else sb.place(st);
        }
        if (changed) sb.save();
    }
    Timer {
        interval: sb.ageMs; repeat: true
        running: sb.live && !Season.melting && sb.stacks.length > 0 && (sb.ballLife > 0 || sb.snowmanLife > 0)
        onTriggered: sb.ageTick(sb.ageMs / 1000)
    }

    // ── clearing (Season.clearSnow): every stack collapses into the bank (~1.2 s), on every screen ──
    function clearAll() {
        for (const st of sb.stacks) {
            if (!st.item) continue;
            if (sb.live && Season.animated) st.item.collapse(st.x, sb.groundAt(st.x, st.rs[0]));
            else st.item.destroy();
        }
        sb.stacks = [];
        sb.sleep();
        sb.save();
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
        const fr = v => Math.round(v / H * 1e5) / 1e5;
        Season.persist(sb.saveKey, sb.stacks.length ? sb.stacks.map(st => ({ fx: st.x / W, rs: st.rs.map(fr), snowman: st.snowman, angle: Math.round(st.angle),
                                                                            melt: Math.round((st.melt || 0) * 1e4) / 1e4, idle: Math.round(st.idle || 0),
                                                                            rs0: (st.rs0 || st.rs).map(fr) })) : null);
    }
    function load() {
        const d = sb.saveKey ? Season.persisted(sb.saveKey) : null;
        if (!Array.isArray(d) || sb.stacks.length || sb.width <= 0) return;
        for (const s of d) {
            const rs = (s.rs || []).map(f => Math.min(sb.rMax, f * sb.height)).filter(r => r > 1).slice(0, 3);
            if (!rs.length) continue;
            const st = sb.add(Math.max(rs[0], Math.min(sb.width - rs[0], (Number(s.fx) || 0) * sb.width)), rs, s.snowman && rs.length === 3, 0, s.angle || 0);
            st.melt = Math.max(0, Math.min(1, Number(s.melt) || 0));
            st.idle = Math.max(0, Number(s.idle) || 0);
            const r0 = Array.isArray(s.rs0) ? s.rs0.map(f => Math.min(sb.rMax, f * sb.height)) : [];
            if (r0.length === rs.length) st.rs0 = r0;
            sb.place(st);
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
        function onClearRequested() { sb.clearAll(); }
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
