#!/usr/bin/env python3
"""alchemos-sd with every outside command faked: which disks count as a card, read-only or refused, RAW pairs, the
LAN-only rule, and that only the saved fingerprint is ever sent to. No real card, network or phone is touched.
Run: python3 -I tests/test_alchemos_sd.py"""
import importlib.machinery
import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TMP = tempfile.TemporaryDirectory(prefix="alchemos-sd-test-")
BASE = Path(TMP.name)
os.environ["ALCHEMOS_SD_CONFIG"] = str(BASE / "sd.json")
os.environ["ALCHEMOS_SD_SYS"] = str(BASE / "sys")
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
        self.send_out = (0, '{"type":"success"}\n', "")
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
        if cmd[:2] == ["localgo", "send"]:
            return self.send_out
        raise AssertionError(cmd)

    def sent(self):
        return [c for c in self.calls if c[:2] == ["localgo", "send"]]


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
        ps = sd.photos(d)
        self.assertEqual([(Path(p["path"]).name, p["raw"]) for p in ps], [("C.HIF", False), ("B.CR3", True), ("a.jpg", False)])


class Phone(Base):
    def target(self, fp="AA"):
        sd.save_config({"target": {"alias": "Phone", "fingerprint": fp}})

    def test_set_and_send(self):
        self.assertEqual(sd.set_target("phone")["fingerprint"], "AA")
        self.assertNotIn("ip", sd.config()["target"])
        self.assertEqual(sd.CONFIG.stat().st_mode & 0o777, 0o600)
        self.found[0]["ip"] = "192.168.50.77"
        sd.send(["/x/a.jpg", "/x/b.jpg"])
        self.assertEqual(self.sent()[0][3], "192.168.50.77:53317")
        self.assertEqual(self.sent()[0].count("--file"), 2)

    def test_same_name_other_phone_gets_nothing(self):
        self.target("BB")
        with self.assertRaisesRegex(sd.Fail, "isn't answering"):
            sd.send(["/x/a.jpg"])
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
                sd.send(["/x/a.jpg"])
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
        for r in ((1, '{"type":"error","error":"rejected"}\n', ""), (0, "", "")):
            self.send_out = r
            with self.assertRaisesRegex(sd.Fail, "not sent"):
                sd.send(["/x/a.jpg"])


if __name__ == "__main__":
    unittest.main()
