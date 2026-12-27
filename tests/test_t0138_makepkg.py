#!/usr/bin/env python3
"""T-0138 (VER-0327 point 3): makepkg makes of every PKGBUILD what tests/test_t0138_first_update.py looks at.

    python3 tests/test_t0138_makepkg.py

That test runs the functions of a PKGBUILD without makepkg, because makepkg for every package is too slow on a busy
machine. This one uses the real makepkg and compares: the same paths, kinds, modes, link targets, owners, dependencies
and backup files. The four packages tests/test_t0138_look_packages.py builds with makepkg are not built a second time
here, only one of them, for a backup list. Nothing on this machine is installed or changed.
"""
import concurrent.futures
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_first_update import extra, packages, quick, sources  # noqa: E402
from test_t0138_look_packages import PKGS, make, run_file  # noqa: E402


def contents(file):
    with tarfile.open(file) as t:
        info = t.extractfile(".PKGINFO").read().decode()
        rows = {m.name: (m.type, m.mode, m.linkname, m.uid, m.gid) for m in t if not m.name.startswith(".")}
    return rows, sorted(re.findall(r"^(?:depend|backup|arch) = .*$", info, re.M))


class RealMakepkg(unittest.TestCase):
    def test_the_same_package(self):
        work = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        self.addCleanup(shutil.rmtree, work)
        self.addCleanup(subprocess.run, ["chmod", "-R", "u+rwX", str(work)])      # makepkg closes its pkg folder when it fails
        (work / "out").mkdir()
        src = sources(work)
        names = [n for n in packages() if n not in PKGS or n == "nyxus-desktop-defaults"]
        self.assertGreater(len(names), 7)

        def both(n):
            return contents(quick(work, n)), contents(make(work, src, n, edit=extra(n), path="%s:" % (work / "stand-in")))
        self.maxDiff = 4000
        with concurrent.futures.ThreadPoolExecutor(4) as ex:
            for n, (fast, real) in zip(names, ex.map(both, names)):
                with self.subTest(n):
                    self.assertGreater(len(real[0]), 3)
                    self.assertEqual(fast, real)


if __name__ == "__main__":
    run_file()
