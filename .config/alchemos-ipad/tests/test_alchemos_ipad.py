#!/usr/bin/env python3
"""Tests for alchemos-ipad: channel rules, path choice, placement, Sunshine config, band restore.
Run: python3 -I ~/.config/alchemos-ipad/tests/test_alchemos_ipad.py
Nothing here touches Hyprland, NetworkManager or the root helper: run() is faked."""
import importlib.machinery, importlib.util, json, os, re, sys, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
TMP = tempfile.mkdtemp(prefix="alchemos-ipad-test.")
os.environ["XDG_RUNTIME_DIR"] = TMP
os.environ["ALCHEMOS_IPAD_STATE"] = os.path.join(TMP, "persist")
os.environ["ALCHEMOS_IPAD_DIR"] = str(HERE)
loader = importlib.machinery.SourceFileLoader("alchemos_ipad", str(HERE / "alchemos-ipad"))
spec = importlib.util.spec_from_loader("alchemos_ipad", loader)
A = importlib.util.module_from_spec(spec)
loader.exec_module(A)


class FakeRun:
    """Records commands; answers from a table of (prefix tuple → (rc, out, err))."""
    def __init__(self, answers=None):
        self.calls, self.answers = [], answers or {}

    def __call__(self, cmd, timeout=20, input=None):
        self.calls.append(list(cmd))
        for prefix, ans in self.answers.items():
            if tuple(cmd[:len(prefix)]) == prefix:
                return ans(cmd) if callable(ans) else ans
        return 0, "", ""


# Excerpt of `iw phy phy0 channels` on the AX211 (CA, self-managed)
PHY = """Band 1:
	* 2437 MHz [6]
	  Maximum TX power: 22.0 dBm
	  Channel widths: 20MHz HT40- HT40+
Band 2:
	* 5180 MHz [36]
	  Maximum TX power: 22.0 dBm
	  No IR
	  Channel widths: 20MHz HT40+ VHT80 VHT160
	* 5260 MHz [52]
	  Maximum TX power: 22.0 dBm
	  No IR
	  Radar detection
	  Channel widths: 20MHz HT40+ VHT80 VHT160
	  DFS state: usable (for 2131 sec)
	* 5745 MHz [149]
	  Maximum TX power: 22.0 dBm
	  Channel widths: 20MHz HT40+ VHT80
	* 5845 MHz [169] (disabled)
Band 4:
	* 6135 MHz [37]
	  Maximum TX power: 22.0 dBm
	  No IR
	  Channel widths: 20MHz
"""


class Channels(unittest.TestCase):
    def test_flags_from_iw_phy(self):
        self.assertEqual(A.parse_phy_flags(PHY, 2437), set())
        self.assertEqual(A.parse_phy_flags(PHY, 5180), {"no-ir"})
        self.assertEqual(A.parse_phy_flags(PHY, 5260), {"no-ir", "radar"})
        self.assertEqual(A.parse_phy_flags(PHY, 5745), set())
        self.assertEqual(A.parse_phy_flags(PHY, 5845), {"disabled"})
        self.assertEqual(A.parse_phy_flags(PHY, 6135), {"no-ir"})

    def test_usable(self):
        self.assertEqual(A.classify(2437), ("2.4G", "ok"))
        self.assertEqual(A.classify(5745), ("5G", "ok"))           # 149
        self.assertEqual(A.classify(5825), ("5G", "ok"))           # 165

    def test_6ghz_is_never_usable(self):
        self.assertEqual(A.classify(6135, {"no-ir"}), ("6G", "noap"))
        self.assertEqual(A.classify(6135), ("6G", "noap"))         # even without a flag

    def test_no_ir_5ghz_is_unusable(self):
        self.assertEqual(A.classify(5180, {"no-ir"}), ("5G", "noap"))   # 36, IR-concurrent only
        self.assertEqual(A.classify(5180), ("5G", "ok"))           # the same channel without the flag

    def test_dfs_is_unusable(self):
        self.assertEqual(A.classify(5260, {"no-ir", "radar"}), ("5G", "noap"))
        self.assertEqual(A.classify(5500), ("5G", "noap"))         # DFS range, even if unflagged

    def test_flagged_24ghz_and_disabled(self):
        self.assertEqual(A.classify(2467, {"no-ir"}), ("2.4G", "noap"))
        self.assertEqual(A.classify(5845, {"disabled"}), ("5G", "noap"))
        self.assertEqual(A.classify(0), ("", "none"))

    def test_channel_numbers(self):
        self.assertEqual(A.channel_of(2412), 1)
        self.assertEqual(A.channel_of(2462), 11)
        self.assertEqual(A.channel_of(5180), 36)
        self.assertEqual(A.channel_of(5745), 149)
        self.assertEqual(A.channel_of(6135), 37)


