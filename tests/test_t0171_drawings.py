#!/usr/bin/env python3
"""T-0171 piece 8: the drawings and names the theme did not have, and a browser's own logo.

New drawings in the theme's own forms: five sheets (a file of no known kind, a spreadsheet, a presentation, an e-book,
a disc image), the clipboard app, a windy sky and a weather warning. Every other name is an alias link to a drawing the
theme already had, so a program that asks by the usual name (a file manager, the desktop, a GTK dialog) gets this theme's
picture and not the older theme's. The theme draws Chromium and Chrome itself (T-0212); the older theme's grey globe
never wins.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0171_drawings.py"""
import json
import os
import re
import resource
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
THEME = REPO / "icons" / "nyxus-4k"
LOOK = (QS / "LookIcons.qml").read_text(encoding="utf-8")
DRAWN = ["scalable/mimetypes/application-octet-stream", "scalable/mimetypes/x-office-spreadsheet", "scalable/mimetypes/x-office-presentation",
         "scalable/mimetypes/application-epub+zip", "scalable/mimetypes/application-x-cd-image", "scalable/apps/nyxus-clipboard",
         "scalable/status/weather-windy", "scalable/status/weather-severe-alert", "symbolic/status/weather-windy-symbolic",
         "symbolic/status/weather-severe-alert-symbolic"]
# the usual name of a thing -> the drawing it must land on
ALIASES = {
    "scalable/mimetypes": {"unknown": "application-octet-stream", "text-csv": "x-office-spreadsheet", "application-vnd.oasis.opendocument.spreadsheet": "x-office-spreadsheet",
                           "application-vnd.ms-powerpoint": "x-office-presentation", "application-msword": "text-x-generic", "text-markdown": "text-x-generic",
                           "text-html": "text-x-script", "text-css": "text-x-script", "application-javascript": "text-x-script", "text-x-csrc": "text-x-script",
                           "text-x-c++src": "text-x-script", "image-svg+xml": "image-x-generic", "application-x-iso9660-image": "application-x-cd-image",
                           "application-x-compressed-tar": "application-x-archive", "application-x-tar": "application-x-archive",
                           "application-x-7z-compressed": "application-x-archive", "application-vnd.debian.binary-package": "application-x-archive",
                           "audio-flac": "audio-x-generic", "audio-x-wav": "audio-x-generic", "video-x-matroska": "video-x-generic"},
    "scalable/devices": {"camera-photo": "camera-web", "video-television": "video-display", "drive-harddisk-solidstate": "drive-harddisk",
                         "media-optical": "drive-removable-media", "drive-harddisk-usb": "drive-removable-media", "input-tablet": "input-touchpad"},
    "scalable/places": {"folder-templates": "folder", "folder-publicshare": "folder", "folder-games": "folder"},
    "scalable/apps": {"nyxus-condition": "nyxus-shield"},
}
BRANDS = ["chromium", "chromium-browser", "google-chrome", "google-chrome-stable", "google-chrome-beta", "google-chrome-unstable"]
# T-0212, changed: the theme draws these three itself now, white on the black tile (the blue logo was the one coloured
# tile on the bar), and its drawing wins, as the rule always said. The other names keep the logo the program installed.
DRAWN_BRANDS = ["chromium", "chromium-browser", "google-chrome"]
SIZES = ["scalable", "512x512", "256x256", "192x192", "128x128", "96x96", "64x64", "48x48"]


def real(tool):
    return shutil.which(tool, path="/usr/bin:/bin")


def own_logo(name):
    """The file the rule must name on this computer: the largest picture the program itself installed, or None."""
    for size in SIZES:
        for ext in ("svg", "png"):
            p = "/usr/share/icons/hicolor/%s/apps/%s.%s" % (size, name, ext)
            if os.path.exists(p):
                return "file://" + p
    return None


