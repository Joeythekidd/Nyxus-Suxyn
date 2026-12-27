"""Ship audit M-13: the fixed-verb root helpers that replaced the polkit actions on
/usr/bin/pacman (com.nyxus.updater.helper) and /usr/bin/firewall-cmd
(com.nyxus.firewall.helper), both auth_admin_keep.

Run:  python3 -I tests/test_m13_helpers.py -v

Every helper is driven as an ORDINARY USER in its test mode (NYXUS_HELPER_TEST_ROOT =
a scratch tree whose pacman / pacman-key / firewall-cmd only RECORD their argv), so
nothing here needs root, pkexec, D-Bus or a password, and nothing outside the scratch
tree is touched. PATH is a sealed, empty folder: a helper that tried to reach a real
system tool by name would fail instead of running it.

What is proven: hostile input (option injection, path traversal, newline / space /
unicode in names, unknown verbs, overlong and too many arguments) is refused with
exit 2 and NOTHING runs; every valid verb produces exactly the expected argv; the
policies name only the helpers, one action per verb, auth_admin, and validate
against the polkit DTD; the test-root override is refused for real root.
"""
import hashlib
import importlib.machinery
import importlib.util
import io
import json
import os
import re
import select
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
import xml.dom.minidom
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parent.parent
UPD = REPO / "libexec" / "nyxus-updater-helper"
FW = REPO / "libexec" / "nyxus-firewall-helper"
UPD_POL = REPO / "polkit" / "actions" / "com.nyxus.updater.policy"
FW_POL = REPO / "polkit" / "actions" / "com.nyxus.firewall.policy"

# A recording stand-in: one JSON line per call (program + argv). For `pacman -U` it
# also records the sha256 of every file it was handed (the private copies), and for
# `pacman -Qdtq` it prints ROOT/orphans. ROOT/fail-<prog> makes it exit 1;
# ROOT/fail-<prog>-<firstarg> only for that first argument.
STUB = r'''#!/usr/bin/python3 -I
import hashlib, json, os, sys
root = {root!r}
prog = os.path.basename(sys.argv[0]); args = sys.argv[1:]
rec = {{"prog": prog, "argv": args}}
if prog == "pacman" and args[:1] == ["-U"]:
    rec["files"] = {{}}
    for a in args[1:]:
        if a.startswith("/"):
            try:
                st = os.lstat(a)
                rec["files"][a] = [hashlib.sha256(open(a, "rb").read()).hexdigest(), oct(st.st_mode & 0o777)]
            except OSError as e:
                rec["files"][a] = ["missing", str(e)]
with open(root + "/calls.log", "a") as f:
    f.write(json.dumps(rec) + "\n")
if prog == "pacman" and args == ["-Qdtq"]:
    try:
        sys.stdout.write(open(root + "/orphans").read())
    except OSError:
        sys.exit(1)
if prog == "gpg" and "--verify" in args:
    # stand-in for gpg --status-fd 1 --verify SIG PKG: the mode file picks what gpg "says"
    mode = open(root + "/gpg-mode").read().strip() if os.path.exists(root + "/gpg-mode") else "full"
    lines = {{"full": ["GOODSIG", "VALIDSIG aa", "TRUST_FULLY 0 pgp"],
             "ultimate": ["GOODSIG", "VALIDSIG aa", "TRUST_ULTIMATE 0 pgp"],
             "undefined": ["GOODSIG", "VALIDSIG aa", "TRUST_UNDEFINED 0 pgp"],
             "marginal": ["GOODSIG", "VALIDSIG aa", "TRUST_MARGINAL 0 pgp"],
             "never": ["GOODSIG", "VALIDSIG aa", "TRUST_NEVER 0 pgp"],
             "novalid": ["GOODSIG", "TRUST_FULLY 0 pgp"],
             "expired": ["EXPKEYSIG k", "VALIDSIG aa", "TRUST_FULLY 0 pgp"],
             "bad": ["BADSIG k"]}}[mode]
    for l in lines:
        print("[GNUPG:] " + l)
    sys.exit(1 if mode == "bad" else 0)
first = args[0] if args else ""
if os.path.exists(root + "/fail-" + prog) or os.path.exists(root + "/fail-" + prog + first.replace("/", "_")):
    sys.exit(1)
sys.exit(0)
'''

PKG_ZST = b"\x28\xb5\x2f\xfd" + b"\x00" * 600
TAR = b"\x00" * 257 + b"ustar" + b"\x00" * 300

# hostile strings for a package / zone / service slot
HOSTILE_NAMES = [
    "", "-", "--", "-x", "--config", "--config=/tmp/x", "--hookdir=/x", "--root=/", "--dbpath=/x",
    "--overwrite=*", "-U", "-Syu", "-dd", "--sysroot=/x", "--noconfirm", "--ignore",
    "../x", "..", ".", "a/b", "/etc/passwd", "./x",
    "a b", "a\tb", "a\nb", "a\rb", "x\n", "\nx",
    "a;id", "$(id)", "`id`", "a|b", "a&b", "a'b", 'a"b', "a>b", "a*", "a?",
    "ñandu", "caf\u00e9", "a\u2028b", "a\u0085b", "\u202ex", "ｆｕｌｌ", "a\u200bb",
    "x" * 129, "x" * 5000, "X" * 10,
]


def mk_stub(root, path):
    p = Path(root + path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(STUB.format(root=root))
    p.chmod(0o755)


class Base(unittest.TestCase):
    HELPER = None

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="m13-")
        self.root = os.path.realpath(self.tmp.name)
        os.chmod(self.root, 0o755)
        self.sealed = os.path.join(self.root, "sealed-path")      # empty: no real tool reachable
        os.mkdir(self.sealed)

    def tearDown(self):
        for dp, dns, _ in os.walk(self.root):
            for d in dns:
                try:
                    os.chmod(os.path.join(dp, d), 0o755)
                except OSError:
                    pass
        self.tmp.cleanup()

    def R(self, path):
        return Path(self.root + path)

    def run_h(self, *args, env_extra=None, timeout=60, prefix=()):
        env = {"PATH": self.sealed, "LANG": "C.UTF-8", "NYXUS_HELPER_TEST_ROOT": self.root}
        if env_extra:
            env.update(env_extra)
        prefix = [shutil.which(prefix[0]) or prefix[0]] + list(prefix[1:]) if prefix else []
        argv = list(prefix) + [sys.executable, "-I", str(self.HELPER)] + list(args)
        return subprocess.run(argv, env=env, capture_output=True, text=True, timeout=timeout)

    def calls(self):
        try:
            return [json.loads(l) for l in self.R("/calls.log").read_text().splitlines()]
        except FileNotFoundError:
            return []

    def argvs(self):
        return [[c["prog"]] + c["argv"] for c in self.calls()]

    def assertRefused(self, *args):
        before = len(self.calls())
        r = self.run_h(*args)
        self.assertEqual(r.returncode, 2, "not refused: %r rc=%d out=%r err=%r" % (args, r.returncode, r.stdout, r.stderr))
        self.assertEqual(len(self.calls()), before, "something RAN for %r: %r" % (args, self.calls()[before:]))
        return r


