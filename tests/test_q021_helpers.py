"""Q-021: the Store's root path. Run: python3 -m unittest tests.test_q021_helpers

nyxus-update-helper (undo the LAST update, the daily automatic update's
snap-pac pair included) runs its real logic against a stub snapper (CSV) and
a stub nyxus-undo that only records its arguments, through the helper's own
TEST HOOKS. nyxus-pkg-helper runs for real with a stub pacman / paccache
that only record their arguments. Nothing here needs root and nothing
touches the system: every path is inside a temporary directory.

SEALED PATH (incident 12-04 07:46): every helper runs with an environment
built from nothing and a PATH of this test's own folders ONLY: the stubs, a
folder of plain tools (symlinks: sh, sed, date, ...) and a CANARY for every
privileged / package / system tool (records the call, exits 97). Never
/usr/bin. A test fails if any canary was reached. bin/nyxus-update is only
ever run in its parse-only mode (it elevates through absolute /usr/bin/pkexec
or /usr/bin/sudo, which no PATH can seal)."""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UPDATE_HELPER = ROOT / "libexec" / "nyxus-update-helper"
PKG_HELPER = ROOT / "libexec" / "nyxus-pkg-helper"
NYXUS_UPDATE = ROOT / "bin" / "nyxus-update"

HDR = "number,type,pre-number,date,description\n"
# what the Alienware's daily update leaves: its own single snapshot, then
# snap-pac's pre/post pair around `pacman -Su`
AUTO = ('0,single,,,current\n'
        '1968,single,,2026-12-04 05:16:20,pre nyxus-autoupdate (30 pkgs)\n'
        '1969,pre,,2026-12-04 05:17:04,pacman -Su --noconfirm --ignore openssh\n'
        '1970,post,1969,2026-12-04 05:24:17,\n')


def write_exec(path: Path, text: str) -> None:
    path.write_text(text)
    path.chmod(0o755)


DANGEROUS = ("sudo", "sudoedit", "pkexec", "run0", "doas", "su", "runuser", "paccache", "pacman", "pacman-key", "makepkg",
             "systemctl", "systemd-run", "snapper", "btrfs", "mkinitcpio", "flatpak", "paru", "yay", "grub-install",
             "grub-mkconfig", "grub-editenv", "grub-reboot", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl",
             "gdbus", "dbus-send", "reboot", "shutdown", "poweroff", "timedatectl", "mount", "umount", "nyxus-update",
             "nyxus-pkg-helper", "nyxus-update-helper", "nyxus-undo", "nyxus-backup-helper")
TOOLS = ("sh", "bash", "env", "cat", "date", "mkdir", "dirname", "basename", "sed", "find", "printf", "realpath", "od",
         "tr", "mktemp", "cp", "rm", "true", "false", "id", "head", "tail", "grep", "cut", "sort", "awk", "readlink", "stat")


