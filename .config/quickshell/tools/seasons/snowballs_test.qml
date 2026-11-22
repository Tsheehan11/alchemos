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
            console.log("SBTEST " + (root.ok ? "ALL PASS" : "FAILURES"));
            Qt.quit();
        }
    }
}