# ════════════════════════════════════ updater ════════════════════════════════════════
class Updater(Base):
    HELPER = UPD

    def setUp(self):
        super().setUp()
        for prog in ("/usr/bin/pacman", "/usr/bin/pacman-key", "/usr/bin/gpg"):
            mk_stub(self.root, prog)
        self.R("/etc/pacman.d/gnupg").mkdir(parents=True)
        self.R("/var/tmp").mkdir(parents=True)
        self.R("/var/tmp").chmod(0o1777)

    # ── unknown verbs ──
    def test_unknown_verbs_refused(self):
        for v in ("", "check", "UPGRADE", "Upgrade", "upgrade;id", "../upgrade", "-Syu", "--upgrade",
                  "install", "remove", "update", "sync", "upgrade ", " upgrade", "upgrade\n", "remove-orphans\x85",
                  "x" * 5000, "\u0075pgrade\u200b"):
            self.assertRefused(v)
        self.assertRefused()

    # ── upgrade ──
    def test_upgrade_plain(self):
        r = self.run_h("upgrade")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.argvs(), [["pacman", "-Syu", "--needed"]])

    def test_upgrade_noconfirm_ignore(self):
        r = self.run_h("upgrade", "--noconfirm", "--ignore", "qt6-base,quickshell")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.argvs(), [["pacman", "-Syu", "--needed", "--noconfirm", "--ignore", "qt6-base,quickshell"]])

    def test_upgrade_adopt_populates_and_overwrites_fixed_globs(self):
        kr = self.R("/usr/share/pacman/keyrings/nyxus.gpg")
        kr.parent.mkdir(parents=True)
        kr.write_bytes(b"k")
        r = self.run_h("upgrade", "--noconfirm", "--adopt", "nyxus-shell", "--adopt", "nyxus-tools", "--adopt", "nyxus-shell")
        self.assertEqual(r.returncode, 0, r.stderr)
        a = self.argvs()
        self.assertEqual(a[0], ["pacman-key", "--populate", "nyxus"])
        up = a[1]
        self.assertEqual(up[:4], ["pacman", "-Syu", "--needed", "--noconfirm"])
        self.assertEqual(up[-2:], ["nyxus-shell", "nyxus-tools"])
        globs = [up[i + 1] for i, x in enumerate(up) if x == "--overwrite"]
        # the helper's globs = bin/nyxus-update ADOPT_GLOBS (kept in step)
        upd_src = (REPO / "bin" / "nyxus-update").read_text()
        block = re.search(r"ADOPT_GLOBS=\((.*?)\n\)", upd_src, re.S).group(1)
        self.assertEqual(globs, re.findall(r"'([^']+)'", block))
        self.assertEqual(len(a), 2)

    def test_upgrade_without_keyring_skips_populate(self):
        r = self.run_h("upgrade", "--adopt", "nyxus-apps")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual([x[0] for x in self.argvs()], ["pacman"])

    def test_upgrade_passes_pacman_exit(self):
        self.R("/fail-pacman").write_text("")
        r = self.run_h("upgrade")
        self.assertEqual(r.returncode, 1)

    # ── old-ISO keyrings (T-0008) ──
    def pgp_pacman(self, fails=1, msg="error: python-foo: signature from \"Some Packager <p@archlinux.org>\" is unknown trust\n"
                                     "error: failed to commit transaction (invalid or corrupted package (PGP signature))\n"):
        """the recording pacman, but its first `fails` -Syu runs end the way an old keyring makes them end"""
        self.stub_before_exit("if prog == 'pacman' and args[:1] == ['-Syu']:\n"
                              "    n = sum(1 for l in open(root + '/calls.log') if '\"-Syu\"' in l)\n"
                              "    if n <= %d:\n        sys.stderr.write(%r)\n        sys.exit(1)\n" % (fails, msg))

    def stub_before_exit(self, code):
        """put extra stand-in behaviour in front of the recording pacman's own exit lines"""
        p = self.R("/usr/bin/pacman")
        t = p.read_text()
        assert t.count("\nfirst = args[0]") == 1
        p.write_text(t.replace("\nfirst = args[0]", "\n" + code + "first = args[0]"))

    def test_upgrade_refresh_keyrings_then_full_upgrade(self):
        kr = self.R("/usr/share/pacman/keyrings/nyxus.gpg")
        kr.parent.mkdir(parents=True)
        kr.write_bytes(b"k")
        r = self.run_h("upgrade", "--noconfirm", "--refresh-keyrings")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.argvs(), [["pacman-key", "--populate", "archlinux"], ["pacman-key", "--populate", "nyxus"],
                                        ["pacman", "-Q", "nyxus-keyring"],
                                        ["pacman", "-Sy", "--needed", "--noconfirm", "archlinux-keyring", "nyxus-keyring"],
                                        ["pacman", "-Syu", "--needed", "--noconfirm"]])

    def test_upgrade_refresh_keyrings_without_nyxus_keyring_package(self):
        self.R("/fail-pacman-Q").write_text("")                      # pacman -Q nyxus-keyring: not installed
        r = self.run_h("upgrade", "--refresh-keyrings")
        self.assertEqual(r.returncode, 0, r.stderr)
        a = self.argvs()
        self.assertEqual(a[-2:], [["pacman", "-Sy", "--needed", "archlinux-keyring"], ["pacman", "-Syu", "--needed"]])
        self.assertNotIn(["pacman-key", "--populate", "nyxus"], a)      # no nyxus keyring file on this tree

    def test_upgrade_sync_never_stands_alone(self):
        # the keyring step failing must not leave the database synced without the upgrade
        self.R("/fail-pacman-Sy").write_text("")
        r = self.run_h("upgrade", "--refresh-keyrings")
        a = self.argvs()
        self.assertEqual(a[-1], ["pacman", "-Syu", "--needed"], a)
        self.assertEqual(r.returncode, 0, "the full upgrade worked, so the run did: %r" % r.stderr)
        self.assertIn("the keyring step had exited 1", self.R("/var/log/nyxus/updater-helper.log").read_text())

    def test_upgrade_old_keyring_trouble_refreshes_once_and_upgrades_again(self):
        self.pgp_pacman(fails=1)
        r = self.run_h("upgrade", "--noconfirm")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("unknown trust", r.stderr, "pacman's own message reached the caller")
        self.assertIn("refreshing them, then upgrading again", r.stderr)
        self.assertEqual(self.argvs(), [["pacman", "-Syu", "--needed", "--noconfirm"],
                                        ["pacman-key", "--populate", "archlinux"], ["pacman", "-Q", "nyxus-keyring"],
                                        ["pacman", "-Sy", "--needed", "--noconfirm", "archlinux-keyring", "nyxus-keyring"],
                                        ["pacman", "-Syu", "--needed", "--noconfirm"]])

    def test_upgrade_keyring_trouble_twice_gives_up_after_one_refresh(self):
        self.pgp_pacman(fails=5)
        r = self.run_h("upgrade")
        self.assertEqual(r.returncode, 1)
        self.assertEqual([x[:2] for x in self.argvs()].count(["pacman", "-Syu"]), 2, self.argvs())
        self.assertEqual([x[:2] for x in self.argvs()].count(["pacman", "-Sy"]), 1, self.argvs())

    def test_upgrade_other_failure_is_not_retried(self):
        self.pgp_pacman(fails=1, msg="error: failed to commit transaction (conflicting files)\n")
        r = self.run_h("upgrade")
        self.assertEqual(r.returncode, 1)
        self.assertEqual(self.argvs(), [["pacman", "-Syu", "--needed"]])

    def test_upgrade_question_without_newline_reaches_the_caller(self):
        # an interactive pacman asks on stderr with no newline; it must not wait in a line buffer
        self.stub_before_exit("if prog == 'pacman' and args[:1] == ['-Syu']:\n"
                              "    sys.stderr.write(':: Proceed with installation? [Y/n] '); sys.stderr.flush()\n"
                              "    sys.exit(0 if sys.stdin.readline().strip() in ('', 'y', 'Y') else 1)\n")
        env = {"PATH": self.sealed, "LANG": "C.UTF-8", "NYXUS_HELPER_TEST_ROOT": self.root}
        pr = subprocess.Popen([sys.executable, "-I", str(self.HELPER), "upgrade"], env=env, stdin=subprocess.PIPE,
                              stderr=subprocess.PIPE, stdout=subprocess.DEVNULL)
        want, got, fd = b":: Proceed with installation? [Y/n] ", b"", pr.stderr.fileno()
        try:
            deadline = time.monotonic() + 10                # the prompt must come while pacman WAITS for the answer
            while not got.endswith(want) and time.monotonic() < deadline:
                if select.select([fd], [], [], 0.2)[0]:
                    chunk = os.read(fd, 4096)
                    if not chunk:
                        break
                    got += chunk
            self.assertTrue(got.endswith(want), "the question did not reach the caller before the answer: %r" % got)
            pr.stdin.write(b"y\n"); pr.stdin.close()
            pr.stderr.read()
            self.assertEqual(pr.wait(timeout=30), 0)
        finally:
            if pr.poll() is None:
                pr.kill(); pr.wait()

    def test_upgrade_option_injection_refused(self):
        for bad in (["--config", "/tmp/evil.conf"], ["--config=/tmp/evil.conf"], ["--hookdir", "/tmp/h"],
                    ["--root", "/"], ["--dbpath", "/tmp"], ["--sysroot", "/tmp"], ["-U", "/tmp/x.pkg.tar.zst"],
                    ["--overwrite", "*"], ["--overwrite=/etc/*"], ["--asdeps"], ["-dd"], ["--gpgdir", "/tmp"],
                    ["--noconfirm", "--noconfirm"], ["--ignore", "a", "--ignore", "b"], ["--ignore"],
                    ["--adopt"], ["--adopt", "linux"], ["--adopt", "nyxus-shell --config /x"], ["--adopt", "../nyxus-shell"],
                    ["--adopt", "nyxus-evil"], ["nyxus-shell"], ["--", "x"], ["--ignore=a"], ["--NOCONFIRM"],
                    ["--refresh-keyrings", "--refresh-keyrings"], ["--refresh-keyrings=yes"], ["--refresh-keyring"]):
            self.assertRefused("upgrade", *bad)

    def test_upgrade_ignore_hostile_refused(self):
        for bad in HOSTILE_NAMES:
            if bad == "X" * 10:
                self.assertRefused("upgrade", "--ignore", bad)       # upper case is not a package name
                continue
            self.assertRefused("upgrade", "--ignore", bad)
            self.assertRefused("upgrade", "--ignore", "ok," + bad)
        self.assertRefused("upgrade", "--ignore", ",".join(["a%d" % i for i in range(65)]))
        self.assertRefused("upgrade", "--ignore", "a,,b")
        self.assertRefused("upgrade", "--ignore", "a,")

    # ── remove-orphans ──
    def test_remove_orphans_valid(self):
        self.R("/orphans").write_text("libfoo\npython-bar\nlib32-baz\n")
        r = self.run_h("remove-orphans", "libfoo", "lib32-baz", "libfoo")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.argvs(), [["pacman", "-Qdtq"], ["pacman", "-Rns", "--noconfirm", "--", "libfoo", "lib32-baz"]])

    def test_remove_orphans_refuses_package_in_use(self):
        self.R("/orphans").write_text("libfoo\n")
        r = self.run_h("remove-orphans", "libfoo", "linux")
        self.assertEqual(r.returncode, 2)
        self.assertIn("not an unused package", r.stderr)
        self.assertEqual(self.argvs(), [["pacman", "-Qdtq"]])          # only the read-only list ran

    def test_remove_orphans_none_left(self):
        r = self.run_h("remove-orphans", "libfoo")                       # -Qdtq exits 1: no orphans
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.argvs(), [["pacman", "-Qdtq"]])

    def test_remove_orphans_hostile_refused(self):
        self.R("/orphans").write_text("libfoo\n")
        self.assertRefused("remove-orphans")
        for bad in HOSTILE_NAMES:
            self.assertRefused("remove-orphans", bad)
            self.assertRefused("remove-orphans", "libfoo", bad)
        self.assertRefused("remove-orphans", *["p%d" % i for i in range(501)])

    # ── install-bundle ──
    def bundle(self, name="nyxus-shell-1.0-1-any.pkg.tar.zst", data=PKG_ZST, sig=True, sub="bundle"):
        d = self.R("/srv/u/" + sub)
        d.mkdir(parents=True, exist_ok=True)
        f = d / name
        f.write_bytes(data)
        if sig:
            (d / (name + ".sig")).write_bytes(b"SIG" + name.encode())
        return str(f)

    def test_install_bundle_valid_copies_with_sig(self):
        f1 = self.bundle()
        f2 = self.bundle("pango-1:1.54.0-1-x86_64.pkg.tar.xz", TAR)
        r = self.run_h("install-bundle", "--noconfirm", f1, f2)
        self.assertEqual(r.returncode, 0, r.stderr)
        (c,) = [x for x in self.calls() if x["prog"] == "pacman"]
        self.assertEqual(c["argv"][:2], ["-U", "--noconfirm"])
        copies = c["argv"][2:]
        self.assertEqual(len(copies), 2)
        for cp, orig in zip(copies, (f1, f2)):
            self.assertTrue(cp.startswith(self.root + "/var/tmp/nyxus-bundle-"), cp)
            self.assertNotEqual(cp, orig)
            self.assertTrue(cp.endswith(os.path.basename(orig)))
            self.assertEqual(c["files"][cp][0], hashlib.sha256(Path(orig).read_bytes()).hexdigest())
            self.assertEqual(c["files"][cp][1], "0o600")
        # the .sig went into the private folder next to its package (pacman looks for FILE.sig)
        self.assertEqual(sorted(os.listdir(self.R("/var/tmp"))), [], "private copies were not cleaned up")
        log = self.R("/var/log/nyxus/updater-helper.log").read_text()
        self.assertIn("install-bundle exit 0 (2 files)", log)

    def test_install_bundle_sig_travels(self):
        # pacman stand-in that checks FILE.sig beside each copy
        f = self.bundle()
        p = self.R("/usr/bin/pacman")
        p.write_text("#!/usr/bin/python3 -I\nimport os, sys\nfor a in sys.argv[1:]:\n"
                     "    if a.startswith('/') and os.path.isfile(a + '.sig'):\n"
                     "        open(%r, 'a').write('SIG ' + open(a + '.sig').read() + '\\n')\n" % (self.root + "/sigs.log"))
        r = self.run_h("install-bundle", f)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.R("/sigs.log").read_text().strip(), "SIG SIGnyxus-shell-1.0-1-any.pkg.tar.zst")

    def test_install_bundle_unsigned_refused(self):
        # HF3: a package file with no detached .sig beside it is refused, nothing runs
        f = self.bundle(sig=False)
        r = self.assertRefused("install-bundle", f)
        self.assertIn("no detached signature", r.stderr + r.stdout)
        ok = self.bundle("b-1-1-any.pkg.tar.zst")
        self.assertRefused("install-bundle", ok, f)          # one unsigned file spoils the run
        self.assertEqual(os.listdir(self.R("/var/tmp")), [], "a refused run left a private copy behind")

    def test_install_bundle_verifies_every_sig_with_gpg_status(self):
        f1 = self.bundle()
        f2 = self.bundle("b-1-1-any.pkg.tar.zst")
        r = self.run_h("install-bundle", f1, f2)
        self.assertEqual(r.returncode, 0, r.stderr)
        argvs = self.argvs()
        verifies = [a for a in argvs if a[0] == "gpg"]
        self.assertEqual(len(verifies), 2)
        for v in verifies:
            # pacman's OWN keyring, status output, detached sig then the private copy
            self.assertEqual(v[1:3], ["--homedir", self.root + "/etc/pacman.d/gnupg"])
            self.assertIn("--status-fd", v)
            i = v.index("--verify")
            self.assertTrue(v[i + 1].endswith(".sig") and v[i + 2] == v[i + 1][:-4], v)
            self.assertTrue(v[i + 2].startswith(self.root + "/var/tmp/nyxus-bundle-"), v)
        # every signature check ran BEFORE pacman -U
        self.assertEqual([a[0] for a in argvs], ["gpg", "gpg", "pacman"])

    def test_install_bundle_trust_levels(self):
        # HF7: a good signature by a key that is NOT fully/ultimately trusted is refused, nothing installed
        for mode, accepted in (("full", True), ("ultimate", True), ("undefined", False), ("marginal", False),
                               ("never", False), ("novalid", False), ("expired", False), ("bad", False)):
            self.R("/gpg-mode").write_text(mode)
            if self.R("/calls.log").exists():
                self.R("/calls.log").unlink()
            f = self.bundle()
            r = self.run_h("install-bundle", f)
            ran = "pacman" in [a[0] for a in self.argvs()]
            if accepted:
                self.assertEqual((r.returncode, ran), (0, True), mode + r.stderr)
            else:
                self.assertEqual(r.returncode, 2, mode + r.stdout + r.stderr)
                self.assertFalse(ran, "pacman -U ran for a %s signature" % mode)
                self.assertIn("not good and trusted", r.stdout + r.stderr)
            self.assertEqual(os.listdir(self.R("/var/tmp")), [], "private copies left behind (%s)" % mode)

    def test_install_bundle_armored_sig_refused(self):
        f = self.bundle()
        Path(f + ".sig").write_bytes(b"-----BEGIN PGP SIGNATURE-----\n\nxx\n-----END PGP SIGNATURE-----\n")
        r = self.run_h("install-bundle", f)
        self.assertEqual(r.returncode, 2)
        self.assertIn("armored", r.stdout + r.stderr)
        self.assertNotIn("pacman", [a[0] for a in self.argvs()])

    def test_install_bundle_second_file_untrusted_installs_nothing(self):
        f1 = self.bundle()
        f2 = self.bundle("b-1-1-any.pkg.tar.zst")
        # the stub reads one mode for all: use "undefined" and check the first file's pass does not leak through
        self.R("/gpg-mode").write_text("undefined")
        r = self.run_h("install-bundle", f1, f2)
        self.assertEqual(r.returncode, 2)
        self.assertNotIn("pacman", [a[0] for a in self.argvs()])

    def test_install_bundle_missing_gpg(self):
        f = self.bundle()
        os.unlink(self.R("/usr/bin/gpg"))
        r = self.run_h("install-bundle", f)
        self.assertEqual(r.returncode, 3, r.stderr)
        self.assertEqual(self.calls(), [])

    def test_install_bundle_no_noconfirm(self):
        f = self.bundle()
        r = self.run_h("install-bundle", f)
        self.assertEqual(r.returncode, 0, r.stderr)
        pc = [x for x in self.calls() if x["prog"] == "pacman"][0]
        self.assertEqual(pc["argv"][0], "-U")
        self.assertNotIn("--noconfirm", pc["argv"])

    def test_install_bundle_hostile_paths_refused(self):
        good = self.bundle()
        d = os.path.dirname(good)
        bads = ["relative.pkg.tar.zst", "./x.pkg.tar.zst", d + "/../bundle/" + os.path.basename(good),
                d + "/./" + os.path.basename(good), d + "//" + os.path.basename(good),
                "/etc/passwd", "/etc/shadow", d, d + "/x.pkg.tar.zst.sig", d + "/x.tar.zst", d + "/x.pkg.tar.zst\n",
                d + "/x\n.pkg.tar.zst", d + "/caf\u00e9.pkg.tar.zst", d + "/a;b.pkg.tar.zst", d + "/$(id).pkg.tar.zst",
                "--config", "--config=/x", "-U", "/" + "x" * 4100 + ".pkg.tar.zst", ""]
        for b in bads:
            self.assertRefused("install-bundle", b)
            self.assertRefused("install-bundle", good, b)
        self.assertRefused("install-bundle")
        self.assertRefused("install-bundle", "--noconfirm")
        self.assertRefused("install-bundle", good, good)
        self.assertRefused("install-bundle", good, "--noconfirm")
        self.assertRefused("install-bundle", *[good] * 301)

    def test_install_bundle_links_fifo_text_refused(self):
        good = self.bundle()
        d = Path(os.path.dirname(good))
        (d / "link.pkg.tar.zst").symlink_to(good)
        os.mkfifo(d / "fifo.pkg.tar.zst")
        (d / "text.pkg.tar.zst").write_text("#!/bin/sh\nid\n")
        (d / "dir.pkg.tar.zst").mkdir()
        real = self.R("/srv/u/realdir")
        real.mkdir()
        (real / "a.pkg.tar.zst").write_bytes(PKG_ZST)
        (self.R("/srv/u/linkdir")).symlink_to(real)
        (d / "zero.pkg.tar.zst").symlink_to("/dev/zero")
        (d / "sigfifo.pkg.tar.zst").write_bytes(PKG_ZST)
        os.mkfifo(d / "sigfifo.pkg.tar.zst.sig")
        (d / "siglink.pkg.tar.zst").write_bytes(PKG_ZST)
        (d / "siglink.pkg.tar.zst.sig").symlink_to("/etc/hostname")
        for name in ("link", "fifo", "text", "dir", "zero", "sigfifo", "siglink", "missing"):
            r = self.assertRefused("install-bundle", str(d / (name + ".pkg.tar.zst")))
            self.assertIn("nothing was installed" if name not in ("missing",) else "", r.stderr)
        self.assertRefused("install-bundle", str(self.R("/srv/u/linkdir/a.pkg.tar.zst")))
        self.assertEqual(os.listdir(self.R("/var/tmp")), [], "a refused run left a private copy behind")

    def test_install_bundle_unreadable_refused(self):
        good = self.bundle()
        os.chmod(good, 0)
        if os.access(good, os.R_OK):
            self.skipTest("running with CAP_DAC_OVERRIDE")
        self.assertRefused("install-bundle", good)

    # ── the environment never reaches pacman ──
    def test_env_is_minimal(self):
        p = self.R("/usr/bin/pacman")
        p.write_text("#!/usr/bin/python3 -I\nimport json, os\nopen(%r, 'w').write(json.dumps(dict(os.environ)))\n"
                     % (self.root + "/env.json"))
        r = self.run_h("upgrade", env_extra={"PACMAN": "/x", "LD_PRELOAD": "/x.so", "GNUPGHOME": "/x",
                                              "LANG": "de_DE.UTF-8", "TERM": "xterm;id", "http_proxy": "http://x"})
        self.assertEqual(r.returncode, 0, r.stderr)
        env = json.loads(self.R("/env.json").read_text())
        env.pop("LC_CTYPE", None)       # set by the python stand-in itself (PEP 538 locale coercion)
        self.assertEqual(sorted(env), ["LANG", "PATH"])
        self.assertEqual(env["PATH"], self.root + "/usr/bin")      # sealed: the stand-ins only

    def test_missing_pacman(self):
        self.R("/usr/bin/pacman").unlink()
        r = self.run_h("upgrade")
        self.assertEqual(r.returncode, 3)


