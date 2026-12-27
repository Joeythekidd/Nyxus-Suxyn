#!/usr/bin/env python3
"""T-0185: every room of Settings lays its tiles out as Apps does.

The owner, 2026-12-24: on Time & language the Date & time drawing stood centred above its name in a large size, while
on Apps the drawing sits at the left of the name. A room of one or two pages gave each tile the whole window, and such
a tile put its drawing on top. Now:

  1. the drawing of a tile has ONE place and ONE size (left of the name, 56 high on a 56 by 64 bed), whatever the
     tile's size, the window's width or the text size: nothing in the tile's layout reads a "shape" any more;
  2. a tile is never taller than the height at which it shows everything it has (`fullH`), so a room of two pages has
     tiles like a room of twelve;
  3. what a taller tile adds stands UNDER that same head: its figures as readings, and its buttons at the foot.

The tile's own sums are read from its source and worked out here for many tile sizes and text sizes; the two files are
read for the lines that carry the rest. Nothing is started and nothing is drawn.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0185_room_tiles.py"""
import math
import re
import unittest
from pathlib import Path

QS = Path(__file__).resolve().parent.parent / "quickshell"
code = lambda n: re.sub(r"(?m)//.*$", "", (QS / n).read_text(encoding="utf-8"))


def prop(src, name):
    """the expression of `readonly property <type> name: <expression>` (one line)"""
    m = re.search(r"(?m)^\s*readonly property \w+ %s: (.+?)\s*$" % re.escape(name), src)
    assert m, name
    return m.group(1)


class Head(unittest.TestCase):
    def setUp(self):
        self.t = code("SetRoomTile.qml")

    def test_the_drawing_has_one_place_and_one_size(self):
        t = self.t
        for gone in ("t.shape", "artTop", "plinthW", "plinthH", '"tall"', '"stack"', '"side"'):
            self.assertNotIn(gone, t, gone)
        plinth = t[t.index("id: plinth"):t.index("MbT { id: ask")]
        self.assertIn("x: t.pad; y: t.pad\n", plinth)
        self.assertIn("width: 56; height: 64", plinth)
        self.assertIn("height: 56; width: Math.round(height / 1.2)", plinth)
        geometry = plinth.split("kind:")[0]
        for word in ("Theme.typeScale", "t.width", "t.height", "parent.height", "parent.width", "?"):
            self.assertNotIn(word, geometry, "the drawing's place or size depends on " + word)

    def test_the_words_stand_beside_it_in_every_tile(self):
        words = self.t[self.t.index("id: words"):self.t.index("NyxIcon {")]
        self.assertIn("x: plinth.x + plinth.width + 14\n", words)
        self.assertIn("y: t.pad + Math.max(0, Math.round((64 - implicitHeight) / 2))\n", words)
        self.assertNotIn("?", words.split("spacing:")[0], "the words' place depends on something")

    def test_what_a_taller_tile_adds_stands_under_the_head(self):
        t = self.t
        cells = t[t.index("id: cells"):t.index("id: btns")]
        self.assertIn("x: t.pad; y: t.pad + t.headBlock + 12; width: t.width - 2 * t.pad", cells)
        self.assertIn("x: t.pad; width: t.width - 2 * t.pad; y: t.height - t.pad - implicitHeight", t[t.index("id: btns"):])
        self.assertEqual(prop(t, "headBlock"), "Math.max(64, t.headH + 3 + ask.implicitHeight)")


