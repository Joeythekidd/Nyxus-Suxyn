#!/usr/bin/env python3
"""T-0171: a real thing shows its real icon in its own colour, the same in every place.

The owner, Dec 23: "anywhere those little icons are they will be the same throughout my system". Start, Files' own
bars, Quick Look, the clipboard, the notices, the weather, the menus and the apps showed white line marks for things
the icon theme draws in colour. They now ask quickshell/LookIcons.qml (fileArt, placeName, the part LookIcons.Art, and
T-0165's Sign) for the theme's own picture, and keep their line mark only where there is none.

  static   the tables in LookIcons.qml are the theme's and files-io.py's; every wired place asks the shared part and
           keeps its fallback;
  live     the real LookIcons.qml in a sealed, headless shell: which picture each thing gets, in colour, with
           "White app icons" on, and on Magma.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0171_things.py"""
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


def real(tool):
    return shutil.which(tool, path="/usr/bin:/bin")


def drawn(cat):
    return {p.stem for p in (THEME / "scalable" / cat).glob("*.svg")}


def table(name):
    """A `readonly property var <name>: ({ ... })` of LookIcons.qml whose values are plain strings."""
    m = re.search(r"readonly property var %s: \(\{(.*?)\}\)" % name, LOOK, re.S)
    assert m, name + " is not in LookIcons.qml"
    return dict(re.findall(r'"([^"]+)":\s*"([^"]*)"', m.group(1)))


def src(rel):
    return (QS / rel).read_text(encoding="utf-8")


class Tables(unittest.TestCase):
    def test_the_kinds_of_file_are_the_ones_files_lists(self):
        io = (QS / "files-io.py").read_text(encoding="utf-8")
        body = io[io.index("_EXT_KIND = {}"):io.index("def _kind(")]
        theirs = {k: " ".join(re.findall(r'"([^"]*)"', v)).split()
                  for k, v in re.findall(r'^\s*"(\w+)":\s*((?:"[^"]*"\s*)+),', body, re.M)}
        mine = {k: v.split() for k, v in table("extKinds").items()}
        self.assertEqual(sorted(mine), sorted(theirs))
        for k in theirs:
            self.assertEqual(mine[k], theirs[k], k)

    def test_every_place_word_names_a_picture_the_theme_draws(self):
        places = drawn("places")
        for word, name in table("placeWords").items():
            self.assertIn(name, places, word)
            self.assertEqual(word, word.lower())

    def test_the_part_is_in_the_one_file(self):
        self.assertIn("component Art: Item {", LOOK)
        self.assertEqual(len(re.findall(r"^\s*component Art\b", "\n".join(p.read_text(encoding="utf-8") for p in QS.rglob("*.qml")), re.M)), 1)


# where each place was wired: (file, what it must ask, how many fallbacks `visible: !<id>.drawn` it keeps at least)
WIRED = [
    ("StartCard.qml", ["LookIcons.fileArt(fm.name)", "LookIcons.placeName(pl.modelData.name)", '"preferences-system"'], 4),
    ("files/FiTabChip.qml", ['"user-trash"', '"folder-recent"', "LookIcons.entryName("], 1),
    ("files/FiLocBar.qml", ['"user-home"', '"drive-harddisk"'], 1),
    ("files/FiInfoView.qml", ["LookIcons.entryArt(iv.d)"], 1),
    ("Files.qml", ['bare: true; name: "drive-harddisk"', "LookIcons.entryArt({"], 2),
    ("QuickLook.qml", ["LookIcons.entryArt({"], 1),
    ("Clipboard.qml", ["win.kindArt(row.modelData.kind)", "win.kindArt(win.curEntry.kind)"], 2),
]


