"""Nyxus 4K icon theme (icons/nyxus-4k): the index, every SVG file, the alias links and the coverage.
Run: PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests/test_nyxus_4k_icons.py

What is held here, and why:
  * index.theme reads with configparser, and every folder it declares is there (and no icon folder is undeclared);
  * every SVG is well-formed, has the <svg> root and the viewBox of its grid, and really draws something;
  * nothing in a file reaches outside it (no links, no bitmaps) or leans on a feature renderers treat differently: the
    same file must look the same through librsvg (GTK) and QtSvg (the shell), so filters, masks, clips, text and CSS are out;
  * no personal word in any file or file name;
  * all six categories are covered, by name and by count;
  * the symbolic twins are fill-only and one colour, which is what GTK needs to recolour them;
  * a name the theme does not draw falls back to the tree's older full theme, then to hicolor;
  * Bluetooth is the rune, on and off: straight strokes, no wave (the first version read as "vibrate").
The checkers are also run on planted bad files, so a check that could never fail would show up here.
"""
import configparser
import os
import re
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
THEME = REPO / "icons" / "nyxus-4k"
NS = "{http://www.w3.org/2000/svg}"
CATS = ("apps", "places", "devices", "status", "actions", "mimetypes")
GRID = {"apps": 256, "places": 256, "devices": 256, "mimetypes": 256, "status": 64, "actions": 64}
FLOOR = {"apps": 25, "places": 15, "devices": 15, "status": 20, "actions": 15, "mimetypes": 10}
SHAPES = ("path", "rect", "circle", "ellipse", "line", "polyline", "polygon")
BANNED = ("filter", "mask", "clipPath", "text", "tspan", "style", "script", "image", "foreignObject", "use", "pattern",
          "marker", "symbol", "switch", "a", "animate", "set")
# Written in halves, so this file is never a hit for the scans it mirrors.
LEAKS = ("gow" + "ski", "skar" + "biec", "ku" + "sal", "mj" + "_bot", "jos" + "eph", "/ho" + "me/")
# Where a name this theme does not draw is looked for, in order. The first is the older full theme of this tree.
INHERITS = ["NYXUS-Dark", "hicolor"]

# Every name the ticket asked for, by category. A name may be a drawn file or an alias link.
WANTED = {
    "apps": """nyxus-files nyxus-terminal nyxus-browser nyxus-settings nyxus-mail nyxus-calendar nyxus-notes nyxus-media
        nyxus-music nyxus-store nyxus-sysmon nyxus-shield nyxus-clock nyxus-weather nyxus-screenshot nyxus-reader
        nyxus-calculator nyxus-phone nyxus-control-hub nyxus-fonts nyxus-backup nyxus-updates nyxus-editor nyxus-camera
        nyxus-archive""",
    "places": """folder folder-open user-home user-desktop folder-documents folder-downloads folder-music folder-pictures
        folder-videos folder-code folder-projects folder-locked folder-vault folder-starred folder-recent user-trash
        user-trash-full network-server folder-cloud""",
    "devices": """computer video-display drive-harddisk drive-removable-media media-flash phone audio-headphones
        audio-speakers audio-input-microphone camera-web input-keyboard input-mouse input-touchpad printer network-wired
        network-wireless battery""",
    "status": """network-wireless-signal-none network-wireless-signal-weak network-wireless-signal-ok
        network-wireless-signal-good network-wireless-signal-excellent network-wireless-offline bluetooth-active
        bluetooth-disabled battery-level-0 battery-level-20 battery-level-40 battery-level-60 battery-level-80
        battery-level-100 battery-charging audio-volume-muted audio-volume-low audio-volume-medium audio-volume-high
        microphone-sensitivity-muted microphone-sensitivity-high display-brightness security-high security-medium
        security-low notifications notifications-disabled weather-clear weather-few-clouds weather-showers weather-storm
        weather-clear-night""",
    "actions": """system-lock-screen system-shutdown system-reboot system-suspend system-log-out system-search
        media-playback-start media-playback-pause media-skip-backward media-skip-forward edit-copy edit-delete
        document-save view-refresh emblem-ok dialog-warning dialog-error""",
    "mimetypes": """text-x-generic application-pdf image-x-generic audio-x-generic video-x-generic application-x-archive
        text-x-script application-json font-x-generic application-x-executable""",
}
# The Icon= names the repository's own desktop entries used on 2026-12-22 (applications/, desktop/, share/).
DESKTOP_NAMES = """nyxus-archive nyxus-calculator nyxus-calendar nyxus-clock nyxus-control nyxus-editor nyxus-files
    nyxus-help nyxus-launcher nyxus-mail nyxus-media nyxus-notes nyxus-reader nyxus-screenshot nyxus-store
    nyxus-sysmon-gtk nyxus-viewer nyxus-weather""".split()