# ════════════════════════════════════ firewall ═══════════════════════════════════════
class Firewall(Base):
    HELPER = FW

    def setUp(self):
        super().setUp()
        mk_stub(self.root, "/usr/bin/firewall-cmd")
        for z in ("/usr/lib/firewalld/zones/public.xml", "/usr/lib/firewalld/zones/home.xml",
                  "/etc/firewalld/zones/nyxus-home.xml"):
            self.R(z).parent.mkdir(parents=True, exist_ok=True)
            self.R(z).write_text("<zone/>")
        for s in ("/usr/lib/firewalld/services/ssh.xml", "/usr/lib/firewalld/services/RH-Satellite-6.xml",
                  "/etc/firewalld/services/nyxus-nearby.xml"):
            self.R(s).parent.mkdir(parents=True, exist_ok=True)
            self.R(s).write_text("<service/>")

    def test_valid_verbs_exact_argv(self):
        cases = [
            (("add-service", "public", "ssh"), "--add-service=ssh", "public"),
            (("add-service", "nyxus-home", "nyxus-nearby"), "--add-service=nyxus-nearby", "nyxus-home"),
            (("add-service", "home", "RH-Satellite-6"), "--add-service=RH-Satellite-6", "home"),
            (("remove-service", "public", "ssh"), "--remove-service=ssh", "public"),
            (("remove-service", "public", "gone-service"), "--remove-service=gone-service", "public"),
            (("add-port", "public", "8080/tcp"), "--add-port=8080/tcp", "public"),
            (("add-port", "home", "6000-6010/udp"), "--add-port=6000-6010/udp", "home"),
            (("add-port", "home", "1/sctp"), "--add-port=1/sctp", "home"),
            (("add-port", "home", "65535/dccp"), "--add-port=65535/dccp", "home"),
            (("remove-port", "nyxus-home", "53317/tcp"), "--remove-port=53317/tcp", "nyxus-home"),
        ]
        for args, flag, zone in cases:
            self.R("/calls.log").unlink(missing_ok=True)
            r = self.run_h(*args)
            self.assertEqual(r.returncode, 0, (args, r.stderr))
            self.assertEqual(self.argvs(), [["firewall-cmd", "--permanent", "--zone=" + zone, flag],
                                            ["firewall-cmd", "--reload"]], args)

    def test_change_failure_passes_exit_and_skips_reload(self):
        self.R("/fail-firewall-cmd--permanent").write_text("")
        r = self.run_h("add-service", "public", "ssh")
        self.assertEqual(r.returncode, 1)
        self.assertEqual(len(self.calls()), 1)

    def test_reload_failure_is_5(self):
        self.R("/fail-firewall-cmd--reload").write_text("")
        r = self.run_h("add-port", "public", "8080/tcp")
        self.assertEqual(r.returncode, 5)
        self.assertIn("saved, but", r.stderr)

    def test_unknown_verbs_and_arg_counts(self):
        for v in ("", "reload", "--reload", "add-rich-rule", "add-masquerade", "set-default-zone",
                  "direct", "--direct", "add-forward-port", "new-zone-from-file", "ADD-SERVICE", "add-service;id",
                  "add-service\n", "x" * 5000, "add\u2010service"):
            self.assertRefused(v, "public", "ssh")
        self.assertRefused()
        self.assertRefused("add-service")
        self.assertRefused("add-service", "public")
        self.assertRefused("add-service", "public", "ssh", "extra")
        self.assertRefused("add-service", "public", "ssh", "--permanent")

    def test_hostile_zone_refused(self):
        for bad in HOSTILE_NAMES + ["nope", "drop/../public", "public.xml", "x" * 33, "--zone=public",
                                    "--permanent", "-public"]:
            if bad == "X" * 10:
                continue
            self.assertRefused("add-service", bad, "ssh")
            self.assertRefused("add-port", bad, "80/tcp")

    def test_zone_must_be_plain_file(self):
        z = self.R("/etc/firewalld/zones/evil.xml")
        z.symlink_to(self.R("/usr/lib/firewalld/zones/public.xml"))
        self.assertRefused("add-service", "evil", "ssh")
        self.R("/etc/firewalld/zones/adir.xml").mkdir()
        self.assertRefused("add-service", "adir", "ssh")

    def test_hostile_service_refused(self):
        for bad in HOSTILE_NAMES + ["ssh.xml/../ssh", "x" * 65, "-ssh", "ssh,http", "ssh=1"]:
            if bad == "X" * 10:
                continue
            self.assertRefused("add-service", "public", bad)
            self.assertRefused("remove-service", "public", bad)
        self.assertRefused("add-service", "public", "notinstalled")    # add: must be a known service

    def test_hostile_port_refused(self):
        for bad in ["0/tcp", "65536/tcp", "99999/udp", "10-5/tcp", "80", "80/", "/tcp", "80/TCP", "80/icmp",
                    "80/tcp/udp", "80-/tcp", "-80/tcp", "80 /tcp", "80/tcp\n", "８０/tcp", "0x50/tcp", "1e3/tcp",
                    "80;id/tcp", "123456/tcp", "--add-port=80/tcp", "80/tcp --x", ""] + HOSTILE_NAMES:
            self.assertRefused("add-port", "public", bad)
            self.assertRefused("remove-port", "public", bad)

    def test_env_is_minimal(self):
        p = self.R("/usr/bin/firewall-cmd")
        p.write_text("#!/usr/bin/python3 -I\nimport json, os\nopen(%r, 'a').write(json.dumps(dict(os.environ)) + '\\n')\n"
                     % (self.root + "/env.json"))
        r = self.run_h("add-service", "public", "ssh", env_extra={"LD_PRELOAD": "/x.so", "FIREWALLD_X": "1"})
        self.assertEqual(r.returncode, 0, r.stderr)
        for line in self.R("/env.json").read_text().splitlines():
            env = json.loads(line)
            env.pop("LC_CTYPE", None)   # set by the python stand-in itself (PEP 538 locale coercion)
            self.assertEqual(sorted(env), ["LC_ALL", "PATH"])