class Paths(unittest.TestCase):
    @staticmethod
    def wifi(f, flags=()):
        return {"connected": True, "freq": f, "ssid": "x", "flags": set(flags)}

    def test_home_is_lan_only(self):
        self.assertEqual(A.choose_path(True, self.wifi(6135, {"no-ir"}), True), ["lan"])

    def test_school_usable_channel_keeps_band(self):
        self.assertEqual(A.choose_path(False, self.wifi(5745), True), ["link", "tailnet"])
        self.assertEqual(A.choose_path(False, self.wifi(2437), True), ["link", "tailnet"])

    def test_school_no_ir_5ghz_goes_24_then_tailnet(self):
        self.assertEqual(A.choose_path(False, self.wifi(5180, {"no-ir"}), True), ["link24", "tailnet"])

    def test_school_6ghz_goes_24_then_tailnet(self):
        self.assertEqual(A.choose_path(False, self.wifi(6135, {"no-ir"}), True), ["link24", "tailnet"])

    def test_school_dfs_goes_24_then_tailnet(self):
        self.assertEqual(A.choose_path(False, self.wifi(5500, {"no-ir", "radar"}), True), ["link24", "tailnet"])
        self.assertEqual(A.choose_path(False, self.wifi(5500, {"radar"}), False), ["link24"])

    def test_no_wifi(self):
        self.assertEqual(A.choose_path(False, {"connected": False, "freq": 0}, True), ["tailnet"])
        self.assertEqual(A.choose_path(False, {"connected": False, "freq": 0}, False), [])

    def test_forced(self):
        self.assertEqual(A.choose_path(True, self.wifi(5745), True, "link"), ["link"])
        self.assertEqual(A.choose_path(False, self.wifi(5745), True, "tailnet"), ["tailnet"])
        self.assertEqual(A.choose_path(False, self.wifi(5745), True, "lan"), ["lan"])

    def test_labels(self):
        self.assertEqual([A.label(p) for p in ("lan", "link", "link24", "tailnet")],
                         ["LAN", "LINK", "LINK · 2.4G", "TAILNET"])


