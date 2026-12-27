#!/usr/bin/env python3
"""T-0159: an account made from the image runs the system desktop, which updates reach, and nothing needs its own copy.

    python3 tests/test_t0159_system_desktop.py

Runs build-iso.sh's own staging lines into a throw-away folder, drops and replays the file modes the way mkarchiso does,
and compares the result with the nyxus-shell package. useradd makes an account from the staged skeleton, the real
updater takes the image's files over, and the tools and the Ctrl+Alt+Delete line of hyprland.conf run in a box where
that desktop is the system's. No root, no bake; nothing on this machine is installed or changed.
"""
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
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_first_update import quick, sources  # noqa: E402
from test_t0138_look_packages import REPO, run_file  # noqa: E402
from test_t0138_updater import ONE, Computer  # noqa: E402

BUILD = (REPO / "iso-builder/build-iso.sh").read_text()
SYS = "usr/share/nyxus/quickshell"
STUBS = 'die() { echo "DIE: $*" >&2; exit 9; }\nlog() { :; }\n'
# What /usr/bin/mkarchiso does to the staged tree: modes are dropped, then file_permissions is replayed.
MKARCHISO = r'''
declare -A file_permissions=()
cp -af --no-preserve=ownership,mode -- "$1/airootfs/." "$2"; . "$1/profiledef.sh"
for f in "${!file_permissions[@]}"; do
  IFS=: read -ra p <<< "${file_permissions[$f]}"
  [[ -e "$2$f" ]] || continue
  if [[ "${f: -1}" == / ]]; then chmod -fR -- "${p[2]}" "$2$f"; else chmod -f -- "${p[2]}" "$2$f"; fi
done
'''
# The Ctrl+Alt+Delete line of Nyxus 1.0, which stays in an account's own hyprland.conf for ever.
OLD_KEY = "~/.config/quickshell/scripts/nyxus-session-end security"


def between(start, end):
    a = BUILD.index(start) + len(start)
    return BUILD[a:BUILD.index(end, a)]


def key():
    line = re.search(r"(?m)^bind = CTRL ALT, *Delete, *exec, (.*?)   #", (REPO / "hypr/hyprland.conf").read_text())
    return line.group(1)


def tree(top):
    """{path: (kind, mode or link target)} of everything below TOP"""
    out = {}
    for p in top.rglob("*"):
        kind = "l" if p.is_symlink() else "d" if p.is_dir() else "f"
        out[str(p.relative_to(top))] = (kind, os.readlink(p) if kind == "l" else p.stat().st_mode & 0o7777)
    return out


