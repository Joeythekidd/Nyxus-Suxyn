"""T-0121: nyxus-4k is the icon theme the desktop actually uses.

  1. configs    gtk-3.0, gtk-4.0, qt5ct and qt6ct name nyxus-4k, once each; applying a look (Prefs.qml) keeps it.
  2. LookIcons  the real quickshell/LookIcons.qml, loaded in a headless cage with a sandbox HOME and a stand-in Theme:
                a name nyxus-4k draws comes from its files, the Magma overlay still wins on Magma, unknown = "".
  3. apply      the real tools/apply-shell.sh, run from a small fake tree into a sandbox HOME with stand-ins for sudo
                and gsettings: the 4K walls arrive, the icon-theme is set best-effort, the old one is in RESTORE.txt.

Nothing touches the live session: every run is `env -i` (no session bus, no Wayland socket of the desktop).

    python3 tests/test_nyxus_4k_icon_wiring.py        exit 0 = PASS
"""
import re
import resource
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
THEME = REPO / "icons" / "nyxus-4k"
MAGMA = REPO / "icons" / "NYXUS-Magma"
LOOKICONS = REPO / "quickshell" / "LookIcons.qml"


def script(path, body):
    path.write_text("#!/bin/sh\n" + body)
    path.chmod(0o755)


class Configs(unittest.TestCase):
    def names(self, rel, key):
        return re.findall(r"^%s=(.*)$" % key, (REPO / rel).read_text(), re.M)

    def test_gtk(self):
        for rel in ("gtk-3.0/settings.ini", "gtk-4.0/settings.ini"):
            with self.subTest(rel):
                self.assertEqual(self.names(rel, "gtk-icon-theme-name"), ["nyxus-4k"])

    def test_qt(self):
        for rel in ("qt5ct/qt5ct.conf", "qt6ct/qt6ct.conf"):
            with self.subTest(rel):
                self.assertEqual(self.names(rel, "icon_theme"), ["nyxus-4k"])

    def test_applying_a_look_keeps_nyxus_4k(self):
        # PRP-0291: Prefs.applyHyprLook rewrites both settings.ini files and gsettings from its $3
        src = (REPO / "quickshell/Prefs.qml").read_text()
        self.assertIn('magma ? "NYXUS-Magma" : "nyxus-4k",', src)
        self.assertNotIn('"NYXUS-Rose"', src)
        self.assertNotIn('"NYXUS-Dark"', src)

    def test_the_name_is_the_folder_of_a_theme(self):
        self.assertTrue((THEME / "index.theme").is_file())

    def test_lookicons_lists_every_folder_the_theme_declares(self):
        declared = re.search(r"^Directories=(.*)$", (THEME / "index.theme").read_text(), re.M).group(1).split(",")
        block = re.search(r"subs = \[(.*?)\]", LOOKICONS.read_text(), re.S).group(1)
        self.assertEqual(sorted(re.findall(r'"([^"]+)"', block)), sorted(declared))


