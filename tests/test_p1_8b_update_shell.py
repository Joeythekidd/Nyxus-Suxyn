#!/usr/bin/env python3
"""P1-8 part B (T-0035, PRP-0034): tools/update-shell.sh updates the RELEASE checkout docs/get.sh makes.

docs/get.sh installs a release detached at a signed tag's commit. update-shell.sh used to die there ("detached
HEAD — check out a branch first") and its other errors said "reinstall with docs/get.sh": whoever installed with
get.sh could never update. Now a detached checkout moves only to a NEWER release tag signed by the pinned key,
checked by a byte-identical copy of get.sh's verify_tag / on_signed_commit.

Everything runs against local file:// repositories with throwaway keys (the pinned fingerprint is swapped for the
test key in copies of the two scripts, as tests/test_p1_8_helpers.py GetSh does). The install is made by the real
docs/get.sh; the update is the update-shell.sh that the installed release carries, as a user would run it. Each
release's tools/apply-shell.sh writes its own name to $HOME/applied, so a test sees whose code ran.

    python3 tests/test_p1_8b_update_shell.py        exit 0 = PASS
    P18B_UPDATE_SHELL=<file> python3 ...           run the same tests against another update-shell.sh
"""
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
GET = REPO / "docs" / "get.sh"
UPDATE = Path(os.environ.get("P18B_UPDATE_SHELL") or REPO / "tools" / "update-shell.sh")
PIN = "7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40"


def functions(src, names=("verify_tag", "on_signed_commit")):
    """{name: the function's text, with the comment lines directly above it}."""
    out = {}
    for name in names:
        m = re.search(r"(?m)((?:^#.*\n)*)^%s\(\) \{\n(?:.*\n)*?^\}\n" % name, src)
        out[name] = m.group(0) if m else None
    return out