class Placement(unittest.TestCase):
    # the desk: left Acer, middle Acer, laptop (y 120, centred on the 1440 px monitors)
    docked = [
        {"name": "DP-8", "description": "Acer L", "x": 0, "y": 0, "width": 2560, "height": 1440, "scale": 1, "transform": 0, "disabled": False, "mirrorOf": "none"},
        {"name": "DP-7", "description": "Acer M", "x": 2560, "y": 0, "width": 2560, "height": 1440, "scale": 1, "transform": 0, "disabled": False, "mirrorOf": "none"},
        {"name": "eDP-1", "description": "BOE", "x": 5120, "y": 120, "width": 1920, "height": 1200, "scale": 1, "transform": 0, "disabled": False, "mirrorOf": "none"},
    ]
    laptop = [{"name": "eDP-1", "description": "BOE", "x": 0, "y": 0, "width": 1920, "height": 1200, "scale": 1, "transform": 0, "disabled": False, "mirrorOf": "none"}]
    lay = staticmethod(lambda **kw: dict({"resolution": "2360x1640", "orientation": "landscape", "scale": 1.6,
                                          "anchor": "", "side": "right", "offset": 0}, **kw))

    def test_right_of_rightmost(self):
        self.assertEqual(A.right_of(self.docked, "IPAD"), "7040x120")

    def test_ignores_itself_mirrors_and_disabled(self):
        mons = self.docked + [{"name": "IPAD", "x": 9000, "y": 0, "width": 2360, "height": 1640, "scale": 2, "transform": 0,
                               "disabled": False, "mirrorOf": "none"},
                              {"name": "HDMI-A-1", "x": 12000, "y": 0, "width": 3840, "height": 2160, "scale": 1, "transform": 0,
                               "disabled": False, "mirrorOf": "DP-8"}]
        self.assertEqual(A.right_of(mons, "IPAD"), "7040x120")

    def test_scaled_and_rotated(self):
        mons = [{"name": "eDP-1", "x": 0, "y": 0, "width": 2880, "height": 1800, "scale": 2, "transform": 0, "disabled": False},
                {"name": "DP-1", "x": 1440, "y": 0, "width": 2560, "height": 1440, "scale": 1, "transform": 1, "disabled": False}]
        self.assertEqual(A.right_of(mons, "IPAD"), "2880x0")

    def test_ipad_air_11_full_and_saver(self):
        cfg = A.config()
        self.assertEqual((cfg["scale"], cfg["saver_scale"]), (1.6, [1.5, 1.2]))
        self.assertEqual(A.geometry(cfg, self.lay(), False), (2360, 1640, 60, 1.6))      # 1475x1025 logical
        # battery saver: the same 1475x1025 logical size, so windows don't move, at 30 Hz (1.5 isn't whole there)
        self.assertEqual(A.geometry(cfg, self.lay(), True), (1770, 1230, 30, 1.2))
        # at scale 2 (1180x820 logical) the first choice still fits, as before
        self.assertEqual(A.geometry(cfg, self.lay(scale=2), False), (2360, 1640, 60, 2))
        self.assertEqual(A.geometry(cfg, self.lay(scale=2), True), (1770, 1230, 30, 1.5))

    def test_portrait_is_a_portrait_mode(self):
        cfg = A.config()
        self.assertEqual(A.geometry(cfg, self.lay(orientation="portrait"), False), (1640, 2360, 60, 1.6))
        self.assertEqual(A.geometry(cfg, self.lay(orientation="portrait"), True), (1230, 1770, 30, 1.2))
        self.assertEqual(A.geometry(cfg, self.lay(orientation="portrait", scale=2), True), (1230, 1770, 30, 1.5))

    def test_saver_never_raises_the_resolution(self):
        cfg = A.config()
        self.assertEqual(A.geometry(cfg, self.lay(scale=1), True), (2360, 1640, 30, 1))       # 1.5, 1.2 > 1: keep, 30 Hz
        self.assertEqual(A.geometry(cfg, self.lay(resolution="1770x1230", scale=1.5), True), (1416, 984, 30, 1.2))     # 1180x820 at 1.2
        self.assertEqual(A.geometry(cfg, self.lay(resolution="1770x1230", scale=1.2), True), (1770, 1230, 30, 1.2))
        self.assertEqual(A.geometry(dict(cfg, saver_scale=1), self.lay(), True), (1475, 1025, 30, 1))   # the lightest
        self.assertEqual(A.geometry(dict(cfg, saver_scale=1), self.lay(scale=2), True), (1180, 820, 30, 1))

    def test_saver_scale_number_or_list(self):
        cfg = A.config()
        self.assertEqual(A.geometry(dict(cfg, saver_scale=1.5), self.lay(scale=2), True), (1770, 1230, 30, 1.5))
        self.assertEqual(A.geometry(dict(cfg, saver_scale=1.5), self.lay(), True), (2360, 1640, 30, 1.6))   # not whole: keep
        self.assertEqual(A.geometry(dict(cfg, saver_scale=[1.25, 1.2]), self.lay(), True), (1770, 1230, 30, 1.2))
        self.assertEqual(A.geometry(dict(cfg, saver_scale=None), self.lay(), True), (2360, 1640, 30, 1.6))
        self.assertEqual(A.geometry(dict(cfg, saver_scale=["x", True]), self.lay(), True), (2360, 1640, 30, 1.6))

    def test_saver_keeps_logical_size_for_every_valid_layout(self):
        cfg = A.config()
        for res in cfg["resolutions"]:
            for s in A.valid_scales(res):
                for o in ("landscape", "portrait"):
                    l = self.lay(resolution=res, scale=s, orientation=o)
                    fw, fh, _, fs = A.geometry(cfg, l, False)
                    sw, sh, sr, ss = A.geometry(cfg, l, True)
                    self.assertEqual((round(fw / fs), round(fh / fs)), (round(sw / ss), round(sh / ss)), l)
                    self.assertTrue(A.whole(sw / ss) and A.whole(sh / ss), l)
                    self.assertEqual(sr, 30)

    def test_valid_scales(self):
        self.assertEqual(A.valid_scales("2360x1640"), [1, 1.25, 1.6, 2])          # 2360/1.2, 2360/1.5 aren't whole
        self.assertEqual(A.valid_scales("1770x1230"), [1, 1.2, 1.25, 1.5, 2])     # 1770/1.6 isn't whole
        self.assertEqual(A.valid_scales("1180x820"), [1, 1.25, 2])                # 1180/1.2, 1.5, 1.6 aren't whole
        self.assertEqual(A.valid_scales("1640x2360"), [1, 1.25, 1.6, 2])          # portrait: the same scales
        for s in A.SCALES:                                                         # Hyprland's 1/120 steps
            self.assertTrue(A.whole(s * 120), s)

    def test_every_side(self):
        size = (1180, 820)
        mid = "desc:Acer M"
        self.assertEqual(A.place(self.docked, "IPAD", self.lay(anchor="eDP-1", side="right"), size), (7040, 120))
        self.assertEqual(A.place(self.docked, "IPAD", self.lay(anchor="desc:Acer L", side="left", offset=300), size), (-1180, 300))
        self.assertEqual(A.place(self.docked, "IPAD", self.lay(anchor=mid, side="top", offset=700), size), (3260, -820))
        self.assertEqual(A.place(self.docked, "IPAD", self.lay(anchor=mid, side="bottom"), size), (2560, 1440))

    def test_offset_is_clamped_so_they_touch(self):
        self.assertEqual(A.place(self.laptop, "IPAD", self.lay(anchor="eDP-1", side="right", offset=5000), (1180, 820)), (1920, 1199))
        self.assertEqual(A.place(self.laptop, "IPAD", self.lay(anchor="eDP-1", side="bottom", offset=-5000), (1180, 820)), (-1179, 1200))

    def test_missing_anchor_or_overlap_falls_back_right(self):
        self.assertEqual(A.place(self.laptop, "IPAD", self.lay(anchor="desc:Acer M", side="left"), (1180, 820)), (1920, 0))
        # below the left Acer, slid right under the middle one: fine; slid into the laptop: overlaps → fallback
        self.assertEqual(A.place(self.docked, "IPAD", self.lay(anchor="desc:Acer M", side="right"), (1180, 820)), (7040, 120))

    def test_setup_key(self):
        self.assertEqual(A.setup_key(self.docked), "docked")
        self.assertEqual(A.setup_key(self.laptop), "laptop")
        self.assertEqual(A.setup_key(self.laptop + [{"name": "IPAD"}]), "laptop")    # IPAD itself never makes it "docked"

    def test_check_layout(self):
        cfg = A.config()
        self.assertEqual(A.check_layout(cfg, self.lay()), "")
        self.assertEqual(A.check_layout(cfg, self.lay(scale=2)), "")
        self.assertIn("whole pixels", A.check_layout(cfg, self.lay(scale=1.5)))
        self.assertIn("whole pixels", A.check_layout(cfg, self.lay(resolution="1770x1230", scale=1.6)))
        self.assertIn("resolution", A.check_layout(cfg, self.lay(resolution="2732x2048")))
        self.assertIn("orientation", A.check_layout(cfg, self.lay(orientation="upside")))
        self.assertIn("side", A.check_layout(cfg, self.lay(side="behind")))
        self.assertIn("offset", A.check_layout(cfg, self.lay(offset="3")))
        self.assertIn("scale", A.check_layout(cfg, self.lay(scale="2")))

    def test_layout_saved_per_setup(self):
        cfg = A.config()
        A.LAYOUT.unlink(missing_ok=True)
        A.save_layout("docked", self.lay(anchor="desc:Acer L", side="left", offset=40))
        self.assertEqual(A.load_layout(cfg, "docked")["side"], "left")
        self.assertEqual(A.load_layout(cfg, "laptop"), A.layout_defaults(cfg))
        self.assertEqual(A.LAYOUT.stat().st_mode & 0o777, 0o600)
        A.write_json(A.LAYOUT, {"docked": {"scale": 1.5}})       # broken by hand: defaults, not a bad mode
        self.assertEqual(A.load_layout(cfg, "docked"), A.layout_defaults(cfg))
        A.LAYOUT.unlink(missing_ok=True)

    def test_spec_and_matching(self):
        spec, info = A.target_spec(A.config(), self.docked, False)
        self.assertEqual(spec, {"output": "IPAD", "mode": "2360x1640@60", "position": "7040x120", "scale": 1.6})
        self.assertEqual((info["logical"], info["stream"]), ("1475x1025", "2360x1640"))
        self.assertEqual(A.spec_lua(spec), '{ output = "IPAD", mode = "2360x1640@60", position = "7040x120", scale = 1.6 }')
        saver, sinfo = A.target_spec(A.config(), self.docked, True)
        self.assertEqual((saver["mode"], saver["scale"], sinfo["logical"]), ("1770x1230@30", 1.2, "1475x1025"))
        live = {"name": "IPAD", "width": 2360, "height": 1640, "x": 7040, "y": 120, "scale": 1.6, "refreshRate": 60.0}
        self.assertTrue(A.monitor_matches(live, spec))
        self.assertFalse(A.monitor_matches(dict(live, x=0), spec))
        self.assertFalse(A.monitor_matches(dict(live, refreshRate=30.0), spec))

    def test_layout_patch_numbers(self):
        self.assertEqual(A.normalize_layout_patch({"scale": 2.0, "offset": 40.0}), {"scale": 2, "offset": 40})
        self.assertEqual(A.normalize_layout_patch({"scale": 1.25}), {"scale": 1.25})


