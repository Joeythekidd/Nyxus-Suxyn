#!/usr/bin/env python3
"""T-0098: the Cosmos v2 wallpaper, the meteor shower again and harder, on a pure black sky of round stars.

    PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests/test_cosmos_v2_wallpaper.py

  The files     hypr/walls/nyxus-cosmos-v2-4k.png (3840x2400) and hypr/walls/nyxus-cosmos-v2-1920x1200.png: whole,
                undamaged 8-bit RGB PNGs of exactly those sizes.
  The space     calm obsidian black, so windows and the glass bar float over it. Over the whole picture the median
                of every channel is 0, more than 85% of the pixels are exactly 0,0,0 and under 2% are brighter than
                mid grey. In the open sky (two blocks no meteor crosses) at least 99.5% is exactly black, the three
                channel means agree (no wash, no cast), and not one pixel there belongs to a colour family: what is
                lit in the open sky is a star, near white.
  The stars     the round stars of the 4K field: at 3840x2400 a bright star is a disc (a bright centre with all
                four neighbours lit); at 1920x1200 the same star is a single hard point, so there is no disc at all.
  The detail    every grey level is used, the brightness of the light is rich (entropy), the edges are hard, most
                of the picture is calm between them, and the 4K picture holds detail the small one enlarged does
                not have: it was drawn at 4K, not scaled up.
  Clean         nothing in it is rough. The plum light of the great trains is silk: ribbons that run on, not
                grain. Under 3.5% of it (8% at 1920x1200) is isolated specks; a grainy field has several times that.
  The colour    still coloured light: over a third of the lit pixels are strongly saturated, and the gold family
                is there. The cyan family is gone.
  The plum      the 2.0 look's wine is there, and plenty of it: lit pixels in the wine band (red on top, then
                blue, green far below; the hue of the wine 112,24,72). It is a splash and not a flood: it leaves
                room for the white and the gold, and it stays out of the open sky.
  T-0190        2026-12-24, the owner: "our images that ship with this need the colors changes to match this now
                new look all of them", "no purple anywhere". The picture was recoloured by tools/recolour-walls.py:
                the violet tails are the wine now, held darker, and the cyan tips are white. Three checks here
                asked for the opposite and were turned round for that reason: the plum band was "blue on top"
                (violet) and is "red on top"; cyan had to be there and now has to be gone; and "over half of the
                light strongly saturated" is "over a third", since white tips and a darker wine are less
                saturated than cyan and violet were. Everything else in this file is as it was.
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
BIG, SMALL = "nyxus-cosmos-v2-4k.png", "nyxus-cosmos-v2-1920x1200.png"
PICTURES = {BIG: (3840, 2400), SMALL: (1920, 1200)}

# Open sky, as fractions of the picture's width and height (left, top, right, bottom): two blocks no meteor crosses.
SKY = ((0.00, 0.05, 0.19, 0.23), (0.73, 0.28, 0.87, 0.47))
LIT = 64                                                        # "lit": the brightest channel is a quarter of full or more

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


def mean(hist):
    return sum(level * count for level, count in enumerate(hist)) / float(sum(hist))


def marked(mask):
    """how many pixels of a 0/255 mask are set"""
    return mask.histogram()[255]


def colours(im):
    """How many lit pixels each colour family holds.

    A family is named by its LOWEST channel, which must lie under both of the others by more than a quarter of the
    brightest one: green lowest is the purple family (plum, violet, magenta), red lowest the cyan family (cyan,
    teal, sapphire), blue lowest the gold family (gold, amber, coral). White, grey and the stars are in none.
    """
    r, g, b = im.split()
    top = brightest(im)
    lit = top.point(lambda v: 255 if v >= LIT else 0)
    need = top.point(lambda v: int(v * 0.25))

    def family(low, one, other):
        over = ImageChops.subtract(ImageChops.subtract(ImageChops.darker(one, other), low), need)
        return ImageChops.multiply(over.point(lambda v: 255 if v else 0), lit)

    purple = family(g, r, b)
    # The 2.0 look's wine inside the purple family (T-0190): red on top, and blue at least 45% of the way up from
    # green to red. That is a hue of about 300 to 333 degrees: the wine 112,24,72 is 327, the glass's plum
    # 52,14,40 is 319. (Violet has blue on top and falls outside; so does a red with almost no blue.)
    red_on_top = ImageChops.subtract(b, r).point(lambda v: 0 if v else 255)
    lean = ImageChops.subtract(ImageChops.subtract(b, g), ImageChops.subtract(r, g).point(lambda v: int(v * 0.45)))
    plum = ImageChops.multiply(ImageChops.multiply(purple, red_on_top), lean.point(lambda v: 255 if v else 0))
    # vivid: the gap between the brightest and the darkest channel is more than half of the brightest
    gap = ImageChops.subtract(ImageChops.subtract(top, darkest(im)), top.point(lambda v: int(v * 0.50)))
    vivid = ImageChops.multiply(gap.point(lambda v: 255 if v else 0), lit)
    return {"lit": marked(lit), "purple": marked(purple), "plum": marked(plum), "cyan": marked(family(r, g, b)),
            "gold": marked(family(b, r, g)), "vivid": marked(vivid)}


def steps(grey):
    """histogram of each pixel's larger step, to the pixel on its right or to the one below"""
    w, h = grey.size
    a = grey.crop((0, 0, w - 1, h - 1))
    right = ImageChops.difference(a, grey.crop((1, 0, w, h - 1)))
    down = ImageChops.difference(a, grey.crop((0, 1, w - 1, h)))
    return ImageChops.lighter(right, down).histogram()


