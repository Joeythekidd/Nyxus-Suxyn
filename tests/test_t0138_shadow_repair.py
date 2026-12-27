#!/usr/bin/env python3
"""T-0138 (PRP-0257): systems installed from the 2026.12.20 image get their password files closed and are told.

    python3 tests/test_t0138_shadow_repair.py

libexec/nyxus-shadow-repair runs for real as the pretend root of `unshare -r`, in a temporary folder with made-up
password files. The real /etc is never opened. passwd and notify-send are stand-ins for the sign-in notice.
"""
import fcntl
import os
import pathlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
REPAIR = REPO / "libexec/nyxus-shadow-repair"
NOTICE = REPO / "libexec/nyxus-shadow-notice"
PKG = REPO / "packaging/nyxus-settings-defaults"
RULE = "iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-shadow.conf"
NAMES = ("shadow", "gshadow", "shadow-", "gshadow-")
TODAY = time.strftime("%Y-%m-%d", time.gmtime())


def pretend_root():
    try:
        return subprocess.run(["unshare", "-r", "true"], capture_output=True).returncode == 0
    except OSError:
        return False


class Base(unittest.TestCase):
    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        self.addCleanup(shutil.rmtree, self.t)
        (self.t / "etc").mkdir()

    def write(self, mode, names=NAMES):
        for n in names:
            f = self.t / "etc" / n
            f.write_text("someone:$y$made-up-%s:20000::::::\n" % n)
            f.chmod(mode)

    def modes(self):
        return {n: stat.S_IMODE((self.t / "etc" / n).lstat().st_mode) for n in NAMES if (self.t / "etc" / n).exists()}

    def record(self):
        return self.t / "var/lib/nyxus/shadow-exposed"


