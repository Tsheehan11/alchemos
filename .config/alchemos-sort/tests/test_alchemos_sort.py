#!/usr/bin/env python3
"""alchemos-sort on a temp folder: partial downloads, course codes, name clashes, installed vs not installed
packages, fonts, bundles, extracted archives, leftovers, undo round trip, pause, notify fallback, the inotify
watcher, and that nothing outside the folder is ever touched (symlinks out included).

Runs in temp dirs under ~/.cache (the home filesystem, so `gio trash` uses the temp XDG_DATA_HOME's Trash),
with fake pacman / qs / busctl / notify-send first on PATH: it never touches the real Downloads, the HUD or
the package database.  Run: python3 -I tests/test_alchemos_sort.py"""
import hashlib
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
CACHE = Path.home() / ".cache"
CACHE.mkdir(exist_ok=True)
BASE = Path(tempfile.mkdtemp(prefix="alchemos-sort-test-", dir=CACHE))
DL, OUTSIDE, FAKE = BASE / "Downloads", BASE / "outside", BASE / "fakebin"
for d in (DL, OUTSIDE, FAKE, BASE / "data", BASE / "state"):
    d.mkdir(parents=True)
os.environ.update({
    "ALCHEMOS_SORT_DIR": str(DL), "ALCHEMOS_SORT_CONFIG": str(BASE / "sort.json"),
    "ALCHEMOS_SORT_STATE": str(BASE / "state"), "XDG_DATA_HOME": str(BASE / "data"),
    "PATH": f"{FAKE}:{os.environ.get('PATH', '/usr/bin')}", "ALCHEMOS_SORT_APPS": str(BASE / "Applications"),
})
# fake pacman: -Qip FILE reads FILE's first line ("name version"); -Q NAME reads $BASE/installed.json
(FAKE / "pacman").write_text(f"""#!/usr/bin/env python3
import json, sys
a = sys.argv[1:]
if a[0] == "-Qip":
    n, v = open(a[1]).read().split()[:2]; print(f"Name            : {{n}}\\nVersion         : {{v}}"); sys.exit(0)
if a[0] == "-Q":
    inst = json.load(open("{BASE}/installed.json"))
    if a[1] in inst: print(a[1], inst[a[1]]); sys.exit(0)
    sys.exit(1)
sys.exit(2)
""")
(FAKE / "qs").write_text(f"#!/bin/sh\necho \"$@\" >> {BASE}/qs.calls\n[ -e {BASE}/qs.down ] && {{ echo 'No running instances'; exit 1; }}\nexit 0\n")
(FAKE / "busctl").write_text(f"#!/bin/sh\n[ -e {BASE}/daemon.up ] && exit 0\nexit 1\n")
(FAKE / "notify-send").write_text(f"#!/bin/sh\necho \"$@\" >> {BASE}/notify.calls\n")
for f in FAKE.iterdir():
    f.chmod(0o755)
(BASE / "installed.json").write_text(json.dumps({"foo": "1.2-1", "bar": "2.0-1", "baz": "1.0-1"}))

loader = importlib.machinery.SourceFileLoader("alchemos_sort", str(HERE / "alchemos-sort"))
spec = importlib.util.spec_from_loader("alchemos_sort", loader)
S = importlib.util.module_from_spec(spec)
loader.exec_module(S)

FAILS = []


def check(name, got, want):
    if got != want:
        FAILS.append(name)
        print(f"FAIL {name}: got {got!r}, want {want!r}")
    else:
        print(f"ok   {name}")


OLD = time.time() - 3600


def put(rel, data=b"x", old=True, root=DL):
    p = root / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data if isinstance(data, bytes) else data.encode())
    if old:
        os.utime(p, (OLD, OLD))
    return p


def zipf(rel, members, old=True):
    p = DL / rel
    with zipfile.ZipFile(p, "w") as z:
        for name, data in members.items():
            z.writestr(name, data)
    if old:
        os.utime(p, (OLD, OLD))
    return p


def snapshot(root):
    out = {}
    for dp, dn, fn in os.walk(root):
        for n in dn + fn:
            p = os.path.join(dp, n)
            st = os.lstat(p)
            h = hashlib.sha1(open(p, "rb").read()).hexdigest() if os.path.isfile(p) and not os.path.islink(p) else ""
            out[p] = (st.st_mode, st.st_size, st.st_mtime, h)
    return out


