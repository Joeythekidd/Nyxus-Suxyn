"""APP-store finish: offline, the three signature/hash failures, the reviewed-recipe refusal,
cancel that is checked, Flatpak permissions, search paging.
Run: python3 -m unittest tests.test_store_finish   (from the shell's folder)

Same SEALED PATH harness as tests/test_store_q021.py (stand-ins + plain tools only, a canary for
every privileged / package tool, each test fails if one is reached). Nothing touches the system."""
import json
import os
import select
import signal
import subprocess
import sys
import time
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_store_q021 import Base, IO, write_exec  # noqa: E402

SLOW_PACMAN = r'''#!/usr/bin/env python3
import json, os, sys, time
st = os.environ["STUB_STATE"]; f = os.path.join(st, "local.json")
local = json.load(open(f)) if os.path.exists(f) else {}
a = sys.argv[1:]; names = [x for x in a if not x.startswith("-")]
op = "".join(x[1:] for x in a if x.startswith("-") and not x.startswith("--"))
if op.startswith("Q"):
    for n in names:
        if n in local: print(n, local[n])
    sys.exit(0 if all(n in local for n in names) else 1)
# T-0050 (the load flake): no clock decides when this "install" ends. It used to sleep 6 s and then write, so on a
# loaded machine a stop that took longer than that found the package installed and the test went red. Now it says
# who it is (slow.pid), reports the step, and stays in the middle of it until the test lets it go (slow.go).
tmp_pid = os.path.join(st, "slow.pid.tmp")
with open(tmp_pid, "w") as pf:
    pf.write(str(os.getpid()))
os.replace(tmp_pid, os.path.join(st, "slow.pid"))
print("(1/1) installing " + names[0], flush=True)
t0 = time.time()
while not os.path.exists(os.path.join(st, "slow.go")) and time.time() - t0 < 600: time.sleep(0.05)
local[names[0]] = "1-1"; json.dump(local, open(f, "w")); sys.exit(0)
'''
PARU = r'''#!/bin/sh
echo "paru $*" >> "$STUB_STATE/calls"
echo "nyxus-pkgsign-makepkg: demo was not built: its build script is not the one you reviewed in the Store. (It changed before the build started.)" >&2
exit 1
'''


