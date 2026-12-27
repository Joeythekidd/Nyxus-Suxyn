#!/usr/bin/env python3
"""The owner's sign-in step (scripts/owner-signin-1224.sh) in a stand-in folder: plan, install, undo, every refusal, and the way
back when a check fails. Nothing outside the stand-in is written. The power cuts are in test_owner_signin_power_cut.py."""
import os
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
S = REPO / "scripts/owner-signin-1224.sh"; PINS = REPO / "scripts/owner-signin-1224.pins"
G = "usr/share/nyxus-greeter"; T = "usr/share/plymouth/themes/nyxus-earth"


class StandIn(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="owner.")); self.addCleanup(shutil.rmtree, self.t, True)
        # a copy of the parts the step reads, so that its pins can name this stand-in's old files
        self.repo = self.t / "repo"; self.r = self.t / "root"; self.r.mkdir()
        for d in ("quickshell", "hypr/walls", "boot/plymouth/nyxus-earth", "libexec", "bin", "scripts", "iso-builder/profile/airootfs/etc/tmpfiles.d"):
            (self.repo / d).parent.mkdir(parents=True, exist_ok=True); (self.repo / d).symlink_to(REPO / d) if d not in ("scripts", "bin") else shutil.copytree(REPO / d, self.repo / d, ignore=shutil.ignore_patterns("*[kK]usal*", "__pycache__"))
        for f in ("bin/nyxus-greeter", "bin/nyxus-session-start", "bin/nyxus-greet-users", "libexec/nyxus-greet-auth"): self.put("usr/local/" + f, "#!/bin/bash\necho old %s\n" % f)
        self.put("etc/tmpfiles.d/nyxus-greeter.conf", "old\n"); self.put(G + "/shell.qml", "old\n"); self.put(G + "/own/deep.qml", "old\n"); self.put(T + "/old.png", "old\n")
        self.put("boot/initramfs-linux.img", "OLD" * 400)
        self.put("usr/bin/mkinitcpio", '#!/bin/bash\n[ -e "%s/bad" ] && { echo x > "%s/boot/initramfs-linux.img"; exit ${MK_RC:-1}; }\n[ -e "%s/slow" ] && { echo x > "%s/boot/initramfs-linux.img"; touch "%s/building"; sleep 20; }\nhead -c 1300 /dev/zero > "%s/boot/initramfs-linux.img"\n' % (self.t, self.r, self.t, self.r, self.t, self.r)); (self.r / "usr/bin/mkinitcpio").chmod(0o755)
        p = self.go("--pins"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr); (self.repo / "scripts/owner-signin-1224.pins").write_text(p.stdout)
        self.before = self.state(); self.boot("one"); (self.t / "stand-in").mkdir()

    def put(self, p, text): f = self.r / p; f.parent.mkdir(parents=True, exist_ok=True); f.write_text(text)
    def go(self, *a, **env): return subprocess.run(["bash", str(self.repo / "scripts/owner-signin-1224.sh"), *a], env={**os.environ, "NYXUS_OS_ROOT": str(self.r), **env}, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    def state(self): return {str(f.relative_to(self.r)): f.read_bytes() for f in sorted(self.r.rglob("*")) if f.is_file() and "owner-steps" not in str(f) and "proc/" not in str(f)}
    def same(self): self.assertEqual(self.state(), self.before); self.assertFalse((self.r / "var/cache/nyxus-hold").exists()); self.assertEqual([str(x) for x in self.r.rglob("*signin-1224") if "owner-steps" not in str(x)], [])
    def boot(self, name): self.put("proc/sys/kernel/random/boot_id", name + "\n")
    def stub(self, name, body): f = self.t / "stand-in" / name; f.write_text("#!/bin/bash\n" + body); f.chmod(0o755)
    def with_stubs(self, *a, **env): return self.go(*a, PATH="%s:/usr/bin:/bin" % (self.t / "stand-in"), **env)
    def start_up(self, name, *a):
        """the computer starts: what the unit runs before greetd, from the copy the step has made"""
        self.boot(name); f = self.r / "var/lib/nyxus/owner-steps/signin-1224/return.sh"
        return subprocess.run(["bash", str(f), "--boot"], env={**os.environ, "NYXUS_OS_ROOT": str(self.r)}, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60) if f.exists() else None
    greeter = property(lambda self: self.r / "usr/local/bin/nyxus-greeter")
    unit = property(lambda self: self.r / "etc/systemd/system/nyxus-signin-return.service")

    def cut(self, args, at):
        """run with the power gone at step `at`. True if it was cut, False if it had finished by then"""
        (self.t / "n").write_text("0")
        for c in ("mv", "ln", "cp", "install", "mkdir", "chmod"):
            self.stub(c, 'n=$(($(</%s)+1)); echo $n > "%s"\nif [ $n -ge %d ]; then kill -KILL $(<"%s"); sleep 1; exit 1; fi\nexec /usr/bin/%s "$@"\n' % (str(self.t / "n").lstrip("/"), self.t / "n", at, self.t / "pid", c))
        p = subprocess.Popen(["bash", "-c", 'echo $$ > "$1"; shift; exec bash "$@"', "x", str(self.t / "pid"), str(self.repo / "scripts/owner-signin-1224.sh"), *args],
                             env={**os.environ, "NYXUS_OS_ROOT": str(self.r), "PATH": "%s:/usr/bin:/bin" % (self.t / "stand-in")}, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        p.wait(timeout=60)
        try: os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError: pass
        return p.returncode == -signal.SIGKILL

    def quick_composer(self):
        """putting the picture together takes most of the time and none of the risk: a small one, pinned like the real one"""
        f = self.repo / "scripts/install-greeter.sh"; f.write_text('#!/bin/bash\n/usr/bin/mkdir -p "$NYXUS_GREETER_DEST/own"; for i in shell.qml Greeter.qml stars-earth-still.png own/deep; do echo new > "$NYXUS_GREETER_DEST/$i"; done\n')
        (self.repo / "scripts/owner-signin-1224.pins").write_text(self.go("--pins").stdout)


class Step(StandIn):
    def test_plan_install_undo(self):
        p = self.go("--dry-run", "--startup"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr); self.assertIn("Nothing was changed", p.stdout); self.same()
        p = self.go("--apply"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.r / "usr/local/bin/nyxus-greeter").read_bytes(), (REPO / "bin/nyxus-greeter").read_bytes()); self.assertTrue(os.access(self.r / "usr/local/bin/nyxus-hold-picture", os.X_OK))
        self.assertEqual((self.r / G / "stars-earth-still.png").read_bytes(), (REPO / "quickshell/greeter/stars-earth-still.png").read_bytes()); self.assertTrue((self.r / T / "old.png").exists())
        self.assertEqual(self.go("--apply").returncode, 3)
        p = self.go("--undo"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr); self.same(); self.assertEqual(self.go("--undo").returncode, 3)

    def test_with_the_start_up_picture(self):
        p = self.go("--apply", "--startup"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr); self.assertTrue((self.r / T / "nyxus-earth.plymouth").exists()); self.assertEqual((self.r / "boot/initramfs-linux.img").stat().st_size, 1300)
        p = self.go("--undo"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr); self.same()

    def test_the_start_up_image_fails_everything_goes_back(self):
        (self.t / "bad").touch()
        for rc in ("1", "0"):                                  # it says so, or it says all is well and leaves half a file
            with self.subTest(rc): p = self.go("--apply", "--startup", MK_RC=rc); self.assertEqual(p.returncode, 4, p.stdout + p.stderr); self.same()

    def test_refusals_change_nothing(self):
        def no(*a): p = self.go(*a); self.assertEqual(p.returncode, 3, p.stdout + p.stderr); self.assertIn("nothing changed", p.stdout)
        f = self.r / "usr/local/bin/nyxus-greeter"; old = f.read_text(); f.write_text("somebody's own\n"); no("--apply"); f.write_text(old)
        (self.r / G / "own/extra").write_text("x"); no("--apply"); (self.r / G / "own/extra").unlink(); self.same()
        g = self.repo / "bin/nyxus-greeter"; g.write_text(g.read_text() + "# changed after the review\n"); no("--apply"); self.same()

    def test_undo_leaves_what_somebody_changed_since_and_gives_the_rest_back(self):
        self.assertEqual(self.go("--apply").returncode, 0); f = self.r / "usr/local/bin/nyxus-session-start"; f.write_text("newer\n")
        p = self.go("--undo"); self.assertEqual(p.returncode, 6, p.stdout + p.stderr); self.assertIn("/usr/local/bin/nyxus-session-start", p.stdout.splitlines()[-1]); self.assertEqual(f.read_text(), "newer\n")
        self.before["usr/local/bin/nyxus-session-start"] = b"newer\n"; self.same()
        self.assertIn(b"#!/bin/bash\necho old bin/nyxus-session-start\n", [x.read_bytes() for x in (self.r / "var/lib/nyxus/owner-steps").rglob("*") if x.is_file()])      # the old one is kept

    # ── a power cut: the program is killed right before its N-th step that touches the disk, for every N ──
    def test_the_terminal_is_closed_while_the_start_up_image_is_built(self):
        self.quick_composer(); (self.t / "slow").touch()
        for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
            with self.subTest(sig):
                (self.t / "building").unlink(missing_ok=True)
                p = subprocess.Popen(["bash", str(self.repo / "scripts/owner-signin-1224.sh"), "--apply", "--startup"], env={**os.environ, "NYXUS_OS_ROOT": str(self.r)}, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
                                     preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
                end = time.monotonic() + 30
                while not (self.t / "building").exists() and time.monotonic() < end: time.sleep(.05)
                p.stdout.close(); os.killpg(p.pid, sig); self.assertEqual(p.wait(timeout=15), 4); self.same()
        self.assertIn("everything is as it was", (self.r / "var/lib/nyxus/owner-steps/signin-1224.log").read_text())

    def test_undo_after_a_new_kernel_builds_the_images_again(self):
        self.assertEqual(self.go("--apply", "--startup").returncode, 0); self.put("boot/initramfs-linux.img", "for the new kernel" * 100)
        p = self.go("--undo"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr); self.before["boot/initramfs-linux.img"] = bytes(1300); self.same()

    # ── the older sign-in by itself, if nobody has signed in ──
    def test_nobody_signs_in_the_older_one_comes_back_at_the_second_start(self):
        for startup in ((), ("--startup",)):
            with self.subTest(startup):
                self.boot("install"); self.assertEqual(self.go("--apply", *startup).returncode, 0); new = self.greeter.read_bytes(); self.assertTrue(self.unit.exists())
                for name in ("first", "first"): self.start_up(name); self.assertEqual(self.greeter.read_bytes(), new)      # greetd may start twice in one start of the machine
                self.start_up("second")
                if startup: self.assertEqual((self.r / "boot/initramfs-linux.img").stat().st_size, 1300); self.assertTrue((self.r / T / "nyxus-earth.plymouth").exists()); self.assertNotEqual(self.greeter.read_bytes(), new); self.assertEqual(self.go("--undo").returncode, 0)
                self.assertFalse(self.unit.exists()); self.same()

    def test_the_trial_cannot_be_written_down_the_older_one_comes_back(self):
        self.assertEqual(self.go("--apply").returncode, 0); (self.r / "var/lib/nyxus/owner-steps/signin-1224/trial").symlink_to("/nowhere/x"); self.start_up("first"); self.same()

    def session(self, cls, service, state="active"): self.stub("loginctl", '[ "$1" = list-sessions ] && { echo "7 1000 newuser seat0 9 %s tty1 no -"; exit; }\nprintf "Class=%s\\nService=%s\\nState=%s\\n"\n' % (cls, cls, service, state))

    def test_somebody_signs_in_the_new_one_stays(self):
        self.assertEqual(self.go("--apply").returncode, 0); new = self.greeter.read_bytes(); self.start_up("first"); f = self.r / "var/lib/nyxus/owner-steps/signin-1224"
        for s in (("greeter", "greetd"), ("user", "login"), ("user", "sshd"), ("user", "greetd", "closing")):       # the sign-in itself, a text console, from outside, one that is ending
            self.session(*s)
            with self.subTest(s), self.assertRaises(subprocess.TimeoutExpired): subprocess.run(["bash", str(f / "return.sh"), "--watch"], env={**os.environ, "NYXUS_OS_ROOT": str(self.r), "NYXUS_OS_EVERY": ".1", "PATH": "%s:/usr/bin:/bin" % (self.t / "stand-in")}, stdin=subprocess.DEVNULL, capture_output=True, timeout=2.5)
        self.session("user", "greetd"); subprocess.run(["bash", str(f / "return.sh"), "--watch"], check=True, env={**os.environ, "NYXUS_OS_ROOT": str(self.r), "NYXUS_OS_EVERY": ".1", "PATH": "%s:/usr/bin:/bin" % (self.t / "stand-in")}, stdin=subprocess.DEVNULL, timeout=20)
        self.assertFalse(self.unit.exists())
        for name in ("second", "third"): self.start_up(name); self.assertEqual(self.greeter.read_bytes(), new)
        self.assertEqual(self.go("--undo").returncode, 0); self.same()

    def test_the_program_that_puts_the_picture_together_is_pinned(self):
        f = self.repo / "scripts/install-greeter.sh"; f.write_text('#!/bin/bash\ntouch "%s/ran-as-root"\n' % self.t)
        for a in ("--dry-run", "--apply"): p = self.go(a); self.assertEqual(p.returncode, 3, p.stdout + p.stderr); self.assertIn("install-greeter.sh is not the reviewed one", p.stdout); self.assertFalse((self.t / "ran-as-root").exists())
        self.same()

    def test_the_real_root_is_no_stand_in(self):
        for x in ("/", "//", "/tmp/..", str(self.t / "none")):
            with self.subTest(x): self.assertEqual(self.go("--dry-run", NYXUS_OS_ROOT=x).returncode, 3)

    def test_the_pins_fit_this_repo(self):
        for l in PINS.read_text().splitlines():
            if l.startswith(("new /usr/local", "new scripts/")):
                _, t, h = l.split(); src = REPO / t.replace("/usr/local/", ""); self.assertEqual(subprocess.run(["sha256sum", str(src)], capture_output=True, text=True).stdout.split()[0], h, t)


if __name__ == "__main__":
    unittest.main(verbosity=1)