@unittest.skipUnless(shutil.which("qs") and shutil.which("cage"), "qs and cage are needed to load LookIcons.qml")
class LookIconsLoaded(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="lookicons.")
        t = Path(cls.tmp.name)
        home, run, cfg = t / "home", t / "run", t / "cfg"
        for d in (home, run, cfg):
            d.mkdir(mode=0o700)
        for theme in (THEME, MAGMA):
            shutil.copytree(theme, home / ".local/share/icons" / theme.name, symlinks=True)
        cls.icons = home / ".local/share/icons"

        four = {p.stem for p in THEME.glob("*/*/*.svg")}
        magma = {p.stem for p in MAGMA.glob("scalable/apps/*.svg")}
        cls.both = sorted(four & magma)[0]
        cls.magma_only = sorted(magma - four)[0] if magma - four else None
        names = ["nyxus-files", "audio-volume-high-symbolic", cls.both, "zz-no-such-icon", "/x/y.svg"]
        names += [cls.magma_only] if cls.magma_only else []

        shutil.copy(LOOKICONS, cfg / "LookIcons.qml")
        (cfg / "Theme.qml").write_text(
            "pragma Singleton\nimport Quickshell\nSingleton { property bool lookMagma: false }\n")
        (cfg / "qmldir").write_text("singleton LookIcons 1.0 LookIcons.qml\nsingleton Theme 1.0 Theme.qml\n")
        (cfg / "shell.qml").write_text("""
import Quickshell
import QtQuick
ShellRoot {
    function dump(look) {
        var names = %s;
        for (var i = 0; i < names.length; i++)
            console.log("PROBE|" + look + "|" + names[i] + "|" + LookIcons.path(names[i]) + "|END");
    }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (!LookIcons.listed) return;
            running = false;
            dump("glacier");
            Theme.lookMagma = true;
            dump("magma");
            Qt.quit();
        }
    }
}
""" % ("[" + ",".join('"%s"' % n for n in names) + "]"))
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        # no core dumps: a crash in here must not raise the live desktop's crash notice
        r = subprocess.run(["timeout", "-k", "5", "40", "cage", "--", "qs", "-p", str(cfg / "shell.qml")],
                           env=env, capture_output=True, text=True,
                           preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
        cls.log = r.stdout + r.stderr
        cls.got = {(m[0], m[1]): m[2] for m in re.findall(r"PROBE\|(\w+)\|([^|]*)\|([^|]*)\|END", cls.log)}

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def got_path(self, look, name):
        self.assertIn((look, name), self.got, self.log[-3000:])
        return self.got[(look, name)]

    def url(self, theme, sub, name):
        return "file://%s/%s/%s/%s.svg" % (self.icons, theme, sub, name)

    def test_apps_and_symbolic_come_from_nyxus_4k(self):
        for look in ("glacier", "magma"):
            self.assertEqual(self.got_path(look, "audio-volume-high-symbolic"),
                             self.url("nyxus-4k", "symbolic/status", "audio-volume-high-symbolic"))
        self.assertEqual(self.got_path("glacier", "nyxus-files"),
                         self.url("nyxus-4k", "scalable/apps", "nyxus-files"))

    def test_magma_overlay_still_wins_on_magma(self):
        self.assertIn("/nyxus-4k/", self.got_path("glacier", self.both))
        self.assertEqual(self.got_path("magma", self.both), self.url("NYXUS-Magma", "scalable/apps", self.both))
        if self.magma_only:
            self.assertNotIn("/NYXUS-Magma/", self.got_path("glacier", self.magma_only))
            self.assertIn("/NYXUS-Magma/", self.got_path("magma", self.magma_only))

    def test_unknown_and_absolute(self):
        self.assertEqual(self.got_path("glacier", "zz-no-such-icon"), "")
        self.assertEqual(self.got_path("glacier", "/x/y.svg"), "file:///x/y.svg")


class ApplyShell(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="apply-4k.")
        self.addCleanup(tmp.cleanup)
        t = Path(tmp.name)
        self.tree, self.home, self.stub, self.log = t / "tree", t / "home", t / "stub", t / "gsettings.log"
        for d in ("tools", "quickshell", "hypr/walls", "icons/nyxus-4k"):
            (self.tree / d).mkdir(parents=True)
        self.home.mkdir()
        self.stub.mkdir()
        shutil.copy(REPO / "tools/apply-shell.sh", self.tree / "tools/apply-shell.sh")
        script(self.tree / "tools/preflight-shell.sh", "exit 0\n")
        (self.tree / "quickshell/shell.qml").write_text("import QtQuick\n")
        (self.tree / "hypr/hyprland.conf").write_text("# fake\n")
        for n in ("nyxus-a-4k.png", "nyxus-b-4k.png", "nyxus-a-1920x1200.png", "suxyn-other.png"):
            (self.tree / "hypr/walls" / n).write_text("shipped " + n)
        (self.tree / "icons/nyxus-4k/index.theme").write_text("[Icon Theme]\nName=fake\n")
        script(self.stub / "sudo", "exit 1\n")
        script(self.stub / "gtk-update-icon-cache", "exit 0\n")
        self.gsettings(set_rc=0)

    def gsettings(self, set_rc):
        script(self.stub / "gsettings",
               'echo "$*" >>"%s"\n[ "$1" = get ] && { echo "\'NYXUS-Rose\'"; exit 0; }\nexit %d\n'
               % (self.log, set_rc))

    def apply(self):
        r = subprocess.run(["bash", str(self.tree / "tools/apply-shell.sh"), "--dev", "--user-only"],
                           env={"HOME": str(self.home), "PATH": "%s:/usr/bin:/bin" % self.stub, "LANG": "C.UTF-8"},
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def restore_notes(self):
        return next(self.home.glob(".local/share/nyxus/shell-bak-*/RESTORE.txt")).read_text()

    def test_4k_walls_are_synced_and_other_walls_left_alone(self):
        walls = self.home / ".config/hypr/walls"
        walls.mkdir(parents=True)
        (walls / "mine.png").write_text("mine")
        (walls / "nyxus-a-4k.png").write_text("older copy")
        self.apply()
        self.assertEqual(sorted(p.name for p in walls.iterdir()), ["mine.png", "nyxus-a-4k.png", "nyxus-b-4k.png"])
        self.assertEqual((walls / "mine.png").read_text(), "mine")
        self.assertEqual((walls / "nyxus-a-4k.png").read_text(), "shipped nyxus-a-4k.png")
        bak = next(self.home.glob(".local/share/nyxus/shell-bak-*/hypr/walls/nyxus-a-4k.png"))
        self.assertEqual(bak.read_text(), "older copy")

    def test_the_repo_has_4k_walls_to_sync(self):
        self.assertTrue(list((REPO / "hypr/walls").glob("nyxus-*-4k.png")))

    def test_icon_theme_is_set_and_the_old_one_is_in_the_rollback_notes(self):
        self.apply()
        self.assertIn("set org.gnome.desktop.interface icon-theme nyxus-4k", self.calls())
        self.assertIn("gsettings set org.gnome.desktop.interface icon-theme 'NYXUS-Rose'", self.restore_notes())

    def test_a_failing_gsettings_is_a_warning_not_a_failed_apply(self):
        self.gsettings(set_rc=1)
        r = self.apply()
        self.assertIn("could not set the icon-theme", r.stderr)
        self.assertNotIn("NYXUS-Rose", self.restore_notes())
        self.assertIn("done.", r.stdout)

    def test_no_theme_in_the_tree_means_no_switch(self):
        shutil.rmtree(self.tree / "icons")
        self.apply()
        self.assertEqual(self.calls(), [])


if __name__ == "__main__":
    unittest.main()
