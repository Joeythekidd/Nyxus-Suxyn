"""T-0165: the tables quickshell/LookIcons.qml carries are the nyxus-4k theme, and its tones are the theme's own.

LookIcons paints the small signs without reading a file (right in the first frame, sharp at any scale), so it carries
a copy of what the theme draws:

  tints    every status icon in scalable/status as up to three filled groups [path data, opacity, even-odd, tone],
           the tone being the letter of the theme's gradient (P white, E emerald, S sapphire, A amber, R rose);
  things   every device in scalable/devices without its tile: the drawing's own elements, as the file has them.

and ONE table of colours, `strong`. Nothing else in the shell names a colour for a sign. The one file allowed a value of
the palette is quickshell/ReaderPalette.js: the reader's page is content, not interface (the owner's rule of 2026-11-28),
and its "here" mark in Find is the amber. That file, that one value, nothing more.

T-0185, changed: `strong` was the theme's six tones (three stops each, pearl running to lavender, and a plum), each
made stronger by a rule. The owner, 2026-12-24: "pure white monochrome icons everywhere", colour "strictly for live
status". A tone is one flat colour now, white is #FFFFFF, there is no plum, and the theme's files and the shell use
the same five values, so there is no rule between them any more.

This test builds the two copies from icons/nyxus-4k and holds the block in LookIcons.qml to them, holds `strong` to
the theme's palette, and redraws every sign and device from the tables to compare with the file.

    python3 tests/test_t0165_icon_tables.py            exit 0 = PASS
    python3 tests/test_t0165_icon_tables.py --write    rewrite the block after the theme changed
"""
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
THEME = REPO / "icons" / "nyxus-4k"
LOOKICONS = REPO / "quickshell" / "LookIcons.qml"
BEGIN, END = "    // T0165:TABLES:BEGIN", "    // T0165:TABLES:END"
MAX_GROUPS = 3
# the theme's palette (docs/ICONS-4K.md, "Design system"): one flat colour a tone
PALETTE = {"P": "#FFFFFF", "E": "#03F287", "S": "#31A6FF", "A": "#FFBB12", "R": "#FF5793"}
PLATE = re.compile(r"url\(#(sh|db|dr)\)")                    # a device's tile and its rim, and its contact shadow
APP_PLATE = re.compile(r"url\(#(sh|pb|pr)\)")                # an app's tile and its rim, and its contact shadow
VIEW = (32, 28, 192)                                         # the square of a device file a sign shows: the drawing, no plate


def tint_groups(path):
    """A colour status icon's paths, merged by (tone, opacity, fill rule) in first-seen order."""
    out = []
    for el in ET.parse(path).getroot().iter():
        tag = el.tag.split("}")[-1]
        if tag in ("svg", "title", "defs", "linearGradient", "stop"):
            continue
        fill = re.fullmatch(r"url\(#([A-Z])\)", el.get("fill", ""))
        if tag != "path" or not fill or el.get("stroke") is not None or el.get("transform") is not None:
            raise AssertionError("%s: a status icon is fill-only paths in the theme's tones, got %s %r" % (path.name, tag, el.attrib))
        key = (fill.group(1), float(el.get("opacity", "1")), el.get("fill-rule") == "evenodd")
        for g in out:
            if (g[3], g[1], g[2]) == key:
                g[0] += " " + el.get("d")
                break
        else:
            out.append([el.get("d"), key[1], key[2], key[0]])
    return out


def tints():
    return {p.stem: tint_groups(p) for p in sorted((THEME / "scalable/status").glob("*.svg")) if not p.is_symlink()}


def thing_of(path):
    """A device file's drawing without the plate: every element after </defs> that is not one of the plate's parts."""
    body = path.read_text(encoding="utf-8").split("</defs>", 1)[1].replace("</svg>", "")
    return "".join(e for e in re.findall(r"<[^>]+>", body) if not PLATE.search(e))


def things():
    table, alias = {}, {}
    for p in sorted((THEME / "scalable/devices").glob("*.svg")):
        if p.is_symlink():
            alias[p.stem] = Path(p.readlink()).stem
        else:
            table[p.stem] = thing_of(p)
    return table, alias