class Sealed(unittest.TestCase):
    """tmp: <t>/tools (plain tools), <t>/canary (every dangerous name); the
    sealed PATH is <stub dir>:<t>/tools:<t>/canary."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.t = Path(self.tmp.name)
        self.tools, self.canary = self.t / "tools", self.t / "canary"
        self.tools.mkdir()
        self.canary.mkdir()
        self.canary_log = self.t / "canary.log"
        for name in DANGEROUS:
            write_exec(self.canary / name, '#!/bin/sh\necho "CANARY %s $*" >> "%s"\nexit 97\n' % (name, self.canary_log))
        for name in TOOLS:
            real = shutil.which(name, path=os.defpath + ":/usr/bin")
            self.assertTrue(real, name)
            os.symlink(real, self.tools / name)
        os.symlink(shutil.which("python3", path=os.defpath + ":/usr/bin"), self.tools / "python3")

    def tearDown(self):
        hits = self.canary_log.read_text() if self.canary_log.exists() else ""
        self.tmp.cleanup()
        self.assertEqual(hits, "", "a canary (privileged / package tool) was reached")

    def sealed_env(self, stub_dir: Path, **kw) -> dict:
        path = f"{stub_dir}:{self.tools}:{self.canary}"
        for d in path.split(":"):
            self.assertTrue(d.startswith(str(self.t)), d)
        for name in DANGEROUS:
            hit = shutil.which(name, path=path)
            self.assertTrue(hit and str(os.path.realpath(hit)).startswith(str(self.t)), (name, hit))
        for n in os.listdir(self.tools):
            self.assertNotIn(os.path.basename(os.path.realpath(self.tools / n)), DANGEROUS, n)
        return dict(PATH=path, HOME=str(self.t), LANG="C", LC_ALL="C", **kw)


class UpdateHelper(Sealed):
    def setUp(self):
        super().setUp()
        self.csv = self.t / "list.csv"
        self.calls = self.t / "undo.calls"
        write_exec(self.t / "snapper", '#!/bin/sh\ncat "%s"\n' % self.csv)
        write_exec(self.t / "undo", '#!/bin/sh\necho "$*" >> "%s"\necho "undo stub: $*"\nexit "${UNDO_RC:-0}"\n' % self.calls)
        (self.t / "state").mkdir()
        self.hooks = self.t / "hooks"          # the stub dir on PATH: only its own stubs
        self.hooks.mkdir()

    def run_helper(self, rows, *args, rc_undo=0):
        self.csv.write_text(HDR + rows)
        env = self.sealed_env(self.hooks, NYXUS_UPDATE_SNAPPER=str(self.t / "snapper"),
                   NYXUS_UPDATE_UNDO=str(self.t / "undo"),
                   NYXUS_UPDATE_STATE_DIR=str(self.t / "state"),
                   NYXUS_UPDATE_BACKUP_HELPER=str(self.t / "nope"), UNDO_RC=str(rc_undo))
        r = subprocess.run(["/usr/bin/bash", str(UPDATE_HELPER), "rollback", *args], capture_output=True, text=True, env=env, timeout=30)
        calls = self.calls.read_text().splitlines() if self.calls.exists() else []
        return r, calls

    def test_daily_update_pair_is_found(self):
        r, calls = self.run_helper(AUTO)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])
        self.assertIn("snapshots 1969 -> 1970", r.stdout)

    def test_later_install_is_not_an_update(self):
        rows = AUTO + ('1971,pre,,2026-12-04 06:00:00,pacman -S --needed --noconfirm --noprogressbar gimp\n'
                       '1972,post,1971,2026-12-04 06:00:30,\n')
        r, calls = self.run_helper(rows)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])

    def test_nyxus_update_pair_wins_over_its_nested_snap_pac_pair(self):
        rows = AUTO + ('1980,single,,2026-12-05 09:00:00,pre-update-20261205-090000\n'
                       '1981,pre,,2026-12-05 09:00:05,pacman -Syu --needed --noconfirm\n'
                       '1982,post,1981,2026-12-05 09:03:00,\n'
                       '1983,single,,2026-12-05 09:03:02,post-update-20261205-090000\n')
        r, calls = self.run_helper(rows)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1980..1983"])

    def test_newer_daily_update_wins_over_older_nyxus_pair(self):
        rows = ('1950,single,,2026-12-01 09:00:00,pre-update-20261201-090000\n'
                '1953,single,,2026-12-01 09:03:02,post-update-20261201-090000\n') + AUTO
        r, calls = self.run_helper(rows)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])

    def test_unfinished_upgrade_is_refused_14(self):
        rows = AUTO + '1990,pre,,2026-12-06 05:17:04,pacman -Su --noconfirm --ignore openssh\n'
        r, calls = self.run_helper(rows)
        self.assertEqual(r.returncode, 14)
        self.assertEqual(calls, [])
        self.assertIn("1990", r.stdout)

    def test_nothing_to_undo_is_13(self):
        r, calls = self.run_helper('1971,pre,,d,pacman -S gimp\n1972,post,1971,d,\n')
        self.assertEqual(r.returncode, 13)
        self.assertEqual(calls, [])
        self.assertIn("No update with a snapshot pair", r.stdout)

    def test_expect_mismatch_is_23_and_changes_nothing(self):
        r, calls = self.run_helper(AUTO, "--expect", "1940..1942")
        self.assertEqual(r.returncode, 23)
        self.assertEqual(calls, [])
        self.assertIn("not the one you were shown", r.stdout)

    def test_expect_match_goes_ahead(self):
        r, calls = self.run_helper(AUTO, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])

    def test_expect_inside_the_nyxus_update_pair_is_the_same_update(self):
        rows = AUTO + ('1980,single,,2026-12-05 09:00:00,pre-update-20261205-090000\n'
                       '1981,pre,,2026-12-05 09:00:05,/usr/bin/pacman -Syu --needed --noconfirm\n'
                       '1982,post,1981,2026-12-05 09:03:00,\n'
                       '1983,single,,2026-12-05 09:03:02,post-update-20261205-090000\n')
        r, calls = self.run_helper(rows, "--expect", "1981..1982")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1980..1983"])
        r, calls = self.run_helper(rows, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 23)

    # ── D8 (Q-021c): a nyxus-update run that changed nothing is not an update ──
    # nyxus-update snapshots before and after `pacman -Syu` even when pacman
    # committed nothing (failed run, 404, full disk, "there is nothing to do").
    EMPTY = ('1980,single,,2026-12-04 09:00:00,pre-update-20261204-090000\n'
             '1981,single,,2026-12-04 09:00:40,post-update-20261204-090000\n')

    def test_d8_empty_nyxus_pair_is_skipped_so_the_shown_update_undoes(self):
        # the verifier's repro: rc was 23 "the last update now is 1980..1981"
        r, calls = self.run_helper(AUTO + self.EMPTY, "--dry-run", "--expect", "1969..1970")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["preview --pair 1969..1970"])
        r, calls = self.run_helper(AUTO + self.EMPTY, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls[-1], "apply --confirm --pair 1969..1970")

    def test_d8_empty_unfinished_nyxus_pre_is_skipped(self):
        # a run that died before pacman committed anything: no 14, the last
        # real update stays undoable
        rows = AUTO + '1980,single,,2026-12-04 09:00:00,pre-update-20261204-090000\n'
        r, calls = self.run_helper(rows, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])

    def test_d8_real_nyxus_pair_after_an_empty_one_wins(self):
        rows = AUTO + self.EMPTY + ('1982,single,,2026-12-05 09:00:00,pre-update-20261205-090000\n'
                                    '1983,pre,,2026-12-05 09:00:05,/usr/bin/pacman -Syu --needed --noconfirm\n'
                                    '1984,post,1983,2026-12-05 09:03:00,\n'
                                    '1985,single,,2026-12-05 09:03:02,post-update-20261205-090000\n')
        r, calls = self.run_helper(rows, "--expect", "1983..1984")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1982..1985"])
        r, calls = self.run_helper(rows, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 23)

    def test_d8_nyxus_pair_around_an_offline_bundle_is_real(self):
        # pacman -U is not a sysupgrade, but snap-pac still bounds it: it changed something
        rows = AUTO + ('1980,single,,2026-12-05 09:00:00,pre-update-20261205-090000\n'
                       '1981,pre,,2026-12-05 09:00:05,pacman -U --noconfirm /x/a.pkg.tar.zst\n'
                       '1982,post,1981,2026-12-05 09:01:00,\n'
                       '1983,single,,2026-12-05 09:01:02,post-update-20261205-090000\n')
        r, calls = self.run_helper(rows)
        self.assertEqual(calls, ["apply --confirm --pair 1980..1983"])

    # ── D9 (Q-021c round 2): an open nyxus pre counts only for ITS OWN transaction ──
    OPEN = '1980,single,,2026-12-04 14:00:00,pre-update-20261204-140000\n'
    KRITA = ('1982,pre,,2026-12-04 15:00:00,pacman -S --noconfirm --needed krita\n'
             '1983,post,1982,2026-12-04 15:00:20,krita\n')

    def test_d9_open_pre_then_an_app_install_still_undoes_the_shown_update(self):
        # S6b: Ctrl-C before pacman committed, then `pacman -S krita`
        r, calls = self.run_helper(AUTO + self.OPEN + self.KRITA, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])

    def test_d9_open_pre_then_several_later_transactions(self):
        more = (self.KRITA + '1984,pre,,2026-12-04 16:00:00,pacman -R --noconfirm foo\n1985,post,1984,2026-12-04 16:00:05,\n'
                '1986,pre,,2026-12-04 17:00:00,pacman -S --needed bar\n1987,post,1986,2026-12-04 17:00:09,bar\n')
        r, calls = self.run_helper(AUTO + self.OPEN + more, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1969..1970"])

    def test_d9_open_pre_then_a_later_real_upgrade_is_that_upgrade(self):
        # the later upgrade is a real update in its own right: it is the one to undo
        up = ('1982,pre,,2026-12-04 15:00:00,pacman -Syu --noconfirm\n'
              '1983,post,1982,2026-12-04 15:03:00,mesa\n')
        r, calls = self.run_helper(AUTO + self.OPEN + up, "--expect", "1982..1983")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1982..1983"])

    def test_d9_open_pre_whose_own_transaction_ran_is_still_14(self):
        # pacman started inside the nyxus pre and died: the first pre after it is an upgrade
        rows = AUTO + self.OPEN + '1981,pre,,2026-12-04 14:00:10,/usr/bin/pacman -Syu --needed --noconfirm\n'
        r, calls = self.run_helper(rows, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 14, r.stdout + r.stderr)
        self.assertEqual(calls, [])

    def test_d9_open_pre_then_offline_bundle_first_is_14(self):
        rows = AUTO + self.OPEN + '1981,pre,,2026-12-04 14:00:10,pacman -U --noconfirm /x/a.pkg.tar.zst\n'
        r, calls = self.run_helper(rows, "--expect", "1969..1970")
        self.assertEqual(r.returncode, 14, r.stdout + r.stderr)

    def test_d8_without_snap_pac_the_newest_nyxus_pair_still_counts(self):
        # no snap-pac on the system: nothing can tell an empty pair from a real one
        rows = ('1950,single,,2026-12-01 09:00:00,pre-update-20261201-090000\n'
                '1953,single,,2026-12-01 09:03:02,post-update-20261201-090000\n') + self.EMPTY
        r, calls = self.run_helper(rows)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(calls, ["apply --confirm --pair 1980..1981"])

    def test_d8_refusal_sentence_never_says_undo_that_one(self):
        r, calls = self.run_helper(AUTO, "--expect", "1940..1942")
        self.assertEqual(r.returncode, 23)
        self.assertNotIn("undo that one", r.stdout)
        self.assertIn("Look again to see that update before undoing anything", r.stdout)
        self.assertIn("Settings > System > Recovery", r.stdout)

    def test_d8_nyxus_update_failure_line_names_the_dry_run(self):
        text = NYXUS_UPDATE.read_text()
        self.assertNotIn("The way back: nyxus-update --rollback (pair", text)
        self.assertIn("a run that changed nothing is skipped", text)

    def test_expect_must_be_a_pair(self):
        r, calls = self.run_helper(AUTO, "--expect", "1969;reboot")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(calls, [])

    def test_dry_run_only_previews(self):
        r, calls = self.run_helper(AUTO, "--dry-run")
        self.assertEqual(r.returncode, 0)
        self.assertEqual(calls, ["preview --pair 1969..1970"])

    def test_undo_refusal_passes_through(self):
        r, calls = self.run_helper(AUTO, rc_undo=15)
        self.assertEqual(r.returncode, 15)

    def test_nyxus_update_checks_expect(self):
        # D2 (Q-021 r1): ONLY in parse-only mode, and only after proving from
        # the text that parse-only stops before anything is elevated or run
        text = NYXUS_UPDATE.read_text()
        po = text.index('if [[ "${NYXUS_UPDATE_PARSE_ONLY:-}" == 1 ]]; then')
        loop_end = text.index("\ndone\n", text.index("while (( $# )); do"))
        self.assertLess(loop_end, po)
        for first in ("elev_setup", "ELEV", "/usr/bin/pkexec", "/usr/bin/sudo", "/usr/bin/snapper", "/usr/bin/pacman"):
            self.assertLess(po, text.index(first), first)
        env = self.sealed_env(self.hooks, NYXUS_UPDATE_PARSE_ONLY="1")
        run = lambda *a: subprocess.run(["/usr/bin/bash", str(NYXUS_UPDATE), *a], capture_output=True, text=True, env=env, timeout=30)
        for bad in ("x", "1969;reboot", "1969..", "..1970", ""):
            r = run("--rollback", "--expect", bad, "--yes")
            self.assertEqual(r.returncode, 2, bad)
            self.assertIn("--expect needs PRE..POST", r.stderr)
        r = run("--rollback", "--expect", "1969..1970", "--yes")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), "parsed: mode=rollback expect=1969..1970 dry=0 full=0 yes=1")


class PkgHelper(Sealed):
    def setUp(self):
        super().setUp()
        self.bin = self.t / "bin"
        self.bin.mkdir()
        self.calls = self.t / "calls"
        for tool in ("pacman", "paccache"):
            write_exec(self.bin / tool, '#!/bin/sh\necho "%s $*" >> "%s"\n' % (tool, self.calls))
        self.sync = self.t / "sync"
        self.sync.mkdir()
        (self.sync / "core.db").write_text("")
        self.work = self.t / "work"           # NYXUS_PKG_TMPDIR: where the root-owned copy goes
        self.work.mkdir()

    def run_helper(self, *args, path=None):
        b = Path(path or self.bin)
        env = self.sealed_env(b, NYXUS_PKG_LOG=str(self.t / "pkg.log"),
                              NYXUS_PKG_PACMAN=str(b / "pacman"), NYXUS_PKG_PACCACHE=str(b / "paccache"),
                              NYXUS_PKG_SYNC_DIR=str(self.sync), NYXUS_PKG_TMPDIR=str(self.work),
                              NYXUS_PKG_PYTHON=str(self.tools / "python3"))
        # in a session of its own, so a helper that hangs (the FIFO race) is stopped with everything it started
        p = subprocess.Popen(["/usr/bin/bash", str(PKG_HELPER), *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             text=True, env=env, start_new_session=True)
        try:
            out, err = p.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, 9)
            p.communicate()
            self.fail("nyxus-pkg-helper %s did not finish (it waited on something)" % " ".join(args[:1]))
        r = subprocess.CompletedProcess(p.args, p.returncode, out, err)
        calls = self.calls.read_text().splitlines() if self.calls.exists() else []
        return r, calls

    def test_verbs_line(self):
        line = [l for l in PKG_HELPER.read_text().splitlines() if l.startswith("# verbs:")]
        self.assertEqual(line, ["# verbs: install remove remove-deps clean-cache install-file downgrade-files update"])

    def test_install_never_upgrades_when_lists_exist(self):
        r, calls = self.run_helper("install", "gimp", "vlc")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(calls, ["pacman -S --needed --noconfirm --noprogressbar gimp vlc"])

    def test_install_on_a_fresh_system_says_update_first(self):
        # audit C2: a bare -Syu here skipped nyxus-update's Hyprland pin and Qt guards
        (self.sync / "core.db").unlink()
        r, calls = self.run_helper("install", "gimp")
        self.assertEqual((r.returncode, calls), (2, []))
        self.assertIn("update the system first", r.stderr)

    def test_bad_names_never_reach_pacman(self):
        for bad in ("-Rdd", "gimp;reboot", "../x", "Gimp", "a b", "x/y", ""):
            r, calls = self.run_helper("install", bad)
            self.assertEqual(r.returncode, 2, bad)
            self.assertEqual(calls, [], bad)
        r, calls = self.run_helper("remove-deps", "ok", "--cascade")
        self.assertEqual((r.returncode, calls), (2, []))

    def test_remove_and_remove_deps(self):
        self.run_helper("remove", "gimp")
        r, calls = self.run_helper("remove-deps", "gimp")
        self.assertEqual(calls, ["pacman -R --noconfirm --noprogressbar gimp",
                                 "pacman -Rsp --print-format %n gimp",       # what would go along (audit C3); changes nothing
                                 "pacman -Rs --noconfirm --noprogressbar gimp"])

    def test_clean_cache(self):
        r, calls = self.run_helper("clean-cache")
        self.assertEqual(calls, ["paccache -rk2"])
        nopc = self.t / "nopc"
        nopc.mkdir()
        os.symlink(self.bin / "pacman", nopc / "pacman")
        r, calls = self.run_helper("clean-cache", path=nopc)
        self.assertEqual(calls[-1], "pacman -Sc --noconfirm --noprogressbar")
        r, _ = self.run_helper("clean-cache", "x")
        self.assertEqual(r.returncode, 2)

    def test_install_file(self):
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        good.write_bytes(bytes.fromhex("28b52ffd") + b"zstd frame")
        r, calls = self.run_helper("install-file", str(good))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(calls), 1)
        # pacman opens a private COPY, never the person's own (swappable) file
        pre = "pacman -U --needed --noconfirm --noprogressbar "
        self.assertTrue(calls[0].startswith(pre + str(self.work) + "/nyxus-pkg-file."), calls[0])
        self.assertTrue(calls[0].endswith("/" + good.name), calls[0])
        self.assertEqual(list(self.work.iterdir()), [], "the private copy is cleaned up")
        for magic in ("fd377a585a00", "1f8b0800", "425a6839"):
            f = self.t / f"m{magic[:4]}-1-1-any.pkg.tar.zst"
            f.write_bytes(bytes.fromhex(magic) + b"rest")
            r, _ = self.run_helper("install-file", str(f))
            self.assertEqual(r.returncode, 0, (magic, r.stderr))
        tar = self.t / "plain-1-1-any.pkg.tar"
        tar.write_bytes(b"\0" * 257 + b"ustar" + b"\0" * 250)
        self.assertEqual(self.run_helper("install-file", str(tar))[0].returncode, 0)

    def test_install_file_refusals(self):
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        good.write_bytes(bytes.fromhex("28b52ffd") + b"zstd frame")
        link = self.t / "link-1.0-1-x86_64.pkg.tar.zst"
        os.symlink(good, link)
        # D3: a link in a FOLDER of the path (the verifier's linkdir case)
        real_dir = self.t / "realdir"
        real_dir.mkdir()
        (real_dir / "text-1-1-any.pkg.tar.zst").write_bytes(bytes.fromhex("28b52ffd"))
        os.symlink(real_dir, self.t / "linkdir")
        # a text file renamed to look like a package
        fake = self.t / "fake-1-1-any.pkg.tar.zst"
        fake.write_text("just text\n")
        txt = self.t / "notes.txt"
        txt.write_text("x")
        fifo = self.t / "fifo-1-1-any.pkg.tar.zst"
        os.mkfifo(fifo)
        for bad in (str(link), str(self.t / "linkdir" / "text-1-1-any.pkg.tar.zst"), str(fake), str(fifo),
                    "hello-1.0-1-x86_64.pkg.tar.zst", f"{self.t}/../{self.t.name}/{good.name}",
                    f"{self.t}//{good.name}", f"{self.t}/./{good.name}", str(txt),
                    str(self.t / "missing-1-1-any.pkg.tar.zst"), "--config=/x.pkg.tar.zst", "/etc/passwd"):
            r, calls = self.run_helper("install-file", bad)
            self.assertEqual(r.returncode, 2, bad)
            self.assertEqual(calls, [], bad)
        r, calls = self.run_helper("install-file", str(good), str(good))
        self.assertEqual((r.returncode, calls), (2, []))
        self.assertEqual(list(self.work.iterdir()), [], "no copy is left behind by a refusal")

    def test_install_file_brings_its_signature(self):
        # Q-021c + Q-032: with LocalFileSigLevel = Required pacman needs FILE.sig beside the
        # file it opens (the private copy), so the signature goes into the copy with it
        write_exec(self.bin / "pacman", '#!/bin/sh\nf=; for a; do f=$a; done\n'
                   'echo "pacman sig=$([ -f "$f.sig" ] && cat "$f.sig" || echo none)" >> "%s"\n' % self.calls)
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        good.write_bytes(bytes.fromhex("28b52ffd") + b"zstd frame")
        r, calls = self.run_helper("install-file", str(good))
        self.assertEqual((r.returncode, calls), (0, ["pacman sig=none"]), r.stderr)
        (self.t / (good.name + ".sig")).write_text("SIGBYTES")
        r, calls = self.run_helper("install-file", str(good))
        self.assertEqual((r.returncode, calls[-1]), (0, "pacman sig=SIGBYTES"), r.stderr)
        self.assertEqual(list(self.work.iterdir()), [], "the private copy and its signature are cleaned up")

    def test_install_file_refuses_a_bad_signature_file(self):
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        good.write_bytes(bytes.fromhex("28b52ffd") + b"zstd frame")
        sig = self.t / (good.name + ".sig")
        other = self.t / "other.sig"
        other.write_text("x")
        for make in (lambda: os.symlink(other, sig), lambda: sig.mkdir(), lambda: sig.write_bytes(b"x" * 70000)):
            make()
            r, calls = self.run_helper("install-file", str(good))
            self.assertEqual((r.returncode, calls), (2, []))
            self.assertIn("not a signature file", r.stderr)
            (sig.rmdir() if sig.is_dir() and not sig.is_symlink() else sig.unlink())
        self.assertEqual(list(self.work.iterdir()), [], "no copy is left behind by a refusal")

    # what the stand-in pacman says about the FILE.sig beside the copy it was handed, and about the copy
    SEES = ('#!/bin/sh\nf=; for a; do f=$a; done\ns=$f.sig\n'
            'if [ -L "$s" ]; then k=link; elif [ -p "$s" ]; then k=fifo; elif [ -f "$s" ]; then k="file:$(stat -c %%s "$s"):$(head -c 8 "$s")";'
            ' elif [ -e "$s" ]; then k=other; else k=none; fi\n'
            'if [ -L "$f" ] || [ ! -f "$f" ]; then p=notafile; else p="$(stat -c %%s "$f"):$(tail -c 5 "$f")"; fi\n'
            'echo "pacman pkg=$p sig=$k" >> "%s"\n')

    def _flip(self, target: Path, variants, stop):
        """Swap `target` for each variant in turn, atomically, until told to stop."""
        import itertools
        import time
        tmp = target.with_name(target.name + ".next")
        for make in itertools.cycle(variants):
            if stop.is_set():
                return
            try:
                if tmp.is_symlink() or tmp.exists():
                    tmp.unlink()
                make(tmp)
                os.replace(tmp, target)
            except OSError:
                pass
            time.sleep(0.0004)

    def test_install_file_signature_swapped_under_the_helper(self):
        """Q-021c fix 3, the .sig race: FILE.sig is swapped again and again, while the helper
        runs, between the real signature, a link to another file, a FIFO and a file over the
        64 KiB limit. Whichever one a run meets, it never waits on the FIFO, never follows the
        link and never copies more than the limit: pacman gets the real signature, whole, or
        the install is refused. (The old code checked the size by name and then copied by name.)"""
        import threading
        write_exec(self.bin / "pacman", self.SEES % self.calls)
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        good.write_bytes(bytes.fromhex("28b52ffd") + b"zstd frame")
        sig = self.t / (good.name + ".sig")
        secret = self.t / "someone-elses-secret"
        secret.write_text("SECRET--" * 64)
        sig.write_text("SIGBYTES")
        variants = (lambda p: p.write_text("SIGBYTES"), lambda p: os.symlink(secret, p), lambda p: os.mkfifo(p),
                    lambda p: p.write_bytes(b"B" * 70000), lambda p: p.write_text("SIGBYTES"), lambda p: p.mkdir())
        # (the folder variant cannot be swapped in over a file by rename: it only ever fails, harmlessly)
        stop = threading.Event()
        th = threading.Thread(target=self._flip, args=(sig, variants[:5], stop), daemon=True)
        th.start()
        try:
            seen = {}
            for _ in range(80):
                r, calls = self.run_helper("install-file", str(good))
                self.assertIn(r.returncode, (0, 2), r.stderr)
                said = calls[-1] if r.returncode == 0 and calls else "refused"
                seen[said] = seen.get(said, 0) + 1
                if self.calls.exists():
                    self.calls.unlink()
        finally:
            stop.set()
            th.join(5)
        ok = "pacman pkg=14:frame sig=file:8:SIGBYTES"
        self.assertEqual(set(seen) - {ok, "refused"}, set(), seen)
        self.assertIn(ok, seen, "the real signature never got through in 80 runs: %r" % (seen,))
        self.assertEqual(list(self.work.iterdir()), [], "no copy is left behind")

    def test_install_file_package_swapped_under_the_helper(self):
        """The same race on the package file itself: only the checked file is ever what pacman opens."""
        import threading
        write_exec(self.bin / "pacman", self.SEES % self.calls)
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        other = self.t / "other-9.9-1-x86_64.pkg.tar.zst"
        other.write_bytes(bytes.fromhex("28b52ffd") + b"another package, OTHER")
        body = bytes.fromhex("28b52ffd") + b"zstd frame"
        good.write_bytes(body)
        variants = (lambda p: p.write_bytes(body), lambda p: os.symlink(other, p), lambda p: os.mkfifo(p), lambda p: p.write_bytes(body))
        stop = threading.Event()
        th = threading.Thread(target=self._flip, args=(good, variants, stop), daemon=True)
        th.start()
        try:
            seen = {}
            for _ in range(80):
                r, calls = self.run_helper("install-file", str(good))
                self.assertIn(r.returncode, (0, 2), r.stderr)
                said = calls[-1] if r.returncode == 0 and calls else "refused"
                seen[said] = seen.get(said, 0) + 1
                if self.calls.exists():
                    self.calls.unlink()
        finally:
            stop.set()
            th.join(5)
        ok = "pacman pkg=14:frame sig=none"
        self.assertEqual(set(seen) - {ok, "refused"}, set(), seen)
        self.assertIn(ok, seen, seen)
        self.assertEqual(list(self.work.iterdir()), [], "no copy is left behind")

    def test_install_file_copies_from_one_open(self):
        """The copy is the checked file, byte for byte, with its time; a link, a FIFO or a folder
        in its place is said in words; without python3 nothing is copied by some other way."""
        write_exec(self.bin / "pacman", self.SEES % self.calls)
        good = self.t / "hello-1.0-1-x86_64.pkg.tar.zst"
        good.write_bytes(bytes.fromhex("28b52ffd") + b"x" * 3_000_000 + b" frame")
        sig = self.t / (good.name + ".sig")
        sig.write_bytes(b"SIGBYTES" + b"s" * 65528)             # exactly the 64 KiB limit
        r, calls = self.run_helper("install-file", str(good))
        self.assertEqual((r.returncode, calls), (0, ["pacman pkg=3000010:frame sig=file:65536:SIGBYTES"]), r.stderr)
        sig.write_bytes(b"s" * 65537)
        r, calls = self.run_helper("install-file", str(good))
        self.assertEqual(r.returncode, 2)
        self.assertIn("not a signature file", r.stderr)
        self.assertIn("too big", r.stderr)
        sig.unlink()
        os.mkfifo(sig)
        r, calls = self.run_helper("install-file", str(good))      # returns at once: it never waits for a writer
        self.assertEqual(r.returncode, 2)
        self.assertIn("it is not a plain file", r.stderr)
        sig.unlink()
        os.symlink(good, sig)
        r, calls = self.run_helper("install-file", str(good))
        self.assertIn("it is a link", r.stderr)
        sig.unlink()
        src = PKG_HELPER.read_text()
        body = src[src.index("  install-file)"):src.index("  update)")]
        self.assertNotIn("cp ", body)                               # nothing is copied by name any more
        self.assertNotIn("stat -c", body)
        self.assertEqual(body.count("copy_checked "), 2)
        self.assertIn("os.O_NOFOLLOW | os.O_NONBLOCK", src)

    def test_unknown_verb(self):
        r, calls = self.run_helper("exec", "sh")
        self.assertEqual((r.returncode, calls), (2, []))


if __name__ == "__main__":
    unittest.main()
