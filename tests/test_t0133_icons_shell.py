"""T-0133: the shell draws the nyxus-4k theme on the bar, in Start and in Files.

  1. the rule    LookIcons.qml, loaded headless with a sandbox HOME: which names are shown as the theme's own
                 file (own; ownTile for the bar and Start: apps and devices only), where that file sits in a tile
                 (fit), the answer BEFORE the folders are listed and after, the one-colour signs and the level
                 pickers (battery, Wi-Fi, volume), and that on Magma every one of them answers "nothing".
  2. the tile    MatteTile.qml and TileFall.qml read that one rule, so a tile and its mirror cannot disagree, also
                 when a theme file is missing or will not load; the art gets no plate, pool, shadow or effect; a
                 plate with no icon name never asks.
  3. Files       every picture name the Files views can ask for is in the theme; the grid shows it.
  4. the theme   the battery keeps its level while it charges: drawn at the bar's size, the level bar has the
                 contrast the bar needs and 20, 40, 60, 80 and 100 % are different pictures; Wi-Fi off, Wi-Fi
                 with nothing joined and muted each carry a mark at full strength.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0133_icons_shell.py
"""
import importlib.util
import json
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
MAGMA = REPO / "icons" / "NYXUS-Magma"


def src(rel):
    return (QS / rel).read_text(encoding="utf-8")


def code(rel):
    """The file without its // comments, so a rule named in a note is not taken for the rule."""
    return "\n".join(re.sub(r"(^|\s)//.*$", "", ln).rstrip() for ln in src(rel).splitlines())


def block(text, opener):
    """The { ... } body that follows `opener`."""
    i = text.index(opener)
    i = text.index("{", i)
    depth, j = 0, i
    while True:
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[i:j + 1]
        j += 1


PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    function ask(tag) {
        var o = { listed: LookIcons.listed, root: LookIcons.root4k, path: {}, own: {}, sign: {} };
        var names = %(names)s;
        o.tile = {};
        for (var i = 0; i < names.length; i++) { o.path[names[i]] = LookIcons.path(names[i]); o.own[names[i]] = LookIcons.own(names[i]); o.tile[names[i]] = LookIcons.ownTile(names[i]); }
        var signs = %(signs)s;
        for (var j = 0; j < signs.length; j++) o.sign[signs[j]] = LookIcons.sign(signs[j]);
        var f = LookIcons.fit(LookIcons.own("nyxus-files"), 40), g = LookIcons.fit(LookIcons.own("nyxus-files"), 41),
            h = LookIcons.fit(LookIcons.own("folder"), 62), d = LookIcons.fit(LookIcons.own("drive-harddisk"), 64);
        o.fit40 = [f.x, f.y, f.width, f.height]; o.fit41 = [g.x, g.y, g.width, g.height];
        o.fitFolder = [h.x, h.y, h.width, h.height]; o.fitDevice = [d.x, d.y, d.width, d.height];
        o.batt = {};
        o.step = {};
        for (var k = 0; k <= 100; k++) {
            o.step[k] = LookIcons.batteryStep(k);
            o.batt[k] = LookIcons.batterySign(k, false); o.batt[k + "c"] = LookIcons.batterySign(k, true);
        }
        o.stepOdd = [LookIcons.batteryStep(-4), LookIcons.batteryStep(250), LookIcons.batteryStep(undefined), LookIcons.batteryStep(99.9)];
        o.wifi = { off: LookIcons.wifiSign(false, true, 80), none: LookIcons.wifiSign(true, false, 0), cable: LookIcons.wifiSign(true, false, 90),
                   w0: LookIcons.wifiSign(true, true, 0), w10: LookIcons.wifiSign(true, true, 10),
                   w40: LookIcons.wifiSign(true, true, 40), w60: LookIcons.wifiSign(true, true, 60), w90: LookIcons.wifiSign(true, true, 90) };
        o.plate = LookIcons.plateSvg("#111111", "#222222", LookIcons.inked("<g a='{c0}' b='{c4}'/>", false), false);
        o.plateBleed = LookIcons.plateSvg("#111111", "#222222", LookIcons.inked("<g a='{c0}' b='{c4}'/>", true), true);
        o.houseApp = [LookIcons.houseApp("nyxus-files"), LookIcons.houseApp("nyxus-cards"), LookIcons.houseApp("chromium"), LookIcons.houseApp("")];
        o.vol = { muted: LookIcons.volumeSign(0.8, true), low: LookIcons.volumeSign(0.1, false), mid: LookIcons.volumeSign(0.5, false),
                  high: LookIcons.volumeSign(0.9, false) };
        o.house = {};
        for (var n in LookIcons.houseSign) o.house[n] = [LookIcons.houseSign[n], LookIcons.signFor(n) !== null];
        o.entry = {};
        var home = LookIcons.homeDir, ents = %(ents)s;
        for (var e = 0; e < ents.length; e++) {
            var en = ents[e][1]; if (en.path !== undefined) en.path = home + en.path;
            o.entry[ents[e][0]] = [LookIcons.entryName(en), LookIcons.entryArt(en)];
        }
        o.entryNull = LookIcons.entryName(null) === "" && LookIcons.entryArt(undefined) === "";
        o.houseUnknown = LookIcons.signFor("night") === null && LookIcons.signFor("") === null && LookIcons.sign("zz-none") === null;
        console.log("PROBE|" + tag + "|" + JSON.stringify(o) + "|END");
    }
    Component.onCompleted: { ask("cold"); Theme.lookMagma = true; ask("coldmagma"); Theme.lookMagma = false; }
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (!LookIcons.listed) return;
            running = false;
            ask("listed");
            Theme.lookMagma = true;
            ask("magma");
            Qt.quit();
        }
    }
}
"""


@unittest.skipUnless(shutil.which("qs") and shutil.which("cage"), "qs and cage are needed to load LookIcons.qml")
class TheRule(unittest.TestCase):
    NAMES = ["nyxus-files", "nyxus-terminal", "nyxus-media", "nyxus-settings", "nyxus-mail", "file-manager", "folder", "folder-documents",
             "user-desktop", "drive-harddisk", "computer", "text-plain", "application-pdf", "application-x-executable",
             "audio-volume-high", "bluetooth-active",
             "system-search", "audio-volume-high-symbolic", "chromium", "firefox", "zz-no-such-icon", ""]
    SIGNS = ["bluetooth-active", "bluetooth-disabled", "battery-level-60", "battery-level-60-charging", "battery-charging",
             "battery-level-100-charging", "battery-full-charging", "network-wireless-offline", "network-wireless-disabled",
             "network-wireless-signal-none", "network-wireless-signal-weak", "audio-volume-muted"] \
        + ["battery-level-%d%s" % (n, c) for n in range(0, 101, 10) for c in ("", "-charging")]

    # what a folder listing hands the views (files-io.py): name -> [entry, the theme's picture for it]
    ENTS = {"docs": [{"dir": True, "path": "/Documents"}, "folder-documents"],
            "desktop": [{"dir": True, "path": "/Desktop"}, "user-desktop"],
            "deep": [{"dir": True, "path": "/Work/Documents"}, "folder"],          # only the home folder's own
            "plain": [{"dir": True, "path": "/Sample"}, "folder"],
            "png": [{"dir": False, "kind": "image", "type": "PNG"}, "image-png"],
            "webp": [{"dir": False, "kind": "image", "type": "webp"}, "image-x-generic"],
            "mp4": [{"dir": False, "kind": "video", "type": "mp4"}, "video-mp4"],
            "mp3": [{"dir": False, "kind": "audio", "type": "mp3"}, "audio-mpeg"],
            "zip": [{"dir": False, "kind": "archive", "type": "zip"}, "application-zip"],
            "tar": [{"dir": False, "kind": "archive", "type": "tar"}, "application-x-archive"],
            "pdf": [{"dir": False, "kind": "pdf", "type": "pdf"}, "application-pdf"],
            "py": [{"dir": False, "kind": "code", "type": "py"}, "text-x-python"],
            "sh": [{"dir": False, "kind": "code", "type": "sh"}, "application-x-shellscript"],
            "html": [{"dir": False, "kind": "code", "type": "html"}, "text-x-generic"],
            "txt": [{"dir": False, "kind": "text", "type": "txt"}, "text-plain"],
            "odt": [{"dir": False, "kind": "doc", "type": "odt"}, "x-office-document"],
            "ttf": [{"dir": False, "kind": "", "type": "ttf"}, "font-ttf"],
            "unknown": [{"dir": False, "kind": "", "type": ""}, "application-octet-stream"]}      # T-0171 drew the plain sheet

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0133.")
        t = Path(cls.tmp.name)
        home, run, cfg = t / "home", t / "run", t / "cfg"
        for d in (home, run, cfg):
            d.mkdir(mode=0o700)
        for theme in (THEME, MAGMA):
            shutil.copytree(theme, home / ".local/share/icons" / theme.name, symlinks=True)
        cls.icons = home / ".local/share/icons"
        four = {p.stem for p in THEME.glob("scalable/apps/*.svg")}
        magma = {p.stem for p in MAGMA.glob("scalable/apps/*.svg")}
        cls.both = sorted(four & magma)[0] if four & magma else None
        names = cls.NAMES + ([cls.both] if cls.both else [])
        shutil.copy(QS / "LookIcons.qml", cfg / "LookIcons.qml")
        (cfg / "Theme.qml").write_text(
            "pragma Singleton\nimport Quickshell\nSingleton { property bool lookMagma: false\n"
            '  property string matteGroundA: "#1C1A22"; property string matteGroundB: "#08070B"; property real matteBloomA: 0.07\n'
            '  property real matteEdgeA: 0.16; property var matteInks: ["#E4E6EA", "#F0F1F3", "#F4F5F7", "#e0ada9", "#071318", "#cd5e56"] }\n')
        (cfg / "qmldir").write_text("singleton LookIcons 1.0 LookIcons.qml\nsingleton Theme 1.0 Theme.qml\n")
        (cfg / "shell.qml").write_text(PROBE % {"names": json.dumps(names), "signs": json.dumps(cls.SIGNS),
                                                  "ents": json.dumps([[k, v[0]] for k, v in cls.ENTS.items()])})
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        # no core dumps: a crash in here must not raise the live desktop's crash notice
        r = subprocess.run(["timeout", "-k", "5", "40", "cage", "--", "qs", "-p", str(cfg / "shell.qml")],
                           env=env, capture_output=True, text=True,
                           preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
        cls.log = r.stdout + r.stderr
        cls.got = {m[0]: json.loads(m[1]) for m in re.findall(r"PROBE\|(\w+)\|(.*)\|END", cls.log)}

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def at(self, tag):
        self.assertIn(tag, self.got, self.log[-3000:])
        return self.got[tag]

    def url(self, sub, name):
        return "file://%s/nyxus-4k/%s/%s.svg" % (self.icons, sub, name)

    def test_the_first_answer_is_the_final_answer(self):
        cold, listed = self.at("cold"), self.at("listed")
        self.assertFalse(cold["listed"], "the first question must come before the folders are listed, or this test says nothing")
        self.assertTrue(listed["listed"])
        self.assertEqual(cold["root"], str(self.icons / "nyxus-4k"))
        # T-0171: a browser whose own logo must win over the inherited theme's grey globe (LookIcons.brandNames) is found by
        # the same listing, so its answer is the one name that may change when the listing lands, once, at the shell's start
        brands = set(re.findall(r'"([a-z-]+)"', re.search(r"readonly property var brandNames: \[([^\]]*)\]", code("LookIcons.qml")).group(1)))
        self.assertIn("chromium", brands)
        for d in (cold["path"], listed["path"]):
            for b in brands:
                d.pop(b, None)
        self.assertEqual(cold["path"], listed["path"], "an icon would change (flicker) when the listing lands")
        self.assertEqual(cold["own"], listed["own"])
        self.assertEqual(cold["path"]["nyxus-files"], self.url("scalable/apps", "nyxus-files"))
        self.assertEqual(cold["path"]["audio-volume-high-symbolic"], self.url("symbolic/status", "audio-volume-high-symbolic"))

    def test_own_is_the_whole_object_art_and_nothing_else(self):
        for tag in ("cold", "listed"):
            own = self.at(tag)["own"]
            for sub, name in (("scalable/apps", "nyxus-files"), ("scalable/apps", "nyxus-terminal"), ("scalable/apps", "nyxus-media"),
                              ("scalable/apps", "nyxus-settings"), ("scalable/apps", "file-manager"), ("scalable/apps", "chromium"), ("scalable/places", "folder"),
                              ("scalable/places", "folder-documents"), ("scalable/places", "user-desktop"),
                              ("scalable/devices", "drive-harddisk"), ("scalable/mimetypes", "text-plain"),
                              ("scalable/mimetypes", "application-pdf")):
                self.assertEqual(own[name], self.url(sub, name), tag)
            # a glyph-only sign is never shown as a colour file on the glass, and a name the theme does not draw keeps today's sign
            for name in ("audio-volume-high", "bluetooth-active", "system-search", "audio-volume-high-symbolic", "firefox",
                         "zz-no-such-icon", ""):
                self.assertEqual(own[name], "", "%s (%s)" % (name, tag))

    def test_a_tile_takes_apps_and_devices_only(self):
        # VER-0345 fault 2: the shell gives "application-x-executable" (a sheet, in mimetypes) to a pin with no icon and to
        # a window with no app id. As a tile's art that dropped the plate and left a bare sheet on the bar. A folder or a
        # sheet is Files' picture, never a tile's.
        for tag in ("cold", "listed"):
            g = self.at(tag)
            tile, own = g["tile"], g["own"]
            for sub, name in (("scalable/apps", "nyxus-files"), ("scalable/apps", "nyxus-mail"), ("scalable/apps", "file-manager"), ("scalable/apps", "chromium"),
                              ("scalable/devices", "drive-harddisk"), ("scalable/devices", "computer")):
                self.assertEqual(tile[name], self.url(sub, name), tag)
            for name in ("application-x-executable", "text-plain", "application-pdf", "folder", "folder-documents", "user-desktop"):
                self.assertEqual(tile[name], "", "%s must keep its plate on the bar (%s)" % (name, tag))
                self.assertNotEqual(own[name], "", "%s is still Files' picture (%s)" % (name, tag))
            for name in ("audio-volume-high", "firefox", "zz-no-such-icon", ""):
                self.assertEqual(tile[name], "", tag)
        self.assertRegex(code("Tasks.qml"), r'icon: e\.icon \|\| "application-x-executable"')      # the default this is about

    def test_magma_is_as_it_was(self):
        # VER-0345 fault 5: on Magma the theme answers "nothing" to every question the shell's surfaces ask, so the tile,
        # its mirror, Start, Files, the bar's signs and the Control Center all take the drawing they had before T-0133
        # (Mail, which the overlay does not draw, had turned into a plum nyxus-4k tile beside etched ones).
        m, ice = self.at("magma"), self.at("listed")
        for name in self.NAMES + ([self.both] if self.both else []):
            self.assertEqual(m["own"][name], "", name)
            self.assertEqual(m["tile"][name], "", name)
        self.assertNotEqual(ice["tile"]["nyxus-mail"], "")
        for name, art in m["sign"].items():
            self.assertIsNone(art, name)
        for k, art in list(m["batt"].items()) + list(m["wifi"].items()) + list(m["vol"].items()):
            self.assertIsNone(art, k)
        for name, (_theme_name, found) in m["house"].items():
            self.assertFalse(found, name)
        for key, (name, art) in m["entry"].items():
            self.assertEqual(art, "", key)                     # Files keeps its house glyphs
        # path() itself is the one from before T-0133: the overlay first, then nyxus-4k (T-0121)
        self.assertEqual(m["path"]["nyxus-mail"], ice["path"]["nyxus-mail"])
        # ... and it answers WHEN it did before: not ahead of the listing. The bar's mirror shows an art only if it was
        # there from the start, so an early answer on Magma put a plum nyxus-4k Mail under the etched Mail tile, where
        # ship's mirror is empty (measured in the sealed bar, 2026-12-23: 440 changed pixels, now 0).
        early, ice_early = self.at("coldmagma"), self.at("cold")
        self.assertFalse(early["listed"])
        drawn = [n for n in self.NAMES if "/nyxus-4k/" in ice["path"][n]]
        self.assertIn("nyxus-mail", drawn)
        for name in drawn:
            self.assertNotIn("/nyxus-4k/", early["path"][name], name)
            self.assertIn("/nyxus-4k/", ice_early["path"][name], name)
        self.assertRegex(code("LookIcons.qml"), r"if \(!Theme\.lookMagma && !li\.listed && li\.root4k !== \"\"")
        if self.both:
            self.assertIn("/NYXUS-Magma/", m["path"][self.both])
            self.assertIn("/nyxus-4k/", ice["own"][self.both])

    def test_the_house_plate_is_one_drawing(self):
        # the tile (MatteTile) and the bar's mirror (TileFall) both build the template plate here
        g = self.at("cold")
        p = g["plate"]
        self.assertTrue(p.startswith('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512"><defs>'))
        for part in ('stop-color="#1C1A22"', 'stop-color="#08070B"', 'stop-color="#111111" stop-opacity="0.07"', 'stop-color="#222222"',
                     '<rect x="26" y="26" width="460" height="460" rx="116" fill="url(#ground)"/>',
                     '<path d="M80 60 H432" stroke="url(#arc)" stroke-width="14" stroke-linecap="round" fill="none"/>',
                     'stroke="#111111" stroke-opacity="0.16" stroke-width="2"/>', "<g a='#E4E6EA' b='#071318'/></svg>"):
            self.assertIn(part, p)
        self.assertNotIn("<rect", g["plateBleed"])
        self.assertIn("<g a='#F3EEF2' b='#050407'/></svg>", g["plateBleed"])
        self.assertEqual(g["houseApp"], [True, False, False, False])

    def test_fit_matches_the_house_plate_on_whole_pixels(self):
        g = self.at("cold")
        self.assertEqual(g["fit40"], [-2, -1, 44, 44])       # plate 212/256 of 44 = 36.4 px = the house plate 460/512 of 40 = 35.9 px
        self.assertEqual(g["fit41"][2] % 2, 1)               # an odd tile takes an odd picture: both centres on a pixel
        self.assertEqual((41 - g["fit41"][2]) % 2, 0)
        self.assertEqual(g["fitFolder"], [0, 0, 62, 62])     # folders and sheets fill their box as drawn
        self.assertEqual(g["fitDevice"][2], g["fitDevice"][3])
        self.assertGreater(g["fitDevice"][2], 64)            # a device plate is sized like an app plate

    def test_files_entries(self):
        for tag in ("cold", "listed"):
            got = self.at(tag)["entry"]
            for key, (_ent, want) in self.ENTS.items():
                name, art = got[key]
                self.assertEqual(name, want, "%s (%s)" % (key, tag))
                if want == "":
                    self.assertEqual(art, "", key)          # the view keeps its house glyph
                else:
                    self.assertRegex(art, r"^file://.*/nyxus-4k/scalable/(places|mimetypes)/%s\.svg$" % re.escape(want), key)
        self.assertTrue(self.at("cold")["entryNull"])

    def test_signs(self):
        g = self.at("cold")
        for name in self.SIGNS:
            s = g["sign"][name]
            self.assertTrue(s and 1 <= len(s) <= 4, name)
            for part in s:
                self.assertTrue(part[0].startswith("M"), name)
                self.assertTrue(0 < part[1] <= 1, name)
        self.assertEqual(g["sign"]["battery-full-charging"], g["sign"]["battery-charging"])       # an alias answers as its target
        # in one colour, full and charging must not read as empty and charging
        self.assertNotEqual(g["sign"]["battery-level-100-charging"], g["sign"]["battery-charging"])
        self.assertNotEqual(g["sign"]["bluetooth-active"], g["sign"]["bluetooth-disabled"])
        self.assertTrue(g["houseUnknown"], "a name with no twin must answer null, so the caller keeps its own drawing")

    def test_battery_steps_round_down(self):
        # VER-0345 fault 6: the sign never shows more than there is. Ten steps of 10 %, always the step at or under the
        # charge: 90 % is not drawn as full, 30 % not as 40, 99 % is the 90 step, and under 10 % the body is empty.
        g = self.at("cold")
        s, b, step = g["sign"], g["batt"], g["step"]
        for p in range(0, 101):
            want = p // 10 * 10
            self.assertEqual(step[str(p)], want, p)
            self.assertLessEqual(step[str(p)], p)
            self.assertEqual(b[str(p)], s["battery-level-%d" % want], p)
            self.assertEqual(b["%dc" % p], s["battery-level-%d-charging" % want], p)
            self.assertIsNotNone(b[str(p)], p)
        self.assertEqual(g["stepOdd"], [0, 100, 0, 90])
        self.assertNotEqual(b["90"], b["100"])
        self.assertNotEqual(b["30"], b["40"])
        self.assertEqual(len({json.dumps(b[str(p)]) for p in range(0, 101, 10)}), 11)
        self.assertEqual(len({json.dumps(b["%dc" % p]) for p in range(0, 101, 10)}), 11, "charging must not hide the level")
        for p in range(0, 101, 10):
            self.assertNotEqual(b[str(p)], b["%dc" % p], p)

    def test_wifi_and_volume_levels(self):
        g = self.at("cold")
        w, s = g["wifi"], g["sign"]
        self.assertEqual(len({json.dumps(v) for k, v in w.items() if k != "cable"}), 7, "off, nothing joined, no signal and four strengths")
        self.assertEqual(w["off"], s["network-wireless-disabled"])
        # VER-0345 fault 4: on with nothing joined (a computer on a cable, no adapter) is its own sign whatever strength is
        # reported, and it carries a part at full ink
        self.assertEqual(w["none"], s["network-wireless-offline"])
        self.assertEqual(w["cable"], w["none"])
        self.assertEqual(w["w0"], s["network-wireless-signal-none"])
        self.assertEqual(w["w10"], s["network-wireless-signal-weak"])
        for k in ("off", "none", "w10", "w40", "w60", "w90"):
            self.assertIn(1, [part[1] for part in w[k]], "%s has no part at full ink" % k)
        self.assertEqual(len({json.dumps(v) for v in g["vol"].values()}), 4)
        self.assertEqual(g["vol"]["muted"], s["audio-volume-muted"])
        self.assertIn(1, [part[1] for part in g["vol"]["muted"]])

    def test_every_house_name_has_its_twin(self):
        house = self.at("cold")["house"]
        self.assertGreaterEqual(len(house), 20)
        for name, (theme_name, found) in house.items():
            self.assertTrue(found, "%s -> %s is not in the tables" % (name, theme_name))
        self.assertEqual(house["bt"][0], "bluetooth-active")          # Bluetooth is the rune
        self.assertEqual(house["bt-off"][0], "bluetooth-disabled")
        self.assertEqual(house["wifi-off"][0], "network-wireless-disabled")
        self.assertEqual(house["wifi-none"][0], "network-wireless-offline")


class TheTile(unittest.TestCase):
    def test_tile_and_mirror_read_one_rule(self):
        tile, fall = code("MatteTile.qml"), code("TileFall.qml")
        for text, who in ((tile, "ai"), (fall, "f")):
            self.assertRegex(text, r"own4k:[^\n]*LookIcons\.ownTile\(%s\.icon\)" % who)       # apps and devices only
            self.assertNotRegex(text, r"LookIcons\.own\(")
            self.assertRegex(text, r"fit4k:[^\n]*LookIcons\.fit\(%s\.own4k, " % who)
            self.assertEqual(len(re.findall(r"source: %s\.own4k\b" % who, text)), 1)
            self.assertRegex(text, r"sourceSize: Qt\.size\(Math\.round\(%s\.fit4k\.width \* (ai|Theme)\.dpr\)" % who)
        # the same size on both: the tile's edge
        self.assertIn("LookIcons.fit(ai.own4k, ai.size)", tile)
        self.assertIn("LookIcons.fit(f.own4k, f.tileH)", fall)

    def test_the_art_is_one_plain_image(self):
        tile = code("MatteTile.qml")
        img = block(tile, "Image {\n        visible: ai.is4k")
        for word in ("layer.", "MultiEffect", "ShaderEffect", "Behavior", "Animation", "opacity", "asynchronous: true"):
            self.assertNotIn(word, img)
        # nothing of the house tile is drawn under it
        self.assertRegex(tile, r"readonly property bool plated: [^\n]*!ai\.is4k")
        self.assertRegex(tile, r"readonly property var art: !ai\.is4k &&")
        self.assertRegex(tile, r"visible: ai\.bleed && !ai\.is4k")
        self.assertRegex(tile, r"active: ai\.shadow && !ai\.bleed && !ai\.is4k")

    def test_a_button_plate_never_asks_the_theme(self):
        tile = code("MatteTile.qml")
        self.assertRegex(tile, r'own4k: ai\.icon === "" \|\| ai\.glyphSvg !== "" \|\| ai\.dead \? ""')
        # the Files toolbar uses the tile as a plate with no icon name
        self.assertNotRegex(code("files/FiTile.qml"), r"MatteTile\s*\{[^}]*\bicon:\s*\"nyxus-")

    def test_a_file_that_will_not_load_falls_back(self):
        self.assertRegex(code("MatteTile.qml"), r"onStatusChanged: if \(status === Image\.Error\) ai\.dead = true")
        self.assertRegex(code("TileFall.qml"), r'own4k: f\.icon === "" \|\| rule\.dead \? ""')

    def test_the_mirror_switches_by_opacity(self):
        # inside the hidden capture a node that turns visible later is not drawn: the fall went empty when a tile's
        # art changed while the shell ran (measured 2026-12-23), and stayed empty when a theme file was missing
        # (VER-0345 fault 3). So no picture of an app in the fall is switched by `visible`, off Magma.
        fall = code("TileFall.qml")
        self.assertIn("readonly property bool asWas: Theme.lookMagma", fall)
        # every `visible` in the file: two that only Magma can turn off, and the Start button's own two
        self.assertEqual(re.findall(r"visible: ([^;\n]*)", fall),
                         ["!f.asWas || !rule.ownPlate", '!f.asWas || rule.src !== ""', "f.mark >= 0", 'f.label !== ""'])
        # T-0185, changed: the plate is also not drawn under another maker's bare logo in the dock (`bareLogo`, never on
        # Magma: it needs !asWas), and the nyxus-4k file gives way to the app's bare sign there (`isBare`). Still by opacity.
        self.assertIn("opacity: f.asWas || !(f.whole || rule.ownPlate || f.bareLogo) ? 1 : 0", fall)      # the chip plate
        self.assertIn("opacity: f.is4k && !f.isBare ? 1 : 0", fall)                                      # the nyxus-4k file
        self.assertIn('opacity: f.etch !== "" ? 1 : 0', fall)                               # the tile's template plate
        self.assertIn('opacity: !f.asWas && (f.whole || rule.src === "") ? 0 : rule.ownPlate ? 1 : Theme.aLogo', fall)   # any other theme's art
        self.assertIn("opacity: on ? Theme.aLogo : 0", fall)                                # the letter
        self.assertIn('opacity: f.icon === "" && f.glyphUrl !== "" ? 1 : 0', fall)          # the house glyph of a tile with no icon name

    def test_on_magma_the_mirror_switches_as_it_did(self):
        # VER-0345 fault 5: Magma is as it was. Its fall showed the overlay's art, and for an art found late (Mail, which
        # the overlay does not draw; an app with the shell's default icon) nothing: the old `visible` switch. Before
        # T-0133 the plate had `visible: !rule.ownPlate` and the art `visible: rule.src !== ""`, `source: rule.src`,
        # `opacity: rule.ownPlate ? 1 : Theme.aLogo`. With asWas true each expression below is exactly that one.
        fall = code("TileFall.qml")
        plate = block(fall, "Rectangle {")                                                              # the first one: the chip plate
        self.assertIn("visible: !f.asWas || !rule.ownPlate", plate)                                     # asWas: !rule.ownPlate
        self.assertIn("opacity: f.asWas || !(f.whole || rule.ownPlate || f.bareLogo) ? 1 : 0", plate)                 # asWas: 1
        art = block(fall, "Image {\n        anchors.centerIn: parent\n        readonly property real px: rule.ownPlate")
        self.assertIn('visible: !f.asWas || rule.src !== ""', art)                                      # asWas: rule.src !== ""
        self.assertIn('opacity: !f.asWas && (f.whole || rule.src === "") ? 0 : rule.ownPlate ? 1 : Theme.aLogo', art)
        self.assertIn('source: f.whole ? "" : rule.src', art)                                           # whole is false on Magma:
        self.assertIn("readonly property var etchArt: f.is4k || Theme.lookMagma ||", fall)              #   no template plate,
        self.assertIn('readonly property bool whole: f.is4k || f.etch !== ""', fall)                    #   and no nyxus-4k file
        self.assertRegex(block(code("LookIcons.qml"), "function own(name)"), r'if \(Theme\.lookMagma\)\s*return "";')

    def test_tile_and_mirror_fall_back_to_the_same_picture(self):
        # VER-0345 fault 3. When the nyxus-4k file of a house app is missing or will not load, the tile draws its
        # template plate (the glyph from MatteGlyphs.js on LookIcons.plateSvg). The mirror must draw that, not another
        # theme's file, the etch glyph or nothing.
        tile, fall = code("MatteTile.qml"), code("TileFall.qml")
        self.assertIn('readonly property var art: !ai.is4k && ai.glyphSvg === "" && LookIcons.houseApp(ai.icon) ? MG.glyphs[ai.icon] : undefined', tile)
        self.assertIn("readonly property string svg: LookIcons.plateSvg(ai.pair[0], ai.pair[1], ai.art !== undefined ? ai._ink(ai.art[1]) : ai._ink(ai.glyphSvg), ai.bleed)", tile)
        self.assertIn("function _ink(s) { return LookIcons.inked(s, ai.bleed); }", tile)
        self.assertIn(": ai.art !== undefined ? Theme.matteHues[ai.art[0]] : Theme.matteIceHue", tile)
        self.assertIn('import "MatteGlyphs.js" as MG', fall)
        self.assertIn("readonly property var etchArt: f.is4k || Theme.lookMagma || !LookIcons.houseApp(f.icon) ? undefined : MG.glyphs[f.icon]", fall)
        self.assertIn("LookIcons.plateSvg(Theme.matteHues[f.etchArt[0]][0], Theme.matteHues[f.etchArt[0]][1], LookIcons.inked(f.etchArt[1], false), false)", fall)
        img = block(fall, "Image {\n        opacity: f.etch !== \"\" ? 1 : 0")
        self.assertIn('"data:image/svg+xml;utf8," + encodeURIComponent(f.etch)', img)       # as the tile hands it to its Image
        self.assertIn("width: f.tileH; height: f.tileH", img)
        self.assertIn("Qt.size(Math.round(f.tileH * Theme.dpr), Math.round(f.tileH * Theme.dpr))", img)
        self.assertIn('"data:image/svg+xml;utf8," + encodeURIComponent(ai.svg)', tile)
        # the bar's tile does not set a hue or the bleed, so the two strings are the same (BarInlay)
        inlay = block(code("BarInlay.qml"), "delegate: MatteTile")
        self.assertNotRegex(inlay, r"\b(hue|deep|bleed|glyphSvg):")
        # with no theme file at all the art Image must not load the dead name again
        self.assertIn('source: f.whole ? "" : rule.src', fall)

    def test_the_mirror_shows_the_tiles_letter(self):
        # an app whose icon name no theme draws is a letter on the tile; its mirror showed the grid sign (on ship too)
        fall = code("TileFall.qml")
        txt = block(fall, "Text {\n        readonly property bool on:")
        self.assertIn('readonly property bool on: f.icon !== "" && rule.src === "" && !f.whole', txt)
        self.assertIn("text: f.name.charAt(0).toUpperCase()", txt)
        self.assertIn("readonly property bool letterPlate: !ai.template && ai.src === \"\"", code("MatteTile.qml"))

    def test_the_bar_and_start_still_draw_through_the_tile(self):
        self.assertRegex(code("BarInlay.qml"), r"MatteTile\s*\{")
        self.assertRegex(code("StartCard.qml"), r"component AppIcon: MatteTile")
        self.assertRegex(code("Bar.qml"), r"TileFall\s*\{")


class Files(unittest.TestCase):
    def names(self):
        look = code("LookIcons.qml")
        body = re.sub(r'case "[a-z]+":', "", block(look, "function entryName(ent)"))       # the kinds are the question, not a picture
        home = block(look, "readonly property var homeArt: (")
        return set(re.findall(r'"(folder|(?:folder|user|image|video|audio|application|text|x-office|font)-[a-z0-9-]+)"', body + home))

    def test_every_picture_files_can_ask_for_is_in_the_theme(self):
        names = self.names()
        self.assertGreaterEqual(len(names), 24)
        have = {p.stem for sub in ("places", "mimetypes") for p in (THEME / "scalable" / sub).glob("*.svg")}
        self.assertEqual(names - have, set())

    def test_only_the_themes_own_file_is_shown(self):
        self.assertRegex(block(code("LookIcons.qml"), "function entryArt(ent)"), r"li\.own\(n\)")
        self.assertIn('default: return "file";', block(code("Files.qml"), "function glyphName(ent)"))      # the house glyph is still there

    def test_the_grid_shows_it_and_keeps_the_glyph_as_fallback(self):
        grid = code("files/FiGridView.qml")
        img = block(grid, "Image {\n                id: cellArt")
        self.assertIn("LookIcons.entryArt(cell.modelData)", img)
        self.assertIn("status !== Image.Error", img)
        self.assertIn("Theme.dpr", img)
        for word in ("layer.", "MultiEffect", "Behavior"):
            self.assertNotIn(word, img)
        self.assertRegex(grid, r"SetGlyph \{[^}]*visible: !cellThumb\.visible && !cellArt\.visible")


def luminance(rgb):
    def lin(c):
        c /= 255.0
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def over(ink, ground, alpha):
    return tuple(ground[i] + (ink[i] - ground[i]) * alpha for i in range(3))


class TheTheme(unittest.TestCase):
    STEPS = tuple(range(0, 101, 10))
    # The bar draws the battery in a 24 px box (Vitals.qml), every other sign in 16 px.
    BATTERY_BOX, SIGN_BOX = 24, 16
    # What the bar puts under and into its signs, read off the off-screen renders of the real bar at 1x on 2026-12-23
    # (the pictures folder of this task has the frames and the numbers). Measured: the black glass with the paint off
    # (4, 4, 7); the brightest the living paint got under the status row in seven runs (89, 89, 91); the row's ink
    # while charging (212, 215, 220), which is the weaker of its two (resting: 226, 220, 224). The three below are those,
    # each taken a little to the hard side. The sign is the theme's outline filled with that ink, so the contrast of a
    # part is the ink's over the ground at the part's coverage.
    GLASS, PAINT, INK = (5, 5, 7), (92, 90, 96), (212, 215, 220)

    def twin(self, name):
        return THEME / "symbolic/status" / (name + "-symbolic.svg")

    def paths(self, name):
        return re.findall(r'<path d="([^"]+)"([^>]*)/>', self.twin(name).read_text(encoding="utf-8"))

    def coverage(self, name, box):
        """The twin drawn at `box` px: how much of each pixel its ink covers, 0..1, rows of columns."""
        from PIL import Image
        with tempfile.TemporaryDirectory(prefix="t0133-px.") as tmp:
            png = Path(tmp) / "a.png"
            subprocess.run(["rsvg-convert", "-w", str(box), "-h", str(box), "-o", str(png), str(self.twin(name))], check=True)
            a = Image.open(png).convert("RGBA").split()[3]
            return [[a.getpixel((x, y)) / 255.0 for x in range(box)] for y in range(box)]

    def test_the_battery_has_every_step_twice(self):
        for step in self.STEPS:
            for sub, tail in (("scalable/status", ""), ("symbolic/status", "-symbolic")):
                for chg in ("", "-charging"):
                    p = THEME / sub / ("battery-level-%d%s%s.svg" % (step, chg, tail))
                    self.assertTrue(p.is_file() and not p.is_symlink(), p)
        # the outline alone (the one-colour twin) tells the eleven apart, and each from the same level off the cable
        d = lambda name: tuple(p[0] for p in self.paths(name))
        self.assertEqual(len({d("battery-level-%d-charging" % s) for s in self.STEPS}), 11)
        self.assertEqual(len({d("battery-level-%d" % s) for s in self.STEPS}), 11)
        for s in self.STEPS:
            self.assertNotEqual(d("battery-level-%d-charging" % s), d("battery-level-%d" % s))

    def test_charging_keeps_the_level_bar_at_full_strength(self):
        # VER-0345 fault 1: the bar stood at 0.3 behind the bolt, 2.1:1 against the empty body. Nothing in a charging
        # battery is dimmed now: the bar is full ink, and the bolt is one more outline in the same even-odd path.
        for step in self.STEPS:
            parts = self.paths("battery-level-%d-charging" % step)
            for d, attrs in parts:
                self.assertNotIn("opacity", attrs, "battery-level-%d-charging has a dimmed part" % step)
            last_d, last_attrs = parts[-1]
            self.assertIn('fill-rule="evenodd"', last_attrs, step)
            subs = [x for x in last_d.split("M") if x]
            self.assertEqual(len(subs), 1 if step == 0 else 2, step)         # [bar,] bolt
            self.assertEqual(subs[-1].count("L"), 5, "the bolt is the six-point bolt")
            if step:
                # the same bar as off the cable
                self.assertEqual("M" + subs[0].strip(), self.paths("battery-level-%d" % step)[-1][0])

    def test_the_bolt_never_stands_on_the_bars_end(self):
        # A bolt in ink just past the bar's end reads as more bar, and a bolt cut out of the end hides it: with the bolt on
        # the body's middle at every level, 40 and 60 % looked alike at 24 px. So the bolt stands wholly beside the bar (up
        # to 40 %) or wholly inside it (from 50 %), a pixel or more clear of the bar's end and of the bar zone's own ends
        # at the bar's size (24 px: 1 px is 2.67 of the 64 units).
        px = 64.0 / self.BATTERY_BOX
        for step in self.STEPS:
            end = 11 + 35 * step / 100.0
            bolt = [x for x in self.paths("battery-level-%d-charging" % step)[-1][0].split("M") if x][-1]
            xs = [float(v) for v in re.findall(r"(-?[0-9.]+) -?[0-9.]+", bolt)]
            self.assertEqual(len(xs), 6, step)
            left, right = min(xs), max(xs)
            self.assertAlmostEqual(right - left, 11.2, places=1, msg="one bolt, the same at every level")
            if step < 50:
                self.assertGreaterEqual(left - end, px, "%d %%: the bolt touches the bar" % step)
                self.assertGreaterEqual(46 - right, px, step)
                self.assertAlmostEqual(left - end, 46 - right, places=1, msg="in the middle of the empty part")
            else:
                self.assertGreaterEqual(end - right, px, "%d %%: the bolt hides the bar's end" % step)
                self.assertGreaterEqual(left - 11, px, step)
                self.assertAlmostEqual(end - right, left - 11, places=1, msg="in the middle of the bar")

    @unittest.skipUnless(shutil.which("rsvg-convert"), "rsvg-convert is needed to draw the twins")
    def test_level_and_charging_read_at_the_bars_size(self):
        if importlib.util.find_spec("PIL") is None:
            self.skipTest("Pillow is needed to read the pictures")
        box = self.BATTERY_BOX
        k = box / 64.0
        rows = range(int(26 * k) + 1, int(38 * k))                # pixel rows wholly inside the bar (25..39 of 64)
        zone = range(int(11 * k), int(46 * k) + 1)                # pixel columns of the bar zone (11..46 of 64)
        pic, off = {}, {}
        for step in (20, 40, 60, 80, 100):
            cov = pic[step] = self.coverage("battery-level-%d-charging" % step, box)
            plain = off[step] = self.coverage("battery-level-%d" % step, box)
            # the bar is at full ink while charging: its strongest pixel is a whole pixel of ink ...
            best = max(cov[y][x] for y in rows for x in zone)
            self.assertGreater(best, 0.98, "%d %%: the bar is not at full ink while charging" % step)
            for ground, need, what in ((self.GLASS, 6.0, "the glass"), (self.PAINT, 4.5, "the paint")):
                c = contrast(over(self.INK, ground, best), ground)
                self.assertGreaterEqual(c, need, "%d %% charging: level bar %.1f:1 on %s, %s:1 is needed" % (step, c, what, need))
            # ... the bolt leaves most of the bar standing ...
            bar = sum(plain[y][x] for y in rows for x in zone)
            kept = sum(min(plain[y][x], cov[y][x]) for y in rows for x in zone)
            self.assertGreaterEqual(kept, 0.7 * bar, "%d %%: the bolt hides the bar" % step)
            # ... and the bar's end is drawn as it is off the cable: the pixel column that holds it, and the one before
            end = (11 + 35 * step / 100.0) * k
            for x in (int(end - 0.001), int(end - 0.001) - 1):
                for y in rows:
                    self.assertAlmostEqual(cov[y][x], plain[y][x], delta=0.02, msg="%d %%: the bolt is on the bar's end" % step)
            # the bolt is in the picture: it changes at least 6 px of ink against the same level off the cable
            diff = sum(abs(cov[y][x] - plain[y][x]) for y in range(box) for x in range(box))
            self.assertGreaterEqual(diff, 6.0, "%d %%: no bolt to be seen" % step)
        # 20, 40, 60, 80, 100 are told apart: from one to the next the picture changes by no less than it does off the cable
        # (a 20 % step is 2.6 px of bar in every row), in every single row of the bar
        for lo, hi in ((20, 40), (40, 60), (60, 80), (80, 100)):
            for y in rows:
                d = sum(abs(pic[hi][y][x] - pic[lo][y][x]) for x in zone)
                d0 = sum(abs(off[hi][y][x] - off[lo][y][x]) for x in zone)
                self.assertGreaterEqual(d0, 2.5, (lo, hi))
                self.assertGreaterEqual(d, d0 - 0.05, "%d and %d %% charging differ by only %.2f px in row %d (%.2f off the cable)" % (lo, hi, d, y, d0))

    def test_off_nothing_joined_and_muted_carry_a_full_mark(self):
        # VER-0345 fault 4 and the head's note: every part of "Wi-Fi on, nothing joined" stood at 0.26 (1.9:1 on the
        # glass); the small crosses of Wi-Fi off and muted did not read at 1x. Each now has a mark at full ink that is
        # no arc of the fan: a cross for nothing joined, a slash (as Bluetooth off has) for off and for muted.
        def parts(name):
            return [(d, float(re.search(r'opacity="([0-9.]+)"', a).group(1)) if "opacity" in a else 1.0) for d, a in self.paths(name)]
        fan = [d for d, _ in parts("network-wireless-signal-excellent")]
        slash = parts("bluetooth-disabled")[-1][0]
        for name, kind in (("network-wireless-offline", "cross"), ("network-wireless-disabled", "slash"), ("audio-volume-muted", "slash")):
            ps = parts(name)
            full = [d for d, o in ps if o == 1.0]
            self.assertEqual(len(full), 1, name)
            self.assertNotIn(full[0], fan, "%s: a lit arc would read as signal" % name)
            for d, o in ps:
                if o != 1.0:
                    self.assertGreaterEqual(o, 0.4, "%s: the dimmed part is too faint" % name)
            if kind == "slash":
                self.assertEqual(re.sub(r"[0-9. -]", "", full[0]), re.sub(r"[0-9. -]", "", slash), "%s: not the slash Bluetooth off has" % name)
            else:
                self.assertEqual(full[0].count("L"), 11, "a cross is twelve points")
        # the dimmed arcs of the strength steps were raised with them
        for name in ("none", "weak", "ok", "good"):
            for d, o in parts("network-wireless-signal-" + name):
                self.assertIn(o, (0.4, 1.0), name)
        self.assertEqual([o for _, o in parts("network-wireless-signal-none")], [0.4] * 4)

    @unittest.skipUnless(shutil.which("rsvg-convert"), "rsvg-convert is needed to draw the twins")
    def test_the_marks_read_at_the_bars_size(self):
        if importlib.util.find_spec("PIL") is None:
            self.skipTest("Pillow is needed to read the pictures")
        box = self.SIGN_BOX
        ref = self.coverage("bluetooth-disabled", box)             # the head's measure of a clear mark: the slash on Bluetooth off
        ref_best, ref_strong = max(v for row in ref for v in row), sum(v for row in ref for v in row if v > 0.5)
        for name in ("network-wireless-offline", "network-wireless-disabled", "audio-volume-muted"):
            cov = self.coverage(name, box)
            best = max(v for row in cov for v in row)
            self.assertGreaterEqual(best, ref_best - 0.02, name)
            self.assertGreaterEqual(best, 0.9, name)
            for ground, need in ((self.GLASS, 6.0), (self.PAINT, 4.5)):
                self.assertGreaterEqual(contrast(over(self.INK, ground, best), ground), need, name)
        # the two slashes carry as much strong ink as the one on Bluetooth off; the cross at least 8 px of it
        for name, need in (("network-wireless-disabled", 0.9 * ref_strong), ("audio-volume-muted", 0.9 * ref_strong), ("network-wireless-offline", 8.0)):
            strong = sum(v for row in self.coverage(name, box) for v in row if v > 0.5)
            self.assertGreaterEqual(strong, need, name)
        # nothing joined and off must not look like a signal: no arc of the fan is lit (what is strong sits in the mark's own
        # place), and the fan itself is still there, dimmed
        full = self.coverage("network-wireless-signal-excellent", box)
        fan_ink = sum(v for row in full for v in row)
        off = self.coverage("network-wireless-offline", box)
        top_half = sum(1 for y in range(box // 2) for x in range(box) if off[y][x] > 0.6)
        self.assertEqual(top_half, 0, "a lit arc in 'nothing joined'")
        for name in ("network-wireless-offline", "network-wireless-disabled", "network-wireless-signal-none"):
            cov = self.coverage(name, box)
            dim = sum(v for row in cov for v in row if v <= 0.45)
            self.assertGreater(dim, 0.25 * fan_ink, name)

    def test_the_guide_says_where_the_shell_draws_it(self):
        doc = (REPO / "docs/ICONS-4K.md").read_text()
        for word in ("## Where the shell draws it", "LookIcons.ownTile", "MatteTile.qml", "TileFall.qml", "battery-level-100-charging",
                     "network-wireless-disabled", "On the Magma look"):
            self.assertIn(word, doc)


if __name__ == "__main__":
    unittest.main()