def app_things():
    """T-0185: every app in scalable/apps without its tile, as things() does for the devices (the dock shows an app of
    ours as its bare white sign)."""
    table, alias = {}, {}
    for p in sorted((THEME / "scalable/apps").glob("*.svg")):
        if p.is_symlink():
            alias[p.stem] = Path(p.readlink()).stem
        else:
            body = p.read_text(encoding="utf-8").split("</defs>", 1)[1].replace("</svg>", "")
            table[p.stem] = "".join(e for e in re.findall(r"<[^>]+>", body) if not APP_PLATE.search(e))
    return table, alias


def block():
    t, (th, alias) = tints(), things()
    ap, ap_alias = app_things()
    out = [BEGIN,
           "    // Made from icons/nyxus-4k by tests/test_t0165_icon_tables.py --write; that test holds it to the files.",
           "    readonly property var tints: ({"]
    rows = []
    for name in sorted(t):
        gs = ", ".join("[%s, %s, %s, %s]" % (json.dumps(g[0]), ("%g" % g[1]), "true" if g[2] else "false", json.dumps(g[3])) for g in t[name])
        rows.append("        %s: [%s]" % (json.dumps(name), gs))
    out += [",\n".join(rows), "    })", "    readonly property var thingAlias: (%s)" % json.dumps(alias, sort_keys=True),
            "    readonly property var things: ({"]
    out += [",\n".join("        %s: %s" % (json.dumps(n), json.dumps(th[n])) for n in sorted(th)), "    })",
            "    readonly property var appAlias: (%s)" % json.dumps(ap_alias, sort_keys=True),
            "    readonly property var appThings: ({"]
    out += [",\n".join("        %s: %s" % (json.dumps(n), json.dumps(ap[n])) for n in sorted(ap)), "    })", END]
    return "\n".join(out)


def split(src):
    a, b = src.index(BEGIN), src.index(END) + len(END)
    return src[:a], src[a:b], src[b:]


def strong_in_qml():
    src = LOOKICONS.read_text(encoding="utf-8")
    body = re.search(r"readonly property var strong: \(\{(.*?)\}\)", src, re.S).group(1)
    return {k: tuple(re.findall(r"#[0-9A-F]{6}", v)) for k, v in re.findall(r"(\w): \[([^\]]*)\]", body)}


def svg_of_groups(groups, tones):
    defs = "".join('<linearGradient id="%s" gradientUnits="userSpaceOnUse" x1="0" y1="6" x2="0" y2="58"><stop offset="0" stop-color="%s"/>'
                   '<stop offset="1" stop-color="%s"/></linearGradient>' % (k, v, v) for k, v in tones.items())
    body = "".join('<path d="%s" fill="url(#%s)" fill-rule="%s" opacity="%g"/>' % (g[0], g[3], "evenodd" if g[2] else "nonzero", g[1]) for g in groups)
    return '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><defs>%s</defs>%s</svg>' % (defs, body)


def svg_of_thing(fragment):
    """As LookIcons.thingSvg builds it: the square VIEW of the device file; white, and white at half strength."""
    defs = "".join('<linearGradient id="%s" gradientUnits="userSpaceOnUse" x1="0" y1="58" x2="0" y2="198"><stop offset="0" stop-color="#FFFFFF" stop-opacity="%s"/>'
                   '<stop offset="1" stop-color="#FFFFFF" stop-opacity="%s"/></linearGradient>' % (k, o, o) for k, o in (("p", "1"), ("v", "0.5")))
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%d %d %d %d"><defs>%s</defs>%s</svg>'
            % (VIEW[2], VIEW[2], VIEW[0], VIEW[1], VIEW[2], VIEW[2], defs, fragment))