class Repair(Base):
    def run_it(self, *args, prefix=("unshare", "-r"), **env):
        return subprocess.run([*prefix, str(REPAIR), *args], capture_output=True, text=True,
                              env={"PATH": "/usr/bin", "NYXUS_HELPER_TEST_ROOT": str(self.t), **env})

    def test_the_images_modes_are_repaired_recorded_and_said(self):
        self.write(0o644)
        before = {n: (self.t / "etc" / n).read_bytes() for n in NAMES}
        r = self.run_it()
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600))
        self.assertEqual({n: (self.t / "etc" / n).read_bytes() for n in NAMES}, before)
        self.assertEqual(self.record().read_text(), TODAY + " closed\n")
        self.assertEqual(stat.S_IMODE(self.record().stat().st_mode), 0o644)
        self.assertEqual([p.name for p in self.record().parent.iterdir()], ["shadow-exposed"])
        self.assertIn("Change the password", r.stdout)
        self.assertNotIn("$y$", r.stdout + r.stderr + self.record().read_text())

    def test_a_second_run_does_and_says_nothing(self):
        self.write(0o644)
        self.run_it()
        self.record().write_text("2026-12-21 closed\n")
        r = self.run_it()
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
        self.assertEqual(self.record().read_text(), "2026-12-21 closed\n")

    def test_a_system_that_is_right_is_left_as_it_is(self):
        for mode in (0o600, 0o400):
            self.write(mode)
            r = self.run_it()
            self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
            self.assertEqual(self.modes(), dict.fromkeys(NAMES, mode))
        self.assertFalse(self.record().exists())

    def test_only_an_old_backup_was_open(self):
        self.write(0o600)
        (self.t / "etc/shadow-").chmod(0o644)
        r = self.run_it()
        self.assertEqual(r.returncode, 0)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600))
        self.assertTrue(self.record().exists())

    def test_missing_backups_are_normal(self):
        self.write(0o644, NAMES[:2])
        self.assertEqual(self.run_it().returncode, 0)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES[:2], 0o600))

    def test_a_link_and_a_pipe_are_never_followed(self):
        self.write(0o644, ("gshadow",))
        other = self.t / "other"
        other.write_text("x")
        other.chmod(0o644)
        (self.t / "etc/shadow").symlink_to(other)
        os.mkfifo(self.t / "etc/shadow-", 0o644)
        r = self.run_it()
        self.assertEqual(r.returncode, 1)
        self.assertEqual(stat.S_IMODE(other.stat().st_mode), 0o644)
        self.assertTrue((self.t / "etc/shadow").is_symlink())
        self.assertEqual(self.modes()["shadow-"], 0o644)
        self.assertEqual(self.modes()["gshadow"], 0o600)

    def test_a_record_that_cannot_be_written_does_not_stop_the_repair(self):
        self.write(0o644)
        (self.t / "var").write_text("in the way")
        r = self.run_it()
        self.assertEqual(r.returncode, 1)
        self.assertIn("could not write", r.stderr)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600))

    def test_check_changes_nothing(self):
        self.write(0o644)
        r = self.run_it("--check")
        self.assertEqual(r.returncode, 1)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o644))
        self.assertFalse((self.t / "var").exists())
        self.write(0o600)
        self.assertEqual(self.run_it("--check").returncode, 0)

    def test_it_needs_root_and_no_other_words(self):
        self.write(0o644)
        self.assertEqual(self.run_it(prefix=()).returncode, 2)
        self.assertEqual(self.run_it("--all").returncode, 2)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o644))

    def test_the_day_is_the_utc_day_like_in_passwd(self):
        """passwd -S gives the UTC day. With the local one, west of UTC in the evening, a password changed just before
        the update looks newer than the exposure and its owner is never told."""
        for tz in ("Etc/GMT+12", "Etc/GMT-14"):       # at any time one of the two is on another day than UTC
            self.write(0o644)
            days = {time.strftime("%Y-%m-%d", time.gmtime())}
            r = self.run_it(TZ=tz)
            days.add(time.strftime("%Y-%m-%d", time.gmtime()))
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn(self.record().read_text().split()[0], days, tz)

    def test_a_run_that_was_cut_off_is_finished(self):
        self.write(0o600)
        self.record().parent.mkdir(parents=True)
        self.record().write_text("2026-12-21 open\n")
        r = self.run_it()
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual(self.record().read_text(), TODAY + " closed\n")
        self.assertIn("Change the password", r.stdout)

    def test_a_repair_that_fails_is_not_recorded_as_done(self):
        """/etc read-only, /var writable."""
        self.write(0o644)
        body = 'mount --bind "$1/etc" "$1/etc" && mount -o remount,bind,ro "$1/etc" && exec "$2"'
        r = self.run_it(prefix=("unshare", "-rm", "bash", "-c", body, "_", str(self.t)))
        self.assertEqual(r.returncode, 1, r.stderr)
        self.assertIn("could not repair (Read-only file system)", r.stderr)
        self.assertIn("NOT certain", r.stderr)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o644))
        self.assertEqual(self.record().read_text(), TODAY + " open\n")
        self.assertEqual(self.run_it().returncode, 0)           # once it works, the record says so
        self.assertEqual(self.record().read_text(), TODAY + " closed\n")


class OtherWaysToRead(Base):
    """A group, an access list or an owner that is not root: closed, and reported like a file open to everybody."""

    def after(self, script):
        """Set /etc/shadow up as a root that has more user numbers, repair it; was it reported, was it recorded?"""
        cmd = ["unshare", "--map-auto", "--map-root-user"]
        if subprocess.run([*cmd, "true"], capture_output=True).returncode or not shutil.which("setfacl"):
            self.skipTest("needs setfacl and spare user numbers for this account (/etc/subuid)")
        self.write(0o600, ("shadow",))
        shutil.rmtree(self.t / "var", ignore_errors=True)
        r = subprocess.run([*cmd, "bash", "--norc", "-ec", 'cd "$NYXUS_HELPER_TEST_ROOT/etc"; ' + script + '; "$0"; stat -c "%a %u %g" shadow'
                            '; setfacl -b shadow; chown 0:0 shadow', str(REPAIR)],
                           capture_output=True, text=True, env={"PATH": "/usr/bin", "NYXUS_HELPER_TEST_ROOT": str(self.t)})
        self.assertEqual((r.returncode, r.stderr), (0, ""), script)
        self.assertEqual(r.stdout.splitlines()[-1], "600 0 0", script)
        return "IMPORTANT" in r.stdout, self.record().exists()

    def test_they_are_reported(self):
        for script in ("chown 0:42 shadow; chmod 640 shadow", "chown 7:0 shadow", "setfacl -m u:7:r shadow", "setfacl -m g:7:r shadow"):
            self.assertEqual(self.after(script), (True, True), script)

    def test_nobody_else_could_read_it(self):
        for script in ("chmod 640 shadow", "chown 0:42 shadow", "chmod 620 shadow", "setfacl -m u:7:r,m::w shadow"):
            self.assertEqual(self.after(script), (False, False), script)