class Sunshine(unittest.TestCase):
    def test_conf_lan(self):
        c = A.render_conf(A.config(), "lan", "IPAD")
        self.assertIn("capture = wlr", c)
        self.assertIn("output_name = IPAD", c)
        self.assertIn("encoder = vaapi", c)
        self.assertIn("origin_web_ui_allowed = pc", c)
        self.assertIn("upnp = disabled", c)
        self.assertNotIn("max_bitrate", c)
        self.assertIsNone(re.search(r"\{[a-z_]+\}", c))      # every placeholder filled in

    def test_conf_link_caps_bitrate(self):
        self.assertIn("max_bitrate = 20000", A.render_conf(A.config(), "link", "IPAD"))

    def test_output_index(self):
        out = ("interface: 'wl_compositor', version: 6, name: 1\n"
               "interface: 'wl_output', version: 4, name: 73\n\tname: eDP-1\n\tdescription: BOE\n"
               "interface: 'zxdg_output_manager_v1', version: 3, name: 74\n\tname: 'IPAD'\n"
               "interface: 'wl_output', version: 4, name: 80\n\tname: DP-7\n"
               "interface: 'wl_output', version: 4, name: 99\n\tname: IPAD\n")
        orig = A.run
        try:
            A.run = FakeRun({("wayland-info",): (0, out, "")})
            self.assertEqual(A.output_index("IPAD"), 2)
            self.assertEqual(A.output_index("DP-7"), 1)
            self.assertEqual(A.output_index("HDMI-A-1"), -1)
        finally:
            A.run = orig


class Pairing(unittest.TestCase):
    def test_pick_the_only_request(self):
        self.assertEqual(A.pick_pairing([{"id": "a" * 32, "name": "x"}]), "a" * 32)

    def test_none_or_several_is_not_guessed(self):
        self.assertIsNone(A.pick_pairing([]))
        self.assertIsNone(A.pick_pairing(None))
        self.assertIsNone(A.pick_pairing([{"id": "a" * 32}, {"id": "b" * 32}]))
        self.assertIsNone(A.pick_pairing([{"name": "no id"}]))


class Band(unittest.TestCase):
    def setUp(self):
        self.orig = A.run
        A.BAND.unlink(missing_ok=True)

    def tearDown(self):
        A.run = self.orig
        A.BAND.unlink(missing_ok=True)

    def test_restore_reloads_from_disk(self):
        A.write_json(A.BAND, {"uuid": "u-1", "name": "eduroam", "band": "", "file": "/etc/x/eduroam.nmconnection"}, 0o600)
        f = FakeRun({("nmcli", "-g", "GENERAL.CON-UUID,GENERAL.CONNECTION"): (0, "u-1\neduroam", "")})
        A.run = f
        self.assertTrue(A.band_restore(reconnect=True))
        self.assertIn(["nmcli", "connection", "load", "/etc/x/eduroam.nmconnection"], f.calls)
        self.assertTrue(any(c[:4] == ["nmcli", "--wait", "30", "connection"] for c in f.calls))
        self.assertFalse(A.BAND.exists())

    def test_restore_falls_back_to_saved_value(self):
        A.write_json(A.BAND, {"uuid": "u-1", "name": "eduroam", "band": "a", "file": ""}, 0o600)
        f = FakeRun()
        A.run = f
        self.assertTrue(A.band_restore(reconnect=False))
        self.assertIn(["nmcli", "connection", "modify", "--temporary", "u-1", "802-11-wireless.band", "a"], f.calls)
        self.assertFalse(any("up" in c for c in f.calls))

    def test_failed_restore_keeps_the_record(self):
        A.write_json(A.BAND, {"uuid": "u-1", "band": "", "file": ""}, 0o600)
        A.run = FakeRun({("nmcli",): (1, "", "nope")})
        self.assertFalse(A.band_restore())
        self.assertTrue(A.BAND.exists())          # tried again at the next start or HUD login

    def test_nothing_to_restore(self):
        A.run = FakeRun()
        self.assertFalse(A.band_restore())

    def test_record_is_private(self):
        A.write_json(A.BAND, {"uuid": "u"}, 0o600)
        self.assertEqual(A.BAND.stat().st_mode & 0o777, 0o600)