# ════════════════════════════════════ fake root ══════════════════════════════════════
class FakeRoot(Base):
    """euid 0 in a user namespace (unshare -r): the verbs still behave, refusals hold"""
    HELPER = UPD

    def setUp(self):
        super().setUp()
        if subprocess.run(["unshare", "-r", "true"], capture_output=True).returncode != 0:
            self.skipTest("user namespaces unavailable")
        mk_stub(self.root, "/usr/bin/pacman")
        mk_stub(self.root, "/usr/bin/firewall-cmd")
        self.R("/usr/lib/firewalld/zones").mkdir(parents=True)
        self.R("/usr/lib/firewalld/zones/public.xml").write_text("<zone/>")
        self.R("/var/tmp").mkdir(parents=True)

    def test_fake_root(self):
        r = self.run_h("upgrade", "--noconfirm", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 0, r.stderr)
        r = self.run_h("upgrade", "--config", "/x", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 2)
        self.HELPER = FW
        r = self.run_h("add-port", "public", "80/tcp", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 0, r.stderr)
        r = self.run_h("add-port", "public", "80/tcp;id", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.argvs(), [["pacman", "-Syu", "--needed", "--noconfirm"],
                                        ["firewall-cmd", "--permanent", "--zone=public", "--add-port=80/tcp"],
                                        ["firewall-cmd", "--reload"]])


