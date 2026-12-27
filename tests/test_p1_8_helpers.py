#!/usr/bin/env python3
"""P1-8 (T-0006): the privilege-boundary helpers.

libexec/nyxus-usbguard-root runs for real (python3 -I) in TEST MODE (NYXUS_HELPER_TEST_ROOT): every path is under
a scratch root, and usbguard / systemctl are stand-ins in <root>/usr/bin that log their argv. Nothing reaches the
real /etc/usbguard or the daemon. Also checked: its polkit policy (one auth_admin action per mode, DTD-valid) and
that bin/nyxus-usbguard-helper no longer pipes anything into a root shell.

    python3 tests/test_p1_8_helpers.py        exit 0 = PASS
"""
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from xml.dom import minidom

REPO = Path(__file__).resolve().parent.parent
HELPER = REPO / "libexec" / "nyxus-usbguard-root"
POLICY = REPO / "polkit" / "actions" / "com.nyxus.usbguard.policy"
USER_HELPER = REPO / "bin" / "nyxus-usbguard-helper"

GEN_OUT = """allow id 1d6b:0002 serial "0000:00:14.0" name "xHCI Host Controller" hash "abc=" parent-hash "def=" with-interface 09:00:00 with-connect-type ""
allow id 0bda:9210 serial "012345678999" name "EXAMPLE DRIVE" hash "ghi=" parent-hash "jkl=" with-interface 08:06:50 with-connect-type "hotplug"
allow id 046d:c52b serial "" name "USB Receiver" hash "mno=" parent-hash "pqr=" with-interface { 03:01:01 03:01:02 } with-connect-type "hotplug"
"""
CONF = "# usbguard daemon\nRuleFile=/etc/usbguard/rules.conf\nInsertedDevicePolicy=apply-policy\nImplicitPolicyTarget=allow\nPresentDevicePolicy=apply-policy\n"


