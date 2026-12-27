"""bak-restore-ui + upd-rollback: the owner step (machines/alienware/owner-steps/restore-undo/install.sh + undo.sh).
Run: python3 -I tests/test_restore_undo_ownerstep.py

Runs both scripts against a FAKE root (NYXUS_OWNERSTEP_ROOT: no sudo is used then) holding the exact files they
must recognise: the recovery helper + policy of main e9b0451 (= live 12-05), the Q-006 pkg helper (live 12-05)
and the Q-021c one (fix/store-c2-1205). Sealed PATH: plain tools + a canary for sudo/pkexec/pacman/... .
"""
import hashlib
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent
STEP = SRC / "machines" / "alienware" / "owner-steps" / "restore-undo"
DANGEROUS = ("sudo", "pkexec", "run0", "doas", "su", "pacman", "systemctl", "snapper", "btrfs", "setfacl")
TOOLS = ("sh", "cat", "cmp", "cp", "mv", "install", "stat", "sha256sum", "cut", "printf", "dirname", "id", "echo", "date")


def git_show(rev_path: str) -> bytes:
    # the pinned "old" copies come from the commit history: a plain tarball has none, so the test skips there
    r = subprocess.run(["git", "-C", str(SRC), "show", rev_path], capture_output=True)
    if r.returncode != 0:
        raise unittest.SkipTest("needs the commit history (" + rev_path.split(":")[0] + ")")
    return r.stdout


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


