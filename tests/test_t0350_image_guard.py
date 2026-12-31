#!/usr/bin/env python3
"""T-0350: a fresh installation has the guard against a cut-off kernel update before its first update.

The staging step is cut out of iso-builder/build-iso.sh and run for real into a scratch folder. What it puts there is held
against what the nyxus-tools package installs, and against the paths the first update may take over.
The real thing, an installed image with the power cut in its first kernel update: docs/dev/KERNEL-POWERCUT-LAYER2.md.
Run: python3 tests/test_t0350_image_guard.py
"""
import fnmatch
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
BUILD = REPO / "iso-builder/build-iso.sh"
PKG = REPO / "packaging/nyxus-tools"
PROFILE = REPO / "iso-builder/profile"
FILES = {   # on the image: (source, mode)
    "usr/share/libalpm/hooks/59-nyxus-kernel-busy.hook": (PKG / "59-nyxus-kernel-busy.hook", 0o644),
    "usr/share/libalpm/hooks/99-nyxus-kernel-whole.hook": (PKG / "99-nyxus-kernel-whole.hook", 0o644),
    "usr/lib/nyxus/42_nyxus_kernel_guard": (PKG / "42_nyxus_kernel_guard", 0o755),
    "etc/grub.d/42_nyxus_kernel_guard": (PKG / "42_nyxus_kernel_guard", 0o755),
    "usr/lib/systemd/system/nyxus-kernel-repair.service": (PKG / "nyxus-kernel-repair.service", 0o644),
}
LINK = "usr/lib/systemd/system/multi-user.target.wants/nyxus-kernel-repair.service"


def step():
    text = BUILD.read_text()
    m = re.search(r'^_guard="\$\{REPO_ROOT\}/packaging/nyxus-tools"$.*?^log "staged the guard[^\n]*$', text, re.M | re.S)
    assert m, "build-iso.sh has no step that stages the guard"
    return m.group(0), m.start(), text


def run(stage, helper=True, repo=REPO):
    if helper:
        d = stage / "airootfs/usr/local/libexec"
        d.mkdir(parents=True)
        subprocess.run(["install", "-m755", REPO / "libexec/nyxus-kernel-guard", d], check=True)
    head = 'set -Eeuo pipefail\nlog() { echo "$*"; }\ndie() { echo "DIED: $*" >&2; exit 1; }\n'
    return subprocess.run(["bash", "-c", head + step()[0]], capture_output=True, text=True,
                          env={"PATH": "/usr/bin", "REPO_ROOT": str(repo), "STAGE": str(stage)})


