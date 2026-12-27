#!/usr/bin/env python3
"""T-0112 (Wave 6D): backup timer (A7), updates that are not cut short and snapshots that are bounded (B6 / C4 / C5),
pacman guards (C1 / C2 / C3), and prompts and pages that say what is true (D3 / D7 / D9 / F9).

The helpers run for real, as an ordinary user, against stand-in programs in a scratch folder that only write down how
they were called. Nothing here needs root, reaches the network, or touches this computer's packages, snapshots or units.
Run: python3 tests/test_wave6d_system_guards.py
"""
import importlib.util
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parent.parent
LIBEXEC, ACTIONS = REPO / "libexec", REPO / "polkit" / "actions"
UNITS = REPO / "systemd" / "user"
AIRETC = REPO / "iso-builder" / "profile" / "airootfs" / "etc"
HOOKS = AIRETC / "pacman.d" / "hooks"
NEARBY = REPO / "packaging" / "nyxus-nearby"
SECURITY = REPO / "quickshell" / "SetPageSecurity.qml"
LOCK = ["--what=shutdown:sleep:idle:handle-lid-switch", "--who=nyxus-update", "--why=System update in progress", "--mode=block"]
MUST_KEEP = {"base", "linux", "linux-firmware", "mkinitcpio", "grub", "systemd", "greetd", "hyprland", "quickshell",
             "networkmanager", "pipewire", "polkit", "cryptsetup", "btrfs-progs", "snapper", "pacman", "glibc"}


def ini(path):
    """{section: {key: [values]}}: systemd and pacman hook files repeat keys, which configparser refuses"""
    out, sec = {}, None
    for ln in Path(path).read_text().splitlines():
        ln = ln.strip()
        if not ln or ln[0] in "#;":
            continue
        if ln[0] == "[":
            sec = out.setdefault(ln.strip("[]"), {})
        else:
            k, _, v = ln.partition("=")
            sec.setdefault(k.strip(), []).append(v.strip())
    return out


def actions(policy):
    """[(id, message, {annotation: value}, {default: value})]"""
    return [(a.get("id"), a.findtext("message"), {n.get("key").rsplit(".", 1)[-1]: n.text for n in a.iter("annotate")},
             {d.tag: d.text for d in a.find("defaults")}) for a in ET.parse(policy).getroot().iter("action")]


class Box(unittest.TestCase):
    """a scratch folder with recording stand-ins"""

    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="wave6d-"))
        self.addCleanup(shutil.rmtree, self.t, True)
        self.calls_file = self.t / "calls"

    def stub(self, path, body="exit 0"):
        """a program that writes down its name and arguments, then does `body`"""
        p = self.t / str(path).lstrip("/")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text('#!/bin/bash\n{ printf "%%s" "${0##*/}"; printf "\\x1f%%s" "$@"; echo; } >> "%s"\n%s\n' % (self.calls_file, body))
        p.chmod(0o755)
        return p

    def calls(self):
        return [ln.split("\x1f") for ln in self.calls_file.read_text().splitlines()] if self.calls_file.exists() else []

    def run_(self, argv, env=None, **kw):
        base = {"PATH": "/usr/bin", "HOME": str(self.t), "LC_ALL": "C.UTF-8"}
        return subprocess.run([str(a) for a in argv], env={**base, **(env or {})}, capture_output=True, text=True, timeout=60, **kw)


# ── A7 ───────────────────────────────────────────────────────────────────────────────────────────────────────
class A7BackupTimer(Box):
    def test_the_timer(self):
        u = ini(UNITS / "nyxus-backup.timer")
        self.assertEqual(u["Timer"]["OnCalendar"], ["daily"])
        self.assertEqual(u["Timer"]["Persistent"], ["true"])
        self.assertTrue(u["Timer"]["RandomizedDelaySec"])
        self.assertEqual(u["Install"]["WantedBy"], ["timers.target"])
        self.assertNotIn("nyxus-backup.", (REPO / "systemd/user-preset/80-nyxus.preset").read_text(), "off until switched on")

    def test_the_service_hides_no_failure(self):
        s = ini(UNITS / "nyxus-backup.service")["Service"]
        (cmd,) = s["ExecStart"]
        self.assertEqual(cmd.split()[1:3], ["nyxus-backup", "run"])
        self.assertIn("--if-reachable", cmd)
        self.assertNotIn("--notify", cmd)
        self.assertFalse(cmd.startswith("-") or "||" in cmd or "/dev/null" in cmd)
        self.assertNotIn("SuccessExitStatus", s)
        self.assertEqual(s["StandardError"], ["journal"])

    def test_the_service_command_really_runs(self):
        cmd = ini(UNITS / "nyxus-backup.service")["Service"]["ExecStart"][0].split()
        r = self.run_(cmd, env={"PATH": "%s:/usr/bin" % (REPO / "bin"), "XDG_CONFIG_HOME": str(self.t / "c"),
                                "XDG_CACHE_HOME": str(self.t / "k"), "XDG_STATE_HOME": str(self.t / "s")})
        self.assertEqual(r.returncode, 0, "nothing set up yet is an ordinary day: " + r.stdout + r.stderr)

    def test_every_timer_a_program_switches_is_shipped(self):
        for f in (REPO / "bin").iterdir():
            if not f.is_file():
                continue
            for unit in re.findall(r'^TIMER_UNIT = "([^"]+)"', f.read_text(errors="replace"), re.M):
                self.assertTrue((UNITS / unit).is_file(), "%s switches %s, which is not shipped" % (f.name, unit))
                self.assertTrue((UNITS / unit).with_suffix(".service").is_file(), unit)

    @unittest.skipUnless(shutil.which("systemd-analyze"), "no systemd-analyze")
    def test_systemd_accepts_them(self):
        r = subprocess.run(["systemd-analyze", "--user", "verify", str(UNITS / "nyxus-backup.timer")], capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr.strip()), (0, ""))