class OwnerStep(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=os.environ.get("RU_TMP") or None)
        t = Path(self.tmp.name)
        self.root, self.bin, self.log = t / "root", t / "bin", t / "canary.log"
        self.bin.mkdir()
        for n in DANGEROUS:
            (self.bin / n).write_text('#!/bin/sh\necho "CANARY %s $*" >> "%s"\nexit 97\n' % (n, self.log))
            (self.bin / n).chmod(0o755)
        for n in TOOLS:
            os.symlink(shutil.which(n, path="/usr/bin"), self.bin / n)
        self.libx = self.root / "usr/local/libexec"
        self.pol = self.root / "usr/share/polkit-1/actions/com.nyxus.recovery.policy"
        self.libx.mkdir(parents=True)
        self.pol.parent.mkdir(parents=True)
        self.rh, self.pkg = self.libx / "nyxus-recovery-helper", self.libx / "nyxus-pkg-helper"
        self.rh.write_bytes(git_show("e9b0451:libexec/nyxus-recovery-helper")); self.rh.chmod(0o755)
        self.pol.write_bytes(git_show("e9b0451:polkit/actions/com.nyxus.recovery.policy"))
        self.pkg.write_bytes(git_show("4cb5a4e:libexec/nyxus-pkg-helper")); self.pkg.chmod(0o755)  # Q-021c as landed (live 12-05 3:10 PM)

    def tearDown(self):
        hits = self.log.read_text() if self.log.exists() else ""
        self.tmp.cleanup()
        self.assertEqual(hits, "", "a privileged tool was reached")

    def run_(self, script, *args):
        env = {"PATH": str(self.bin), "HOME": "/nonexistent", "NYXUS_OWNERSTEP_ROOT": str(self.root)}
        return subprocess.run(["sh", str(STEP / script), *args], env=env, capture_output=True, text=True)

    def snapshot(self):
        return {p.name: sha(p) for p in sorted(self.libx.iterdir())} | {"pol": sha(self.pol)}

    def test_dry_run_is_the_default_and_changes_nothing(self):
        before = self.snapshot()
        r = self.run_("install.sh")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("-> install", r.stdout)
        self.assertEqual(self.snapshot(), before)
        self.assertEqual(self.run_("undo.sh").returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_recovery_install_backup_second_run_and_undo(self):
        old_rh, old_pol = sha(self.rh), sha(self.pol)
        r = self.run_("install.sh", "--apply", "root-recovery")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(sha(self.rh), sha(SRC / "libexec/nyxus-recovery-helper"))
        self.assertEqual(sha(self.pol), sha(SRC / "polkit/actions/com.nyxus.recovery.policy"))
        self.assertEqual(self.rh.stat().st_mode & 0o777, 0o755)
        self.assertEqual(sha(Path(str(self.rh) + ".bak-restore-undo")), old_rh)
        r = self.run_("install.sh", "--apply", "root-recovery")             # second run: kept, backup is the original
        self.assertIn("already this version; kept", r.stdout)
        self.assertEqual(sha(Path(str(self.rh) + ".bak-restore-undo")), old_rh)
        r = self.run_("undo.sh", "--apply", "root-recovery")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual((sha(self.rh), sha(self.pol)), (old_rh, old_pol))
        self.assertTrue(Path(str(self.rh) + ".off-restore-undo").exists())    # nothing deleted
        self.assertTrue(Path(str(self.rh) + ".bak-restore-undo").exists())

    def test_second_undo_never_overwrites_the_first_aside_copy(self):
        # HF5: install, undo, install, undo: both moved-aside copies survive under different names
        new_sha = sha(SRC / "libexec/nyxus-recovery-helper")
        for _ in range(2):
            self.assertEqual(self.run_("install.sh", "--apply", "root-recovery").returncode, 0)
            self.assertEqual(self.run_("undo.sh", "--apply", "root-recovery").returncode, 0)
        off = sorted(p for p in self.libx.iterdir() if p.name.startswith("nyxus-recovery-helper.off-restore-undo"))
        self.assertEqual(len(off), 2, [p.name for p in off])
        self.assertRegex(off[1].name, r"\.off-restore-undo-\d{8}-\d{6}$")
        self.assertEqual([sha(p) for p in off], [new_sha, new_sha])
        pol_off = [p for p in self.pol.parent.iterdir() if ".off-restore-undo" in p.name]
        self.assertEqual(len(pol_off), 2)
        r = self.run_("undo.sh", "--apply", "root-recovery")                 # a third undo: a third name
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len([p for p in self.libx.iterdir() if ".off-restore-undo" in p.name and "recovery" in p.name]), 3)

    def test_unknown_live_version_is_refused_with_nothing_changed(self):
        self.rh.write_text("#!/bin/sh\n# someone's other version\n")
        before = self.snapshot()
        r = self.run_("install.sh", "--apply", "root-recovery")
        self.assertEqual(r.returncode, 3)
        self.assertIn("does not know", r.stderr)
        self.assertEqual(self.snapshot(), before)
        self.assertFalse(any(p.name.endswith(".bak-restore-undo") for p in self.libx.iterdir()))

    def test_policy_unknown_refuses_before_the_helper_changes(self):
        self.pol.write_text("<policyconfig/>")
        before = self.snapshot()
        self.assertEqual(self.run_("install.sh", "--apply", "root-recovery").returncode, 3)
        self.assertEqual(self.snapshot(), before)

    def test_pkg_needs_q021c_first(self):
        self.pkg.write_bytes(git_show("e9b0451:libexec/nyxus-pkg-helper"))  # the Q-006 helper (live 12-05)
        before = self.snapshot()
        r = self.run_("install.sh", "--apply", "root-pkg")
        self.assertEqual(r.returncode, 3)
        self.assertIn("land Q-021c", r.stderr)
        self.assertEqual(self.snapshot(), before)

    def test_pkg_install_and_undo(self):
        old = sha(self.pkg)
        r = self.run_("install.sh", "--apply", "root-pkg")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(sha(self.pkg), sha(SRC / "libexec/nyxus-pkg-helper"))
        self.assertIn("downgrade-files", self.pkg.read_text().splitlines()[1] + self.pkg.read_text())
        self.assertEqual(self.run_("undo.sh", "--apply", "root-pkg").returncode, 0)
        self.assertEqual(sha(self.pkg), old)

    def test_unknown_step(self):
        self.assertEqual(self.run_("install.sh", "--apply", "everything").returncode, 2)


if __name__ == "__main__":
    unittest.main()
