#!/usr/bin/env python3
"""alchemos-sd with every outside command faked: which disks count as a card, read-only or refused, RAW pairs, the
LAN-only rule, that only the saved fingerprint is ever sent to, thumbnails, and the library: backup (same names,
stopped, bad copy, full disk), favourites, albums with undo, and rotation, on generated files.
No real card, network or phone is touched.
Run: python3 -I tests/test_alchemos_sd.py"""
import importlib.machinery
import importlib.util
import json
import io
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

_cache = Path.home() / ".cache"           # the disk the library is on (reflinks), not a tmpfs
_cache.mkdir(exist_ok=True)
TMP = tempfile.TemporaryDirectory(prefix="alchemos-sd-test-", dir=_cache)
BASE = Path(TMP.name)
os.environ["ALCHEMOS_SD_CONFIG"] = str(BASE / "sd.json")
os.environ["ALCHEMOS_SD_SYS"] = str(BASE / "sys")
os.environ["ALCHEMOS_SD_STATE"] = str(BASE / "state.json")
os.environ["ALCHEMOS_SD_CACHE"] = str(BASE / "thumbs")
os.environ["ALCHEMOS_SD_KEEP"] = str(BASE / "Camera")
os.environ["XDG_RUNTIME_DIR"] = str(BASE / "run")
(BASE / "bin").mkdir()
os.environ["PATH"] = f"{BASE / 'bin'}:{os.environ['PATH']}"
# the sending half of localgo: logs its arguments, prints $BASE/localgo.out, exits with $BASE/localgo.rc
(BASE / "bin/localgo").write_text(f"""#!/bin/sh
printf '%s\\n' "$*" >> {BASE}/localgo.log
cat {BASE}/localgo.out
exit $(cat {BASE}/localgo.rc)
""")
(BASE / "bin/localgo").chmod(0o755)
import sys
sys.dont_write_bytecode = True
_l = importlib.machinery.SourceFileLoader("sd", str(Path(__file__).resolve().parent.parent / "alchemos-sd"))
sd = importlib.util.module_from_spec(importlib.util.spec_from_loader("sd", _l))
_l.exec_module(sd)
library = sys.modules["library"]

PHONE = {"alias": "Phone", "ip": "192.168.50.32", "port": 53317, "fingerprint": "AA", "deviceModel": "iPhone", "deviceType": "mobile"}


def disk(name, tran, model="", mounts=(), fs="exfat"):
    part = name + ("p1" if name.startswith("mmc") else "1")
    return {"name": name, "path": "/dev/" + name, "tran": tran, "type": "disk", "size": 64000000000, "model": model, "vendor": "",
            "children": [{"name": part, "path": "/dev/" + part, "size": 64000000000, "fstype": fs, "label": "EOS", "mountpoints": list(mounts) or [None]}]}


class Base(unittest.TestCase):
    def setUp(self):
        self.disks, self.udev, self.calls = [], "", []
        self.addr = [("wlan0", "192.168.50.205", 24)]
        self.route = [{"dev": "wlan0"}]
        self.found = [dict(PHONE)]
        self.localgo(0, {"type": "success"})
        (BASE / "localgo.log").unlink(missing_ok=True)
        for d in ("thumbs", "Camera", "DCIM", "card", "elsewhere", "data"):
            shutil.rmtree(BASE / d, ignore_errors=True)
        for f in [sd.STATE, *BASE.glob("sd-library.db*")]:
            f.unlink(missing_ok=True)
        for t in ("mmcblk0", "mmcblk1"):
            (BASE / "sys/block" / t / "device").mkdir(parents=True, exist_ok=True)
        (BASE / "sys/block/mmcblk0/device/type").write_text("SD\n")
        (BASE / "sys/block/mmcblk1/device/type").write_text("MMC\n")
        (BASE / "sys/class/net/wlan0/device").mkdir(parents=True, exist_ok=True)
        (BASE / "sys/class/net/tun0").mkdir(parents=True, exist_ok=True)
        sd.CONFIG.unlink(missing_ok=True)
        p = mock.patch.object(sd, "run", self.run_fake)
        p.start()
        self.addCleanup(p.stop)
        p = mock.patch.dict(os.environ, {"XDG_DATA_HOME": str(BASE / "data")})   # never the real trash
        p.start()
        self.addCleanup(p.stop)

    def run_fake(self, cmd, timeout=30):
        self.calls.append(cmd)
        if cmd[0] == "lsblk":
            return 0, json.dumps({"blockdevices": self.disks}), ""
        if cmd[0] == "udevadm":
            return 0, self.udev, ""
        if cmd[0] == "udisksctl":
            self.disks[0]["children"][0]["mountpoints"] = ["/run/media/x/EOS"]
            return 0, "", ""
        if cmd[:2] == ["ip", "-j"] and "addr" in cmd:
            return 0, json.dumps([{"ifname": i, "addr_info": [{"local": a, "prefixlen": n}]} for i, a, n in self.addr]), ""
        if cmd[:2] == ["ip", "-j"]:
            return 0, json.dumps(self.route), ""
        if cmd[:2] == ["localgo", "scan"]:
            return 0, json.dumps({"devices": self.found}), ""
        raise AssertionError(cmd)

    def localgo(self, rc, *events):
        (BASE / "localgo.out").write_text("".join(json.dumps(e) + "\n" for e in events))
        (BASE / "localgo.rc").write_text(str(rc))

    def sent(self):
        log = BASE / "localgo.log"
        return [l.split() for l in log.read_text().splitlines()] if log.exists() else []

    def files(self, *names, folder="card"):
        out = []
        for i, n in enumerate(names):
            p = BASE / folder / n
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(b"x" * (10 + i))
            os.utime(p, (1750000000 + i, 1750000000 + i))
            out.append(str(p))
        return out

    def card_in(self):
        """BASE/card is the card in the slot, mounted read-only as far as anyone can tell"""
        self.disks = [disk("mmcblk0", "mmc", mounts=[str(BASE / "card")])]
        p = mock.patch.object(sd, "is_ro", return_value=True)
        p.start()
        self.addCleanup(p.stop)

    def all(self):
        return {m["name"]: m for m in sd.collection()}


