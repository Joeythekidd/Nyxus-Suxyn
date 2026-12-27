#!/usr/bin/env python3
"""T-0157: every account has its Downloads, Music, Documents … folders, and an account that lost them gets them back once.

The real nyxus-session-start, sealed in bwrap with a throw-away home, then the real xdg-user-dirs-update the way dex runs
it once Hyprland is up. Each case in English and in German (the German locale is made here, in the temporary folder).
Another copy of the script can be tested with NYXUS_SESSION_START=/path.
Run: python3 tests/test_t0157_home_folders.py   (exit 0 = PASS, 77 = SKIP)
"""
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
START = pathlib.Path(os.environ.get("NYXUS_SESSION_START") or REPO / "bin/nyxus-session-start")
SKEL = REPO / "iso-builder/profile/airootfs/etc/skel"
NAMES = ("DESKTOP", "DOWNLOAD", "TEMPLATES", "PUBLICSHARE", "DOCUMENTS", "MUSIC", "PICTURES", "VIDEOS", "PROJECTS")
FOLDERS = {"en": "Desktop Downloads Templates Public Documents Music Pictures Videos Projects".split(),
           # xdg-user-dirs keeps a Desktop folder that is there already, and the skeleton brings one.
           "de": "Desktop Downloads Vorlagen Öffentlich Dokumente Musik Bilder Videos Projekte".split()}
LANG = {"en": "en_US.UTF-8", "de": "de_DE.UTF-8"}
# What /etc/skel had in 1.0; it is still there on a computer that was updated.
OLD_SKEL = "".join('XDG_%s_DIR="$HOME/%s"\n' % x for x in zip(NAMES[:8], FOLDERS["en"]))
# As the updater of xdg-user-dirs 0.20 left it after the first sign-in.
FAULT = "# This file is written by xdg-user-dirs-update\n" + "".join(
    'XDG_%s_DIR="$HOME/%s"\n' % (n, {"DESKTOP": "Desktop", "PROJECTS": "Projects"}.get(n, "")) for n in NAMES)
STUBS = ("dbus-update-activation-environment", "gsettings", "nyxus-publish-look", "nyxus-gpu-probe", "lspci", "nyxus-hypr-launch",
         "nyxus-safe-keycheck", "nyxus-compositor-gpu", "nyxus-resolve-home-paths", "nyxus-mono-audio")


