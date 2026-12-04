"""Q-021 Store: honest results, the last update, the root path.
Run: python3 -m unittest tests.test_store_q021   (from the shell's folder)

Everything runs in STORE_MODE=stub against stand-ins written into a temporary
folder (pkexec that never elevates, a fake pacman over a JSON "repository",
a helper with the real `# verbs:` contract). The stub guard refuses any
program outside that folder, and the PATH the stand-ins see starts with it,
so no real package tool can run. Nothing touches the system."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
IO = HERE / "store-io.py"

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
        self.stub, self.state, self.home = t / "stub", t / "state", t / "home"
        for d in (self.stub, self.state, self.home):
            d.mkdir()
        write_exec(self.stub / "pkexec", PKEXEC)
        write_exec(self.stub / "pacman", PACMAN)
        write_exec(self.stub / "nyxus-pkg-helper", HELPER)
        write_exec(self.stub / "nyxus-update", NYXUS_UPDATE)
        write_exec(self.stub / "paccache", '#!/bin/sh\necho "paccache $*" >> "$STUB_STATE/calls"\n')
        (self.state / "local.json").write_text(json.dumps({"gimp": "3.0-1"}))
        (t / "pacman.log").write_text(PACLOG)
        (t / "au.log").write_text(AULOG)
        self.env = dict(os.environ, HOME=str(self.home), STORE_MODE="stub", STORE_STUB_DIR=str(self.stub),
                        STUB_STATE=str(self.state), STORE_PACMAN_LOG=str(t / "pacman.log"),
                        STORE_AUTOUPDATE_LOG=str(t / "au.log"), STORE_FIXTURE=str(t / "none.json"))

    def tearDown(self):
        self.tmp.cleanup()

    def io(self, *args):
        r = subprocess.run([sys.executable, str(IO), *args], capture_output=True, text=True, env=self.env, timeout=60)
        return r.stdout

    def done(self, *args):
        lines = [json.loads(l) for l in self.io("transaction", *args).splitlines() if l.strip()]
        return [l for l in lines if l.get("event") == "done"][-1], lines

    def calls(self):
        p = self.state / "calls"
        return p.read_text().splitlines() if p.exists() else []

    def module(self):
        old = dict(os.environ)
        os.environ.update(self.env)
        try:
            ldr = importlib.machinery.SourceFileLoader("store_io_t", str(IO))
            spec = importlib.util.spec_from_loader("store_io_t", ldr)
            m = importlib.util.module_from_spec(spec)
            ldr.exec_module(m)
            return m
        finally:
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

    def test_legacy_helper_falls_back_to_pkexec_pacman(self):
        write_exec(self.stub / "nyxus-pkg-helper", LEGACY_HELPER)
        d, _ = self.done("remove", "pacman", "gimp")
        self.assertTrue(d["ok"], d)
        self.assertIn("pkexec %s/pacman -Rs --noconfirm gimp" % self.stub, self.calls())

    def test_rollback_passes_the_pair_that_was_shown(self):
        d, _ = self.done("rollback", "pacman", "--expect=69..70")
        self.assertTrue(d["ok"], d)
        self.assertIn("nyxus-update --rollback --expect 69..70 --yes", self.calls())

    def test_rollback_refusal_in_words(self):
        d, _ = self.done("rollback", "pacman", "--expect=1..2")
        self.assertEqual(d["returncode"], 23)
        self.assertIn("not the one you were shown", d["error"])

    def test_stub_mode_never_runs_a_real_program(self):
        m = self.module()
        with self.assertRaises(RuntimeError):
            m._stub_guard(["/usr/bin/pacman", "-Syu"])
        self.assertEqual(m._stub_guard(["pacman", "-Q"])[0], str(self.stub / "pacman"))
        with self.assertRaises(RuntimeError):
            m._stub_guard(["flatpak", "x"])          # no stand-in -> refused, never the real one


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
            (["error: Partition / too full: not enough free disk space"], "cache"),
            ([":: removing a breaks dependency 'a' required by b"], ""),
            (["error: x: signature from \"Y\" is invalid"], "upgrade"),
        ]
        for lines, fix in cases:
            self.assertEqual(m._explain("install", lines, 1)["fix"], fix, lines)
        self.assertIn("b needs a", m._explain("remove", [":: removing a breaks dependency 'a' required by b"], 1)["error"])
        e = m._explain("install", ["something odd"], 9)
        self.assertIn("error 9", e["error"])
        self.assertEqual(e["detail"], "something odd")
        self.assertIn("safety snapshot", m._explain("rollback", ["x"], 18)["error"])


if __name__ == "__main__":
    unittest.main()
