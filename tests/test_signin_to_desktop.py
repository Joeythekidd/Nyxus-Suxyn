#!/usr/bin/env python3
"""From the sign-in to the desktop there is one picture and one change (bin/nyxus-hold-picture, bin/nyxus-login-bridge).

The console's picture is written for real into a file that stands for /dev/fb0; the bridge runs with stand-ins for swaybg, hyprctl
and the wallpaper setter that write down what they were asked. No screen is touched."""
import os
import re
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
HOLD = REPO / "bin/nyxus-hold-picture"


class Hold(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="hold.")); self.addCleanup(shutil.rmtree, self.t, True)
        (self.t / "sys").mkdir(); (self.t / "keep").mkdir(); (self.t / "fb").write_bytes(b"")
        subprocess.run(["magick", "-size", "640x400", "xc:#102030", str(self.t / "still.png")], check=True)
        self.geometry(320, 200, 1280)

    def geometry(self, w, h, stride, bits=32):
        for n, v in (("virtual_size", "%d,%d" % (w, h)), ("stride", stride), ("bits_per_pixel", bits)): (self.t / "sys" / n).write_text("%s\n" % v)

    def run_(self, what):
        return subprocess.run(["bash", str(HOLD), what], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20, env=dict(
            os.environ, NYXUS_STILL=str(self.t / "still.png"), NYXUS_HOLD_DIR=str(self.t / "keep"), NYXUS_FB=str(self.t / "fb"), NYXUS_FB_SYS=str(self.t / "sys")))

    def test_the_picture_reaches_the_console_in_its_format(self):
        self.assertEqual(self.run_("prepare").returncode, 0); self.assertEqual(self.run_("show").returncode, 0)
        d = (self.t / "fb").read_bytes(); self.assertEqual(len(d), 1280 * 200); self.assertEqual(tuple(d[:3]), (0x30, 0x20, 0x10))      # blue, green, red

    def test_a_line_longer_than_the_screen_is_filled_up(self):
        self.geometry(320, 200, 1536); self.run_("prepare"); self.assertEqual(self.run_("show").returncode, 0)
        d = (self.t / "fb").read_bytes(); self.assertEqual(len(d), 1536 * 200); self.assertEqual(tuple(d[1536:1539]), (0x30, 0x20, 0x10)); self.assertEqual(tuple(d[1300:1303]), (0, 0, 0))

    def test_prepared_once(self):
        self.run_("prepare"); f = next((self.t / "keep").iterdir()); a = f.stat().st_mtime_ns; self.run_("prepare"); self.assertEqual(f.stat().st_mtime_ns, a)
        self.assertEqual(f.stat().st_mode & 0o777, 0o644)      # the session's account reads what the greeter wrote

    def test_what_does_not_fit_is_never_written(self):
        self.run_("prepare"); f = next((self.t / "keep").iterdir()); f.write_bytes(f.read_bytes()[:-1])
        self.assertEqual(self.run_("show").returncode, 1); self.geometry(320, 200, 640, 16); self.assertEqual(self.run_("show").returncode, 1)
        (self.t / "sys/stride").unlink(); self.assertEqual(self.run_("show").returncode, 1); self.assertEqual(self.run_("prepare").returncode, 0)
        self.assertEqual((self.t / "fb").read_bytes(), b"")

    def test_keep_comes_back_after_a_wipe_and_ends(self):
        self.run_("prepare"); p = subprocess.Popen(["bash", str(HOLD), "keep"], stdin=subprocess.DEVNULL, env=dict(
            os.environ, NYXUS_HOLD_DIR=str(self.t / "keep"), NYXUS_FB=str(self.t / "fb"), NYXUS_FB_SYS=str(self.t / "sys")))
        time.sleep(.3); (self.t / "fb").write_bytes(b""); end = time.monotonic() + .5; back = False
        # this stand-in is a file, which every repaint empties for a moment (a console is not): one look could fall just there
        while not back and time.monotonic() < end: time.sleep(.01); back = (self.t / "fb").stat().st_size == 1280 * 200
        self.assertEqual(p.wait(timeout=5), 0); self.assertTrue(back, "wiped, and not painted again")

    def test_keep_does_not_follow_the_clock(self):
        # the clock is set two hours back or on at the first nap: `keep` still ends, and still lasts its 1.5 s
        self.run_("prepare")
        for by in (-7200, 7200):
            with self.subTest(by):
                (self.t / "clock").write_text('unset EPOCHREALTIME; at() { EPOCHREALTIME=$(date +%%s.%%6N); EPOCHREALTIME=$((${EPOCHREALTIME%%.*} + $1)).${EPOCHREALTIME#*.}; }; at 0\n'
                                              'sleep() { command sleep "$@"; at %d; }\n' % by)
                t0 = time.monotonic(); p = subprocess.Popen(["bash", str(HOLD), "keep"], stdin=subprocess.DEVNULL, env=dict(os.environ, BASH_ENV=str(self.t / "clock"),
                    NYXUS_HOLD_DIR=str(self.t / "keep"), NYXUS_FB=str(self.t / "fb"), NYXUS_FB_SYS=str(self.t / "sys")))
                try: rc = p.wait(timeout=10)
                except subprocess.TimeoutExpired: p.kill(); p.wait(); self.fail("still painting the console after 10 s")
                self.assertEqual(rc, 0); self.assertGreaterEqual(time.monotonic() - t0, 1.5)