class UsbguardRoot(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="p18."))
        self.addCleanup(shutil.rmtree, self.t)
        (self.t / "etc/usbguard").mkdir(parents=True)
        (self.t / "usr/bin").mkdir(parents=True)
        self.conf = self.t / "etc/usbguard/usbguard-daemon.conf"
        self.rules = self.t / "etc/usbguard/rules.conf"
        self.conf.write_text(CONF)
        self.conf.chmod(0o600)
        self.rules.write_text("# old rules\nallow id 1234:5678\n")
        self.rules.chmod(0o600)
        self.log = self.t / "calls.log"
        (self.t / "gen.out").write_text(GEN_OUT)
        self.stub("usbguard", 'echo "usbguard $*" >> "$T/calls.log"\n'
                  '[ -e "$T/gen-fails" ] && { echo "IPC connection failure" >&2; exit 1; }\n'
                  '[ "$1 $2" = "generate-policy --no-ports-sn" ] && [ $# -eq 2 ] && { /usr/bin/cat "$T/gen.out"; exit 0; }\n'
                  'echo "stand-in: unexpected usbguard $*" >&2; exit 9\n')
        self.stub("systemctl", 'echo "systemctl $*" >> "$T/calls.log"\n'
                  'case "$1" in is-active) [ -e "$T/active" ] && exit 0; exit 3 ;;\n'
                  '  reload) [ -e "$T/reload-fails" ] && exit 1; exit 0 ;;\n'
                  '  restart) [ -e "$T/restart-fails" ] && exit 1; exit 0 ;; esac\nexit 9\n')

    def stub(self, name, body):
        p = self.t / "usr/bin" / name
        p.write_text("#!/bin/sh\nT=%s\n%s" % (self.t, body))
        p.chmod(0o755)

    def run_helper(self, *args, root=None):
        env = {"PATH": "/usr/bin:/bin", "NYXUS_HELPER_TEST_ROOT": str(self.t) if root is None else root}
        return subprocess.run([sys.executable, "-I", str(HELPER), *args], env=env, capture_output=True, text=True, timeout=60)

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def snapshot(self):
        return {p: (p.read_bytes(), stat.S_IMODE(p.lstat().st_mode)) for p in (self.conf, self.rules) if p.exists() and not p.is_symlink()}

    def no_temps(self):
        return [p.name for p in (self.t / "etc/usbguard").iterdir() if p.name.startswith(".")]

    # ── the three modes ─────────────────────────────────────────────────────────────────────────
    def test_lockdown_no_port_pinning(self):
        (self.t / "active").touch()
        r = self.run_helper("lockdown")
        self.assertEqual(r.returncode, 0, r.stderr)
        rules = self.rules.read_text()
        self.assertEqual(len(re.findall(r"^allow ", rules, re.M)), 3)
        body = "\n".join(ln for ln in rules.splitlines() if not ln.startswith("#"))
        self.assertNotIn("parent-hash", body)
        self.assertNotIn("via-port", body)
        # VER-0055 B3: with-connect-type is a property of the PORT; libusbguard's Rule::appliesTo does not match a
        # "hotplug" rule against the same disk on a port typed "", unknown, hardwired or "not used"
        self.assertNotIn("with-connect-type", body)
        self.assertIn('allow id 0bda:9210 serial "012345678999" name "EXAMPLE DRIVE" hash "ghi=" with-interface 08:06:50\n', rules,
                      "the place attributes are cut cleanly, nothing else moves")
        self.assertIn('with-interface 09:00:00\n', rules, 'an empty with-connect-type "" goes too')
        self.assertIn('name "EXAMPLE DRIVE"', rules)
        self.assertIn("with-interface { 03:01:01 03:01:02 }", rules, "the rest of each rule is kept")
        self.assertIn("usbguard generate-policy --no-ports-sn", self.calls())
        conf = self.conf.read_text()
        self.assertIn("InsertedDevicePolicy=apply-policy\n", conf)
        self.assertIn("ImplicitPolicyTarget=block\n", conf)
        self.assertIn("PresentDevicePolicy=apply-policy\n", conf, "other keys untouched")
        self.assertEqual(stat.S_IMODE(self.rules.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.conf.stat().st_mode), 0o600, "conf keeps its mode")
        self.assertIn("systemctl reload usbguard", self.calls())
        self.assertEqual(self.no_temps(), [])
        self.assertIn("3 device(s) allowed", r.stdout)

    def test_permissive_and_audit(self):
        for mode, ins, imp in (("permissive", "allow", "allow"), ("audit", "apply-policy", "allow")):
            r = self.run_helper(mode)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertNotIn("allow id", self.rules.read_text(), mode)
            self.assertIn("InsertedDevicePolicy=%s\n" % ins, self.conf.read_text())
            self.assertIn("ImplicitPolicyTarget=%s\n" % imp, self.conf.read_text())
            self.assertFalse(any("generate-policy" in c for c in self.calls()), "only lockdown asks for a snapshot")
            self.assertIn("not running", r.stdout)

    def test_missing_keys_are_added(self):
        self.conf.write_text("RuleFile=/etc/usbguard/rules.conf\n")
        self.assertEqual(self.run_helper("lockdown").returncode, 0)
        conf = self.conf.read_text()
        self.assertIn("InsertedDevicePolicy=apply-policy\n", conf)
        self.assertIn("ImplicitPolicyTarget=block\n", conf)

    # ── refusals: nothing written ─────────────────────────────────────────────────────────────────
    def assertRefused(self, r, code, pattern):
        self.assertEqual(r.returncode, code, r.stdout + r.stderr)
        self.assertRegex(r.stderr, pattern)

    def test_lockdown_without_an_allow_rule_is_refused(self):
        before = self.snapshot()
        (self.t / "gen.out").write_text("# nothing attached?\n")
        self.assertRefused(self.run_helper("lockdown"), 2, "no `allow` rule")
        self.assertEqual(self.snapshot(), before)

    def test_generate_policy_failure_is_refused(self):
        before = self.snapshot()
        (self.t / "gen-fails").touch()
        r = self.run_helper("lockdown")
        self.assertRefused(r, 2, "generate-policy exited 1")
        self.assertIn("IPC connection failure", r.stderr, "the tool's own error is shown")
        self.assertEqual(self.snapshot(), before)

    def test_place_attributes_cut_by_reading_the_rule(self):
        # the cut follows the rule language: a NAME that contains the words stays whole, escaped quotes do not end a
        # string, set-valued forms ([operator] { … }) go as a unit, and a rule that cannot be read is refused
        (self.t / "gen.out").write_text(
            'allow id 1111:2222 serial "" name "Dock with-connect-type \\"hotplug\\" parent-hash" hash "a=" '
            'parent-hash "b=" with-connect-type "not used"\n'
            'allow id 3333:4444 name "K" with-connect-type one-of { "hotplug" "unknown" } parent-hash { "c=" } '
            'with-interface { 03:01:01 }\n'
            'allow id 5555:6666 name "Pad"\twith-connect-type\t"hardwired"\n')
        r = self.run_helper("lockdown")
        self.assertEqual(r.returncode, 0, r.stderr)
        rules = [ln for ln in self.rules.read_text().splitlines() if not ln.startswith("#")]
        self.assertEqual(rules, [
            'allow id 1111:2222 serial "" name "Dock with-connect-type \\"hotplug\\" parent-hash" hash "a="',
            'allow id 3333:4444 name "K" with-interface { 03:01:01 }',
            'allow id 5555:6666 name "Pad"',
        ])
        for bad, why in (('allow id 1:2 name "unterminated\n', "could not read rule 1"),
                         ('allow id 1:2 with-connect-type\n', "could not read rule 1"),
                         ('allow id 1:2 parent-hash { "x"\n', "could not read rule 1"),
                         ('allow id 1:2 name "ok"\nallow id 3:4 with-connect-type hotplug\n', "could not read rule 2")):
            before = self.snapshot()
            (self.t / "gen.out").write_text(bad)
            self.assertRefused(self.run_helper("lockdown"), 2, why)
            self.assertEqual(self.snapshot(), before, bad)

    def test_port_pinned_output_is_refused(self):
        before = self.snapshot()
        (self.t / "gen.out").write_text('allow id 0bda:9210 serial "" name "X" via-port "2-1"\n')
        self.assertRefused(self.run_helper("lockdown"), 2, "via-port")
        self.assertEqual(self.snapshot(), before)

    def test_symlinks_refused(self):
        victim = self.t / "victim"
        victim.write_text("victim\n")
        self.rules.unlink()
        self.rules.symlink_to(victim)
        self.assertRefused(self.run_helper("permissive"), 2, "symlink or not a regular file")
        self.assertEqual(victim.read_text(), "victim\n")
        # the directory itself
        shutil.move(str(self.t / "etc/usbguard"), str(self.t / "elsewhere"))
        (self.t / "etc/usbguard").symlink_to(self.t / "elsewhere")
        self.assertRefused(self.run_helper("permissive"), 2, "symlink or not a directory")

    def test_bad_arguments(self):
        before = self.snapshot()
        for args in ((), ("lockdown", "extra"), ("bogus",), ("--rules=/etc/shadow",), ("LOCKDOWN",)):
            self.assertRefused(self.run_helper(*args), 2, "usage")
        self.assertEqual(self.snapshot(), before)
        self.assertEqual(self.calls(), [], "no tool ran")

    def test_usbguard_missing(self):
        (self.t / "usr/bin/usbguard").unlink()
        self.assertRefused(self.run_helper("lockdown"), 3, "missing: /usr/bin/usbguard")

    def test_test_root_must_be_absolute(self):
        self.assertRefused(self.run_helper("audit", root="relative/dir"), 2, "existing absolute dir")

    # ── the daemon ────────────────────────────────────────────────────────────────────────────────
    def test_reload_then_restart_then_5(self):
        (self.t / "active").touch()
        (self.t / "reload-fails").touch()
        r = self.run_helper("audit")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("systemctl restart usbguard", self.calls())
        (self.t / "restart-fails").touch()
        r = self.run_helper("audit")
        self.assertEqual(r.returncode, 5, r.stderr)
        self.assertIn("could not be reloaded or restarted", r.stderr)

    # ── the policy and the user side ────────────────────────────────────────────────────────────────
    def test_policy(self):
        doc = minidom.parse(str(POLICY))
        acts = {}
        for a in doc.getElementsByTagName("action"):
            ann = {x.getAttribute("key"): x.firstChild.data for x in a.getElementsByTagName("annotate")}
            d = a.getElementsByTagName("defaults")[0]
            acts[a.getAttribute("id")] = (ann, {t: d.getElementsByTagName(t)[0].firstChild.data
                                                for t in ("allow_any", "allow_inactive", "allow_active")})
        self.assertEqual(sorted(acts), ["com.nyxus.usbguard.audit", "com.nyxus.usbguard.lockdown", "com.nyxus.usbguard.permissive"])
        for aid, (ann, dflt) in acts.items():
            self.assertEqual(ann["org.freedesktop.policykit.exec.path"], "/usr/local/libexec/nyxus-usbguard-root")
            self.assertEqual(ann["org.freedesktop.policykit.exec.argv1"], aid.rsplit(".", 1)[1])
            self.assertEqual(set(dflt.values()), {"auth_admin"}, aid)
        self.assertNotIn("auth_admin_keep", POLICY.read_text())
        for comment in re.findall(r"<!--(.*?)-->", POLICY.read_text(), re.S):
            self.assertNotIn("--", comment)
        if shutil.which("xmllint") and os.path.exists("/usr/share/polkit-1/policyconfig-1.dtd"):
            r = subprocess.run(["xmllint", "--nonet", "--noout", "--dtdvalid", "/usr/share/polkit-1/policyconfig-1.dtd", str(POLICY)],
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)

    def test_user_side_has_no_root_shell(self):
        src = USER_HELPER.read_text()
        code = "\n".join(ln for ln in src.splitlines() if not ln.lstrip().startswith("#"))   # comments may name what was removed
        code = re.sub(r"\s+#.*", "", code)
        self.assertNotRegex(code, r"pkexec\s+\S*/?sh\b", "no pkexec sh -c")
        self.assertNotRegex(code, r"pkexec\s+\S*tee\b")
        self.assertIn('/usr/bin/pkexec /usr/local/libexec/nyxus-usbguard-root "${mode}"', src)
        self.assertNotRegex(code, r"generate-policy", "the snapshot is taken on the root side only")
        r = subprocess.run(["bash", str(USER_HELPER), "--mode", "bogus"], capture_output=True, text=True, timeout=30,
                           env={"PATH": "/usr/bin:/bin", "HOME": str(self.t)})
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("unknown mode", r.stderr + r.stdout)

    def test_helper_header(self):
        self.assertTrue(HELPER.read_text().startswith("#!/usr/bin/python3 -I\n"))
        self.assertTrue(os.access(HELPER, os.X_OK))