class UpdateShell(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.t = Path(tempfile.mkdtemp(prefix="p18b."))
        cls.gh = cls.t / "gnupg"
        cls.gh.mkdir(mode=0o700)
        cls.env = {"PATH": "/usr/bin:/bin", "HOME": str(cls.t / "home"), "GNUPGHOME": str(cls.gh),
                   "GIT_CONFIG_NOSYSTEM": "1", "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
                   "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid", "LC_ALL": "C"}
        (cls.t / "home").mkdir()
        cls.good = cls.genkey("release@example.invalid")
        cls.evil = cls.genkey("evil@example.invalid")
        upd = UPDATE.read_text()
        cls.update_src = upd.replace(PIN, cls.good)
        get = GET.read_text()
        assert get.count('RELEASE_FPR="%s"' % PIN) == 1
        cls.get_script = cls.t / "get.sh"
        cls.get_script.write_text(get.replace(PIN, cls.good))

        # Upstream A: v1, v2, v3 signed by the release key; a BRANCH named v3 carrying an attacker's apply step;
        # v4-evil signed by another key (that key also swapped into the tree); v5-unsigned; refs/tags/v9 = the old
        # signed v1 tag object under a newer name (replay).
        cls.a = cls.t / "upstream-a"
        cls.new_repo(cls.a)
        cls.release(cls.a, "R1", "v1")
        cls.release(cls.a, "R2", "v2")
        r = str(cls.a)
        cls.sh("git", "-C", r, "checkout", "-q", "--detach", "refs/tags/v2^{commit}")
        cls.write_release(cls.a, "ATTACKER")
        cls.commit(cls.a, "attacker")
        cls.sh("git", "-C", r, "update-ref", "refs/heads/v3", "HEAD")
        cls.sh("git", "-C", r, "checkout", "-q", "main")
        cls.release(cls.a, "R3", "v3")
        cls.put_key(cls.a, cls.evil)
        cls.release(cls.a, "EVIL", "v4-evil", key=cls.evil)
        cls.put_key(cls.a, cls.good)
        cls.write_release(cls.a, "R5")
        cls.commit(cls.a, "release 5")
        cls.sh("git", "-C", r, "tag", "-a", "-m", "unsigned", "v5-unsigned")
        cls.sh("git", "-C", r, "update-ref", "refs/tags/v9", cls.sh("git", "-C", r, "rev-parse", "refs/tags/v1").strip())

        # Upstream B: only good releases v1, v1.10, v2 (v2 is the newest version, v1.10 sorts after v1.9 not v1.1),
        # a non-release tag, and an unsigned commit on main after v2.
        cls.b = cls.t / "upstream-b"
        cls.new_repo(cls.b)
        cls.release(cls.b, "B1", "v1")
        cls.release(cls.b, "B1.10", "v1.10")
        cls.release(cls.b, "B2", "v2")
        cls.sh("git", "-C", str(cls.b), "tag", "-a", "-m", "x", "nightly-20261218")
        cls.write_release(cls.b, "BMAIN")
        cls.commit(cls.b, "main moves on, unsigned")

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
    def new_repo(cls, repo):
        cls.sh("git", "init", "-q", "-b", "main", str(repo))
        (repo / "packaging/keys").mkdir(parents=True)
        (repo / "tools").mkdir()
        (repo / "tools/preflight-shell.sh").write_text('#!/bin/sh\ntouch "$HOME/preflight-ran"\n')
        (repo / "tools/preflight-shell.sh").chmod(0o755)
        cls.put_key(repo, cls.good)

    @classmethod
    def put_key(cls, repo, fpr):
        (repo / "packaging/keys/nyxus-signing.asc").write_text(cls.sh("gpg", "--armor", "--export", fpr))

    @classmethod
    def write_release(cls, repo, name):
        # each release's apply step says whose it is; each release's update-shell.sh is a different length, so a
        # script that bash reads while `checkout` rewrites it would visibly break
        (repo / "tools/apply-shell.sh").write_text('#!/bin/sh\necho %s >> "$HOME/applied"\n' % name)
        (repo / "tools/apply-shell.sh").chmod(0o755)
        first, rest = cls.update_src.split("\n", 1)
        pad = "# release %s\n" % name * (3 + 5 * len(name))
        (repo / "tools/update-shell.sh").write_text(first + "\n" + pad + rest)
        (repo / "tools/update-shell.sh").chmod(0o755)

    @classmethod
    def commit(cls, repo, msg):
        cls.sh("git", "-C", str(repo), "add", "-A")
        cls.sh("git", "-C", str(repo), "commit", "-q", "-m", msg)

    @classmethod
    def release(cls, repo, name, tag, key=None):
        cls.write_release(repo, name)
        cls.commit(repo, "release " + name)
        cls.sh("git", "-C", str(repo), "-c", "user.signingkey=" + (key or cls.good), "tag", "-s", "-m", tag, tag)

    # -- per test ----------------------------------------------------------------------------------------------------
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="home.", dir=self.t))
        self.dest = self.home / "src" / "Nyxus-Suxyn"

    def runenv(self):
        return {"PATH": "/usr/bin:/bin", "HOME": str(self.home), "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}

    def install(self, upstream, tag):
        env = dict(self.runenv(), NYXUS_GET_REPO="file://" + str(upstream), NYXUS_GET_DIR=str(self.dest))
        r = subprocess.run(["bash", str(self.get_script), "--tag", tag], env=env, capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.commit_of(upstream, tag))
        return r

    def update(self, *args):
        return subprocess.run(["bash", str(self.dest / "tools/update-shell.sh"), *args], env=self.runenv(),
                              capture_output=True, text=True, timeout=120)

    def head(self, d=None):
        return subprocess.run(["git", "-C", str(d or self.dest), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()

    def commit_of(self, upstream, ref):
        return self.sh("git", "-C", str(upstream), "rev-parse", "refs/tags/%s^{commit}" % ref).strip()

    def applied(self):
        p = self.home / "applied"
        return p.read_text().split() if p.exists() else []

    def branches(self):
        return subprocess.run(["git", "-C", str(self.dest), "for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes"],
                              capture_output=True, text=True).stdout.split()

    def refused(self, r, before, needle):
        out = r.stdout + r.stderr
        self.assertEqual(r.returncode, 3, out)
        self.assertIn(needle, r.stderr, out)
        self.assertIn("left as it was", r.stderr, out)
        self.assertEqual(self.head(), before, "the checkout did not move")
        self.assertEqual(self.applied(), [], "nothing was applied")

    # -- (a) ---------------------------------------------------------------------------------------------------------
    def test_a_release_checkout_moves_to_a_newer_signed_tag(self):
        self.install(self.a, "v1")
        self.assertEqual(self.branches(), [], "get.sh fetched no branch")
        r = self.update("--check", "--tag", "v2")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.commit_of(self.a, "v1"), "--check changes nothing")
        self.assertEqual(self.applied(), [])
        r = self.update("--tag", "v2")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn("check out a branch", r.stdout + r.stderr)
        self.assertEqual(self.head(), self.commit_of(self.a, "v2"))
        self.assertEqual(self.applied(), ["R2"], "the NEW release's apply step ran, once, after the check")
        self.assertIn("updated to v2", r.stdout)
        self.assertEqual(self.branches(), [], "the update fetched no branch either")
        r = self.update("--tag", "v2")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("already current", r.stdout)
        self.assertEqual(self.applied(), ["R2"], "nothing applied when already there")

    def test_a2_without_tag_the_newest_release_is_taken(self):
        self.install(self.b, "v1")
        r = self.update()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.commit_of(self.b, "v2"), "v2 (not v1.10, not main, not nightly-*)")
        self.assertEqual(self.applied(), ["B2"])

    # -- (b) ---------------------------------------------------------------------------------------------------------
    def test_b_branch_named_like_the_tag_is_never_used(self):
        self.install(self.a, "v1")
        attacker = self.sh("git", "-C", str(self.a), "rev-parse", "refs/heads/v3").strip()
        self.assertNotEqual(attacker, self.commit_of(self.a, "v3"))
        r = self.update("--tag", "v3")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(), self.commit_of(self.a, "v3"))
        self.assertEqual(self.applied(), ["R3"])
        self.assertNotIn("ATTACKER", (self.dest / "tools/apply-shell.sh").read_text())
        self.assertEqual(self.branches(), [])

    # -- (c) ---------------------------------------------------------------------------------------------------------
    def test_c_tags_not_signed_by_the_pinned_key_are_refused(self):
        self.install(self.a, "v1")
        before = self.head()
        self.refused(self.update("--tag", "v4-evil"), before, "not a good one by " + self.good)
        self.refused(self.update("--tag", "v5-unsigned"), before, "not a good one by " + self.good)
        r = self.update("--tag", "no-such-tag")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("could not fetch release tag", r.stderr)
        self.assertEqual(self.head(), before)
        self.assertEqual(self.applied(), [])

    # -- (d) ---------------------------------------------------------------------------------------------------------
    def test_d_signed_tag_replayed_under_a_newer_name_is_refused(self):
        self.install(self.a, "v2")
        self.refused(self.update("--tag", "v9"), self.head(), 'is not "v9" (it says: v1)')

    # -- (e) ---------------------------------------------------------------------------------------------------------
    def test_e_downgrade_to_an_older_signed_tag_is_refused(self):
        self.install(self.a, "v3")
        before = self.head()
        for old in ("v1", "v2"):
            r = self.update("--tag", old)
            self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
            self.assertIn("refusing to go back", r.stderr)
            self.assertEqual(self.head(), before, old)
        self.assertEqual(self.applied(), [])

    # -- (f) ---------------------------------------------------------------------------------------------------------
    def test_f_developer_branch_checkout_is_fast_forwarded_as_before(self):
        dev = self.home / "dev"
        self.sh("git", "clone", "-q", "file://" + str(self.b), str(dev))
        self.sh("git", "-C", str(dev), "reset", "-q", "--hard", "HEAD~1")
        r = subprocess.run(["bash", str(dev / "tools/update-shell.sh"), "--check"], env=self.runenv(),
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("behind  1 commit(s)", r.stdout)
        self.assertEqual(self.applied(), [])
        r = subprocess.run(["bash", str(dev / "tools/update-shell.sh")], env=self.runenv(),
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.head(dev), self.sh("git", "-C", str(self.b), "rev-parse", "main").strip())
        self.assertEqual(self.applied(), ["BMAIN"])
        r = subprocess.run(["bash", str(dev / "tools/update-shell.sh"), "--tag", "v2"], env=self.runenv(),
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 2, "--tag is for a release checkout: " + r.stdout + r.stderr)

    def test_f2_local_edits_stop_both_paths(self):
        self.install(self.a, "v1")
        (self.dest / "tools/apply-shell.sh").write_text("#!/bin/sh\necho EDITED >> \"$HOME/applied\"\n")
        r = self.update("--tag", "v2")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("local changes", r.stderr)
        self.assertEqual(self.head(), self.commit_of(self.a, "v1"))
        self.assertEqual(self.applied(), [])

    def test_arguments(self):
        self.install(self.a, "v1")
        for args in (("--bogus",), ("--tag",), ("--tag", "../x"), ("--tag", "a..b"), ("--tag", "-x"), ("--tag", "x.lock")):
            r = self.update(*args)
            self.assertEqual(r.returncode, 2, "%s: %s" % (args, r.stdout + r.stderr))
        self.assertEqual(self.head(), self.commit_of(self.a, "v1"))

    # -- (g) ---------------------------------------------------------------------------------------------------------
    def test_g_same_checks_as_get_sh(self):
        upd, get = UPDATE.read_text(), GET.read_text()
        for name, text in functions(get).items():
            self.assertIsNotNone(text, "docs/get.sh lost " + name)
            self.assertEqual(functions(upd)[name], text, name + " drifted from docs/get.sh")
        for line in ('RELEASE_FPR="%s"' % PIN, 'KEY_REL="packaging/keys/nyxus-signing.asc"'):
            self.assertIn("\n" + line + "\n", get)
            self.assertIn("\n" + line + "\n", upd, line)
        self.assertNotIn("check out a branch first", upd)
        self.assertRegex(upd, r'--no-tags origin "\+refs/tags/\$TAG:refs/tags/\$TAG"', "only the one tag is fetched")


if __name__ == "__main__":
    unittest.main(verbosity=2)