class Tables(unittest.TestCase):
    def test_the_block_is_the_theme(self):
        _, have, _ = split(LOOKICONS.read_text(encoding="utf-8"))
        self.assertEqual(have, block(), "quickshell/LookIcons.qml is out of date: run this test with --write")

    def test_every_status_icon_fits_the_painter(self):
        t = tints()
        self.assertGreaterEqual(len(t), 49)
        for name, gs in t.items():
            self.assertTrue(0 < len(gs) <= MAX_GROUPS, name)
            for d, opacity, evenodd, tone in gs:
                self.assertTrue(0 < opacity <= 1 and d.startswith("M") and tone in PALETTE, name)

    def test_every_device_is_there_without_its_plate(self):
        th, alias = things()
        self.assertGreaterEqual(len(th), 17)
        for name, frag in th.items():
            self.assertNotRegex(frag, PLATE, name)
            used = set(re.findall(r"url\(#(\w+)\)", frag))
            self.assertTrue(used and used <= set("pv"), "%s uses %s" % (name, used))          # white and half white, nothing else (T-0185)
            self.assertLessEqual({c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}", frag)}, {"#FFFFFF", "#08070A"}, name)   # and a mark cut in the tile's black
            self.assertNotIn("<defs", frag)
            self.assertNotRegex(frag, r"(?i)<(script|image|use|text|filter|mask|style)|href|javascript", name)
            ET.fromstring("<svg>%s</svg>" % frag)                                             # well formed
        for a, target in alias.items():
            self.assertIn(target, th, a)
        for name in ("drive-removable-media", "input-keyboard", "phone"):                     # the bar's three
            self.assertIn(name, th)


    def test_every_app_is_there_without_its_plate(self):
        # T-0185: the same promise for the apps (the dock's bare signs): white, half white and a mark in the tile's black
        ap, alias = app_things()
        self.assertGreaterEqual(len(ap), 29)
        for name, frag in ap.items():
            self.assertNotRegex(frag, APP_PLATE, name)
            used = set(re.findall(r"url\(#(\w+)\)", frag))
            self.assertTrue(used and used <= set("pv"), "%s uses %s" % (name, used))
            self.assertLessEqual({c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}", frag)}, {"#FFFFFF", "#08070A"}, name)
            self.assertNotIn("<defs", frag)
            self.assertNotRegex(frag, r"(?i)<(script|image|use|text|filter|mask|style)|href|javascript", name)
            ET.fromstring("<svg>%s</svg>" % frag)
        for a, target in alias.items():
            self.assertIn(target, ap, a)
        for name in ("nyxus-files", "nyxus-terminal", "nyxus-media", "nyxus-settings"):       # the dock's four
            self.assertIn(name, ap)


class Strong(unittest.TestCase):
    """The one table of colours: the theme's five flat tones, the same in the files and in the shell."""

    def test_it_is_the_themes_palette(self):
        have = strong_in_qml()
        self.assertEqual(sorted(have), sorted(PALETTE))
        for k, c in PALETTE.items():
            self.assertEqual(have[k], (c, c, c), k)
        self.assertEqual(PALETTE["P"], "#FFFFFF")

    def test_the_palette_is_what_the_files_use(self):
        seen = {}
        for d in ("status", "actions"):
            for p in (THEME / "scalable" / d).glob("*.svg"):
                for m in re.finditer(r'<linearGradient id="(\w)"[^>]*>(.*?)</linearGradient>', p.read_text(encoding="utf-8")):
                    seen.setdefault(m.group(1), set()).add(tuple(re.findall(r'stop-color="(#\w+)"', m.group(2))))
        self.assertEqual({k: {(v, v)} for k, v in PALETTE.items()}, seen)

    def test_no_other_file_names_a_tone(self):
        # the tones live in LookIcons and nowhere else in the shell, with one exception: the Reader's page is content, not
        # interface (ReaderPalette.js, owner rule of 2026-11-28), and its "here" mark in Find is the amber. Only that file,
        # only that value.
        words = set(PALETTE.values()) - {"#FFFFFF"}
        content = {"quickshell/ReaderPalette.js": {PALETTE["A"]}}
        for p in sorted((REPO / "quickshell").rglob("*.qml")) + sorted((REPO / "quickshell").rglob("*.js")):
            if p.name == "LookIcons.qml" or "/tests/" in str(p):
                continue
            text = p.read_text(encoding="utf-8", errors="replace").upper()
            for w in words - content.get(p.relative_to(REPO).as_posix(), set()):
                self.assertNotIn(w, text, "%s names the tone %s itself" % (p.relative_to(REPO), w))


@unittest.skipUnless(shutil.which("rsvg-convert"), "rsvg-convert is needed to draw the signs")
class Pictures(unittest.TestCase):
    def setUp(self):
        try:
            from PIL import Image, ImageChops
        except ImportError:
            self.skipTest("Pillow is needed to compare the pictures")
        self.Image, self.Chops = Image, ImageChops
        self.tmp = Path(tempfile.mkdtemp(prefix="t0165-tables."))
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def draw(self, svg, box=None, size=128):
        png = self.tmp / "x.png"
        if not isinstance(svg, Path):
            (self.tmp / "x.svg").write_text(svg, encoding="utf-8")
            svg = self.tmp / "x.svg"
        subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-b", "black", "-o", str(png), str(svg)], check=True)
        im = self.Image.open(png).convert("RGB")
        return im.crop(box) if box else im

    def worst(self, a, b):
        return max(hi for lo, hi in self.Chops.difference(a, b).getextrema())

    def test_the_groups_draw_the_colour_file(self):
        # drawn in the theme's own palette, the groups are the file: shape, tone, dimming and fill rule
        for name, gs in tints().items():
            a, b = self.draw(THEME / "scalable/status" / (name + ".svg")), self.draw(svg_of_groups(gs, PALETTE))
            self.assertGreater(max(hi for lo, hi in a.getextrema()), 40, name)
            self.assertLessEqual(self.worst(a, b), 24, "%s: its groups do not draw the file" % name)

    def test_a_thing_is_the_devices_drawing(self):
        # the same square of the file, the plate taken out: where the drawing is bright the two agree; and nothing of
        # the drawing is cut off by the square. (T-0185: the two are drawn at one scale, unit for pixel. The file's
        # square used to be drawn small and stretched, which blurs a white edge against a black cut more than the
        # limit allows.)
        th, _ = things()
        full_box = (VIEW[0], VIEW[1], VIEW[0] + VIEW[2], VIEW[1] + VIEW[2])
        k = 128 / 256
        box = tuple(int(round(v * k)) for v in (VIEW[0], VIEW[1], VIEW[0] + VIEW[2], VIEW[1] + VIEW[2]))
        for name, frag in th.items():
            whole = self.draw(THEME / "scalable/devices" / (name + ".svg"), full_box, 256)
            mine = self.draw(svg_of_thing(frag), None, VIEW[2])
            lit = mine.convert("L").point(lambda v: 255 if v > 150 else 0)
            self.assertGreater(lit.histogram()[255], 675, "%s was not drawn" % name)
            diff = self.Chops.difference(whole, mine).convert("L")
            self.assertLessEqual(max(self.Image.composite(diff, self.Image.new("L", diff.size, 0), lit).getextrema()), 96, name)
            full = self.draw('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">%s</svg>'
                             % svg_of_thing(frag).split("</defs>")[1].replace("</svg>", "").join(
                                 ('<defs>%s</defs>' % svg_of_thing(frag).split("<defs>")[1].split("</defs>")[0], "")))
            inside = full.crop(box).convert("L").point(lambda v: 255 if v > 24 else 0).histogram()[255]
            everywhere = full.convert("L").point(lambda v: 255 if v > 24 else 0).histogram()[255]
            self.assertEqual(inside, everywhere, "%s: part of the drawing is outside the sign's square" % name)


    def test_an_app_thing_is_the_apps_drawing(self):
        # T-0185: as for the devices: the same square of the file with the plate taken out, and nothing cut off
        ap, _ = app_things()
        full_box = (VIEW[0], VIEW[1], VIEW[0] + VIEW[2], VIEW[1] + VIEW[2])
        for name, frag in ap.items():
            whole = self.draw(THEME / "scalable/apps" / (name + ".svg"), full_box, 256)
            mine = self.draw(svg_of_thing(frag), None, VIEW[2])
            lit = mine.convert("L").point(lambda v: 255 if v > 150 else 0)
            self.assertGreater(lit.histogram()[255], 675, "%s was not drawn" % name)
            diff = self.Chops.difference(whole, mine).convert("L")
            self.assertLessEqual(max(self.Image.composite(diff, self.Image.new("L", diff.size, 0), lit).getextrema()), 96, name)
            defs = svg_of_thing(frag).split("<defs>")[1].split("</defs>")[0]
            full = self.draw('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256"><defs>%s</defs>%s</svg>' % (defs, frag))
            k = 128 / 256
            box = tuple(int(round(v * k)) for v in full_box)
            inside = full.crop(box).convert("L").point(lambda v: 255 if v > 24 else 0).histogram()[255]
            everywhere = full.convert("L").point(lambda v: 255 if v > 24 else 0).histogram()[255]
            self.assertEqual(inside, everywhere, "%s: part of the drawing is outside the sign's square" % name)


if __name__ == "__main__":
    if "--write" in sys.argv:
        src = LOOKICONS.read_text(encoding="utf-8")
        head, _, tail = split(src)
        LOOKICONS.write_text(head + block() + tail, encoding="utf-8")
        print("wrote the tables into", LOOKICONS.relative_to(REPO))
        sys.exit(0)
    unittest.main()