class SystemDesktop(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = pathlib.Path(tempfile.mkdtemp(prefix="t0159-")).resolve()
        cls.addClassCleanup(shutil.rmtree, cls.work)
        stage = cls.work / "bake/profile"
        stage.mkdir(parents=True)
        shutil.copy(REPO / "iso-builder/profile/profiledef.sh", stage)
        lines = (between("would fall back\"\ndone\n", "# ── the login screen ──")
                 + 'for f in hypr gtk-3.0 gtk-4.0; do mkdir -p "${STAGE}/airootfs/etc/skel/.config"; done\n'
                 + 'rsync -a --exclude walls "${REPO_ROOT}/hypr/" "${STAGE}/airootfs/etc/skel/.config/hypr/"\n'
                 + "for gtkdir in gtk-3.0 gtk-4.0; do" + between("\nfor gtkdir in gtk-3.0 gtk-4.0; do", "# A gate, not a hope."))
        r = subprocess.run(["bash", "-c", "set -euo pipefail\n" + STUBS + lines], capture_output=True, text=True,
                           env={"PATH": "/usr/bin", "REPO_ROOT": str(REPO), "STAGE": str(stage), "WORKDIR": str(cls.work / "bake"), "LC_ALL": "C.UTF-8"})
        assert r.returncode == 0, r.stdout + r.stderr
        cls.stage, cls.image = stage, cls.work / "image"
        cls.image.mkdir()
        subprocess.run(["bash", "-euc", "umask 022\n" + MKARCHISO, "_", str(stage), str(cls.image)], check=True)
        (cls.work / "out").mkdir()
        sources(cls.work)
        cls.package = quick(cls.work, "nyxus-shell")
        cls.unpacked = cls.work / "unpacked"
        with tarfile.open(cls.package) as t:
            t.extractall(cls.unpacked, filter="tar")

    # ── the image ────────────────────────────────────────────────────────────────────────────────────────

    def test_the_image_has_what_the_package_has(self):
        have, want = tree(self.image), {p: v for p, v in tree(self.unpacked).items() if p != ".PKGINFO"}
        self.assertGreater(len(want), 900)
        self.assertEqual({p: (v, have.get(p)) for p, v in want.items() if have.get(p) != v}, {}, "path: (package, image)")
        desktop = {p for p in have if not p.startswith("etc/skel") and p != "etc/skel"}
        self.assertEqual(desktop - set(want), set())
        for p, (kind, _) in want.items():
            if kind == "f" and p.startswith(SYS):
                self.assertEqual((self.image / p).read_bytes(), (REPO / "quickshell" / p[len(SYS) + 1:]).read_bytes(), p)
        self.assertEqual(os.readlink(self.image / "etc/xdg/quickshell"), "/" + SYS)
        self.assertFalse(os.path.lexists(self.image / "etc/skel/.config/quickshell"))
        self.assertFalse([p for p in ("tests", "archive", "i18n/loader") if (self.image / SYS / p).exists()])

    def test_every_program_can_be_started_and_no_picture_can(self):
        r = subprocess.run([sys.executable, "-I", REPO / "scripts/check-exec-bits.py", self.stage / "profiledef.sh", self.stage / "airootfs"],
                           capture_output=True, text=True)
        self.assertEqual([x for x in r.stderr.splitlines() if "quickshell" in x], [])
        self.assertTrue(os.access(self.image / SYS / "scripts/nyxus-session-end", os.X_OK))
        self.assertFalse(os.access(self.image / SYS / "textures/crystal-well.png", os.X_OK))

    # ── the account ──────────────────────────────────────────────────────────────────────────────────────

    def account(self):
        """A home folder useradd made from the image's skeleton. (Uid 0 of the pretend root is all it can give files to.)"""
        root = pathlib.Path(tempfile.mkdtemp(dir=self.work))
        shutil.copytree(self.image / "etc/skel", root / "etc/skel", symlinks=True)
        (root / SYS).parent.mkdir(parents=True)
        shutil.copytree(self.image / SYS, root / SYS, symlinks=True)
        (root / "home").mkdir()
        for n, text in (("passwd", "root:x:0:0::/root:/bin/sh\n"), ("group", "root:x:0:\n"), ("shadow", "root:*:1::::::\n"), ("gshadow", "root:*::\n"), ("login.defs", "")):
            (root / "etc" / n).write_text(text)
        r = subprocess.run(["unshare", "-r", "useradd", "-P", root, "-k", root / "etc/skel", "-m", "-o", "-u", "0", "-g", "0", "-s", "/bin/sh", "anna"], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue((root / "home/anna/.config/hypr/hyprland.conf").is_file())
        return root / "home/anna"

    def box(self, home, code, *args):
        """CODE in a shell of that account, on a system that has the image's desktop. qs only writes down what it is asked."""
        stub = self.work / "stub"
        stub.mkdir(exist_ok=True)
        (stub / "qs").write_text('#!/bin/sh\necho "$*" >> "$HOME/asked"; echo open\n')
        (stub / "qs").chmod(0o755)
        r = subprocess.run(["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--bind", self.work, self.work,
                            "--overlay-src", "/usr/share", "--overlay-src", self.image / "usr/share", "--tmp-overlay", "/usr/share",
                            "--ro-bind", self.image / SYS, "/" + SYS,
                            "--overlay-src", "/etc/xdg", "--overlay-src", self.image / "etc/xdg", "--tmp-overlay", "/etc/xdg",
                            "--unshare-pid", "--unshare-net", "--die-with-parent", "sh", "-c", code, "sh", *args],
                           env={"PATH": "%s:%s/bin:/usr/bin" % (stub, REPO), "HOME": str(home), "LC_ALL": "C.UTF-8"}, capture_output=True, text=True)
        return r.returncode, r.stdout, r.stderr

    def mode(self, home):
        return json.loads(self.box(home, "nyxus-shell-mode status --json")[1])["mode"]

    def own(self, home):
        """A desktop of its own, as every 1.0 account has: its session script is told from the system's by what it asks."""
        shutil.copytree(self.image / SYS, home / ".config/quickshell", symlinks=True, dirs_exist_ok=True)
        (home / ".config/quickshell/scripts/nyxus-session-end").write_text('#!/bin/sh\necho "own copy: $*" >> "$HOME/asked"\n')

    def press(self, home, line):
        (home / "asked").unlink(missing_ok=True)
        rc, out, err = self.box(home, line)
        return (home / "asked").read_text() if (home / "asked").exists() else "nothing: %s %s" % (rc, err)

    def test_a_new_account_runs_the_system_desktop(self):
        home = self.account()
        self.assertEqual(self.mode(home), "system")
        self.assertEqual(self.box(home, "nyxus-shell-path")[1], "/etc/xdg/quickshell\n")
        self.assertEqual(self.press(home, key()), "ipc call security open\n")
        look = "import importlib.machinery as m; s = m.SourceFileLoader('s', '%s').load_module().System()" % (REPO / "bin/nyxus-shield")
        for root in (False, True):          # the Security page as the person, the daemon as root
            out = self.box(home, 'python3 -B -W ignore -c "$1"', look + "; s.is_root = %s; print(s.privacy_watch())" % root)
            self.assertEqual(out[1], "/%s/privacy-watch.py\n" % SYS, out)
        self.assertNotIn("no shell.qml", self.box(home, "nyxus-verify-installed")[1])
        gold = home / ".nyxus/look-lock/files"
        gold.mkdir(parents=True)
        shutil.copy(REPO / "quickshell/FaceSlab.qml", gold)
        self.assertEqual(self.box(home, "nyxus-look-guard --check")[0], 0)

    def test_the_picture_the_gtk_settings_name_is_there(self):
        r = subprocess.run([sys.executable, "-I", REPO / "scripts/check-gtk-css.py", self.stage / "airootfs/etc/skel/.config"], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)
        css = self.account() / ".config/gtk-4.0/gtk.css"
        names = re.findall(r'^ .*url\("([^"]*quickshell[^"]*)"\)', css.read_text(), re.M)
        self.assertEqual(len(names), 1)
        self.assertTrue((css.parent / names[0]).is_file(), names)

    def test_an_own_copy_is_what_it_was(self):
        home = self.account()
        self.own(home)
        self.assertEqual(self.mode(home), "own")
        self.assertEqual(self.box(home, "nyxus-shell-path")[1], "%s/.config/quickshell\n" % home)
        for line in (OLD_KEY, key()):
            self.assertEqual(self.press(home, line), "own copy: security\n", line)

    def test_a_1_0_account_that_changes_to_the_system_desktop(self):
        """Its hyprland.conf and gtk.css are its own and keep naming ~/.config/quickshell."""
        home = self.account()
        self.own(home)
        self.assertEqual(self.box(home, "nyxus-shell-mode use-system")[0], 0)
        kept = list((home / ".config").glob("quickshell.own-*"))
        self.assertEqual(len(kept), 1)
        self.assertEqual(tree(kept[0]).keys(), tree(self.image / SYS).keys())
        for _ in range(2):
            self.assertEqual(self.mode(home), "system")
            self.assertEqual(self.box(home, "nyxus-shell-path")[1], "/etc/xdg/quickshell\n")
            for line in (OLD_KEY, key()):
                self.assertEqual(self.press(home, line), "ipc call security open\n", line)
            self.assertEqual(self.box(home, "test -s ~/.config/gtk-4.0/../quickshell/textures/crystal-well.png")[0], 0)
            self.assertEqual({v[0] for v in tree(home / ".config/quickshell").values()}, {"d", "l"})
            self.assertIn("Already", self.box(home, "nyxus-shell-mode use-system")[1])     # asked again: the same
        self.assertEqual(list((home / ".config").glob("quickshell.own-*")), kept)
        # and back to a copy of its own, whole, with no link left in it
        rc, out, err = self.box(home, "nyxus-shell-mode use-own")
        self.assertEqual((rc, err), (0, ""))
        self.assertEqual((self.mode(home), tree(home / ".config/quickshell")), ("own", tree(self.image / SYS)))

    # ── who asks for the desktop's files ─────────────────────────────────────────────────────────────────

    LOCK_QS = """#!/bin/sh
# a lock process that was started from $RUNS: like the real one, asked by any other path it is "not running"
case "$*" in
  "list --all") printf 'Instance x:\n  Process ID: 77\n  Config path: %s\n  Display connection: wayland/wl-t\n' "$RUNS" ;;
  "-p $RUNS ipc call lock ready"|"ipc --pid 77 call lock ready") echo ready ;;
  *) echo "No running instances for that path" ;;
esac
"""

    def both(self):
        """(name, home, folder of its desktop): an account on the system desktop, one with its own copy, one that changed."""
        system, own, changed = self.account(), self.account(), self.account()
        self.own(own)
        self.own(changed)
        self.assertEqual(self.box(changed, "nyxus-shell-mode use-system")[0], 0)
        return ("system", system, "/etc/xdg/quickshell"), ("own copy", own, "%s/.config/quickshell" % own), ("changed", changed, "/etc/xdg/quickshell")

    def test_the_lock_guard_asks_the_lock_that_runs(self):
        for name, home, there in self.both():
            (home / "b").mkdir()
            (home / "b/qs").write_text(self.LOCK_QS)
            (home / "b/qs").chmod(0o755)
            ask = 'export PATH="$HOME/b:$PATH" WAYLAND_DISPLAY=wl-t XDG_RUNTIME_DIR="$HOME" RUNS="$1"; nyxus-lock-guard --engine'
            with self.subTest(name):
                self.assertEqual(self.box(home, "nyxus-shell-path lock-shell.qml")[1], there + "/lock-shell.qml\n", "where nyxus-lock-shell starts it")
                self.assertEqual(self.box(home, ask, there + "/lock-shell.qml")[1], "shell\n")
            with self.subTest(name + ", the lock still runs from before the change"):
                self.assertEqual(self.box(home, ask, "/somewhere/else/lock-shell.qml")[1], "shell\n")
            with self.subTest(name + ", no lock runs"):
                self.assertEqual(self.box(home, ask, "/somewhere/else/other.qml")[1], "hyprlock\n")

    def test_the_terminal_the_wallpapers_and_help_find_their_files(self):
        for name, home, there in self.both():
            (home / "b").mkdir()
            (home / "b/ghostty").write_text('#!/bin/sh\necho "$*"\n')
            (home / "b/ghostty").chmod(0o755)
            walls = home / ".config/hypr/walls"
            walls.mkdir(parents=True)
            for w in ("suxyn-twin-moons", "taken-out-of-the-set"):
                (walls / (w + ".png")).write_text("x")
            say = 'export PATH="$HOME/b:$PATH"; '
            with self.subTest(name):
                rc, out, err = self.box(home, say + """python3 "$1/terminal-io.py" profile-save '{"id": "big", "name": "Big", "size": 20}' >&2; nyxus-terminal --profile big""", there)
                self.assertNotIn("not available", err)
                self.assertIn("big", out)
                offered = {x.split("\t")[0] for x in self.box(home, "nyxus-wallpaper-ctl list")[1].splitlines()}
                self.assertIn("suxyn-twin-moons", offered)
                self.assertNotIn("taken-out-of-the-set", offered)
                self.assertTrue(self.box(home, "nyxus-rotate-walls print")[1].strip(), "it falls back to the set")
                rc, out, err = self.box(home, "nyxus-help --list")
                self.assertEqual((rc, err), (0, ""))
                self.assertGreater(len(out), 200)

    def test_a_file_of_the_persons_is_never_taken_for_a_link_of_ours(self):
        for name, make in (("a file", lambda p: p.write_text("mine")), ("a link of their own", lambda p: p.symlink_to("/etc/hostname"))):
            with self.subTest(name):
                home = self.account()
                (home / ".config/quickshell/scripts").mkdir(parents=True)
                make(home / ".config/quickshell/scripts/nyxus-session-end")
                before = tree(home / ".config/quickshell")
                self.assertEqual(self.box(home, "nyxus-shell-mode use-own")[0], 4)
                self.assertEqual(tree(home / ".config/quickshell"), before)
                self.assertEqual(self.box(home, "nyxus-shell-mode use-system")[0], 0)
                self.assertEqual([tree(p) for p in (home / ".config").glob("quickshell.own-*")], [before])


class TheUpdater(Computer):
    def test_the_first_update_takes_the_desktop_over(self):
        SystemDesktop.setUpClass()
        self.addCleanup(SystemDesktop.doClassCleanups)
        for p in ("etc", "usr"):
            shutil.copytree(SystemDesktop.image / p, self.root / p, symlinks=True, dirs_exist_ok=True)
        before = tree(self.root / SYS)
        self.release({"nyxus-tools": ONE["nyxus-tools"], "quickshell": ("1", ["usr/lib/qs"], []), "python": ("1", ["usr/lib/py"], [])})
        channel = self.t / "channel"
        shutil.copy(SystemDesktop.package, channel / "nyxus-shell-1-1-any.pkg.tar")
        subprocess.run(["repo-add", "-q", "nyxus.db.tar.gz", "nyxus-shell-1-1-any.pkg.tar"], cwd=channel, check=True, capture_output=True)
        out = self.update("nyxus-tools", "nyxus-shell")
        self.assertNotRegex(out, "LEFT OUT|exists in filesystem|pacnew|pacsave")
        self.assertEqual(self.have().get("nyxus-shell"), "1")
        self.assertEqual(tree(self.root / SYS), before)
        self.assertEqual(sorted(str(p.relative_to(self.root)) for p in self.root.rglob("quickshell")), ["etc/xdg/quickshell", SYS], "one desktop, no second copy")
        self.assertEqual([p for p in self.root.rglob("*.pac*") if p.suffix in (".pacnew", ".pacsave")], [])
        files = next((self.root / "var/lib/pacman/local").glob("nyxus-shell-*/files")).read_text().splitlines()
        self.assertEqual([p for p, v in before.items() if v[0] != "d" and SYS + "/" + p not in files], [], "the package owns every file of it")
        self.update()

    def test_the_gtk_settings_of_the_image_are_the_packages_and_a_later_version_arrives(self):
        SystemDesktop.setUpClass()
        self.addCleanup(SystemDesktop.doClassCleanups)
        css, name = "etc/skel/.config/gtk-4.0/gtk.css", "nyxus-desktop-defaults"
        image = (SystemDesktop.image / css).read_bytes()
        for sub in ("gtk-3.0", "gtk-4.0"):          # sources() empties big files
            shutil.copy(REPO / sub / "gtk.css", SystemDesktop.work / "tree/nyxus" / sub / "gtk.css")
        package = quick(SystemDesktop.work, name)
        with tarfile.open(package) as t:
            self.assertEqual(t.extractfile(css).read(), image, "the image and the package have the same bytes")
        for sub in ("gtk-3.0", "gtk-4.0"):
            shutil.copytree(SystemDesktop.image / "etc/skel/.config" / sub, self.root / "etc/skel/.config" / sub)
        channel, tools = self.t / "channel", {"nyxus-tools": ONE["nyxus-tools"]}

        def offer(ver, edit):
            """The real package as version VER, its gtk.css changed by EDIT."""
            self.release(tools)
            f = channel / ("%s-%s-1-any.pkg.tar" % (name, ver))
            with tarfile.open(package) as old, tarfile.open(f, "w") as new:
                for m in old:
                    data = old.extractfile(m).read() if m.isreg() else None
                    if m.name == css:
                        data = edit(data)
                    elif m.name == ".PKGINFO":
                        data = data.replace(b"pkgver = 1-1", b"pkgver = %s-1" % ver.encode())
                    if data is not None:
                        m.size = len(data)
                    new.addfile(m, io.BytesIO(data) if data is not None else None)
            subprocess.run(["repo-add", "-q", "nyxus.db.tar.gz", f.name], cwd=channel, check=True, capture_output=True)
            os.utime(channel / "nyxus.db.tar.gz", (self.day * 86400,) * 2)
        offer("1", lambda d: d)
        out = self.update("nyxus-tools", name)
        self.assertNotRegex(out, "edited here|pacnew|pacsave|LEFT OUT")
        self.assertEqual((self.root / css).read_bytes(), image)
        offer("2", lambda d: d + b"/* release 2 */\n")
        out = self.update()
        self.assertNotRegex(out, "edited here|pacnew|pacsave")
        self.assertEqual((self.root / css).read_bytes(), image + b"/* release 2 */\n")
        self.assertEqual([p for p in self.root.rglob("*.pac*") if p.suffix in (".pacnew", ".pacsave")], [])


if __name__ == "__main__":
    run_file()
