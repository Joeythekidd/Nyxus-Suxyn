"""T-0133: the two tables quickshell/LookIcons.qml carries about the nyxus-4k theme are the theme.

LookIcons answers before it has listed the theme's folders (a cold start), and it paints the one-colour twins in
the ink of the surface they stand on. For both it carries a copy of what the theme holds:

  drawn   the names each folder of the theme draws (files and alias links);
  signs   the outline of every one-colour twin in symbolic/, as up to four filled groups
          [path data, opacity, even-odd].

This test builds both from icons/nyxus-4k and holds the block in LookIcons.qml to them, so the copy cannot drift
from the files. It also redraws every twin from its groups and compares that with the file itself (rsvg-convert).

    python3 tests/test_t0133_icon_tables.py            exit 0 = PASS
    python3 tests/test_t0133_icon_tables.py --write    rewrite the block after the theme changed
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
BEGIN, END = "    // T0133:TABLES:BEGIN", "    // T0133:TABLES:END"
MAX_GROUPS = 4
# T-0185, changed: a twin was filled #F0ECF8, a white with a lavender cast. The owner, 2026-12-24: "pure white monochrome
# icons everywhere".
PEARL = "#FFFFFF"


def folders():
    line = re.search(r"^Directories=(.*)$", (THEME / "index.theme").read_text(encoding="utf-8"), re.M).group(1)
    return line.split(",")


def drawn():
    return {sub: sorted(p.stem for p in (THEME / sub).glob("*.svg")) for sub in folders()}


def groups_of(path):
    """The twin's paths, merged by (opacity, fill rule) in first-seen order: [[d, opacity, evenodd], ...]."""
    out = []
    for el in ET.parse(path).getroot().iter():
        if el.tag.split("}")[-1] != "path":
            continue
        if el.get("fill") != PEARL or el.get("stroke") is not None or el.get("transform") is not None:
            raise AssertionError("%s: a twin is fill-only pearl paths, got %r" % (path.name, el.attrib))
        key = (float(el.get("opacity", "1")), el.get("fill-rule") == "evenodd")
        for g in out:
            if (g[1], g[2]) == key:
                g[0] += " " + el.get("d")
                break
        else:
            out.append([el.get("d"), key[0], key[1]])
    return out


def signs():
    table, alias = {}, {}
    for sub in folders():
        if not sub.startswith("symbolic/"):
            continue
        for p in sorted((THEME / sub).glob("*-symbolic.svg")):
            name = p.stem[: -len("-symbolic")]
            if p.is_symlink():
                alias[name] = Path(p.readlink()).stem[: -len("-symbolic")]
            else:
                table[name] = groups_of(p)
    return table, alias


def block():
    d, (table, alias) = drawn(), signs()
    out = [BEGIN,
           "    // Made from icons/nyxus-4k by tests/test_t0133_icon_tables.py --write; that test holds it to the files.",
           "    readonly property var drawn: ({"]
    out += ["        %s: %s," % (json.dumps(sub), json.dumps(" ".join(d[sub]))) for sub in folders()]
    out[-1] = out[-1].rstrip(",")
    out += ["    })", "    readonly property var signAlias: (%s)" % json.dumps(alias, sort_keys=True), "    readonly property var signs: ({"]
    rows = []
    for name in sorted(table):
        gs = ", ".join("[%s, %s, %s]" % (json.dumps(g[0]), ("%g" % g[1]), "true" if g[2] else "false") for g in table[name])
        rows.append("        %s: [%s]" % (json.dumps(name), gs))
    out += [",\n".join(rows), "    })", END]
    return "\n".join(out)


def split(src):
    a, b = src.index(BEGIN), src.index(END) + len(END)
    return src[:a], src[a:b], src[b:]


class Tables(unittest.TestCase):
    def test_the_block_is_the_theme(self):
        _, have, _ = split(LOOKICONS.read_text(encoding="utf-8"))
        self.assertEqual(have, block(), "quickshell/LookIcons.qml is out of date: run this test with --write")

    def test_every_twin_fits_the_painter(self):
        table, alias = signs()
        self.assertGreaterEqual(len(table), 49)
        for name, gs in table.items():
            self.assertLessEqual(len(gs), MAX_GROUPS, name)
            self.assertTrue(gs, name)
            for d, opacity, evenodd in gs:
                self.assertTrue(0 < opacity <= 1 and d.startswith("M"), name)
        for a, t in alias.items():
            self.assertIn(t, table, a)

    def test_every_drawn_name_is_listed_once_per_folder(self):
        d = drawn()
        self.assertEqual(sorted(d), sorted(folders()))
        for sub, names in d.items():
            self.assertEqual(len(names), len(set(names)))
            self.assertTrue(names, sub)
        self.assertIn("nyxus-files", d["scalable/apps"])
        self.assertIn("battery-level-40-charging", d["scalable/status"])

    @unittest.skipUnless(shutil.which("rsvg-convert"), "rsvg-convert is needed to draw the twins")
    def test_the_groups_draw_the_same_picture_as_the_file(self):
        try:
            from PIL import Image, ImageChops
        except ImportError:
            self.skipTest("Pillow is needed to compare the pictures")
        table, _ = signs()
        with tempfile.TemporaryDirectory(prefix="t0133-twins.") as tmp:
            tmp = Path(tmp)

            def draw(svg_path, png):
                # on black, as one grey picture: a twin is one colour, so its coverage is all there is to compare
                subprocess.run(["rsvg-convert", "-w", "128", "-h", "128", "-b", "black", "-o", str(png), str(svg_path)], check=True)
                return Image.open(png).convert("L")
            for sub in folders():
                if not sub.startswith("symbolic/"):
                    continue
                for p in sorted((THEME / sub).glob("*-symbolic.svg")):
                    if p.is_symlink():
                        continue
                    name = p.stem[: -len("-symbolic")]
                    body = "".join('<path d="%s" fill="%s" fill-rule="%s" opacity="%g"/>'
                                   % (g[0], PEARL, "evenodd" if g[2] else "nonzero", g[1]) for g in table[name])
                    mine = tmp / (name + ".svg")
                    mine.write_text('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">%s</svg>' % body)
                    a, b = draw(p, tmp / "a.png"), draw(mine, tmp / "b.png")
                    self.assertGreater(a.getextrema()[1], 40, "%s was not drawn" % name)   # the faintest twin is all dimmed arcs
                    worst = ImageChops.difference(a, b).getextrema()[1]
                    # merged paths meet the pixel grid a hair differently at an edge: a few levels of 255 (13 at the most, measured); a wrong shape is 60 or more
                    self.assertLessEqual(worst, 24, "%s: its groups do not draw the file (worst difference %d of 255)" % (name, worst))


if __name__ == "__main__":
    if "--write" in sys.argv:
        src = LOOKICONS.read_text(encoding="utf-8")
        head, _, tail = split(src)
        LOOKICONS.write_text(head + block() + tail, encoding="utf-8")
        print("wrote the tables into", LOOKICONS.relative_to(REPO))
        sys.exit(0)
    unittest.main()
