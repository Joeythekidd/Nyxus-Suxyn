"""T-0133: the small signs. The bar's status row and the Control Center fill nyxus-4k's one-colour twins in the ink
the surface already used; Files' list and columns show the theme's picture of an entry.

Static: these read the QML, the pictures are proven by the off-screen renders. What is held here is the part a later
edit could quietly undo: who is asked for the sign, that state still picks it, and that nothing but a fill is added.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0133_signs_surfaces.py
"""
import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def code(rel):
    return "\n".join(re.sub(r"(^|\s)//.*$", "", ln).rstrip() for ln in (QS / rel).read_text(encoding="utf-8").splitlines())


def block(text, opener):
    i = text.index(opener)
    i = text.index("{", i)
    depth, j = 0, i
    while True:
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[i:j + 1]
        j += 1


class Painter(unittest.TestCase):
    """The one way a twin is put on a surface: up to four fills, the caller's ink, no texture and no effect. Since
    T-0165 it is ONE painter, LookIcons.Sign, for the bar and the Control Center (it was a copy in each)."""

    def test_the_one_painter(self):
        body = block(code("LookIcons.qml"), "component Sign: Shape")
        self.assertEqual(len(re.findall(r"ShapePath \{", body)), 4)
        self.assertEqual(len(re.findall(r'strokeColor: "transparent"', body)), 4)
        self.assertIn("Shape.CurveRenderer", body)                 # resolution-free: sharp at any scale, no bitmap
        self.assertRegex(body, r"Qt\.rgba\(sg\.ink\.r, sg\.ink\.g, sg\.ink\.b, sg\.ink\.a \* sg\.art\[i\]\[1\]\)")
        self.assertIn("ShapePath.OddEvenFill", body)
        for word in ("layer.", "MultiEffect", "ShaderEffect", "Image", "Behavior", "Animation", "Glow", "shadow"):
            self.assertNotIn(word, body)

    def test_bar_and_control_center_have_no_painter_of_their_own(self):
        for rel in ("Vitals.qml", "FlyCard.qml"):
            self.assertNotIn("component Sign:", code(rel), rel)
            self.assertIn("LookIcons.Sign {", code(rel), rel)


class BarStatusRow(unittest.TestCase):
    def setUp(self):
        self.v = code("Vitals.qml")

    def test_each_sign_is_the_themes_and_follows_its_state(self):
        v = self.v
        # T-0165: asked for by NAME (the painter takes the colour icon or the one-ink twin of that name)
        self.assertIn('name: "display-brightness"; ink: sun.c', v)
        self.assertIn("name: LookIcons.wifiName(Sys.wifiOn, vitals.wifiNow !== null, Sys.wifiPct(vitals.wifiNow)); ink: wifi.c", v)
        self.assertIn('name: Sys.btOn ? "bluetooth-active" : "bluetooth-disabled"; ink: bt.c', v)      # the rune, on and off
        self.assertIn("name: LookIcons.volumeName(Sys.volume, Sys.muted); ink: vol.c", v)
        self.assertIn("name: LookIcons.batteryName(Sys.batteryPercent, Sys.batteryCharging); ink: batt.c", v)
        self.assertEqual(len(re.findall(r"\bLookIcons\.Sign \{", v)), 5)

    def test_off_and_muted_are_not_dimmed_twice(self):
        # the twin dims its own switched-off part and strikes it at full strength: the row's dim ink on top of that
        # left "Bluetooth off", "Wi-Fi off" and "muted" too faint to read at 16 px
        v = self.v
        for item in ("wifi", "bt", "vol"):
            body = v[v.index("id: %s\n" % item):]
            self.assertRegex(body[:body.index("LookIcons.Sign {")], r"readonly property color c: vitals\.tone\s*\n", item)
        self.assertIn("low ? Theme.dangerMi", v)                    # a low battery is still the warning ink

    def test_the_row_keeps_its_measure(self):
        # the gauge is anchored from the right: a wider or narrower row would move everything left of it
        v = self.v
        self.assertEqual(len(re.findall(r"box: vitals\.iconSize", v)), 4)
        self.assertRegex(v, r"id: batt\n\s*readonly property bool present: Sys\.hasBattery\n[^\n]*\n\s*width: present \? 25 : 0\n")
        self.assertIn("spacing: Theme.s5", v)

    def test_on_magma_the_house_drawings_are_shown(self):
        # VER-0345 fault 5: Magma is as it was. LookIcons hands out no twin there (held in test_t0133_icons_shell), and
        # each of the five signs still has its house drawing in its box. The two are switched by opacity: a Loader or a
        # `visible` on the wrapper would not be followed by the bar's mirror, which is a hidden capture.
        v = self.v
        self.assertIn("readonly property bool house: Theme.lookMagma", v)
        self.assertIn("property color toneDim: Theme.keepTextLabel", v)
        self.assertEqual(len(re.findall(r"opacity: vitals\.house \? 1 : 0", v)), 5)
        self.assertNotIn("Loader", v)
        self.assertNotRegex(v, r"visible: [^\n]*(house|lookMagma)")
        for item, ink in (("wifi", "Sys.wifiOn ? vitals.tone : vitals.toneDim"), ("bt", "Sys.btOn ? vitals.tone : vitals.toneDim"),
                          ("vol", "Sys.muted ? vitals.toneDim : vitals.tone")):
            self.assertIn("readonly property color cHouse: " + ink, v, item)
        # the house gauge: its fill is the charge itself, and it only animates where it is shown
        self.assertIn("width: Math.max(1.5, (parent.width - 4) * Math.min(1, Sys.batteryPercent / 100))", v)
        self.assertIn("enabled: vitals.house", v)
        self.assertEqual(len(re.findall(r"PathAngleArc \{", v)), 5)          # the sun, two arcs of the fan, two waves

    def test_the_header_says_what_the_signs_show(self):
        # VER-0345 fault 6: the note said the battery's fill IS the charge; it is a picture in steps now
        head = (QS / "Vitals.qml").read_text(encoding="utf-8").split("import QtQuick")[0]
        self.assertNotIn("the fill\n// IS the charge", head)
        self.assertNotIn("IS the charge", head)
        for word in ("ten steps of 10 %", "AT OR UNDER the charge", "99 % is drawn as 90", "nothing joined", "On the Magma look"):
            self.assertIn(word, head)

    def test_no_new_light_on_the_glass(self):
        for word in ("MultiEffect", "Glow", "layer.effect", "ShaderEffect"):
            self.assertNotIn(word, self.v)

    def test_do_not_disturb_and_the_pointer_are_as_they_were(self):
        v = self.v
        self.assertIn("signal hint(string text, var item)", v)
        self.assertGreaterEqual(len(re.findall(r"HoverHandler \{", v)), 5)


