#!/usr/bin/env python3
"""alchemos-sd with every outside command faked: which disks count as a card, read-only or refused, RAW pairs, the
LAN-only rule, that only the saved fingerprint is ever sent to, thumbnails, stars, and the copies of sent favourites.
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

TMP = tempfile.TemporaryDirectory(prefix="alchemos-sd-test-")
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
        for d in ("thumbs", "Camera", "DCIM", "card"):
            shutil.rmtree(BASE / d, ignore_errors=True)
        sd.STATE.unlink(missing_ok=True)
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

    def with_exif(self, path, small, turn):
        """a JPG whose EXIF holds an orientation and, in IFD1, a small JPEG, as cameras write it"""
        import struct
        from PIL import Image
        ifd0 = struct.pack("<HHHIII", 1, 0x0112, 3, 1, turn, 26)
        at = 26 + 2 + 2 * 12 + 4
        ifd1 = struct.pack("<HHHIIHHIII", 2, 0x0201, 4, 1, at, 0x0202, 4, 1, len(small), 0)
        Image.new("RGB", (1200, 900), "blue").save(path, exif=b"Exif\0\0II*\0" + struct.pack("<I", 8) + ifd0 + ifd1 + small)

    def make(self, serve=False, stdin=""):
        with mock.patch.object(sd, "mount", return_value={"mount": str(BASE / "card")}), mock.patch.object(sys, "stdin", io.StringIO(stdin)), \
                mock.patch.object(sd.os, "nice"):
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
        self.assertEqual(sorted(m["thumb"] for m in sd.listing(BASE / "card")), ["", "full", "full"])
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


class Favourites(Base):
    def setUp(self):
        super().setUp()
        sd.save_config({"target": {"alias": "Phone", "fingerprint": "AA"}})
        self.files("DCIM/100/A.JPG", "DCIM/101/A.JPG", "DCIM/100/B.MOV")
        self.all = sd.media(BASE / "card")                       # newest first: B.MOV, 101/A, 100/A
        sd.set_stars([m["key"] for m in self.all[:2]], True)
        self.items = sd.listing(BASE / "card")

    def done(self, *names):
        return [{"type": "file_complete", "file": n} for n in names]

    def test_stars(self):
        self.assertEqual([m["star"] for m in self.items], [True, True, False])
        sd.set_stars([self.items[0]["key"], "unknown"], False)
        self.assertEqual([m["star"] for m in sd.listing(BASE / "card")], [False, True, False])

    def test_sent_favourites_are_kept_and_unstarred(self):
        self.localgo(0, *self.done("B.MOV", "A.JPG", "A.JPG"), {"type": "success"})
        steps = []
        r = sd.send_card(self.items, steps.append)
        self.assertEqual((r["count"], r["missed"], r["copied"]), (3, 0, 2))      # the unstarred one isn't copied
        day = self.items[0]["date"]
        self.assertEqual(sorted(p.name for p in (BASE / "Camera" / day).iterdir()), ["A.JPG", "B.MOV"])
        after = sd.listing(BASE / "card")
        self.assertEqual(([m["star"] for m in after], [m["sent"] for m in after]), ([False] * 3, [True] * 3))
        self.assertEqual([s["state"] for s in steps][:2] + [steps[-1]["state"]], ["looking", "waiting", "copying"])
        self.assertEqual([s["sent"] for s in steps if s["state"] == "sending"][-1], sum(m["size"] for m in self.items))

    def test_copies_never_overwrite(self):
        m = self.items[0]
        self.assertTrue(sd.keep_copy(m))
        self.assertFalse(sd.keep_copy(m))                                       # already there
        dest = BASE / "Camera" / m["date"] / m["name"]
        dest.write_text("something else")
        self.assertTrue(sd.keep_copy(m))
        self.assertEqual(dest.read_text(), "something else")
        self.assertEqual((dest.parent / "B (2).MOV").stat().st_size, m["size"])

    def test_copy_can_be_off(self):
        sd.save_config({**sd.config(), "copy": False})
        self.localgo(0, *self.done("B.MOV", "A.JPG", "A.JPG"), {"type": "success"})
        self.assertEqual(sd.send_card(self.items)["copied"], 0)
        self.assertFalse((BASE / "Camera").exists())

    def test_only_what_arrived_counts(self):
        self.localgo(1, *self.done("B.MOV", "A.JPG"), {"type": "error", "error": "connection lost"})
        r = sd.send_card(self.items)                                            # which A.JPG arrived isn't known
        self.assertEqual((r["count"], r["missed"]), (1, 2))
        self.assertEqual([m["star"] for m in sd.listing(BASE / "card")], [False, True, False])

    def test_one_send_at_a_time(self):
        with sd.lock("send"), self.assertRaisesRegex(sd.Fail, "busy"):
            sd.send_card(self.items)
        self.assertEqual(self.sent(), [])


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
