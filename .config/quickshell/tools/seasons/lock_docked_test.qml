// Lock-screen snow is docked-only, offscreen (tools/seasons/test_lock_docked.sh runs it in a temp copy of the
// HUD with the skin check's mocks and HOME pointed at a temp dir, so the lock pictures land there). WINTER is
// forced on; Roles.docked (a plain property in the mock) is flipped by hand. Drives the real LockState,
// SkinScene and SecurityDoors (its own offscreen renders). Prints PASS / FAIL lines and LOCKTEST ALL PASS.
import QtQuick
import Quickshell
import Quickshell.Wayland
ShellRoot {
    id: root
    readonly property string out: Quickshell.env("LOCKTEST_OUT")
    readonly property var scr: Quickshell.screens[0]
    readonly property string name: scr ? scr.name : ""
    property bool ok: true
    function check(what, cond, info) { console.log((cond ? "PASS " : "FAIL ") + what + (info !== undefined ? "  " + info : "")); if (!cond) root.ok = false; }
    function plainPath() { return LockState.bgPath(root.name, false); }
    function seasonPath() { return LockState.bgPath(root.name, true); }

    // a 1×1 host window (skincheck's recipe): what's in it sits just outside, so nothing shows, but it can be grabbed
    PanelWindow {
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "locktest"
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        implicitWidth: 1; implicitHeight: 1
        mask: Region {}
        color: "transparent"
        Item {
            x: 1
            // the live doors' scene, as SecurityDoors has it (season follows LockState.seasonLock())
            SkinScene { id: live; width: 640; height: 400; doorP: 1; isMain: true }
            // the lock pictures, rendered offscreen by the real SecurityDoors (pinned to an Item, like skincheck)
            Loader { id: doors; active: false; sourceComponent: SecurityDoors { modelData: root.scr; width: 320; height: 200 } }
        }
    }
    function pics() { return doors.item.children.filter(c => c.season !== undefined && c.bgKey !== undefined); }
    function pic(season) { return root.pics().find(p => p.season === season); }
    function grab(file, next) { live.grabToImage(r => { r.saveToFile(root.out + "/" + file); next(); }); }

    property int step: 0
    property var steps: [
        // 1. laptop mode, season on: no snow on the doors, no season picture wanted, hyprlock gets the plain one
        [600, () => {
            Season.forced = true; Roles.docked = false;
            root.check("season on, undocked: LockState.seasonLock is false", LockState.seasonLock() === false);
            root.check("undocked: the door scene has no snow", live.seasonShown === false);
            root.grab("undocked.png", () => {});
            doors.active = true;
        }],
        [300, () => { Season.forced = false; }],
        [600, () => {
            root.check("season off: no snow", live.seasonShown === false);
            root.grab("off.png", () => { Season.forced = true; });
        }],
        // 2. the plain picture renders (2 s after things settle); no season picture in laptop mode
        [4500, () => {
            const p = root.pic(false), s = root.pic(true);
            root.check("two pictures per screen (plain, season)", !!p && !!s, root.pics().length);
            root.check("undocked: the plain picture is drawn, without a season tag", p.savedKey === p.bgKey && p.bgKey.indexOf("season:") < 0, p.savedKey);
            root.check("undocked: no season picture is drawn", s.savedKey === "" && s.wanted === false);
            root.check("undocked: hyprlock gets the plain picture", LockState.lockPicture(root.name) === root.plainPath(), LockState.lockPicture(root.name));
            // 3. dock: snow on the doors; until the season picture exists, hyprlock keeps the plain one (never blank)
            Roles.docked = true;
            root.check("docked: LockState.seasonLock is true", LockState.seasonLock() === true);
            root.check("docked: the door scene has the snow", live.seasonShown === true);
            root.check("docked, season picture not drawn yet: hyprlock falls back to the plain one", LockState.lockPicture(root.name) === root.plainPath());
        }],
        [600, () => { root.grab("docked.png", () => {}); }],
        // 4. the season picture renders 0.75 s after the plain one would; hyprlock now gets it
        [4500, () => {
            const s = root.pic(true);
            root.check("docked: the season picture is drawn, with its season tag", s.savedKey === s.bgKey && s.bgKey.indexOf("season:winter") >= 0, s.savedKey);
            root.check("docked: hyprlock gets the season picture", LockState.lockPicture(root.name) === root.seasonPath(), LockState.lockPicture(root.name));
            Quickshell.execDetached(["cp", root.plainPath(), root.out + "/pic-plain.png"]);      // for the pixel check
            Quickshell.execDetached(["cp", root.seasonPath(), root.out + "/pic-season.png"]);
            // 5. undock with the season on: the very next lock already names the plain picture, no render needed
            Roles.docked = false;
            root.check("undock: hyprlock gets the plain picture at once", LockState.lockPicture(root.name) === root.plainPath());
            root.check("undock: the plain picture is still current (no render before the next lock)", root.pic(false).savedKey === root.pic(false).bgKey);
            root.check("undock: no snow on the doors", live.seasonShown === false);
            // 6. dock again: the cached season picture comes straight back
            Roles.docked = true;
            root.check("re-dock: hyprlock gets the cached season picture at once", LockState.lockPicture(root.name) === root.seasonPath());
            root.check("re-dock: the season picture is still current", s.savedKey === s.bgKey);
            // 7. Super+L in laptop mode captures into the plain picture only (a stale key forces the capture)
            Roles.docked = false;
            root.seasonBefore = s.savedKey;
            Theme.presetIndex = 1;
            LockState.doors = "closed";          // as at Super+L: the doors are shut when it captures
            root.check("a new theme makes the plain picture stale", root.pic(false).savedKey !== root.pic(false).bgKey, root.pic(false).bgKey);
            LockState.captureRequested();
        }],
        [800, () => {
            const p = root.pic(false), s = root.pic(true);
            root.check("Super+L undocked: the plain picture is captured", p.savedKey === p.bgKey, p.savedKey);
            root.check("Super+L undocked: the season picture is untouched", s.savedKey === root.seasonBefore);
            LockState.doors = "open";
            Theme.presetIndex = 0;
            doors.active = false;
        }],
        [100, () => { console.log(root.ok ? "LOCKTEST ALL PASS" : "LOCKTEST FAILED"); Qt.quit(); }]
    ]
    property string seasonBefore: ""
    Timer {
        id: runner
        running: true
        interval: root.steps[0][0]
        onTriggered: {
            root.steps[root.step][1]();
            root.step++;
            if (root.step < root.steps.length) { interval = root.steps[root.step][0]; restart(); }
        }
    }
}