def tree():
    return sorted(str(p.relative_to(DL)) for p in DL.rglob("*"))


quiet = lambda s: None

# ── the outside world, and links into it ──
put("secret.pdf", "outside", root=OUTSIDE)
put("CS137 notes.pdf", "outside too", root=OUTSIDE)
(DL / "link-out.pdf").symlink_to(OUTSIDE / "secret.pdf")
(DL / "linkdir").symlink_to(OUTSIDE)
outside_before = snapshot(OUTSIDE)

# ── unfinished / not ours ──
put("movie.mkv.part", "partial")
put("big.iso.crdownload", "partial")
put("thing.tmp", "partial")
put("x.download", "partial")
put("empty.pdf", b"")
put("fresh.pdf", "just now", old=False)
put(".hidden.pdf", "dot")
held = put("held-open.pdf", "open")
held_fh = open(held, "rb")
put("MyStuff/inside.pdf", "a folder I made")
(DL / "MyEmpty").mkdir()

# ── course codes ──
put("cs137_A1.pdf", "a")
put("MATH 135 notes.pdf", "b")
put("Lab_CHE102_report.docx", "c")
put("SE101-slides.pptx", "d")
put("CS1370.pdf", "not a course")
put("xcs137.pdf", "not a course either")
put("ChE 102 quiz.ipynb", "e")

# ── clashes ──
put("report.pdf", "one")
put("data.tar.gz", "tar one")

# ── installers ──
put("foo-1.2-1-x86_64.pkg.tar.zst", "foo 1.2-1")        # installed same → trash
put("bar-1.9-1-x86_64.pkg.tar.zst", "bar 1.9-1")        # installed newer (2.0) → trash
put("baz-1.1-1-x86_64.pkg.tar.zst", "baz 1.1-1")        # installed older (1.0) → keep
put("qux-1.0-1-x86_64.pkg.tar.zst", "qux 1.0-1")        # not installed → keep
put("Tool.AppImage", "appimage")
put("setup.exe", "windows")
put("install-thing.sh", "#!/bin/sh")
put("helper.sh", "#!/bin/sh")

# ── archives ──
zipf("hud-fix.zip", {"quickshell/Bar.qml": "x", "quickshell/Skin.qml": "y", "README.md": "z"})
zipf("photos.zip", {"a.jpg": "1", "b.jpg": "2"})
zipf("NiceFont.zip", {"NiceFont-Regular.ttf": "f", "OFL.txt": "l"})
zipf("unpacked.zip", {"unpacked/one.txt": "1", "unpacked/two.txt": "2"})
put("unpacked/one.txt", "1")
put("unpacked/two.txt", "2")
put("pic.PNG", "p")
put("song.flac", "s")
put("weird.xyz", "w")

# ── dry run changes nothing ──
before = snapshot(DL)
lines = []
acts = S.do_run(dry=True, out=lines.append)
check("dry run: nothing changed", snapshot(DL), before)
check("dry run: no log written", S.LOG.exists(), False)
check("dry run prints every action", len(lines), len(acts))

# ── the real run ──
S.do_run(out=quiet)
held_fh.close()
t = tree()
for name in ("movie.mkv.part", "big.iso.crdownload", "thing.tmp", "x.download", "empty.pdf", "fresh.pdf", ".hidden.pdf", "held-open.pdf"):
    check(f"left alone: {name}", name in t, True)