class Wiring(unittest.TestCase):
    def test_every_place_asks_the_shared_part_and_keeps_its_line_mark(self):
        for rel, asks, keeps in WIRED:
            with self.subTest(file=rel):
                s = src(rel)
                self.assertIn("LookIcons.Art {", s)
                for a in asks:
                    self.assertIn(a, s)
                self.assertGreaterEqual(len(re.findall(r"visible: [^\n]*![A-Za-z]+\.drawn", s)), keeps)

    def test_no_place_names_a_file_of_the_theme_itself(self):
        # a picture is asked by NAME from LookIcons; no wired file builds a path into the theme
        for rel, _a, _k in WIRED:
            self.assertNotRegex(src(rel), r"nyxus-4k/|/scalable/", rel)

    def test_the_clipboard_kinds_are_drawn(self):
        s = src("Clipboard.qml")
        body = s[s.index("function kindArt(k)"):s.index("function kindGlyph(k)")]
        names = dict(re.findall(r'"(\w+)":\s*"([\w-]+)"', body))
        self.assertEqual(sorted(names), ["code", "link", "text"])
        every = drawn("mimetypes") | drawn("apps")
        for k, n in names.items():
            self.assertIn(n, every, k)


CASES = [
    ["folder", {"name": "folder"}], ["home", {"place": "Home"}], ["downloads", {"place": "Downloads"}], ["trash", {"place": "Trash"}],
    ["otherPlace", {"place": "My Things"}], ["emptyPlace", {"place": ""}], ["protoPlace", {"place": "constructor"}],
    ["zip", {"file": "a.zip"}], ["md", {"file": "/x/notes.md"}], ["py", {"file": "x.py"}], ["flac", {"file": "song.FLAC"}], ["png", {"file": "p.png"}],
    ["pdf", {"file": "r.pdf"}], ["docx", {"file": "letter.docx"}], ["hidden", {"file": ".bashrc"}], ["noext", {"file": "Makefile"}],
    ["xlsx", {"file": "sums.xlsx"}], ["csv", {"file": "list.CSV"}], ["pptx", {"file": "talk.pptx"}], ["epub", {"file": "novel.epub"}], ["iso", {"file": "disc.iso"}],
    ["odd", {"file": "thing.zzz"}],
    ["dirPlain", {"file": "/x/y/Music", "dir": True}], ["dirOdd", {"file": "", "dir": True}],
    ["settings", {"name": "preferences-system"}], ["browser", {"name": "web-browser"}], ["sheet", {"name": "text-plain"}],
    ["drive", {"name": "drive-harddisk"}], ["driveBare", {"name": "drive-harddisk", "bare": True}], ["folderBare", {"name": "folder", "bare": True}],
    ["usbBare", {"name": "drive-removable-media-usb", "bare": True}],
    ["none", {"name": "zz-none"}], ["proto", {"name": "constructor"}], ["empty", {"name": ""}], ["sign", {"name": "weather-clear"}],
]
PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    id: root
    property var cases: %(cases)s
    Item {
        Repeater {
            id: rep
            model: root.cases
            LookIcons.Art {
                required property var modelData
                readonly property var c: modelData[1]
                size: 24
                bare: c.bare === true
                name: c.place !== undefined ? LookIcons.placeName(c.place) : (c.name || "")
                source: c.file !== undefined ? LookIcons.fileArt(c.file, c.dir === true) : ""
            }
        }
    }
    function ask(tag) {
        var o = {};
        for (var i = 0; i < root.cases.length; i++) {
            var it = rep.itemAt(i);
            o[root.cases[i][0]] = [it.drawn, String(it.url).substring(0, 400), it.spot.width, it.spot.height];
        }
        console.log("PROBE|" + tag + "|" + JSON.stringify(o) + "|END");
    }
    Timer {
        interval: 600; running: true
        onTriggered: {
            ask("colour");
            Theme.whiteIcons = true; ask("white"); Theme.whiteIcons = false;
            Theme.lookMagma = true; ask("magma"); Theme.lookMagma = false;
            Qt.quit();
        }
    }
}
"""


@unittest.skipUnless(real("qs") and real("cage"), "qs and cage are needed to load LookIcons.qml")
class Live(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0171.", dir=os.environ.get("TMPDIR"))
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
        (cfg / "shell.qml").write_text(PROBE % {"cases": json.dumps(CASES)})
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run),
               "XDG_DATA_DIRS": str(t / "no-system-icons"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        r = subprocess.run(["timeout", "-k", "5", "40", real("cage"), "--", real("qs"), "-p", str(cfg / "shell.qml")], env=env, capture_output=True, text=True,
                           preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
        cls.log = r.stdout + r.stderr
        cls.got = {m[0]: json.loads(m[1]) for m in re.findall(r"PROBE\|(\w+)\|(.*)\|END", cls.log)}

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.assertEqual(sorted(self.got), ["colour", "magma", "white"], self.log[-3000:])
        self.c = self.got["colour"]

    def file(self, key, want):
        on, url = self.c[key][0], self.c[key][1]
        self.assertTrue(on, key)
        self.assertTrue(url.endswith("/nyxus-4k/scalable/" + want), "%s: %s" % (key, url))
        self.assertTrue((THEME / "scalable" / want).is_file(), want)

    def test_places_wear_their_own_folder(self):
        self.file("folder", "places/folder.svg")
        self.file("home", "places/user-home.svg")
        self.file("downloads", "places/folder-downloads.svg")
        self.file("trash", "places/user-trash.svg")
        for odd in ("otherPlace", "emptyPlace", "protoPlace"):
            self.file(odd, "places/folder.svg")

    def test_a_file_known_by_name_is_the_sheet_files_shows(self):
        self.file("zip", "mimetypes/application-zip.svg")
        self.file("md", "mimetypes/text-plain.svg")
        self.file("py", "mimetypes/text-x-python.svg")
        self.file("flac", "mimetypes/audio-x-generic.svg")
        self.file("png", "mimetypes/image-png.svg")
        self.file("pdf", "mimetypes/application-pdf.svg")
        self.file("docx", "mimetypes/x-office-document.svg")
        self.file("dirPlain", "places/folder.svg")           # not the home folder's own Music
        self.file("dirOdd", "places/folder.svg")

    def test_a_file_of_no_known_kind_wears_the_plain_sheet(self):
        for key in ("hidden", "noext", "odd"):               # piece 8 drew it: no file is left with a line mark
            self.file(key, "mimetypes/application-octet-stream.svg")

    def test_the_ending_says_more_than_the_kind(self):
        self.file("xlsx", "mimetypes/x-office-spreadsheet.svg")
        self.file("csv", "mimetypes/x-office-spreadsheet.svg")
        self.file("pptx", "mimetypes/x-office-presentation.svg")
        self.file("epub", "mimetypes/application-epub+zip.svg")
        self.file("iso", "mimetypes/application-x-cd-image.svg")

    def test_an_app_and_a_device_stand_as_large_as_the_house_plate(self):
        self.file("settings", "apps/preferences-system.svg")
        self.file("browser", "apps/web-browser.svg")
        self.file("drive", "devices/drive-harddisk.svg")
        self.assertGreater(self.c["settings"][2], 24)           # LookIcons.fit: the file's plate is 212 of 256
        self.assertEqual(self.c["sheet"][2:], [24, 24])
        self.assertEqual(self.c["folder"][2:], [24, 24])

    def test_a_bare_device_is_the_bars_drawing_without_the_plate(self):
        for key in ("driveBare", "usbBare"):
            on, url, w, h = self.c[key]
            self.assertTrue(on, key)
            self.assertTrue(url.startswith("data:image/svg+xml;utf8,"), url[:60])
            self.assertEqual([w, h], [24, 24])
        self.file("folderBare", "places/folder.svg")           # `bare` changes a device only

    def test_what_is_not_a_thing_draws_nothing(self):
        for key in ("none", "proto", "empty", "sign"):          # a status sign is LookIcons.Sign's, not a picture
            self.assertEqual(self.c[key][:2], [False, ""], key)

    def test_white_app_icons_keeps_pictures_and_drops_the_bare_device(self):
        w = self.got["white"]
        self.assertTrue(w["folder"][0] and w["zip"][0] and w["drive"][0])
        for key in ("driveBare", "usbBare"):                    # no device on its plate in a 16 px mark: the caller's line mark
            self.assertEqual(w[key][:2], [False, ""], key)

    def test_magma_draws_nothing_from_here(self):
        for key, v in self.got["magma"].items():
            self.assertEqual(v[:2], [False, ""], key)


if __name__ == "__main__":
    unittest.main(verbosity=1)
