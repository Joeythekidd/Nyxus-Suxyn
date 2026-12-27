#!/usr/bin/env python3
"""T-0138 (the notes on 55cf9f69): what a power cut leaves behind besides a half unpacked package.

    python3 tests/test_t0138_power_cut.py

pacman's lock, a damaged download, a package nobody offers any more and a server that hardly sends anything: none of
them may keep updates from working, or the login screen from coming up. As in test_t0138_updater.py, the real helper and
the real pacman work in a throw-away folder; nothing on this machine is changed.
"""
import http.server
import importlib.util
import os
import pathlib
import re
import shutil
import subprocess
import sys
import threading
import time
from importlib.machinery import SourceFileLoader

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_look_packages import run_file  # noqa: E402
from test_t0138_updater import HELPER, LOOK, ONE, TWO, UPDATER, Computer  # noqa: E402

# A program that has pacman's library loaded, under another name, while "$@" runs.
BESIDE = ["bash", "-c", """python3 -c 'import ctypes, time; ctypes.CDLL("libalpm.so"); print(1, flush=True); time.sleep(60)' > "$0" & while [[ ! -s "$0" ]]; do sleep 0.05; done; "$@" """]


class Slow(http.server.BaseHTTPRequestHandler):
    """The channel on a server that sends a package file in pieces of `piece` bytes, four a second."""
    folder, piece = None, 1

    def do_GET(self):
        f = self.folder / os.path.basename(self.path)
        if not f.is_file():
            return self.send_error(404)
        data = f.read_bytes()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        step = self.piece if ".pkg.tar" in f.name else len(data)
        try:
            for i in range(0, len(data), step):
                self.wfile.write(data[i:i + step])
                self.wfile.flush()
                time.sleep(0.25 if step < len(data) else 0)
        except OSError:
            pass                        # pacman was stopped

    def log_message(self, *args):
        pass


