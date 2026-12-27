"""Decision 37: a new screen gets `auto` scale, except one that reports no physical size, which gets 100%.
Run: python3 -m unittest tests.test_nyxus_monitor_scale_rule"""
import importlib.machinery, importlib.util, itertools, json, os, subprocess, sys, tempfile, unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / "bin" / "nyxus-monitor-plan"
sys.dont_write_bytecode = True          # the tree must stay clean (test_repo_clean)
_loader = importlib.machinery.SourceFileLoader("monitor_plan", str(TOOL))
PLAN = importlib.util.module_from_spec(importlib.util.spec_from_loader("monitor_plan", _loader))
_loader.exec_module(PLAN)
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
        # the laptop screen has no line either: left out, Hyprland would move it to the right of the TV
        self.assertIn("keyword monitor eDP-1,1920x1200@165.00,0x0,1.000000", r.stdout)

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

    # ---- T-0140: one screen line makes Hyprland move every screen that has none to the right of it, so all go in

    def test_sized_screen_before_a_no_size_one_leaves_no_gap(self):
        dp2 = dict(MON, x=1920, scale=2.0)               # 960 wide, 1920..2880, stays where it is
        r = self.settle([EDP, dp2, dict(TV, x=2880)], "HDMI-A-1")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(self.keywords(r.stdout)), 3, r.stdout)
        self.assertIn("keyword monitor eDP-1,1920x1200@165.00,0x0,1.000000", r.stdout)
        self.assertIn("keyword monitor DP-2,1920x1080@60.00,1920x0,2.000000", r.stdout)
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,2880x0,1.000000", r.stdout)

    def test_first_screen_saved_the_others_are_all_placed(self):
        dp2 = dict(MON, x=1920, scale=2.0)
        r = self.settle([EDP, dp2, dict(TV, x=2880)], "HDMI-A-1",
                        "monitor = eDP-1, 1920x1200@165, 0x0, 1\nmonitor = , preferred, auto, auto\n")
        self.assertIn("keyword monitor DP-2,1920x1080@60.00,1920x0,2.000000", r.stdout)
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,2880x0,1.000000", r.stdout)
        self.assertNotIn("eDP-1,", r.stdout)             # a saved screen is never touched

    def test_nothing_to_change_sends_nothing(self):
        r = self.settle([EDP, dict(MON, x=1920, scale=2.0), dict(TV, x=2880, scale=1.0)], "HDMI-A-1")
        self.assertNotIn("keyword", r.stdout)

    # ---- T-0140 F8: a screen went away (--close-gaps)

    MID = dict(MON, x=1920, scale=1.0)                                       # 1920..3840
    END = dict(MON, name="DP-3", id=3, x=3840, scale=1.0)

    def places(self, out):
        return {k.split()[2].split(",")[0]: int(k.split(",")[2].split("x")[0]) for k in self.keywords(out)}

    def test_middle_screen_gone_closes_its_place(self):
        r = self.settle([EDP, self.END], "", extra=["--close-gaps"])
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.places(r.stdout), {"eDP-1": 0, "DP-3": 1920})

    def test_it_changes_no_scale(self):
        r = self.settle([EDP, dict(TV, x=3840)], "", extra=["--close-gaps"])   # 0x0 mm at 2x: chosen by hand
        self.assertIn("keyword monitor HDMI-A-1,1920x1080@60.00,1920x0,2.000000", r.stdout)

    def test_first_or_last_screen_gone_moves_nothing(self):
        for left in ([self.MID, self.END], [EDP, self.MID]):
            r = self.settle(left, "", extra=["--close-gaps"])
            self.assertEqual((r.returncode, self.keywords(r.stdout)), (0, []), r.stdout)

    def test_saved_screens_stay_where_they_were_kept(self):
        r = self.settle([EDP, self.END], "", "monitor = DP-3, 1920x1080@60, 3840x0, 1\n", extra=["--close-gaps"])
        self.assertEqual(self.keywords(r.stdout), [])

    def test_the_screen_that_comes_back_gets_its_old_place(self):
        # Hyprland puts it back at the place it was last given, which the next screen has taken meanwhile
        for order in ([EDP, dict(self.END, x=1920), self.MID], [EDP, self.MID, dict(self.END, x=1920)]):
            r = self.settle(order, "DP-2")
            self.assertEqual(self.places(r.stdout), {"eDP-1": 0, "DP-2": 1920, "DP-3": 3840})

    def run_live(self, here, name=""):
        """--apply as the shell runs it, with a hyprctl that only says yes. Returns where the screens are then."""
        r = subprocess.run([sys.executable, str(TOOL), "--apply", *(["--settle-new", name] if name else ["--close-gaps"]),
                            "--monitors", json.dumps(here)], env=self.live, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stderr, "")
        return self.places(r.stdout)

    def run_here(self, here, name=""):
        """The same without a process for each step, for the many cases."""
        path = str(Path(self.tmp.name) / "hypr/sig/nyxus-monitor-homes.json")
        homes = PLAN.load_homes(path)
        todo = PLAN.settle(here, [name] if name else [], set(), homes)
        PLAN.save_homes(path, homes)
        return {m["name"]: m["x"] for m in todo}

    def unplug_and_return(self, gone, back, run, moved_by_hand=False):
        """Four screens in a row with no saved line; `gone` go at once and `back` come back one by one."""
        base = Path(self.tmp.name)
        (base / "bin").mkdir(exist_ok=True)
        (base / "bin/hyprctl").write_text("#!/bin/sh\nexit 0\n")
        (base / "bin/hyprctl").chmod(0o755)
        for old in (base / "hypr/sig").glob("*"):
            old.unlink()
        (base / "hypr/sig").mkdir(parents=True, exist_ok=True)
        self.live = dict(self.env, PATH=f"{base}/bin:{os.environ['PATH']}", XDG_RUNTIME_DIR=str(base), HYPRLAND_INSTANCE_SIGNATURE="sig")
        rule = {f"S-{i}": 1920 * i for i in range(4)}       # where each was last put: Hyprland puts it back there
        on = [n for n in rule if n not in gone]
        shot = lambda: [dict(self.MID, name=n, id=i, x=rule[n]) for i, n in enumerate(on)]
        rule.update(run(shot()))
        closed = sorted((rule[n], n) for n in on)
        self.assertEqual([x - closed[0][0] for x, _ in closed], [1920 * i for i in range(len(on))], "a hole is left")
        if moved_by_hand:
            rule.update({on[0]: rule[on[1]], on[1]: rule[on[0]]})
        for n in back:
            on.append(n)
            rule.update(run(shot(), n))
        return sorted(rule, key=rule.get), sorted(rule.values())

    def test_two_or_three_that_go_at_once_come_back_in_the_old_order(self):
        names = [f"S-{i}" for i in range(4)]
        for n in (1, 2, 3):
            for gone in itertools.combinations(names, n):
                for back in itertools.permutations(gone):
                    with self.subTest(gone=gone, back=back):
                        order, xs = self.unplug_and_return(gone, back, self.run_here)
                        self.assertEqual(order, names)
                        self.assertEqual(xs, [1920 * i for i in range(4)])

    def test_an_order_changed_by_hand_meanwhile_is_kept(self):
        order, xs = self.unplug_and_return(("S-1", "S-2"), ("S-1", "S-2"), self.run_live, moved_by_hand=True)
        self.assertLess(order.index("S-3"), order.index("S-0"))
        self.assertEqual(len(set(xs)), 4, xs)

    def test_a_broken_memory_is_no_memory(self):
        order, xs = self.unplug_and_return(("S-1", "S-2"), ("S-2", "S-1"), self.run_live)
        self.assertEqual((order, xs), ([f"S-{i}" for i in range(4)], [1920 * i for i in range(4)]))
        self.unplug_and_return(("S-1", "S-2"), (), self.run_live)
        kept = Path(self.tmp.name) / "hypr/sig/nyxus-monitor-homes.json"
        self.assertEqual(json.loads(kept.read_text()), {"S-3": [1920, 5760]})
        for junk in ("", "[1]", '{"S-3": 5}', '{"S-3": ["a", "b"]}', '{"S-3": []}', '{"S-3": [1e999, 0]}', "\x00"):
            with self.subTest(junk=junk):
                kept.write_text(junk)
                self.assertEqual(self.run_live([EDP, dict(self.END, x=1920), self.MID], "DP-2"), {"eDP-1": 0, "DP-2": 1920, "DP-3": 3840})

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
