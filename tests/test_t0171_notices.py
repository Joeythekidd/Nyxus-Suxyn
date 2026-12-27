#!/usr/bin/env python3
"""T-0171 piece 4: a notice shows its sender's icon, larger, and finds it by the app when the sender sent none.

Until now the sender's icon was 18 px in a 34 px pool, and a notice whose sender sent no icon showed a white bell
although the computer knows the app. Toasts.qml's real iconFor and senderIcon run here in a sealed, headless shell
beside the real LookIcons.qml, with a stand-in list of desktop entries.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0171_notices.py"""
import json
import os
import re
import resource
import shutil
import struct
import subprocess
import tempfile
import unittest
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
THEME = REPO / "icons" / "nyxus-4k"
TOASTS = (QS / "Toasts.qml").read_text(encoding="utf-8")
CARD = (QS / "ToastCard.qml").read_text(encoding="utf-8")


def real(tool):
    return shutil.which(tool, path="/usr/bin:/bin")


def function(src, name):
    """The text of `function <name>(...) { ... }` at four spaces of indent, as the file has it."""
    m = re.search(r"^    function %s\(.*?^    \}\n" % name, src, re.S | re.M)
    assert m, name + " is not in the file"
    return m.group(0)


def png(path):
    raw = b"".join(b"\x00" + b"\xd9\x77\x57\xff" * 8 for _ in range(8))
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d) & 0xFFFFFFFF)   # noqa: E731
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class Card(unittest.TestCase):
    def test_the_senders_icon_is_larger(self):
        m = re.search(r"id: discImg\s+anchors\.centerIn: parent\s+width: (\d+); height: (\d+)", CARD)
        self.assertTrue(m, "the sender's picture in the pool")
        self.assertEqual(m.group(1), m.group(2))
        self.assertGreaterEqual(int(m.group(1)), 24)
        pool = re.search(r"id: disc\b.*?width: (\d+); height: \d+", CARD, re.S)
        self.assertLessEqual(int(m.group(1)) * 1.4143, int(pool.group(1)) + 0.5, "a square that large leaves the round pool")
        self.assertNotIn("sourceSize.width: 36", CARD)

    def test_no_icon_is_the_themes_bell_in_colour(self):
        self.assertRegex(CARD, r'LookIcons\.Sign \{ id: discBell; visible: !discImg\.visible && discBell\.drawn;[^\n]*name: "notifications"')
        self.assertRegex(CARD, r'SetGlyph \{ visible: !discImg\.visible && !discBell\.drawn;[^\n]*name: "bell"')
        self.assertTrue((THEME / "scalable/status/notifications.svg").is_file())


ENTS = [{"id": "nyxus-mail", "name": "Mail", "icon": "nyxus-mail", "startupClass": ""},
        {"id": "claude-desktop", "name": "Claude", "icon": "%(png)s", "startupClass": "com.anthropic.Claude"},
        {"id": "org.signal.Signal", "name": "Signal", "icon": "zz-signal-not-drawn", "startupClass": "signal"},
        {"id": "twin-a", "name": "Twin", "icon": "nyxus-files", "startupClass": ""},
        {"id": "twin-b", "name": "Twin", "icon": "nyxus-notes", "startupClass": ""},
        {"id": "nyxus-files", "name": "Files", "icon": "nyxus-files", "startupClass": ""}]
ASKS = [["image", {"image": "/x/shot.png", "appIcon": "nyxus-mail", "appName": "Mail"}],
        ["path", {"appIcon": "/usr/share/pixmaps/a.png", "appName": "Mail"}],
        ["named", {"appIcon": "nyxus-files", "appName": "Whatever"}],
        ["kde", {"appIcon": "kdeconnect", "appName": "KDE Connect"}],
        ["byEntry", {"appIcon": "", "appName": "something else", "desktopEntry": "nyxus-mail"}],
        ["byName", {"appIcon": "", "appName": "Mail"}],
        ["byClass", {"appIcon": "", "appName": "com.anthropic.Claude"}],
        ["fileIcon", {"appIcon": "", "appName": "Claude"}],
        ["badName", {"appIcon": "zz-no-such-icon", "appName": "Files"}],
        ["twins", {"appIcon": "", "appName": "Twin"}],
        ["unknown", {"appIcon": "", "appName": "Nobody Knows"}],
        ["notDrawn", {"appIcon": "", "appName": "Signal"}],
        ["empty", {"appIcon": "", "appName": ""}],
        ["proto", {"appIcon": "", "appName": "constructor"}],
        ["null", None]]
PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    id: root
    property var ents: %(ents)s
    property var asks: %(asks)s