# Started as the pretend root with a folder and a case. The helper runs in this program, so that it can be met at a
# chosen moment by a passwd that writes a new file, with the old file's open mode, and renames it into place.
MEET = r"""
import fcntl, importlib.machinery, importlib.util, os, subprocess, sys
helper, etc, case = sys.argv[1], os.environ["NYXUS_HELPER_TEST_ROOT"] + "/etc/", sys.argv[2]
loader = importlib.machinery.SourceFileLoader("repair", helper)
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("repair", loader))
loader.exec_module(m)
LATE = '''
import fcntl, os, sys, time
f = open(sys.argv[1] + ".pwd.lock", "w")
fcntl.lockf(f, fcntl.LOCK_EX)
print("have it", flush=True)
time.sleep(0.5)
with open(sys.argv[1] + "nshadow", "w") as n: n.write("late")
os.chmod(sys.argv[1] + "nshadow", 0o644)
os.rename(sys.argv[1] + "nshadow", sys.argv[1] + "shadow")
'''
real, times = os.fchmod, {"twice": 2, "always": 10**6}.get(case, 0)
def fchmod(fd, mode):
    global times
    real(fd, mode)
    if mode == 0o600 and times:
        times -= 1
        with open(etc + "nshadow", "w") as n: n.write("new, %d more" % times)
        os.chmod(etc + "nshadow", 0o644)
        os.rename(etc + "nshadow", etc + "shadow")
os.fchmod = fchmod
if case == "always":
    m.time.sleep = lambda s: None
if case == "late":
    p = subprocess.Popen([sys.executable, "-c", LATE, etc], stdout=subprocess.PIPE)
    p.stdout.readline()
if case == "stuck":
    m.LOCK_WAIT = 0.3
sys.exit(m.main([]))
"""


class WhileOthersWrite(Base):
    def meet(self, case):
        self.write(0o644)
        return subprocess.run(["unshare", "-r", "python3", "-B", "-c", MEET, str(REPAIR), case], capture_output=True, text=True,
                              env={"PATH": "/usr/bin", "NYXUS_HELPER_TEST_ROOT": str(self.t)})

    def test_a_file_put_there_in_between_is_closed_too(self):
        r = self.meet("twice")
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual((self.t / "etc/shadow").read_text(), "new, 0 more")
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600))
        self.assertEqual(self.record().read_text(), TODAY + " closed\n")

    def test_a_file_that_never_stays_closed_is_not_called_repaired(self):
        r = self.meet("always")
        self.assertEqual(r.returncode, 1)
        self.assertIn("/etc/shadow: could not repair (is replaced again and again", r.stderr)
        self.assertNotIn("/etc/shadow was", r.stdout)
        self.assertEqual(self.record().read_text(), TODAY + " open\n")

    def test_it_waits_for_a_passwd_that_is_at_work(self):
        r = self.meet("late")
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual((self.t / "etc/shadow").read_text(), "late")
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600))

    def test_a_lock_that_is_never_free(self):
        """The files are closed anyway, and nothing more is claimed than what is known."""
        with open(self.t / "etc/.pwd.lock", "w") as f:
            fcntl.lockf(f, fcntl.LOCK_EX)
            r = self.meet("stuck")
        self.assertEqual(r.returncode, 1)
        self.assertIn("NOT certain", r.stderr)
        self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600))
        self.assertEqual(self.record().read_text(), TODAY + " open\n")