class Stale(unittest.TestCase):
    def setUp(self):
        self.orig = (A.run, A.NET_RUN)
        A.NET_RUN = Path(TMP) / "netrun"
        A.NET_RUN.mkdir(exist_ok=True)

    def tearDown(self):
        A.run, A.NET_RUN = self.orig
        A.BAND.unlink(missing_ok=True)
        A.STATE.unlink(missing_ok=True)

    def test_clean_state_does_nothing(self):
        A.set_state(_merge=False, state="off")
        f = FakeRun({("systemctl", "--user", "is-active"): (3, "inactive", "")})
        A.run = f
        A.cleanup(stale=True)
        self.assertEqual([c for c in f.calls if c[0] in ("sudo", "nmcli", "hyprctl")], [])

    def test_crash_leftovers_are_undone(self):
        A.set_state(_merge=False, state="on", path="link24")
        A.write_json(A.BAND, {"uuid": "u-1", "band": "", "file": "/etc/x/e.nmconnection"}, 0o600)
        (A.NET_RUN / "link.up").write_text("1 2412")
        f = FakeRun({("systemctl", "--user", "is-active"): (3, "inactive", ""),
                     ("hyprctl", "monitors"): (0, "[]", "")})
        A.run = f
        A.cleanup(stale=True)
        self.assertIn(["nmcli", "connection", "load", "/etc/x/e.nmconnection"], f.calls)
        self.assertEqual(A.state()["state"], "off")
        self.assertFalse(A.BAND.exists())
        (A.NET_RUN / "link.up").unlink()

    def test_running_service_is_left_alone(self):
        A.set_state(_merge=False, state="on")
        f = FakeRun({("systemctl", "--user", "is-active"): (0, "active", "")})
        A.run = f
        A.cleanup(stale=True)
        self.assertEqual(A.state()["state"], "on")

# The raw stderr of a real failure (tailscale up without operator rights): two lines, a command line
RAW_TAILNET = ("se 'sudo tailscale up --accept-dns=false --accept-routes=false --ssh=false --exit-node= "
               "--advertise-exit-node=false --timeout=25s'.\nTo not require root, use 'sudo tailscale set --operator=$USER' once.")