class HomeFolders(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0157-"))
        cls.addClassCleanup(shutil.rmtree, cls.tmp)
        for lang in LANG.values():
            subprocess.run(["localedef", "-i", lang[:5], "-f", "UTF-8", str(cls.tmp / lang)], check=True)
        xdg = cls.tmp / "xdg"                     # the package's own defaults, whatever this computer's /etc says
        xdg.mkdir()
        (xdg / "user-dirs.conf").write_text("enabled=True\nfilename_encoding=UTF-8\n")
        (xdg / "user-dirs.defaults").write_text("".join("%s=%s\n" % x for x in zip(NAMES, FOLDERS["en"])))
        (cls.tmp / "bin").mkdir()
        for name in STUBS:
            cls.stub(cls.tmp / "bin" / name, "exit 1")
        cls.stub(cls.tmp / "bin/start-hyprland", 'ls "$HOME" > "$HOME/.started"')

    @staticmethod
    def stub(path, line):
        path.write_text("#!/bin/sh\n%s\n" % line)
        path.chmod(0o755)

    def home(self, dirs=None, folders=("Desktop",)):
        h = pathlib.Path(tempfile.mkdtemp(prefix="home-", dir=self.tmp))
        (h / ".config").mkdir()
        shutil.copytree(self.tmp / "bin", h / ".local/bin")
        for f in folders:
            (h / f).mkdir()
        if dirs is not None:
            (h / ".config/user-dirs.dirs").write_text(dirs)
        return h

    def run_in(self, h, lang, *cmd):
        r = subprocess.run(["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp",
                            "--bind", str(self.tmp), str(self.tmp), "--unshare-net", "--unshare-ipc", "--die-with-parent", "--clearenv",
                            "--setenv", "HOME", str(h), "--setenv", "PATH", "/usr/bin", "--setenv", "LANG", LANG[lang],
                            "--setenv", "LOCPATH", str(self.tmp), "--setenv", "XDG_CONFIG_DIRS", str(self.tmp / "xdg"),
                            "--setenv", "DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent", *cmd],
                           capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)

    def log(self, h):
        f = h / ".cache/nyxus/hyprland-session.log"
        return f.read_text() if f.exists() else ""

    def sign_in(self, h, lang):
        """The session starts; then dex runs the plain updater."""
        (h / ".started").unlink(missing_ok=True)
        self.run_in(h, lang, "bash", str(START))
        self.assertTrue((h / ".started").exists(), "the desktop did not start")
        self.run_in(h, lang, "xdg-user-dirs-update")

    def entries(self, h):
        return dict(re.findall(r'^XDG_(\w+)_DIR="(.*)"$', (h / ".config/user-dirs.dirs").read_text(), re.M))

    def visible(self, h):
        return sorted(p.name for p in h.iterdir() if not p.name.startswith("."))

    def whole(self, h, lang):
        self.assertEqual(self.entries(h), dict(zip(NAMES, ("$HOME/" + f for f in FOLDERS[lang]))), self.log(h))
        self.assertEqual(self.visible(h), sorted(FOLDERS[lang]))

    def test_a_new_account(self):
        """/etc/skel as this tree ships it, copied by useradd -m."""
        for lang in LANG:
            with self.subTest(lang):
                h = self.home()
                shutil.copytree(SKEL, h, dirs_exist_ok=True, ignore=shutil.ignore_patterns("*.desktop"))
                self.sign_in(h, lang)
                self.whole(h, lang)
                self.assertEqual((h / ".config/user-dirs.locale").read_text(), LANG[lang][:5])
                # They are there before the desktop starts, so nothing makes an English one beside them.
                self.assertEqual(sorted((h / ".started").read_text().split()), sorted(FOLDERS[lang]))

    def test_a_new_account_without_the_step(self):
        """The skeleton alone is enough: a session that is not started by nyxus-session-start has its folders too."""
        for lang in LANG:
            with self.subTest(lang):
                h = self.home()
                shutil.copytree(SKEL, h, dirs_exist_ok=True, ignore=shutil.ignore_patterns("*.desktop"))
                self.run_in(h, lang, "xdg-user-dirs-update")
                self.whole(h, lang)

    def test_a_new_account_on_an_updated_computer(self):
        """1.0's files are still in /etc/skel there."""
        for lang in LANG:
            with self.subTest(lang):
                h = self.home(OLD_SKEL)
                (h / ".config/user-dirs.locale").write_text("en_US")
                self.sign_in(h, lang)
                self.whole(h, lang)
                self.assertEqual((h / ".config/user-dirs.locale").read_text(), LANG[lang][:5])

    def test_an_account_with_the_fault(self):
        for lang in LANG:
            with self.subTest(lang):
                h = self.home(FAULT, ("Desktop", "Projects"))
                (h / "loose.pdf").write_text("mine")
                self.sign_in(h, lang)
                want = dict(zip(NAMES, ("$HOME/" + f for f in FOLDERS[lang])), PROJECTS="$HOME/Projects")
                self.assertEqual(self.entries(h), want, self.log(h))
                self.assertEqual(self.visible(h), sorted([v[6:] for v in want.values()] + ["loose.pdf"]))
                self.assertEqual((h / "loose.pdf").read_text(), "mine")
                self.assertTrue((h / ".config/user-dirs.dirs").read_text().startswith("# This file is written by"))

    def test_other_places_and_folders_that_are_there(self):
        """Somebody's own places stay; an English folder with files in it is used, not doubled by a translated one."""
        for lang in LANG:
            with self.subTest(lang):
                h = self.home(folders=("Desktop", "Documents", "Audio"))
                (h / "Documents/letter.txt").write_text("mine")
                away = self.tmp / ("away-" + lang)
                away.mkdir()
                (h / ".config/user-dirs.dirs").write_text(
                    '# my note\nXDG_DESKTOP_DIR="$HOME/Desktop"\nXDG_DOWNLOAD_DIR="%s"\nXDG_MUSIC_DIR="$HOME/Audio"\n'
                    'XDG_DOCUMENTS_DIR="$HOME/"\nXDG_PICTURES_DIR="$HOME/"\n' % away)
                os.chmod(h / ".config/user-dirs.dirs", 0o600)
                self.sign_in(h, lang)
                e = self.entries(h)
                self.assertEqual((e["DOWNLOAD"], e["MUSIC"], e["DOCUMENTS"]), (str(away), "$HOME/Audio", "$HOME/Documents"), self.log(h))
                self.assertEqual(e["PICTURES"], "$HOME/" + FOLDERS[lang][6])
                self.assertEqual((h / "Documents/letter.txt").read_text(), "mine")
                for name in {"Dokumente", "Musik", "Music", "Downloads"}:
                    self.assertFalse((h / name).exists(), name)

    def test_the_home_folder_on_purpose_afterwards(self):
        for lang in LANG:
            with self.subTest(lang):
                h = self.home(FAULT, ("Desktop", "Projects"))
                self.sign_in(h, lang)
                self.run_in(h, lang, "xdg-user-dirs-update", "--set", "MUSIC", str(h))
                (h / "Videos").rmdir()                 # the updater then points it at the home folder
                for _ in range(2):
                    self.sign_in(h, lang)
                    e = self.entries(h)
                    self.assertEqual((e["MUSIC"], e["VIDEOS"], e["DOWNLOAD"]), ("$HOME/", "$HOME/", "$HOME/Downloads"), self.log(h))
                    self.assertFalse((h / "Videos").exists())

    def test_a_new_account_that_changes_its_mind(self):
        """The one time is used up by the first sign-in, also when there was nothing to put right."""
        h = self.home()
        self.sign_in(h, "en")
        (h / "Videos").rmdir()
        self.sign_in(h, "en")
        self.sign_in(h, "en")
        self.assertEqual(self.entries(h)["VIDEOS"], "$HOME/")

    def test_a_file_in_the_way(self):
        h = self.home(FAULT, ("Desktop", "Projects"))
        (h / "Music").write_text("a file of that name")
        self.sign_in(h, "en")
        e = self.entries(h)
        self.assertEqual((e["MUSIC"], e["DOWNLOAD"]), ("$HOME/", "$HOME/Downloads"), self.log(h))
        self.assertEqual((h / "Music").read_text(), "a file of that name")

    def test_somebody_who_switched_it_off(self):
        h = self.home(FAULT, ("Desktop", "Projects"))
        (h / ".config/user-dirs.conf").write_text("enabled=False\n")
        self.sign_in(h, "en")
        self.assertEqual((h / ".config/user-dirs.dirs").read_text(), FAULT)
        self.assertEqual(self.visible(h), ["Desktop", "Projects"])

    def test_a_linked_file_stays_a_link(self):
        h = self.home(folders=("Desktop", "Projects", "dots"))
        real = h / "dots/dirs"
        real.write_text(FAULT)
        real.chmod(0o640)
        (h / ".config/user-dirs.dirs").symlink_to("../dots/dirs")
        self.run_in(h, "en", "bash", str(START))
        self.assertTrue((h / ".config/user-dirs.dirs").is_symlink())
        self.assertEqual(real.stat().st_mode & 0o777, 0o640)
        self.assertIn('XDG_DOWNLOAD_DIR="$HOME/Downloads"', real.read_text())

    def test_a_failure_never_stops_the_sign_in_and_is_tried_again(self):
        h = self.home(FAULT, ("Desktop", "Projects"))
        broken = h / ".local/bin/xdg-user-dirs-update"
        self.stub(broken, "exit 1")
        self.run_in(h, "en", "bash", str(START))
        self.assertTrue((h / ".started").exists())
        self.assertEqual((h / ".config/user-dirs.dirs").read_text(), FAULT)
        broken.unlink()
        self.sign_in(h, "en")
        self.whole(h, "en")

    def test_what_the_image_and_the_package_ship(self):
        """The list of names without the folders was the fault, and --force at first boot reset people's own choices."""
        self.assertNotRegex((SKEL / ".config/user-dirs.dirs").read_text(), r"(?m)^\s*[^#\s]")
        for f in (REPO / "iso-builder/profile/airootfs/etc/nyxus-firstboot.d").glob("*.sh"):
            self.assertNotIn("xdg-user-dirs-update", re.sub(r"(?m)^\s*#.*", "", f.read_text()), f.name)
        self.assertEqual((REPO / "bin/nyxus-session-start").read_bytes(),
                         (REPO / "iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start").read_bytes(), "the package and the image differ")


if __name__ == "__main__":
    lacks = [c for c in ("bwrap", "xdg-user-dirs-update", "localedef") if not shutil.which(c)]
    if lacks or not os.path.exists("/usr/share/i18n/locales/de_DE"):
        print("SKIP: needs %s" % (", ".join(lacks) or "/usr/share/i18n/locales/de_DE"))
        sys.exit(77)
    unittest.main()