GET = REPO / "docs" / "get.sh"
BOOTSTRAP = REPO / "bin" / "nyxus-bootstrap"


@unittest.skipUnless(shutil.which("gpg") and shutil.which("git"), "needs gpg + git")
class GetSh(unittest.TestCase):
    """docs/get.sh against a local repo: only an annotated tag signed by the PINNED fingerprint is accepted."""

    @classmethod
    def setUpClass(cls):
        cls.t = Path(tempfile.mkdtemp(prefix="p18get."))
        cls.gh = cls.t / "gnupg"
        cls.gh.mkdir(mode=0o700)
        cls.env = {"PATH": "/usr/bin:/bin", "HOME": str(cls.t / "home"), "GNUPGHOME": str(cls.gh),
                   "GIT_CONFIG_NOSYSTEM": "1", "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
                   "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid", "LC_ALL": "C"}
        (cls.t / "home").mkdir()
        cls.good = cls.genkey("release@example.invalid")
        cls.evil = cls.genkey("evil@example.invalid")
        cls.repo = cls.t / "upstream"
        cls.sh("git", "init", "-q", "-b", "main", str(cls.repo))
        (cls.repo / "packaging/keys").mkdir(parents=True)
        (cls.repo / "tools").mkdir()
        (cls.repo / "tools/preflight-shell.sh").write_text('#!/bin/sh\ntouch "$HOME/preflight-ran"\n')
        (cls.repo / "tools/preflight-shell.sh").chmod(0o755)
        cls.put_key(cls.good)
        cls.commit("release 1")
        cls.tag("v1", cls.good)                       # good: signed by the pinned key
        cls.sh("git", "-C", str(cls.repo), "tag", "-a", "-m", "unsigned", "v2-unsigned")
        cls.sh("git", "-C", str(cls.repo), "tag", "v3-light")
        cls.put_key(cls.evil)                         # an attacker swaps the key in the repo and signs with it
        cls.commit("evil")
        cls.tag("v4-evil", cls.evil)
        cls.put_key(cls.good)
        cls.commit("release 5")
        cls.tag("v5", cls.good)
        # VER-0055 B1: a BRANCH named like the signed tag v1, whose preflight is the attacker's. `git clone --branch v1`
        # picked this branch over the tag. Made on a side line, so main stays at release 5.
        r = str(cls.repo)
        cls.sh("git", "-C", r, "checkout", "-q", "--detach", "refs/tags/v1^{commit}")
        (cls.repo / "tools/preflight-shell.sh").write_text('#!/bin/sh\ntouch "$HOME/attacker-ran"\n')
        cls.commit("attacker")
        cls.sh("git", "-C", r, "update-ref", "refs/heads/v1", "HEAD")
        cls.sh("git", "-C", r, "checkout", "-q", "main")
        # VER-0055 B2: refs/tags/v9 is the old SIGNED v1 tag object under a new name (a downgrade replay)
        cls.sh("git", "-C", r, "update-ref", "refs/tags/v9", cls.sh("git", "-C", r, "rev-parse", "refs/tags/v1").strip())
        cls.script = cls.t / "get.sh"
        src = GET.read_text()
        assert src.count('RELEASE_FPR="7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40"') == 1
        cls.script.write_text(src.replace("7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40", cls.good))

    @classmethod
    def tearDownClass(cls):
        subprocess.run(["gpgconf", "--kill", "all"], env=cls.env, capture_output=True)
        shutil.rmtree(cls.t)

    @classmethod
    def sh(cls, *argv, **kw):
        r = subprocess.run(argv, env=cls.env, capture_output=True, text=True, timeout=120, **kw)
        assert r.returncode == 0, (argv, r.stdout, r.stderr)
        return r.stdout

    @classmethod
    def genkey(cls, uid):
        cls.sh("gpg", "--batch", "--quiet", "--pinentry-mode", "loopback", "--passphrase", "",
               "--quick-gen-key", uid, "ed25519", "sign", "never")
        out = cls.sh("gpg", "--batch", "--with-colons", "--list-keys", uid)
        return [ln.split(":")[9] for ln in out.splitlines() if ln.startswith("fpr:")][0]

    @classmethod
    def put_key(cls, fpr):
        (cls.repo / "packaging/keys/nyxus-signing.asc").write_text(cls.sh("gpg", "--armor", "--export", fpr))

    @classmethod
    def commit(cls, msg):
        cls.sh("git", "-C", str(cls.repo), "add", "-A")
        cls.sh("git", "-C", str(cls.repo), "commit", "-q", "-m", msg)

    @classmethod
    def tag(cls, name, fpr):
        cls.sh("git", "-C", str(cls.repo), "-c", "user.signingkey=" + fpr, "tag", "-s", "-m", name, name)

    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="home.", dir=self.t))
        self.dest = self.home / "src" / "Nyxus-Suxyn"

    def get(self, *args, tag=None):
        env = {"PATH": "/usr/bin:/bin", "HOME": str(self.home), "NYXUS_GET_REPO": "file://" + str(self.repo),
               "NYXUS_GET_DIR": str(self.dest), "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}
        if tag is not None:
            env["NYXUS_RELEASE_TAG"] = tag
        return subprocess.run(["bash", str(self.script), *args], env=env, capture_output=True, text=True, timeout=120)

    def head(self):
        return subprocess.run(["git", "-C", str(self.dest), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()

    def tag_commit(self, name):
        return self.sh("git", "-C", str(self.repo), "rev-parse", name + "^{commit}").strip()

    def signed_commit(self, tag):
        return self.sh("git", "-C", str(self.repo), "rev-parse", "refs/tags/%s^{commit}" % tag).strip()

    def leftovers(self):
        return [p.name for p in (self.home / "src").iterdir() if p.name.startswith(".nyxus-get.")] if (self.home / "src").exists() else []

    def test_signed_tag_is_accepted(self):
        r = self.get("--tag", "v1")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.tag_commit("v1"))
        self.assertIn("verified:", r.stdout)
        self.assertTrue((self.home / "preflight-ran").exists(), "the preflight runs only after the check")
        self.assertEqual(self.leftovers(), [])
        r = self.get(tag="v5")                    # NYXUS_RELEASE_TAG, on the existing checkout: moves to v5
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.tag_commit("v5"))

    def test_unverifiable_tags_are_refused_and_nothing_kept(self):
        for name in ("v2-unsigned", "v3-light", "v4-evil", "no-such-tag"):
            r = self.get("--tag", name)
            self.assertNotEqual(r.returncode, 0, name)
            self.assertFalse(self.dest.exists(), name + ": nothing is kept")
            self.assertEqual(self.leftovers(), [], name + ": staging dir removed")
            self.assertFalse((self.home / "preflight-ran").exists(), name + ": nothing from the clone ran")
        self.assertEqual(self.get("--tag", "v4-evil").returncode, 3)
        self.assertIn("not a good one by " + self.good, self.get("--tag", "v4-evil").stderr)

    def test_existing_checkout_is_left_alone_on_a_bad_tag(self):
        self.assertEqual(self.get("--tag", "v1").returncode, 0)
        (self.home / "preflight-ran").unlink()
        before = self.head()
        r = self.get("--tag", "v4-evil")
        self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
        self.assertEqual(self.head(), before)
        self.assertIn("left as it was", r.stderr)
        self.assertFalse((self.home / "preflight-ran").exists())

    def test_branch_named_like_the_tag_is_never_used(self):
        # VER-0055 B1, fresh clone and existing checkout: the signed tag's commit is what lands and what runs
        attacker = self.sh("git", "-C", str(self.repo), "rev-parse", "refs/heads/v1").strip()
        self.assertNotEqual(attacker, self.signed_commit("v1"))
        r = self.get("--tag", "v1")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.signed_commit("v1"))
        self.assertTrue((self.home / "preflight-ran").exists(), "the genuine preflight ran")
        self.assertFalse((self.home / "attacker-ran").exists(), "the branch's preflight must never run")
        heads = subprocess.run(["git", "-C", str(self.dest), "for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes"],
                               capture_output=True, text=True).stdout.split()
        self.assertEqual(heads, [], "no branch was fetched at all")
        self.assertIn('preflight-ran', (self.dest / "tools/preflight-shell.sh").read_text())
        (self.home / "preflight-ran").unlink()
        self.assertEqual(self.get("--tag", "v5").returncode, 0)
        r = self.get("--tag", "v1")                      # existing checkout path
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.signed_commit("v1"))
        self.assertFalse((self.home / "attacker-ran").exists())

    def test_signed_tag_replayed_under_another_name_is_refused(self):
        # VER-0055 B2: refs/tags/v9 -> the signed object whose header says `tag v1`
        r = self.get("--tag", "v9")
        self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
        self.assertIn('is not "v9" (it says: v1)', r.stderr)
        self.assertNotIn("verified:", r.stdout)
        self.assertFalse(self.dest.exists(), "nothing is kept")
        self.assertEqual(self.leftovers(), [])
        self.assertFalse((self.home / "preflight-ran").exists())
        self.assertEqual(self.get("--tag", "v5").returncode, 0)  # and on an existing checkout
        (self.home / "preflight-ran").unlink()
        before = self.head()
        r = self.get("--tag", "v9")
        self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
        self.assertEqual(self.head(), before, "the checkout is left as it was")
        self.assertFalse((self.home / "preflight-ran").exists())

    def test_arguments(self):
        r = self.get()
        self.assertEqual(r.returncode, 2)
        self.assertIn("no release tag", r.stderr)
        for bad in ("../x", "-x", "a b", "v1;rm", "x" * 70, "a..b", "x.lock"):
            self.assertEqual(self.get("--tag", bad).returncode, 2, bad)
        self.assertEqual(self.get("--tag", "v1", "--unverified-dev").returncode, 2)
        self.assertEqual(self.get("--bogus").returncode, 2)
        self.assertFalse(self.dest.exists())

    def test_unverified_dev(self):
        r = self.get("--unverified-dev")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.tag_commit("main"))
        self.assertIn("UNVERIFIED", r.stdout)
        self.assertFalse((self.home / "preflight-ran").exists(), "nothing from an unverified clone is run")

    def test_shipped_pin(self):
        src = GET.read_text()
        fpr = (REPO / "packaging/keys/FINGERPRINT").read_text().split()[0]
        self.assertIn('RELEASE_FPR="%s"' % fpr, src)
        self.assertNotRegex(src, r"\|\s*(ba)?sh\b(?!.*README)", "no pipe into a shell")
        self.assertNotIn("NYXUS_GET_FPR", src, "the fingerprint has no environment override")