class Card(Base):
    def test_which_disks_count(self):
        self.disks = [disk("nvme0n1", "nvme"), disk("mmcblk0", "mmc"), disk("mmcblk1", "mmc"), disk("sda", "usb", "Ultra Fit"),
                      disk("sdb", "usb", "SD/MMC CRW"), disk("sdc", "usb", "USB3.0 Card Reader"), disk("sdd", "usb", "SDCZ48 Stick")]
        self.assertEqual([c["device"] for c in sd.cards()], ["/dev/mmcblk0p1", "/dev/sdb1", "/dev/sdc1"])

    def test_reader_from_udev_or_config(self):
        self.disks = [disk("sda", "usb", "STORAGE DEVICE")]
        self.udev = "ID_VENDOR_ID=05e3\nID_MODEL_ID=0749\n"
        self.assertEqual(sd.cards(), [])
        sd.save_config({"readers": ["05E3:0749"]})
        self.assertEqual(len(sd.cards()), 1)
        sd.save_config({})
        self.udev = "ID_DRIVE_FLASH_SD=1\n"
        self.assertEqual(len(sd.cards()), 1)

    def test_journalled_filesystem_is_left_alone(self):
        self.disks = [disk("mmcblk0", "mmc", fs="ext4")]
        self.assertEqual(sd.cards(), [])

    def test_mounts_read_only(self):
        self.disks = [disk("mmcblk0", "mmc")]
        with mock.patch.object(sd, "is_ro", return_value=True):
            self.assertEqual(sd.mount()["mount"], "/run/media/x/EOS")
        cmd = next(c for c in self.calls if c[0] == "udisksctl")
        self.assertEqual(cmd[cmd.index("-o") + 1], "ro")

    def test_read_write_card_is_refused(self):
        self.disks = [disk("mmcblk0", "mmc", mounts=[str(BASE)])]
        f = BASE / "a.jpg"
        f.write_text("x")
        with mock.patch.object(sd, "is_ro", return_value=False):
            with self.assertRaisesRegex(sd.Fail, "read-write"):
                sd.mount()
            with self.assertRaisesRegex(sd.Fail, "read-write"):
                sd.check_files([str(f)])
        self.assertFalse([c for c in self.calls if c[0] == "udisksctl"])

    def test_raw_pairs(self):
        d = BASE / "DCIM"
        d.mkdir(exist_ok=True)
        for i, n in enumerate(("A.CR3", "a.jpg", "B.CR3", "C.HIF", "C.CR3", "notes.txt", "._a.jpg")):
            (d / n).write_text("x")
            os.utime(d / n, (i + 1, i + 1))
        (d / "V.MOV").write_text("x")
        os.utime(d / "V.MOV", (0, 0))
        ps = sd.media(d)
        self.assertEqual([(p["name"], p["raw"], p["video"]) for p in ps],
                         [("C.HIF", False, False), ("B.CR3", True, False), ("a.jpg", False, False), ("V.MOV", False, True)])

    def test_two_cards_use_the_one_in_use(self):
        self.disks = [disk("sdb", "usb", "SD/MMC CRW"), disk("mmcblk0", "mmc", mounts=[str(BASE)])]
        with mock.patch.object(sd, "is_ro", return_value=True):
            self.assertEqual(sd.the_card()["device"], "/dev/mmcblk0p1")

    def test_key_survives_a_remount_but_not_another_picture(self):
        a, = self.files("DCIM/A.JPG", folder="card")
        k = sd.media(BASE / "card")[0]["key"]
        shutil.copytree(BASE / "card", BASE / "card2", copy_function=shutil.copy2)
        self.assertEqual(sd.media(BASE / "card2")[0]["key"], k)
        shutil.rmtree(BASE / "card2")
        os.utime(a, (5, 5))
        self.assertNotEqual(sd.media(BASE / "card")[0]["key"], k)

    def test_watch_mounts_only_a_card_put_in_later(self):
        out, mounts = [], []
        r, w = os.pipe()

        class Mon:
            stdout = os.fdopen(r, "rb", 0)
            terminate = staticmethod(lambda: None)
        self.disks = [disk("sdb", "usb", "SD/MMC CRW")]         # already in: left alone

        def emit(e):
            out.append(e)
            if len(out) == 1:
                self.disks = self.disks + [disk("mmcblk0", "mmc")]
                os.write(w, b"event")
        def mount(dev):
            mounts.append(dev)
            self.disks[1]["children"][0]["mountpoints"] = [str(BASE)]
            return {"mount": str(BASE)}
        with mock.patch.object(sd.subprocess, "Popen", return_value=Mon), mock.patch.object(sd, "mount", mount), \
                mock.patch.object(sd, "has_dcim", return_value=True), mock.patch.object(sd, "is_ro", return_value=True):
            sd.watch(emit, stop=lambda: len(out) >= 2)
        self.assertEqual(mounts, ["/dev/mmcblk0p1"])
        self.assertEqual([e["inserted"] for e in out], ["", "/dev/mmcblk0p1"])