%(iconFor)s
%(senderIcon)s
    Image { id: marked; source: "file://%(png)s#app"; asynchronous: false }
    Timer {
        interval: 600; running: true
        onTriggered: {
            var o = { marked: marked.status === Image.Ready };
            for (var i = 0; i < root.asks.length; i++) o[root.asks[i][0]] = String(root.iconFor(root.asks[i][1])).substring(0, 300);
            console.log("PROBE|" + JSON.stringify(o) + "|END");
            Qt.quit();
        }
    }
}
"""


@unittest.skipUnless(real("qs") and real("cage"), "qs and cage are needed to run Toasts.qml's functions")
class Sender(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0171n.", dir=os.environ.get("TMPDIR"))
        t = Path(cls.tmp.name)
        home, run, cfg = t / "home", t / "run", t / "cfg"
        for d in (home, run, cfg):
            d.mkdir(mode=0o700)
        (home / ".local/share/icons").mkdir(parents=True)
        shutil.copytree(THEME, home / ".local/share/icons/nyxus-4k", symlinks=True)
        cls.png = t / "claude logo.png"
        png(cls.png)
        shutil.copy(QS / "LookIcons.qml", cfg / "LookIcons.qml")
        (cfg / "Theme.qml").write_text(
            "pragma Singleton\nimport Quickshell\nSingleton { property bool lookMagma: false; property bool whiteIcons: false; property real dpr: 1\n"
            '  property string matteGroundA: "#1C1A22"; property string matteGroundB: "#08070B"; property real matteBloomA: 0.07\n'
            '  property real matteEdgeA: 0.16; property var matteInks: ["#E4E6EA", "#F0F1F3", "#F4F5F7", "#e0ada9", "#071318", "#cd5e56"] }\n')
        (cfg / "qmldir").write_text("singleton LookIcons 1.0 LookIcons.qml\nsingleton Theme 1.0 Theme.qml\n")
        both = function(TOASTS, "iconFor"), function(TOASTS, "senderIcon")
        assert both[1].count("DesktopEntries.applications.values") == 1
        (cfg / "shell.qml").write_text(PROBE % {"ents": json.dumps(ENTS) % {"png": str(cls.png)}, "asks": json.dumps(ASKS), "png": str(cls.png), "iconFor": both[0],
                                                  "senderIcon": both[1].replace("DesktopEntries.applications.values", "root.ents")})
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run), "XDG_DATA_DIRS": str(t / "no-system-icons"),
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
        self.g = self.got

    def test_what_the_sender_sent_comes_first(self):
        self.assertEqual(self.g["image"], "/x/shot.png")
        self.assertEqual(self.g["path"], "/usr/share/pixmaps/a.png")
        self.assertTrue(self.g["named"].endswith("/nyxus-4k/scalable/apps/nyxus-files.svg"), self.g["named"])

    def test_another_sets_name_for_a_thing_is_that_thing_in_colour(self):
        self.assertTrue(self.g["kde"].startswith("data:image/svg+xml;utf8,"), self.g["kde"][:60])

    def test_no_icon_sent_is_the_apps_own_icon(self):
        self.assertTrue(self.g["byEntry"].endswith("/nyxus-4k/scalable/apps/nyxus-mail.svg"), self.g["byEntry"])
        # one of OUR apps answers only to its exact id (T-0165 round 4): any program may call itself "Mail" or "Files",
        # and then the card keeps its bell rather than wear our app's icon
        self.assertEqual(self.g["byName"], "")
        self.assertEqual(self.g["badName"], "")

    def test_an_icon_that_is_a_file_is_marked_as_the_apps_and_loads(self):
        want = "file://" + str(self.png) + "#app"
        self.assertEqual(self.g["fileIcon"], want)
        self.assertEqual(self.g["byClass"], want)
        self.assertTrue(self.g["marked"], "a picture address with the mark does not load")
        pic = re.search(r"readonly property bool pic: [^\n]*?(/\\\.\(png\|jpe\?g\|webp\)\$/i)\.test\(card\.iconSrc\)", CARD)
        self.assertTrue(pic, "ToastCard.pic no longer tells a picture by its ending")
        self.assertIsNone(re.search(r"\.(png|jpe?g|webp)$", want, re.I), "the app's icon would be drawn as the notice's own picture")
        self.assertIsNotNone(re.search(r"\.(png|jpe?g|webp)$", str(self.png), re.I))

    def test_no_app_ever_gets_another_apps_icon(self):
        for key in ("twins", "unknown", "notDrawn", "empty", "proto", "null"):
            self.assertEqual(self.g[key], "", key)


if __name__ == "__main__":
    unittest.main(verbosity=1)