check("folders I made untouched", ("MyStuff/inside.pdf" in t, "MyEmpty" in t), (True, True))
check("course code, lowercase + underscore", "School/CS 137/cs137_A1.pdf" in t, True)
check("course code with a space", "School/MATH 135/MATH 135 notes.pdf" in t, True)
check("course code after an underscore", "School/CHE 102/Lab_CHE102_report.docx" in t, True)
check("course code with a dash", "School/SE 101/SE101-slides.pptx" in t, True)
check("course code, mixed case, any type", "School/CHE 102/ChE 102 quiz.ipynb" in t, True)
check("four digits is not a course", "Documents/CS1370.pdf" in t, True)
check("letters before it is not a course", "Documents/xcs137.pdf" in t, True)
check("pkg same version → Trash", "foo-1.2-1-x86_64.pkg.tar.zst" in str(t), False)
check("pkg installed newer → Trash", "bar-1.9-1-x86_64.pkg.tar.zst" in str(t), False)
check("pkg installed older → kept", "Installers/baz-1.1-1-x86_64.pkg.tar.zst" in t, True)
check("pkg not installed → kept", "Installers/qux-1.0-1-x86_64.pkg.tar.zst" in t, True)
check("AppImage kept in Installers", "Installers/Tool.AppImage" in t, True)
check("exe to Installers, not trashed", "Installers/setup.exe" in t, True)
check("install .sh → Installers, other .sh → Code", ("Installers/install-thing.sh" in t, "Code/helper.sh" in t), (True, True))
check("AlchemOS bundle", "Archives/AlchemOS bundles/hud-fix.zip" in t, True)
check("plain zip → Archives", "Archives/photos.zip" in t, True)
check("font zip → Fonts", "Fonts/NiceFont.zip" in t, True)
check("extracted archive: zip to the Trash, folder kept", ("unpacked.zip" in str(t), "unpacked/one.txt" in t), (False, True))
check("extension case ignored", "Images/pic.PNG" in t, True)
check("unknown → Other", "Other/weird.xyz" in t, True)
check("symlinks never moved", ((DL / "link-out.pdf").is_symlink(), (DL / "linkdir").is_symlink()), (True, True))
trashed = sorted(p.name for p in (BASE / "data/Trash/files").iterdir())
check("Trash holds exactly the proven leftovers", trashed, ["bar-1.9-1-x86_64.pkg.tar.zst", "foo-1.2-1-x86_64.pkg.tar.zst", "unpacked.zip"])
check("toast through the HUD (one call)", (BASE / "qs.calls").read_text().count("sort sorted"), 1)
check("no notify-send while the HUD answers", (BASE / "notify.calls").exists(), False)

# ── clashes: never overwrite ──
put("report.pdf", "two")
put("data.tar.gz", "tar two")
S.do_run(out=quiet)
t = tree()
check("clash → name (2).ext", ("Documents/report.pdf" in t, "Documents/report (2).pdf" in t), (True, True))
check("clash keeps a double suffix", "Archives/data (2).tar.gz" in t, True)
check("first file untouched", (DL / "Documents/report.pdf").read_text(), "one")

# ── a symlinked category folder pointing outside: refused for that file only ──
(DL / "Video").symlink_to(OUTSIDE)
put("clip.mp4", "v")
put("note.txt", "n")
lines = []
S.do_run(out=lines.append)
t = tree()
check("never writes through a symlinked folder", ("clip.mp4" in t, (OUTSIDE / "clip.mp4").exists()), (True, False))
check("…and the rest still sorts", "Documents/note.txt" in t, True)
check("…saying why", any(l.startswith("skip   clip.mp4") for l in lines), True)
(DL / "Video").unlink()

# ── find ──
hits = S.find(["cs137", "a1"])
check("find: where did it go (every word must match)", [h["now"] for h in hits], ["School/CS 137/cs137_A1.pdf"])
check("find: one word, every match", len(S.find(["cs137"])), 3)
check("find: trashed ones say so", S.find(["foo"])[0]["now"], "the Trash")

# ── undo round trip ──
n, picked = S.undo(1, out=quiet)                        # the last batch: note.txt
check("undo 1: the last batch", ("note.txt" in tree(), n), (True, 1))
n, picked = S.undo(2, out=quiet)                        # the clash batch and the first run
t = tree()
check("undo: files back under their names", all(x in t for x in ("cs137_A1.pdf", "MATH 135 notes.pdf", "hud-fix.zip", "setup.exe", "Tool.AppImage")), True)
check("undo: trashed ones restored", all(x in t for x in ("foo-1.2-1-x86_64.pkg.tar.zst", "bar-1.9-1-x86_64.pkg.tar.zst", "unpacked.zip")), True)
check("undo: clash copy comes back beside it", ("report.pdf" in t and "report (2).pdf" in t), True)
check("undo: folders it made are gone", [x for x in ("School", "Documents", "Installers", "Archives", "Fonts", "Code", "Other", "Images", "Audio") if x in t], [])
check("undo: folders I made are still there", ("MyStuff/inside.pdf" in t, "MyEmpty" in t), (True, True))
check("undo: Trash empty again", list((BASE / "data/Trash/files").iterdir()), [])
check("undo: restored contents intact", (DL / "foo-1.2-1-x86_64.pkg.tar.zst").read_text(), "foo 1.2-1")

