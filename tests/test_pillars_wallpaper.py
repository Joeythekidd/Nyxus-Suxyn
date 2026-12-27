#!/usr/bin/env python3
"""T-0087: the Pillars wallpaper, three columns of dust on a pure black sky.

    PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests/test_pillars_wallpaper.py

  The files     hypr/walls/nyxus-pillars-4k.png (3840x2400) and hypr/walls/nyxus-pillars-1920x1200.png: whole,
                undamaged 8-bit RGB PNGs of exactly those sizes.
  The sky       pure black. In the open sky (the left of the picture and its upper right corner, where no column
                reaches) the median of every channel is 0, at least 99.5% of the pixels are exactly 0,0,0, and
                every other pixel is a star: a hard point of at least 100 on its brightest channel. Nothing lies
                between black and a star, so there is no wash of any colour to find; and the stars themselves are
                the field's own cool white (red <= green <= blue on every one), never plum.
  The columns   they hide the stars behind them (a block deep inside the trunk has not one pixel as bright as the
                field's dimmest star, where the same block of open sky has many) and they are dark; the lit crests
                are there (near white, and thin); the structure is sharp and rich (every grey level used, a high
                entropy over the lit structure, many pixels beside a hard step, and still calm between them).
  The colour    silver, slate and a little champagne: of all the lit pixels almost none is saturated, and almost
                none has green as its lowest channel (the mark of purple, plum and pink).
  Two sizes     one picture.
  Nothing else  the files hold the picture and nothing more: no text, no EXIF, no time stamp, no colour profile,
                so nothing about where they were made can ride along; and this file names no person or machine
                (checked with the tree's own rule, scripts/check-personal.py).

Pillow reads the pixels. Without it the pixel checks SKIP and say so; the file-structure checks need nothing.
"""
import math
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib

REPO = pathlib.Path(__file__).resolve().parents[1]
WALLS = REPO / "hypr" / "walls"
PICTURES = {"nyxus-pillars-4k.png": (3840, 2400), "nyxus-pillars-1920x1200.png": (1920, 1200)}

# Parts of the picture, as fractions of its width and height (left, top, right, bottom).
SKY = ((0.02, 0.05, 0.30, 0.95), (0.76, 0.03, 0.98, 0.27))      # open sky: no column, no glow reaches these
CORE = (0.57, 0.72, 0.65, 0.90)                                 # deep inside the trunk, where the columns are solid
COLUMNS = (0.34, 0.07, 1.00, 1.00)                              # the three columns
CROWN = (0.33, 0.07, 0.50, 0.32)                                # the tall column's lit crown
STAR_FLOOR = 100                                                # the field's dimmest point is 111 on its brightest channel

try:
    from PIL import Image, ImageChops, ImageFilter
except ImportError:                                             # the structure checks below still run
    Image = None


def png_chunks(path):
    """[(type, data)] for every chunk of a PNG, each CRC checked. Raises ValueError on a damaged file."""
    raw = path.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG: %s" % path.name)
    out, i = [], 8
    while i < len(raw):
        if i + 12 > len(raw):
            raise ValueError("cut short inside a chunk header")
        n, kind = struct.unpack(">I4s", raw[i:i + 8])
        data, crc = raw[i + 8:i + 8 + n], raw[i + 8 + n:i + 12 + n]
        if len(data) != n or len(crc) != 4 or struct.unpack(">I", crc)[0] != zlib.crc32(kind + data) & 0xFFFFFFFF:
            raise ValueError("chunk %r is damaged" % kind)
        out.append((kind.decode("ascii"), data))
        i += 12 + n
    return out


def entropy(hist):
    n = float(sum(hist))
    return -sum(c / n * math.log2(c / n) for c in hist if c)


def part(im, box):
    w, h = im.size
    return im.crop((int(round(box[0] * w)), int(round(box[1] * h)), int(round(box[2] * w)), int(round(box[3] * h))))


def brightest(rgb):
    """one channel: each pixel's largest of R, G, B"""
    r, g, b = rgb.split()
    return ImageChops.lighter(r, ImageChops.lighter(g, b))


