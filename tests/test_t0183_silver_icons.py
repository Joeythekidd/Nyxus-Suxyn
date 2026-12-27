"""T-0183 (the owner, 2026-12-23): apps, folders and file types are dark glass with no purple in them; the bar's
devices have none either.

T-0185, changed: that day they were white and SILVER, with the meaning colours kept (a green shield, an amber zip) and
a device drawn in silver unless its caller asked for its colour. The owner, 2026-12-24: "lets go with the pure white on
the dark black glass system wide", "Use pure white monochrome icons everywhere", colour "strictly for live status".
So: every app, folder, file type and device is white (second parts white at half strength, marks cut in the tile's
black), none keeps a colour of its own, and LookIcons has no silver or pearl to choose between.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0183_silver_icons.py"""
import colorsys
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QS = ROOT / "quickshell"
THEME = ROOT / "icons/nyxus-4k/scalable"


def purple(h):
    hue, light, sat = colorsys.rgb_to_hls(*(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)))
    return 235 <= hue * 360 <= 330 and sat > 0.12 and light > 0.06


class Silver(unittest.TestCase):
    def test_no_purple_in_apps_folders_and_file_types(self):
        seen = 0
        for part in ("apps", "places", "mimetypes"):
            for f in sorted((THEME / part).glob("*.svg")):
                if f.is_symlink():
                    continue
                seen += 1
                bad = [h for h in re.findall(r"#[0-9a-fA-F]{6}\b", f.read_text(encoding="utf-8")) if purple(h)]
                self.assertEqual(bad, [], f.name)
        self.assertGreater(seen, 55)

    def test_no_colour_of_its_own_is_left(self):
        # white, black for the tile and the cuts, and nothing else: the tile's two near-blacks are its glass
        allowed = {"#FFFFFF", "#000000", "#08070A", "#121014", "#040304"}
        for part in ("apps", "places", "mimetypes", "devices"):
            for f in sorted((THEME / part).glob("*.svg")):
                if not f.is_symlink():
                    self.assertLessEqual({h.upper() for h in re.findall(r"#[0-9a-fA-F]{6}\b", f.read_text(encoding="utf-8"))}, allowed, f.name)
        for name in ("apps/nyxus-shield.svg", "mimetypes/application-x-archive.svg"):      # the two that kept a meaning colour
            text = (THEME / name).read_text(encoding="utf-8")
            self.assertNotIn("#34D08A", text)
            self.assertNotIn("#FFB84A", text)

    def test_a_device_is_white_whoever_asks(self):
        li = (QS / "LookIcons.qml").read_text(encoding="utf-8")
        self.assertIn("li.thingSvg(name, lit === true)", li)
        body = li[li.index("function thingSvg(name, lit) {"):li.index("function thing(name, lit, colour) {")]
        self.assertEqual({h.upper() for h in re.findall(r"#[0-9A-Fa-f]{6}", body)}, {"#FFFFFF"})
        self.assertNotRegex(li, r"readonly property var (silver|pearl):")
        self.assertTrue(purple("#D0BFF3") and purple("#160A1E"))        # what stood in a device until T-0184
        for f in ("SetDisc", "Bar", "Toasts"):
            self.assertNotRegex((QS / (f + ".qml")).read_text(encoding="utf-8"), r"LookIcons\.thing\([^()]*, (true|false), true\)", f)
        for f in ("SetHeroArt", "SetPick"):
            self.assertNotIn("LookIcons.thing(", (QS / (f + ".qml")).read_text(encoding="utf-8"))

    def test_a_letter_in_a_tile_is_white(self):
        for f in ("IconChip", "MatteTile", "TileFall"):
            s = (QS / (f + ".qml")).read_text(encoding="utf-8")
            self.assertIn("Theme.mbW", s)
            self.assertNotIn("color: Qt.color(Theme.lookLayer[5])", s)


if __name__ == "__main__":
    unittest.main()