class Bridge(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="bridge.")); self.addCleanup(shutil.rmtree, self.t, True)
        (self.t / "bin").mkdir(); (self.t / "nyxus").mkdir(); (self.t / "ran").write_text(""); (self.t / "still.png").write_text("x")
        s = (REPO / "bin/nyxus-login-bridge").read_text()
        for a, b in (("/usr/share/nyxus-greeter/stars-earth-still.png", str(self.t / "still.png")), ("/usr/local/bin/nyxus-wallpaper-autostart", str(self.t / "bin/own"))):
            self.assertEqual(s.count(a), 1); s = s.replace(a, b)
        (self.t / "bridge").write_text(s)
        self.put("swaybg", 'echo still >> "$T/ran"\n'); self.put("own", 'echo "own $NYXUS_WALL_TRANSITION" >> "$T/ran"\n')
        self.put("hyprctl", '[ "$1" = layers ] || exit 0\nn=$(cat "$T/n" 2>/dev/null || echo 0); echo $((n+1)) > "$T/n"; [ "$n" -ge "${UP_AFTER:-3}" ] && { echo curtain >> "$T/ran"; echo "x namespace: nyxus-splash, pid"; }\nexit 0\n')

    def put(self, n, body): f = self.t / "bin" / n; f.write_text("#!/bin/bash\n" + body); f.chmod(0o755)

    def go(self, settings="{}", **env):
        (self.t / "nyxus/settings.json").write_text(settings)
        subprocess.run(["bash", str(self.t / "bridge")], check=True, timeout=25, env=dict(os.environ, T=str(self.t), XDG_CONFIG_HOME=str(self.t), PATH="%s/bin:/usr/bin" % self.t, **env))
        return (self.t / "ran").read_text().split("\n")[:-1]

    def test_still_curtain_then_the_wallpaper_once(self):
        self.assertEqual(self.go(), ["still", "curtain", "own none"])

    def test_curtain_off_no_still_at_all(self):
        for s in ('{"login_curtain":false}', '{ "login_curtain" : 0 }', '{"login_curtain":"false"}'):
            with self.subTest(s): (self.t / "ran").write_text(""); self.assertEqual(self.go(s), ["own none"])
        (self.t / "ran").write_text(""); self.assertEqual(self.go(NYXUS_LOGIN_CURTAIN="0"), ["own none"])

    def test_the_shell_never_comes_the_wallpaper_still_does(self):
        t0 = time.monotonic(); self.assertEqual(self.go(UP_AFTER="9999"), ["still", "own none"]); self.assertLess(time.monotonic() - t0, 14)

    def test_no_still_file(self):
        (self.t / "still.png").unlink(); self.assertEqual(self.go(), ["own none"])


class Order(unittest.TestCase):
    def test_the_picture_is_the_first_thing_the_session_starts(self):
        c = (REPO / "hypr/hyprland.conf").read_text(); first = re.search(r"^exec-once = .*$", c, re.M)[0]; self.assertEqual(first, "exec-once = nyxus-login-bridge")
        self.assertRegex(c, r"\n    background_color +=\s*rgb\(000000\)"); self.assertRegex(c, r"\n    animation = monitorAdded, +0\b")
        s = (REPO / "hypr/conf.d/nyxus-signature.conf").read_text()
        for n in ("nyxus-splash", "wallpaper", "awww-daemon"): self.assertRegex(s, r"\nlayerrule = no_anim on, +match:namespace %s\n" % n)

    def test_no_fixed_waits_came_back(self):
        self.assertNotRegex((REPO / "bin/nyxus-shell-supervisor").read_text().split("NYXUS_TRANSLATOR_PLUGIN=")[0], r"(?m)^sleep ")
        self.assertNotIn("sleep 2; command -v nyxus-desktop", (REPO / "hypr/conf.d/nyxus-services.conf").read_text())

    def test_background_work_waits_until_the_picture_is_gone(self):
        self.assertRegex((REPO / "quickshell/LoginCurtain.qml").read_text(), r"\n    readonly property bool skyWait: cur\.up\n")

    def test_the_image_has_the_same_files(self):
        for n in ("greeter", "session-start", "shell-supervisor"):
            self.assertEqual((REPO / "bin" / ("nyxus-" + n)).read_bytes(), (REPO / "iso-builder/profile/airootfs/usr/local/bin" / ("nyxus-" + n)).read_bytes(), n)
        self.assertIn("\nd /var/cache/nyxus-hold 0755 greeter greeter -\n", (REPO / "iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-greeter.conf").read_text())


if __name__ == "__main__":
    unittest.main(verbosity=1)
