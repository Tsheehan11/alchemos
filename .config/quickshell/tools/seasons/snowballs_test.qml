// Snowball logic, offscreen (tools/seasons/test_snowballs.sh runs it in a temp copy of the HUD with the
// skin check's mocks, WINTER forced on, persistence in memory). Prints PASS / FAIL lines and SBTEST ALL PASS.
import QtQuick
import Quickshell
ShellRoot {
    id: root
    function sum(b) { return JSON.stringify(b.stacks.map(t => ({ x: Math.round(t.x), rs: t.rs.map(r => Math.round(r * 10) / 10), man: t.snowman }))); }
    function run(b, n) { b.wake(); for (let i = 0; i < n; i++) b.step(0.02); }
    property bool ok: true
    function check(b, name, cond) { console.log((cond ? "PASS " : "FAIL ") + name + "  " + root.sum(b)); if (!cond) root.ok = false; }
    Item {
        width: 1600; height: 1000
        Loader { id: l1; anchors.fill: parent; source: "seasons/winter/SnowGround.qml"; onLoaded: { item.screenName = "DP-1"; item.live = true; } }
    }
    Timer {
        interval: 600; running: true
        onTriggered: {
            const b = l1.item.balls;
            b.add(800, [20], false, 0, 0);
            const s1 = b.add(600, [12], false, 400, 0); s1.pushT = Date.now();
            root.run(b, 60);
            root.check(b, "a small ball rolled into one 20 % bigger goes on top", b.stacks.length === 1 && b.stacks[0].rs.length === 2 && !b.stacks[0].snowman);
            const s2 = b.add(1000, [8], false, -400, 0); s2.pushT = Date.now();
            root.run(b, 60);
            root.check(b, "three in decreasing size: a snowman with its face and hat", b.stacks.length === 1 && b.stacks[0].snowman && b.snowmenCount() === 1 && !!b.stacks[0].item.deco);
            const s3 = b.add(300, [19], false, 300, 0); s3.pushT = Date.now();
            b.add(500, [20], false, 0, 0);
            root.run(b, 80);
            root.check(b, "less than 20 % bigger: shoved, not stacked", b.stacks.filter(t => !t.snowman).length === 2 && b.stacks.every(t => t.snowman || t.rs.length === 1));
            const man = b.stacks.find(t => t.snowman);
            const s4 = b.add(man.x + 200, [10], false, -900, 0); s4.pushT = Date.now();
            root.run(b, 40);
            root.check(b, "a ball rolled hard into the snowman knocks its head off", b.snowmenCount() === 0 && man.rs.length === 2 && !man.item.deco);
            const head = b.stacks.find(t => t !== man && t.rs.length === 1 && Math.round(t.rs[0]) === 8);
            head.x = man.x + 150; head.v = -400; head.pushT = Date.now();
            for (const t of b.stacks.slice()) if (t !== man && t !== head && t.x > man.x) b.remove(t);
            root.run(b, 60);
            root.check(b, "the head rolled back on: a snowman again", b.snowmenCount() === 1);
            const top = b.topOf(man);
            b.cursor(man.x + man.rs[0] + 40, top + 20, -900, true);
            b.cursor(man.x + 5, top + 20, -900, true);
            root.check(b, "a hard cursor push knocks its head off", b.snowmenCount() === 0);
            const before = b.stacks.length, loose = b.looseCount();
            l1.item.bank.ensure(); for (let i = 0; i < l1.item.bank.levels.length; i++) l1.item.bank.levels[i] = 30;
            let x = 100;
            for (let i = 0; i < 12; i++) { b.cursor(x, 990, 600, true); x += 30; }
            root.check(b, "no new roll past " + b.maxLoose + " loose balls", b.stacks.length === before || loose < b.maxLoose);
            Season.clearRequested();
            root.check(b, "season clear removes them all", b.stacks.length === 0);
            let n = 0;
            x = 200;
            for (let i = 0; i < 12; i++) { b.cursor(x, 990, 600, true); x += 30; if (b.stacks.length) { n = b.stacks.length; break; } }
            root.check(b, "sweeping ~150 px along the bank rolls one ball", n === 1);
            Season.clearRequested();
            Season.stageRequested();
            later.men = b.snowmenCount(); later.loose = b.looseCount();
            l1.active = false;
            l1.active = true;
            later.start();
        }
    }
    Timer {
        id: later; interval: 800
        property int men: 0; property int loose: 0
        onTriggered: {
            const b = l1.item.balls;
            root.check(b, "2 snowmen and 4 balls come back on a re-created ground (a HUD restart)",
                       men === 2 && loose === 4 && b.snowmenCount() === 2 && b.looseCount() === 4 && b.stacks.filter(t => t.snowman).every(t => !!t.item.deco));
            meltPhase.start();
        }
    }
    property int spills: 0
    Connections { target: Season; function onSpill() { root.spills++; } }
    // a sweep from x0 to x1 at height y, speed px/s (two cursor readings)
    function sweep(b, x0, x1, y, speed) { b.cursor(x0, y, speed, true); b.cursor(x1, y, speed, true); }
    // melting, smashing, clearing
    Timer {
        id: meltPhase; interval: 100
        onTriggered: {
            let b = l1.item.balls;
            Season.clearRequested();
            const one = b.add(300, [15], false, 0, 0);
            b.ageTick(b.ballLife / 2);
            root.check(b, "an untouched ball shrinks as it melts", b.stacks.length === 1 && Math.abs(one.rs[0] - 15 * 0.6) < 0.01 && one.item.balls[0].squash > 0);
            b.ageTick(b.ballLife / 2);
            root.check(b, "…and is gone after ballLife (" + b.ballLife + " s)", b.stacks.length === 0);
            const kept = b.add(300, [15], false, 0, 0);
            b.ageTick(b.ballLife * 0.6);
            kept.v = 300; kept.pushT = Date.now(); root.run(b, 20);
            b.ageTick(b.ballLife * 0.6);
            root.check(b, "a push starts its melt again", b.stacks.length === 1 && kept.rs[0] > 5);
            Season.clearRequested();
            const man = b.add(800, [20, 15, 10], true, 0, 0);
            const life = b.snowmanLife, gap0 = b.centres(man)[1] - b.centres(man)[2];
            b.ageTick(life * 0.3);
            root.check(b, "a melting snowman's hat tilts first (" + life / 3600 + " h lifetime)", man.item.deco.tilt > 0 && man.item.balls[0].squash === 0);
            b.ageTick(life * 0.35);
            const gap1 = b.centres(man)[1] - b.centres(man)[2];
            root.check(b, "…then its head sinks and its body sags", man.snowman && man.item.deco.tilt === 1 && man.item.balls[0].squash > 0 && gap1 < gap0);
            b.add(200, [10], false, 0, 0);
            b.ageTick(b.ballLife);
            later2.gap = b.centres(man)[1] - b.centres(man)[2]; later2.wasMelt = man.melt;
            l1.active = false;
            l1.active = true;
            later2.start();
        }
    }
    Timer {
        id: later2; interval: 800
        property real gap: 0
        property real wasMelt: 0
        onTriggered: {
            let b = l1.item.balls;
            const man = b.stacks.find(t => t.snowman);
            root.check(b, "melt progress comes back after a re-create; a melted ball doesn't", b.stacks.length === 1 && !!man && wasMelt > 0.65 && Math.abs(man.melt - wasMelt) < 0.001
                       && man.item.deco.tilt === 1 && Math.abs(b.centres(man)[1] - b.centres(man)[2] - gap) < 0.5);
            b.ageTick(b.snowmanLife * 0.25);
            root.check(b, "…then a puddle that fades", man.item.puddle.visible && man.item.puddle.opacity > 0 && man.item.puddle.opacity < 0.75
                       && !man.item.balls[0].visible && !man.item.deco.visible);
            b.ageTick(b.snowmanLife * 0.1);
            root.check(b, "…and it's gone at the end of its lifetime", b.stacks.length === 0);
            // UNTIL CLEARED (and Ball melt off)
            b.snowmanLife = 0; b.ballLife = 0;
            const keep = b.add(800, [24, 18, 12], true, 0, 0);
            b.add(300, [12], false, 0, 0);
            b.ageTick(1e7);
            root.check(b, "UNTIL CLEARED never melts (nor do balls with Ball melt off)", b.stacks.length === 2 && keep.melt === 0 && keep.item.deco.tilt === 0
                       && b.stacks[1].rs[0] === 12 && !b.stacks.some(t => t.item.balls.some(x => x.squash > 0)));
            Season.clearRequested();
            // smashing: a fast sweep straight through
            const y = (st) => b.topOf(st) + 6;
            const ball = b.add(800, [15], false, 0, 0);
            root.spills = 0;
            root.sweep(b, 700, 760, y(ball), 2 * b.smashSpeed);
            b.prevX = NaN;
            root.sweep(b, 760, 840, y(ball), 2 * b.smashSpeed);
            root.check(b, "a fast sweep straight through a ball smashes it (snow into the bank)", b.stacks.length === 0 && root.spills === 1);
            const slow = b.add(800, [15], false, 0, 0);
            b.prevX = NaN;
            root.sweep(b, 760, 840, y(slow), b.smashSpeed * 0.8);
            root.check(b, "a slower sweep through it pushes it on", b.stacks.length === 1 && root.spills === 1 && slow.v > 0);
            Season.clearRequested();
            const sm = b.add(800, [24, 18, 12], true, 0, 0);
            b.prevX = NaN;
            root.sweep(b, 740, 860, y(sm), 2 * b.smashSpeed);
            root.check(b, "a fast sweep through a snowman breaks the top piece (hat + head)", b.stacks.length === 1 && sm.rs.length === 2 && !sm.snowman && !sm.item.deco && root.spills === 2);
            b.prevX = NaN;
            root.sweep(b, 860, 740, y(sm), -2 * b.smashSpeed);
            root.check(b, "one piece a sweep (the same sweep can't take two)", sm.rs.length === 2);
            sm.smashT = 0;                                  // the next sweep, later
            b.prevX = NaN;
            root.sweep(b, 740, 860, y(sm), 2 * b.smashSpeed);
            root.check(b, "the next sweep breaks the next piece", sm.rs.length === 1 && root.spills === 3);
            // clear: they collapse, then they're gone
            b.add(400, [24, 18, 12], true, 0, 0);
            b.add(1200, [14], false, 0, 0);
            b.save();
            const its = b.stacks.map(t => t.item);
            Season.clearSnow();
            root.check(b, "clear removes them all at once and forgets them; their pictures melt", b.stacks.length === 0 && Season.persisted(b.saveKey) == null
                       && its.length === 3 && its.every(i => b.children.indexOf(i) >= 0 && i.opacity > 0));
            gone.start();
        }
    }
    Timer {
        id: gone; interval: 1500
        onTriggered: {
            const b = l1.item.balls;
            root.check(b, "…after a melt of at most 1.5 s", b.children.filter(c => c.gone !== undefined).length === 0);
            console.log("SBTEST " + (root.ok ? "ALL PASS" : "FAILURES"));
            Qt.quit();
        }
    }
}
