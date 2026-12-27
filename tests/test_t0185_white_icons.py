"""T-0185 (the owner, 2026-12-24): "lets go with the pure white on the dark black glass system wide"; "Use pure white
monochrome icons everywhere"; "Keep navigation and idle icons white and save color strictly for live status, using
warning color for alerts, low resources, and muted states, and active color only when something like the battery is
actively charging."

The rule, held here for EVERY drawn file of icons/nyxus-4k (not a sample):
  - an app, a folder, a file type and a device is #FFFFFF, the same white at half strength, and the tile's black; an
    app and a device stand on the one tile (near-black glass, one thin white rim); nothing has a colour of its own;
  - a status or action sign is white; emerald only on a battery that is charging, amber and rose only on a warning,
    a low or empty battery and what is off or wrong, sapphire and the sun's amber only on real weather;
  - a tone is one flat colour (a gradient's two stops are the same), and a symbolic twin is #FFFFFF.
The Settings drawings (SetHeroArt.js) are held to the same white by tests/test_t0184_settings_family.py, kind by kind.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0185_white_icons.py"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
THEME = ROOT / "icons/nyxus-4k"
WHITE, INK, TILE = "#FFFFFF", "#08070A", ("#121014", "#040304")
TONES = {"P": "#FFFFFF", "E": "#03F287", "S": "#31A6FF", "A": "#FFBB12", "R": "#FF5793"}
# which sign may carry which colour, and why
MAY = {
    "E": r"battery-(level-\d+-|full-)?charging",                                                      # happening now
    "S": r"weather-(showers|snow)(-scattered)?",                                                     # rain and snow
    "A": r"battery-(caution|level-(0|10|20)(-charging)?|charging|full-charging)|security-medium|dialog-warning"
         r"|weather-(clear|few-clouds|severe-alert|storm)",                                          # look out; the sun, the bolt
    "R": r"(audio-volume|microphone-sensitivity)-muted|battery-(empty|level-0)|bluetooth-disabled|security-low|dialog-error"
         r"|network-wireless-(disabled|disconnected|offline)|notifications?-disabled",              # off or wrong
}


def real(sub):
    return [p for p in sorted((THEME / sub).glob("*.svg")) if not p.is_symlink()]


def colours(text):
    return {c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}\b", text)}


def gradients(text):
    return {m.group(2): (re.findall(r'stop-color="(#\w+)"', m.group(3)), re.findall(r'stop-opacity="([\d.]+)"', m.group(3)))
            for m in re.finditer(r"<(linearGradient|radialGradient) id=\"(\w+)\"[^>]*>(.*?)</\1>", text, re.S)}


class Things(unittest.TestCase):
    def test_every_app_folder_file_type_and_device_is_white_on_black(self):
        seen = 0
        for sub in ("apps", "places", "mimetypes", "devices"):
            for p in real("scalable/" + sub):
                text = p.read_text(encoding="utf-8")
                seen += 1
                self.assertLessEqual(colours(text), {WHITE, INK, "#000000"} | set(TILE), p.name)
                self.assertIn(WHITE, colours(text), p.name)
                g = gradients(text)
                for gid, (stops, alphas) in g.items():
                    if gid == "sh":
                        self.assertEqual(set(stops), {"#000000"}, p.name)                 # the contact shadow, the one use of pure black
                    elif gid in ("pb", "db"):
                        self.assertEqual(tuple(stops), TILE, p.name)                      # the tile's glass
                    elif gid in ("pr", "dr"):
                        self.assertEqual((set(stops), alphas), ({WHITE}, ["0.5", "0.1", "0.12"]), p.name)     # its one thin rim
                    elif gid == "p":
                        self.assertEqual((set(stops), alphas), ({WHITE}, []), p.name)     # white, flat
                    elif gid == "v":
                        self.assertEqual((set(stops), set(alphas)), ({WHITE}, {"0.5"}), p.name)               # white at half strength
                    else:
                        self.fail("%s: a gradient that is not of the look: %s" % (p.name, gid))
                body = text.split("</defs>", 1)[1]
                self.assertNotIn("#000000", body, p.name)
                used = set(re.findall(r"url\(#(\w+)\)", body))
                self.assertLessEqual(used, set(g), p.name)
                if sub in ("apps", "devices"):
                    tile, rim = ("pb", "pr") if sub == "apps" else ("db", "dr")
                    self.assertEqual(len(re.findall(r'fill="url\(#%s\)"' % tile, body)), 1, p.name)
                    self.assertEqual(len(re.findall(r'fill="none" stroke="url\(#%s\)" stroke-width="2.5"' % rim, body)), 1, p.name)
                    self.assertTrue({"p", "v"} & used or WHITE in colours(body), p.name)         # and a white drawing on it
                else:
                    self.assertFalse({"pb", "db", "pr", "dr"} & used, p.name)                     # a folder and a sheet stand bare
        self.assertGreaterEqual(seen, 78)

    def test_every_file_type_has_a_mark_of_its_own(self):
        folder = (THEME / "scalable/places/folder.svg").read_text(encoding="utf-8")
        sheet = (THEME / "scalable/mimetypes/text-x-generic.svg").read_text(encoding="utf-8")
        self.assertIn('fill="url(#v)"', folder)                       # the folder's back, behind a white front
        self.assertIn("M156 22l44 44", sheet)                         # the sheet's folded corner
        marks = {}
        for p in real("scalable/mimetypes"):
            body = p.read_text(encoding="utf-8").split("</defs>", 1)[1]
            cut = tuple(re.findall(r'<[^>]*#08070A[^>]*>', body))
            self.assertTrue(cut, p.name)                              # every kind has its mark, cut in black
            self.assertNotIn(cut, marks, "%s carries the mark of %s" % (p.name, marks.get(cut)))
            marks[cut] = p.name


class Signs(unittest.TestCase):
    def test_a_sign_is_white_and_a_colour_is_a_live_state(self):
        seen = 0
        for sub in ("status", "actions"):
            for p in real("scalable/" + sub):
                text = p.read_text(encoding="utf-8")
                seen += 1
                g = gradients(text)
                for gid, (stops, alphas) in g.items():
                    self.assertEqual((stops, alphas), ([TONES[gid], TONES[gid]], []), "%s: tone %s is not flat" % (p.name, gid))
                body = text.split("</defs>", 1)[1]
                self.assertLessEqual(colours(body), {INK}, p.name)            # nothing but a mark cut in black (the "!" of a warning)
                used = set(re.findall(r"url\(#(\w)\)", body))
                self.assertEqual(used, set(g), p.name)
                for tone in used - {"P"}:
                    self.assertRegex(p.stem, r"^(%s)$" % MAY[tone], "%s is in %s, which says nothing there" % (p.stem, tone))
        self.assertGreaterEqual(seen, 72)

    def test_on_is_not_a_colour(self):
        for name in ("status/bluetooth-active", "status/network-wireless-signal-excellent", "status/network-wireless-signal-weak",
                     "status/audio-volume-high", "status/display-brightness", "status/battery-level-100", "status/battery-level-30",
                     "status/security-high", "status/notifications", "actions/emblem-ok", "actions/system-shutdown", "actions/edit-delete"):
            text = (THEME / "scalable" / (name + ".svg")).read_text(encoding="utf-8")
            self.assertEqual(set(re.findall(r"url\(#(\w)\)", text)), {"P"}, name)

    def test_a_twin_is_pure_white(self):
        twins = [p for p in sorted((THEME / "symbolic").rglob("*.svg")) if not p.is_symlink()]
        self.assertGreaterEqual(len(twins), 72)
        for p in twins:
            self.assertEqual(colours(p.read_text(encoding="utf-8")), {WHITE}, p.name)


if __name__ == "__main__":
    unittest.main()