class Delivery(Base):
    """The package brings the repair, and runs it on both a first install and an update."""

    def hook(self, call):
        script = ('source "$1"; _nyxus_polkit_rules_home() { :; }; _nyxus_preset_new_units() { :; }\n'
                  'eval "real_$(declare -f _nyxus_shadow_repair)"; _nyxus_shadow_repair() { real__nyxus_shadow_repair "$HELPER"; }\n') + call
        return lambda helper: subprocess.run(
            ["unshare", "-r", "bash", "-c", script, "_", str(PKG / "nyxus-settings-defaults.install")], capture_output=True,
            text=True, env={"PATH": "/usr/bin", "HELPER": str(helper), "NYXUS_HELPER_TEST_ROOT": str(self.t)})

    def test_install_and_update_repair_at_once(self):
        for call in ("post_install", "post_upgrade 2-1 1-1"):
            self.write(0o644)
            r = self.hook(call)(REPAIR)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(self.modes(), dict.fromkeys(NAMES, 0o600), call)
            self.assertIn("Change the password", r.stdout)

    def test_a_missing_or_failing_helper_does_not_break_the_update(self):
        for helper in ("/nonexistent/helper", "/usr/bin/false"):
            r = self.hook("post_upgrade")(helper)
            self.assertEqual(r.returncode, 0)
            self.assertIn("password files", r.stderr)

    def test_the_package_takes_the_images_own_boot_rule(self):
        text = (PKG / "PKGBUILD").read_text()
        self.assertRegex(text, re.escape(RULE) + r' \\\n\s+"\$\{pkgdir\}/usr/lib/tmpfiles\.d/nyxus-shadow\.conf"')
        rule = (REPO / RULE).read_text()
        for n in NAMES:
            self.assertRegex(rule, r"(?m)^z /etc/%s\s+0600 root root -$" % re.escape(n))

    def test_the_sign_in_entry_names_the_installed_helper(self):
        entry = (PKG / "nyxus-shadow-notice.desktop").read_text()
        self.assertIn("\nExec=/usr/local/libexec/nyxus-shadow-notice\n", entry)
        self.assertTrue(os.access(NOTICE, os.X_OK) and os.access(REPAIR, os.X_OK))


class Notice(Base):
    def notice(self, status="someone P 2026-12-20 -1 -1 -1 -1", day="2026-12-22 closed", shows=0):
        b = self.t / "bin"
        b.mkdir(exist_ok=True)
        (b / "passwd").write_text('#!/bin/sh\n[ "$*" = -S ] && echo "%s"\n' % status)
        (b / "notify-send").write_text('#!/bin/sh\necho "$@" >> "%s/shown"\nexit %d\n' % (self.t, shows))
        for f in b.iterdir():
            f.chmod(0o755)
        state = self.t / "state"
        if day is None:
            state.unlink(missing_ok=True)
        else:
            state.write_text(day + "\n")
        r = subprocess.run([str(NOTICE)], capture_output=True, text=True, env={
            "PATH": "%s:/usr/bin" % b, "HOME": str(self.t), "NYXUS_SHADOW_STATE": str(state), "NYXUS_SHADOW_WAIT": "0"})
        self.assertEqual(r.stderr, "")
        shown = self.t / "shown"
        return r.returncode, len(shown.read_text().splitlines()) if shown.exists() else 0

    def test_it_is_said_once(self):
        self.assertEqual(self.notice(), (0, 1))
        self.assertIn("Change your password", (self.t / "shown").read_text())
        self.assertEqual(self.notice(), (0, 1))

    def test_a_repair_that_did_not_work_is_not_called_fixed(self):
        # A new password is as readable as the old one then, so its age does not matter.
        self.assertEqual(self.notice(day="2026-12-22 open", status="someone P 2026-12-23 -1 -1 -1 -1"), (0, 1))
        text = (self.t / "shown").read_text()
        self.assertIn("could not make sure that this is fixed", text)
        self.assertNotIn("has fixed", text)
        self.assertIn("sudo /usr/local/libexec/nyxus-shadow-repair", text)
        self.assertEqual(self.notice(day="2026-12-22 open"), (0, 1))
        self.assertEqual(self.notice(), (0, 2))                 # after the repair: the new password
        self.assertIn("An update has fixed that", (self.t / "shown").read_text())

    def test_nothing_to_say(self):
        self.assertEqual(self.notice(day=None), (0, 0))                                   # never open
        self.assertEqual(self.notice(status="someone P 2026-12-23 -1 -1 -1 -1"), (0, 0))  # changed since
        self.assertEqual(self.notice(status="someone L 2026-12-20 -1 -1 -1 -1"), (0, 0))  # no password
        for day in ("$(touch x)", "2026-12-22", "2026-12-22 $(touch x)"):
            self.assertEqual(self.notice(day=day), (0, 0))

    def test_a_message_nobody_saw_is_tried_again_next_time(self):
        self.assertEqual(self.notice(shows=1), (1, 4))
        self.assertEqual(self.notice(), (0, 5))


if __name__ == "__main__":
    if not pretend_root():
        print("SKIP: `unshare -r` is not allowed here")
        sys.exit(77)
    unittest.main()
