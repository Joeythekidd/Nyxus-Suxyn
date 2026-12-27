#!/usr/bin/env python3
"""T-0138 (VER-0338): the first update of a 1.0 install may be cut off at any file, and still goes through later.

    python3 tests/test_t0138_cut_off.py            a sample of the places, about a minute
    T0138_CUTS=all python3 tests/test_t0138_cut_off.py    every one of them

A computer that goes off while pacman unpacks has the files up to that one, the next one maybe empty, and an entry in
pacman's list without its description. For every such place in the first Nyxus packages this lays out that state over the
files of the 2026.12.20 image, runs the updater that is there then without a network, and again with one: with the same
release, or with a newer one. The second try has to go through and leave every package whole. The updaters, the
packages and pacman are the real ones; pacman works in throw-away folders. Nothing on this machine is changed.
"""
import concurrent.futures
import io
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_first_update import V1_ADOPTS, helper_list, quick, sources, unowned  # noqa: E402
from test_t0138_look_packages import IMAGES, REPO, run_file  # noqa: E402
from test_t0138_updater import PACMAN  # noqa: E402

IMAGE = "2026.12.20"
REAL = ("nyxus-keyring", "nyxus-tools", "nyxus-settings-defaults")       # in the order pacman unpacks them
STAND_INS = [n for n in (*V1_ADOPTS, *helper_list("LOOK")) if n not in REAL]
PAIR = ("bin/nyxus-update", "libexec/nyxus-updater-helper")
SAMPLE = 42


def package(file, name, ver, members, depends=()):
    """members: (TarInfo, content or None)"""
    info = "pkgname = %s\npkgver = %s-1\npkgdesc = x\nbuilddate = 1\npackager = x\nsize = 1\narch = any\n" % (name, ver)
    info += "".join("depend = %s\n" % d for d in depends)
    with tarfile.open(file, "w") as t:
        i = tarfile.TarInfo(".PKGINFO")
        i.size = len(info)
        t.addfile(i, io.BytesIO(info.encode()))
        for i, data in members:
            t.addfile(i, io.BytesIO(data) if data is not None else None)


def channel(folder, packages):
    folder.mkdir(parents=True)
    for name, ver, members, depends in packages:
        package(folder / ("%s-%s-1-any.pkg.tar" % (name, ver)), name, ver, members, depends)
    subprocess.run(["repo-add", "-q", "nyxus.db.tar.gz", *sorted(p.name for p in folder.glob("*.pkg.tar"))], cwd=folder, check=True, capture_output=True)
    os.utime(folder / "nyxus.db.tar.gz", (int(packages[0][1]) * 86400,) * 2)


def one_file(path):
    rows = []
    for folder in reversed(pathlib.PurePath(path).parents[:-1]):
        i = tarfile.TarInfo(str(folder))
        i.type, i.mode = tarfile.DIRTYPE, 0o755
        rows.append((i, None))
    i = tarfile.TarInfo(path)
    i.size = 2
    return rows + [(i, b"x\n")]