class Thumbs(Base):
    def setUp(self):
        super().setUp()
        from PIL import Image
        d = BASE / "card/DCIM"
        d.mkdir(parents=True)
        small = io.BytesIO()
        Image.new("RGB", (160, 120), "red").save(small, "JPEG")
        self.with_exif(d / "exif.jpg", small.getvalue(), turn=6)
        Image.new("RGB", (900, 600), "blue").save(d / "plain.jpg")
        (d / "broken.jpg").write_bytes(b"\xff\xd8 nope")
        self.out = []
        self.card_in()

    def with_exif(self, path, small, turn):
        """a JPG whose EXIF holds an orientation and, in IFD1, a small JPEG, as cameras write it"""
        import struct
        from PIL import Image
        ifd0 = struct.pack("<HHHIII", 1, 0x0112, 3, 1, turn, 26)
        at = 26 + 2 + 2 * 12 + 4
        ifd1 = struct.pack("<HHHIIHHIII", 2, 0x0201, 4, 1, at, 0x0202, 4, 1, len(small), 0)
        Image.new("RGB", (1200, 900), "blue").save(path, exif=b"Exif\0\0II*\0" + struct.pack("<I", 8) + ifd0 + ifd1 + small)

    def make(self, serve=False, stdin=""):
        with mock.patch.object(sys, "stdin", io.StringIO(stdin)), mock.patch.object(sd.os, "nice"):
            sd.thumbs(serve, self.out.append)
        return {m["name"]: m["key"] for m in sd.media(BASE / "card")}

    def test_all(self):
        from PIL import Image
        k = self.make()
        with Image.open(sd.CACHE / f"{k['exif.jpg']}.q.jpg") as q, Image.open(sd.CACHE / f"{k['exif.jpg']}.jpg") as f:
            self.assertEqual((q.size, f.size), ((120, 160), (300, 400)))        # both turned upright
            self.assertGreater(q.getpixel((60, 80))[0], 200)                    # the camera's own small picture
            self.assertGreater(f.getpixel((60, 80))[2], 200)
        self.assertFalse((sd.CACHE / f"{k['plain.jpg']}.q.jpg").exists())
        self.assertIn({"key": k["broken.jpg"], "thumb": "none"}, self.out)
        self.assertEqual(sorted(m["thumb"] for m in sd.collection()), ["", "full", "full"])
        self.assertEqual(list(sd.CACHE.glob("*.tmp*")), [])

    def test_serve_makes_only_what_is_asked(self):
        k = {m["name"]: m["key"] for m in sd.media(BASE / "card")}
        self.make(True, f"{k['plain.jpg']}\nnonsense\n{k['plain.jpg']}\n")
        self.assertEqual([p.name for p in sd.CACHE.glob("*.jpg") if ".q." not in p.name], [f"{k['plain.jpg']}.jpg"])
        self.assertEqual(self.out.count({"key": k["plain.jpg"], "thumb": "full"}), 1)

    def test_waits_on_a_low_battery(self):
        b = BASE / "sys/class/power_supply/BAT0"
        b.mkdir(parents=True, exist_ok=True)
        for status, cap, want in (("Discharging", 19, True), ("Discharging", 20, False), ("Charging", 5, False)):
            (b / "status").write_text(status + "\n")
            (b / "capacity").write_text(f"{cap}\n")
            self.assertEqual(sd.low_battery(), want)
        (b / "status").write_text("Discharging")
        with mock.patch.object(sd.time, "sleep", side_effect=lambda s: (b / "status").write_text("Charging")):
            self.make()
        self.assertEqual([e["paused"] for e in self.out if "paused" in e], [True, False])

    def test_cache_stays_small(self):
        self.make()
        with mock.patch.object(sd, "CACHE_MAX", 0):
            sd.prune_cache()
        self.assertEqual(list(sd.CACHE.glob("*.jpg")), [])


class Sending(Base):
    def setUp(self):
        super().setUp()
        sd.save_config({"target": {"alias": "Phone", "fingerprint": "AA"}})
        self.files("DCIM/100/A.JPG", "DCIM/101/A.JPG", "DCIM/100/B.MOV")
        self.card_in()
        self.items = sd.collection()                             # newest first: B.MOV, 101/A, 100/A
        sd.favourite([m["key"] for m in self.items[:2]], True)

    def done(self, *names):
        return [{"type": "file_complete", "file": n} for n in names]

    def test_stars(self):
        self.assertEqual([m["star"] for m in sd.collection()], [True, True, False])
        sd.favourite([self.items[0]["key"], "unknown"], False)
        self.assertEqual([m["star"] for m in sd.collection()], [False, True, False])

    def test_sent_ones_are_marked_and_stay_favourites(self):
        self.localgo(0, *self.done("B.MOV", "A.JPG", "A.JPG"), {"type": "success"})
        steps = []
        r = sd.send_items(self.items, steps.append)
        self.assertEqual((r["count"], r["missed"]), (3, 0))
        after = sd.collection()
        self.assertEqual(([m["star"] for m in after], [m["sent"] for m in after]), ([True, True, False], [True] * 3))
        self.assertEqual([s["state"] for s in steps][:2], ["looking", "waiting"])
        self.assertEqual([s["sent"] for s in steps if s["state"] == "sending"][-1], sum(m["size"] for m in self.items))

    def test_only_what_arrived_counts(self):
        self.localgo(1, *self.done("B.MOV", "A.JPG"), {"type": "error", "error": "connection lost"})
        r = sd.send_items(self.items)                                           # which A.JPG arrived isn't known
        self.assertEqual((r["count"], r["missed"]), (1, 2))
        self.assertEqual([m["sent"] for m in sd.collection()], [True, False, False])

    def test_favourites_go_once(self):
        self.localgo(0, *self.done("B.MOV", "A.JPG"), {"type": "success"})
        with mock.patch("builtins.print"):
            sd.main(["send", "--starred"])
            self.assertEqual(self.sent()[0].count("--file"), 2)
            with self.assertRaisesRegex(sd.Fail, "sent already"):
                sd.main(["send", "--starred"])
            sd.main(["send", "--keys", self.items[0]["key"]])                   # picked by hand: again
        self.assertEqual(len(self.sent()), 2)

    def test_one_send_at_a_time(self):
        with sd.lock("send"), self.assertRaisesRegex(sd.Fail, "busy"):
            sd.send_items(self.items)
        self.assertEqual(self.sent(), [])