class Theme(unittest.TestCase):
    def test_the_new_drawings_are_drawings(self):
        for rel in DRAWN:
            p = THEME / (rel + ".svg")
            self.assertTrue(p.is_file() and not p.is_symlink(), rel)
            self.assertIn("<title>%s</title>" % rel.rsplit("/", 1)[1], p.read_text(encoding="utf-8"), rel)

    def test_a_sheet_is_made_in_the_themes_own_form(self):
        # T-0185, changed: a sheet was dark glass with a pearl mark and a bar in its type's colour. The owner, 2026-12-24:
        # "pure white on the dark black glass system wide": the sheet is white, its fold half white, and the mark and
        # the bar are cut out of it in the tile's black, so a kind is told by its mark.
        old = (THEME / "scalable/mimetypes/text-x-generic.svg").read_text(encoding="utf-8")
        sheet = re.search(r'<path d="([^"]+)" fill="url\(#p\)"/>', old).group(1)
        for rel in DRAWN[:5]:
            s = (THEME / (rel + ".svg")).read_text(encoding="utf-8")
            self.assertIn('<path d="%s" fill="url(#p)"/>' % sheet, s, rel)                 # the same sheet and fold
            self.assertIn('<rect x="80" y="206" width="96" height="10" rx="5" fill="#08070A"/>', s, rel)             # the bar, cut
            self.assertGreaterEqual(len(re.findall(r'(?:stroke|fill)="#08070A"', s)), 2, rel)   # and a mark cut in the same black
            self.assertLessEqual({c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}", s)}, {"#FFFFFF", "#08070A", "#000000"}, rel)
            self.assertNotRegex(s, r"<(text|image|filter)\b", rel)

    def test_each_usual_name_lands_on_a_drawing_in_its_own_folder(self):
        n = 0
        for sub, names in ALIASES.items():
            for alias, target in names.items():
                p = THEME / sub / (alias + ".svg")
                self.assertTrue(p.is_symlink(), "%s/%s is not an alias link" % (sub, alias))
                self.assertEqual(os.readlink(p), target + ".svg", alias)
                dest = THEME / sub / (target + ".svg")
                self.assertTrue(dest.is_file() and not dest.is_symlink(), target)
                n += 1
        self.assertGreaterEqual(n, 30)

    def test_no_alias_link_anywhere_is_left_hanging(self):
        for p in THEME.rglob("*.svg"):
            if p.is_symlink():
                self.assertNotIn("/", os.readlink(p), str(p))
                self.assertTrue(p.resolve().is_file(), str(p))

    def test_the_file_rule_names_only_drawn_sheets(self):
        table = LOOK[LOOK.index("readonly property var endArt: ({"):]
        table = table[:table.index("})")]
        names = set(re.findall(r': "([a-z0-9+.-]+)"', table))
        self.assertEqual(len(names), 4)
        for n in names | {"application-octet-stream"}:
            p = THEME / "scalable/mimetypes" / (n + ".svg")
            self.assertTrue(p.is_file() and not p.is_symlink(), n)
        self.assertIn(': "application-octet-stream";', LOOK[LOOK.index("function entryName(ent)"):LOOK.index("function entryArt(ent)")])


class Brand(unittest.TestCase):
    def test_the_rule_is_asked_after_this_theme_and_before_the_inherited_one(self):
        body = LOOK[LOOK.index("    function path(name) {"):]
        body = body[:body.index("\n    }\n")]
        a = body.index("if (li.nyxus4k[s] !== undefined) return li.nyxus4k[s];")
        b = body.index("if (!Theme.lookMagma && li.brand[s] !== undefined) return li.brand[s];")
        c = body.index("Quickshell.hasThemeIcon(s)")
        self.assertTrue(a < b < c)
        names = re.findall(r'"([a-z-]+)"', LOOK[LOOK.index("readonly property var brandNames: ["):].split("]")[0])
        self.assertEqual(names, BRANDS)
        for n in names:                                         # where this theme draws one, its drawing wins
            self.assertEqual((THEME / "scalable/apps" / (n + ".svg")).exists(), n in DRAWN_BRANDS, n)

    def test_only_a_programs_own_folder_is_searched_and_only_for_these_names(self):
        cmd = LOOK[LOOK.index("+ 'for n in ' + li.brandNames.join(\" \")"):]
        cmd = cmd[:cmd.index('"sh"]')]
        self.assertIn("f=/usr/share/icons/hicolor/$s/apps/$n.$e", cmd)
        self.assertIn('echo "brand:$f"; break 2;', cmd)
        self.assertIn(" ".join(SIZES), cmd)
        for n in BRANDS:
            self.assertRegex(n, r"^[a-z-]+$")                   # a name goes into a shell line: letters and dashes only


PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    property int n: 0
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            n += 1;
            if (!LookIcons.listed && n < 50) return;
            var names = %(names)s, o = { listed: LookIcons.listed, path: {}, magma: {}, own: {} };
            for (var i = 0; i < names.length; i++) { o.path[names[i]] = String(LookIcons.path(names[i])); o.own[names[i]] = LookIcons.own(names[i]); }
            Theme.lookMagma = true;
            for (var j = 0; j < names.length; j++) o.magma[names[j]] = String(LookIcons.path(names[j]));
            Theme.lookMagma = false;
            console.log("PROBE|" + JSON.stringify(o) + "|END");
            Qt.quit();
        }
    }
}
"""


@unittest.skipUnless(real("qs") and real("cage"), "qs and cage are needed to load LookIcons.qml")
class Live(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0171d.", dir=os.environ.get("TMPDIR"))
        t = Path(cls.tmp.name)
        home, run, cfg = t / "home", t / "run", t / "cfg"
        for d in (home, run, cfg):
            d.mkdir(mode=0o700)
        (home / ".local/share/icons").mkdir(parents=True)
        shutil.copytree(THEME, home / ".local/share/icons/nyxus-4k", symlinks=True)
        shutil.copy(QS / "LookIcons.qml", cfg / "LookIcons.qml")
        (cfg / "Theme.qml").write_text(
            "pragma Singleton\nimport Quickshell\nSingleton { property bool lookMagma: false; property bool whiteIcons: false; property real dpr: 1\n"
            '  property string matteGroundA: "#1C1A22"; property string matteGroundB: "#08070B"; property real matteBloomA: 0.07\n'
            '  property real matteEdgeA: 0.16; property var matteInks: ["#E4E6EA", "#F0F1F3", "#F4F5F7", "#e0ada9", "#071318", "#cd5e56"] }\n')
        (cfg / "qmldir").write_text("singleton LookIcons 1.0 LookIcons.qml\nsingleton Theme 1.0 Theme.qml\n")
        (cfg / "shell.qml").write_text(PROBE % {"names": json.dumps(BRANDS + ["nyxus-clipboard", "nyxus-condition", "nyxus-files"])})
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run), "XDG_DATA_DIRS": "/usr/share",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        r = subprocess.run(["timeout", "-k", "5", "40", real("cage"), "--", real("qs"), "-p", str(cfg / "shell.qml")], env=env, capture_output=True, text=True,
                           preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
        cls.log = r.stdout + r.stderr
        m = re.search(r"PROBE\|(.*)\|END", cls.log)
        cls.got = json.loads(m.group(1)) if m else None

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.assertIsNotNone(self.got, self.log[-3000:])
        self.assertTrue(self.got["listed"], "the folders were never listed")

    def test_the_browser_is_white_like_the_rest(self):
        for n in DRAWN_BRANDS:
            for tag in ("path", "own"):
                self.assertRegex(self.got[tag][n], r"/nyxus-4k/scalable/apps/%s\.svg$" % n, tag)

    def test_a_browser_this_theme_does_not_draw_shows_the_logo_it_installed(self):
        seen = 0
        for n in [b for b in BRANDS if b not in DRAWN_BRANDS]:
            want = own_logo(n)
            if want is None:                                    # not installed here: the rule has nothing to say
                self.assertNotIn("/icons/hicolor/", self.got["path"][n], n)
                continue
            seen += 1
            self.assertEqual(self.got["path"][n], want, n)
            self.assertEqual(self.got["own"][n], "", n)         # it is the program's picture, not a drawing of this theme
        if not seen:
            self.skipTest("no such browser is installed on this computer: the rule had nothing to find")

    def test_magma_keeps_its_own_answer(self):
        for n in BRANDS:
            self.assertNotIn("/icons/hicolor/", self.got["magma"][n], n)

    def test_the_two_app_windows_now_have_their_icon(self):
        self.assertRegex(self.got["own"]["nyxus-clipboard"], r"/nyxus-4k/scalable/apps/nyxus-clipboard\.svg$")
        self.assertRegex(self.got["own"]["nyxus-condition"], r"/nyxus-4k/scalable/apps/nyxus-condition\.svg$")


if __name__ == "__main__":
    unittest.main(verbosity=1)