def tag_of(el):
    return el.tag.split("}")[-1] if isinstance(el.tag, str) else ""


def has_geometry(el):
    tag = tag_of(el)
    try:
        if tag == "path":
            return bool(re.search(r"[LHVCSQTA]", el.get("d", ""), re.I))
        if tag == "rect":
            return float(el.get("width", 0)) > 0 and float(el.get("height", 0)) > 0
        if tag == "circle":
            return float(el.get("r", 0)) > 0
        if tag == "ellipse":
            return float(el.get("rx", 0)) > 0 and float(el.get("ry", 0)) > 0
    except ValueError:
        return False
    return tag in ("line", "polyline", "polygon") and bool(el.attrib)


def svg_problems(path, grid):
    """Everything wrong with one SVG file, as a list of plain sentences (empty = fine)."""
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as e:
        return ["not well-formed XML (%s)" % e]
    if root.tag != NS + "svg":
        return ["the root element is %r, not <svg> in the SVG namespace" % root.tag]
    out = []
    if root.get("viewBox") != "0 0 %d %d" % (grid, grid):
        out.append("viewBox is %r, not '0 0 %d %d'" % (root.get("viewBox"), grid, grid))
    ids, drawn = set(), 0
    for el in root.iter():
        tag = tag_of(el)
        if tag in BANNED:
            out.append("has a <%s> element" % tag)
        if el.get("id"):
            ids.add(el.get("id"))
        for key, value in el.attrib.items():
            if key.split("}")[-1] == "href":
                out.append("links out of the file: %s=%r" % (key.split("}")[-1], value[:48]))
            elif re.search(r"https?:|data:|file:", value, re.I):
                out.append("an address inside %s=%r" % (key, value[:48]))
        if tag in SHAPES and has_geometry(el):
            drawn += 1
    if not drawn:
        out.append("draws nothing (no shape with geometry)")
    text = Path(path).read_text(encoding="utf-8")
    for ref in sorted(set(re.findall(r"url\(#([^)]+)\)", text))):
        if ref not in ids:
            out.append("url(#%s) points at nothing in the file" % ref)
    low = text.lower()
    out += ["carries the personal word %r" % w for w in LEAKS if w in low]
    return out


def drawn_files(folder):
    return sorted(p for p in folder.glob("*.svg") if not p.is_symlink())


def signature(path):
    """The drawing itself, without its <title>: two icons with the same signature are the same picture."""
    root = ET.parse(path).getroot()
    return tuple((tag_of(el), tuple(sorted(el.attrib.items()))) for el in root.iter() if tag_of(el) != "title")


def path_marks(path):
    return [el for el in ET.parse(path).getroot().iter() if tag_of(el) == "path"]


def straight_edges(d):
    """The straight edges of a path written with M, L, A and Z only, as ((x0, y0), (x1, y1)) pairs."""
    pos, edges = None, []
    for cmd, args in re.findall(r"([MLAZ])([^MLAZ]*)", d):
        nums = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?", args)]
        if cmd == "L":
            edges.append((pos, (nums[0], nums[1])))
        if cmd in "ML":
            pos = (nums[0], nums[1])
        elif cmd == "A":
            pos = (nums[5], nums[6])
    return edges