class Image(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory(prefix="t350.")
        self.addCleanup(d.cleanup)
        self.t = Path(d.name)
        self.root = self.t / "airootfs"

    def test_everything_is_there_and_is_the_packages_own(self):
        r = run(self.t)
        self.assertEqual(r.returncode, 0, r.stderr)
        for name, (src, mode) in FILES.items():
            f = self.root / name
            self.assertEqual(f.read_bytes(), src.read_bytes(), name)
            self.assertEqual(f.stat().st_mode & 0o777, mode, name)
        self.assertEqual(os.readlink(self.root / LINK), "../nyxus-kernel-repair.service")
        self.assertTrue((self.root / LINK).resolve().is_file())
        there = {str(p.relative_to(self.root)) for p in self.root.rglob("*") if p.is_file() or p.is_symlink()}
        self.assertEqual(there, set(FILES) | {LINK, "usr/local/libexec/nyxus-kernel-guard"})

    def test_what_the_hooks_and_the_unit_call_is_on_the_image(self):
        run(self.t)
        called = set()
        for f in list(FILES)[:2] + list(FILES)[4:]:
            called |= set(re.findall(r"^Exec(?:Start)?\s*=\s*(\S+)", (self.root / f).read_text(), re.M))
        self.assertEqual(called, {"/usr/local/libexec/nyxus-kernel-guard"})
        self.assertTrue(os.access(self.root / "usr/local/libexec/nyxus-kernel-guard", os.X_OK))

    def test_without_the_helper_the_bake_stops(self):
        r = run(self.t, helper=False)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("nyxus-kernel-guard is not staged", r.stderr)

    def test_a_missing_part_stops_the_bake(self):
        for gone in ("59-nyxus-kernel-busy.hook", "99-nyxus-kernel-whole.hook", "42_nyxus_kernel_guard", "nyxus-kernel-repair.service"):
            with self.subTest(gone), tempfile.TemporaryDirectory(prefix="t350.") as d:
                d = Path(d)
                (d / "repo/packaging/nyxus-tools").mkdir(parents=True)
                for f in PKG.iterdir():
                    if f.is_file() and f.name != gone:
                        (d / "repo/packaging/nyxus-tools" / f.name).write_bytes(f.read_bytes())
                self.assertNotEqual(run(d / "s", repo=d / "repo").returncode, 0)

    def test_it_runs_after_the_helpers_are_staged(self):
        _, at, text = step()
        self.assertLess(text.index('log "staged $(find "${REPO_ROOT}/libexec"'), at)
        self.assertLess(at, text.index('_execchk="${REPO_ROOT}/scripts/check-exec-bits.py"'))
        self.assertLess(at, text.index('\nmkarchiso -v'))


class Fits(unittest.TestCase):
    def test_the_same_places_as_in_the_package(self):
        text = (PKG / "PKGBUILD").read_text()
        for line in (
            'install -Dm644 -t "${pkgdir}/usr/share/libalpm/hooks" packaging/nyxus-tools/{80-nyxus-signin,90-nyxus-startup,59-nyxus-kernel-busy,99-nyxus-kernel-whole}.hook',
            'install -Dm755 -t "${pkgdir}/usr/lib/nyxus" packaging/nyxus-tools/42_nyxus_kernel_guard',
            'install -Dm644 -t "${pkgdir}/usr/lib/systemd/system" packaging/nyxus-tools/nyxus-kernel-repair.service',
            'ln -s ../nyxus-kernel-repair.service "${pkgdir}/usr/lib/systemd/system/multi-user.target.wants/nyxus-kernel-repair.service"',
        ):
            self.assertIn(line, text)

    def test_the_first_update_may_take_every_file_over(self):
        """pacman stops the whole update at a file it does not own, unless --overwrite names it."""
        lists = {
            "bin/nyxus-update": r"^ADOPT_GLOBS=\((.*?)^\)",
            "libexec/nyxus-updater-helper": r"^ADOPT_GLOBS = \((.*?)^\)",
        }
        # the package owns no file in /etc/grub.d: nothing to take over there
        owned = [f for f in list(FILES) + [LINK, "usr/local/libexec/nyxus-kernel-guard"] if not f.startswith("etc/grub.d/")]
        self.assertEqual(len(owned), 6)
        self.assertNotIn("grub.d/", "".join(re.findall(r"^\s*install .*$", (PKG / "PKGBUILD").read_text(), re.M)))
        for name, pattern in lists.items():
            globs = re.findall(r"""['"](/[^'"]+)['"]""", re.search(pattern, (REPO / name).read_text(), re.M | re.S).group(1))
            self.assertGreater(len(globs), 20, name)
            for f in owned:
                self.assertTrue(any(fnmatch.fnmatchcase("/" + f, g) for g in globs), "%s does not take over /%s" % (name, f))

    def test_mkarchiso_keeps_them_executable(self):
        """It drops every mode; only the paths in file_permissions get theirs back."""
        text = (PROFILE / "profiledef.sh").read_text()
        for name, (_, mode) in FILES.items():
            entry = '["/%s"]="0:0:755"' % name
            (self.assertIn if mode == 0o755 else self.assertNotIn)(entry, text)

    def test_the_installer_makes_the_menu_with_it_in(self):
        """/etc/grub.d comes with unpackfs; grub-mkconfig is run by the bootloader step, after the kernels are in /boot."""
        seq = (PROFILE / "airootfs/etc/calamares/settings.conf").read_text()
        at = [seq.index("      - %s\n" % s) for s in ("unpackfs", "shellprocess@copykernel", "shellprocess@initramfs", "grubcfg", "bootloader")]
        self.assertEqual(at, sorted(at))
        self.assertRegex((PROFILE / "airootfs/etc/calamares/modules/bootloader.conf").read_text(), r'(?m)^grubMkconfig: "grub-mkconfig"')

    def test_nothing_happens_on_the_live_system(self):
        g = (REPO / "libexec/nyxus-kernel-guard").read_text()
        self.assertIn("[[ ! -d /run/archiso ]] || exit 0", g)
        self.assertEqual(g.count("! point || exit 0"), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