def jpg(path, taken="2026:01:02 23:30:00", turn=1, colour="red", size=(90, 60)):
    """left half in colour, right half white; turn None: EXIF without the orientation tag, taken None: no EXIF"""
    from PIL import Image
    path.parent.mkdir(parents=True, exist_ok=True)
    im = Image.new("RGB", size, "white")
    im.paste(colour, (0, 0, size[0] // 2, size[1]))
    e = Image.Exif()
    if turn:
        e[0x0112] = turn
    if taken:
        e[0x010f] = "TESTCAM"
        e.get_ifd(0x8769)[0x9003] = taken
        im.save(path, quality=95, exif=e)
    else:
        im.save(path, quality=95)
    os.utime(path, (1767400000, 1767400000))
    return path


def pixels(path):
    """the stored picture, without its orientation"""
    from PIL import Image
    with Image.open(path) as im:
        return im.size, im.tobytes()


def upright(path):
    from PIL import Image, ImageOps
    with Image.open(path) as im:
        return ImageOps.exif_transpose(im)


class Backup(Base):
    def setUp(self):
        super().setUp()
        self.d = BASE / "card/DCIM/100"
        self.a = jpg(self.d / "A.JPG")
        self.b = jpg(self.d / "B.JPG", "2025:12:24 10:00:00", colour="blue")
        self.a2 = jpg(BASE / "card/DCIM/101/A.JPG", colour="green")             # same name and day, another picture
        self.card_in()
        self.lib = BASE / "Camera"
        self.before = self.card()

    def card(self):
        return {p: (p.read_bytes(), p.stat().st_mtime_ns) for p in (BASE / "card").rglob("*") if p.is_file()}

    def tearDown(self):
        self.assertEqual(self.card(), self.before)              # whatever happened, the card is as it was

    def names(self):
        return sorted(str(p.relative_to(self.lib)) for p in self.lib.rglob("*") if p.is_file())

    def test_by_date_taken_without_overwriting(self):
        old = self.lib / "2025-12-24/B.JPG"
        old.parent.mkdir(parents=True)
        old.write_bytes(b"mine")
        out = []
        r = sd.backup(out.append)
        self.assertEqual((r["new"], r["already"], r["failed"]), (3, 0, []))
        self.assertEqual(self.names(), ["2025-12-24/B (2).JPG", "2025-12-24/B.JPG", "2026-01-02/A (2).JPG", "2026-01-02/A.JPG"])
        self.assertEqual(old.read_bytes(), b"mine")
        copies = {p.read_bytes() for p in self.lib.rglob("*.JPG")}
        self.assertTrue({p.read_bytes() for p in (self.a, self.b, self.a2)} <= copies)
        self.assertEqual((self.lib / "2026-01-02/A.JPG").stat().st_mtime, 1767400000)
        self.assertEqual((out[0]["count"], out[-1]["done"]), (3, 3))
        r = sd.backup()
        self.assertEqual((r["new"], r["already"]), (0, 3))
        items = sd.collection()
        self.assertEqual(len(items), 4)                                         # each once, card and computer together
        self.assertEqual(sum(m["card"] and m["local"] for m in items), 3)
        self.assertTrue(all(m["path"].startswith(str(self.lib)) for m in items))

    def test_the_key_stays_so_stars_and_sent_do(self):
        k = {m["path"]: m["key"] for m in sd.collection()}
        sd.favourite([k[str(self.b)]], True)                                    # starred before it was backed up
        self.assertFalse((self.lib / "Favorites").exists())
        sd.backup()
        self.assertEqual({m["key"] for m in sd.collection()}, set(k.values()))
        self.assertEqual([p.name for p in (self.lib / "Favorites").iterdir()], ["B.JPG"])

    def test_same_file_already_there_is_taken_over(self):
        there = self.lib / "2026-01-02/A.JPG"
        there.parent.mkdir(parents=True)
        shutil.copy2(self.a, there)
        sd.collection()                                                         # it has an id of its own by now
        r = sd.backup()
        self.assertEqual((r["new"], r["adopted"]), (2, 1))
        self.assertEqual(len(sd.collection()), 3)

    def test_stopped_in_the_middle(self):
        real, n = library.sha, []

        def dies(p, fresh=False):
            n.append(p)
            if len(n) == 2:
                raise KeyboardInterrupt
            return real(p, fresh)
        with mock.patch.object(library, "sha", dies), self.assertRaises(KeyboardInterrupt):
            sd.backup()
        self.assertEqual(len(self.names()), 1)                                  # no half file under any name
        (self.lib / "2026-01-02").mkdir(exist_ok=True)
        (self.lib / "2026-01-02/.A.JPG.sdpart").write_bytes(b"half")            # as after a power cut
        r = sd.backup()
        self.assertEqual((r["new"], r["already"]), (2, 1))
        self.assertEqual(self.names(), ["2025-12-24/B.JPG", "2026-01-02/A (2).JPG", "2026-01-02/A.JPG"])

    def test_power_cut_after_the_name_before_the_index(self):
        with mock.patch.object(library.Library, "done", side_effect=KeyboardInterrupt), self.assertRaises(KeyboardInterrupt):
            sd.backup()
        self.assertEqual(len(self.names()), 1)
        r = sd.backup()
        self.assertEqual((r["new"], r["adopted"], len(self.names())), (2, 1, 3))

    def test_a_copy_that_differs_never_gets_its_name(self):
        real = library.sha
        with mock.patch.object(library, "sha", lambda p, fresh=False: "bad" if fresh and ".B.JPG" in str(p) else real(p)):
            r = sd.backup()
        self.assertEqual((r["new"], len(r["failed"])), (2, 1))
        self.assertIn("doesn't match", r["failed"][0])
        self.assertNotIn("B.JPG", " ".join(self.names()))
        self.assertFalse(self.all()["B.JPG"]["local"])
        self.assertEqual(sd.backup()["new"], 1)

    def test_not_enough_room(self):
        with mock.patch.object(library.Library, "free", return_value=library.SPARE + 100), self.assertRaisesRegex(sd.Fail, "not enough room"):
            sd.backup()
        self.assertEqual(self.names(), [])

    def test_disk_full_on_the_way(self):
        real, n = library.os.fsync, []

        def full(fd):
            n.append(fd)
            if len(n) == 3:
                raise OSError(library.errno.ENOSPC, "No space left on device")
            return real(fd)
        with mock.patch.object(library.os, "fsync", full), self.assertRaisesRegex(sd.Fail, "disk is full: 1 of 3"):
            sd.backup()
        self.assertEqual(len(self.names()), 1)
        self.assertEqual(sd.backup()["new"], 2)

    def test_card_pulled_out(self):
        real = library.Library.copy_in

        def pulled(lib, m, *a):
            if m["path"] == str(self.b):
                self.disks = []
                raise OSError(5, "Input/output error")
            return real(lib, m, *a)
        with mock.patch.object(library.Library, "copy_in", pulled), self.assertRaisesRegex(sd.Fail, "taken out"):
            sd.backup()

    def test_waits_on_a_low_battery(self):
        out, low = [], [True, True, False]
        with mock.patch.object(sd, "low_battery", lambda: low.pop(0) if low else False), mock.patch.object(sd.time, "sleep"):
            sd.backup(out.append)
        self.assertEqual([e["paused"] for e in out if "paused" in e], [True, False])

    def test_shifted_card_times_are_not_new_photos(self):
        sd.backup()
        m = sd.media(BASE / "card")
        for x in m:
            x["key"] = "other-" + x["key"]
        r = sd.library().backup(m)
        self.assertEqual((r["new"], r["already"]), (0, 3))

    def test_eject_waits_for_it(self):
        with sd.lock("backup"), self.assertRaisesRegex(sd.Fail, "still backing up"):
            sd.unmount()
        self.assertFalse([c for c in self.calls if c[0] == "udisksctl"])


class Albums(Backup):
    """also: everything Backup checks still holds when it's run from here"""
    def setUp(self):
        super().setUp()
        self.day = self.lib / "2026-01-02"

    def go(self):
        sd.backup()
        self.k = {m["name"]: m["key"] for m in sd.collection()}
        return sd.library()

    def test_move_and_undo(self):
        lib = self.go()
        (self.lib / "Trip").mkdir()
        (self.lib / "Trip/A.JPG").write_bytes(b"other")
        r = lib.move([self.k["A.JPG"], self.k["B.JPG"], "unknown"], "Trip")
        self.assertEqual((r["count"], r["missing"]), (2, 1))
        self.assertEqual(self.names(), ["2026-01-02/A (2).JPG", "Trip/A (2).JPG", "Trip/A.JPG", "Trip/B.JPG"])
        self.assertEqual((self.lib / "Trip/A.JPG").read_bytes(), b"other")
        m = {x["key"]: x for x in sd.collection()}
        self.assertEqual((m[self.k["B.JPG"]]["album"], m[self.k["B.JPG"]]["date"]), ("Trip", "2025-12-24"))
        self.assertEqual(sd.backup()["new"], 0)                                 # moved isn't missing
        self.assertEqual(lib.albums(), ["Trip"])
        self.assertEqual(lib.undo(), {"count": 2, "missing": 0})
        self.assertEqual(self.names(), ["2025-12-24/B.JPG", "2026-01-02/A (2).JPG", "2026-01-02/A.JPG", "Trip/A.JPG"])
        with self.assertRaisesRegex(sd.Fail, "nothing to undo"):
            lib.undo()

    def test_undo_when_the_old_name_is_taken(self):
        lib = self.go()
        lib.move([self.k["B.JPG"]], "Trip")
        (self.lib / "2025-12-24").mkdir(exist_ok=True)
        (self.lib / "2025-12-24/B.JPG").write_bytes(b"new")
        lib.undo()
        self.assertEqual((self.lib / "2025-12-24/B.JPG").read_bytes(), b"new")
        self.assertEqual((self.lib / "2025-12-24/B (2).JPG").read_bytes(), self.b.read_bytes())

    def test_moved_or_renamed_elsewhere_is_still_known(self):
        self.go()
        (self.lib / "By hand").mkdir()
        (self.lib / "2025-12-24/B.JPG").rename(self.lib / "By hand/Best.JPG")
        m = {x["key"]: x for x in sd.collection()}
        self.assertEqual(m[self.k["B.JPG"]]["path"], str(self.lib / "By hand/Best.JPG"))
        self.assertEqual(sd.backup()["new"], 0)

    def test_folder_outside_the_library(self):
        lib = self.go()
        with mock.patch.object(library.Path, "home", return_value=BASE):
            lib.move([self.k["B.JPG"]], str(BASE / "elsewhere/x"))
            self.assertTrue((BASE / "elsewhere/x/B.JPG").exists())
            self.assertEqual(sd.backup()["new"], 0)
            self.assertTrue(self.all()["B.JPG"]["local"])
            for bad in ("", "  ", "../up", "/etc/x", ".hidden", "Favorites", "Favorites/x"):
                with self.assertRaises(sd.Fail, msg=bad):
                    lib.move([self.k["A.JPG"]], bad)
        self.assertTrue((self.day / "A.JPG").exists())

    def test_card_only_photos_are_not_moved_or_turned(self):
        k = [m["key"] for m in sd.collection()]
        lib = sd.library()
        self.assertEqual((lib.move(k, "Trip")["missing"], lib.rotate(k, 1)["missing"], lib.copy(k, "Trip")["missing"]), (3, 3, 3))
        self.assertFalse((self.lib / "Trip").exists())

    def test_copy_leaves_the_original(self):
        lib = self.go()
        lib.copy([self.k["B.JPG"]], "Best")
        lib.copy([self.k["B.JPG"]], "Best")
        self.assertEqual([n for n in self.names() if "B" in n], ["2025-12-24/B.JPG", "Best/B (2).JPG", "Best/B.JPG"])
        self.assertEqual({m["album"] for m in sd.collection()}, {"", "Best"})

    def test_deleted_on_the_computer_comes_back_from_the_card(self):
        self.go()
        (self.lib / "2025-12-24/B.JPG").unlink()
        self.assertFalse(self.all()["B.JPG"]["local"])
        self.assertEqual(sd.backup()["new"], 1)


class Favourites(Backup):
    def fav(self):
        f = self.lib / "Favorites"
        return sorted(p.name for p in f.iterdir()) if f.exists() else []

    def test_folder_follows_the_star(self):
        for links in (False, True):                                             # reflinks, and a disk without them
            with self.subTest(links=links), mock.patch.object(library, "reflink", (lambda a, b: False) if links else library.reflink):
                sd.backup()
                ks = [m["key"] for m in sd.collection()]
                sd.favourite(ks, True)
                sd.favourite(ks, True)
                self.assertEqual(self.fav(), ["A (2).JPG", "A.JPG", "B.JPG"])
                self.assertEqual(len(self.fav()), 3)
                self.assertEqual(len(sd.collection()), 3)                       # not listed a second time
                (self.lib / "Favorites" / self.fav()[-1]).rename(self.lib / "Favorites/Renamed.JPG")
                (self.lib / "Favorites/mine.txt").write_text("x")
                sd.favourite(ks, False)
                self.assertEqual(self.fav(), ["mine.txt"])
                (self.lib / "Favorites/mine.txt").unlink()
                self.assertEqual(len([p for p in self.lib.rglob("*.JPG")]), 3)  # the originals

    def test_a_changed_one_is_left(self):
        sd.backup()
        k = self.all()["B.JPG"]["key"]
        sd.favourite([k], True)
        (self.lib / "Favorites/B.JPG").write_bytes(b"edited by hand")
        self.assertNotEqual((self.lib / "2025-12-24/B.JPG").read_bytes(), b"edited by hand")
        sd.favourite([k], False)
        self.assertEqual(self.fav(), ["B.JPG"])


class Deleting(Backup):
    def setUp(self):
        super().setUp()
        self.trash = BASE / "data/Trash"

    def go(self):
        sd.backup()
        self.k = {m["name"]: m["key"] for m in sd.collection()}
        self.start = self.names()

    def trashed(self):
        self.assertEqual(sorted(p.name + ".trashinfo" for p in (self.trash / "files").iterdir()), sorted(p.name for p in (self.trash / "info").iterdir()))
        return sorted(p.name for p in (self.trash / "files").iterdir())

    def test_to_the_trash_and_not_copied_again(self):
        self.go()
        want = (self.lib / "2025-12-24/B.JPG").read_bytes()
        r = sd.delete([self.k["B.JPG"], "unknown"])
        self.assertEqual((r["count"], r["missing"], r["failed"]), (1, 1, []))
        self.assertEqual((self.trashed(), (self.trash / "files/B.JPG").read_bytes()), (["B.JPG"], want))
        info = (self.trash / "info/B.JPG.trashinfo").read_text()
        self.assertRegex(info, r"^\[Trash Info\]\nPath=/.*/Camera/2025-12-24/B\.JPG\nDeletionDate=\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\n$")
        self.assertTrue((self.lib / "2025-12-24").is_dir())                     # Dolphin restores into it
        for _ in range(2):
            self.assertEqual(sd.backup()["new"], 0)
            shutil.rmtree(self.trash, ignore_errors=True)                       # also once the trash is emptied
        m = self.all()["B.JPG"]
        self.assertEqual((m["local"], m["card"], m["deleted"], m["path"]), (False, True, True, str(self.b)))
        self.assertFalse(self.all()["A.JPG"]["deleted"])
        self.disks = []
        self.assertNotIn("B.JPG", self.all())

    def test_also_when_the_cards_times_shift(self):
        self.go()
        sd.delete([self.k["B.JPG"]])
        st = self.b.stat()
        os.utime(self.b, (st.st_mtime + 3600,) * 2)
        self.assertEqual(sd.backup()["new"], 0)
        self.assertTrue(self.all()["B.JPG"]["deleted"])
        self.before = self.card()

    def test_undo_with_its_star(self):
        self.go()
        k = self.k["B.JPG"]
        sd.favourite([k], True)
        before = self.names()
        sd.delete([k, self.k["A.JPG"]])
        self.assertFalse((self.lib / "Favorites/B.JPG").exists())
        self.assertNotIn(k, sd.load_state()["stars"])
        self.assertEqual(sd.undo()["count"], 2)
        self.assertEqual((self.names(), self.trashed()), (before, []))
        self.assertEqual(list(sd.load_state()["stars"]), [k])
        self.assertTrue(all(m["local"] and not m["deleted"] for m in sd.collection()))
        self.assertEqual(sd.backup()["new"], 0)

    def test_undo_order_and_an_emptied_trash(self):
        self.go()
        lib, k = sd.library(), self.k["B.JPG"]
        lib.move([k], "Trip")
        sd.delete([k])
        self.assertEqual(lib.can_undo(), 1)
        sd.undo()
        self.assertTrue((self.lib / "Trip/B.JPG").exists())
        sd.undo()
        self.assertEqual(self.names(), self.start)
        sd.delete([k])
        shutil.rmtree(self.trash)
        self.assertEqual(sd.undo(), {"count": 0, "missing": 1})
        self.assertEqual(sd.backup()["new"], 0)

    def test_names_taken_in_the_trash(self):
        self.go()
        for d in ("files", "info"):
            (self.trash / d).mkdir(parents=True)
        (self.trash / "files/B.JPG").write_bytes(b"other")                      # without an info file
        (self.trash / "files/A.JPG").write_bytes(b"other")
        (self.trash / "info/A.JPG.trashinfo").write_text("other")
        self.assertEqual(sd.delete(list(self.k.values()))["count"], 3)
        self.assertEqual(len(list((self.trash / "files").iterdir())), 5)
        self.assertEqual([(self.trash / "files" / n).read_bytes() for n in ("A.JPG", "B.JPG")], [b"other"] * 2)
        self.assertEqual((self.trash / "info/A.JPG.trashinfo").read_text(), "other")
        sd.undo()
        self.assertEqual(self.names(), self.start)
        self.assertEqual((self.trash / "info/A.JPG.trashinfo").read_text(), "other")

    def test_restored_by_another_program(self):
        self.go()
        k = self.k["B.JPG"]
        sd.library().move([k], "Trip")
        sd.delete([k])
        sd.collection()
        os.rename(self.trash / "files/B.JPG", self.lib / "Trip/B.JPG")
        (self.trash / "info/B.JPG.trashinfo").unlink()
        m = self.all()["B.JPG"]
        self.assertEqual((m["key"], m["local"], m["deleted"]), (k, True, False))
        self.assertEqual(sd.backup()["new"], 0)
        sd.delete([k])                                                          # and again
        os.rename(self.trash / "files/B.JPG", self.lib / "Elsewhere.JPG")
        self.assertEqual((self.all()["Elsewhere.JPG"]["key"], sd.backup()["new"]), (k, 0))

    def test_copied_back_on_purpose(self):
        self.go()
        sd.delete([self.k["A.JPG"], self.k["B.JPG"]])
        self.assertEqual(sd.restore([self.k["B.JPG"]]), {"count": 1, "missing": 0, "failed": []})
        self.assertEqual((self.lib / "2025-12-24/B.JPG").read_bytes(), self.b.read_bytes())
        m = {x["key"]: x for x in sd.collection()}
        self.assertEqual((m[self.k["B.JPG"]]["local"], m[self.k["A.JPG"]]["deleted"]), (True, True))
        self.assertEqual(sd.backup()["new"], 0)

    def test_a_rotated_one(self):
        self.go()
        k, lib = self.k["B.JPG"], sd.library()
        lib.rotate([k], 1)
        turned = (self.lib / "2025-12-24/B.JPG").read_bytes()
        sd.favourite([k], True)
        sd.delete([k])
        self.assertEqual(sd.backup()["new"], 0)
        sd.undo()
        self.assertEqual((self.lib / "2025-12-24/B.JPG").read_bytes(), turned)
        self.assertEqual((self.lib / "Favorites/B.JPG").read_bytes(), turned)
        self.assertTrue(self.all()["B.JPG"]["pic"].endswith("-1"))

    def test_nothing_else_reaches_into_the_trash(self):
        self.go()
        k, lib = self.k["B.JPG"], sd.library()
        sd.delete([k])
        for r in (lib.move([k], "Trip"), lib.copy([k], "Trip"), lib.rotate([k], 1), sd.delete([k])):
            self.assertEqual((r["count"], r["missing"]), (0, 1))
        sd.favourite([k], True)
        self.assertFalse((self.lib / "Favorites").exists())

    def test_one_that_cant_go_stays(self):
        self.go()
        with mock.patch.object(library.os, "link", side_effect=OSError(18, "x")):
            r = sd.delete([self.k["B.JPG"]])
        self.assertEqual(r["count"], 0)
        self.assertIn("another disk", r["failed"][0])
        self.assertEqual((self.names(), self.trashed()), (self.start, []))
        self.assertFalse(sd.library().deleted(self.k["B.JPG"]))


class Rotation(Base):
    def setUp(self):
        super().setUp()
        self.lib = BASE / "Camera"
        self.day = self.lib / "2026-01-02"

    def turn(self, p, quarter):
        k = next(m["key"] for m in sd.collection() if m["path"] == str(p))
        r = sd.library().rotate([k], quarter)
        return r

    def test_every_orientation(self):
        from PIL import Image
        for t in (*range(1, 9), None):
            for taken in ("2026:01:02 23:30:00", None):
                if taken is None and t is not None:
                    continue
                for q in (1, 2, 3):
                    with self.subTest(turn=t, exif=bool(taken), quarter=q):
                        p = jpg(self.day / f"T{t}{q}{bool(taken)}.JPG", taken, t)
                        want = upright(p).rotate(-90 * q, expand=True)
                        stored, first = pixels(p), sd.collection()
                        self.assertEqual(self.turn(p, q)["count"], 1)
                        self.assertEqual(pixels(p), stored)                     # the same picture data
                        got = upright(p)
                        self.assertEqual((got.size, got.getpixel((5, 5)), got.getpixel((got.width - 6, got.height - 6))),
                                         (want.size, want.getpixel((5, 5)), want.getpixel((want.width - 6, want.height - 6))))
                        self.assertEqual(p.stat().st_mtime, 1767400000)
                        if taken:
                            self.assertEqual(library.taken_of(p, 0), "2026-01-02 23:30:00")
                            with Image.open(p) as im:
                                self.assertEqual(im.getexif()[0x010f], "TESTCAM")
                        self.assertEqual(self.turn(p, 4 - q)["count"], 1)
                        self.assertEqual(pixels(p), stored)
                        after = next(m for m in sd.collection() if m["path"] == str(p))
                        self.assertEqual((after["key"], after["pic"]),
                                         (next(m["key"] for m in first if m["path"] == str(p)), after["key"] + "-2"))
                        p.unlink()

    def test_favourite_is_turned_too(self):
        p = jpg(self.day / "A.JPG")
        k = sd.collection()[0]["key"]
        sd.favourite([k], True)
        sd.library().rotate([k], 1)
        f = self.lib / "Favorites/A.JPG"
        self.assertEqual((library.exif(f)["turn"], f.read_bytes()), (6, p.read_bytes()))
        self.assertEqual([x.name for x in (self.lib / "Favorites").iterdir()], ["A.JPG"])

    def test_video(self):
        import subprocess
        self.day.mkdir(parents=True)
        for ext in ("mov", "mp4"):
            p = self.day / f"V.{ext}"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=5:duration=1", "-pix_fmt", "yuv420p",
                            "-metadata", "creation_time=2026-01-02T20:00:00Z", str(p)], check=True)
            probe = lambda: subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream_side_data=rotation", "-of", "csv=p=0", str(p)],
                                           capture_output=True, text=True).stdout.strip().strip(",")
            frames = lambda: subprocess.run(["ffmpeg", "-v", "error", "-noautorotate", "-i", str(p), "-f", "md5", "-"], capture_output=True).stdout
            before = frames()
            self.assertEqual(library.taken_of(p, 0), "2026-01-02 20:00:00")
            for want in ("-90", "-180", "90", ""):
                self.assertEqual(self.turn(p, 1)["count"], 1)
                self.assertIn(probe(), (want, want.replace("-180", "180"), "0" if not want else want))
                self.assertEqual(frames(), before)

    def test_what_cannot_be_turned_is_left(self):
        self.day.mkdir(parents=True)
        for n in ("a.HEIC", "b.NEF", "c.JPG", "d.MOV"):
            (self.day / n).write_bytes(b"not really one")
        r = sd.library().rotate([m["key"] for m in sd.collection()], 1)
        self.assertEqual((r["count"], len(r["failed"])), (0, 4))
        self.assertEqual({p.read_bytes() for p in self.day.iterdir()}, {b"not really one"})

    def test_a_turned_photo_is_not_new_and_is_what_gets_sent(self):
        jpg(BASE / "card/DCIM/A.JPG")
        self.card_in()
        sd.backup()
        m = sd.collection()[0]
        sd.library().rotate([m["key"]], 1)
        self.assertEqual((sd.backup()["new"], len(sd.collection())), (0, 1))
        self.assertEqual(library.exif(sd.collection()[0]["path"])["turn"], 6)