class PowerCut(Computer):
    def cut_tools(self, download=True):
        """An update to TWO went off when the old files of nyxus-tools were gone. The network is away."""
        self.image()
        self.release(TWO)
        if download:
            subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-Syuw", "--noconfirm"], check=True, capture_output=True)
        else:
            subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-Sy"], check=True, capture_output=True)
            for f in (self.root / "cache").glob("nyxus-tools-*"):
                f.unlink()
        (self.t / "channel").rename(self.t / "away")
        for f in ONE["nyxus-tools"][1]:
            (self.root / f).unlink()
        shutil.rmtree(self.root / "var/lib/pacman/local/nyxus-tools-1-1")
        return self.old_lock()

    def network(self):
        (self.t / "away").rename(self.t / "channel")

    def spare(self):
        """The helper and the updater as nyxus-keyring has them"""
        d = self.root / "usr/lib/nyxus/repair"
        d.mkdir(parents=True)
        for f in (HELPER, UPDATER):
            shutil.copy(f, d)
        return d / HELPER.name

    # ── the lock ─────────────────────────────────────────────────────────────────────────────────────────

    def test_a_lock_from_before_this_start_is_removed(self):
        self.image()
        self.update(*LOOK)
        for run in (self.finish, self.update):
            self.release(TWO)
            lock = self.old_lock()
            out = run()
            self.assertEqual(out.count("the lock that was left behind is removed"), 1, out)
            self.assertEqual([p.name for p in lock.parent.glob("db.lck*")], [])
            self.assertNotIn("left behind", run())
        self.assertEqual(self.have(), dict.fromkeys(ONE, "2"))

    def test_a_lock_that_may_be_in_use_is_left_alone(self):
        self.image()
        self.cut_off("nyxus-apps")
        self.release(TWO)
        before = self.have()
        for why in ("from this start", "a program has the library loaded"):
            lock = self.old_lock()
            if why == "from this start":
                os.utime(lock)
            was, beside = lock.stat(), () if why == "from this start" else (*BESIDE, str(self.t / "ready"))
            for run, rc in ((self.update, 75), (self.finish, 0)):
                with self.subTest(why, run=run.__name__):
                    out = run(rc=rc, beside=beside)
                    self.assertIn("another program is installing software", out)
                    self.assertNotIn("removed.\n", out.replace("is then removed.\n", ""))
                    now = lock.stat()
                    self.assertEqual((now.st_ino, now.st_mtime_ns, self.have()), (was.st_ino, was.st_mtime_ns, before))
                    self.assertEqual([p.name for p in lock.parent.glob("db.lck*")], ["db.lck"])
        self.assertNotIn("another program", self.update())
        self.assertEqual(self.have()["nyxus-apps"], "2")

    def test_a_pacman_that_starts_in_that_moment_keeps_its_lock(self):
        """Between the look at the old lock and the act, somebody removes it and a pacman takes a new one."""
        spec = importlib.util.spec_from_loader("helper", SourceFileLoader("helper", str(HELPER)))
        h = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(h)
        h.ROOT, h.pacman_users, said = str(self.root), lambda: [], []
        h.say, real, lock = said.append, h.swap, self.old_lock()
        new = []

        def swap(a, b):
            if not new:
                lock.unlink()
                lock.touch()
                new.append(lock.stat())
            self.assertTrue(lock.exists())
            real(a, b)
            self.assertTrue(lock.exists())
        h.swap = swap
        self.assertFalse(h.free_lock())
        self.assertEqual((lock.stat().st_ino, lock.stat().st_mtime_ns), (new[0].st_ino, new[0].st_mtime_ns))
        self.assertEqual([p.name for p in lock.parent.glob("db.lck*")], ["db.lck"])
        self.assertRegex(said[0], "^another program is installing software")
        h.swap = real
        self.old_lock()
        self.assertTrue(h.free_lock())
        self.assertFalse(lock.exists())

    # ── the login screen first, and not for long ─────────────────────────────────────────────────────────

    def test_the_login_screen_comes_back_whatever_happens_to_the_rest(self):
        media = {"nyxus-media": ("1", ["opt/nyxus/media/player"], [])}
        for rest in ("a package nobody offers", "a damaged download"):
            with self.subTest(rest):
                self.setUp()
                if rest == "a package nobody offers":
                    self.release({**ONE, **media})
                    self.update("nyxus-media")
                    for f in (self.root / "cache").glob("nyxus-media-*"):
                        f.unlink()
                    self.release(ONE)
                self.cut_tools()
                (self.root / ("opt/nyxus/media/player" if "nobody" in rest else "opt/nyxus/app.py")).unlink()
                for f in (self.root / "cache").glob("nyxus-apps-2-*"):
                    os.truncate(f, 700) if "damaged" in rest else None
                out = self.finish(rc=1)
                self.assertEqual({(self.root / f).read_text() for f in ONE["nyxus-tools"][1]}, {"nyxus-tools 2\n"}, out)
                self.assertIn("nyxus-media" if "nobody" in rest else "nyxus-apps", out.split("could not be finished now")[0].split("\n")[-1])
                self.assertEqual(self.have()["nyxus-tools"], "2")
                self.network()
                self.update()
                self.assertEqual((self.have()["nyxus-apps"], self.have()["arch-thing"]), ("2", "2"))

    def test_a_slow_server_does_not_hold_up_the_login_screen(self):
        for piece, says in ((1, "nothing has arrived"), (60000, "takes too long")):
            with self.subTest(says):
                self.setUp()
                self.image()
                self.release(TWO, big="nyxus-tools")
                self.cut_off("nyxus-tools")
                (self.root / "usr/local/bin/nyxus-greeter").unlink()
                subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-Sy"], check=True, capture_output=True)
                handler = type("Handler", (Slow,), {"folder": self.t / "channel", "piece": piece})
                server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
                self.addCleanup(server.server_close)
                self.addCleanup(server.shutdown)
                threading.Thread(target=server.serve_forever, daemon=True).start()
                conf = self.root / "pacman.conf"
                text = conf.read_text()
                conf.write_text(re.sub("Server = .*", "Server = http://127.0.0.1:%d" % server.server_port, text))
                begin, before = time.monotonic(), self.have()
                out = self.finish(rc=1, NYXUS_HELPER_TEST_LIMITS="2 4 9")
                self.assertLess(time.monotonic() - begin, 15)
                self.assertIn(says, out)
                self.assertIn("could not be downloaded", out)
                self.assertEqual((self.have(), list((self.root / "var/lib/pacman").glob("db.lck*"))), (before, []))
                conf.write_text(text)
                self.finish()                                          # the next start goes on
                self.assertEqual((self.root / "usr/local/bin/nyxus-greeter").read_text(), "nyxus-tools 2\n")
                self.assertEqual(self.finish(), "")

    def test_systemd_asks_it_to_stop(self):
        self.cut_tools(download=False)
        self.network()
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), type("Handler", (Slow,), {"folder": self.t / "channel"}))
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        conf = self.root / "pacman.conf"
        conf.write_text(re.sub("Server = .*", "Server = http://127.0.0.1:%d" % server.server_port, conf.read_text()))
        out = self.finish(rc=1, beside=("bash", "-c", '"$@" & p=$!; sleep 3; kill -TERM $p; wait $p', "_"))
        self.assertIn("it is stopped", out)
        self.assertEqual(list((self.root / "var/lib/pacman").glob("db.lck*")), [])

    def test_a_damaged_download_and_no_network(self):
        for greeter in (True, False):
            with self.subTest(greeter=greeter):
                self.setUp()
                spare = self.spare()
                self.cut_tools()
                if greeter:
                    self.put("usr/local/bin/nyxus-greeter", "whole\n")
                for f in (self.root / "cache").glob("nyxus-tools-2-*"):
                    os.truncate(f, 700)
                begin = time.monotonic()
                out = self.finish(rc=1, helper=spare)
                self.assertLess(time.monotonic() - begin, 15)
                self.assertIn("its downloaded file was damaged when the computer went off, and it could not be downloaded again", out)
                self.assertIn("so it starts. The next update finishes" if greeter else "cannot start without it. Press Ctrl+Alt+F2", out)
                # The updater is there for the next update, and that one goes through at once.
                for f, own in (("usr/local/bin/nyxus-update", UPDATER), ("usr/local/libexec/nyxus-updater-helper", HELPER)):
                    self.assertEqual((self.root / f).read_bytes(), own.read_bytes())
                    self.assertTrue(os.access(self.root / f, os.X_OK))
                self.network()
                self.update("nyxus-tools")
                self.assertEqual({(self.root / f).read_text() for f in ONE["nyxus-tools"][1]}, {"nyxus-tools 2\n"})
                self.assertEqual(self.finish(helper=spare), "")

    def test_a_damaged_download_and_a_network(self):
        self.cut_tools()
        for f in (self.root / "cache").glob("*-2-*"):
            os.truncate(f, 700)
        self.network()
        self.finish()
        self.assertEqual((self.root / "usr/local/bin/nyxus-greeter").read_text(), "nyxus-tools 2\n")
        self.assertIn("a downloaded file was damaged", self.update())
        self.assertEqual(self.have(), dict.fromkeys(("arch-thing", "nyxus-tools", "nyxus-apps"), "2"))

    def test_a_repair_that_is_cut_off_itself_goes_on_at_the_next_start(self):
        """The old lock is gone by then, and nothing is half unpacked: the second cut came between two packages."""
        self.cut_tools()
        self.finish()
        (self.root / "opt/nyxus/app.py").unlink()
        self.assertEqual(self.finish(), "")
        self.put("var/lib/nyxus/unfinished", "")
        self.assertIn("finishing nyxus-apps\n", self.finish())
        self.assertEqual((self.root / "opt/nyxus/app.py").read_text(), "nyxus-apps 2\n")
        self.assertEqual(self.finish(), "")


if __name__ == "__main__":
    run_file()