class Finish(Base):
    def test_explain_signature_and_recipe_failures(self):
        m = self.module()
        e = m._explain("install", ['error: key "8F1D" could not be looked up remotely', "error: required key missing from keyring",
                                   "error: failed to commit transaction (unexpected error)"], 1)
        self.assertIn("trusted keys", e["error"]); self.assertEqual(e["fix"], "upgrade")
        e = m._explain("install", ["error: failed to commit transaction (invalid or corrupted package (PGP signature))"], 1)
        self.assertIn("did not match its signature", e["error"]); self.assertEqual(e["fix"], "retry")
        e = m._explain("install", ["nyxus-pkgsign-makepkg: x was not built: its build script is not the one you reviewed in the Store."], 1)
        self.assertIn("changed after you reviewed", e["error"]); self.assertEqual(e["fix"], "review")
        e = m._explain("install", ["signing failed (nyxus-pkgsign exit 3); pacman will refuse the unsigned files"], 3)
        self.assertIn("could not be signed", e["error"]); self.assertEqual(e["fix"], "")

    def test_offline_is_read_without_a_socket_and_said(self):
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        (self.t / "fx.json").write_text(json.dumps({"updates": [{"id": "linux", "dlSize": 1}], "pool": [
            {"id": "yay-bin", "name": "yay-bin", "summary": "x", "source": "aur"}]}))
        self.assertTrue(json.loads(self.io("net"))["online"])
        (self.state / "offline").write_text("")
        n = json.loads(self.io("net"))
        self.assertFalse(n["online"])
        u = json.loads(self.io("updates"))
        self.assertFalse(u["ok"]); self.assertEqual(u["updates"], []); self.assertEqual(u["checked"], 0)
        self.assertIn("offline", u["errors"][0])
        s = json.loads(self.io("search", "yay", "--aur"))
        self.assertEqual(s["aur"], [])
        self.assertTrue(any("offline" in x for x in s["notes"]), s["notes"])

    def test_real_mode_reads_the_routing_table(self):
        m = self.module(STORE_MODE="")
        self.assertIn(m._net()["online"], (True, False))     # whatever this machine is: a bool, no exception, no socket

    def test_cancel_stops_the_whole_job_and_checks_what_it_left(self):
        write_exec(self.stub / "pacman", SLOW_PACMAN)
        p = subprocess.Popen([sys.executable, str(IO), "transaction", "install", "pacman", "krita"], stdout=subprocess.PIPE,
                             bufsize=0, env=self.env)
        pid_file = self.state / "slow.pid"

        def _cleanup():
            if p.poll() is None:
                p.kill()
                p.wait()
            if pid_file.exists():
                try:
                    os.kill(int(pid_file.read_text().strip()), signal.SIGKILL)
                except (OSError, ValueError):
                    pass

        self.addCleanup(_cleanup)
        fd = p.stdout.fileno()
        buf = bytearray()
        lines = []

        def drain(wait_s):
            r, _, _ = select.select([fd], [], [], max(0.0, wait_s))
            if not r:
                return False
            chunk = os.read(fd, 65536)
            if not chunk:
                return None
            buf.extend(chunk)
            while True:
                nl = buf.find(b"\n")
                if nl < 0:
                    break
                lines.append(buf[:nl].decode("utf-8", "replace"))
                del buf[:nl + 1]
            return True

        # Wait until store-io has installed its cancel handler, spawned the job, emitted the
        # stand-in's line event, and slow.pid is written on disk (PRP-0120: no startup race).
        deadline = time.monotonic() + 90
        seen = False
        while time.monotonic() < deadline:
            got = drain(min(0.2, deadline - time.monotonic()))
            if any("installing krita" in ln for ln in lines):
                seen = True
                break
            if got is None:
                break
        self.assertTrue(seen, "the stand-in job never started")
        pid_deadline = time.monotonic() + 10
        while not pid_file.exists() and time.monotonic() < pid_deadline:
            time.sleep(0.02)
        self.assertTrue(pid_file.exists(), "slow.pid was never written")
        pid = int(pid_file.read_text().strip())

        def gone():
            try:
                with open("/proc/%d/stat" % pid) as f:
                    return f.read().rsplit(")", 1)[1].split()[0] == "Z"      # a zombie has ended; it only waits for its parent
            except (FileNotFoundError, ProcessLookupError):
                return True

        # Send SIGTERM and drain until EOF; if extreme load delayed signal handling and the
        # stand-in is still alive, retry SIGTERM periodically rather than hanging to timeout.
        p.send_signal(signal.SIGTERM)
        last_sig = time.monotonic()
        end_deadline = time.monotonic() + 120
        while time.monotonic() < end_deadline:
            got = drain(min(0.2, end_deadline - time.monotonic()))
            if got is None:
                break
            if p.poll() is None and not gone() and time.monotonic() - last_sig >= 1.0:
                p.send_signal(signal.SIGTERM)
                last_sig = time.monotonic()
        p.wait(timeout=max(1, end_deadline - time.monotonic()))
        p.stdout.close()
        if buf:
            lines.append(buf.decode("utf-8", "replace"))
        done = [json.loads(l) for l in lines if l.strip() and '"done"' in l][-1]
        self.assertTrue(done["cancelled"]); self.assertFalse(done["ok"])
        self.assertIn("not installed (checked after the stop)", done["error"])
        self.assertEqual(done["fix"], "retry")
        # "the whole job": the stand-in pacman itself is gone. It is asked for by its pid, with a deadline, instead of
        # sleeping 7 s and looking for what it would have written. Then it is let go: had it survived, it would write.
        t0 = time.time()
        while not gone() and time.time() - t0 < 60:
            time.sleep(0.1)
        self.assertTrue(gone(), "the stand-in pacman (pid %d) outlived the stop" % pid)
        (self.state / "slow.go").write_text("")
        self.assertNotIn("krita", json.loads((self.state / "local.json").read_text()))

    def test_cancel_between_two_steps_checks_instead_of_saying_nothing_changed(self):
        """PRP-0060: the stop lands when step 1 has ended and step 2 has not begun, so no child is alive. Step 2 must not
        run, and the answer must come from a check, not from "nothing was changed"."""
        (self.state / "local.json").write_text("{}")
        mark = self.state / "ran"
        write_exec(self.stub / "pacman", "#!/bin/sh\necho \"$1\" >> '%s'\n" % mark)
        drive = (
            "import importlib.util, os, signal, sys\n"
            "s = importlib.util.spec_from_file_location('store_io', sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
            "m._upgrade_commands = lambda *a, **k: [[sys.argv[2], 'one'], [sys.argv[2], 'two']]\n"
            "real = m._emit\n"
            "def emit(o):\n"
            "    real(o)\n"
            "    if o.get('event') == 'start' and o.get('step') == int(sys.argv[3]): os.kill(os.getpid(), signal.SIGTERM)\n"
            "m._emit = emit\n"
            "m.cmd_transaction('upgrade', 'all', [])\n")
        for step, ran, says in ((2, "one\n", "Stopped partway"), (1, "", "Nothing was changed")):
            if mark.exists():
                mark.unlink()
            r = subprocess.run([sys.executable, "-B", "-c", drive, str(IO), str(self.stub / "pacman"), str(step)], capture_output=True, text=True, env=self.env, timeout=60)
            done = [json.loads(x) for x in r.stdout.splitlines() if '"done"' in x]
            self.assertEqual(len(done), 1, r.stdout + r.stderr)
            self.assertTrue(done[0]["cancelled"]); self.assertFalse(done[0]["ok"])
            self.assertIn(says, done[0]["error"])
            self.assertEqual(mark.read_text() if mark.exists() else "", ran)

    def test_cancel_after_it_finished_says_so(self):
        m = self.module()
        (self.state / "local.json").write_text(json.dumps({"gimp": "3.0-1", "krita": "5.3-1"}))
        from unittest import mock
        with mock.patch.dict(os.environ, self.env, clear=True):      # the stand-ins read STUB_STATE at call time
            r = m._after_stop("install", "pacman", ["krita"], 0)
            r2 = m._after_stop("install", "pacman", ["steam"], -15)
        self.assertIn("not installed", r2["error"]); self.assertEqual(r2["fix"], "retry")
        self.assertTrue(r.get("stoppedLate")); self.assertIn("already finished", r["error"])

    def test_recipe_changed_after_review_offers_review_again(self):
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        (self.t / "fx.json").write_text(json.dumps({"pkgbuild": {"demo": "pkgname=demo\npkgver=2\n"}}))
        d, _ = self.done("install", "aur", "demo", "--aur", "--reviewed=" + "0" * 64)
        self.assertFalse(d["ok"]); self.assertEqual(d["fix"], "review")
        self.assertIn("changed after you reviewed", d["error"])
        self.assertEqual([c for c in self.calls() if c.startswith("paru")], [])     # nothing was built

    def test_reviewed_build_refused_by_the_signing_wrapper_is_explained(self):
        write_exec(self.stub / "paru", PARU)
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        text = "pkgname=demo\npkgver=2\n"
        (self.t / "fx.json").write_text(json.dumps({"pkgbuild": {"demo": text}}))
        import hashlib
        d, _ = self.done("install", "aur", "demo", "--aur", "--reviewed=" + hashlib.sha256(text.encode()).hexdigest())
        self.assertFalse(d["ok"]); self.assertEqual(d["fix"], "review")
        self.assertIn("was not built", d["detail"])

    def test_flatpak_permissions_in_plain_words(self):
        m = self.module()
        items = m._perm_items("[Context]\nshared=network;ipc;\nsockets=x11;pulseaudio;\ndevices=all;\n"
                              "filesystems=xdg-music:ro;home;!xdg-download;\n[Session Bus Policy]\norg.mpris.MediaPlayer2.x=own\n"
                              "org.freedesktop.Flatpak=talk\n")
        ids = {i["id"]: i for i in items}
        self.assertEqual(ids["network"]["risk"], "high")
        self.assertEqual(ids["devices:all"]["risk"], "high")
        self.assertEqual(ids["fs:home"]["risk"], "high")
        self.assertEqual(ids["fs:xdg-music:ro"]["risk"], "medium")
        self.assertIn("Reads your Music folder", ids["fs:xdg-music:ro"]["label"])
        self.assertNotIn("fs:!xdg-download", ids)
        self.assertEqual(ids["bus:org.freedesktop.Flatpak"]["risk"], "high")
        self.assertEqual(ids["bus:org.mpris.MediaPlayer2.x"]["risk"], "low")

    def test_search_pages_beyond_sixty(self):
        self.env["STORE_FIXTURE"] = str(self.t / "fx.json")
        pool = [{"id": "lib%04d" % i, "name": "lib%04d" % i, "summary": "x", "source": "pacman"} for i in range(500)]
        (self.t / "fx.json").write_text(json.dumps({"pool": pool}))
        s = json.loads(self.io("search", "lib"))
        self.assertEqual(len(s["pacman"]), 60); self.assertEqual(s["pacmanTotal"], 500)
        s = json.loads(self.io("search", "lib", "--limit=300"))
        self.assertEqual(len(s["pacman"]), 300)
        s = json.loads(self.io("search", "lib", "--limit=99999"))
        self.assertEqual(len(s["pacman"]), 500)

    # ── honest load failures (store-reland-1213, gaps 3-4): a backend with no answer is an error, never an empty list ──
    def _call(self, m, fn, *a):
        import io
        import contextlib
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            fn(*a)
        return json.loads(buf.getvalue())

    def test_run_ex_says_why(self):
        m = self.module()
        out, why = m._run_ex(["sh", "-c", "echo boom >&2; exit 3"])
        self.assertEqual(out, ""); self.assertIn("boom", why)
        out, why = m._run_ex(["/nonexistent/tool-xyz"])
        self.assertEqual(out, ""); self.assertIn("could not run", why)
        out, why = m._run_ex(["sh", "-c", "echo hi"])
        self.assertEqual((out.strip(), why), ("hi", ""))
        out, why = m._run_ex(["sh", "-c", "exit 1"])        # an empty answer with a failing exit is a failure
        self.assertNotEqual(why, "")

    def test_installed_fails_honestly(self):
        m = self.module()
        m.MOCK = False
        m._run_ex = lambda cmd, timeout=20, ok_rc=(0,): ("", "pacman failed: database is locked")
        r = self._call(m, m.cmd_installed, True, True)
        self.assertFalse(r["ok"]); self.assertIn("locked", r["error"]); self.assertEqual(r["installed"], [])
        m._run_ex = lambda cmd, timeout=20, ok_rc=(0,): ("", "")
        r = self._call(m, m.cmd_installed, True, True)
        self.assertFalse(r["ok"]); self.assertIn("no package list", r["error"])

    def test_history_unreadable_log_is_an_error(self):
        m = self.module()
        m.MOCK = False
        m.PACMAN_LOG = self.t / "no-such-dir" / "pacman.log"
        r = self._call(m, m.cmd_history, 50)
        self.assertFalse(r["ok"]); self.assertIn("could not be read", r["error"])
        (self.t / "pacman.log").write_text("[2026-12-01T10:00:00+0000] [ALPM] installed foo (1.0-1)\n")
        m.PACMAN_LOG = self.t / "pacman.log"
        m.HAS_FLATPAK = False
        r = self._call(m, m.cmd_history, 50)
        self.assertTrue(r["ok"]); self.assertEqual(r["events"][0]["name"], "foo")

    def test_flatpak_list_failure_is_remembered(self):
        m = self.module()
        m.MOCK = False; m.HAS_FLATPAK = True
        m.subprocess = type("S", (), {"run": staticmethod(lambda *a, **k: type("R", (), {"returncode": 1, "stdout": "", "stderr": "error: no remote\n"})()),
                                      "TimeoutExpired": subprocess.TimeoutExpired})
        self.assertEqual(m._flatpak_installed(), {})
        self.assertIn("no remote", m.FLATPAK_ERR)


    # ── fixes after the independent check (round 2) ──
    def test_after_stop_never_guesses_when_it_cannot_check(self):
        m = self.module()
        # a local .flatpakref has no name to check: not "it is installed"
        for action, src in (("local", "flatpak"), ("install", "flatpak")):
            r = m._after_stop(action, src, ["/tmp/x.flatpakref"], -15)
            self.assertIn("could not be checked", r["error"]); self.assertFalse(r.get("stoppedLate"))
        # pacman or flatpak missing / failing: install AND remove say so, neither claims done
        m.shutil = type("Sh", (), {"which": staticmethod(lambda n: None), "disk_usage": __import__("shutil").disk_usage})
        m.STUB = False
        for action in ("install", "remove"):
            r = m._after_stop(action, "pacman", ["krita"], -15)
            self.assertIn("could not be checked", r["error"]); self.assertFalse(r.get("stoppedLate"))
        m.HAS_FLATPAK = False
        for action in ("install", "remove"):
            r = m._after_stop(action, "flatpak", ["org.x.App"], -15)
            self.assertIn("could not be checked", r["error"]); self.assertFalse(r.get("stoppedLate"))

    def test_verify_pacman_error_is_not_uninstalled(self):
        m = self.module()
        m.STUB = False
        m.shutil = type("Sh", (), {"which": staticmethod(lambda n: "/x/pacman")})
        fake = lambda rc, out, err: (lambda *a, **k: type("R", (), {"returncode": rc, "stdout": out, "stderr": err})())
        m.subprocess = type("S", (), {"run": staticmethod(fake(1, "", "error: failed to initialize alpm library\n"))})
        self.assertEqual(m._verify("remove", "pacman", ["krita"], unknown="?"), "?")
        self.assertEqual(m._verify("remove", "pacman", ["krita"]), "")          # default: a backend's own 0 stays trusted
        m.subprocess = type("S", (), {"run": staticmethod(fake(1, "", "error: package 'krita' was not found\n"))})
        self.assertEqual(m._verify("remove", "pacman", ["krita"], unknown="?"), "")   # really gone
        self.assertIn("is not installed", m._verify("install", "pacman", ["krita"], unknown="?"))

    def test_sources_fail_honestly(self):
        m = self.module()
        m.MOCK = False
        m._run_ex = lambda cmd, timeout=20, ok_rc=(0,): ("", "pacman failed: database is locked")
        r = self._call(m, m.cmd_sources, True, True)
        self.assertFalse(r["ok"]); self.assertIn("locked", r["error"])

    def test_flatpak_history_failure_reported(self):
        m = self.module()
        m.MOCK = False; m.HAS_FLATPAK = True
        (self.t / "pacman.log").write_text("")
        m.PACMAN_LOG = self.t / "pacman.log"
        m._run_ex = lambda cmd, timeout=20, ok_rc=(0,): ("", "flatpak failed: no installation")
        r = self._call(m, m.cmd_history, 50)
        self.assertTrue(r["ok"]); self.assertIn("no installation", r["flatpakError"])


    # ── round 3 ──
    def _fake_run(self, rc, out, err):
        return lambda *a, **k: type("R", (), {"returncode": rc, "stdout": out, "stderr": err})()

    def test_verify_flatpak_failure_is_not_uninstalled(self):
        m = self.module()
        m.STUB = False; m.HAS_FLATPAK = True
        m._stub_guard = lambda c: c
        m.subprocess = type("S", (), {"run": staticmethod(self._fake_run(1, "", "error: Unable to open system installation\n"))})
        self.assertEqual(m._verify("remove", "flatpak", ["org.x.App"], unknown="?"), "?")
        r = m._after_stop("remove", "flatpak", ["org.x.App"], -15)
        self.assertIn("could not be checked", r["error"]); self.assertFalse(r.get("stoppedLate"))
        m.subprocess = type("S", (), {"run": staticmethod(self._fake_run(1, "", "error: org.x.App/x86_64/master is not installed\n"))})
        self.assertEqual(m._verify("remove", "flatpak", ["org.x.App"], unknown="?"), "")     # really gone
        self.assertIn("is not installed", m._verify("install", "flatpak", ["org.x.App"], unknown="?"))

    def test_verify_pacman_warning_does_not_hide_a_missing_package(self):
        m = self.module()
        m.STUB = False
        m.shutil = type("Sh", (), {"which": staticmethod(lambda n: "/x/pacman")})
        err = "warning: config file /etc/pacman.conf, line 9: directive 'X' in section 'options' not recognized.\nerror: package 'krita' was not found\n"
        m.subprocess = type("S", (), {"run": staticmethod(self._fake_run(1, "", err))})
        self.assertIn("is not installed", m._verify("install", "pacman", ["krita"], unknown="?"))
        self.assertEqual(m._verify("remove", "pacman", ["krita"], unknown="?"), "")

    def test_sources_flatpak_failure_keeps_the_page(self):
        m = self.module()
        m.MOCK = False; m.HAS_FLATPAK = True
        def rx(cmd, timeout=20, ok_rc=(0,)):
            if cmd[0] == "flatpak" and cmd[1] == "remotes":
                return "", "flatpak failed: no installation"
            return "extra krita 1-1\n", ""
        m._run_ex = rx
        m._run = lambda cmd, timeout=20: ""
        r = self._call(m, m.cmd_sources, True, True)
        self.assertTrue(r["ok"]); self.assertIn("no installation", r["flatpakError"])


    # ── round 4: no hidden failure left on Installed / Sources ──
    def test_orphans_rc1_empty_is_none_but_a_real_failure_is_reported(self):
        m = self.module()
        out, why = m._run_ex(["sh", "-c", "exit 1"], 5, ok_rc=(0, 1))
        self.assertEqual((out, why), ("", ""))                      # pacman -Qdtq: nothing unneeded
        out, why = m._run_ex(["sh", "-c", "echo 'error: failed to init transaction' >&2; exit 2"], 5, ok_rc=(0, 1))
        self.assertIn("failed to init", why)
        out, why = m._run_ex(["sh", "-c", "echo 'error: failed to initialize alpm library' >&2; exit 1"], 5, ok_rc=(0, 1))
        self.assertIn("alpm", why)                                  # pacman exits 1 on errors too
        out, why = m._run_ex(["sh", "-c", "echo 'warning: x' >&2; exit 1"], 5, ok_rc=(0, 1))
        self.assertEqual(why, "")                                   # a warning with exit 1 and no output is still "none"

    def test_sources_reports_orphans_and_remote_ls_failures(self):
        m = self.module()
        m.MOCK = False; m.HAS_FLATPAK = True
        def rx(cmd, timeout=20, ok_rc=(0,)):
            if cmd[:2] == ["flatpak", "remotes"]:
                return "flathub\thttps://x\tsystem\n", ""
            if cmd[:2] == ["flatpak", "remote-ls"]:
                return "", "flatpak failed: remote metadata missing"
            if cmd[:2] == ["pacman", "-Qdtq"]:
                return "", "pacman failed: could not open database"
            return "extra krita 1-1\n", ""
        m._run_ex = rx; m._run = lambda cmd, timeout=20: ""
        r = self._call(m, m.cmd_sources, True, True)
        self.assertTrue(r["ok"])
        self.assertTrue(r["flatpakRemotes"][0]["appsError"])
        self.assertIn("flathub: flatpak failed", r["flatpakError"]); self.assertIn("database", r["orphansError"])

    def test_installed_reports_orphans_failure(self):
        m = self.module()
        m.MOCK = False; m.HAS_FLATPAK = False
        blk = "Name            : krita\nVersion         : 1-1\nInstalled Size  : 1.00 MiB\nInstall Reason  : Explicitly installed\n"
        def rx(cmd, timeout=20, ok_rc=(0,)):
            if cmd[:2] == ["pacman", "-Qi"]:
                return blk, ""
            if cmd[:2] == ["pacman", "-Qdtq"]:
                return "", "pacman failed: could not open database"
            return "", ""
        m._run_ex = rx; m._run = lambda cmd, timeout=20: ""
        r = self._call(m, m.cmd_installed, False, False)
        self.assertTrue(r["ok"]); self.assertIn("database", r["orphansError"])


if __name__ == "__main__":
    unittest.main()
