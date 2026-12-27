#!/usr/bin/env python3
"""T-0131: the ISO ships the T-0056 lock-screen PAM services, and NYXUS_CHANNEL_SERVER survives the sudo re-exec.

    python3 tests/test_iso_pam_and_channel.py      or      pytest tests/test_iso_pam_and_channel.py

The PAM staging block is cut out of build-iso.sh and RUN against a throwaway repo and stage, so this checks what it
does, not only what it says. No root, no bake, and nothing outside the temporary folder is written.
"""
import pathlib
import re
import shutil
import stat
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
BUILD = REPO / "iso-builder/build-iso.sh"
PAM = REPO / "etc/pam.d"
SERVICES = ("hyprlock", "nyxus-pin", "nyxus-fingerprint")
SYSTEM_AUTH = re.compile(r"^auth\s+include\s+system-auth\s*$", re.M)
GREETD = "# the profile's own greetd file\n"


def pam_block():
    """The staging loop up to and including its closing log line."""
    found = re.findall(r"^for _pam in .*?^log \"staged lock-screen PAM services[^\n]*\n", BUILD.read_text(), re.M | re.S)
    assert len(found) == 1, "expected one PAM staging block in build-iso.sh, found %d" % len(found)
    return found[0]


class Channel(unittest.TestCase):
    def test_script_parses(self):
        r = subprocess.run(["bash", "-n", str(BUILD)], capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""))

    def test_sudo_keeps_channel_server(self):
        lists = re.findall(r"^\s*exec sudo --preserve-env=(\S+) ", BUILD.read_text(), re.M)
        self.assertEqual(len(lists), 1)
        names = lists[0].split(",")
        self.assertIn("NYXUS_CHANNEL_SERVER", names)
        self.assertIn("NYXUS_CHANNEL", names)
        self.assertEqual(len(names), len(set(names)))


class RepoFiles(unittest.TestCase):
    def test_services_exist(self):
        for name in SERVICES:
            self.assertTrue((PAM / name).is_file() and (PAM / name).stat().st_size, name)

    def test_hyprlock_includes_system_auth(self):
        self.assertRegex((PAM / "hyprlock").read_text(), SYSTEM_AUTH)


class Staging(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="t0131-")
        self.addCleanup(tmp.cleanup)
        self.repo, self.stage = pathlib.Path(tmp.name, "repo"), pathlib.Path(tmp.name, "stage")
        self.src, self.out = self.repo / "etc/pam.d", self.stage / "airootfs/etc/pam.d"
        shutil.copytree(PAM, self.src)
        # A greetd file in the repo folder too: a glob copy would carry it over the profile's.
        (self.src / "greetd").write_text("# must never be staged\n")
        self.out.mkdir(parents=True)
        (self.out / "greetd").write_text(GREETD)

    def run_block(self):
        script = 'set -euo pipefail\nlog() { echo "$*"; }\ndie() { echo "DIE $*" >&2; exit 1; }\n' + pam_block()
        return subprocess.run(["bash", "-c", script], capture_output=True, text=True,
                              env={"PATH": "/usr/bin:/bin", "REPO_ROOT": str(self.repo), "STAGE": str(self.stage)})

    def test_stages_three_services_and_leaves_greetd(self):
        r = self.run_block()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual({p.name for p in self.out.iterdir()}, set(SERVICES) | {"greetd"})
        for name in SERVICES:
            self.assertEqual((self.out / name).read_bytes(), (PAM / name).read_bytes(), name)
            self.assertEqual(stat.S_IMODE((self.out / name).stat().st_mode), 0o644, name)
        self.assertEqual((self.out / "greetd").read_text(), GREETD)

    def test_dies_when_a_service_is_missing(self):
        for name in SERVICES:
            with self.subTest(name):
                (self.src / name).rename(self.repo / name)
                r = self.run_block()
                (self.repo / name).rename(self.src / name)
                self.assertEqual(r.returncode, 1)
                self.assertIn("DIE etc/pam.d/%s is missing" % name, r.stderr)

    def test_dies_when_hyprlock_loses_system_auth(self):
        text = (PAM / "hyprlock").read_text()
        for label, bad in (("commented out", SYSTEM_AUTH.sub("# auth include system-auth", text)),
                           ("only account/session left", SYSTEM_AUTH.sub("auth required pam_deny.so", text))):
            with self.subTest(label):
                self.assertNotEqual(bad, text)
                (self.src / "hyprlock").write_text(bad)
                r = self.run_block()
                self.assertEqual(r.returncode, 1)
                self.assertIn("does not include system-auth", r.stderr)

    def test_block_runs_after_the_profile_copy_and_never_names_greetd(self):
        text = BUILD.read_text()
        self.assertLess(text.index('"${PROFILE_SRC}/" "${STAGE}/"'), text.index(pam_block()))
        self.assertNotIn("greetd", pam_block())


if __name__ == "__main__":
    unittest.main()
