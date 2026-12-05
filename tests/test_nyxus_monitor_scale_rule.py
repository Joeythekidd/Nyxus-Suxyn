"""Decision 37: a new screen gets `auto` scale, except one that reports no physical size, which gets 100%.
Run: python3 -m unittest tests.test_nyxus_monitor_scale_rule"""
import json, os, subprocess, sys, tempfile, unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / "bin" / "nyxus-monitor-plan"
EDP = {"id": 0, "name": "eDP-1", "width": 1920, "height": 1200, "refreshRate": 165.0, "x": 0, "y": 0,
       "scale": 1.0, "transform": 0, "disabled": False, "physicalWidth": 340, "physicalHeight": 220}
TV = {"id": 1, "name": "HDMI-A-1", "width": 1920, "height": 1080, "refreshRate": 60.0, "x": 1920, "y": 0,
      "scale": 2.0, "transform": 0, "disabled": False, "physicalWidth": 0, "physicalHeight": 0, "mirrorOf": "none"}
MON = dict(TV, name="DP-2", id=2, physicalWidth=600, physicalHeight=340)


class T(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.conf = Path(self.tmp.name) / "nyxus-monitors.conf"
        self.env = dict(os.environ, NYXUS_MONITOR_CONF=str(self.conf))

    def tearDown(self):
        self.tmp.cleanup()

    def settle(self, monitors, name, conf=None, extra=()):
        if conf is not None:
            self.conf.write_text(conf)
        names = name.split() if name else []
        args = (["--settle-new", *names] if names else []) + list(extra)
        return subprocess.run([sys.executable, str(TOOL), *args, "--dry-run",
                               "--monitors", json.dumps(monitors)], env=self.env, capture_output=True, text=True)

    @staticmethod
    def keywords(out):
        return [k.strip() for k in out.split(";") if "keyword monitor" in k]

    def test_no_physical_size_gets_100_percent(self):
        r = self.settle([EDP, TV], "HDMI-A-1")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,1920x0,1.000000", r.stdout)
        self.assertNotIn("eDP-1", r.stdout)

    def test_a_screen_with_a_size_keeps_auto(self):
        r = self.settle([EDP, MON], "DP-2")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("keyword", r.stdout)

    def test_users_kept_choice_wins(self):
        r = self.settle([EDP, TV], "HDMI-A-1",
                        "monitor = HDMI-A-1, 1920x1080@60.00, 1920x0, 2.000000\nmonitor = , preferred, auto, auto\n")
        self.assertNotIn("keyword", r.stdout)

    def test_already_100_percent_is_left_alone(self):
        r = self.settle([EDP, dict(TV, scale=1.0)], "HDMI-A-1")
        self.assertNotIn("keyword", r.stdout)

    # ---- round 2 (Gate 2 D1/D4 + the gap note): several names in one call, every screen at start, packing

    def test_two_screens_from_one_dock_are_both_settled(self):
        b = dict(TV, name="DP-3", id=2, x=2880)        # Hyprland put it right of HDMI-A-1 at 2x (960 wide)
        r = self.settle([EDP, TV, b], "HDMI-A-1 DP-3")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,1920x0,1.000000", r.stdout)
        # HDMI-A-1 is now 1920 wide: DP-3 moves to its right edge instead of overlapping it
        self.assertIn("keyword monitor DP-3,1920x1080@60.00,3840x0,1.000000", r.stdout)
        ks = self.keywords(r.stdout)
        self.assertTrue(ks[0].startswith("keyword monitor DP-3"), ks)   # rightmost first

    def test_settle_all_at_start_fixes_a_screen_that_was_already_there(self):
        r = self.settle([EDP, TV], "", extra=["--settle-all"],
                        conf="monitor = eDP-1, 1920x1200@165, 0x0, 1\nmonitor = , preferred, auto, auto\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,1920x0,1.000000", r.stdout)
        self.assertIn("eDP-1: scale left as it is", r.stdout)

    def test_kept_screen_never_moves_and_a_loose_one_does_not_land_on_it(self):
        kept = dict(TV, scale=2.0)                       # kept at 200 %: 960 wide, 1920..2880
        new = dict(TV, name="HDMI-A-2", id=3, x=3840)    # a gap was left after it
        r = self.settle([EDP, kept, new], "HDMI-A-2",
                        "monitor = HDMI-A-1, 1920x1080@60.00, 1920x0, 2.000000\nmonitor = , preferred, auto, auto\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("keyword monitor HDMI-A-2,1920x1080@60.00,2880x0,1.000000", r.stdout)
        self.assertNotIn("HDMI-A-1,", r.stdout)

    def test_sized_neighbour_moves_but_keeps_its_scale(self):
        mon = dict(MON, x=2880, scale=1.5)              # sized screen keeps auto scale, only its place changes
        r = self.settle([EDP, TV, mon], "HDMI-A-1")
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,1920x0,1.000000", r.stdout)
        self.assertIn("keyword monitor DP-2,1920x1080@60.00,3840x0,1.500000", r.stdout)

    def test_rotated_screen_packs_by_its_turned_width(self):
        tall = dict(TV, transform=1, scale=2.0)          # 1080 wide once turned, 540 at 2x
        nxt = dict(MON, x=1920 + 540, scale=1.0)
        r = self.settle([EDP, tall, nxt], "HDMI-A-1")
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,1920x0,1.000000,transform,1", r.stdout)
        self.assertIn("keyword monitor DP-2,1920x1080@60.00,3000x0,1.000000", r.stdout)

    def test_ordinary_names_do_nothing(self):
        # what the old shell sent on every title or workspace event: never a keyword
        for junk in ("2", "Settings — Display", "Titler-One"):
            r = self.settle([EDP, TV], junk)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertNotIn("keyword", r.stdout, junk)

    def test_mirrored_and_disabled_are_left_alone(self):
        r = self.settle([EDP, dict(TV, mirrorOf="eDP-1"), dict(MON, name="DP-4", disabled=True)], "HDMI-A-1 DP-4")
        self.assertNotIn("keyword", r.stdout)


if __name__ == "__main__":
    unittest.main()