def rune_problems(d):
    """What keeps a path from being the Bluetooth rune as this theme draws it (empty = fine): one closed outline of
    ten straight edges, each upright or at 45 degrees, and two arcs, the round ends of its two arms. A wave, a
    pill or a ring cannot pass: each needs more arcs or a curve."""
    cmds = re.findall(r"[A-Za-z]", d)
    if set(cmds) - set("MLAZ"):
        return ["uses the path commands %s; the rune is written with M, L, A and Z" % "".join(sorted(set(cmds) - set("MLAZ")))]
    out = []
    if cmds.count("M") != 1 or cmds.count("Z") != 1:
        out.append("is not one closed outline")
    if cmds.count("A") != 2:
        out.append("has %d arcs, not the 2 round arm ends" % cmds.count("A"))
    edges = straight_edges(d)
    if len(edges) != 10:
        out.append("has %d straight edges, not 10" % len(edges))
    for (x0, y0), (x1, y1) in edges:
        dx, dy = abs(x1 - x0), abs(y1 - y0)
        if dx > 0.03 and abs(dx - dy) > 0.03:
            out.append("the edge %g,%g to %g,%g is neither upright nor at 45 degrees" % (x0, y0, x1, y1))
    return out


class Index(unittest.TestCase):
    def setUp(self):
        self.cp = configparser.ConfigParser(interpolation=None)
        self.cp.optionxform = str
        self.assertEqual(self.cp.read(THEME / "index.theme", encoding="utf-8"), [str(THEME / "index.theme")])
        self.dirs = [d for d in self.cp["Icon Theme"]["Directories"].split(",") if d]

    def test_header(self):
        head = self.cp["Icon Theme"]
        self.assertEqual(head["Name"], "Nyxus 4K")
        self.assertEqual(head["Inherits"].split(","), INHERITS)
        self.assertTrue(head["Comment"].strip())
        self.assertTrue((THEME / "scalable" / "apps" / (head["Example"] + ".svg")).is_file(), "Example= names no icon")

    def test_the_fallback_theme_is_in_the_tree_and_adds_names(self):
        # With hicolor alone, Qt had no picture for a name this theme does not draw (measured 2026-12-22). The
        # theme named first has to exist beside this one, draw names this one lacks, and not point back here.
        other = REPO / "icons" / INHERITS[0]
        cp = configparser.ConfigParser(interpolation=None)
        cp.optionxform = str
        self.assertEqual(cp.read(other / "index.theme", encoding="utf-8"), [str(other / "index.theme")])
        self.assertNotIn(THEME.name, cp["Icon Theme"].get("Inherits", "").split(","), "the two themes inherit each other")
        mine = {p.stem for p in THEME.rglob("*.svg")}
        theirs = {p.stem for p in other.rglob("*.svg")}
        self.assertGreaterEqual(len(theirs - mine), 50, "%s draws next to nothing this theme lacks" % INHERITS[0])
        for name in ("document-open", "go-next", "window-close"):
            self.assertIn(name, theirs - mine)

    def test_every_declared_folder_exists_and_is_described(self):
        self.assertEqual(len(self.dirs), len(set(self.dirs)), "a folder is declared twice")
        for d in self.dirs:
            with self.subTest(folder=d):
                self.assertTrue((THEME / d).is_dir(), "declared in Directories= but not on disk")
                self.assertTrue(drawn_files(THEME / d), "declared but holds no icon")
                self.assertIn(d, self.cp, "no [%s] section" % d)
                sec = self.cp[d]
                self.assertEqual(sec["Type"], "Scalable")
                self.assertTrue(sec["Context"].strip())
                self.assertLessEqual(int(sec["MinSize"]), int(sec["Size"]))
                self.assertLessEqual(int(sec["Size"]), int(sec["MaxSize"]))

    def test_no_icon_folder_is_left_undeclared(self):
        on_disk = sorted(str(p.parent.relative_to(THEME)) for p in THEME.rglob("*.svg"))
        self.assertEqual(sorted(set(on_disk)), sorted(self.dirs))
        for cat in CATS:
            self.assertIn("scalable/" + cat, self.dirs)
        self.assertTrue([d for d in self.dirs if d.startswith("symbolic/")], "no symbolic folder is declared")


