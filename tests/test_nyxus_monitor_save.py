"""nyxus-monitor-save: what gets written for one screen, two screens, a screen that is off.
Run: python3 -m unittest tests.test_nyxus_monitor_save
A fake `hyprctl` on PATH answers `monitors -j` from a JSON file, so no compositor is needed."""
import json, os, subprocess, sys, tempfile, unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / "bin" / "nyxus-monitor-save"
SHIM = '#!/bin/sh\ncat "$FAKE_MONITORS"\n'
EDP = {"name": "eDP-1", "width": 1920, "height": 1200, "refreshRate": 165.003, "x": 0, "y": 0,
       "scale": 1.0, "transform": 0, "disabled": False}
EXT = {"name": "HDMI-A-1", "width": 3840, "height": 2160, "refreshRate": 60.0, "x": 1920, "y": 0,
       "scale": 1.5, "transform": 1, "disabled": False}


class T(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        (t / "bin").mkdir()
        shim = t / "bin" / "hyprctl"
        shim.write_text(SHIM)
        shim.chmod(0o755)
        self.mon = t / "monitors.json"
        self.conf = t / "hypr" / "nyxus-monitors.conf"
        self.env = dict(os.environ, PATH=f"{t / 'bin'}:{os.environ['PATH']}",
                        FAKE_MONITORS=str(self.mon), NYXUS_MONITOR_CONF=str(self.conf))

    def tearDown(self):
        self.tmp.cleanup()

    def run_tool(self, monitors, *args):
        self.mon.write_text(json.dumps(monitors))
        return subprocess.run([sys.executable, str(TOOL), *args], env=self.env,
                              capture_output=True, text=True)

    def rules(self):
        return [l for l in self.conf.read_text().splitlines() if l.startswith("monitor")]

    def test_one_screen_then_catch_all(self):
        r = self.run_tool([EDP])
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.rules(), ["monitor = eDP-1, 1920x1200@165.00, 0x0, 1.000000",
                                        "monitor = , preferred, auto, auto"])

    def test_two_screens_keep_position_scale_rotation(self):
        self.assertEqual(self.run_tool([EDP, EXT]).returncode, 0)
        self.assertEqual(self.rules()[1], "monitor = HDMI-A-1, 3840x2160@60.00, 1920x0, 1.500000, transform, 1")
        self.assertEqual(self.rules()[-1], "monitor = , preferred, auto, auto")

    def test_mirror_is_kept_by_name_not_by_id(self):
        # hyprctl reports the source by id; the rule must name it
        a = dict(EDP, id=0, mirrorOf="none")
        b = dict(EXT, id=1, mirrorOf="0")
        self.assertEqual(self.run_tool([a, b]).returncode, 0)
        self.assertTrue(self.rules()[1].endswith(", mirror, eDP-1"), self.rules()[1])
        self.assertNotIn("mirror", self.rules()[0])
        gone = dict(EXT, id=1, mirrorOf="7")                      # its source is not connected any more
        self.assertEqual(self.run_tool([a, gone]).returncode, 0)
        self.assertNotIn("mirror", "\n".join(self.rules()))

    def test_plan_turns_a_mirror_id_back_into_a_name(self):
        plan = TOOL.parent / "nyxus-monitor-plan"
        a = dict(EDP, id=0, mirrorOf="none")
        b = dict(EXT, id=1, mirrorOf="0")
        r = subprocess.run([sys.executable, str(plan), "--monitors", json.dumps([a, b]), "--batch"],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("keyword monitor HDMI-A-1,3840x2160@60.00,1920x0,1.500000,transform,1,mirror,eDP-1", r.stdout)

    def test_no_line_ever_switches_a_connector_off_unasked(self):
        # the old shipped file carried `monitor = HDMI-A-1, disable`; a save replaces the whole file
        self.conf.parent.mkdir(parents=True)
        self.conf.write_text("monitor = eDP-1, 1920x1200@165, 0x0, 1\nmonitor = HDMI-A-1, disable\n")
        self.assertEqual(self.run_tool([EDP]).returncode, 0)
        self.assertNotIn("disable", "\n".join(self.rules()))
        # and a screen that is switched off right now (it is in `monitors all`) gets no line either
        off = dict(EXT, disabled=True)
        self.assertEqual(self.run_tool([EDP, off]).returncode, 0)
        self.assertEqual(self.rules(), ["monitor = eDP-1, 1920x1200@165.00, 0x0, 1.000000",
                                        "monitor = , preferred, auto, auto"])

    def test_check_and_print_write_nothing(self):
        r = self.run_tool([EDP], "--print")
        self.assertEqual(r.returncode, 0)
        self.assertIn("monitor = , preferred, auto, auto", r.stdout)
        self.assertFalse(self.conf.exists())
        self.assertEqual(self.run_tool([EDP], "--check").returncode, 1)      # no file yet
        self.assertEqual(self.run_tool([EDP]).returncode, 0)
        self.assertEqual(self.run_tool([EDP], "--check").returncode, 0)
        self.assertEqual(self.run_tool([EDP, EXT], "--check").returncode, 1)  # a screen was added since

    def test_bad_answer_leaves_the_file_alone(self):
        self.assertEqual(self.run_tool([EDP]).returncode, 0)
        before = self.conf.read_text()
        self.mon.write_text("not json")
        r = subprocess.run([sys.executable, str(TOOL)], env=self.env, capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(self.conf.read_text(), before)


if __name__ == "__main__":
    unittest.main()