class Sizes(unittest.TestCase):
    """the tile's own sums, for a grid of sizes"""

    def setUp(self):
        t = code("SetRoomTile.qml")
        want = {
            "pad": "16",
            "twoUp": "t.width >= 460",
            "factRows": "Math.ceil(Math.min(t.facts.length, t.twoUp ? 4 : 2) / (t.twoUp ? 2 : 1))",
            "cellH": "Math.ceil(44 * Theme.typeScale)",
            "actsH": "t.acts.length > 0 ? Math.ceil(36 * Theme.typeScale) + (t.actRows - 1) * (Theme.instBtnH + 8) + 12 : 0",
            "below": "t.height - 2 * t.pad - t.headBlock",
            "cellCols": "t.twoUp ? 2 : 1",
            "cellsAll": "Math.ceil(t.facts.length / t.cellCols)",
            "cellsOn": "t.factRows > 0 && t.below >= 12 + t.factRows * (t.cellH + 8) - 8",
            "actsOn": "t.cellsOn && t.acts.length > 0 && t.below >= 12 + t.factRows * (t.cellH + 8) - 8 + t.actsH",
            "cellRoom": "t.below - 12 - (t.actsOn ? t.actsH : 0)",
            "cellRows": "Math.min(t.cellsAll, Math.max(1, Math.floor((t.cellRoom + 8) / (t.cellH + 8))))",
            "fullH": "2 * t.pad + t.headBlock + (t.cellsAll > 0 ? 12 + t.cellsAll * (t.cellH + 8) - 8 : 0) + t.actsH",
        }
        for name, text in want.items():
            self.assertEqual(prop(t, name), text, name)        # tile() below is these lines, written in Python
        # the buttons fold on a narrow tile: their rows are counted from their widths, not asked of the hidden Flow
        self.assertIn("if (x > 0 && x + it.width > w) { rows++; x = 0; } x += it.width + 8; } return rows; }", prop(t, "actRows"))
        self.assertIn("readonly property int instBtnH:        32 ", (QS / "Theme.qml").read_text(encoding="utf-8"))

    @staticmethod
    def tile(width, height, facts, acts, scale, head):
        pad = 16
        two = width >= 460
        fact_rows = math.ceil(min(facts, 4 if two else 2) / (2 if two else 1))
        cell_h = math.ceil(44 * scale)
        acts_h = math.ceil(36 * scale) + (acts - 1) * (32 + 8) + 12 if acts else 0      # `acts` = the rows the buttons fold into
        cells_all = math.ceil(facts / (2 if two else 1))
        below = height - 2 * pad - head
        cells_on = fact_rows > 0 and below >= 12 + fact_rows * (cell_h + 8) - 8
        acts_on = cells_on and acts > 0 and below >= 12 + fact_rows * (cell_h + 8) - 8 + acts_h
        room = below - 12 - (acts_h if acts_on else 0)
        rows = min(cells_all, max(1, (room + 8) // (cell_h + 8)))
        full = 2 * pad + head + (12 + cells_all * (cell_h + 8) - 8 if cells_all else 0) + acts_h
        used = (12 + rows * (cell_h + 8) - 8 if cells_on else 0) + (acts_h if acts_on else 0)
        return dict(cells_on=cells_on, acts_on=acts_on, rows=rows, full=full, below=below, used=used, cells_all=cells_all, fact_rows=fact_rows)

    def test_nothing_runs_out_of_the_tile(self):
        n = 0
        for scale in (0.65, 1.0, 1.25, 1.5, 2.0):
            head = math.ceil(64 * max(1.0, scale))
            for width in (262, 330, 459, 460, 700, 1500):
                for facts in range(5):
                    for acts in range(3):
                        for height in range(96, 900, 7):
                            d = self.tile(width, height, facts, acts, scale, head)
                            if not d["cells_on"]:
                                self.assertFalse(d["acts_on"])
                                continue
                            n += 1
                            self.assertLessEqual(d["used"], d["below"], (scale, width, facts, acts, height))
                            self.assertGreaterEqual(d["rows"], min(d["cells_all"], d["fact_rows"]), "fewer figures than the lines show")
        self.assertGreater(n, 5000)

    def test_at_its_full_height_a_tile_shows_everything_and_has_no_hole(self):
        for scale in (0.65, 1.0, 1.5, 2.0):
            head = math.ceil(64 * max(1.0, scale))
            for width in (262, 460, 900):
                for facts in range(5):
                    for acts in (0, 2):
                        full = self.tile(width, 400, facts, acts, scale, head)["full"]
                        d = self.tile(width, full, facts, acts, scale, head)
                        case = (scale, width, facts, acts)
                        if facts:
                            self.assertTrue(d["cells_on"], case)
                            self.assertEqual(d["rows"], d["cells_all"], case)
                            self.assertEqual(d["acts_on"], acts > 0, case)
                            self.assertEqual(d["used"], d["below"], case)


class Field(unittest.TestCase):
    def test_a_row_is_never_taller_than_its_fullest_tile(self):
        f = code("SetTileField.qml")
        # T-0242: with `fill` a row takes the height it is dealt; that is off unless asked for, and only Home asks
        self.assertIn("function rh(r) { return Math.max(f.need[r] || 0, f.fill ? f.rowH : Math.min(f.rowH, f.full[r] || 0)); }", f)
        self.assertIn("property bool fill: false", f)
        s = code("Settings.qml")
        home, room = [s[m.start():m.start() + 900] for m in re.finditer(r"SetTileField \{", s)]
        self.assertRegex(home, r"fill: true")
        self.assertNotIn("fill:", room[:room.index("onOpenKey")])        # a room keeps the cap
        self.assertIn("it = rep.itemAt(i) as SetRoomTile; r = f.at(i).r; if (it) a[r] = Math.max(a[r] || 0, it.fullH);", f)
        self.assertIn("height: f.rh(tile.p.r)", f)             # every tile of a row is given the same

    def test_every_room_and_home_use_the_one_tile(self):
        self.assertEqual(code("Settings.qml").count("SetTileField {"), 2)         # Home's rooms and a room's pages
        self.assertEqual(len(re.findall(r"\bSetRoomTile \{", "".join(code(p.name) for p in QS.glob("*.qml")))), 1)


if __name__ == "__main__":
    unittest.main()