# ── B6 / C4 ──────────────────────────────────────────────────────────────────────────────────────────────────
INHIBIT_BODY = 'while [[ "$1" == --* ]]; do shift; done\nexec "$@"'     # like the real one: run the rest


class B6UpdaterHelper(Box):
    HELPER = LIBEXEC / "nyxus-updater-helper"

    def setUp(self):
        super().setUp()
        self.stub("/usr/bin/pacman")
        for p in ("env", "true"):
            (self.t / "usr/bin" / p).symlink_to("/usr/bin/" + p)

    def go(self, *args, **kw):
        return self.run_([sys.executable, "-I", self.HELPER, *args], env={"NYXUS_HELPER_TEST_ROOT": str(self.t)}, **kw)

    def test_the_upgrade_holds_the_lock(self):
        self.stub("/usr/bin/systemd-inhibit", INHIBIT_BODY)
        r = self.go("upgrade", "--noconfirm")
        self.assertEqual(r.returncode, 0, r.stderr)
        probe, real, pac = self.calls()
        self.assertEqual(probe, ["systemd-inhibit", *LOCK, str(self.t / "usr/bin/true")])
        self.assertEqual(real, ["systemd-inhibit", *LOCK, str(self.t / "usr/bin/env"), "--ignore-signal=PIPE",
                                str(self.t / "usr/bin/pacman"), "-Syu", "--needed", "--noconfirm"])
        self.assertEqual(pac, ["pacman", "-Syu", "--needed", "--noconfirm"])

    def test_no_lock_is_no_reason_not_to_update(self):
        for refuse in (True, False):
            with self.subTest(refused=refuse):
                self.calls_file.unlink(missing_ok=True)
                if refuse:
                    self.stub("/usr/bin/systemd-inhibit", "echo 'Failed to inhibit: Access denied' >&2; exit 1")
                else:
                    (self.t / "usr/bin/systemd-inhibit").unlink()
                self.assertEqual(self.go("upgrade").returncode, 0)
                self.assertEqual([c for c in self.calls() if c[0] == "pacman"], [["pacman", "-Syu", "--needed"]])

    def test_pacmans_own_exit_code_comes_back_through_the_lock(self):
        self.stub("/usr/bin/systemd-inhibit", INHIBIT_BODY)
        self.stub("/usr/bin/pacman", "exit 7")
        self.assertEqual(self.go("upgrade").returncode, 7)

    def test_a_closed_pipe_does_not_end_pacman(self):
        body = "for i in 1 2 3 4 5 6 7 8; do echo line $i; sleep 0.1; done; echo done > '%s/finished'" % self.t
        for lock in (True, False):
            with self.subTest(lock=lock):
                (self.t / "finished").unlink(missing_ok=True)
                self.stub("/usr/bin/pacman", body)
                if lock:            # the real one gives its child the default SIGPIPE back: so does this stand-in
                    self.stub("/usr/bin/systemd-inhibit", INHIBIT_BODY.replace('exec "$@"', 'exec /usr/bin/env --default-signal=PIPE "$@"'))
                else:
                    (self.t / "usr/bin/systemd-inhibit").unlink()
                p = subprocess.Popen([sys.executable, "-I", str(self.HELPER), "upgrade"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                     env={"PATH": "/usr/bin", "NYXUS_HELPER_TEST_ROOT": str(self.t)})
                self.assertEqual(p.stdout.readline(), b"line 1\n")
                p.stdout.close()                                        # the shell went away
                p.stderr.close()
                p.wait(30)
                self.assertTrue((self.t / "finished").exists(), "pacman was killed half way")

    def test_ignore_pin_reaches_the_guard_and_nothing_else_does(self):
        self.stub("/usr/bin/pacman", 'echo "skip=${NYXUS_GUARD_SKIP-unset}"')
        self.assertIn("skip=pin", self.go("upgrade", "--ignore-pin").stdout)
        self.assertIn("skip=unset", self.go("upgrade").stdout)

    def test_orphans_never_take_what_is_needed(self):
        self.stub("/usr/bin/pacman", "[[ $1 == -Qdtq ]] && printf 'linux-lts\\nlibfoo\\n'; exit 0")
        r = self.go("remove-orphans", "libfoo", "linux-lts")
        self.assertEqual(r.returncode, 2)
        self.assertIn("linux-lts", r.stderr)
        self.assertEqual([c for c in self.calls() if "-Rns" in c], [])
        self.assertEqual(self.go("remove-orphans", "libfoo").returncode, 0)


@unittest.skipUnless(os.path.exists("/usr/bin/systemd-inhibit"), "no systemd-inhibit")
class B6RealInhibit(unittest.TestCase):
    def test_env_puts_the_ignore_back_behind_the_real_one(self):
        """the fact the wrapper rests on, checked with the real program (an idle lock, held for a moment)"""
        a = ["/usr/bin/systemd-inhibit", "--what=idle", "--who=nyxus-test", "--why=test"]
        if subprocess.run(a + ["/usr/bin/true"], capture_output=True).returncode:
            self.skipTest("no lock can be taken here")
        r = subprocess.run(a + ["/usr/bin/env", "--ignore-signal=PIPE", "/usr/bin/grep", "SigIgn", "/proc/self/status"],
                           capture_output=True, text=True)
        self.assertTrue(int(r.stdout.split()[1], 16) & (1 << (signal.SIGPIPE - 1)), r.stdout + r.stderr)


class C2C3PkgHelper(Box):
    HELPER = LIBEXEC / "nyxus-pkg-helper"

    def setUp(self):
        super().setUp()
        self.pac = self.stub("pacman", 'if [[ $1 == -Rsp ]]; then cat "%s/along"; fi; exit 0' % self.t)
        (self.t / "along").write_text("")
        (self.t / "sync").mkdir()
        (self.t / "sync/core.db").write_text("")

    def go(self, *args, **env):
        return self.run_(["bash", "-p", self.HELPER, *args], env={"NYXUS_PKG_PACMAN": str(self.pac), "NYXUS_PKG_LOG": str(self.t / "log"),
                         "NYXUS_PKG_SYNC_DIR": str(self.t / "sync"), "NYXUS_PKG_TMPDIR": str(self.t), **env})

    def test_first_install_on_a_fresh_system_is_refused(self):
        (self.t / "sync/core.db").unlink()
        r = self.go("install", "gimp")
        self.assertEqual((r.returncode, self.calls()), (2, []))
        self.assertIn("update the system first", r.stderr)

    def test_protected_packages_stay(self):
        for name in sorted(MUST_KEEP | {"linux-lts", "nyxus-shell"}):
            for verb in ("remove", "remove-deps"):
                r = self.go(verb, "gimp", name)
                self.assertEqual(r.returncode, 2, name)
                self.assertIn(name, r.stderr)
        self.assertEqual(self.calls(), [])

    def test_pulled_along_counts_too(self):
        (self.t / "along").write_text("gimp\nsnapper\n")
        r = self.go("remove-deps", "gimp")
        self.assertEqual(r.returncode, 2)
        self.assertIn("snapper", r.stderr)
        self.assertEqual([c for c in self.calls() if "-Rs" in c], [])

    def test_an_ordinary_removal_still_works(self):
        (self.t / "along").write_text("gimp\nbabl\n")
        self.assertEqual(self.go("remove-deps", "gimp").returncode, 0)
        self.assertEqual(self.calls()[-1], ["pacman", "-Rs", "--noconfirm", "--noprogressbar", "gimp"])

    def test_the_lock_and_the_ignored_pipe(self):
        inh = self.stub("systemd-inhibit", INHIBIT_BODY)
        self.stub("pacman", "grep SigIgn /proc/self/status")
        for args in (("install", "gimp"), ("update",)):
            self.calls_file.unlink(missing_ok=True)
            r = self.go(*args, NYXUS_PKG_INHIBIT=str(inh))
            self.assertEqual(self.calls()[1][:6], ["systemd-inhibit", *LOCK, "/usr/bin/env"])
            self.assertTrue(int(re.search(r"SigIgn:\s*(\w+)", r.stdout)[1], 16) & (1 << 12), r.stdout)
        r = self.go("install", "gimp")          # and with no lock to be had
        self.assertTrue(int(re.search(r"SigIgn:\s*(\w+)", r.stdout)[1], 16) & (1 << 12), r.stdout)


# ── C5 ───────────────────────────────────────────────────────────────────────────────────────────────────────
class C5Snapshots(Box):
    MOUNT = "30 1 0:27 /@ / rw,relatime shared:1 - btrfs /dev/x rw,subvol=/@\n"

    def setUp(self):
        super().setUp()
        self.snap = self.stub("bin/snapper", 'case " $* " in *" list "*) cat "%s/list" ;; esac; exit 0' % self.t)
        (self.t / "cmdline").write_text("root=UUID=x rootflags=subvol=@ rw\n")
        (self.t / "mounts").write_text(self.MOUNT)

    def rows(self, n, tag="number", extra="", first=100):
        """n updates, a pre and a post each, oldest first"""
        out = ["number,default,active,cleanup,description", "0,no,no,,current"]
        for i in range(n):
            s = "202612%02d-090000" % (i + 1)
            out += ["%d,no,no,%s,pre-update-%s" % (first + 2 * i, tag, s), "%d,no,no,%s,post-update-%s" % (first + 2 * i + 1, tag, s)]
        (self.t / "list").write_text("\n".join(out) + "\n" + extra)

    def clean(self, *args):
        r = self.run_(["bash", "-p", LIBEXEC / "nyxus-update-helper", "cleanup", "--json", *args],
                      env={"NYXUS_UPDATE_SNAPPER": str(self.snap), "NYXUS_UPDATE_CMDLINE": str(self.t / "cmdline"),
                           "NYXUS_UPDATE_MOUNTINFO": str(self.t / "mounts")})
        return r.returncode, (json.loads(r.stdout) if r.stdout.strip() else {"err": r.stderr})

    def deleted(self):
        return [int(c[-1]) for c in self.calls() if "delete" in c]

    def test_it_only_says_so_until_told(self):
        self.rows(5)
        rc, j = self.clean("--keep", "3")
        self.assertEqual((rc, j["delete"], self.deleted()), (0, [102, 103, 100, 101], []))
        rc, j = self.clean("--keep", "3", "--apply", "--dry-run")
        self.assertEqual(self.deleted(), [])

    def test_the_newest_n_stay(self):
        self.rows(5)
        rc, j = self.clean("--keep", "3", "--apply")
        self.assertEqual((rc, sorted(self.deleted())), (0, [100, 101, 102, 103]))
        self.calls_file.unlink()
        self.rows(3)
        self.assertEqual((self.clean("--keep", "3", "--apply")[0], self.deleted()), (0, []))

    def test_running_default_and_mounted_ones_stay_whole(self):
        self.rows(8)
        t = (self.t / "list").read_text()
        (self.t / "list").write_text(t.replace("100,no,no", "100,no,yes").replace("102,no,no", "102,yes,no"))
        (self.t / "cmdline").write_text("rootflags=subvol=@snapshots/105/snapshot\n")
        (self.t / "mounts").write_text(self.MOUNT + "31 30 0:27 /@snapshots/106/snapshot /mnt ro - btrfs /dev/x ro\n")
        rc, j = self.clean("--keep", "2", "--apply")
        self.assertEqual((rc, sorted(self.deleted())), (0, [108, 109, 110, 111]))
        self.assertEqual(sorted(j["in_use"]), [100, 101, 102, 103, 104, 105, 106, 107])

    def test_nobody_elses_snapshot(self):
        self.rows(4, extra="1,no,no,number,pacman -Syu\n2,no,no,number,Manual restore point\n3,no,no,number,my pre-update-20261201-090000\n4,no,no,timeline,timeline\n")
        self.clean("--keep", "2", "--apply", "--include-untagged")
        self.assertEqual(sorted(self.deleted()), [100, 101, 102, 103])

    def test_untagged_ones_are_only_counted(self):
        self.rows(4, tag="")
        rc, j = self.clean("--keep", "2", "--apply")
        self.assertEqual((rc, self.deleted(), j["untagged"]), (0, [], 4))

    def test_when_it_cannot_tell_it_deletes_nothing(self):
        self.rows(5)
        (self.t / "mounts").write_text("30 1 0:27 / / rw - overlay overlay rw\n")
        self.assertEqual(self.clean("--keep", "2", "--apply")[0], 17)
        (self.t / "mounts").unlink()
        self.assertEqual(self.clean("--keep", "2", "--apply")[0], 17)
        (self.t / "mounts").write_text(self.MOUNT)
        for text in ("", "number,description\n1,pre-update-20261201-090000\n"):
            (self.t / "list").write_text(text)
            self.assertEqual(self.clean("--keep", "2", "--apply")[0], 17)
        self.stub("bin/snapper", "exit 1")
        self.assertEqual(self.clean("--keep", "2", "--apply")[0], 17)
        self.assertEqual(self.deleted(), [])

    def test_a_failed_delete_stops_and_says_so(self):
        self.rows(5)
        self.stub("bin/snapper", 'case " $* " in *" list "*) cat "%s/list" ;; *) exit 1 ;; esac' % self.t)
        rc, j = self.clean("--keep", "2", "--apply")
        self.assertEqual((rc, j["deleted"], len(self.deleted())), (18, [], 1))

    def test_bad_numbers(self):
        self.rows(5)
        for bad in ("0", "1", "-3", "x", "101", ""):
            self.assertEqual(self.clean("--keep", bad, "--apply")[0], 2, bad)
        r = self.run_(["bash", "-p", LIBEXEC / "nyxus-update-helper", "rollback", "--apply"])
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_new_snapshots_are_bounded_by_snapper(self):
        env = {"PATH": "%s:/usr/bin" % (self.t / "bin")}
        want = ["--cleanup-algorithm", "number", "--userdata", "important=yes"]
        self.run_(["bash", "-p", LIBEXEC / "nyxus-recovery-helper", "snapshot-create", "home", "Manual restore point"], env=env)
        self.assertEqual(self.calls(), [["snapper", "-c", "home", "create", "--description", "Manual restore point", "--type", "single", *want]])
        self.assertRegex((LIBEXEC / "nyxus-backup-helper").read_text(),
                         r'exec snapper create --description "\$1" --type single --cleanup-algorithm number --userdata important=yes\n')


# ── C1 / C3: the hooks ───────────────────────────────────────────────────────────────────────────────────────
class C1Hooks(Box):
    GUARD = LIBEXEC / "nyxus-pacman-guard"

    def test_the_files(self):
        for name, op in (("00-nyxus-guard-upgrade.hook", "Upgrade"), ("00-nyxus-guard-remove.hook", "Remove")):
            h = ini(HOOKS / name)
            self.assertLess(name, "05-snap-pac-pre.hook", "before snap-pac, or a stopped run leaves half a snapshot pair")
            self.assertEqual((h["Trigger"]["Operation"], h["Trigger"]["Type"]), ([op], ["Package"]))
            self.assertEqual(h["Action"]["When"], ["PreTransaction"])
            self.assertIn("AbortOnFail", h["Action"])
            self.assertIn("NeedsTargets", h["Action"])
            self.assertIn("exec /usr/local/libexec/nyxus-pacman-guard " + op.lower(), h["Action"]["Exec"][0])
        self.assertTrue(os.access(self.GUARD, os.X_OK))

    def guard(self, mode, pkgs, caller=("pacman", "-Syu"), pin=(0, ""), qt=(0, ""), **env):
        (self.t / "caller").write_bytes(b"".join(a.encode() + b"\0" for a in caller))
        e = {"NYXUS_GUARD_CALLER": str(self.t / "caller"),
             "NYXUS_GUARD_PIN": str(self.stub("pin", "cat > '%s/pin.in'; echo '%s'; exit %d" % (self.t, pin[1], pin[0]))),
             "NYXUS_GUARD_QT": str(self.stub("qt", "cat > '%s/qt.in'; echo '%s'; exit %d" % (self.t, qt[1], qt[0]))),
             "NYXUS_GUARD_PACMAN": str(self.stub("pacman", 'if [[ $1 == -Q ]]; then echo "$3 6.12.0-1"; else echo "Version         : 6.12.1-1"; fi')), **env}
        return self.run_(["bash", "-p", self.GUARD, mode], env=e, input="".join(p + "\n" for p in pkgs))

    def test_a_sound_upgrade_goes_on(self):
        r = self.guard("upgrade", ["libjxl", "qt6-base"])
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual((self.t / "pin.in").read_text(), "libjxl\nqt6-base\n")
        self.assertEqual((self.t / "qt.in").read_text(), "qt6-base 6.12.0-1 -> 6.12.1-1\n")

    def test_a_disappearing_library_stops_it(self):
        gone = (1, "WILL DISAPPEAR: libjxl.so.0.12")
        r = self.guard("upgrade", ["libjxl"], pin=gone)
        self.assertEqual(r.returncode, 1)
        self.assertIn("libjxl.so.0.12", r.stderr)
        self.assertIn("Nothing was changed", r.stderr)
        for skip in ("1", "pin"):
            self.assertEqual(self.guard("upgrade", ["libjxl"], pin=gone, NYXUS_GUARD_SKIP=skip).returncode, 0)

    def test_qt_out_of_step_stops_it(self):
        for rc in (4, 5):
            self.assertEqual(self.guard("upgrade", ["qt6-base"], qt=(rc, "REASON x")).returncode, 1)
            self.assertEqual(self.guard("upgrade", ["qt6-base"], qt=(rc, "REASON x"), NYXUS_GUARD_SKIP="pin").returncode, 1)
        self.assertEqual(self.guard("upgrade", ["zlib"], qt=(5, "")).returncode, 0, "no Qt package, no Qt question")

    def test_what_cannot_be_checked_warns(self):
        r = self.guard("upgrade", ["libjxl", "qt6-base"], pin=(2, "offline?"), qt=(2, "REASON usage"))
        self.assertEqual(r.returncode, 0)
        self.assertEqual(r.stderr.count("warning"), 2)

    def test_a_repair_is_not_stopped(self):
        self.assertEqual(self.guard("upgrade", ["libjxl"], pin=(1, "MISSING NOW: libjxl.so.0.12")).returncode, 0)
        self.assertEqual(self.guard("upgrade", ["libjxl"], caller=("/usr/bin/pacman", "-U", "x.pkg.tar.zst"), pin=(1, "WILL DISAPPEAR: x")).returncode, 0)

    def test_removal(self):
        for caller in (("pacman", "-Rs", "gimp"), ("pacman", "--noconfirm", "--remove", "x"), ("some-libalpm-program",), ()):
            self.assertEqual(self.guard("remove", ["systemd"], caller=caller).returncode, 1, caller)
        for caller in (("pacman", "-Syu"), ("pacman", "--sync", "y"), ("pacman", "-U", "f")):       # replaced, not removed
            self.assertEqual(self.guard("remove", ["quickshell"], caller=caller).returncode, 0, caller)
        self.assertEqual(self.guard("remove", ["systemd"], caller=("pacman", "-R", "systemd"), NYXUS_GUARD_SKIP="1").returncode, 0)

    @unittest.skipUnless(shutil.which("pacman-conf"), "no pacman-conf")
    def test_holdpkg_as_pacman_reads_it(self):
        r = subprocess.run(["pacman-conf", "--config", str(AIRETC / "pacman.conf"), "HoldPkg"], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        hold = set(r.stdout.split())
        self.assertLessEqual({"linux-*", "nyxus-*"} | (MUST_KEEP - {"linux-firmware"}), hold)

    def test_one_protected_set_everywhere(self):
        upd = (LIBEXEC / "nyxus-updater-helper").read_text()
        py = set(re.findall(r'"([^"]+)"', re.search(r"^PROTECTED = frozenset\(\((.*?)\)\)", upd, re.M | re.S)[1]))
        sh = set(re.search(r'^PROTECTED="([^"]+)"', (LIBEXEC / "nyxus-pkg-helper").read_text(), re.M)[1].split())
        st = set(re.findall(r'"([^"]+)"', re.search(r"^PROTECTED = frozenset\(\((.*?)\)\)", (REPO / "quickshell/store-io.py").read_text(), re.M | re.S)[1]))
        hook = set(ini(HOOKS / "00-nyxus-guard-remove.hook")["Trigger"]["Target"])
        self.assertEqual((py, sh, st), (MUST_KEEP,) * 3)
        self.assertEqual(hook, (MUST_KEEP - {"linux-firmware"}) | {"linux-*", "nyxus-*"})


class C2Store(Box):
    def setUp(self):
        super().setUp()
        home = os.environ.get("HOME")
        os.environ["HOME"] = str(self.t)
        self.addCleanup(os.environ.__setitem__, "HOME", home or "/")
        sys.path.insert(0, str(REPO / "quickshell"))
        self.addCleanup(sys.path.remove, str(REPO / "quickshell"))
        spec = importlib.util.spec_from_file_location("wave6d_store_io", REPO / "quickshell/store-io.py")
        self.io = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.io)
        self.io._helper_verbs = lambda: {"install", "remove-deps"}
        self.io._rb = lambda n: "/x/" + os.path.basename(n)
        self.io.SYNC_DIR = str(self.t / "sync")

    def test_a_fresh_system_is_told_to_update_first(self):
        for make in (False, True):          # no folder at all, then an empty one
            if make:
                (self.t / "sync").mkdir()
            with self.assertRaises(RuntimeError) as e:
                self.io._plan("install", "pacman", ["gimp"])
            self.assertIn("update the system first", str(e.exception))
        said = []
        self.io._emit = said.append
        self.io.cmd_transaction("install", "pacman", ["gimp"])
        self.assertEqual([(s["ok"], s["fix"]) for s in said], [(False, "upgrade")], "the window offers the button that fixes it")

    def test_with_lists_it_installs(self):
        (self.t / "sync").mkdir()
        (self.t / "sync/core.db").write_text("")
        self.assertEqual(self.io._plan("install", "pacman", ["gimp"]), ["/x/pkexec", "/x/nyxus-pkg-helper", "install", "gimp"])

    def test_the_helpers_refusal_has_the_same_fix(self):
        got = self.io._explain("install", ["nyxus-pkg-helper: this computer has no package lists yet: update the system first, then install gimp. Nothing was changed."], 2)
        self.assertEqual(got["fix"], "upgrade")

    def test_protected(self):
        for n in ("pacman", "glibc", "systemd", "linux-lts", "nyxus-shell"):
            with self.assertRaises(RuntimeError):
                self.io._plan("remove", "pacman", [n])


# ── D3 / D7 ──────────────────────────────────────────────────────────────────────────────────────────────────
class D3Polkit(unittest.TestCase):
    GENERAL = {"snapper", "timeshift", "pacman", "pacman-key", "firewall-cmd", "systemctl", "freshclam", "env", "sh", "bash", "dash", "zsh",
               "perl", "tee", "cp", "mv", "rm", "install", "dd", "mount", "btrfs", "nmcli", "grub-mkconfig", "mkinitcpio", "sed", "find"}

    def test_no_action_names_a_general_program(self):
        for f in ACTIONS.glob("*.policy"):
            for aid, _, note, _ in actions(f):
                name = os.path.basename(note.get("path", ""))
                self.assertFalse(name in self.GENERAL or re.match(r"python[\d.]*$", name), "%s authorises %s" % (aid, note.get("path")))
        self.assertNotIn("com.nyxus.settings.snapper", [a[0] for a in actions(ACTIONS / "com.nyxus.settings.policy")])

    def test_one_action_per_verb(self):
        for name, helper in (("com.nyxus.backup", "nyxus-backup-helper"), ("com.nyxus.update-helper", "nyxus-update-helper"), ("com.nyxus.hemera", "nyxus-hemera-helper")):
            acts = actions(ACTIONS / (name + ".policy"))
            code = (LIBEXEC / helper).read_text()
            verbs = [n["argv1"] for _, _, n, _ in acts]
            self.assertEqual(len(verbs), len(set(verbs)))
            for aid, msg, note, dflt in acts:
                self.assertEqual(note["path"], "/usr/local/libexec/" + helper)
                self.assertRegex(code, r'(?m)^\s*(?:"?%s"?[):])|"%s":' % ((re.escape(note["argv1"]),) * 2), aid)
                self.assertEqual(set(dflt.values()), {"auth_admin"}, aid)
        backup = {n["argv1"]: m for _, m, n, _ in actions(ACTIONS / "com.nyxus.backup.policy")}
        cases = set(re.findall(r"^  ([a-z-]+)\)", (LIBEXEC / "nyxus-backup-helper").read_text(), re.M))
        self.assertEqual(set(backup), cases, "a verb without its own prompt")
        for v, m in backup.items():
            self.assertEqual("Reading" in m, v in ("snapshots", "list", "snapper-list"), v)


class D7Hemera(Box):
    HELPER = LIBEXEC / "nyxus-hemera-helper"
    DROP = "etc/systemd/system/clamav-freshclam-once.service.d/50-nyxus-metered.conf"

    def setUp(self):
        super().setUp()
        for p in ("systemctl", "freshclam", "busctl"):
            self.stub("/usr/bin/" + p)
        u = self.t / "usr/lib/systemd/system/clamav-freshclam-once.timer"
        u.parent.mkdir(parents=True)
        u.write_text("")

    def go(self, *args):
        return self.run_([sys.executable, "-I", self.HELPER, *args], env={"NYXUS_HELPER_TEST_ROOT": str(self.t)})

    def test_on_and_off(self):
        self.assertEqual(self.go("defs-auto-on").returncode, 0)
        self.assertEqual(self.calls(), [["systemctl", "daemon-reload"], ["systemctl", "enable", "--now", "clamav-freshclam-once.timer"]])
        self.assertIn("ExecCondition=/usr/local/libexec/nyxus-hemera-helper unmetered\n", (self.t / self.DROP).read_text())
        self.assertEqual(self.go("defs-auto-off").returncode, 0)
        self.assertFalse((self.t / self.DROP).exists())

    def test_somebodys_own_edit_stays(self):
        self.go("defs-auto-on")
        (self.t / self.DROP).write_text("[Service]\n# mine\n")
        self.assertEqual(self.go("defs-auto-off").returncode, 0)
        self.assertTrue((self.t / self.DROP).exists())

    def test_refresh_and_failure(self):
        self.stub("/usr/bin/freshclam", "exit 5")
        self.assertEqual(self.go("defs-refresh").returncode, 5)
        self.assertEqual(self.calls(), [["freshclam", "--stdout"]])
        self.stub("/usr/bin/systemctl", "exit 1")
        self.assertEqual(self.go("defs-auto-on").returncode, 1)

    def test_metered(self):
        for said, want in (("u 1", 1), ("u 3", 1), ("u 2", 0), ("u 4", 0), ("u 0", 0)):
            self.stub("/usr/bin/busctl", "echo '%s'" % said)
            self.assertEqual(self.go("unmetered").returncode, want, said)
        self.stub("/usr/bin/busctl", "exit 1")
        self.assertEqual(self.go("unmetered").returncode, 0)

    def test_nothing_else_is_taken(self):
        for a in ((), ("enable",), ("defs-auto-on", "x"), ("--help",)):
            self.assertEqual(self.go(*a).returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_nothing_downloads_before_it_is_asked_for(self):
        for f in (REPO / "systemd").rglob("*.preset"):
            self.assertNotIn("freshclam", f.read_text())

    def test_the_page(self):
        t = SECURITY.read_text()
        self.assertIn('"/usr/local/libexec/nyxus-hemera-helper", want]', t)
        self.assertRegex(t, r"defsStale: page\.defsPresent && typeof page\.defsDays === \"number\" && page\.defsDays > 7")
        self.assertRegex(t, r"&& !page\.defsStale \? qsTr\(\"Protected\"\)")


# ── D9 ───────────────────────────────────────────────────────────────────────────────────────────────────────
class D9AppArmor(Box):
    def probe(self, *bins):
        """the page's own probe script, run with only the given programs in reach"""
        t = SECURITY.read_text()
        body = t[t.index('id: postureProc'):]
        body = body[:body.index("stdout: StdioCollector")]
        script = "".join(re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m[1], m[1]), s) for s in re.findall(r"^\s*(?:\+ )?'(.*)'(?:\s*//.*)?$", body, re.M))
        self.assertIn("aa.kernel", script)
        for p in ("grep", "tail", "tr", "od", "awk", "lsblk"):
            (self.t / "bin").mkdir(exist_ok=True)
            if not (self.t / "bin" / p).exists():
                (self.t / "bin" / p).symlink_to("/usr/bin/" + p)
        self.stub("bin/nyxus-secure", "echo apparmor=on")          # the service is on, whatever the kernel does
        self.stub("bin/systemctl", "echo inactive")
        r = self.run_(["/bin/sh", "-c", script], env={"PATH": str(self.t / "bin"), "NYXUS_BIN_DIR": str(self.t / "bin")})
        return dict(ln.split("\t", 1) for ln in r.stdout.splitlines() if "\t" in ln)

    def test_the_kernel_decides(self):
        self.stub("bin/aa-enabled", "exit 1")
        got = self.probe()
        self.assertEqual((got["sec.apparmor"], got["aa.kernel"]), ("on", "N"))
        self.stub("bin/aa-enabled", "exit 0")
        self.assertEqual(self.probe()["aa.kernel"], "Y")
        (self.t / "bin/aa-enabled").unlink()
        f = Path("/sys/module/apparmor/parameters/enabled")
        self.assertEqual(self.probe()["aa.kernel"], f.read_text().strip() if f.exists() else "N")

    def test_on_means_the_kernel_and_nothing_else(self):
        t = SECURITY.read_text()
        self.assertIn('readonly property bool shieldOn: page.posture.aaKernel === "Y"\n', t)
        self.assertIn("v.apparmor = page.shieldOn;", t)
        self.assertIn('aaKernel: "N"', t, "not read is not on")
        for promise in ("Each app is kept inside", "Apps are kept apart", "keeps a compromised app from reaching", "Keeps an app inside what it needs"):
            self.assertNotIn(promise, t)


# ── F9 ───────────────────────────────────────────────────────────────────────────────────────────────────────
class F9Zones(unittest.TestCase):
    def services(self, name):
        r = ET.parse(NEARBY / name).getroot()
        self.assertEqual((r.tag, r.get("target")), ("zone", "default"))
        self.assertEqual([c.tag for c in r if c.tag not in ("short", "description", "service")], [], "no loose ports or rules")
        return {s.get("name") for s in r.iter("service")}

    def test_open_at_home_only(self):
        self.assertEqual(self.services("nyxus-home.xml"), {"mdns", "dhcpv6-client", "nyxus-nearby", "kdeconnect"})
        self.assertFalse(self.services("nyxus.xml") & {"nyxus-nearby", "kdeconnect"}, "the default zone is every network")

    def test_the_description_says_both(self):
        d = ET.parse(NEARBY / "nyxus-home.xml").getroot().findtext("description")
        self.assertIn("Phone link", d)
        self.assertIn("Nearby Share", d)


if __name__ == "__main__":
    unittest.main(verbosity=1)