class Phone(Base):
    def target(self, fp="AA"):
        sd.save_config({"target": {"alias": "Phone", "fingerprint": fp}})

    def test_set_and_send(self):
        self.assertEqual(sd.set_target("phone")["fingerprint"], "AA")
        self.assertNotIn("ip", sd.config()["target"])
        self.assertEqual(sd.CONFIG.stat().st_mode & 0o777, 0o600)
        self.found[0]["ip"] = "192.168.50.77"
        sd.send(self.files("a.jpg", "b.jpg"))
        self.assertEqual(self.sent()[0][2], "192.168.50.77:53317")
        self.assertEqual(self.sent()[0].count("--file"), 2)

    def test_same_name_other_phone_gets_nothing(self):
        self.target("BB")
        with self.assertRaisesRegex(sd.Fail, "isn't answering"):
            sd.send(self.files("a.jpg"))
        self.assertEqual(self.sent(), [])

    def test_ambiguous_name(self):
        self.found.append({**PHONE, "fingerprint": "BB"})
        with self.assertRaises(sd.Fail):
            sd.set_target("Phone")
        self.assertEqual(sd.config(), {})

    def test_never_off_the_lan(self):
        self.target()
        for ip, route in (("8.8.8.8", [{"dev": "wlan0"}]), ("192.168.50.32", [{"dev": "tun0"}]),
                          ("192.168.50.32", [{"dev": "wlan0", "gateway": "192.168.50.1"}])):
            self.found[0]["ip"], self.route = ip, route
            with self.assertRaisesRegex(sd.Fail, "not sending"):
                sd.send(self.files("a.jpg"))
        self.assertEqual(self.sent(), [])

    def test_networks(self):
        self.addr = [("tun0", "10.8.0.2", 24), ("wlan0", "203.0.113.2", 24)]
        with self.assertRaisesRegex(sd.Fail, "not on a local"):
            sd.devices()
        self.addr = [("wlan0", "10.20.1.2", 16)]
        with self.assertRaisesRegex(sd.Fail, "too big"):
            sd.devices()
        self.assertFalse([c for c in self.calls if c[0] == "localgo"])

    def test_declined(self):
        self.target()
        for rc, events in ((1, [{"type": "error", "error": "rejected"}]), (0, [])):
            self.localgo(rc, *events)
            with self.assertRaisesRegex(sd.Fail, "not sent"):
                sd.send(self.files("a.jpg"))


if __name__ == "__main__":
    unittest.main()