class ControlCenter(unittest.TestCase):
    def setUp(self):
        self.f = code("FlyCard.qml")
        self.g = block(self.f, "component Glyph: Item")

    def test_a_small_glyph_asks_for_the_twin_and_keeps_the_house_glyph(self):
        g = self.g
        self.assertRegex(g, r'property string sign: gl\.size <= Theme\.iconSmallMax \? LookIcons\.signName\(gl\.name\) : ""')
        self.assertIn("readonly property bool twin: gl.sign !== \"\" && LookIcons.sign(gl.sign) !== null", g)
        self.assertIn("LookIcons.Sign { box: gl.size; name: gl.sign; ink: gl.color;", g)
        # no twin, a disc, or Magma: the house glyph as before ("wifi-none" is not a house name: its house glyph is wifi-0)
        self.assertIn('SetGlyph { name: gl.name === "wifi-none" ? "wifi-0" : gl.name; size: gl.size; color: gl.color }', g)
        self.assertIn("Loader { sourceComponent: gl.twin ? glTwin : glHouse }", g)

    def test_the_ink_is_the_cards_own(self):
        self.assertIn("property color color: Theme.mxBleed ? Theme.mbT1 : Theme.swBase", self.g)
        self.assertIn("property int size: 16", self.g)

    def test_state_still_picks_the_name(self):
        f = self.f
        self.assertIn('return p >= 78 ? "wifi-4" : p >= 55 ? "wifi-3" : p >= 30 ? "wifi-2" : p >= 1 ? "wifi-1" : "wifi-0";', f)
        # on with nothing joined is its own sign, the one the bar shows (VER-0345 fault 4)
        self.assertIn('readonly property string wifiStateIcon: !Sys.wifiOn ? "wifi-off" : fly.wifiNow ? fly.wifiIcon(fly.wifiNow) : "wifi-none"', f)
        self.assertIn('case "bluetooth": return Sys.btOn ? "bt" : "bt-off";', f)
        self.assertIn('case "mic": return Sys.micMuted ? "mic-off" : "mic";', f)
        self.assertIn('Sys.muted ? "vol-muted" : Sys.volume < 0.34 ? "vol-low" : Sys.volume < 0.67 ? "vol-mid" : "vol-high"', f)

    def test_the_battery_chip_shows_level_and_charging(self):
        chip = block(self.f, 'Glyph { x: Theme.s4 + 2; y: 6; name: "battery"')
        self.assertIn("sign: LookIcons.batteryName(Sys.batteryPercent, Sys.batteryCharging)", chip)
        self.assertIn("Theme.dangerMi", chip)                       # low and not charging is still the warning ink

    def test_every_name_the_card_can_ask_with_a_twin_is_spelled_as_lookicons_has_it(self):
        look = block(code("LookIcons.qml"), "readonly property var houseSign: (")
        have = set(re.findall(r'"([a-z0-9-]+)": "', look))
        for name in ("wifi-0", "wifi-1", "wifi-2", "wifi-3", "wifi-4", "wifi-off", "wifi-none", "bt", "bt-off", "vol-muted", "vol-low", "vol-mid",
                     "vol-high", "mic", "mic-off", "bright", "dnd", "bell", "lock", "sleep", "restart", "shutdown", "play", "pause",
                     "prev", "next"):
            self.assertIn(name, have)
            self.assertIn('"%s"' % name, self.f, name)


class FilesListAndColumns(unittest.TestCase):
    def test_list(self):
        t = code("files/FiListView.qml")
        img = block(t, "Image {\n                    id: rowArt")
        self.assertIn("LookIcons.entryArt(rowItem.modelData)", img)
        self.assertIn("status !== Image.Error", img)
        self.assertIn("Theme.dpr", img)
        self.assertRegex(t, r"SetGlyph \{[^}]*visible: !rowThumb\.visible && !rowArt\.visible")
        for word in ("layer.", "MultiEffect", "Behavior"):
            self.assertNotIn(word, img)

    def test_columns(self):
        t = code("files/FiColumns.qml")
        img = block(t, "Image {\n                            id: colArt")
        self.assertIn("LookIcons.entryArt(colRowItem.modelData)", img)
        self.assertIn("anchors.centerIn: colGlyph", img)            # the glyph keeps the row's measure
        self.assertRegex(t, r"id: colGlyph[^}]*visible: !colArt\.visible")


if __name__ == "__main__":
    unittest.main()