def lost_in_halving(grey, half):
    """how many pixels change by 64 levels or more when a picture is halved and enlarged again"""
    back = grey.resize(half, Image.BOX).resize(grey.size, Image.BICUBIC)
    return sum(ImageChops.difference(grey, back).histogram()[64:])


def discs(rgb):
    """how many pixels are the centre of a disc: 150 or more, with all four of its neighbours lit (16 or more)"""
    top = brightest(rgb)
    w, h = top.size
    seen = top.crop((1, 1, w - 1, h - 1)).point(lambda v: 255 if v >= 150 else 0)
    for dx, dy in ((0, 1), (2, 1), (1, 0), (1, 2)):
        beside = top.crop((dx, dy, dx + w - 2, dy + h - 2)).point(lambda v: 255 if v >= 16 else 0)
        seen = ImageChops.darker(seen, beside)
    return marked(seen)


class CosmosV2Wallpaper(unittest.TestCase):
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

    # ── the space ──────────────────────────────────────────────────────
    def test_the_whole_picture_is_calm_obsidian_black(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                n = float(im.width * im.height)
                for k in "RGB":
                    self.assertEqual(median(im.getchannel(k).histogram()), 0, "median of %s over the whole picture" % k)
                self.assertGreater(brightest(im).histogram()[0] / n, BLACK_FLOOR, "share of the picture that is exactly 0,0,0")
                h = im.convert("L").histogram()
                self.assertLess(sum(h[128:]) / n, 0.02, "under 2% of it is brighter than mid grey (calm behind windows)")

    def test_the_open_sky_is_pure_black(self):
        for name in PICTURES:
            for box in SKY:
                with self.subTest(name=name, sky=box):
                    sky = part(self.pixels(name), box)
                    n = float(sky.width * sky.height)
                    for k in "RGB":
                        self.assertEqual(median(sky.getchannel(k).histogram()), 0, "median of %s" % k)
                    top = brightest(sky).histogram()
                    self.assertGreaterEqual(top[0] / n, 0.995, "share of the open sky that is exactly 0,0,0")
                    self.assertGreaterEqual(sum(top[100:]), 30, "the stars are in it")

    def test_the_open_sky_has_no_wash_and_no_colour(self):
        for name in PICTURES:
            for box in SKY:
                with self.subTest(name=name, sky=box):
                    sky = part(self.pixels(name), box)
                    means = [mean(sky.getchannel(k).histogram()) for k in "RGB"]
                    self.assertLess(max(means), 1.0, "mean of every channel is under one level of 255 (R %.3f G %.3f B %.3f)" % tuple(means))
                    self.assertLess(max(means) - min(means), 0.05, "the three channel means agree to 0.05 of a level")
                    # not one pixel of the open sky belongs to a colour family: the plum, the cyan and the gold
                    # are in the meteors and nowhere else, and a star is near white
                    found = colours(sky)
                    self.assertGreater(found.pop("lit"), 0, "there are stars to judge")
                    self.assertEqual(found, dict.fromkeys(found, 0), "coloured pixels in the open sky")
                    lit = brightest(sky).point(lambda v: 255 if v else 0)
                    spread = ImageChops.subtract(brightest(sky), darkest(sky))
                    worst = max(i for i, c in enumerate(ImageChops.multiply(spread, lit).histogram()) if c)
                    self.assertLessEqual(worst, SKY_GAP_MAX, "largest gap between a star's channels, levels of 255")

    # ── the stars ──────────────────────────────────────────────────────
    def test_the_stars_are_round_discs_at_4k_and_points_at_1920(self):
        for box in SKY:
            with self.subTest(sky=box):
                big, small = part(self.pixels(BIG), box), part(self.pixels(SMALL), box)
                self.assertGreaterEqual(discs(big), DISC_FLOOR, "disc centres in this block of the 4K sky")
                self.assertEqual(discs(small), 0, "at 1920x1200 a star is one hard point: no disc")
                # the same stars, drawn larger: a disc covers several pixels where the point covers one
                lit_big = sum(brightest(big).histogram()[1:])
                lit_small = sum(brightest(small).histogram()[1:])
                self.assertGreater(lit_big, 2 * lit_small, "pixels above black, 4K against 1920x1200")

    # ── the detail ─────────────────────────────────────────────────────
    def test_the_picture_is_sharp_and_rich(self):
        for name in PICTURES:
            with self.subTest(name):
                grey = self.pixels(name).convert("L")
                h = grey.histogram()
                self.assertGreaterEqual(sum(1 for c in h if c), 250, "at least 250 of the 256 grey levels are used")
                # rich: the entropy of the brightness of the light itself (every pixel above black; the black
                # space between the meteors is left out, it would only dilute the number)
                self.assertGreaterEqual(entropy(h[1:]), ENTROPY_FLOOR, "entropy of the light's brightness, bits")
                # sharp: pixels that stand beside a hard step (40 levels or more to the right or below)
                step = steps(grey)
                n = float(sum(step))
                self.assertGreater(sum(step[40:]) / n, STEP_FLOOR[name], "share of the picture's pixels beside a hard step")
                # and it is detail, not noise: nearly all of the picture is calm (no step of even 8 levels)
                self.assertGreater(sum(step[:8]) / n, 0.95)

    def test_the_4k_picture_was_drawn_at_4k(self):
        # Halve a picture and enlarge it again: whatever it held that the half size cannot hold is lost. The 4K
        # file loses a great deal (its star discs and its hairline meteor cores are finer than 1920x1200 can
        # carry). The 1920x1200 file enlarged to 4K loses next to nothing: an enlargement has no such detail.
        # So the 4K file's detail is its own; it is not the small picture scaled up.
        big, small = self.pixels(BIG).convert("L"), self.pixels(SMALL).convert("L")
        own = lost_in_halving(big, small.size)
        enlarged = lost_in_halving(small.resize(big.size, Image.BICUBIC), small.size)
        self.assertGreater(own, FINE_FLOOR, "pixels of the 4K file that change by 64 levels or more when it is halved and enlarged")
        self.assertLess(20 * enlarged, own, "the same count for the small file enlarged (%d) against the 4K file's own (%d)" % (enlarged, own))

    # ── clean ──────────────────────────────────────────────────────────
    def test_the_plum_light_is_silk_not_grain(self):
        # "Nothing blobby, nothing rough." The trains are made of smooth ribbons, and a ribbon, however thin, runs
        # on: a pixel of it has lit neighbours before and after it along SOME line. A grain does not. So for every
        # pixel take, over the four lines through it (across, down, the two diagonals), the best of "the darker of
        # my two neighbours on that line", and call the pixel a speck when it stands 12 levels or more above that.
        # Counted inside the plum light only (the stars and the white-hot cores are not plum). A grainy or blotted
        # field fails this: the same picture with 10% grain on its light has 7% specks at 4K and 12% at 1920x1200.
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                grey = im.convert("L")
                w, h = grey.size
                best = None
                for dx, dy in ((1, 0), (0, 1), (1, 1), (1, -1)):
                    fore = grey.crop((1 + dx, 1 + dy, w - 1 + dx, h - 1 + dy))
                    aft = grey.crop((1 - dx, 1 - dy, w - 1 - dx, h - 1 - dy))
                    line = ImageChops.darker(fore, aft)
                    best = line if best is None else ImageChops.lighter(best, line)
                speck = ImageChops.subtract(grey.crop((1, 1, w - 1, h - 1)), best).point(lambda v: 255 if v >= 12 else 0)
                r, g, b = im.split()
                top = brightest(im)
                need = top.point(lambda v: int(v * 0.25))
                over = ImageChops.subtract(ImageChops.subtract(ImageChops.darker(r, b), g), need)
                purple = ImageChops.multiply(over.point(lambda v: 255 if v else 0), top.point(lambda v: 255 if v >= LIT else 0))
                purple = purple.crop((1, 1, w - 1, h - 1))
                n = float(marked(purple))
                self.assertGreater(n, 10000, "there is plum light to judge")
                self.assertLess(marked(ImageChops.multiply(speck, purple)) / n, GRAIN_MAX[name], "share of the plum light that is isolated specks")

    # ── the colour ─────────────────────────────────────────────────────
    def test_the_colour_is_vibrant(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                n = float(im.width * im.height)
                found = colours(im)
                lit = float(found["lit"])
                self.assertGreater(lit / n, 0.010, "there is light to judge: over 1% of the picture")
                self.assertGreater(found["vivid"] / lit, 0.35, "lit pixels that are strongly saturated")
                self.assertLess(found["cyan"] / lit, 0.02, "T-0190: the cyan tips are white now; under 2% of the light is in the cyan family")
                self.assertGreater(found["gold"] / n, 0.0004, "incandescent gold: share of the picture")
                self.assertGreater(found["gold"] / lit, 0.02, "incandescent gold: share of the light")

    def test_the_nyxus_plum_is_there(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                n = float(im.width * im.height)
                found = colours(im)
                lit = float(found["lit"])
                self.assertGreater(found["plum"] / n, 0.005, "the look's wine: over half a percent of the whole picture")
                # T-0190: was 0.30 for the violet. The wine is held darker, so the faint ends of the tails fall under
                # the "lit" level and the white tips are in no family; measured 0.288 (4K) and 0.283 (1920).
                self.assertGreater(found["plum"] / lit, 0.20, "the look's wine: share of the light")
                # the purple in it IS the wine (red on top), not a violet
                self.assertGreater(found["plum"], 0.90 * found["purple"], "share of the purple family inside the plum band")
                # a splash, not a flood: the other colours keep their share of the light
                self.assertLess(found["plum"] / lit, 0.75)

    # ── two sizes ──────────────────────────────────────────────────────
    def test_the_two_sizes_are_one_picture(self):
        big, small = self.pixels(BIG), self.pixels(SMALL)
        self.assertEqual(big.width * small.height, big.height * small.width, "same shape")
        half = big.resize(small.size, Image.BOX)
        # compared after a 9 px box blur, so that what is compared is the picture and not each size's own stars
        d = ImageChops.difference(half.filter(ImageFilter.BoxBlur(4)), small.filter(ImageFilter.BoxBlur(4))).convert("L")
        h = d.histogram()
        n = float(small.width * small.height)
        self.assertLess(mean(h), SIZES_MEAN_MAX, "mean difference, levels of 255")
        self.assertLess(sum(h[12:]) / n, SIZES_FAR_MAX, "pixels that differ by 12 levels or more")


# Floors set from the pictures as committed, with room. Measured on them:
#                                         3840x2400        1920x1200
#   exactly 0,0,0, whole picture          88.26%           88.23%
#   brighter than mid grey                0.69%            0.78%
#   open sky exactly black (two blocks)   99.81% 99.78%    99.86% 99.73%
#   open sky channel means, levels        0.14 to 0.17     0.22 to 0.29     (R, G and B within 0.02 of each other)
#   largest gap between a star's channels 28               28               (the field's own slight dispersion)
#   disc centres in the two sky blocks    79 and 69        0 and 0
#   pixels above black in them            593 and 536      112 and 163
#   entropy of the light's brightness     6.255 bits       6.281 bits
#   share beside a hard step              0.43%            0.82%   (one scene at two sizes: the same hairline is a
#                                                                   larger share of the smaller picture's pixels)
#   calm (no step of 8 levels)            97.80%           96.52%
#   lit pixels (share of the picture)     3.38%            3.44%
#   of the lit: strongly saturated        69.8%            68.8%
#   of the lit: the theme's plum          54.1%            53.4%   (1.83% of the picture; 98% of all its purple)
#   of the lit: cyan family               8.5%             8.3%    (0.29% of the picture)
#   of the lit: gold family               6.1%             6.1%    (0.21% of the picture)
#   specks in the plum light              1.59%            4.94%   (with 10% grain added: 7.30% and 11.92%)
#   lost in halving (64 levels or more)   3642 pixels      0 for the small file enlarged to 4K
#   two sizes compared                    mean difference 0.15 of a level, largest 7, none of 12 or more
# After T-0190 (recoloured, 2026-12-24): lit 2.13% and 2.19% of the picture; of the lit: strongly saturated 44.8% and
# 44.0%, the wine 28.8% and 28.3% (0.61% and 0.62% of the picture; all of its purple family), cyan 0.0%, gold 9.6%
# and 9.4%. The rows above about colour are the picture as it was before that.
BLACK_FLOOR = 0.85
ENTROPY_FLOOR = 5.5
STEP_FLOOR = {BIG: 0.0030, SMALL: 0.0056}
SKY_GAP_MAX = 34
DISC_FLOOR = 35
FINE_FLOOR = 1500
SIZES_MEAN_MAX = 0.6
SIZES_FAR_MAX = 0.004
GRAIN_MAX = {BIG: 0.035, SMALL: 0.080}


if __name__ == "__main__":
    unittest.main(verbosity=2)