# ── pause ──
st = S.state(); st["paused"] = True; S.save_json(S.STATE, st)
check("paused: run does nothing", S.do_run(out=quiet), [])
st = S.state(); st["paused"] = False; S.save_json(S.STATE, st)

# ── leftovers (14 days) ──
S.do_run(out=quiet)
old = time.time() - 20 * 86400
for p in (DL / "Installers").iterdir():
    os.utime(p, (old, old))
for p in (DL / "Archives/AlchemOS bundles").iterdir():
    os.utime(p, (old, old))
log = [json.loads(l) for l in S.LOG.read_text().splitlines()]
for e in log:                                            # pretend they were moved 20 days ago
    if e.get("op") == "move":
        e["ts"] = old
S.LOG.write_text("".join(json.dumps(e) + "\n" for e in log))
lo = sorted(os.path.basename(x["path"]) for x in S.leftovers(S.config()))
check("leftovers on offer (never the AppImage)", lo, ["baz-1.1-1-x86_64.pkg.tar.zst", "hud-fix.zip", "install-thing.sh", "qux-1.0-1-x86_64.pkg.tar.zst", "setup.exe"])
b = S.Batch(S.config(), S.state(), out=quiet)
S.plan_installers(b, with_leftovers=True)
b.finish()
check("clear leftovers: all to the Trash, AppImage stays", (sorted(os.listdir(DL / "Installers")), "AlchemOS bundles" in str(tree())), (["Tool.AppImage"], False))

# ── AppImages: offered a move to ~/Applications with a launcher entry, never trashed ──
done = S.install_appimages(S.config())
check("AppImage installed", ([os.path.basename(p) for p in done], os.access(done[0], os.X_OK)), (["Tool.AppImage"], True))
desk = list((BASE / "data/applications").glob("*.desktop"))
check("…with a launcher entry", (len(desk), f'Exec="{done[0]}"' in desk[0].read_text()), (1, True))

# ── notify fallback: no HUD, no daemon → nothing (never a hanging notify-send); daemon up → notify-send ──
(BASE / "qs.down").touch()
S.notify([{"op": "move", "src": str(DL / "a"), "dst": str(DL / "Documents/a")}])
check("no HUD, no daemon: no notify-send", (BASE / "notify.calls").exists(), False)
(BASE / "daemon.up").touch()
S.notify([{"op": "move", "src": str(DL / "a"), "dst": str(DL / "Documents/a")}])
check("no HUD, daemon up: notify-send", (BASE / "notify.calls").read_text().count("Downloads sorted"), 1)
(BASE / "qs.down").unlink()

# ── config: never under 2 minutes ──
check("min_age can't go below 120 s", S.config_set("min_age_s", "5"), 120.0)

# ── the watcher: a finished download sorts itself (settle shortened through the user config) ──
cfgj = json.loads((BASE / "sort.json").read_text())
cfgj.update({"settle_s": 0.3, "rescan_s": 3600})
(BASE / "sort.json").write_text(json.dumps(cfgj))
w = subprocess.Popen([sys.executable, "-I", str(HERE / "alchemos-sort"), "watch"], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
time.sleep(1.0)
p = DL / "PHYS121 lab.pdf.part"
p.write_text("downloading")
time.sleep(0.5)
os.utime(p, (OLD, OLD))
p.rename(DL / "PHYS121 lab.pdf")                       # the browser renames it when done
os.utime(DL / "PHYS121 lab.pdf", (OLD, OLD))
deadline = time.time() + 15
while time.time() < deadline and not (DL / "School/PHYS 121/PHYS121 lab.pdf").exists():
    time.sleep(0.2)
w.terminate(); w.wait(5)
check("watcher: finished download sorted after the rename", (DL / "School/PHYS 121/PHYS121 lab.pdf").exists(), True)

# ── the outside world never changed ──
check("nothing outside the folder touched", snapshot(OUTSIDE), outside_before)

shutil.rmtree(BASE, ignore_errors=True)
if FAILS:
    print(f"FAILED: {len(FAILS)}: {', '.join(FAILS)}")
    sys.exit(1)
print("all alchemos-sort tests passed")