class Computer:
    """A root folder, and the programs in it run as the pretend root of `unshare -r`."""

    def __init__(self, base, root, channels):
        self.root, self.channels = root, channels
        subprocess.run(["cp", "-al", str(base), str(root)], check=True)
        (root / "pacman.conf").unlink()
        (root / "pacman.conf").write_text("[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\nDisableSandbox\n"
                                          "[nyxus]\nServer = file://%s/channel\n" % root)
        (root / "usr/bin/pacman").write_text(PACMAN % {"root": root})
        (root / "usr/bin/pacman").chmod(0o755)

    def network(self, release):
        link = self.root / "channel"
        if link.is_symlink():
            link.unlink()
        if release:
            link.symlink_to(self.channels / release)

    def put(self, member, data):
        p = self.root / member.name
        if member.isdir():
            p.mkdir(parents=True, exist_ok=True)
            return
        if os.path.lexists(p):
            p.unlink()                  # never written through: the file is a hard link to the one of the image
        if member.issym():
            p.symlink_to(member.linkname)
        else:
            p.write_bytes(data)
            p.chmod(member.mode)

    def entry(self, name, whole, names=()):
        d = self.root / "var/lib/pacman/local" / (name + "-1-1")
        d.mkdir()
        (d / "mtree").write_text("x")
        if whole:
            (d / "desc").write_text("%%NAME%%\n%s\n\n%%VERSION%%\n1-1\n\n%%BASE%%\n%s\n\n%%ARCH%%\nany\n\n%%VALIDATION%%\nnone\n\n" % (name, name))
            (d / "files").write_text("%FILES%\n" + "".join(n + "\n" for n in names) + "\n")

    def script(self, name, function, *args):
        """A function of the package's .install script, for this root."""
        text = (REPO / "packaging" / name / (name + ".install")).read_text()
        if function + "()" in text:
            subprocess.run(["bash", "-uc", 'source "$1"; shift; "$@"', "_", str(REPO / "packaging" / name / (name + ".install")), function, *args, str(self.root)],
                           check=True, capture_output=True, env={"PATH": "%s:/usr/bin" % (self.root / "stand-in")})

    def real(self, path):
        p = self.root / path
        return self.root / os.readlink(p).lstrip("/") if p.is_symlink() else p

    def update(self, *options):
        """What /usr/local/bin/nyxus-update of this computer does, with every path of a system in the root folder."""
        text = re.sub(r"(?<![\w/.}])/(usr/(?:local|lib/nyxus|share/nyxus)|var/lib|opt|etc/pacman)", str(self.root) + r"/\1", self.real("usr/local/bin/nyxus-update").read_text())
        text, n = re.subn(r"(while IFS=\$'\\t' read -r n k p; do\n)", r'\1p="%s${p}"\n' % self.root, text)       # paths in a file it reads
        assert n or "left_out()" not in text
        (self.root / "updater").write_text(text)
        r = subprocess.run(["unshare", "-r", "bash", str(self.root / "updater"), *(options or ("--yes", "--no-snapshot", "--no-verify", "--ignore-pin"))],
                           env={"PATH": "%s:%s:/usr/bin" % (self.root / "stand-in", self.root / "usr/bin"), "LC_ALL": "C.UTF-8", "HOME": str(self.root),
                                "NYXUS_HELPER_TEST_ROOT": str(self.root)}, stdin=subprocess.DEVNULL, capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr

    def boot(self):
        """What nyxus-tools-repair.service runs, in a process list of its own, with the lock from before this start."""
        lock = self.root / "var/lib/pacman/db.lck"
        lock.touch()
        os.utime(lock, (time.time() - time.clock_gettime(time.CLOCK_BOOTTIME) - 60,) * 2)
        r = subprocess.run(["unshare", "-rpf", "--mount-proc", "--kill-child", sys.executable, "-I", str(self.root / "usr/lib/nyxus/repair/nyxus-updater-helper"), "finish"],
                           env={"PATH": "/usr/bin", "NYXUS_HELPER_TEST_ROOT": str(self.root)}, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        return r.returncode, r.stdout + r.stderr

    def entries(self):
        db = self.root / "var/lib/pacman/local"
        return {d.name: (d / "desc").exists() and (d / "files").exists() for d in db.iterdir() if d.is_dir()}


class CutOff(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        old = {}
        for p in PAIR:
            r = subprocess.run(["git", "-C", str(REPO), "show", IMAGES[IMAGE] + ":" + p], capture_output=True)
            if r.returncode:
                raise unittest.SkipTest("needs the commit history")
            old["usr/local/" + p] = r.stdout
        cls.t = pathlib.Path(tempfile.mkdtemp(prefix="t0138-")).resolve()
        cls.addClassCleanup(shutil.rmtree, cls.t)
        (cls.t / "out").mkdir()
        sources(cls.t)
        cls.members, depends = {}, {}
        for n in REAL:
            with tarfile.open(quick(cls.t, n)) as t:
                cls.members[n] = [(m, t.extractfile(m).read() if m.isreg() else None) for m in t if not m.name.startswith(".")]
                depends[n] = [d for d in re.findall(r"^depend = ([^<>=\n]+)", t.extractfile(".PKGINFO").read().decode(), re.M) if d.startswith("nyxus-")]
        tiny = [(n, one_file("opt/nyxus/" + n), ["nyxus-tools"]) for n in STAND_INS if n not in helper_list("LOOK")]
        tiny += [(n, one_file("usr/share/backgrounds/nyxus/" + n), []) for n in helper_list("LOOK")]
        for ver in ("1", "2"):
            channel(cls.t / "channels" / ver, [(n, ver, cls.members[n], depends[n]) for n in REAL] + [(n, ver, m, d) for n, m, d in tiny])
        # The image: the files these packages meet, the updater of 1.0, and no Nyxus package in pacman's list.
        cls.base = cls.t / "base"
        for d in ("usr/bin", "var/lib/pacman/local", "var/lib/pacman/sync", "var/tmp", "cache", "hooks", "gnupg", "stand-in", "etc", "opt/hyprland-0.56.2"):
            (cls.base / d).mkdir(parents=True)
        ours = {m.name for n in REAL for m, _ in cls.members[n]}
        for kind, path in unowned(IMAGE):
            path = path.lstrip("/")
            if path in ours and kind != "d":
                p = cls.base / path
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(old.get(path, b"image\n"))
                p.chmod(0o755)
        assert all((cls.base / p).read_bytes() == b for p, b in old.items())
        (cls.base / "pacman.conf").touch()
        (cls.base / "etc/pacman.conf").write_text("[nyxus]\n")
        (cls.base / "var/lib/pacman/local/ALPM_DB_VERSION").write_text("9\n")
        shutil.copy2(cls.t / "channels/1/nyxus.db.tar.gz", cls.base / "var/lib/pacman/sync/nyxus.db")
        (cls.base / "stand-in/checkupdates").write_text("#!/bin/bash\nexit 1\n")       # "could not list": the updater goes on
        (cls.base / "stand-in/pacman-conf").write_text("#!/bin/bash\necho /cache\n")
        for p in (cls.base / "stand-in").iterdir():
            p.chmod(0o755)

    def places(self):
        """(package, how many of its members are there), for every file; then the ones to try."""
        every = [(n, k) for n in REAL for k in range(len(self.members[n]) + 1) if k == len(self.members[n]) or not self.members[n][k][0].isdir()]
        if os.environ.get("T0138_CUTS") == "all":
            return every
        # Around the updater and its helper, where one package ends and at its first file; the rest evenly.
        near = {i + j for i, (n, k) in enumerate(every) for j in (0, 1)
                if k < len(self.members[n]) and os.path.basename(self.members[n][k][0].name) in ("nyxus-update", "nyxus-updater-helper")}
        near |= {i for i, (n, k) in enumerate(every) if k == len(self.members[n]) or i == 0 or every[i - 1][0] != n}
        step = len(every) / max(1, SAMPLE - len(near))
        return [every[i] for i in sorted(near | {int(i * step) for i in range(SAMPLE - len(near))}) if i < len(every)]

    def cut(self, where, release, empty):
        """The computer went off there. -> what went wrong, or None"""
        name, count = where
        c = Computer(self.base, self.t / ("root-%s-%d-%s" % (name, count, release)), self.t / "channels")
        c.network("1")
        for f in (self.t / "channels/1").glob("nyxus-keyring-*.pkg.tar"):
            shutil.copy(f, c.root / "cache")
        for n in REAL:
            stop = count if n == name else len(self.members[n])
            if n == "nyxus-keyring":
                c.script(n, "_nyxus_new_updater", "1-1")
            c.entry(n, n != name, [m.name + "/" * m.isdir() for m, _ in self.members[n]])
            for m, data in self.members[n][:stop]:
                c.put(m, data)
            if n == name:
                if empty and stop < len(self.members[n]) and self.members[n][stop][0].isreg():
                    c.put(self.members[n][stop][0], b"")
                break
        said = []
        for net in (*[None] * (3 if count % 8 == 0 else 1), release):       # it may fail more than once
            c.network(net)
            rc, out = c.update()
            said.append("-- network %s: exit %d\n%s" % (net, rc, out[-1500:]))
            if (rc == 0) != bool(net):
                return "\n".join(said)
        # Whatever the helper here did not know yet comes with the next one.
        rc, out = c.update()
        want = {"%s-%s-1" % (n, release): True for n in (*REAL, *STAND_INS)}
        r = subprocess.run(["unshare", "-r", str(c.root / "usr/bin/pacman"), "-Qkq"], capture_output=True, text=True)
        got = (rc, c.entries(), r.returncode, r.stdout + r.stderr, c.real("usr/local/bin/nyxus-update").read_bytes())
        if got != (0, want, 0, "", (REPO / "bin/nyxus-update").read_bytes()):
            return "\n".join(said) + "\nin the end: %s\n%s" % (got[:4], out[-1500:])
        shutil.rmtree(c.root)
        return None

    def test_the_update_goes_through_after_a_cut_at_any_file(self):
        places = self.places()
        self.assertGreater(len(places), 35)
        # With the same release and with a newer one, the file it stopped at missing or empty: in turns.
        jobs = [(p, "21"[i % 2], i // 2 % 2 == 0) for i, p in enumerate(places)]
        if os.environ.get("T0138_CUTS") == "all":
            jobs += [(p, "12"[i % 2], i // 2 % 2 == 1) for i, p in enumerate(places)]
        with concurrent.futures.ThreadPoolExecutor(4) as ex:
            bad = [(p, r, why) for (p, r, _), why in zip(jobs, ex.map(lambda j: self.cut(*j), jobs)) if why]
        at = ["%s, before %s, then release %s" % (n, (self.members[n] + [(tarfile.TarInfo("its description"), None)])[k][0].name, r) for (n, k), r, _ in bad]
        self.assertEqual(len(at), 0, "%s\n%d of %d places; the first:\n%s" % ("\n".join(at), len(bad), len(jobs), bad[0][2] if bad else ""))

    # ── what it says and counts afterwards ───────────────────────────────────────────────────────────────

    def updated(self, name):
        """A computer with everything of release 1, by today's updater."""
        c = Computer(self.base, self.t / name, self.t / "channels")
        c.network("1")
        for p in PAIR:
            member = tarfile.TarInfo("usr/local/" + p)
            member.mode = 0o755
            c.put(member, (REPO / p).read_bytes())
        self.pending(c)
        rc, out = c.update()
        self.assertEqual((rc, len(c.entries())), (0, len(REAL) + len(STAND_INS)), out)
        return c

    def pending(self, c, *lines):
        p = c.root / "stand-in/checkupdates"
        p.unlink()
        p.write_text("#!/bin/bash\n%s\n" % ("printf '%s\\n' " + " ".join("'%s'" % x for x in lines) if lines else "exit 2"))
        p.chmod(0o755)

    def test_a_look_package_that_stays_out_is_not_waiting(self):
        c = self.updated("look")
        link, news = c.root / "usr/share/backgrounds/nyxus", "nyxus-look 1-1 -> 2-1"
        link.rename(c.root / "elsewhere")
        link.symlink_to(c.root / "elsewhere")
        self.pending(c, news)
        c.network("2")
        rc, out = c.update()
        self.assertEqual(rc, 0, out)
        self.assertRegex(out, "nyxus-look is LEFT OUT")
        waiting = lambda: (c.update("--check"), json.loads(c.update("--json")[1])["count"])  # noqa: E731
        self.assertEqual(waiting(), ((0, ""), 0))
        out = c.update()[1]
        self.assertRegex(out, "Left out: nyxus-look. There is a link at /.*/backgrounds/nyxus,")
        self.assertNotIn("Updating packages", out)
        self.pending(c, news, "arch-thing 1-1 -> 2-1")
        self.assertEqual(waiting(), ((10, "arch-thing 1-1 -> 2-1\n"), 1))
        # The person puts the folder back: it waits again, and comes.
        link.unlink()
        (c.root / "elsewhere").rename(link)
        self.pending(c, news)
        self.assertEqual(waiting(), ((10, news + "\n"), 1))
        self.assertNotIn("LEFT OUT", c.update()[1])
        self.assertTrue(c.entries()["nyxus-look-2-1"])

    def test_up_to_date_is_not_said_over_a_half_unpacked_package(self):
        c = self.updated("half")
        (c.root / "var/lib/pacman/local/nyxus-media-1-1").mkdir()         # the channel here has no nyxus-media
        rc, out = c.update()
        self.assertNotRegex(out, "NYXUS packages.*up to date")
        self.assertIn("NYXUS packages: nyxus-media was cut off", out)
        (c.root / "var/lib/pacman/local/nyxus-media-1-1").rmdir()
        self.assertIn("NYXUS packages ([nyxus] channel): up to date.", c.update()[1])
        # The helper was stopped, too, when the entry was set aside: asked for again all the same.
        aside = c.root / "var/lib/nyxus/half-installed/nyxus-apps-1-1.123"
        aside.parent.mkdir(parents=True, exist_ok=True)
        (c.root / "var/lib/pacman/local/nyxus-apps-1-1").rename(aside)
        self.assertEqual(json.loads(c.update("--json")[1])["adopt"], ["nyxus-apps"])
        rc, out = c.update()
        self.assertEqual((rc, c.entries()["nyxus-apps-1-1"], aside.exists()), (0, True, False), out)


    # ── the computer went off, and the download was damaged as well ──────────────────────────────────────

    def test_without_the_download_and_a_network_the_next_update_repairs_it(self):
        """The updater is one of the files that are gone; the person still has one to run."""
        c = self.updated("damaged")
        c.network("2")
        subprocess.run(["unshare", "-r", str(c.root / "usr/bin/pacman"), "-Syw", "--noconfirm", "nyxus-tools"], check=True, capture_output=True)
        c.network(None)
        for f in (c.root / "cache").glob("nyxus-tools-2-*"):
            data = f.read_bytes()[:5000]                               # not in place: it may be a hard link
            f.unlink()
            f.write_bytes(data)
        for m, _ in self.members["nyxus-tools"]:
            if not m.isdir():
                (c.root / m.name).unlink()
        shutil.rmtree(c.root / "var/lib/pacman/local/nyxus-tools-1-1")
        rc, out = c.boot()
        self.assertEqual(rc, 1, out)
        self.assertRegex(out, "downloaded file was damaged when the computer went off, and it could not be downloaded again")
        self.assertRegex(out, "The login screen cannot start without it")
        for net in (None, "2"):
            c.network(net)
            rc, out = c.update()
            self.assertEqual(rc == 0, bool(net), out)
        r = subprocess.run(["unshare", "-r", str(c.root / "usr/bin/pacman"), "-Qkq"], capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stdout + r.stderr, c.entries()["nyxus-tools-2-1"]), (0, "", True))
        self.assertEqual(c.boot()[0], 0)

    def test_the_updater_says_that_another_program_is_at_it(self):
        c = self.updated("busy")
        self.pending(c, "nyxus-look 1-1 -> 2-1")
        lock = c.root / "var/lib/pacman/db.lck"
        lock.touch()
        rc, out = c.update()
        self.assertEqual((rc, lock.exists()), (75, True), out)
        self.assertIn("another program is installing software", out)
        self.assertNotIn("rollback", out)
        lock.unlink()
        self.assertEqual(c.update()[0], 0)


if __name__ == "__main__":
    run_file()