class Files(unittest.TestCase):
    def test_every_svg_is_sound(self):
        bad, seen = [], 0
        for path in sorted(THEME.rglob("*.svg")):
            if path.is_symlink():
                continue
            seen += 1
            grid = 64 if path.parts[-3] == "symbolic" else GRID[path.parts[-2]]
            bad += ["%s: %s" % (path.relative_to(THEME), p) for p in svg_problems(path, grid)]
        self.assertGreaterEqual(seen, 80)
        self.assertEqual(bad, [], "\n" + "\n".join(bad))

    def test_no_personal_word_in_any_file_or_name(self):
        bad = []
        for path in sorted(THEME.rglob("*")):
            rel = str(path.relative_to(THEME))
            hay = rel.lower() + ("\n" + os.readlink(path).lower() if path.is_symlink() else "")
            if path.is_file() and not path.is_symlink():
                hay += "\n" + path.read_text(encoding="utf-8").lower()
            bad += ["%s: %r" % (rel, w) for w in LEAKS if w in hay]
        self.assertEqual(bad, [])

    def test_the_checker_can_fail(self):
        good = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><path d="M1 1L9 9" fill="#fff"/></svg>')
        planted = {
            "broken": "<svg",
            "no-viewbox": good.replace(' viewBox="0 0 64 64"', ""),
            "wrong-grid": good.replace("0 0 64 64", "0 0 24 24"),
            "empty": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><path d="M1 1" fill="#fff"/></svg>',
            "image": good.replace("<path", '<image href="http://example.org/a.png"/><path'),
            "filter": good.replace("<path", "<filter id='f'/><path"),
            "dangling": good.replace('fill="#fff"', 'fill="url(#gone)"'),
            "leak": good.replace("<path", "<title>" + LEAKS[0] + "</title><path"),
            "no-namespace": good.replace(' xmlns="http://www.w3.org/2000/svg"', ""),
        }
        with tempfile.TemporaryDirectory() as tmp:
            ok = Path(tmp) / "good.svg"
            ok.write_text(good, encoding="utf-8")
            self.assertEqual(svg_problems(ok, 64), [])
            for name, text in planted.items():
                p = Path(tmp) / (name + ".svg")
                p.write_text(text, encoding="utf-8")
                self.assertTrue(svg_problems(p, 64), "the checker let the planted %r file through" % name)


class Coverage(unittest.TestCase):
    def test_counts(self):
        total = 0
        for cat in CATS:
            n = len(drawn_files(THEME / "scalable" / cat))
            total += n
            self.assertGreaterEqual(n, FLOOR[cat], "scalable/%s holds %d drawn icons" % (cat, n))
        self.assertGreaterEqual(total, 80)

    def test_every_asked_name_is_there(self):
        missing = [cat + "/" + n for cat in CATS for n in WANTED[cat].split()
                   if not (THEME / "scalable" / cat / (n + ".svg")).is_file()]
        self.assertEqual(missing, [])

    def test_desktop_entry_names_resolve(self):
        missing = [n for n in DESKTOP_NAMES if not (THEME / "scalable" / "apps" / (n + ".svg")).is_file()]
        self.assertEqual(missing, [])

    def test_the_guide_states_the_real_counts(self):
        doc = (REPO / "docs" / "ICONS-4K.md").read_text(encoding="utf-8")
        for cat in CATS:
            n = len(drawn_files(THEME / "scalable" / cat))
            self.assertRegex(doc, r"\| `scalable/%s/` \| %d \| %d \|" % (cat, GRID[cat], n),
                             "docs/ICONS-4K.md is out of date for " + cat)

    def test_no_two_icons_are_the_same_picture(self):
        for cat in CATS:
            seen = {}
            for path in drawn_files(THEME / "scalable" / cat):
                sig = signature(path)
                self.assertNotIn(sig, seen, "%s is the same drawing as %s" % (path.name, seen.get(sig)))
                seen[sig] = path.name

    def test_alias_links_stay_in_their_folder_and_land_on_a_drawing(self):
        links = [p for p in THEME.rglob("*.svg") if p.is_symlink()]
        self.assertTrue(links, "no alias link at all")
        for p in links:
            with self.subTest(link=str(p.relative_to(THEME))):
                target = os.readlink(p)
                self.assertNotIn("/", target, "an alias must point inside its own folder")
                dest = p.parent / target
                self.assertTrue(dest.is_file() and not dest.is_symlink(), "points at %r, which is no drawn icon" % target)