class RealRootRefusesTestRoot(unittest.TestCase):
    def load(self, path, uid_map):
        real_open = open

        def fake_open(p, *a, **k):
            if p == "/proc/self/uid_map":
                return io.StringIO(uid_map)
            return real_open(p, *a, **k)
        ldr = importlib.machinery.SourceFileLoader("h_%d" % id(self), str(path))
        spec = importlib.util.spec_from_loader(ldr.name, ldr)
        mod = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, {"NYXUS_HELPER_TEST_ROOT": os.path.realpath(tempfile.gettempdir())}), \
                mock.patch("os.geteuid", return_value=0), \
                mock.patch("builtins.open", fake_open):
            ldr.exec_module(mod)
        return mod

    def test_refused_for_real_root(self):
        for helper in (UPD, FW):
            with redirect_stderr(io.StringIO()) as err:
                with self.assertRaises(SystemExit) as cm:
                    self.load(helper, "         0          0 4294967295\n")
            self.assertEqual(cm.exception.code, 2, helper)
            self.assertIn("refused for real root", err.getvalue())

    def test_allowed_for_fake_root(self):
        for helper in (UPD, FW):
            mod = self.load(helper, "         0       1000          1\n")
            self.assertTrue(mod.ROOT)


# ════════════════════ welcome + account helpers (M-13 HF5) ════════════════════════
class WelcomeAccount(Base):
    """nyxus-welcome-helper set-password and nyxus-account-helper add-group/remove-group, run as an ordinary
    user against a fake account database. The ONLY changes to the real files in the test copies: the
    `must be root` check is dropped and /etc/shells points at the scratch root. id / getent / chpasswd /
    gpasswd / chsh / chfn / passwd are recording stand-ins on a sealed PATH."""
    WEL = REPO / "libexec" / "nyxus-welcome-helper"
    ACC = REPO / "libexec" / "nyxus-account-helper"

    def setUp(self):
        super().setUp()
        b = Path(self.root, "bin"); b.mkdir()
        for tool in ("grep", "cut", "date", "mkdir", "tr", "cat", "sed", "env"):
            os.symlink(shutil.which(tool), b / tool)
        for prog in ("chpasswd", "gpasswd", "chsh", "chfn", "passwd", "usermod", "timedatectl"):
            body = '#!/bin/bash\nprintf "%s" "' + prog + '" >>"$ROOT/calls"\nfor a in "$@"; do printf " [%s]" "$a" >>"$ROOT/calls"; done\n'
            if prog == "chpasswd":
                body += 'printf " <<" >>"$ROOT/calls"; cat >>"$ROOT/calls"\n'
            body += 'printf "\\n" >>"$ROOT/calls"\n'
            (b / prog).write_text(body)
        (b / "id").write_text('#!/bin/bash\n[ "$1" = -u ] && shift; [ "$1" = -- ] && shift\n'
                              'awk -v u="$1" \'$1==u {print $2; f=1} END {exit !f}\' "$ROOT/db" 2>/dev/null || exit 1\n')
        (b / "getent").write_text('#!/bin/bash\nk=$1; shift; [ "$1" = -- ] && shift\n'
                                  'if [ "$k" = passwd ]; then awk -v u="$1" \'$1==u {print $1":x:"$2":"$2"::/home/"$1":"$3}\' "$ROOT/db"\n'
                                  'else grep -qx "$1" "$ROOT/groups" && echo "$1:x:5:"; fi\n')
        for f in b.iterdir():
            if not f.is_symlink():
                f.chmod(0o755)
        for tool in ("awk",):
            os.symlink(shutil.which(tool), b / tool)
        Path(self.root, "shells").write_text("/bin/bash\n/bin/zsh\n")
        Path(self.root, "db").write_text("root 0 /bin/bash\nbin 1 /usr/bin/nologin\ndaemon 2 /usr/bin/nologin\nsvc 999 /bin/bash\n"
                                         "joe 1000 /bin/bash\nkid 1001 /bin/zsh\nghost 1002 /usr/bin/nologin\nnobody 65534 /bin/bash\n")
        Path(self.root, "groups").write_text("audio\nvideo\nusers\nwheel\nroot\ndisk\nempower\nsudo\nshadow\ndocker\nadm\nlp\nstorage\n")
        for name, src in (("wel", self.WEL), ("acc", self.ACC)):
            t = Path(self.root, name)
            txt = src.read_text().replace("/etc/shells", self.root + "/shells")
            txt = re.sub(r'^\[\[ "\$EUID" -eq 0 \]\].*$', ":", txt, flags=re.M)
            txt = txt.replace("LOG=/var/log/nyxus/account.log", "LOG=" + self.root + "/account.log")
            t.write_text(txt)

    def run_(self, which, *args, stdin=""):
        env = {"PATH": self.root + "/bin", "LANG": "C.UTF-8", "ROOT": self.root}
        return subprocess.run(["/bin/bash", self.root + "/" + which] + list(args), env=env, input=stdin,
                              capture_output=True, text=True, timeout=30)

    def calls_(self):
        try:
            return Path(self.root, "calls").read_text().splitlines()
        except FileNotFoundError:
            return []

    # ── welcome set-password ──
    def test_set_password_ordinary_user_stdin(self):
        r = self.run_("wel", "set-password", "joe", stdin="hunter2hunter2\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls_(), ["chpasswd <<joe:hunter2hunter2", ""])

    def test_set_password_refuses_root_and_system_users(self):
        for u in ("root", "bin", "daemon", "svc", "nobody", "ghost", "nosuchuser", "-x", "joe;id", "Joe", ""):
            r = self.run_("wel", "set-password", u, stdin="hunter2hunter2\n")
            self.assertEqual(r.returncode, 2, "accepted %r: %s" % (u, r.stderr))
        self.assertEqual(self.calls_(), [], "chpasswd ran for a refused user")

    def test_set_password_never_takes_the_password_as_an_argument(self):
        r = self.run_("wel", "set-password", "joe", "hunter2hunter2", stdin="")
        self.assertEqual(r.returncode, 2)
        self.assertIn("stdin", r.stderr)
        r = self.run_("wel", "set-password", "root", "hunter2hunter2", stdin="")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.calls_(), [])

    def test_set_password_weak_or_odd_refused(self):
        for pw in ("", "short", "x" * 300, "bad\x01pass1234"):
            r = self.run_("wel", "set-password", "joe", stdin=pw + "\n")
            self.assertEqual(r.returncode, 2, repr(pw))
        self.assertEqual(self.calls_(), [])

    def test_set_gecos_refuses_system_users(self):
        self.assertEqual(self.run_("wel", "set-gecos", "root", "x").returncode, 2)
        self.assertEqual(self.run_("wel", "set-gecos", "daemon", "x").returncode, 2)
        self.assertEqual(self.calls_(), [])
        self.assertEqual(self.run_("wel", "set-gecos", "joe", "Joe B").returncode, 0)

    # ── account add-group / remove-group ──
    def test_add_group_allow_list(self):
        for g in ("audio", "video", "users", "lp", "storage"):
            r = self.run_("acc", "add-group", "joe", g)
            self.assertEqual(r.returncode, 0, g + r.stderr)
        self.assertEqual(self.calls_()[0], "gpasswd [-a] [joe] [audio]")

    def test_add_group_refuses_privileged_groups(self):
        self.calls_()
        for g in ("empower", "wheel", "sudo", "root", "disk", "shadow", "docker", "adm", "nosuchgroup", "-a", "audio,wheel", "x y"):
            for act in ("add-group", "remove-group"):
                r = self.run_("acc", act, "joe", g)
                self.assertEqual(r.returncode, 2, "%s accepted %r" % (act, g))
        self.assertEqual(self.calls_(), [], "gpasswd ran for a refused group")

    def test_account_helper_refuses_root_and_system_users(self):
        for u in ("root", "bin", "svc", "nobody"):
            for args in (("add-group", u, "audio"), ("lock", u), ("set-shell", u, "/bin/bash")):
                r = self.run_("acc", *args)
                self.assertEqual(r.returncode, 2, "accepted %r" % (args,))
        self.assertEqual(self.calls_(), [])
        self.assertEqual(self.run_("acc", "lock", "kid").returncode, 0)