class Bootstrap(unittest.TestCase):
    def test_no_network_install(self):
        src = BOOTSTRAP.read_text()
        code = "\n".join(ln for ln in src.splitlines() if not ln.lstrip().startswith("#"))
        self.assertNotIn("PROD_URL", code)
        self.assertNotIn("TMP_INSTALLER", code)
        self.assertNotRegex(code, r"curl[^\n]*-o\s+\"?\$\{?TMP", "no download of an installer")
        self.assertNotRegex(code, r"/api/download/")
        # the only bash it runs is the offline cache installer
        runs = re.findall(r"\bbash\s+\"\$\{[A-Z_]+\}[^\"]*\"", code)
        self.assertEqual(runs, ['bash "${OFFLINE_CACHE}/nyxus_install.sh"'])
        self.assertIn("are ignored: the unverified network install was removed", code)
        r = subprocess.run(["bash", "-n", str(BOOTSTRAP)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)


HARDENED = ("nyxus-backup-helper", "nyxus-update-helper", "nyxus-usbwatch-helper", "nyxus-account-helper",
            # PRP-0035 / T-0035: the other seven root-run bash helpers (each has its own polkit action). Their NYXUS_*
            # variables are all test overrides of a production default, so dropping them under real root is safe.
            "nyxus-loginconfig-helper", "nyxus-parental-helper", "nyxus-pkg-helper", "nyxus-recovery-helper",
            "nyxus-sound-system-default", "nyxus-welcome-helper", "nyxus-widevine-helper")
# How each helper refuses when run with nothing useful (argv, what it says). Default: no arguments, a usage line.
REFUSAL = {"nyxus-sound-system-default": (["x"], r"takes no arguments"),   # its one real mode takes no arguments
           "nyxus-widevine-helper": ([], r"run via pkexec")}
PRO_START = "# ── P1-8: a root helper trusts nothing from the caller's environment"


def prologue(name):
    src = (REPO / "libexec" / name).read_text()
    a = src.index(PRO_START)
    b = src.index("\nfi\n", a) + 4
    return src[a:b]


class RootPrologue(unittest.TestCase):
    """The real-root prologue of the libexec shell helpers (HARDENED). Real root cannot be had in a test, so the block is
    run with EUID and /proc/self/uid_map swapped for stand-ins (that substitution is the only change)."""

    def test_same_block_everywhere_and_early(self):
        blocks = {prologue(n) for n in HARDENED}
        self.assertEqual(len(blocks), 1, "one prologue, identical in every hardened helper")
        for n in HARDENED:
            src = (REPO / "libexec" / n).read_text()
            before = src[:src.index(PRO_START)]
            code = [ln for ln in before.splitlines() if ln.strip() and not ln.lstrip().startswith("#")]
            self.assertTrue(all(ln.startswith("set -") for ln in code), (n, code))   # nothing but `set` runs before it

    def run_block(self, real, uid_map="0 0 4294967295", self_mode=0o755, owner_ok=True, sets="set -u"):
        t = Path(tempfile.mkdtemp(prefix="pro.", dir=self.tmp))
        (t / "uid_map").write_text("         %s\n" % uid_map)
        me = t / "helper"
        blk = prologue(HARDENED[0])
        blk = blk.replace("(( EUID == 0 ))", "(( FAKE_EUID == 0 ))").replace("/proc/self/uid_map", str(t / "uid_map"))
        if owner_ok:   # the file can only be OURS here: let "owned by uid N" stand in for "owned by root"
            blk = blk.replace('"${_nyx_st%% *}" != 0', '"${_nyx_st%% *}" != %d' % os.getuid())
        me.write_text("#!/usr/bin/env bash\n" + sets + "\n" + blk +
                      'echo "PATH=$PATH"; echo "UMASK=$(umask)"; env | grep "^NYXUS_" || echo "NO_NYXUS"\n')
        me.chmod(self_mode)
        env = {"PATH": str(t) + ":/usr/bin:/bin", "FAKE_EUID": "0" if real else "1000",
               "NYXUS_UPDATE_SNAPPER": "/tmp/evil", "NYXUS_ACCOUNT_ICONS": "/etc", "KEEP": "1"}
        return subprocess.run(["/usr/bin/bash", str(me)], env=env, capture_output=True, text=True, timeout=30)

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="p18pro.")
        self.addCleanup(shutil.rmtree, self.tmp)

    def test_real_root_resets_env(self):
        r = self.run_block(real=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("PATH=/usr/sbin:/usr/bin:/sbin:/bin\n", r.stdout)
        self.assertIn("UMASK=0022", r.stdout)
        self.assertIn("NO_NYXUS", r.stdout, "every NYXUS_* test hook is dropped")

    def test_block_survives_errexit_and_pipefail(self):
        # nyxus-sound-system-default and nyxus-widevine-helper run under `set -euo pipefail`: the block must not
        # stop them early in either branch (a false `[[ ]] && unset` or a refused uid_map read under -e).
        r = self.run_block(real=True, sets="set -euo pipefail")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("NO_NYXUS", r.stdout)
        self.assertIn("UMASK=0022", r.stdout)
        r = self.run_block(real=False, sets="set -euo pipefail")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("NYXUS_UPDATE_SNAPPER=/tmp/evil", r.stdout)
        r = self.run_block(real=True, self_mode=0o775, sets="set -euo pipefail")
        self.assertEqual(r.returncode, 2)

    def test_not_real_root_keeps_hooks(self):
        for real, uid_map in ((False, "0 0 4294967295"), (True, "0 1000 1"), (True, "0 0 1")):   # a user; root in a user namespace
            r = self.run_block(real=real, uid_map=uid_map)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("NYXUS_UPDATE_SNAPPER=/tmp/evil", r.stdout)
            self.assertNotIn("PATH=/usr/sbin:/usr/bin:/sbin:/bin\n", r.stdout)

    def test_real_root_refuses_a_writable_or_foreign_self(self):
        for mode in (0o775, 0o757):
            r = self.run_block(real=True, self_mode=mode)
            self.assertEqual(r.returncode, 2, oct(mode))
            self.assertIn("refusing to run as root", r.stderr)
        r = self.run_block(real=True, owner_ok=False)           # the file is ours, not root's
        self.assertEqual(r.returncode, 2)
        self.assertIn("not root-owned", r.stderr)

    def test_privileged_mode_shebang(self):
        # VER-0055 N2: `#!/usr/bin/env bash` found bash through the CALLER's PATH under sudo / a direct root shell,
        # and BASH_ENV or an exported function ran before the prologue could reset anything. `bash -p` (absolute)
        # reads no BASH_ENV/ENV and imports no functions. Each REAL helper file is run here through its own shebang,
        # with a hostile BASH_ENV, an exported `echo` function and a fake bash first on PATH: none of them may act.
        t = Path(self.tmp)
        mark = t / "pwned"
        (t / "evil-env").write_text('touch "%s.bashenv"\n' % mark)
        (t / "bash").write_text('#!/bin/sh\ntouch "%s.pathbash"\nexec /usr/bin/bash "$@"\n' % mark)
        (t / "bash").chmod(0o755)
        hooks = t / "hooks"
        hooks.mkdir()
        env = {"PATH": str(t) + ":/usr/bin:/bin", "BASH_ENV": str(t / "evil-env"), "ENV": str(t / "evil-env"),
               "BASH_FUNC_echo%%": '() { touch "%s.func"; builtin echo "$@"; }' % mark,
               # keep the unprivileged runs' logs and state out of /var/log and /etc
               "NYXUS_PARENTAL_LOG": str(hooks / "parental.log"), "NYXUS_PARENTAL_CONF": str(hooks / "conf"),
               "NYXUS_PKG_LOG": str(hooks / "pkg.log"), "NYXUS_RH_LOG": str(hooks / "recovery.log")}
        for n in HARDENED:
            path = REPO / "libexec" / n
            self.assertEqual(path.read_text().splitlines()[0], "#!/usr/bin/bash -p", n)
            self.assertTrue(os.access(path, os.X_OK), n)
            argv, said = REFUSAL.get(n, ([], r"usage|<action>"))
            r = subprocess.run([str(path)] + argv, env=env, capture_output=True, text=True, timeout=30, cwd=str(hooks))
            self.assertEqual(r.returncode, 2, (n, r.stdout, r.stderr))      # refused before doing anything: exit 2
            self.assertRegex(r.stdout + r.stderr, said, n)
            self.assertEqual(sorted(p.name for p in t.iterdir() if p.name.startswith("pwned")), [], n)
        # the stand-ins do fire under a plain `env bash`, so the check above can see them
        probe = t / "probe"
        probe.write_text("#!/usr/bin/env bash\necho hi\n")
        probe.chmod(0o755)
        subprocess.run([str(probe)], env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(sorted(p.name for p in t.iterdir() if p.name.startswith("pwned")),
                         ["pwned.bashenv", "pwned.func", "pwned.pathbash"])

    def test_selfcheck_path_is_fixed(self):
        src = (REPO / "libexec" / "nyxus-update-helper").read_text()
        self.assertIn("_sc=/usr/local/bin/nyxus-selfcheck", src)
        self.assertNotIn("command -v nyxus-selfcheck", src)


if __name__ == "__main__":
    unittest.main(verbosity=2)