class Failures(unittest.TestCase):
    """Every failure: a code from failures.json, a one-line summary (≤ 60), a tile word (≤ 13); the raw
    error only in the journal and last-error, never in state.json, the card or what Orrin reads."""
    def setUp(self):
        A.set_state(_merge=False, state="off")
        A.LAST_ERROR.unlink(missing_ok=True)

    def test_table_is_short_and_one_line(self):
        table = A.failures()
        raw = json.loads((HERE / "failures.json").read_text())
        self.assertEqual(set(table), {k for k in raw if not k.startswith("_")})
        for code, f in table.items():
            with self.subTest(code=code):
                self.assertEqual(set(f), {"summary", "tile", "fix"})
                self.assertTrue(f["summary"].startswith("iPad screen: "), f["summary"])
                self.assertLessEqual(len(f["summary"]), A.SUMMARY_MAX)
                self.assertLessEqual(len(f["tile"]), A.TILE_MAX)
                self.assertGreater(len(f["tile"]), 0)
                for v in f.values():
                    self.assertNotIn("\n", v)
        for stage, code in A.STAGE_CODES.items():          # every stage lands on a real code
            self.assertIn(code, table, stage)

    def test_codes(self):
        cases = [
            ("tailnet", RAW_TAILNET, "tailnet_operator"),
            ("tailnet", "Tailscale needs a login: run alchemos-ipad tailnet-login\nNeedsLogin", "tailnet_login"),
            ("tailnet", "context deadline exceeded", "tailnet"),
            ("link", f"{A.HELPER} not installed (see the sudo block in the README)", "helper_missing"),
            ("lan", "sudo: a password is required", "helper_denied"),
            ("tailnet", "sudo: a password is required", "helper_denied"),
            ("link", "hostapd: failed to start", "hotspot"),
            ("link24", "the network has no 2.4 GHz access point here", "band24"),
            ("lan", "iptables: no chain", "lan"),
            ("nopath", "no way to reach the iPad here", "no_path"),
            ("sunshine", "the IPAD output isn't visible to Wayland clients (wayland-info)", "sunshine_output"),
            ("sunshine", "Sunshine didn't start: Job failed", "sunshine"),
            ("hyprland", "Hyprland isn't answering", "hyprland"),
            ("output", "couldn't create the IPAD output: error", "output"),
            ("monitor", "Hyprland refused the monitor rule", "monitor_rule"),
            ("service", "Unit alchemos-ipad.service not found.", "service"),
            ("mystery", "boom", "unknown"),
        ]
        for stage, raw, code in cases:
            with self.subTest(stage=stage, code=code):
                self.assertEqual(A.failure_code(stage, raw), code)
                f = A.failure(stage, raw)
                self.assertEqual(f["code"], code)
                self.assertEqual(f["summary"], A.failures()[code]["summary"])
                self.assertEqual(f["raw"], raw)

    def test_where_it_failed_wins(self):
        # output_up() says "monitor" inside its text; the supervisor only knows it was the screen step
        self.assertEqual(A.failure("output", A.Failed("Hyprland refused the monitor rule", "monitor"))["code"], "monitor_rule")
        self.assertEqual(A.failure("net", tried=[("link24", A.Failed("hotspot down", "link"))])["code"], "hotspot")

    def test_one_path_tried_keeps_its_own_code(self):
        f = A.failure("net", tried=[("tailnet", A.Failed(RAW_TAILNET, "tailnet"))])
        self.assertEqual((f["code"], f["summary"]), ("tailnet_operator", "iPad screen: Tailscale needs operator rights"))
        self.assertIn("TAILNET: se 'sudo tailscale up", f["raw"])

    def test_several_paths(self):
        f = A.failure("net", tried=[("link", "hostapd: failed"), ("tailnet", RAW_TAILNET)])
        self.assertEqual(f["code"], "all_paths")
        self.assertEqual(f["summary"], "iPad screen: no network path (hotspot, Tailscale failed)")
        self.assertEqual(f["fix"], A.failures()["hotspot"]["fix"])         # the first path's fix
        self.assertEqual(f["raw"].splitlines()[0], "LINK: hostapd: failed")
        f = A.failure("net", tried=[("lan", "x"), ("link", "y"), ("tailnet", "z")])
        self.assertEqual(f["summary"], "iPad screen: no network path (every way failed)")   # 62 chars otherwise
        self.assertLessEqual(len(f["summary"]), A.SUMMARY_MAX)
        missing = f"{A.HELPER} not installed (see the sudo block in the README)"
        f = A.failure("net", tried=[("link", missing), ("tailnet", missing)])
        self.assertEqual(f["code"], "helper_missing")                       # the same cause everywhere

    def test_toast_body(self):
        self.assertEqual(A.toast_body("iPad screen: couldn't start the hotspot"), "Couldn't start the hotspot")
        self.assertEqual(A.toast_body("odd"), "Odd")
        for f in A.failures().values():
            self.assertLessEqual(len(A.toast_body(f["summary"])), A.SUMMARY_MAX - len("iPad screen: "))

    def test_supervisor_failure_shows_only_the_summary(self):
        f = FakeRun()
        A.run = f
        sv = A.Supervisor.__new__(A.Supervisor)
        sv.fail(A.failure("net", tried=[("tailnet", A.Failed(RAW_TAILNET, "tailnet"))]))
        s = A.state()
        self.assertEqual((s["state"], s["code"], s["error"], s["tile"]),
                         ("error", "tailnet_operator", "iPad screen: Tailscale needs operator rights", "Tailscale"))
        for k in A.NO_ERROR:
            self.assertNotIn("\n", s[k], k)
        self.assertNotIn("tailscale up", json.dumps(s))                     # the raw text isn't in state.json
        self.assertIn("tailscale up", A.read_json(A.LAST_ERROR)["raw"])     # it is in last-error
        toast = [c for c in f.calls if c[0] == "systemd-run"]
        self.assertEqual(len(toast), 1)
        self.assertIn("notify-send", toast[0][toast[0].index("-c") + 1])
        self.assertIn("Tailscale needs operator rights", toast[0])
        self.assertFalse(any("tailscale up" in a for a in toast[0]))       # nor in the card

    def test_cleanup_keeps_the_failure(self):
        A.run = FakeRun({("hyprctl", "monitors"): (0, "[]", "")})
        A.set_state(_merge=False, state="error", **A.report(A.failure("link", "hostapd: failed"), notify=False))
        A.cleanup()
        s = A.state()
        self.assertEqual((s["state"], s["code"], s["error"], s["tile"]), ("off", "hotspot", "iPad screen: couldn't start the hotspot", "no hotspot"))
        A.cleanup()                     # ExecStopPost runs it again: still there
        self.assertEqual((A.state()["state"], A.state()["code"]), ("off", "hotspot"))

    def test_off_after_a_good_run_clears_it(self):
        A.run = FakeRun({("hyprctl", "monitors"): (0, "[]", "")})
        A.set_state(_merge=False, state="on", path="lan", **A.NO_ERROR)
        A.cleanup()
        self.assertEqual({k: A.state()[k] for k in A.NO_ERROR}, A.NO_ERROR)

    def test_success_clears_it(self):
        A.set_state(_merge=False, state="off", code="hotspot", error="x", tile="y", fix="z")
        A.set_state(state="on", **A.NO_ERROR)
        self.assertEqual({k: A.state()[k] for k in A.NO_ERROR}, A.NO_ERROR)

    def test_service_start_failure(self):
        A.run = FakeRun({("systemctl", "--user", "is-active"): (3, "inactive", ""),
                         ("systemctl", "--user", "start"): (5, "", "Unit alchemos-ipad.service not found."),
                         ("hyprctl", "monitors"): (0, "[]", "")})
        self.assertEqual(A.cmd_on(), 1)
        self.assertEqual((A.state()["code"], A.state()["error"]), ("service", "iPad screen: its service didn't start"))

    def test_last_error_and_verbose_status(self):
        import contextlib, io
        A.run = FakeRun({("systemctl", "--user", "is-active"): (3, "inactive", "")})
        A.report(A.failure("tailnet", A.Failed(RAW_TAILNET, "tailnet")), notify=False)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            A.cmd_last_error()
        out = buf.getvalue()
        self.assertTrue(out.startswith("iPad screen: Tailscale needs operator rights"))
        self.assertIn("Fix: Run once: sudo tailscale set --operator=$USER", out)
        self.assertIn("--advertise-exit-node=false", out)                   # the raw error, in full
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            A.cmd_status(verbose=True)
        self.assertEqual(json.loads(buf.getvalue())["last_error"]["code"], "tailnet_operator")
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            A.cmd_status()
        self.assertNotIn("last_error", json.loads(buf.getvalue()))

def ws_json(*rows):
    """hyprctl workspaces -j rows: (name, monitor, windows)."""
    return json.dumps([{"name": n, "monitor": m, "windows": w, **({} if n.startswith("special:") else {"id": int(n)})}
                       for n, m, w in rows])


MONS = json.dumps([{"name": "eDP-1", "description": "", "x": 0, "y": 0, "width": 1920, "height": 1200, "scale": 1},
                   {"name": "IPAD", "description": "", "x": 1920, "y": 0, "width": 2360, "height": 1640, "scale": 1.6}])