# ════════════════════════════════════ policies ═══════════════════════════════════════
class Policies(unittest.TestCase):
    def actions(self, path):
        doc = xml.dom.minidom.parse(str(path))
        out = {}
        for a in doc.getElementsByTagName("action"):
            ann = {x.getAttribute("key"): x.firstChild.data for x in a.getElementsByTagName("annotate")}
            d = a.getElementsByTagName("defaults")[0]
            dflt = {t: d.getElementsByTagName(t)[0].firstChild.data for t in ("allow_any", "allow_inactive", "allow_active")}
            out[a.getAttribute("id")] = (ann, dflt)
        return out

    def check(self, path, helper, verbs, prefix):
        acts = self.actions(path)
        self.assertEqual(sorted(acts), sorted(prefix + v for v in verbs))
        for aid, (ann, dflt) in acts.items():
            self.assertEqual(ann["org.freedesktop.policykit.exec.path"], helper, aid)
            self.assertEqual(ann["org.freedesktop.policykit.exec.argv1"], aid[len(prefix):], aid)
            self.assertEqual(set(dflt.values()), {"auth_admin"}, aid)
        if shutil.which("xmllint") and os.path.exists("/usr/share/polkit-1/policyconfig-1.dtd"):
            r = subprocess.run(["xmllint", "--nonet", "--noout", "--dtdvalid", "/usr/share/polkit-1/policyconfig-1.dtd", str(path)],
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
        for comment in re.findall(r"<!--(.*?)-->", path.read_text(), re.S):
            self.assertNotIn("--", comment)

    def test_updater_policy(self):
        self.check(UPD_POL, "/usr/local/libexec/nyxus-updater-helper", ("upgrade", "install-bundle", "remove-orphans"),
                   "com.nyxus.updater.")

    def test_firewall_policy(self):
        self.check(FW_POL, "/usr/local/libexec/nyxus-firewall-helper",
                   ("add-service", "remove-service", "add-port", "remove-port"), "com.nyxus.firewall.")

    def test_loginscreen_policy(self):
        """Q-006b leftover: the login-screen actions keep naming the fixed-verb helper, and are
        auth_admin now (one password = one change, never kept for five minutes)."""
        self.check(REPO / "polkit" / "actions" / "com.nyxus.loginscreen.policy", "/usr/local/libexec/nyxus-loginscreen-helper",
                   ("write", "install-background"), "com.nyxus.loginscreen.")

    def test_hf5_policies_never_keep(self):
        """M-13 HF5: the welcome and account helpers reach root from user-controlled arguments, so
        every one of their actions is auth_admin (no _keep, not for any/inactive/active)."""
        for name in ("dev.nyxus.welcome.policy", "com.nyxus.account.policy"):
            acts = self.actions(REPO / "polkit" / "actions" / name)
            self.assertTrue(acts, name)
            for aid, (ann, dflt) in acts.items():
                self.assertEqual(set(dflt.values()), {"auth_admin"}, "%s %s" % (name, aid))

    def test_helper_verbs_match_policy(self):
        for helper, pol, prefix in ((UPD, UPD_POL, "com.nyxus.updater."), (FW, FW_POL, "com.nyxus.firewall.")):
            src = helper.read_text()
            for aid in self.actions(pol):
                self.assertIn('"%s"' % aid[len(prefix):], src)

    def test_no_policy_in_tree_names_a_generic_program(self):
        """pkaction-style scan of every policy in the build source: no exec.path is env, a shell,
        an interpreter, mkinitcpio, pacman or firewall-cmd."""
        bad = re.compile(r"^/usr/s?bin/(env|sh|bash|dash|zsh|python[0-9.]*|perl|mkinitcpio|pacman|pacman-key|firewall-cmd)$")
        seen = 0
        for pol in sorted((REPO / "polkit" / "actions").glob("*.policy")):
            for aid, (ann, _) in self.actions(pol).items():
                p = ann.get("org.freedesktop.policykit.exec.path")
                if p:
                    seen += 1
                    self.assertIsNone(bad.match(p), "%s: %s execs %s" % (pol.name, aid, p))
        self.assertGreater(seen, 10)


if __name__ == "__main__":
    unittest.main()
