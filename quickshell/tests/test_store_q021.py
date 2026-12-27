"""Q-021 Store: honest results, the last update, the root path.
Run: python3 -m unittest tests.test_store_q021   (from the shell's folder)

Everything runs in STORE_MODE=stub against stand-ins written into a temporary
folder (pkexec that never elevates, a fake pacman over a JSON "repository",
a helper with the real `# verbs:` contract).

SEALED PATH (incident 12-04 07:46): the test process hands store-io a PATH
of two temporary folders ONLY: the stand-ins, and a folder of plain tools
(sh, python3, cat, ...) as symlinks. Never /usr/bin. Every privileged,
package or system tool that has no real stand-in gets a CANARY that records
the call and exits 97; each test fails if a canary was reached. store-io in
stub mode throws its own ambient PATH away, refuses a tools folder that holds
such a tool, and refuses to start any program that is not a stand-in or a
plain tool. Nothing touches the system.

WORK FOLDERS (Q-021c D12): under the kernel seal a stand-in can change files
ONLY beneath the folders named in STORE_STUB_WRITE, each one made for it by
the harness and marked with an empty `.nyxus-stub-work` file. Here that is
the state folder (the stand-ins' call log and fake package list) and the
canary folder (where a canary records that it was reached). Everything else,
this test's own stand-ins and fake home included, is read-only to them."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
import shutil
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
IO = HERE / "store-io.py"
# every privileged / package / system tool: a stand-in or a canary, never real
DANGEROUS = ("sudo", "sudoedit", "pkexec", "run0", "doas", "su", "runuser", "paccache", "pacman", "pacman-key", "makepkg",
             "systemctl", "systemd-run", "snapper", "btrfs", "mkinitcpio", "flatpak", "paru", "yay", "grub-install",
             "grub-mkconfig", "grub-editenv", "grub-reboot", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl",
             "gdbus", "dbus-send", "reboot", "shutdown", "poweroff", "timedatectl", "mount", "umount", "nyxus-update",
             "nyxus-pkg-helper", "nyxus-update-helper", "nyxus-undo", "nyxus-backup-helper")
# the plain tools the stand-ins may use (symlinked into the tools folder)
TOOLS = ("sh", "bash", "env", "cat", "date", "dirname", "basename", "mkdir", "sleep", "printf", "true", "false")
WORK_MARK = ".nyxus-stub-work"      # store-io STUB_WRITE_MARK: marks a folder the stand-ins may write in

PKEXEC = '#!/bin/sh\necho "pkexec $*" >> "$STUB_STATE/calls"\n[ -e "$STUB_STATE/deny" ] && exit 126\nexec "$@"\n'
HELPER = ('#!/bin/sh\n# verbs: install remove remove-deps clean-cache install-file update\n'
          'v=$1; shift\ncase $v in install) exec pacman -S --needed "$@";; remove-deps) exec pacman -Rs "$@";;'
          ' clean-cache) exec paccache -rk2;; update) exec pacman -Syu;; esac\nexit 2\n')
LEGACY_HELPER = '#!/bin/sh\ncase $1 in install) shift; exec pacman -S "$@";; esac\n'
PACMAN = r'''#!/usr/bin/env python3
import json, os, sys
st = os.environ["STUB_STATE"]; f = os.path.join(st, "local.json")
local = json.load(open(f)) if os.path.exists(f) else {}
repo = {"krita": "5.3-1", "fake": "1-1", "steam": "1-1"}
a = sys.argv[1:]; names = [x for x in a if not x.startswith("-")]
open(os.path.join(st, "calls"), "a").write("pacman " + " ".join(a) + "\n")
op = "".join(x[1:] for x in a if x.startswith("-") and not x.startswith("--"))
if op.startswith("Q"):
    miss = [n for n in names if n not in local]
    for n in names:
        if n in local: print(n, local[n])
    sys.exit(1 if miss else 0)
if op.startswith("S"):
    for n in names:
        if n not in repo:
            print("error: target not found: " + n, file=sys.stderr); sys.exit(1)
    if "steam" in names:
        print("error: failed to commit transaction (conflicting files)\nsteam: /usr/bin/steam exists in filesystem", file=sys.stderr); sys.exit(1)
    for i, n in enumerate(names, 1):
        print("(%d/%d) installing %s" % (i, len(names), n), flush=True)
        if n != "fake": local[n] = repo[n]
if op.startswith("R"):
    for n in names: local.pop(n, None)
json.dump(local, open(f, "w")); sys.exit(0)
'''
NYXUS_UPDATE = ('#!/bin/sh\n# case: --rollback) --expect) --yes)\necho "nyxus-update $*" >> "$STUB_STATE/calls"\n'
                'case "$*" in *1..2*) echo "The last update is not the one you were shown."; exit 23;; esac\nexit 0\n')

PACLOG = """[2026-12-02T05:16:10-0500] [PACMAN] Running 'pacman -Su --noconfirm --ignore openssh'
[2026-12-02T05:16:12-0500] [ALPM-SCRIPTLET] ==> root: 41
[2026-12-02T05:16:13-0500] [ALPM] transaction started
[2026-12-02T05:16:20-0500] [ALPM] upgraded harfbuzz (12.1.0-1 -> 12.2.0-1)
[2026-12-02T05:16:25-0500] [ALPM] transaction completed
[2026-12-02T05:16:40-0500] [ALPM-SCRIPTLET] ==> root: 42
[2026-12-03T05:16:17-0500] [PACMAN] Running 'pacman -Sy'
[2026-12-03T05:16:19-0500] [PACMAN] Running '/usr/bin/pacman -Syu --needed --noconfirm'
[2026-12-03T05:17:04-0500] [ALPM-SCRIPTLET] ==> root: 69
[2026-12-03T05:17:15-0500] [ALPM] transaction started
[2026-12-03T05:17:20-0500] [ALPM] upgraded linux (7.3.5.arch1-1 -> 7.3.6.arch1-1)
[2026-12-03T05:17:22-0500] [ALPM] upgraded mesa (1:26.0.1-1 -> 1:26.0.2-1)
[2026-12-03T05:17:29-0500] [ALPM] installed libplacebo-extra (7.351.0-1)
[2026-12-03T05:17:30-0500] [ALPM] removed oldlib (1.0-1)
[2026-12-03T05:17:32-0500] [ALPM] transaction completed
[2026-12-03T05:24:17-0500] [ALPM-SCRIPTLET] ==> root: 70
[2026-12-03T06:00:00-0500] [PACMAN] Running 'pacman -Su'
[2026-12-03T09:00:00-0500] [PACMAN] Running 'pacman -S --needed --noconfirm gimp'
[2026-12-03T09:00:01-0500] [ALPM-SCRIPTLET] ==> root: 71
[2026-12-03T09:00:02-0500] [ALPM] transaction started
[2026-12-03T09:00:20-0500] [ALPM] installed gimp (3.0.6-1)
[2026-12-03T09:00:22-0500] [ALPM] transaction completed
[2026-12-03T09:00:30-0500] [ALPM-SCRIPTLET] ==> root: 72
"""

AULOG = """===== 2026-12-02 05:16:00 nyxus-autoupdate start =====
==> root: 41
==> root: 42
updated 1 packages OK (snapshot #40).
sent: [auto-update box] updated 1 packages OK (snapshot #40).
===== 2026-12-02 05:16:41 done =====
===== 2026-12-03 05:16:00 nyxus-autoupdate start =====
sent: [auto-update box] SKIPPED today's update (3 pkgs): it would break the Hyprland 0.56.2 pin. Nothing changed.
===== 2026-12-04 05:16:00 nyxus-autoupdate start =====
nothing to update
===== 2026-12-05 05:16:00 nyxus-autoupdate start =====
on battery — skipping
"""


def write_exec(p: Path, text: str) -> None:
    p.write_text(text)
    p.chmod(0o755)


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        self.t = t
        self.stub, self.tools, self.state, self.home = t / "stub", t / "tools", t / "state", t / "home"
        self.canary = t / "canary"
        for d in (self.stub, self.tools, self.state, self.home, self.canary):
            d.mkdir()
        for d in (self.state, self.canary):         # the only folders a sealed stand-in may write in
            (d / WORK_MARK).write_text("")
        write_exec(self.stub / "pkexec", PKEXEC)
        write_exec(self.stub / "pacman", PACMAN)
        write_exec(self.stub / "nyxus-pkg-helper", HELPER)
        write_exec(self.stub / "nyxus-update", NYXUS_UPDATE)
        write_exec(self.stub / "paccache", '#!/bin/sh\necho "paccache $*" >> "$STUB_STATE/calls"\n')
        self.canary_log = self.canary / "canary.log"
        for name in DANGEROUS:
            if not (self.stub / name).exists():
                write_exec(self.stub / name, '#!/bin/sh\necho "CANARY %s $*" >> "%s"\nexit 97\n' % (name, self.canary_log))
        for name in TOOLS:
            real = shutil.which(name, path=os.defpath + ":/usr/bin")
            self.assertTrue(real, name)
            os.symlink(real, self.tools / name)
        os.symlink(os.path.realpath(sys.executable), self.tools / "python3")
        (self.state / "local.json").write_text(json.dumps({"gimp": "3.0-1"}))
        (t / "pacman.log").write_text(PACLOG)
        (t / "au.log").write_text(AULOG)
        # built from nothing, NOT from os.environ: no ambient PATH can leak in
        self.env = dict(HOME=str(self.home), PATH=f"{self.stub}:{self.tools}", LANG="C", STORE_MODE="stub",
                        STORE_STUB_DIR=str(self.stub), STORE_STUB_TOOLS=str(self.tools),
                        STORE_STUB_WRITE=f"{self.state}:{self.canary}",
                        STUB_STATE=str(self.state), STORE_PACMAN_LOG=str(t / "pacman.log"),
                        STORE_AUTOUPDATE_LOG=str(t / "au.log"), STORE_FIXTURE=str(t / "none.json"))
        self.assertSealed(self.env["PATH"])

    def assertSealed(self, path):
        """Every PATH entry is one of this test's own folders, and nothing on
        it is a real privileged / package tool."""
        for d in path.split(":"):
            self.assertIn(d, (str(self.stub), str(self.tools)), d)
        for name in DANGEROUS:
            hit = shutil.which(name, path=path)
            self.assertTrue(hit and os.path.dirname(os.path.realpath(hit)) == os.path.realpath(self.stub), (name, hit))

    def tearDown(self):
        hits = self.canary_log.read_text() if self.canary_log.exists() else ""
        self.tmp.cleanup()
        self.assertEqual(hits, "", "a canary (privileged / package tool) was reached")

    IO_PATH = IO        # the store-io.py under test (tests/test_store_seal.py aims at a private copy)

    def io(self, *args):
        r = subprocess.run([sys.executable, str(self.IO_PATH), *args], capture_output=True, text=True, env=self.env, timeout=60)
        return r.stdout

    def done(self, *args):
        lines = [json.loads(l) for l in self.io("transaction", *args).splitlines() if l.strip()]
        return [l for l in lines if l.get("event") == "done"][-1], lines

    def calls(self):
        p = self.state / "calls"
        return p.read_text().splitlines() if p.exists() else []

    def module(self, **extra):
        """store-io imported in stub mode. Its sealed subprocess gate is kept
        as m.SEALED_POPEN and taken off again, so this test process itself is
        not changed (the gate test puts it back on for one call)."""
        old, orig = dict(os.environ), subprocess.Popen
        os.environ.clear()
        os.environ.update(self.env, **extra)
        try:
            ldr = importlib.machinery.SourceFileLoader("store_io_t", str(self.IO_PATH))
            spec = importlib.util.spec_from_loader("store_io_t", ldr)
            m = importlib.util.module_from_spec(spec)
            ldr.exec_module(m)
            m.SEALED_POPEN = subprocess.Popen
            return m
        finally:
            subprocess.Popen = orig
            os.environ.clear()
            os.environ.update(old)


class Transactions(Base):
    def test_install_goes_through_the_helper_and_is_verified(self):
        d, lines = self.done("install", "pacman", "krita")
        self.assertTrue(d["ok"], d)
        self.assertTrue(d["verified"])
        self.assertIn("pkexec %s/nyxus-pkg-helper install krita" % self.stub, self.calls())
        self.assertTrue(any(l.get("event") == "progress" and l.get("m") == 1 for l in lines), "real step counter")

    def test_a_fake_success_is_not_reported_as_done(self):
        d, _ = self.done("install", "pacman", "fake")
        self.assertFalse(d["ok"])
        self.assertEqual(d["returncode"], 0)
        self.assertIn("fake is not installed", d["error"])

    def test_target_not_found_offers_update_first(self):
        d, _ = self.done("install", "pacman", "nosuch")
        self.assertFalse(d["ok"])
        self.assertEqual(d["fix"], "upgrade")
        self.assertIn("nosuch is not in this computer's package lists", d["error"])
        self.assertEqual(d["detail"], "error: target not found: nosuch")

    def test_conflict_is_said_plainly(self):
        d, _ = self.done("install", "pacman", "steam")
        self.assertIn("already on the computer", d["error"])

    def test_password_cancel(self):
        (self.state / "deny").write_text("")
        d, _ = self.done("install", "pacman", "krita")
        self.assertEqual(d["returncode"], 126)
        self.assertIn("password was cancelled", d["error"])

    def test_remove_uses_remove_deps_and_is_verified(self):
        d, _ = self.done("remove", "pacman", "gimp")
        self.assertTrue(d["ok"], d)
        self.assertIn("pkexec %s/nyxus-pkg-helper remove-deps gimp" % self.stub, self.calls())

    def test_clean_cache_through_the_helper(self):
        d, _ = self.done("cache", "pacman")
        self.assertTrue(d["ok"], d)
        self.assertIn("paccache -rk2", self.calls())

    def test_legacy_helper_refuses_instead_of_pkexec_pacman(self):
        # ship audit M-13: an old helper without the verb no longer falls back to a bare
        # pkexec pacman (that was com.nyxus.updater.helper, auth_admin_keep = any root command)
        write_exec(self.stub / "nyxus-pkg-helper", LEGACY_HELPER)
        d, _ = self.done("remove", "pacman", "gimp")
        self.assertFalse(d["ok"], d)
        self.assertIn("newer package helper", d["error"])
        self.assertIn("no password was asked", d["error"])
        self.assertFalse([c for c in self.calls() if "pacman" in c or "pkexec" in c], self.calls())

    def test_rollback_passes_the_pair_that_was_shown(self):
        d, _ = self.done("rollback", "pacman", "--expect=69..70")
        self.assertTrue(d["ok"], d)
        self.assertIn("nyxus-update --rollback --expect 69..70 --yes", self.calls())

    def test_rollback_refusal_in_words(self):
        d, _ = self.done("rollback", "pacman", "--expect=1..2")
        self.assertEqual(d["returncode"], 23)
        self.assertIn("not the one you were shown", d["error"])
        # Q-021c D8: no claim that "another one landed" (a skipped run may be why)
        self.assertNotIn("landed since", d["error"])
        self.assertIn("Look again to see the update that is last now", d["error"])

    # ── D1: the stand-ins' PATH is sealed (verifier's probe, Q-021 r1) ──
    def test_stand_ins_see_only_the_sealed_path(self):
        write_exec(self.stub / "nyxus-pkg-helper",
                   '#!/bin/sh\n# verbs: install remove remove-deps clean-cache install-file update\necho "PROBE PATH=$PATH"\n'
                   'for t in sudo paccache pacman pkexec systemctl run0 doas snapper flatpak; do echo "PROBE $t -> $(command -v $t)"; done\nexit 0\n')
        # even when the CALLER's PATH carries the real /usr/bin (the verifier's
        # canary + /usr/bin run), the stand-ins never see it
        self.env["PATH"] = self.env["PATH"] + ":/usr/local/bin:/usr/bin"
        _, lines = self.done("install", "pacman", "krita")
        probe = [l["text"] for l in lines if l.get("event") == "line" and l.get("text", "").startswith("PROBE")]
        self.assertIn(f"PROBE PATH={self.stub}:{self.tools}", probe)
        for t in ("sudo", "paccache", "pacman", "pkexec", "systemctl", "run0", "doas", "snapper", "flatpak"):
            self.assertIn(f"PROBE {t} -> {self.stub}/{t}", probe, t)

    def test_a_tools_folder_holding_a_privileged_tool_is_refused(self):
        for bad in ("sudo", "paccache", "grub-mkconfig", "nyxus-undo"):
            with self.subTest(bad=bad):
                write_exec(self.tools / bad, "#!/bin/sh\nexit 0\n")
                d, lines = self.done("install", "pacman", "krita")
                (self.tools / bad).unlink()
                self.assertFalse(d["ok"])
                self.assertIn("stub mode refused to run anything", d["error"])
                self.assertIn(bad, d["error"])
                self.assertEqual(self.calls(), [], "nothing ran")

    def test_a_harmless_name_linking_to_a_privileged_tool_is_refused(self):
        os.symlink(self.stub / "sudo", self.tools / "cat2")       # 'cat2' is really sudo
        d, _ = self.done("install", "pacman", "krita")
        self.assertIn("stub mode refused to run anything", d["error"])
        self.assertEqual(self.calls(), [])

    def test_a_stand_in_linking_out_of_the_stub_folder_is_refused(self):
        outside = self.t / "elsewhere"
        outside.mkdir()
        write_exec(outside / "sudo", "#!/bin/sh\nexit 0\n")
        (self.stub / "sudo").unlink()
        os.symlink(outside / "sudo", self.stub / "sudo")
        d, _ = self.done("install", "pacman", "krita")
        self.assertIn("points outside it", d["error"])
        self.assertEqual(self.calls(), [])

    # ── N1 (Q-021c): EVERY stand-in entry is checked, whatever its name ──
    def test_n1_any_name_linking_to_a_privileged_tool_is_refused(self):
        # the verifier's repro was `elevate -> /usr/bin/sudo`; here the target is
        # a canary named sudo OUTSIDE the stub folder (the real one only ever in
        # a sealed namespace), and a stand-in that calls `elevate`
        outside = self.t / "elsewhere"
        outside.mkdir()
        write_exec(outside / "sudo", '#!/bin/sh\necho "CANARY elevate $*" >> "%s"\nexit 97\n' % self.canary_log)
        os.symlink(outside / "sudo", self.stub / "elevate")
        write_exec(self.stub / "nyxus-pkg-helper", '#!/bin/sh\n# verbs: install remove remove-deps clean-cache install-file update\nexec elevate pacman -S "$@"\n')
        d, _ = self.done("install", "pacman", "krita")
        self.assertFalse(d["ok"])
        self.assertIn("stub mode refused to run anything", d["error"])
        self.assertIn("elevate", d["error"])
        self.assertIn("a privileged or package tool", d["error"])
        self.assertEqual(self.calls(), [], "nothing ran")

    def test_n1_any_link_out_of_the_stub_folder_is_refused(self):
        outside = self.t / "elsewhere"
        outside.mkdir()
        write_exec(outside / "harmless", "#!/bin/sh\nexit 0\n")
        os.symlink(outside / "harmless", self.stub / "harmless")
        m = self.module()
        self.assertIn("points outside it, at another file", m.STUB_PROBLEM)

    def test_n1_a_link_to_another_stand_in_is_fine(self):
        os.symlink(self.stub / "pacman", self.stub / "pacman-alias")
        self.assertEqual(self.module().STUB_PROBLEM, "")

    def test_n1_a_set_user_id_stand_in_is_refused(self):
        (self.stub / "paccache").chmod(0o4755)
        if not (self.stub / "paccache").stat().st_mode & 0o4000:
            self.skipTest("this file system drops the set-user-id bit")
        self.assertIn("set-user-id", self.module().STUB_PROBLEM)

    def test_n1_a_set_user_id_tool_is_refused(self):
        outside = self.t / "elsewhere"
        outside.mkdir()
        write_exec(outside / "lister", "#!/bin/sh\nexit 0\n")
        (outside / "lister").chmod(0o4755)
        if not (outside / "lister").stat().st_mode & 0o4000:
            self.skipTest("this file system drops the set-user-id bit")
        os.symlink(outside / "lister", self.tools / "lister")
        self.assertIn("set-user-id tool", self.module().STUB_PROBLEM)

    def test_n1_a_system_folder_is_never_the_stub_folder(self):
        # computed only: with a problem set, nothing is ever started
        for sysdir in ("/usr/bin", "/usr/local/bin", "/bin"):
            if os.path.isdir(sysdir):
                with self.subTest(sysdir=sysdir):
                    m = self.module(STORE_STUB_DIR=sysdir)
                    self.assertNotEqual(m.STUB_PROBLEM, "")
                    self.assertIn("system folder", m.STUB_PROBLEM)
                    with self.assertRaises(RuntimeError):
                        m._stub_env()

    # ── D10 (Q-021c round 2): ":" in the env values would add PATH entries ──
    def _colon_case(self, **extra):
        m = self.module(**extra)
        self.assertIn("one plain folder", m.STUB_PROBLEM)
        self.assertEqual(m.STUB_PATH, "", "a refused seal leaves no PATH at all")
        with self.assertRaises(RuntimeError):
            m._stub_env()
        return m

    def test_d10_p8c_colon_in_stub_tools_is_refused(self):
        # STORE_STUB_TOOLS='<folder>:/usr/bin' (a real folder with harmless entries)
        d = self.t / "t:/usr/bin"
        d.mkdir(parents=True)
        for n in ("sh", "cat", "env"):
            os.symlink(self.tools / n, d / n)
        self._colon_case(STORE_STUB_TOOLS=str(d))
        self._colon_case(STORE_STUB_TOOLS=str(self.tools) + ":/usr/bin")

    def test_d10_p8d_colon_in_stub_dir_is_refused(self):
        d = self.t / "s:/usr/bin"
        shutil.copytree(self.stub, d, symlinks=True)
        self._colon_case(STORE_STUB_DIR=str(d))
        self._colon_case(STORE_STUB_DIR=str(self.stub) + ":/usr/bin")

    def test_d10_p8e_empty_path_element_is_refused(self):
        # '<folder>:' = an empty PATH entry = the current folder
        self._colon_case(STORE_STUB_DIR=str(self.stub) + ":")
        self._colon_case(STORE_STUB_TOOLS=str(self.tools) + ":")
        self._colon_case(STORE_STUB_DIR="")
        m = self.module(STORE_STUB_TOOLS="")
        self.assertIn("not empty", m.STUB_PROBLEM)

    def test_d10_stub_path_is_built_from_real_paths(self):
        link = self.t / "stublink"
        os.symlink(self.stub, link)
        m = self.module(STORE_STUB_DIR=str(link))
        self.assertEqual(m.STUB_PROBLEM, "")
        self.assertEqual(m.STUB_PATH, f"{os.path.realpath(self.stub)}:{os.path.realpath(self.tools)}")

    def test_d10_a_refused_seal_runs_nothing_end_to_end(self):
        self.env["STORE_STUB_TOOLS"] = str(self.tools) + ":/usr/bin"
        d, _ = self.done("install", "pacman", "krita")
        self.assertFalse(d["ok"])
        self.assertIn("stub mode refused to run anything", d["error"])
        self.assertEqual(self.calls(), [], "nothing ran")

    # ── D10b: the folder's REAL path is checked too (a plain-named link to a ':' folder) ──
    def _link_case(self, var, link, expect="real path"):
        m = self.module(**{var: str(link)})
        self.assertIn(expect, m.STUB_PROBLEM)
        self.assertEqual(m.STUB_PATH, "", "a refused seal leaves no PATH at all")
        self.env[var] = str(link)
        d, _ = self.done("install", "pacman", "krita")
        self.assertFalse(d["ok"])
        self.assertIn("stub mode refused to run anything", d["error"])
        self.assertEqual(self.calls(), [], "nothing ran")

    def test_d10b_p8f_link_to_a_colon_stub_folder_is_refused(self):
        d = self.t / "s:/usr/bin"
        shutil.copytree(self.stub, d, symlinks=True)
        os.symlink(d, self.t / "lnstub")
        self._link_case("STORE_STUB_DIR", self.t / "lnstub")

    def test_d10b_p8g_link_to_a_colon_tools_folder_is_refused(self):
        d = self.t / "t:/usr/bin"
        d.mkdir(parents=True)
        for n in ("sh", "cat", "env"):
            os.symlink(os.path.realpath(self.tools / n), d / n)
        os.symlink(d, self.t / "lntools")
        self._link_case("STORE_STUB_TOOLS", self.t / "lntools")

    def test_d10b_p8h_link_to_an_empty_path_element_is_refused(self):
        d = self.t / "e:"
        shutil.copytree(self.stub, d, symlinks=True)
        os.symlink(d, self.t / "lne")
        self._link_case("STORE_STUB_DIR", self.t / "lne")

    def test_d10b_p8i_colon_in_a_parent_real_path_is_refused(self):
        d = self.t / "x:" / "usr" / "bin" / "real"
        shutil.copytree(self.stub, d, symlinks=True)
        os.symlink(self.t / "x:", self.t / "lnparent")
        self._link_case("STORE_STUB_DIR", self.t / "lnparent" / "usr" / "bin" / "real")

    def test_d10b_path_is_exactly_the_vetted_folders(self):
        os.symlink(self.stub, self.t / "lnplain")
        m = self.module(STORE_STUB_DIR=str(self.t / "lnplain"))
        self.assertEqual(m.STUB_PROBLEM, "")
        want = [os.path.realpath(self.stub), os.path.realpath(self.tools)]
        self.assertEqual(m.STUB_PATH.split(":"), want)
        self.assertEqual([m.STUB_DIR, m.STUB_TOOLS], want, "the raw strings are never used again")
        self.assertNotEqual(os.environ.get("PATH"), m.STUB_PATH, "the test process itself is left alone")

    # ── D10b: the KERNEL seal on every child (no_new_privs + Landlock + seccomp) ──
    def _helper_runs(self, body):
        write_exec(self.stub / "nyxus-pkg-helper",
                   '#!/bin/sh\n# verbs: install remove remove-deps clean-cache install-file update\n'
                   '{ %s ; } >> "$STUB_STATE/calls" 2>&1\necho installed krita\n' % body)
        d, lines = self.done("install", "pacman", "krita")
        return self.calls(), d

    def test_d10b_every_child_runs_under_the_kernel_seal(self):
        calls, _ = self._helper_runs("cat /proc/self/status")
        self.assertIn("NoNewPrivs:\t1", calls)
        self.assertIn("Seccomp:\t2", calls)

    def test_d10b_an_absolute_real_program_cannot_run(self):
        # /usr/bin/id is harmless and not a vetted tool: the kernel refuses it by file, not by name
        calls, _ = self._helper_runs('/usr/bin/id -u; echo "rc=$?"')
        self.assertIn("rc=126", calls)
        self.assertTrue(any("Permission denied" in c for c in calls), calls)

    def test_d10b_a_file_made_after_the_check_cannot_run(self):
        late = self.state / "late.sh"
        calls, _ = self._helper_runs('printf "#!/bin/sh\\necho LATE-RAN\\n" > %s; chmod 755 %s 2>/dev/null || '
                                     'python3 -c "import os; os.chmod(\'%s\', 0o755)"; %s; echo "rc=$?"' % (late, late, late, late))
        self.assertNotIn("LATE-RAN", calls)
        self.assertIn("rc=126", calls)

    def test_d10b_no_socket_can_be_opened(self):
        calls, _ = self._helper_runs('python3 -c "import socket\ntry:\n socket.socket(socket.AF_UNIX); print(\'OPENED\')\n'
                                     'except OSError as e: print(\'refused\', e.errno)"')
        self.assertIn("refused 1", calls)
        self.assertNotIn("OPENED", calls)

    def test_d10b_a_privileged_interpreter_is_refused(self):
        write_exec(self.stub / "nyxus-pkg-helper", "#!/usr/bin/sudo -n\n")
        m = self.module()
        self.assertIn("privileged or package tool", m.STUB_PROBLEM)
        d, _ = self.done("install", "pacman", "krita")
        self.assertIn("stub mode refused to run anything", d["error"])
        self.assertEqual(self.calls(), [])

    def test_d10b_no_kernel_seal_means_nothing_runs(self):
        m = self.module()
        def broken(*a, **k):
            raise OSError(38, "Landlock is not available in this kernel")
        m._landlock = broken
        why, sd, td, seal = m._stub_seal()
        self.assertIn("kernel seal could not be set up", why)
        self.assertEqual((sd, td, seal), ("", "", None))
        m._KSEAL = None
        self.assertFalse(m._stub_allowed("pacman"), "no seal object: nothing is allowed")

    def test_d9_store_pins_rc14_like_rc23(self):
        # Store.qml has no unit runner: the source rule is checked here and the
        # click is proved in the fence (an Undo that ended 14 is never offered again)
        q = (IO.parent / "Store.qml").read_text()
        self.assertIn("(rc === 23 || rc === 14)", q)
        self.assertIn('rollbackRefusedRc === 14 ? "stalled" : "refused"', q)
        self.assertIn('u === "stalled"', q)
        self.assertIn("Settings ▸ System ▸ Recovery", q.split('u === "stalled"')[1].split("\n")[0])

    def test_every_program_store_io_starts_is_gated(self):
        m = self.module()
        self.assertEqual(m.STUB_PROBLEM, "")
        orig = subprocess.Popen
        subprocess.Popen = m.SEALED_POPEN
        try:
            for argv in (["/usr/bin/true"], ["/bin/sh", "-c", "true"], [str(self.tools / "sudo")], ["sudo", "-n", "true"]):
                if argv[0] == "sudo":       # by name it is the canary stand-in: allowed, and it reports itself
                    continue
                with self.assertRaises(PermissionError, msg=argv):
                    subprocess.run(argv, capture_output=True)
            with self.assertRaises(PermissionError):
                subprocess.run("true", shell=True)
            r = subprocess.run(["sh", "-c", 'echo "$PATH"'], capture_output=True, text=True, env={"PATH": "/usr/bin"})
            self.assertEqual(r.stdout.strip(), f"{self.stub}:{self.tools}", "PATH is forced to the sealed one")
        finally:
            subprocess.Popen = orig

    # ── D5: Undo only for what is shown ──
    def test_rollback_without_the_shown_pair_runs_nothing(self):
        d, _ = self.done("rollback", "pacman")
        self.assertFalse(d["ok"])
        self.assertIn("needs the snapshot pair of the update you were shown", d["error"])
        self.assertEqual(self.calls(), [])
        d, _ = self.done("rollback", "pacman", "--expect=69..70;x")
        self.assertFalse(d["ok"])
        self.assertEqual(self.calls(), [])

    def test_rollback_with_an_old_undo_tool_runs_nothing(self):
        write_exec(self.stub / "nyxus-update", '#!/bin/sh\n# case: --rollback) --yes)\necho "nyxus-update $*" >> "$STUB_STATE/calls"\n')
        d, _ = self.done("rollback", "pacman", "--expect=69..70")
        self.assertFalse(d["ok"])
        self.assertIn("cannot be told which update to undo", d["error"])
        self.assertEqual(self.calls(), [])

    # ── D7: every rollback refusal has its button ──
    def test_rollback_refusals_offer_their_button(self):
        d, _ = self.done("rollback", "pacman", "--expect=1..2")
        self.assertEqual(d["fix"], "lookagain")
        m = self.module()
        for rc in (13, 14, 21, 19):
            self.assertEqual(m._explain("rollback", ["x"], rc)["fix"], "recovery", rc)

    def test_stub_mode_never_runs_a_real_program(self):
        m = self.module()
        with self.assertRaises(RuntimeError):
            m._stub_guard(["/usr/bin/pacman", "-Syu"])
        self.assertEqual(m._stub_guard(["pacman", "-Q"])[0], str(self.stub / "pacman"))
        with self.assertRaises(RuntimeError):
            m._stub_guard(["appstreamcli", "x"])     # no stand-in -> refused, never the real one


class Reading(Base):
    def test_last_update_is_the_newest_upgrade_with_its_pair(self):
        j = json.loads(self.io("lastupdate"))
        self.assertTrue(j["found"])
        self.assertEqual(j["pair"], "69..70")
        self.assertEqual(j["count"], 4)
        self.assertEqual([p["name"] for p in j["upgraded"]], ["linux", "mesa"])
        self.assertEqual(j["installed"][0]["name"], "libplacebo-extra")
        self.assertEqual(j["removed"][0]["name"], "oldlib")
        self.assertTrue(j["kernel"])
        self.assertTrue(j["canExpect"])

    def _lastupdate_of(self, text):
        (self.t / "pacman.log").write_text(text)
        return json.loads(self.io("lastupdate"))

    def test_undo_is_offered_only_for_what_is_shown(self):
        self.assertEqual(json.loads(self.io("lastupdate"))["undo"], "ok")
        # the verifier's D5 case: a NEWER upgrade with no snap-pac rows. It is
        # the one shown, so there is no pair to pin -> no Undo (the helper
        # would otherwise undo 69..70, an older update)
        j = self._lastupdate_of(PACLOG + "[2026-12-04T05:16:19-0500] [PACMAN] Running 'pacman -Syu --noconfirm'\n"
                                "[2026-12-04T05:17:15-0500] [ALPM] transaction started\n"
                                "[2026-12-04T05:17:20-0500] [ALPM] upgraded linux (7.3.6.arch1-1 -> 7.3.7.arch1-1)\n"
                                "[2026-12-04T05:17:32-0500] [ALPM] transaction completed\n")
        self.assertEqual((j["pair"], j["undo"]), ("", "nopair"))
        self.assertEqual(j["upgraded"][0]["to"], "7.3.7.arch1-1")
        # an update that stopped partway (pair present, but not completed)
        for end in ("[2026-12-04T05:17:32-0500] [ALPM] transaction interrupted\n", "[2026-12-04T05:17:32-0500] [ALPM] transaction failed\n", ""):
            j = self._lastupdate_of(PACLOG + "[2026-12-04T05:16:19-0500] [PACMAN] Running 'pacman -Syu --noconfirm'\n"
                                    "[2026-12-04T05:16:20-0500] [ALPM-SCRIPTLET] ==> root: 80\n"
                                    "[2026-12-04T05:17:15-0500] [ALPM] transaction started\n"
                                    "[2026-12-04T05:17:20-0500] [ALPM] upgraded linux (7.3.6.arch1-1 -> 7.3.7.arch1-1)\n" + end
                                    + "[2026-12-04T05:18:00-0500] [ALPM-SCRIPTLET] ==> root: 81\n")
            self.assertEqual(j["undo"], "unfinished", end)
        # an undo tool that cannot be pinned
        (self.t / "pacman.log").write_text(PACLOG)
        write_exec(self.stub / "nyxus-update", '#!/bin/sh\n# case: --rollback) --yes)\n')
        self.assertEqual(json.loads(self.io("lastupdate"))["undo"], "oldtool")

    def test_upgrade_commands(self):
        m = self.module()
        for c in ("pacman -Su", "pacman -Syu --needed", "/usr/bin/pacman -Syyu", "pacman --sysupgrade"):
            self.assertTrue(m._is_upgrade_cmd(c), c)
        for c in ("pacman -S gimp", "pacman -Sy", "pacman -Rsu x", "pacman -Ss foo", "yay -Syu"):
            self.assertFalse(m._is_upgrade_cmd(c), c)

    def test_autoupdate_runs_from_the_machine_log(self):
        m = self.module()
        runs = m._blocks_of(AULOG.splitlines(True))
        self.assertEqual([r["kind"] for r in runs], ["OK", "SKIP", "NONE", "SKIP"])
        self.assertEqual(runs[0]["snapshots"], [41, 42])
        self.assertTrue(runs[1]["text"].startswith("SKIPPED"))

    def test_explain_table(self):
        m = self.module()
        cases = [
            (["error: failed retrieving file 'x' from m : The requested URL returned error: 404"], "upgrade"),
            (["error: failed to init transaction (unable to lock database)"], "retry"),
            (["error: could not resolve host"], "retry"),
            # D6: what real pacman prints offline: both on one line
            (["error: failed retrieving file 'core.db' from mirror.example : Could not resolve host: mirror.example"], "retry"),
            (["error: Partition / too full: not enough free disk space"], "cache"),
            ([":: removing a breaks dependency 'a' required by b"], ""),
            # APP-store finish: an invalid signature = a damaged download (download it again); an
            # unknown or missing key = old keyring (update first)
            (["error: x: signature from \"Y\" is invalid"], "retry"),
            (["error: required key missing from keyring"], "upgrade"),
        ]
        for lines, fix in cases:
            self.assertEqual(m._explain("install", lines, 1)["fix"], fix, lines)
        self.assertIn("b needs a", m._explain("remove", [":: removing a breaks dependency 'a' required by b"], 1)["error"])
        e = m._explain("install", ["something odd"], 9)
        self.assertIn("error 9", e["error"])
        self.assertEqual(e["detail"], "something odd")
        self.assertIn("safety snapshot", m._explain("rollback", ["x"], 18)["error"])
        # D6: offline is said as offline, not "package lists out of date"
        e = m._explain("install", ["error: failed retrieving file 'krita-5.3.1-1-x86_64.pkg.tar.zst' from m : Could not resolve host: m",
                                   "warning: failed to retrieve some files"], 1)
        self.assertIn("offline", e["error"])
        self.assertEqual(e["fix"], "retry")
        e = m._explain("install", ["error: failed retrieving file 'x' from m : The requested URL returned error: 404"], 1)
        self.assertIn("out of date", e["error"])
        # D4: only pacman's pre-check may say nothing changed
        e = m._explain("upgrade", ["error: Partition / too full: 2 blocks needed, 1 blocks free", "error: not enough free disk space"], 1)
        self.assertIn("nothing was changed", e["error"])
        e = m._explain("upgrade", ["error: could not extract /usr/lib/libfoo.so (No space left on device)"], 1)
        self.assertNotIn("othing was changed", e["error"])
        self.assertIn("partway", e["error"])
        self.assertEqual(e["fix"], "cache")


if __name__ == "__main__":
    unittest.main()
