#!/usr/bin/env python3
"""T-0171 piece 3: every sky is the theme's colour drawing, the same one in the Weather app, the widgets and the clocks.

Until now every sky (hour, day, city, widget) was a white line mark, fog was drawn as an eye, and the theme had no
drawing for an overcast sky, fog, snow or a cloudy night. The real LookIcons.qml answers here in a sealed, headless
shell: which sky each kind of weather is, and that each has its colours, its one-ink twin, and nothing on Magma.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0171_weather.py"""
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
WEATHER = (QS / "Weather.qml").read_text(encoding="utf-8")
NEW = ["weather-overcast", "weather-fog", "weather-snow", "weather-few-clouds-night"]
KINDS = ["clear", "partly", "clouds", "wind", "fog", "drizzle", "rain", "heavyrain", "sleet", "snow", "storm", "", "zz", "constructor"]
NOT_SKIES = set()                                           # piece 8 drew the last two (windy, severe alert): every sky asked for is drawn


def real(tool):
    return shutil.which(tool, path="/usr/bin:/bin")


def status(name):
    return THEME / "scalable/status" / (name + ".svg")


def twin(name):
    return THEME / "symbolic/status" / (name + "-symbolic.svg")


class Theme(unittest.TestCase):
    def test_the_four_missing_skies_are_drawn_with_their_twins(self):
        for n in NEW:
            self.assertTrue(status(n).is_file() and not status(n).is_symlink(), n)
            self.assertTrue(twin(n).is_file() and not twin(n).is_symlink(), n)
            self.assertIn("<title>%s</title>" % n, status(n).read_text())

    def test_every_sky_the_rule_can_name_is_drawn(self):
        body = LOOK[LOOK.index("function weatherName(kind, day)"):]
        body = body[:body.index("\n    }\n")]
        names = set(re.findall(r'"(weather-[a-z-]+)"', body))
        self.assertGreaterEqual(len(names), 8)
        for n in names:
            self.assertTrue(status(n).is_file(), n)
            self.assertTrue(twin(n).is_file(), n)

    def test_every_sky_the_widget_can_ask_for_is_drawn(self):
        asked = set()
        for p in list(QS.glob("*.qml")) + list(QS.glob("*.js")) + list(QS.glob("*.py")):
            asked |= set(re.findall(r"(weather-[a-z-]+)-symbolic", p.read_text(encoding="utf-8", errors="replace")))
        self.assertGreaterEqual(len(asked), 10)
        for n in sorted(asked - NOT_SKIES):
            self.assertTrue(status(n).is_file(), n + " is asked for and not drawn")
            self.assertTrue(twin(n).is_file(), n)


class Wiring(unittest.TestCase):
    def test_fog_is_not_an_eye(self):
        g = WEATHER[WEATHER.index("function glyph(kind, day)"):WEATHER.index("function isWet(kind)")]
        self.assertNotIn('"eye"', g)

    def test_the_weather_app_draws_every_sky_through_the_one_part(self):
        self.assertEqual(len(re.findall(r"^\s*component SkyMark: Item \{", WEATHER, re.M)), 1)
        self.assertIn("LookIcons.Sign { id: smSign; visible: smSign.drawn; anchors.centerIn: parent; name: LookIcons.weatherName(sm.kind, sm.day)", WEATHER)
        self.assertGreaterEqual(len(re.findall(r"\bSkyMark \{", WEATHER)), 7)
        # the line glyph is left in three places only: the part's own fallback, the sky menu's rows and the places rail (AppNav draws its own icon)
        left = [ln.strip()[:60] for ln in WEATHER.splitlines() if "win.glyph(" in ln]
        self.assertEqual(len(left), 3, left)

    def test_the_widgets_and_clock_faces_ask_the_shared_signs(self):
        col = (QS / "WidgetColumn.qml").read_text(encoding="utf-8")
        self.assertEqual(len(re.findall(r"^\s*component Sky: Item \{", col, re.M)), 1)
        self.assertGreaterEqual(len(re.findall(r"^\s*Sky \{", col, re.M)), 4)
        self.assertNotRegex(col, r'Glyph \{[^\n]*(wxIcon|modelData\.icon)')
        for rel in ("WidgetColumn.qml", "MbClockFace.qml", "MxClockFace.qml"):
            s = (QS / rel).read_text(encoding="utf-8")
            self.assertIn('"weather-clear-night" : "weather-clear"', s, rel)
            self.assertIn('"nyxus-clock"', s, rel)
            self.assertIn('"nyxus-calendar"', s, rel)
        self.assertIn('name: "weather-clear"; box: 30', (QS / "WidgetGalleryTile.qml").read_text(encoding="utf-8"))


PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    function ask(tag) {
        var kinds = %(kinds)s, o = { name: {}, tint: {}, sign: {} };
        for (var i = 0; i < kinds.length; i++) {
            o.name[kinds[i] + "|d"] = LookIcons.weatherName(kinds[i], true);
            o.name[kinds[i] + "|n"] = LookIcons.weatherName(kinds[i], false);
            o.name[kinds[i] + "|u"] = LookIcons.weatherName(kinds[i], undefined);
        }
        var names = %(names)s;
        for (var n = 0; n < names.length; n++) {
            var t = LookIcons.tint(names[n]);
            o.tint[names[n]] = t === null ? null : t.map(function (g) { return g[3]; });
            o.sign[names[n]] = LookIcons.sign(names[n]) !== null;
        }
        console.log("PROBE|" + tag + "|" + JSON.stringify(o) + "|END");
    }
    Timer {
        interval: 300; running: true
        onTriggered: {
            ask("colour");
            Theme.whiteIcons = true; ask("white"); Theme.whiteIcons = false;
            Theme.lookMagma = true; ask("magma"); Theme.lookMagma = false;
            Qt.quit();
        }
    }
}
"""
NAMES = ["weather-clear", "weather-clear-night", "weather-few-clouds", "weather-few-clouds-night", "weather-overcast", "weather-fog", "weather-showers",
         "weather-snow", "weather-storm", "weather-clouds", "weather-clouds-night", "weather-mist", "weather-showers-scattered", "weather-snow-scattered",
         "weather-windy", "weather-severe-alert"]


@unittest.skipUnless(real("qs") and real("cage"), "qs and cage are needed to load LookIcons.qml")
class Live(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0171w.", dir=os.environ.get("TMPDIR"))
        t = Path(cls.tmp.name)
        home, run, cfg = t / "home", t / "run", t / "cfg"
        for d in (home, run, cfg):
            d.mkdir(mode=0o700)
        shutil.copy(QS / "LookIcons.qml", cfg / "LookIcons.qml")
        (cfg / "Theme.qml").write_text(
            "pragma Singleton\nimport Quickshell\nSingleton { property bool lookMagma: false; property bool whiteIcons: false; property real dpr: 1\n"
            '  property string matteGroundA: "#1C1A22"; property string matteGroundB: "#08070B"; property real matteBloomA: 0.07\n'
            '  property real matteEdgeA: 0.16; property var matteInks: ["#E4E6EA", "#F0F1F3", "#F4F5F7", "#e0ada9", "#071318", "#cd5e56"] }\n')
        (cfg / "qmldir").write_text("singleton LookIcons 1.0 LookIcons.qml\nsingleton Theme 1.0 Theme.qml\n")
        (cfg / "shell.qml").write_text(PROBE % {"kinds": json.dumps(KINDS), "names": json.dumps(NAMES)})
        env = {"LANG": "C.UTF-8", "PATH": "/usr/bin:/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(run),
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

    def test_which_sky_a_kind_of_weather_is(self):
        n = self.c["name"]
        want = {"clear": ("weather-clear", "weather-clear-night"), "partly": ("weather-few-clouds", "weather-few-clouds-night"),
                "clouds": ("weather-overcast",) * 2, "wind": ("weather-windy",) * 2, "fog": ("weather-fog",) * 2, "drizzle": ("weather-showers",) * 2, "rain": ("weather-showers",) * 2,
                "heavyrain": ("weather-showers",) * 2, "sleet": ("weather-snow",) * 2, "snow": ("weather-snow",) * 2, "storm": ("weather-storm",) * 2,
                "": ("weather-overcast",) * 2, "zz": ("weather-overcast",) * 2, "constructor": ("weather-overcast",) * 2}
        for kind, (day, night) in want.items():
            self.assertEqual(n[kind + "|d"], day, kind)
            self.assertEqual(n[kind + "|n"], night, kind)
            self.assertEqual(n[kind + "|u"], day, kind + ": day unknown is day")

    def test_every_sky_has_its_colours_and_its_one_ink_twin(self):
        for name in NAMES:
            if name in NOT_SKIES:
                self.assertIsNone(self.c["tint"][name], name)
                self.assertFalse(self.c["sign"][name], name)
                continue
            self.assertTrue(self.c["tint"][name], name)
            self.assertTrue(self.c["sign"][name], name)
        t = self.c["tint"]
        self.assertEqual(t["weather-clear"], ["A"])                         # the sun is amber
        self.assertEqual(t["weather-showers"], ["P", "S"])                  # rain is blue under a pearl cloud
        self.assertEqual(t["weather-snow"], ["P", "S"])
        self.assertEqual(t["weather-storm"], ["P", "A"])
        # T-0185, changed: the second cloud, the mist and the night's stars were plum (V). There is no plum any more
        # (the owner, 2026-12-24: "no purple anywhere"); a second part is white at half strength.
        self.assertEqual(t["weather-fog"], ["P", "P"])
        self.assertEqual(t["weather-overcast"], ["P", "P"])
        self.assertEqual(t["weather-few-clouds-night"], ["P", "P"])
        self.assertEqual(t["weather-mist"], t["weather-fog"])               # another set's name for the same sky
        self.assertEqual(t["weather-clouds"], t["weather-overcast"])

    def test_white_app_icons_is_the_one_ink_twin(self):
        w = self.got["white"]
        for name in set(NAMES) - NOT_SKIES:
            self.assertIsNone(w["tint"][name], name)
            self.assertTrue(w["sign"][name], name)

    def test_magma_keeps_its_own_drawings(self):
        m = self.got["magma"]
        for name in NAMES:
            self.assertIsNone(m["tint"][name], name)
            self.assertFalse(m["sign"][name], name)


if __name__ == "__main__":
    unittest.main(verbosity=1)