def darkest(rgb):
    r, g, b = rgb.split()
    return ImageChops.darker(r, ImageChops.darker(g, b))


def median(hist):
    half, run = sum(hist) / 2.0, 0
    for level, count in enumerate(hist):
        run += count
        if run >= half:
            return level
    return 255


class PillarsWallpaper(unittest.TestCase):
    """the committed pictures"""

    @classmethod
    def setUpClass(cls):
        cls.im = {}
        if Image is None:
            return
        Image.MAX_IMAGE_PIXELS = None
        for name in PICTURES:
            p = WALLS / name
            if p.is_file():
                with Image.open(p) as im:
                    im.load()
                    cls.im[name] = im.convert("RGB")

    def pixels(self, name):
        if Image is None:
            self.skipTest("Pillow is not installed: the pixels of %s were NOT checked" % name)
        self.assertIn(name, self.im, "%s is missing or did not decode" % name)
        return self.im[name]

    # ── the files ──────────────────────────────────────────────────────
    def test_files_are_whole_png_of_the_exact_size(self):
        for name, (w, h) in PICTURES.items():
            with self.subTest(name):
                p = WALLS / name
                self.assertTrue(p.is_file(), "hypr/walls/%s is not in the tree" % name)
                ch = png_chunks(p)
                self.assertEqual(ch[0][0], "IHDR")
                self.assertEqual(ch[-1][0], "IEND")
                width, height, depth, colour, comp, filt, lace = struct.unpack(">IIBBBBB", ch[0][1])
                self.assertEqual((width, height), (w, h))
                self.assertEqual(depth, 8, "8 bits a channel")
                self.assertEqual(colour, 2, "RGB: no palette, no grey, no alpha")
                self.assertEqual((comp, filt, lace), (0, 0, 0), "plain deflate, not interlaced")
                # lossless and whole: the IDAT stream inflates to exactly height * (1 + width * 3) bytes
                z = zlib.decompressobj()
                got = sum(len(z.decompress(d)) for k, d in ch if k == "IDAT") + len(z.flush())
                self.assertEqual(got, h * (1 + w * 3))
                if Image is not None:
                    self.assertEqual(self.pixels(name).size, (w, h))

    def test_nothing_in_the_file_but_the_picture(self):
        # No text, no EXIF, no time stamp, no colour profile with a maker's name: nowhere for the name of a
        # machine or of a person to ride along. (A wallpaper made here must say nothing about where it was made.)
        for name in PICTURES:
            with self.subTest(name):
                kinds = {k for k, _ in png_chunks(WALLS / name)}
                self.assertLessEqual(kinds, {"IHDR", "IDAT", "IEND"}, "extra chunks: %s" % sorted(kinds - {"IHDR", "IDAT", "IEND"}))

    def test_this_test_names_no_person_and_no_machine(self):
        # The tree's own rule for a personal string (scripts/check-personal.py), run on a bare copy of the one text
        # file this picture brought with it. In the tree the gate would say nothing about this file whatever it held:
        # it reads git's list (a file not committed yet is not on it) and its allow list excuses every line under
        # tests/. So the copy is put outside tests/, where the rule applies in full; and a second file with a word
        # the rule forbids is planted beside it: the gate must name that one, and only that one.
        me = pathlib.Path(__file__).resolve()
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "scripts").mkdir()
            (root / "checked").mkdir()
            shutil.copy(REPO / "scripts" / "personal-allow.txt", root / "scripts" / "personal-allow.txt")
            shutil.copy(me, root / "checked" / me.name)
            (root / "checked" / "planted.txt").write_text("a speaker called a home" + "pod\n", encoding="utf-8")
            r = subprocess.run([sys.executable, str(REPO / "scripts" / "check-personal.py"), "--root", str(root)],
                               capture_output=True, text=True)
        said = r.stdout + r.stderr
        self.assertEqual(r.returncode, 1, "the gate did not read the copy:\n" + said)
        self.assertIn("checked/planted.txt:1:", r.stdout, said)
        self.assertNotIn(me.name, r.stdout, "the gate found a personal string in this test:\n" + said)
        self.assertIn("(1 finding(s))", r.stdout, said)

    # ── the sky ────────────────────────────────────────────────────────
    def test_the_sky_is_pure_black(self):
        for name in PICTURES:
            for box in SKY:
                with self.subTest(name=name, sky=box):
                    sky = part(self.pixels(name), box)
                    n = float(sky.width * sky.height)
                    for k in "RGB":
                        self.assertEqual(median(sky.getchannel(k).histogram()), 0, "median of %s" % k)
                    top = brightest(sky).histogram()
                    self.assertGreaterEqual(top[0] / n, 0.995, "share of the sky that is exactly 0,0,0")
                    self.assertEqual(sum(top[1:STAR_FLOOR]), 0,
                                     "pixels that are neither black nor a star (a wash, a glow, a gradient): there must be none")
                    self.assertGreater(sum(top[STAR_FLOOR:]), 0, "the stars are in it")

    def test_the_sky_has_no_colour_cast(self):
        for name in PICTURES:
            for box in SKY:
                with self.subTest(name=name, sky=box):
                    sky = part(self.pixels(name), box)
                    n = float(sky.width * sky.height)
                    r, g, b = sky.split()
                    # every pixel: red <= green <= blue. Black keeps it (0 <= 0 <= 0); the field's white keeps it
                    # (#edf1ff); plum, violet and pink break it (green lowest), and so does any warm wash (blue lowest).
                    self.assertEqual(ImageChops.subtract(r, g).histogram()[0], int(n), "a pixel with red over green")
                    self.assertEqual(ImageChops.subtract(g, b).histogram()[0], int(n), "a pixel with green over blue")
                    means = [sum(i * c for i, c in enumerate(ch.histogram())) / n for ch in (r, g, b)]
                    self.assertLess(max(means), 1.0, "mean of every channel is under one level of 255 (R %.3f G %.3f B %.3f)" % tuple(means))
                    self.assertLess(max(means) - min(means), 0.05, "the three channel means agree to 0.05 of a level")
                    # the stars are near white: of what is lit, the least saturated thing a point of light can be
                    lit = brightest(sky).point(lambda v: 255 if v else 0)
                    spread = ImageChops.subtract(brightest(sky), darkest(sky))
                    worst = max(i for i, c in enumerate(ImageChops.multiply(spread, lit).histogram()) if c)
                    self.assertLessEqual(worst, 22, "largest gap between a star's channels, levels of 255")

    # ── the columns ────────────────────────────────────────────────────
    def test_the_columns_hide_the_stars(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                core, sky = part(im, CORE), part(im, (0.10, 0.62, 0.18, 0.80))       # the same block, in the open sky
                self.assertEqual(sum(brightest(core).histogram()[STAR_FLOOR:]), 0, "a star shows through the column")
                self.assertGreaterEqual(sum(brightest(sky).histogram()[STAR_FLOOR:]), 10, "the same block of sky has its stars")
                self.assertLessEqual(median(core.convert("L").histogram()), 40, "the column's body is dark (obsidian)")

    def test_the_lit_crests_are_there_and_thin(self):
        for name in PICTURES:
            with self.subTest(name):
                crown = part(self.pixels(name), CROWN).convert("L")
                n = float(crown.width * crown.height)
                h = crown.histogram()
                self.assertGreater(sum(h[235:]) / n, 0.0005, "near white on the crown: more than 0.05% of it")
                self.assertLess(sum(h[235:]) / n, 0.06, "rims, not fields, of white")
                self.assertGreater(sum(h[128:]) / n, 0.004, "silver on the crests")
                self.assertGreater(sum(h[:13]) / n, 0.25, "and the dark keeps its share of the crown: over a quarter at or under 5% grey")

    def test_the_structure_is_sharp_and_rich(self):
        for name in PICTURES:
            with self.subTest(name):
                cols = part(self.pixels(name), COLUMNS).convert("L")
                h = cols.histogram()
                self.assertGreaterEqual(sum(1 for c in h if c), 240, "at least 240 of the 256 grey levels are used")
                # rich: the entropy of the brightness of the structure itself (every pixel above black; the black
                # sky between the columns is left out, it would only dilute the number)
                self.assertGreater(sum(h[1:]) / float(sum(h)), 0.30, "the structure fills its part of the picture")
                self.assertGreaterEqual(entropy(h[1:]), ENTROPY_FLOOR, "entropy of the lit structure's brightness, bits")
                # sharp: pixels that stand beside a hard step (40 levels or more to the right or below)
                a = cols.crop((0, 0, cols.width - 1, cols.height - 1))
                right = ImageChops.difference(a, cols.crop((1, 0, cols.width, cols.height - 1)))
                down = ImageChops.difference(a, cols.crop((0, 1, cols.width - 1, cols.height)))
                step = ImageChops.lighter(right, down).histogram()
                share = sum(step[40:]) / float(a.width * a.height)
                self.assertGreater(share, STEP_FLOOR[name], "share of the columns' pixels beside a hard step")
                # and it is detail, not noise: most of the columns' area is calm (no step of even 8 levels)
                self.assertGreater(sum(step[:8]) / float(a.width * a.height), 0.80)

    # ── the colour ─────────────────────────────────────────────────────
    def test_silver_and_champagne_never_plum(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                r, g, b = im.split()
                top, low = brightest(im), darkest(im)
                lit = top.point(lambda v: 255 if v >= 32 else 0)
                lit_n = float(lit.histogram()[255])
                self.assertGreater(lit_n, 0.01 * im.width * im.height, "there is light to judge")
                # saturation: (max - min) over max, as levels: a pixel is "coloured" if max - min > 30% of max
                over = ImageChops.subtract(ImageChops.subtract(top, low), top.point(lambda v: int(v * 0.30)))
                coloured = ImageChops.multiply(over.point(lambda v: 255 if v else 0), lit).histogram()[255]
                self.assertLess(coloured / lit_n, 0.001, "lit pixels more saturated than 30%")
                # plum, purple, pink: green is the lowest channel, by more than 4% of the brightest
                gap = ImageChops.subtract(ImageChops.darker(r, b), g)
                plum = ImageChops.subtract(gap, top.point(lambda v: int(v * 0.04)))
                purple = ImageChops.multiply(plum.point(lambda v: 255 if v else 0), lit).histogram()[255]
                self.assertLess(purple / lit_n, 0.0005, "lit pixels with green lowest (plum, purple, pink)")

    def test_the_whole_picture_is_mostly_black(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                n = float(im.width * im.height)
                for k in "RGB":
                    self.assertEqual(median(im.getchannel(k).histogram()), 0, "median of %s over the whole picture" % k)
                h = im.convert("L").histogram()
                self.assertGreater(h[0] / n, 0.60, "over 60% of the picture is exactly black")
                self.assertLess(sum(h[128:]) / n, 0.02, "under 2% of it is brighter than mid grey (calm behind windows)")

    # ── two sizes ──────────────────────────────────────────────────────
    def test_the_two_sizes_are_one_picture(self):
        big, small = self.pixels("nyxus-pillars-4k.png"), self.pixels("nyxus-pillars-1920x1200.png")
        self.assertEqual(big.width * small.height, big.height * small.width, "same shape")
        half = big.resize(small.size, Image.BOX)
        # compared after a 9 px box blur, so that what is compared is the picture and not each size's own stars
        d = ImageChops.difference(half.filter(ImageFilter.BoxBlur(4)), small.filter(ImageFilter.BoxBlur(4))).convert("L")
        h = d.histogram()
        n = float(small.width * small.height)
        self.assertLess(sum(i * c for i, c in enumerate(h)) / n, 0.6, "mean difference, levels of 255")
        self.assertLess(sum(h[12:]) / n, 0.004, "pixels that differ by 12 levels or more")


# Floors set from the pictures as committed, with room. Measured on them:
#   entropy of the lit structure   5.688 bits (3840x2400)   5.690 bits (1920x1200)
#   share beside a hard step       0.63%                    1.40%   (one scene at two sizes: the same rim is a larger
#                                                                    share of the smaller picture's pixels)
ENTROPY_FLOOR = 5.2
STEP_FLOOR = {"nyxus-pillars-4k.png": 0.0045, "nyxus-pillars-1920x1200.png": 0.010}


if __name__ == "__main__":
    unittest.main(verbosity=2)