class Symbolic(unittest.TestCase):
    def test_every_status_and_action_icon_has_a_twin(self):
        for cat in ("status", "actions"):
            want = sorted(p.stem + "-symbolic.svg" for p in drawn_files(THEME / "scalable" / cat))
            have = sorted(p.name for p in drawn_files(THEME / "symbolic" / cat))
            self.assertEqual(have, want)

    def test_twins_are_fill_only_and_one_colour(self):
        # GTK recolours a symbolic icon by overriding the fill of every path: a stroke, a gradient or a second colour
        # would come out wrong there, so the twins carry none.
        for path in sorted(THEME.glob("symbolic/*/*.svg")):
            if path.is_symlink():
                continue
            with self.subTest(icon=path.name):
                root = ET.parse(path).getroot()
                marks = [el for el in root.iter() if tag_of(el) not in ("svg", "title")]
                self.assertTrue(marks)
                self.assertEqual({tag_of(el) for el in marks}, {"path"})
                self.assertEqual(len({el.get("fill") for el in marks}), 1)
                self.assertRegex(marks[0].get("fill"), r"^#[0-9A-Fa-f]{6}$")
                self.assertFalse([el for el in marks if el.get("stroke")], "a stroked path")
                self.assertLessEqual({el.get("class") for el in marks} - {None}, {"success", "warning", "error"})


class Bluetooth(unittest.TestCase):
    """Bluetooth is the rune in both states and in both trees. Its first drawing, a body between two pairs of waves,
    read as "vibrate", so what is held is the shape itself: straight edges, upright or at 45 degrees."""
    FILES = ("scalable/status/bluetooth-%s.svg", "symbolic/status/bluetooth-%s-symbolic.svg")

    def test_the_checker_rejects_the_first_drawing(self):
        body = "M32 13A6 6 0 0 0 26 19V45A6 6 0 0 0 32 51H32A6 6 0 0 0 38 45V19A6 6 0 0 0 32 13Z"
        waves = ("M45.79 42.77A17.5 17.5 0 0 0 45.79 21.23A2.5 2.5 0 0 0 41.85 24.3A12.5 12.5 0 0 1 41.85 39.7"
                 "A2.5 2.5 0 0 0 45.79 42.77Z")
        slash = "M9.23 12.77L51.23 54.77A2.5 2.5 0 0 0 54.77 51.23L12.77 9.23A2.5 2.5 0 0 0 9.23 12.77Z"
        leaning = "M0 0L10 0L10 10L0 30L0 20L5 20L5 15L2 15L2 5L0 5A1 1 0 0 0 1 1A1 1 0 0 0 0 0Z"
        for name, d in (("body", body), ("waves", waves), ("slash", slash), ("leaning", leaning)):
            self.assertTrue(rune_problems(d), "the checker let the planted %r path through" % name)

    def test_on_is_the_rune_alone(self):
        for rel in self.FILES:
            with self.subTest(file=rel % "active"):
                marks = path_marks(THEME / (rel % "active"))
                self.assertEqual(len(marks), 1)
                self.assertEqual(rune_problems(marks[0].get("d")), [])
                self.assertIsNone(marks[0].get("opacity"))
                # the stem's two edges sit on whole units, so at 16 px (four units to a pixel) it is not a blur
                upright = [a for a, b in straight_edges(marks[0].get("d")) if abs(a[0] - b[0]) < 0.03]
                self.assertEqual(sorted({a[0] for a in upright}), [28.0, 33.0])

    def test_off_is_the_same_rune_dimmed_under_a_slash(self):
        for rel in self.FILES:
            with self.subTest(file=rel % "disabled"):
                on = path_marks(THEME / (rel % "active"))[0]
                marks = path_marks(THEME / (rel % "disabled"))
                self.assertEqual(len(marks), 2, "off is the rune and a slash, nothing else")
                rune, slash = marks
                self.assertEqual(rune.get("d"), on.get("d"), "the rune moves between on and off")
                self.assertLess(float(rune.get("opacity")), 0.6)
                self.assertIsNone(slash.get("opacity"))
                edges = straight_edges(slash.get("d"))
                self.assertEqual(len(edges), 2)
                for (x0, y0), (x1, y1) in edges:
                    self.assertAlmostEqual(abs(x1 - x0), abs(y1 - y0), delta=0.03)
                    self.assertGreater(abs(x1 - x0), 36, "the slash is shorter than the rune is wide")


if __name__ == "__main__":
    unittest.main()
