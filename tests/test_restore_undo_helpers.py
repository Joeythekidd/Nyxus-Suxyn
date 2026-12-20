"""bak-restore-ui + upd-rollback: the new root-helper verbs. Run: python3 -m unittest tests.test_restore_undo_helpers

nyxus-recovery-helper  home-browse | restore-root | restore-root-undo
nyxus-pkg-helper       downgrade-files

Both helpers run their REAL logic as this (non-root) user against fixture folders in a temporary directory,
through their test hooks (the recovery helper honours them ONLY when it is not root; pkexec clears the
environment anyway). setfacl / getfacl / pacman are stand-ins that only record their arguments.

SEALED PATH (incident 12-04 07:46): the environment is built from nothing; PATH = the stand-ins, a folder of
plain tools (symlinks: cp, mv, stat, ...) and a CANARY for every privileged / package / system tool (records the
call, exits 97). Never /usr/bin. A test fails if any canary was reached.
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REC = ROOT / "libexec" / "nyxus-recovery-helper"
PKG = ROOT / "libexec" / "nyxus-pkg-helper"

DANGEROUS = ("sudo", "sudoedit", "pkexec", "run0", "doas", "su", "runuser", "paccache", "pacman", "pacman-key",
             "makepkg", "systemctl", "systemd-run", "snapper", "btrfs", "mkinitcpio", "flatpak", "paru", "yay",
             "grub-install", "grub-mkconfig", "grub-editenv", "grub-reboot", "firewall-cmd", "rfkill", "nmcli",
             "bluetoothctl", "busctl", "gdbus", "dbus-send", "reboot", "shutdown", "poweroff", "timedatectl", "mount",
             "umount", "nyxus-update", "nyxus-pkg-helper", "nyxus-update-helper", "nyxus-undo", "nyxus-backup-helper",
             "setfacl", "getfacl")
TOOLS = ("sh", "bash", "env", "cat", "date", "mkdir", "dirname", "basename", "sed", "printf", "realpath", "od", "tr",
         "mktemp", "cp", "mv", "rm", "true", "false", "id", "head", "tail", "grep", "cut", "stat", "readlink", "find", "sleep")


def write_exec(path: Path, text: str) -> None:
    path.write_text(text)
    path.chmod(0o755)


class Sealed(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=os.environ.get("RU_TMP") or None)
        self.t = Path(self.tmp.name)
        self.tools, self.canary, self.stubs = self.t / "tools", self.t / "canary", self.t / "stubs"
        for d in (self.tools, self.canary, self.stubs):
            d.mkdir()
        self.canary_log = self.t / "canary.log"
        self.calls = self.t / "calls.log"
        for name in DANGEROUS:
            write_exec(self.canary / name, '#!/bin/sh\necho "CANARY %s $*" >> "%s"\nexit 97\n' % (name, self.canary_log))
        for name in TOOLS:
            real = shutil.which(name, path=os.defpath + ":/usr/bin")
            self.assertTrue(real, name)
            os.symlink(real, self.tools / name)

    def tearDown(self):
        hits = self.canary_log.read_text() if self.canary_log.exists() else ""
        for dp, dn, _fn in os.walk(self.t):
            for d in dn:
                try:
                    os.chmod(os.path.join(dp, d), 0o755)
                except OSError:
                    pass
        self.tmp.cleanup()
        self.assertEqual(hits, "", "a canary (privileged / package tool) was reached")

    def env(self, **kw):
        path = f"{self.stubs}:{self.tools}:{self.canary}"
        for name in DANGEROUS:
            hit = shutil.which(name, path=path)
            self.assertTrue(hit and os.path.realpath(hit).startswith(str(self.t)), (name, hit))
        return dict(PATH=path, HOME=str(self.t), LANG="C", LC_ALL="C", **kw)

    def calls_text(self):
        return self.calls.read_text() if self.calls.exists() else ""


class RecoveryHelper(Sealed):
    def setUp(self):
        super().setUp()
        self.snaps, self.live, self.keep, self.hs = (self.t / "snaps", self.t / "live", self.t / "keep",
                                                     self.t / "hsnaps")
        for d in (self.snaps, self.live / "etc" / "app.d", self.live / "usr" / "lib", self.hs):
            d.mkdir(parents=True)
        for d in (self.live, self.live / "etc", self.live / "etc" / "app.d", self.live / "usr", self.live / "usr" / "lib"):
            os.chmod(d, 0o755)
        s = self.snaps / "42" / "snapshot"
        (s / "etc" / "app.d").mkdir(parents=True)
        (s / "usr" / "lib").mkdir(parents=True)
        (self.snaps / "42" / "info.xml").write_text("<snapshot><num>42</num></snapshot>")
        (s / "etc" / "app.conf").write_text("old=1\n")
        (s / "etc" / "app.d" / "a.conf").write_text("a-old\n")
        (s / "etc" / "gone.conf").write_text("was here\n")
        (s / "usr" / "lib" / "libx.so").write_text("old lib\n")
        os.symlink("/elsewhere", s / "etc" / "linkdir")
        (self.live / "etc" / "app.conf").write_text("new=2\n")
        (self.live / "etc" / "app.d" / "a.conf").write_text("a-new\n")
        (self.live / "usr" / "lib" / "libx.so").write_text("new lib\n")
        write_exec(self.stubs / "setfacl", '#!/bin/sh\necho "setfacl $*" >> "%s"\n' % self.calls)
        write_exec(self.stubs / "getfacl", '#!/bin/sh\necho "getfacl $*" >> "%s"\necho "user:1000:r-x"\n' % self.calls)
        write_exec(self.stubs / "getent", '#!/bin/sh\n[ "$2" = 1000 ] && { echo "alex:x:1000:1000::/var/empty:/bin/sh"; exit 0; }\nexit 2\n')
        os.remove(self.canary / "setfacl")
        os.remove(self.canary / "getfacl")

    def rec(self, *args, uid=None):
        kw = dict(NYXUS_RH_SNAPROOT=str(self.snaps), NYXUS_RH_LIVEROOT=str(self.live), NYXUS_RH_KEEPDIR=str(self.keep),
                  NYXUS_RH_HOMESNAP=str(self.hs), NYXUS_RH_LOG=str(self.t / "rec.log"))
        if uid is not None:
            kw["PKEXEC_UID"] = str(uid)
        r = subprocess.run(["/usr/bin/bash", str(REC), *args], capture_output=True, text=True, env=self.env(**kw),
                           timeout=30)
        return r

    def j(self, r):
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return json.loads(r.stdout.strip().splitlines()[-1])

    # ── home-browse ──
    def test_home_browse_on_off_state(self):
        self.assertEqual(self.j(self.rec("home-browse", "on", uid=1000))["home"], "open")
        self.assertIn("setfacl -m u:1000:rx -- %s" % self.hs, self.calls_text())
        self.assertEqual(self.j(self.rec("home-browse", "state", uid=1000))["home"], "open")
        self.assertEqual(self.j(self.rec("home-browse", "off", uid=1000))["home"], "locked")
        self.assertIn("setfacl -x u:1000 -- %s" % self.hs, self.calls_text())

    def test_home_browse_refuses(self):
        for uid in (None, 0, 999, "1000;rm", 70000):
            r = self.rec("home-browse", "on", uid=uid)
            self.assertNotEqual(r.returncode, 0, uid)
        self.assertNotEqual(self.rec("home-browse", "maybe", uid=1000).returncode, 0)
        shutil.rmtree(self.hs)
        os.symlink(str(self.t), self.hs)
        self.assertNotEqual(self.rec("home-browse", "on", uid=1000).returncode, 0)
        self.assertNotIn("setfacl -m", self.calls_text())

    # ── restore-root ──
    def test_keep_both(self):
        v = self.j(self.rec("restore-root", "42", "etc/app.conf", "keep-both"))
        self.assertRegex(v["dest"], r"/etc/app\.conf\.restored-\d{8}-\d{6}$")
        self.assertEqual(Path(v["dest"]).read_text(), "old=1\n")
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")
        self.assertEqual([p for p in (self.live / "etc").iterdir() if p.name.endswith(".part")], [])

    def test_replace_file_and_undo(self):
        v = self.j(self.rec("restore-root", "42", "etc/app.conf", "replace"))
        self.assertTrue(v["replaced"])
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "old=1\n")
        self.assertEqual((self.keep / v["id"] / "replaced").read_text(), "new=2\n")      # kept, never deleted
        u = self.j(self.rec("restore-root-undo", v["id"]))
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")
        self.assertEqual((self.keep / v["id"] / "undone").read_text(), "old=1\n")
        self.assertNotEqual(self.rec("restore-root-undo", v["id"]).returncode, 0)        # twice: refused
        self.assertEqual(u["dest"], str(self.live / "etc" / "app.conf"))

    def test_replace_lib_file_in_usr_is_one_rename(self):
        v = self.j(self.rec("restore-root", "42", "usr/lib/libx.so", "replace"))
        self.assertEqual((self.live / "usr" / "lib" / "libx.so").read_text(), "old lib\n")
        self.assertTrue(v["replaced"])

    def test_replace_folder_and_usr_folder_refused(self):
        v = self.j(self.rec("restore-root", "42", "etc/app.d", "replace"))
        self.assertEqual((self.live / "etc" / "app.d" / "a.conf").read_text(), "a-old\n")
        self.assertEqual((self.keep / v["id"] / "replaced" / "a.conf").read_text(), "a-new\n")
        self.j(self.rec("restore-root-undo", v["id"]))
        self.assertEqual((self.live / "etc" / "app.d" / "a.conf").read_text(), "a-new\n")
        r = self.rec("restore-root", "42", "usr/lib", "replace")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("/usr", r.stderr)
        self.assertEqual((self.live / "usr" / "lib" / "libx.so").read_text(), "new lib\n")

    def test_file_that_no_longer_exists(self):
        self.j(self.rec("restore-root", "42", "etc/gone.conf", "keep-both"))
        self.assertEqual((self.live / "etc" / "gone.conf").read_text(), "was here\n")

    def test_bad_input_refused(self):
        bad = [("x", "etc/app.conf", "replace"), ("0", "etc/app.conf", "replace"), ("42", "/etc/app.conf", "replace"),
               ("42", "etc/../etc/app.conf", "replace"), ("42", "etc//app.conf", "replace"),
               ("42", "etc/app.conf", "nuke"), ("42", "home/alex/x", "replace"), ("42", "boot/vmlinuz", "replace"),
               ("42", "etc", "replace"), ("42", "etc/linkdir/x", "replace"), ("42", "etc/$(id)", "replace"),
               ("42", "etc/app.conf;rm", "replace"), ("43", "etc/app.conf", "replace"), ("42", "etc/nope", "replace"),
               ("42", "var/lib/pacman/local", "replace"), ("42", "etc/app.conf\nx", "replace")]
        for args in bad:
            r = self.rec("restore-root", *args)
            self.assertNotEqual(r.returncode, 0, args)
            self.assertTrue(r.stderr.startswith("nyxus-recovery-helper: "), args)
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")

    def test_symlinked_live_folder_refused(self):
        shutil.move(str(self.live / "etc" / "app.d"), str(self.t / "moved"))
        os.symlink(str(self.t / "moved"), self.live / "etc" / "app.d")
        r = self.rec("restore-root", "42", "etc/app.d/a.conf", "replace")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("shortcut", r.stderr)
        self.assertEqual((self.t / "moved" / "a.conf").read_text(), "a-new\n")

    def test_writable_by_others_refused(self):
        os.chmod(self.live / "etc", 0o777)
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("someone other than", r.stderr)

    def test_disk_full_changes_nothing(self):
        # cp is swapped for a stand-in that writes half a file and fails like a full disk
        write_exec(self.stubs / "cp", '#!/bin/sh\nfor a; do last="$a"; done\necho half > "$last"\n'
                                      'echo "cp: error writing \'$last\': No space left on device" >&2\nexit 1\n')
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("disk is full", r.stderr)
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")
        self.assertEqual([p for p in (self.live / "etc").iterdir() if ".part" in p.name], [])
        partial = list(self.keep.glob("*/partial"))
        self.assertEqual(len(partial), 1)                                                # moved aside, not deleted

    # ── HF1: password, sign-in and administrator-rights files are never put back one at a time ──
    GUARDED_CASES = ["etc/sudoers", "etc/sudoers.d/90-build", "etc/sudoers.d", "etc/sudo.conf", "etc/doas.conf",
                     "etc/shadow", "etc/shadow-", "etc/gshadow", "etc/passwd", "etc/group", "etc/subuid",
                     "etc/login.defs", "etc/polkit-1/rules.d/49-x.rules", "etc/polkit-1", "etc/pam.d/system-auth",
                     "etc/pam.d", "etc/security/limits.conf", "etc/security/access.conf", "etc/security",
                     "etc/ssh/ssh_host_ed25519_key", "etc/ssh/ssh_host_rsa_key.pub", "etc/ssh",
                     "etc/dbus-1/system.d/x.conf", "usr/local/libexec/nyxus-recovery-helper", "usr/local/libexec",
                     "usr/local/bin/nyxus-undo", "usr/local", "usr/share/polkit-1/actions/x.policy",
                     "usr/share/polkit-1", "usr/share", "usr/lib/polkit-1/polkitd", "usr/lib/security/pam_unix.so",
                     "usr/lib/pam.d/system-login", "usr/lib/sudo/sudoers.so", "usr/lib"]

    def _mk_snap_and_live(self, rel, body="x\n"):
        for base in (self.snaps / "42" / "snapshot", self.live):
            p = base / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            os.chmod(p.parent, 0o755)
            if not p.exists():
                p.write_text(body + base.name)

    def test_auth_and_privilege_files_refused(self):
        for rel in self.GUARDED_CASES:
            if not any(c.startswith(rel + "/") for c in self.GUARDED_CASES):
                self._mk_snap_and_live(rel)
        before = {str(p): p.read_text() for p in self.live.rglob("*") if p.is_file()}
        for rel in self.GUARDED_CASES:
            for mode in ("keep-both", "replace"):
                r = self.rec("restore-root", "42", rel, mode)
                self.assertEqual(r.returncode, 2, (rel, mode, r.stdout, r.stderr))
                self.assertIn("password, sign-in or administrator-rights", r.stderr, (rel, mode))
                self.assertIn("/" + rel, r.stderr)
        self.assertEqual({str(p): p.read_text() for p in self.live.rglob("*") if p.is_file()}, before)
        self.assertFalse(self.keep.exists() and any(self.keep.iterdir()), "no record folder for a refusal")
        # neighbours that only LOOK similar still restore
        for rel in ("etc/sudoers-notes.txt", "etc/ssh/sshd_config", "etc/passwdqc.conf", "usr/lib/libx.so"):
            self._mk_snap_and_live(rel)
            self.j(self.rec("restore-root", "42", rel, "replace"))

    def test_record_naming_a_guarded_file_cannot_be_undone(self):
        kd = self.keep / "20261205-220000-1"
        kd.mkdir(parents=True)
        (kd / "journal").write_text("num=42\nrel=etc/sudoers\nmode=replace\ndest=%s\nstate=started\nreplaced=true\n"
                                    "state=done\n" % (self.live / "etc" / "sudoers"))
        (kd / "replaced").write_text("ALL ALL=(ALL) NOPASSWD: ALL\n")
        r = self.rec("restore-root-undo", "20261205-220000-1")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("damaged", r.stderr)
        self.assertFalse((self.live / "etc" / "sudoers").exists())

    def test_setuid_and_capability_programs_refused(self):
        s = self.snaps / "42" / "snapshot"
        (s / "usr" / "bin").mkdir(parents=True)
        (self.live / "usr" / "bin").mkdir()
        os.chmod(self.live / "usr" / "bin", 0o755)
        for name, mode in (("su2", 0o4755), ("wall2", 0o2755)):
            (s / "usr" / "bin" / name).write_text("old\n")
            os.chmod(s / "usr" / "bin" / name, mode)
            self.assertTrue(os.stat(s / "usr" / "bin" / name).st_mode & 0o6000, "fixture lost its set-id bit")
            for m in ("keep-both", "replace"):
                r = self.rec("restore-root", "42", "usr/bin/" + name, m)
                self.assertEqual(r.returncode, 2, (name, m, r.stderr))
                self.assertIn("administrator rights (setuid", r.stderr)
        # a folder holding one
        (s / "etc" / "tools.d").mkdir()
        (s / "etc" / "tools.d" / "helper").write_text("x\n")
        os.chmod(s / "etc" / "tools.d" / "helper", 0o4755)
        r = self.rec("restore-root", "42", "etc/tools.d", "keep-both")
        self.assertEqual(r.returncode, 2)
        self.assertIn("setuid", r.stderr)
        # the LIVE one is setuid now (a plain old copy would replace it): refused too
        (s / "usr" / "bin" / "ping2").write_text("old\n")
        (self.live / "usr" / "bin" / "ping2").write_text("new\n")
        os.chmod(self.live / "usr" / "bin" / "ping2", 0o4755)
        r = self.rec("restore-root", "42", "usr/bin/ping2", "replace")
        self.assertEqual(r.returncode, 2)
        self.assertIn("on the system now", r.stderr)
        self.assertEqual((self.live / "usr" / "bin" / "ping2").read_text(), "new\n")
        # a capability (getcap stand-in reports one): refused
        (s / "usr" / "bin" / "capped").write_text("old\n")
        write_exec(self.stubs / "getcap", '#!/bin/sh\ncase "$*" in *capped*) echo "$3 cap_net_raw=ep" ;; esac\n')
        r = self.rec("restore-root", "42", "usr/bin/capped", "keep-both")
        self.assertEqual(r.returncode, 2)
        self.assertIn("capabilities", r.stderr)
        # cannot check (find missing) = refused, never assumed safe
        os.remove(self.tools / "find")
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertEqual(r.returncode, 2)
        self.assertIn("could not be checked", r.stderr)
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")
        self.assertFalse(self.keep.exists() and any(self.keep.iterdir()))

    # ── HF2: a /usr folder swap is refused BEFORE anything is copied ──
    def test_usr_folder_refused_before_the_copy(self):
        self._mk_snap_and_live("usr/include/x.h")
        write_exec(self.stubs / "cp", '#!/bin/sh\necho "cp $*" >> "%s"\nexit 1\n' % self.calls)
        r = self.rec("restore-root", "42", "usr/include", "replace")
        self.assertEqual(r.returncode, 2)
        self.assertIn("folder under /usr", r.stderr)
        self.assertIn("Nothing was changed", r.stderr)
        self.assertNotIn("cp ", self.calls_text())                                         # nothing copied
        self.assertFalse(self.keep.exists() and any(self.keep.iterdir()))                   # no record, no partial
        self.assertEqual([p for p in (self.live / "usr").iterdir() if ".part" in p.name], [])

    # ── HF3: the hidden .part never stays behind silently ──
    def _disk_full_cp(self):
        write_exec(self.stubs / "cp", '#!/bin/sh\nfor a; do last="$a"; done\necho half > "$last"\n'
                                      'echo "cp: error writing \'$last\': No space left on device" >&2\nexit 1\n')

    def _mv_cannot_reach_record(self):
        real = shutil.which("mv", path=os.defpath + ":/usr/bin")
        write_exec(self.stubs / "mv", '#!/bin/sh\nfor a; do last="$a"; done\ncase "$last" in */partial) '
                                      'echo "mv: cannot move: No space left on device" >&2; exit 1 ;; esac\nexec %s "$@"\n' % real)

    def test_part_removed_when_the_record_folder_cannot_take_it(self):
        self._disk_full_cp()
        self._mv_cannot_reach_record()
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertEqual(r.returncode, 2)
        self.assertIn("the disk is full; nothing was changed", r.stderr)
        self.assertEqual([p.name for p in (self.live / "etc").iterdir() if ".part" in p.name], [])
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")
        jr = next(self.keep.glob("*/journal")).read_text()
        self.assertIn("partial-removed=", jr)
        self.assertIn("state=failed", jr)
        out = json.loads(r.stdout.strip().splitlines()[-1])
        self.assertEqual((out["ok"], out["partial"]), (False, False))

    def test_part_left_is_said_listed_and_cleanable(self):
        self._disk_full_cp()
        self._mv_cannot_reach_record()
        write_exec(self.stubs / "rm", '#!/bin/sh\necho "rm: cannot remove: Read-only file system" >&2\nexit 1\n')
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertEqual(r.returncode, 2)
        self.assertNotIn("nothing was changed", r.stderr)
        self.assertIn("half-made hidden copy is left at", r.stderr)
        left = [p for p in (self.live / "etc").iterdir() if ".part" in p.name]
        self.assertEqual(len(left), 1)
        self.assertIn(str(left[0]), r.stderr)
        out = json.loads(r.stdout.strip().splitlines()[-1])
        self.assertTrue(out["partial"])
        jr = (self.keep / out["id"] / "journal").read_text()
        self.assertIn("partial-left=%s" % left[0], jr)
        os.remove(self.stubs / "rm"); os.remove(self.stubs / "mv"); os.remove(self.stubs / "cp")
        f = self.j(self.rec("restore-root-failed"))["failed"]
        self.assertEqual([(x["id"], x["left"], x["partial"]) for x in f], [(out["id"], str(left[0]), False)])
        c = self.j(self.rec("restore-root-clean", out["id"]))
        self.assertEqual(c["removed"], 1)
        self.assertFalse(os.path.lexists(left[0]))
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")
        self.assertEqual(self.j(self.rec("restore-root-failed"))["failed"], [])

    def test_record_cannot_be_written_refused_before_the_copy(self):
        write_exec(self.stubs / "cp", '#!/bin/sh\necho "cp $*" >> "%s"\nexit 1\n' % self.calls)
        # mkdir makes the record folder read-only, so the journal cannot be written into it
        real = shutil.which("mkdir", path=os.defpath + ":/usr/bin")
        write_exec(self.stubs / "mkdir", '#!/bin/sh\n%s "$@" || exit $?\nfor a; do last="$a"; done\n'
                                         'case "$last" in */keep/*) chmod 500 "$last" ;; esac\n' % real)
        write_exec(self.stubs / "chmod", '#!/bin/sh\nexec %s "$@"\n' % shutil.which("chmod", path="/usr/bin"))
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertEqual(r.returncode, 2)
        self.assertIn("nothing was changed", r.stderr)
        self.assertNotIn("cp ", self.calls_text())
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")

    # ── HF4: failed restores' half-made copies are listed and removed only when asked ──
    def test_failed_records_listed_and_cleaned_never_the_kept_item(self):
        self._disk_full_cp()
        r = self.rec("restore-root", "42", "etc/app.conf", "replace")
        self.assertEqual(r.returncode, 2)
        rid = json.loads(r.stdout.strip().splitlines()[-1])["id"]
        os.remove(self.stubs / "cp")
        self.assertTrue((self.keep / rid / "partial").exists())                  # not removed by itself
        # a failed record that also holds an earlier item which could not be moved back
        kd = self.keep / "20261201-100000-7"
        kd.mkdir(mode=0o700)
        (kd / "journal").write_text("num=42\nrel=etc/app.d\nmode=replace\ndest=%s\nstate=started\nstate=failed\n"
                                    % (self.live / "etc" / "app.d"))
        (kd / "partial").mkdir()
        (kd / "partial" / "a.conf").write_text("half")
        (kd / "replaced").mkdir()
        (kd / "replaced" / "a.conf").write_text("the person's earlier file\n")
        f = self.j(self.rec("restore-root-failed"))["failed"]
        self.assertEqual([x["id"] for x in f], [rid, "20261201-100000-7"])           # newest first
        self.assertEqual([(x["partial"], x["kept"]) for x in f], [(True, False), (True, True)])
        c = self.j(self.rec("restore-root-clean", "20261201-100000-7"))
        self.assertEqual((c["removed"], c["kept"]), (1, True))
        self.assertFalse((kd / "partial").exists())
        self.assertEqual((kd / "replaced" / "a.conf").read_text(), "the person's earlier file\n")   # never touched
        # still listed after the clean: it says where the earlier item is kept
        f = self.j(self.rec("restore-root-failed"))["failed"]
        self.assertEqual([(x["id"], x["partial"], x["kept"]) for x in f], [(rid, True, False), ("20261201-100000-7", False, True)])
        self.j(self.rec("restore-root-clean", rid))
        self.assertFalse((self.keep / rid / "partial").exists())
        # a finished restore has nothing to clean, and bad ids are refused
        v = self.j(self.rec("restore-root", "42", "etc/app.conf", "replace"))
        r = self.rec("restore-root-clean", v["id"])
        self.assertNotEqual(r.returncode, 0)
        self.assertTrue((self.keep / v["id"] / "replaced").exists())
        for bad in ("../x", "20261201-100000-7/..", "", "x"):
            self.assertNotEqual(self.rec("restore-root-clean", bad).returncode, 0, bad)

    def test_killed_mid_copy_is_listed_and_cleanable(self):
        # kill -9 while the copy runs: the journal says "started", the hidden .part stays; once the process is gone
        # the record is listed as unfinished and its .part (only at its exact name) can be removed on request
        import signal
        import time
        write_exec(self.stubs / "cp", '#!/bin/sh\nfor a; do last="$a"; done\necho half > "$last"\nexec sleep 30\n')
        kw = dict(NYXUS_RH_SNAPROOT=str(self.snaps), NYXUS_RH_LIVEROOT=str(self.live), NYXUS_RH_KEEPDIR=str(self.keep),
                  NYXUS_RH_HOMESNAP=str(self.hs), NYXUS_RH_LOG=str(self.t / "rec.log"))
        p = subprocess.Popen(["/usr/bin/bash", str(REC), "restore-root", "42", "etc/app.conf", "replace"],
                             env=self.env(**kw), stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        for _ in range(100):
            if [x for x in (self.live / "etc").iterdir() if x.name.endswith(".part")]:
                break
            time.sleep(0.05)
        # still running: not listed, and clean is refused
        rid = next(self.keep.iterdir()).name
        self.assertEqual(self.j(self.rec("restore-root-failed"))["failed"], [])
        self.assertNotEqual(self.rec("restore-root-clean", rid).returncode, 0)
        os.killpg(p.pid, signal.SIGKILL)
        p.communicate(timeout=10)
        os.remove(self.stubs / "cp")
        part = [x for x in (self.live / "etc").iterdir() if x.name.endswith(".part")]
        self.assertEqual(len(part), 1)
        self.assertEqual((self.live / "etc" / "app.conf").read_text(), "new=2\n")       # untouched
        f = self.j(self.rec("restore-root-failed"))["failed"]
        self.assertEqual([(x["id"], x["left"]) for x in f], [(rid, str(part[0]))])
        c = self.j(self.rec("restore-root-clean", rid))
        self.assertEqual(c["removed"], 1)
        self.assertFalse(os.path.lexists(part[0]))
        self.assertEqual(self.j(self.rec("restore-root-failed"))["failed"], [])

    # ── HF6: keep-both is refused where the system uses every file in the folder ──
    def test_keep_both_refused_in_load_every_file_folders(self):
        for rel in ("etc/cron.d/backup", "etc/NetworkManager/system-connections/home.nmconnection",
                    "etc/systemd/system/x.service", "etc/systemd/system/x.service.d/override.conf",
                    "usr/lib/systemd/system/y.service", "etc/logrotate.d/app", "var/spool/cron/root"):
            self._mk_snap_and_live(rel)
            before = (self.live / rel).read_text()
            r = self.rec("restore-root", "42", rel, "keep-both")
            self.assertEqual(r.returncode, 2, (rel, r.stderr))
            self.assertIn("EVERY file in that folder", r.stderr)
            self.assertEqual(sorted(p.name for p in (self.live / rel).parent.iterdir()), [Path(rel).name], rel)
            self.assertEqual((self.live / rel).read_text(), before)
            v = self.j(self.rec("restore-root", "42", rel, "replace"))              # Replace still works (Undo-able)
            self.assertEqual((self.live / rel).read_text(), "x\nsnapshot")
            self.j(self.rec("restore-root-undo", v["id"]))
            self.assertEqual((self.live / rel).read_text(), before)
        # a GONE file there comes back under its own name (no second copy), so keep-both is fine
        s = self.snaps / "42" / "snapshot" / "etc" / "cron.d" / "gone-job"
        s.write_text("job\n")
        self.j(self.rec("restore-root", "42", "etc/cron.d/gone-job", "keep-both"))
        self.assertEqual((self.live / "etc" / "cron.d" / "gone-job").read_text(), "job\n")
        # an ordinary folder keeps both as before
        self.j(self.rec("restore-root", "42", "etc/app.d/a.conf", "keep-both"))

    def test_old_verbs_unchanged(self):
        r = self.rec("snapshot-create", "root", "bad;comment")
        self.assertNotEqual(r.returncode, 0)
        self.assertNotEqual(self.rec("nonsense").returncode, 0)


class PkgDowngrade(Sealed):
    def setUp(self):
        super().setUp()
        self.cache = self.t / "cache"
        self.cache.mkdir()
        self.tmpd = self.t / "work"
        self.tmpd.mkdir()
        write_exec(self.stubs / "pacman", '#!/bin/sh\necho "pacman $*" >> "%s"\nfor a; do case "$a" in *.zst) '
                                          '[ -f "$a.sig" ] || { echo "missing sig $a"; exit 1; } ;; esac; done\n'
                                          'exit "${PAC_RC:-0}"\n' % self.calls)
        os.remove(self.canary / "pacman")

    def pkg(self, name, sig=True, body=b"\x28\xb5\x2f\xfd" + b"x" * 20):
        p = self.cache / name
        p.write_bytes(body)
        if sig:
            (self.cache / (name + ".sig")).write_bytes(b"sig")
        return str(p)

    def run_pkg(self, *files, **kw):
        env = self.env(NYXUS_PKG_PACMAN=str(self.stubs / "pacman"), NYXUS_PKG_LOG=str(self.t / "pkg.log"),
                       NYXUS_PKG_TMPDIR=str(self.tmpd), NYXUS_PKG_CACHE_DIR=str(self.cache),
                       NYXUS_PKG_DBLOCK=str(self.t / "db.lck"), **kw)
        return subprocess.run(["/usr/bin/bash", str(PKG), "downgrade-files", *files], capture_output=True, text=True,
                              env=env, timeout=30)

    def test_one_transaction_with_signatures(self):
        a = self.pkg("pango-1:1.54.0-1-x86_64.pkg.tar.zst")
        b = self.pkg("gtk-vnc-1.3.1-3-x86_64.pkg.tar.zst")
        r = self.run_pkg(a, b)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        calls = self.calls_text().strip().splitlines()
        self.assertEqual(len(calls), 1)                                                    # ONE pacman -U
        self.assertTrue(calls[0].startswith("pacman -U --noconfirm --noprogressbar "))
        self.assertIn("pango-1:1.54.0-1-x86_64.pkg.tar.zst", calls[0])
        self.assertNotIn(str(self.cache), calls[0])                                        # private copies only
        self.assertNotIn("--needed", calls[0])
        self.assertEqual(list(self.tmpd.iterdir()), [])                                    # its own copy folder is gone

    def test_refusals(self):
        good = self.pkg("zlib-1.3-1-x86_64.pkg.tar.zst")
        nosig = self.pkg("mesa-1-1-x86_64.pkg.tar.zst", sig=False)
        fake = self.pkg("fake-1-1-x86_64.pkg.tar.zst", body=b"hello I am text")
        other = self.t / "elsewhere"
        other.mkdir()
        outside = other / "x-1-1-x86_64.pkg.tar.zst"
        outside.write_bytes(b"\x28\xb5\x2f\xfd" + b"x" * 20)
        (other / "x-1-1-x86_64.pkg.tar.zst.sig").write_bytes(b"s")
        os.symlink(good, self.cache / "link-1-1-x86_64.pkg.tar.zst")
        os.symlink(good + ".sig", self.cache / "link-1-1-x86_64.pkg.tar.zst.sig")
        for files in ([nosig], [fake], [str(outside)], [str(self.cache / "link-1-1-x86_64.pkg.tar.zst")],
                      ["zlib-1.3-1-x86_64.pkg.tar.zst"], [good, "--overwrite=*"], [str(self.cache) + "/../cache/zlib-1.3-1-x86_64.pkg.tar.zst"], []):
            r = self.run_pkg(*files)
            self.assertNotEqual(r.returncode, 0, files)
        self.assertEqual(self.calls_text(), "")

    def test_lock_and_failure_passthrough(self):
        good = self.pkg("zlib-1.3-1-x86_64.pkg.tar.zst")
        (self.t / "db.lck").write_text("")
        r = self.run_pkg(good)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("another install or update is running", r.stderr)
        (self.t / "db.lck").unlink()
        r = self.run_pkg(good, PAC_RC="1")
        self.assertEqual(r.returncode, 1)

    def test_verbs_line(self):
        head = PKG.read_text().splitlines()
        self.assertTrue(any(ln.startswith("# verbs:") and "downgrade-files" in ln.split() for ln in head))


if __name__ == "__main__":
    unittest.main()