class ClientLinkRules(unittest.TestCase):
    """Moonlight gone → park after the grace, back → restore, none for long → off."""
    def test_disconnect_park_reconnect_restore(self):
        L = A.ClientLink(10, 600, now=0)
        self.assertEqual((L.state, L.due(5)), ("waiting", ""))
        L.event("connected", 20)
        self.assertEqual((L.state, L.due(30)), ("connected", ""))
        L.event("disconnected", 100)
        self.assertEqual((L.state, L.due(105), L.due(110)), ("disconnected", "", "park"))
        L.parked = True
        self.assertEqual(L.due(200), "")                       # parked: wait
        L.event("connected", 210)
        self.assertEqual(L.due(211), "restore")
        L.parked = False
        self.assertEqual(L.due(212), "")

    def test_no_client_at_all_parks_then_turns_off(self):
        L = A.ClientLink(10, 600, now=0)
        self.assertEqual(L.due(10), "park")                    # nothing stranded before the first connect either
        L.parked = True
        self.assertEqual((L.due(599), L.due(600)), ("", "off"))

    def test_idle_counts_from_the_last_disconnect(self):
        L = A.ClientLink(10, 600, now=0)
        L.event("connected", 500)
        self.assertEqual(L.due(5000), "")                      # connected: never idle
        L.event("disconnected", 5000)
        L.parked = True
        self.assertEqual((L.due(5599), L.due(5600)), ("", "off"))

    def test_idle_zero_never_turns_off(self):
        L = A.ClientLink(10, 0, now=0)
        L.parked = True
        self.assertEqual(L.due(10 ** 6), "")

    def test_a_second_disconnect_doesnt_restart_the_clock(self):
        L = A.ClientLink(10, 600, now=0)
        L.event("connected", 1)
        L.event("disconnected", 2)
        L.event("disconnected", 300)                          # Sunshine restarting, say
        self.assertEqual(L.since, 2)

    def test_log_lines(self):
        lines = ["[2026-12-01 19:01:32.127]: Info: New streaming session started [active sessions: 1]",
                 "[2026-12-01 19:01:32.177]: Info: CLIENT CONNECTED",
                 "[2026-12-01 19:09:10.219]: Warning: sendmsg() failed: 101",
                 "[2026-12-01 19:09:13.642]: Info: CLIENT DISCONNECTED",
                 "[2026-12-01 19:09:19.851]: Info: Terminate handler called"]
        self.assertEqual(A.client_events(lines), ["connected", "disconnected", "disconnected"])

    def test_log_follower_reads_new_lines_and_new_files(self):
        log = Path(TMP) / "follow.log"
        log.write_text("a\nCLIENT CONNECTED\npart")
        f = A.LogFollower(log)
        self.assertEqual(f.lines(), ["a", "CLIENT CONNECTED"])     # "part" isn't finished yet
        self.assertFalse(f.restarted)
        with open(log, "a") as fh:
            fh.write("ial\nCLIENT DISCONNECTED\n")
        self.assertEqual(f.lines(), ["partial", "CLIENT DISCONNECTED"])
        self.assertEqual(f.lines(), [])
        log.rename(log.with_suffix(".log.1"))                      # Sunshine restarted: a new file
        log.write_text("CLIENT CONNECTED\n")
        self.assertEqual(f.lines(), ["CLIENT CONNECTED"])
        self.assertTrue(f.restarted)


