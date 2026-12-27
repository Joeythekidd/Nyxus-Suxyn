#!/usr/bin/env python3
"""The sign-in launcher (bin/nyxus-greeter) always ends at something a person can sign in with.

It is run for real, unprivileged, with stand-ins for cage, qs, tuigreet, agreety and systemctl first on PATH; each
stand-in writes its name down. No screen, no greetd, no account.
"""
import os
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
GREETER = REPO / "bin/nyxus-greeter"
OLD = ("nyxus-radial-greeter", "regreet")
CAGE = '#!/bin/bash\necho "cage ${WLR_RENDERER:-gpu}" >> "$T/ran"\n[ "$1" = -s ] && shift; [ "$1" = -- ] && shift\nexec "$@"\n'
CAGE_FORK = """#!/bin/bash
echo "cage ${WLR_RENDERER:-gpu}" >> "$T/ran"; [ "$1" = -s ] && shift; [ "$1" = -- ] && shift
"$@" & c=$!
trap 'kill -TERM $c 2>/dev/null; wait $c; exit 0' TERM INT
wait $c
"""                                                            # like the real one: the picture is its child
QS_UP = '#!/bin/bash\necho qs >> "$T/ran"\necho "Configuration Loaded"\n'


class Launcher(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="signin.")); self.addCleanup(shutil.rmtree, self.t, True)
        self.addCleanup(subprocess.run, ["pkill", "-KILL", "-f", str(self.t) + "/bin/"], capture_output=True)      # a stand-in that a red test left running
        for d in ("bin", "home"): (self.t / d).mkdir()
        (self.t / "run").mkdir(mode=0o700); (self.t / "shell.qml").write_text("// stand-in\n")
        # only these tools: what is not put here is not installed
        for tool in ("bash", "sh", "env", "id", "date", "mkdir", "chmod", "wc", "mv", "tail", "grep", "sleep", "timeout", "cat", "tr", "awk", "getent", "sort", "cut", "head",
                     "basename", "dirname", "readlink", "mktemp", "seq", "kill", "rm", "setsid", "stat"):
            if shutil.which(tool): (self.t / "bin" / tool).symlink_to(shutil.which(tool))
        self.put("cage", CAGE); self.put("systemctl", "#!/bin/sh\necho running\n")
        for n in ("tuigreet", "agreety") + OLD: self.put(n, '#!/bin/sh\necho %s >> "$T/ran"\n' % n)

    def put(self, name, body):
        f = self.t / "bin" / name
        if f.is_symlink() or f.exists(): f.unlink()
        f.write_text(body); f.chmod(0o755)

    def env(self, **more):
        return dict({"PATH": str(self.t / "bin"), "HOME": str(self.t / "home"), "T": str(self.t), "XDG_RUNTIME_DIR": str(self.t / "run"), "LC_ALL": "C",
                     "QS_GREETER_SHELL": str(self.t / "shell.qml"), "NYXUS_FORCE_GPU_LAYER": "1", "NYXUS_GREET_USER": "newuser", "NYXUS_NO_QS": str(self.t / "way-back")}, **more)

    def go(self, timeout=30, **more):
        (self.t / "ran").write_text("")
        r = subprocess.run(["bash", str(GREETER)], env=self.env(**more), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (self.t / "ran").read_text().split("\n")[:-1]

    def log(self):
        return (self.t / "run/nyxus-greeter/nyxus-greeter.log").read_text()

    def test_broken_picture_file_goes_to_text(self):
        self.put("qs", "#!/bin/sh\necho Failed to load configuration\nexit 1\n")
        self.assertEqual(self.go(), (0, ["cage gpu", "cage pixman", "tuigreet"]), self.log())

    def test_a_crash_by_signal_is_a_crash(self):
        for sig in ("SEGV", "ABRT", "KILL"):
            with self.subTest(sig):
                shutil.rmtree(self.t / "run/nyxus-greeter", True)
                self.put("qs", "#!/bin/bash\nulimit -c 0\nkill -%s $$\n" % sig)
                self.assertEqual(self.go()[1][-1], "tuigreet", self.log())

    def test_ends_at_once_without_an_error(self):
        self.put("qs", QS_UP)                                  # says it loaded, then is gone with 0
        self.assertEqual(self.go()[1][-1], "tuigreet", self.log())

    def test_hangs_black(self):
        self.put("qs", "#!/bin/sh\nexec sleep 300\n")
        t0 = time.monotonic(); rc, ran = self.go(QS_READY_SECS="1")
        self.assertEqual((rc, ran), (0, ["cage gpu", "cage pixman", "tuigreet"]), self.log()); self.assertLess(time.monotonic() - t0, 12)

    def test_after_two_crashes_the_text_comes_at_once(self):
        self.put("qs", "#!/bin/sh\nexit 1\n")
        self.go(); self.go()
        self.assertEqual(self.go()[1], ["tuigreet"], self.log())

    def test_text_that_does_not_stay_up_gives_way_to_agreety(self):
        self.put("qs", "#!/bin/sh\nexit 1\n")
        self.assertEqual([self.go()[1][-1] for _ in range(4)], ["tuigreet"] * 3 + ["agreety"], self.log())

    def test_nothing_graphical_installed(self):
        for gone in ("cage", "qs", "picture"):
            with self.subTest(gone):
                self.put("cage", CAGE); self.put("qs", QS_UP); (self.t / "shell.qml").write_text("x")
                (self.t / "shell.qml" if gone == "picture" else self.t / "bin" / gone).unlink()
                shutil.rmtree(self.t / "run/nyxus-greeter", True)
                self.assertEqual(self.go()[1], ["tuigreet"], self.log())
        (self.t / "bin/tuigreet").unlink()
        self.assertEqual(self.go()[1], ["agreety"], self.log())

    def test_the_way_back(self):
        self.put("qs", QS_UP); (self.t / "way-back").touch()
        self.assertEqual(self.go()[1], ["tuigreet"])

    def test_no_folder_for_the_log(self):
        self.put("qs", '#!/bin/bash\necho qs >> "$T/ran"\nexit 1\n'); self.put("mktemp", "#!/bin/sh\nexit 1\n")
        self.assertEqual(self.go(XDG_RUNTIME_DIR=str(self.t / "nowhere"))[1], ["cage gpu", "qs", "cage pixman", "qs", "tuigreet"])

    def test_going_down_draws_nothing(self):
        self.put("qs", QS_UP); self.put("systemctl", "#!/bin/sh\necho stopping\nexit 1\n"); (self.t / "ran").write_text("")
        p = subprocess.Popen(["bash", str(GREETER)], env=self.env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1.2); self.assertIsNone(p.poll()); p.send_signal(signal.SIGTERM)
        self.assertEqual(p.wait(timeout=2), 0); self.assertEqual((self.t / "ran").read_text(), "")

    def crashes(self):
        return sorted(f.name for f in (self.t / "run/nyxus-greeter").glob("crash-*"))

    def start(self, **more):
        (self.t / "ran").write_text("")
        p = subprocess.Popen(["bash", str(GREETER)], env=self.env(**more), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: p.poll() is None and (p.kill(), p.wait()))
        return p

    def until(self, what, secs=20):
        end = time.monotonic() + secs
        while time.monotonic() < end:
            if what(): return True
            time.sleep(.05)
        return False

    def logged(self, needle, n=1):
        f = self.t / "run/nyxus-greeter/nyxus-greeter.log"
        return lambda: f.exists() and f.read_text().count(needle) >= n

    # ── a picture that stood for a while and then ended, with nobody signed in ──
    def test_it_dies_later_whatever_its_number(self):
        for how in ("exit 0", "kill -KILL $$", "kill -TERM $$"):   # by itself, out of memory, stopped from outside
            with self.subTest(how):
                shutil.rmtree(self.t / "run/nyxus-greeter", True)
                self.put("qs", '#!/bin/bash\necho "Configuration Loaded"\n[ "${WLR_RENDERER:-}" = pixman ] || sleep 5.3\n%s\n' % how)
                self.assertEqual(self.go(), (0, ["cage gpu", "cage pixman", "tuigreet"]), self.log())
                self.assertEqual(self.crashes(), ["crash-quickshell-gpu", "crash-quickshell-pixman"])

    def test_a_sign_in_is_never_a_crash(self):
        # nyxus-greet-auth sends the launcher TERM; the picture may be gone a moment before it arrives
        for gone_first in (False, True):
            with self.subTest(gone_first):
                shutil.rmtree(self.t / "run/nyxus-greeter", True); (self.t / "go").unlink(missing_ok=True)
                self.put("qs", QS_UP + 'while [ ! -e "$T/go" ]; do sleep .05; done\n'); p = self.start()
                self.assertTrue(self.until(self.logged("ready after")), "not up")
                if gone_first: (self.t / "go").touch(); time.sleep(.4)
                p.send_signal(signal.SIGTERM); self.assertEqual(p.wait(timeout=5), 0)
                self.assertEqual((self.t / "ran").read_text().split(), ["cage", "gpu", "qs"], self.log()); self.assertEqual(self.crashes(), [])

    def test_it_ends_because_the_machine_goes_down(self):
        self.put("systemctl", '#!/bin/sh\n[ -e "$T/off" ] && echo stopping || echo running\n'); self.put("qs", QS_UP + 'sleep 1\n: > "$T/off"\n')
        p = self.start(); self.assertTrue(self.until(self.logged("going down")), self.log()); p.send_signal(signal.SIGTERM); self.assertEqual(p.wait(timeout=3), 0)
        self.assertEqual((self.t / "ran").read_text().split(), ["cage", "gpu", "qs"]); self.assertEqual(self.crashes(), [])

    def test_the_launcher_itself_is_killed(self):
        self.put("cage", CAGE_FORK); self.put("qs", QS_UP + "exec sleep 30\n")      # out of memory takes the launcher: greetd starts it again
        for n, want in ((1, "cage gpu"), (1, "cage pixman")):
            p = self.start(); self.assertTrue(self.until(lambda: want in (self.t / "ran").read_text() and self.logged("ready after")()), self.log()); time.sleep(.5); p.kill(); p.wait()
        self.assertEqual(self.go()[1], ["tuigreet"], self.log()); self.assertEqual(self.log().count("ending what is left"), 2)

    # ── the clock is set while the picture loads (network time, soon after the start) ──
    def clock_jumps(self, by):
        """what bash reads of the clock goes on by so many seconds at the launcher's first nap; the nap itself stays as long as it is"""
        f = self.t / "clock"; f.write_text('sleep() { command sleep "$@"; [ -n "$_jumped" ] || { _jumped=1; SECONDS=$((SECONDS + %d)); }; }\n' % by); return str(f)

    def test_the_clock_goes_back_while_a_picture_hangs(self):
        self.put("qs", "#!/bin/sh\nexec sleep 30\n"); p = self.start(QS_READY_SECS="2", BASH_ENV=self.clock_jumps(-7200))
        self.assertTrue(self.until(lambda: "tuigreet" in (self.t / "ran").read_text(), 20), "black, and no text sign-in: " + self.log())
        self.assertEqual(p.wait(timeout=5), 0); self.assertEqual((self.t / "ran").read_text().split("\n")[:-1], ["cage gpu", "cage pixman", "tuigreet"])

    def test_the_clock_goes_forward_while_a_healthy_picture_loads(self):
        self.put("cage", CAGE_FORK); self.put("qs", "#!/bin/bash\nsleep 2\n" + QS_UP.split("\n", 1)[1] + "while :; do sleep .3; done\n")
        p = self.start(QS_READY_SECS="20", BASH_ENV=self.clock_jumps(7200)); self.assertTrue(self.until(self.logged("ready after")), self.log())
        self.assertIsNone(p.poll()); self.assertNotIn("drew nothing", self.log()); self.assertEqual(self.crashes(), [])
        p.send_signal(signal.SIGTERM); self.assertEqual(p.wait(timeout=5), 0); self.assertEqual((self.t / "ran").read_text().split("\n")[:-1], ["cage gpu", "qs"])

    def test_a_picture_gets_its_whole_time(self):
        self.put("qs", "#!/bin/sh\nexec sleep 30\n"); t0 = time.monotonic(); self.start(QS_READY_SECS="3")
        self.assertTrue(self.until(self.logged("drew nothing"), 15), self.log()); self.assertGreaterEqual(time.monotonic() - t0, 3)

    # ── frozen after it came up: the picture has a clock of its own that turns, whether or not somebody is there ──
    def test_frozen_after_loading(self):
        self.put("cage", CAGE_FORK); self.put("qs", QS_UP + "kill -STOP $$\n")
        t0 = time.monotonic(); rc, ran = self.go(timeout=60, NYXUS_FREEZE_SECS="3")
        self.assertEqual((rc, ran), (0, ["cage gpu", "qs", "cage pixman", "qs", "tuigreet"]), self.log()); self.assertLess(time.monotonic() - t0, 40)
        self.assertIn("frozen", self.log())

    def test_somebody_who_is_thinking_is_left_alone(self):
        self.put("cage", CAGE_FORK); self.put("qs", QS_UP + "while :; do sleep .7; done\n"); p = self.start(NYXUS_FREEZE_SECS="3")
        self.assertTrue(self.until(self.logged("ready after")), "not up"); time.sleep(9); self.assertIsNone(p.poll(), self.log())
        p.send_signal(signal.SIGTERM); self.assertEqual(p.wait(timeout=5), 0); self.assertEqual((self.t / "ran").read_text().split("\n")[:-1], ["cage gpu", "qs"]); self.assertEqual(self.crashes(), [])

    # ── nothing before the picture may hold it up for ever ──
    def test_the_account_list_hangs(self):
        s = GREETER.read_text(); self.assertEqual(s.count("/usr/local/bin/nyxus-greet-users"), 1)
        (self.t / "launcher").write_text(s.replace("/usr/local/bin/nyxus-greet-users", str(self.t / "bin/hangs"))); self.put("hangs", "#!/bin/sh\nsleep 60\n"); self.put("getent", "#!/bin/sh\nexec sleep 60\n")
        self.put("qs", "#!/bin/sh\nexit 1\n"); (self.t / "ran").write_text("")
        try: subprocess.run(["bash", str(self.t / "launcher")], env=self.env(NYXUS_GREET_USER=""), stdin=subprocess.DEVNULL, capture_output=True, timeout=25)
        except subprocess.TimeoutExpired: self.fail("still waiting for the list of accounts")
        self.assertEqual((self.t / "ran").read_text().split("\n")[:-1], ["cage gpu", "cage pixman", "tuigreet"])

    def test_the_log_folder_is_full(self):
        # a small disk of its own for the log, full; the picture is healthy and must be left alone
        if subprocess.run(["unshare", "-rm", "true"], capture_output=True).returncode: self.skipTest("no user namespaces here")
        self.put("cage", CAGE_FORK); self.put("qs", QS_UP + "while :; do sleep .3; done\n"); (self.t / "ran").write_text("")
        d = self.t / "run/nyxus-greeter"; d.mkdir(mode=0o700)
        p = subprocess.Popen(["/usr/bin/unshare", "-rm", "/usr/bin/bash", "-c", '/usr/bin/mount -t tmpfs -o size=4k,mode=0700 t "$1" && /usr/bin/head -c 4096 /dev/zero > "$1/fill"; exec /usr/bin/bash "$2"', "x", str(d), str(GREETER)],
                             env=self.env(QS_READY_SECS="2"), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: p.poll() is None and (p.kill(), p.wait()))
        self.assertTrue(self.until(lambda: "qs" in (self.t / "ran").read_text())); time.sleep(5); self.assertIsNone(p.poll())
        p.send_signal(signal.SIGTERM); p.wait(timeout=5); self.assertEqual((self.t / "ran").read_text().split("\n")[:-1], ["cage gpu", "qs"])

    # ── the held picture must not cover the text sign-in: it is painted over the console for some seconds after a picture sign-in ──
    # the text stand-in says whether anything of the holder still runs when it starts
    SEES = '#!/bin/bash\np=$(cat "$T/holder"); if kill -0 -- "-$p" 2>/dev/null || kill -0 "$p" 2>/dev/null; then echo "%s, covered"; else echo "%s, seen"; fi >>"$T/ran"\n'

    def picture_sign_in(self, holder):
        """a picture sign-in that has just ended, with this program holding the picture"""
        for f in ("holder", "way-back", "run/nyxus-greeter/nyxus-greeter.log"): (self.t / f).unlink(missing_ok=True)
        self.put("nyxus-hold-picture", '#!/bin/bash\n[ "$1" = keep ] || exit 0\necho $$ >"$T/holder"\n' + holder)
        self.put("qs", QS_UP + "exec sleep 30\n"); p = self.start(); self.assertTrue(self.until(self.logged("ready after")), "not up")
        p.send_signal(signal.SIGTERM); self.assertEqual(p.wait(timeout=5), 0); self.assertTrue(self.until((self.t / "holder").exists), "no picture was held"); time.sleep(.2)
        pid = int((self.t / "holder").read_text()); self.addCleanup(lambda: subprocess.run(["bash", "-c", "kill -KILL -- -%d" % pid], capture_output=True)); (self.t / "way-back").touch(); return pid

    def test_the_held_picture_is_gone_before_any_text_sign_in(self):
        for n in ("tuigreet", "agreety"): self.put(n, self.SEES % (n, n))
        for what, holder in (("paints", "while :; do sleep .05; done\n"), ("does not listen", "trap '' TERM INT HUP; while :; do sleep 5; done\n"), ("stands still", "kill -STOP $$\n")):
            with self.subTest(what):
                self.picture_sign_in(holder); t0 = time.monotonic(); self.assertEqual(self.go(), (0, ["tuigreet, seen"]), self.log()); self.assertLess(time.monotonic() - t0, 5)
        (self.t / "bin/tuigreet").unlink(); self.picture_sign_in("while :; do sleep .05; done\n"); self.assertEqual(self.go(), (0, ["agreety, seen"]), self.log())

    def test_nothing_is_painted_over_the_text(self):
        # the real program that holds the picture, with a file for the console
        fb, raw = self.t / "fb", self.t / "keep/320x200-1280.raw"; (self.t / "sys").mkdir(); raw.parent.mkdir(); raw.write_bytes(b"planet.." * 32000); fb.write_bytes(b"")
        for n, v in (("virtual_size", "320,200"), ("stride", "1280"), ("bits_per_pixel", "32")): (self.t / "sys" / n).write_text(v + "\n")
        here = dict(NYXUS_FB=str(fb), NYXUS_FB_SYS=str(self.t / "sys"), NYXUS_HOLD_DIR=str(raw.parent))
        self.put("nyxus-hold-picture", (REPO / "bin/nyxus-hold-picture").read_text()); self.put("qs", QS_UP + "exec sleep 30\n"); p = self.start(**here)
        self.assertTrue(self.until(self.logged("ready after")), "not up"); p.send_signal(signal.SIGTERM); self.assertEqual(p.wait(timeout=5), 0)
        self.assertTrue(self.until(lambda: b"planet" in fb.read_bytes(), 3), "no picture was held"); (self.t / "way-back").touch()
        self.put("tuigreet", '#!/bin/bash\necho Username: >"$NYXUS_FB"; sleep .7; cp_=$(tr -d "\\0" <"$NYXUS_FB" | head -c 9); echo "$cp_" >>"$T/ran"\n')
        self.assertEqual(self.go(**here)[1], ["Username:"], "the planet is painted over the text sign-in")

    def test_a_holder_that_cannot_be_ended_does_not_keep_the_text_away(self):
        self.put("tuigreet", self.SEES % ("tuigreet", "tuigreet")); self.picture_sign_in("while :; do sleep .05; done\n")
        (self.t / "deaf").write_text('kill() { case "$1" in -0) builtin kill "$@" ;; *) return 0 ;; esac; }\n'); t0 = time.monotonic()
        self.assertEqual(self.go(BASH_ENV=str(self.t / "deaf")), (0, ["tuigreet, covered"]), self.log()); self.assertLess(time.monotonic() - t0, 10)

    def test_only_our_own_holder_is_ended(self):
        # the number in the record belongs to something else by now, or to another program of that name
        self.put("nyxus-hold-picture", '#!/bin/bash\n[ "$1" = keep ] || exit 0\nwhile :; do sleep .05; done\n'); other = []
        for cmd in ([str(self.t / "bin/sleep"), "30"], ["bash", str(self.t / "bin/nyxus-hold-picture"), "keep"]):
            p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, start_new_session=True); self.addCleanup(lambda p=p: (p.kill(), p.wait())); other.append(p)
        time.sleep(.2); born = [Path("/proc/%d/stat" % p.pid).read_text().rsplit(") ", 1)[1].split()[19] for p in other]; (self.t / "way-back").touch()
        for record in ("%d %s" % (other[0].pid, born[0]), "%d %d" % (other[1].pid, int(born[1]) - 1), "%d" % other[1].pid, "1 1", "-1 1", "", "x y"):
            with self.subTest(record):
                self.go(); (self.t / "run/nyxus-greeter/holding").write_text(record + "\n")
                self.assertIn(self.go()[1][0], ("tuigreet", "agreety"))
                self.assertEqual([p.poll() for p in other], [None, None], "a program that is not ours was ended")

    def test_the_next_picture_leaves_the_held_one_alone(self):
        pid = self.picture_sign_in("while :; do sleep .05; done\n"); (self.t / "way-back").unlink(); p = self.start()
        self.assertTrue(self.until(self.logged("ready after", 2)), self.log()); self.assertTrue(Path("/proc/%d" % pid).exists(), "a sign-in with a picture must not end it: the screen would go black")
        p.send_signal(signal.SIGTERM); p.wait(timeout=5)

    def test_two_picture_sign_ins_in_a_row_leave_one_holder(self):
        first = self.picture_sign_in("while :; do sleep .05; done\n")
        second = self.picture_sign_in("while :; do sleep .05; done\n"); self.assertNotEqual(first, second)
        self.assertTrue(self.until(lambda: not Path("/proc/%d" % first).exists(), 3), "the first is still there"); self.assertTrue(Path("/proc/%d" % second).exists())

    def test_the_console_is_cleared_for_the_text(self):
        (self.t / "way-back").touch(); self.put("tuigreet", "#!/bin/sh\necho Username:\n"); (self.t / "ran").write_text(""); a, b = os.openpty()
        p = subprocess.Popen(["bash", str(GREETER)], env=self.env(), stdin=b, stdout=b, stderr=subprocess.DEVNULL, start_new_session=True); os.close(b); out = b""
        while b"Username:" not in out:
            try: out += os.read(a, 4096)
            except OSError: break
        p.wait(timeout=10); os.close(a); self.assertIn(b"\033[2J", out.split(b"Username:")[0])

    def test_the_old_ones_are_out(self):
        self.put("qs", "#!/bin/sh\nexit 1\n"); ran = self.go()[1]
        self.assertFalse(set(OLD) & set(ran), ran)


if __name__ == "__main__":
    unittest.main(verbosity=1)