class Parking(unittest.TestCase):
    """park() / unpark() / the supervisor's follow_client(), against a fake Hyprland."""
    def setUp(self):
        A.set_state(_merge=False, state="on")
        A.SUNSHINE_LOG.parent.mkdir(parents=True, exist_ok=True)
        A.SUNSHINE_LOG.write_text("")
        self.wss = [("10", "IPAD", 2), ("4", "IPAD", 1), ("11", "IPAD", 0), ("special:music", "IPAD", 1), ("1", "eDP-1", 3)]

    def tearDown(self):                            # park() writes monitor.lua: no leftovers for the other tests
        A.MONITOR_LUA.unlink(missing_ok=True)
        (A.RUNTIME / "monitor.json").unlink(missing_ok=True)
        A.set_state(_merge=False, state="off")

    def fake(self, hud_ok=True):
        def ws(cmd):
            return 0, ws_json(*self.wss), ""
        def ev(cmd):                                 # moves happen: the fake Hyprland follows them
            for n, to in re.findall(r'workspace = "([^"]+)", monitor = "([^"]+)"', cmd[2]):
                self.wss = [(a, to if a == n else m, w) for a, m, w in self.wss]
            return 0, "ok", ""
        def hud(cmd):
            if not hud_ok:
                return 1, "", "No running instances"
            return ev(["hyprctl", "eval", " ".join(f'workspace = "{n}", monitor = "eDP-1"' for n in A.on_output(json.loads(ws_json(*self.wss)), "IPAD"))])[0], "ok", ""
        return FakeRun({("hyprctl", "workspaces"): ws, ("hyprctl", "monitors"): (0, MONS, ""),
                        ("hyprctl", "eval"): ev, ("qs", "ipc", "call", "hotplug"): hud})

    def where(self):
        return {n: m for n, m, _ in self.wss}

    def test_home_screen(self):
        mons = json.loads(MONS)
        self.assertEqual(A.home_screen(mons, "IPAD"), "eDP-1")
        self.assertEqual(A.home_screen([m for m in mons if m["name"] == "IPAD"], "IPAD"), "")   # nowhere to go

    def test_park_through_the_hud_then_restore_only_those(self):
        f = self.fake()
        A.run = f
        cfg = A.config()
        names, to = A.park(cfg, json.loads(MONS))
        self.assertEqual((names, to), (["10", "4"], "eDP-1"))       # not the empty one, not the special one
        self.assertIn(["qs", "ipc", "call", "hotplug", "park", "IPAD"], f.calls)
        self.assertIn(["hyprctl", "eval", "if alchemos_ws10 then alchemos_ws10:set_enabled(false) end"], f.calls)
        self.assertIn("parked = true", A.MONITOR_LUA.read_text())
        self.assertEqual(self.where(), {"10": "eDP-1", "4": "eDP-1", "11": "IPAD", "special:music": "IPAD", "1": "eDP-1"})
        back = A.unpark(cfg, names)
        self.assertEqual(back, ["10", "4"])
        self.assertEqual(self.where()["1"], "eDP-1")               # never one that didn't come from IPAD
        self.assertEqual((self.where()["10"], self.where()["4"]), ("IPAD", "IPAD"))
        self.assertIn(["hyprctl", "eval", "if alchemos_ws10 then alchemos_ws10:set_enabled(true) end"], f.calls)
        self.assertNotIn("parked", A.MONITOR_LUA.read_text())

    def test_park_without_the_hud_moves_directly(self):
        A.run = self.fake(hud_ok=False)
        A.park(A.config(), json.loads(MONS))
        self.assertEqual((self.where()["10"], self.where()["4"]), ("eDP-1", "eDP-1"))

    def test_workspace_10_comes_back_even_if_it_was_made_elsewhere(self):
        A.run = self.fake()
        self.wss = [("10", "eDP-1", 1), ("1", "eDP-1", 3)]          # Super + 0 while parked: 10 made on the laptop
        self.assertEqual(A.unpark(A.config(), []), ["10"])
        self.assertEqual(self.where(), {"10": "IPAD", "1": "eDP-1"})

    def supervisor(self, now):
        sv = A.Supervisor.__new__(A.Supervisor)
        sv.cfg, sv.stop, sv.parked, sv.idle_off, sv.watching = A.config(), A.threading.Event(), [], False, True
        sv.log = A.LogFollower(A.SUNSHINE_LOG)
        sv.link = A.ClientLink(10, 600, now)
        return sv

    def say(self, *lines):
        with open(A.SUNSHINE_LOG, "a") as fh:
            fh.write("".join(f"[2026-12-01 19:00:00.000]: Info: {l}\n" for l in lines))

    def test_disconnect_rehome_reconnect_restore_idle_off(self):
        f = self.fake()
        A.run = f
        mons = json.loads(MONS)
        sv = self.supervisor(0)
        self.say("CLIENT CONNECTED")
        sv.follow_client(mons, now=1)
        self.assertEqual((A.state()["link"], self.where()["10"]), ("connected", "IPAD"))
        self.say("CLIENT DISCONNECTED")
        sv.follow_client(mons, now=100)
        self.assertEqual((A.state()["link"], self.where()["10"]), ("disconnected", "IPAD"))    # within the grace
        sv.follow_client(mons, now=110)
        self.assertEqual((self.where()["10"], self.where()["4"]), ("eDP-1", "eDP-1"))          # re-homed
        self.assertEqual(A.state()["parked"], ["10", "4"])
        self.assertFalse(sv.stop.is_set())                          # the output and Sunshine keep running
        self.say("CLIENT CONNECTED")
        sv.follow_client(mons, now=150)
        self.assertEqual((A.state()["link"], A.state()["parked"]), ("connected", []))
        self.assertEqual((self.where()["10"], self.where()["4"], self.where()["1"]), ("IPAD", "IPAD", "eDP-1"))
        self.say("CLIENT DISCONNECTED")
        sv.follow_client(mons, now=200)
        sv.follow_client(mons, now=210)
        self.assertEqual(self.where()["10"], "eDP-1")
        sv.follow_client(mons, now=799)
        self.assertFalse(sv.stop.is_set())
        sv.follow_client(mons, now=800)                             # 10 min with no client
        self.assertTrue(sv.stop.is_set() and sv.idle_off)

    def test_sunshine_restart_counts_as_a_disconnect(self):
        A.run = self.fake()
        sv = self.supervisor(0)
        self.say("CLIENT CONNECTED")
        sv.follow_client(json.loads(MONS), now=1)
        A.SUNSHINE_LOG.rename(A.SUNSHINE_LOG.with_suffix(".log.1"))
        A.SUNSHINE_LOG.write_text("[x]: Info: Sunshine version: 2026.1127\n")
        sv.follow_client(json.loads(MONS), now=50)
        self.assertEqual(A.state()["link"], "disconnected")

    def test_quiet_log_level_watches_nothing(self):
        A.run = self.fake()
        sv = self.supervisor(0)
        sv.watching = False
        sv.follow_client(json.loads(MONS), now=10 ** 6)
        self.assertEqual((sv.stop.is_set(), self.where()["10"]), (False, "IPAD"))

    def test_settings_have_defaults(self):
        self.assertEqual((A.DEFAULTS["disconnect_grace_s"], A.DEFAULTS["idle_off_min"]), (10, 10))
        cfg = json.loads((HERE / "config.json").read_text())
        self.assertEqual((cfg["disconnect_grace_s"], cfg["idle_off_min"]), (10, 10))

class LayoutWhileOff(unittest.TestCase):
    """Settings → Display edits IPAD while it's off: `layout get` / `layout set` save for next time and
    never touch the (missing) output."""
    def test_set_while_off_saves_without_applying(self):
        import contextlib, io
        A.set_state(_merge=False, state="off")
        A.LAYOUT.unlink(missing_ok=True)
        f = FakeRun({("hyprctl", "monitors"): (0, json.dumps([{"name": "eDP-1", "description": "", "x": 0, "y": 0,
                                                                  "width": 1920, "height": 1200, "scale": 1}]), "")})
        A.run = f
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = A.cmd_layout(["set", json.dumps({"orientation": "portrait", "scale": 2})])
        out = json.loads(buf.getvalue())
        self.assertEqual((rc, out["ok"], out["on"], out["layout"]["orientation"], out["layout"]["scale"]), (0, True, False, "portrait", 2))
        self.assertEqual(A.read_json(A.LAYOUT)["laptop"]["orientation"], "portrait")
        self.assertFalse([c for c in f.calls if c[:2] == ["hyprctl", "eval"]])     # nothing applied
        A.LAYOUT.unlink(missing_ok=True)


if __name__ == "__main__":
    unittest.main(verbosity=1)
