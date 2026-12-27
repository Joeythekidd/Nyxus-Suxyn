#!/usr/bin/env python3
"""T-0053: the signature wallpaper, and the headliner shader its stars come from.

    python3 -m unittest tests/test_signature_wallpaper.py

  The picture   hypr/walls/nyxus-signature-4k.png (3840x2400) and hypr/walls/nyxus-signature-1920x1200.png:
                whole, undamaged 8-bit RGB PNGs with nothing in them but the picture (no text or metadata chunk);
                not blank; dark the way the desktop is dark (most of it near black, the colour the 2.0 look's
                plum and wine: red level with or ahead of blue, green far under both. T-0190, 2026-12-24, the
                owner: "no purple anywhere"; until then this asked for blue at or above red, which is the
                violet he wants gone, so that one check was turned round); the stars are in it (a few pixels of near white); the
                plum gradients pass through every level instead of stepping (the shell's own glass ground has 46
                colours and nothing between 0 and 9, which is what a still picture must not inherit); and the two
                sizes are one picture.
  The shader    quickshell/shaders/headliner.frag still hands HeadlinerSky.qml the block it reads (same members,
                same offsets); the five commissioned strata are the numbers they were; the point is still a step()
                where a point is one pixel, and the shipped field is one uniform away (uLook.w); the rounded cut is
                the smooth one (PRP-0021); and the two .qsb files in the tree are what shaders/build.sh makes from
                that source today, byte for byte.

Pillow reads the pixels. Without it the pixel checks SKIP and say so; the file-structure checks need nothing.
Without qsb (qt6-shadertools) the compiled checks SKIP and say so.
"""
import math
import pathlib
import re
import shutil
import struct
import subprocess
import tempfile
import unittest
import zlib

REPO = pathlib.Path(__file__).resolve().parents[1]
WALLS = REPO / "hypr" / "walls"
SHADERS = REPO / "quickshell" / "shaders"
PICTURES = {"nyxus-signature-4k.png": (3840, 2400), "nyxus-signature-1920x1200.png": (1920, 1200)}
LUMA = (0.2126, 0.7152, 0.0722)

try:
    from PIL import Image, ImageChops
except ImportError:                                   # the structure checks below still run
    Image = None

QSB = next((c for c in ("/usr/lib/qt6/bin/qsb", shutil.which("qsb6") or "", shutil.which("qsb") or "")
            if c and pathlib.Path(c).exists()), None)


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


class SignatureWallpaper(unittest.TestCase):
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
                    cls.im[name] = im.copy()

    def pixels(self, name):
        if Image is None:
            self.skipTest("Pillow is not installed: the pixels of %s were NOT checked" % name)
        self.assertIn(name, self.im, "%s is missing or did not decode" % name)
        return self.im[name]

    def test_files_are_whole_png_of_the_right_size(self):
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
                self.assertIn(colour, (2, 6), "RGB or RGBA (not a palette, not grey)")
                self.assertEqual((comp, filt, lace), (0, 0, 0), "plain deflate, not interlaced")
                # lossless and whole: the IDAT stream inflates to exactly height * (1 + width * channels) bytes
                z = zlib.decompressobj()
                got = sum(len(z.decompress(d)) for k, d in ch if k == "IDAT") + len(z.flush())
                self.assertEqual(got, h * (1 + w * (3 if colour == 2 else 4)))

    def test_nothing_in_the_file_but_the_picture(self):
        # No text, no EXIF, no time stamp, no colour profile with a maker's name: nowhere for a machine's or a
        # person's name to ride along. (A wallpaper made here must say nothing about where it was made.)
        for name in PICTURES:
            with self.subTest(name):
                kinds = {k for k, _ in png_chunks(WALLS / name)}
                self.assertLessEqual(kinds, {"IHDR", "IDAT", "IEND"}, "extra chunks: %s" % sorted(kinds - {"IHDR", "IDAT", "IEND"}))

    def test_not_blank_and_rich(self):
        for name in PICTURES:
            with self.subTest(name):
                im = self.pixels(name)
                self.assertIn(im.mode, ("RGB", "RGBA"))
                rgb = im.convert("RGB")
                lo, hi = zip(*rgb.getextrema())
                self.assertLessEqual(max(lo), 1, "true black is in the picture (the void between the stars)")
                self.assertGreaterEqual(min(hi), 250, "near white is in the picture (a star at full brightness)")
                h = rgb.convert("L").histogram()
                self.assertGreaterEqual(sum(1 for c in h if c), 200, "at least 200 of the 256 grey levels are used")
                self.assertGreaterEqual(entropy(h), 3.2, "entropy of the brightness histogram, bits")
                # colour, not a grey ramp: the three channels do not carry the same histogram
                r, g, b = (rgb.getchannel(c).histogram() for c in "RGB")
                self.assertGreater(sum(abs(x - y) for x, y in zip(r, g)), 0.30 * rgb.width * rgb.height)

    def test_dark_obsidian_and_plum(self):
        for name in PICTURES:
            with self.subTest(name):
                rgb = self.pixels(name).convert("RGB")
                n = rgb.width * rgb.height
                h = rgb.convert("L").histogram()
                mean = sum(i * c for i, c in enumerate(h)) / n
                self.assertGreater(mean, 0.020 * 255, "not a black frame")
                self.assertLess(mean, 0.110 * 255, "a dark picture: the mean brightness is under 11% of white")
                self.assertGreater(sum(h[:26]) / n, 0.70, "at least 70% of it is at or under 10% grey (obsidian)")
                self.assertLess(sum(h[128:]) / n, 0.02, "under 2% of it is brighter than mid grey (calm behind windows)")
                # the colour of what is not black is the plum and wine of shaders/plumkey.frag (T-0190): red level
                # with or ahead of blue, green far under both. Before T-0190 this asked for blue above red.
                sums = [sum(i * c for i, c in enumerate(rgb.getchannel(k).histogram())) for k in "RGB"]
                r, g, b = (s / n for s in sums)
                self.assertGreaterEqual(r, b * 1.00, "red is not under blue: no violet (mean R %.2f G %.2f B %.2f)" % (r, g, b))
                self.assertGreater(b, r * 0.50, "plum and wine, not red")
                self.assertLess(g, r * 0.55, "green is far under red: plum, never grey, never yellow")

    def test_the_stars_are_in_it(self):
        for name in PICTURES:
            with self.subTest(name):
                rgb = self.pixels(name).convert("RGB")
                h = rgb.convert("L").histogram()
                share = sum(h[200:]) / float(rgb.width * rgb.height)
                self.assertGreater(share, 0.00010, "points of near white: more than 0.010% of the pixels")
                self.assertLess(share, 0.02, "points, not fields, of white")

    def test_the_gradients_do_not_step(self):
        for name in PICTURES:
            with self.subTest(name):
                rgb = self.pixels(name).convert("RGB")
                n = rgb.width * rgb.height
                # every level of the dark range is really used, in red and in blue (the shell's ground jumps 0 -> 9)
                for k in "RB":
                    h = rgb.getchannel(k).histogram()
                    thin = [i for i in range(1, 41) if h[i] < 0.0005 * n]
                    self.assertEqual(thin, [], "%s: levels of the dark range that are (nearly) unused" % k)
                # and less flat shelf than a stepped copy has: among pixels that are not black, the share whose
                # right AND lower neighbours are the very same colour. Measured when this was written: the picture
                # 0.56 (4K) and 0.55 (1920); the same picture with its dither blurred away 0.84 and 0.76. This is the
                # weaker of the two checks (a slow gradient is mostly "same as its neighbour" even when dithered);
                # the level count above is the one that catches the shell ground's 0 -> 9 jump.
                a = rgb.crop((0, 0, rgb.width - 1, rgb.height - 1))
                right = ImageChops.difference(a, rgb.crop((1, 0, rgb.width, rgb.height - 1))).convert("L")
                down = ImageChops.difference(a, rgb.crop((0, 1, rgb.width - 1, rgb.height))).convert("L")
                moved = ImageChops.lighter(right, down).point(lambda v: 255 if v else 0)
                lit = a.convert("L").point(lambda v: 255 if v >= 4 else 0)
                lit_n = lit.histogram()[255]
                flat = ImageChops.multiply(lit, ImageChops.invert(moved)).histogram()[255]
                self.assertGreater(lit_n, 0.25 * n, "there is a gradient to judge")
                self.assertLess(flat / float(lit_n), 0.68, "share of lit pixels sitting on a flat shelf")

    def test_the_two_sizes_are_one_picture(self):
        big, small = self.pixels("nyxus-signature-4k.png").convert("RGB"), self.pixels("nyxus-signature-1920x1200.png").convert("RGB")
        self.assertEqual(big.width * small.height, big.height * small.width, "same shape")
        half = big.resize(small.size, Image.BOX)
        # compared after a 9 px box blur, so that what is compared is the picture and not each size's own stars
        from PIL import ImageFilter
        d = ImageChops.difference(half.filter(ImageFilter.BoxBlur(4)), small.filter(ImageFilter.BoxBlur(4))).convert("L")
        h = d.histogram()
        n = float(small.width * small.height)
        self.assertLess(sum(i * c for i, c in enumerate(h)) / n, 1.0, "mean difference, levels of 255")
        self.assertLess(sum(h[12:]) / n, 0.002, "pixels that differ by 12 levels or more")


class HeadlinerShader(unittest.TestCase):
    """quickshell/shaders/headliner.frag and its two compiled files"""

    @classmethod
    def setUpClass(cls):
        cls.raw = (SHADERS / "headliner.frag").read_text(encoding="utf-8")
        cls.code = "\n".join(re.sub(r"//.*$", "", l).rstrip() for l in cls.raw.split("\n"))
        cls.plain_qsb, cls.round_qsb = SHADERS / "headliner.frag.qsb", SHADERS / "headliner.round.frag.qsb"

    def dump(self, path):
        if not QSB:
            self.skipTest("qsb (qt6-shadertools) is not on this machine: the compiled shaders were NOT read")
        r = subprocess.run([QSB, "--dump", str(path)], capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr[-400:])
        return r.stdout

    def test_the_block_headlinersky_reads_is_unchanged(self):
        block = re.search(r"layout\(std140, binding = 0\) uniform buf \{(.*?)\n\};", self.code, re.S).group(1)
        members = re.findall(r"^\s*(mat4|float|vec4)\s+(\w+);", block, re.M)
        self.assertEqual(members, [("mat4", "qt_Matrix"), ("float", "qt_Opacity"), ("float", "uTime"), ("vec4", "uRes"),
                                   ("vec4", "uLook"), ("vec4", "uMask")])
        self.assertEqual(self.raw.count("PORTABLE BODY BELOW"), 1)
        qml = (REPO / "quickshell" / "HeadlinerSky.qml").read_text(encoding="utf-8")
        for need in ("property real uTime: 0", "property vector4d uRes: Qt.vector4d(width * _dpr, height * _dpr, 1.0, 0)",
                     "property vector4d uLook: Qt.vector4d(sky.twinkleDepth, sky.density,", "readonly property vector4d uMask:",
                     "readonly property var mask: sky.cornerMask", '"shaders/headliner.round.frag.qsb"', '"shaders/headliner.frag.qsb"'):
            self.assertIn(need, qml, "HeadlinerSky.qml no longer has: %s" % need)

    def test_the_commissioned_field_is_still_there(self):
        c = re.sub(r"\s+", " ", self.code)
        strata = [("0.986286, 0.164990", "s0", "0.42 * dens, 907.0", "0.74"), ("1.000000, 0.000000", "s1", "0.50 * dens, 3.0", "0.88"),
                  ("0.918313, 0.395856", "s2", "0.66 * dens, 61.0", "1.00"), ("0.611374, 0.791341", "s3", "0.82 * dens, 137.0", "1.16"),
                  ("0.325568, 0.945519", "s4", "0.90 * dens, 401.0", "1.34")]
        for rot, s, occ, size in strata:
            self.assertRegex(c, re.escape("v += lattice(fc, %s, 1.0 / %s, %s, %s, gauge, uTime, twd, %s, hard, " % (rot, s, s, occ, size)))
        self.assertIn("float s0 = 31.0 * scale, s1 = 47.0 * scale, s2 = 71.0 * scale; float s3 = 109.0 * scale, s4 = 157.0 * scale;", c)
        self.assertIn("const vec3 FIBRE = vec3(0.929412, 0.945098, 1.0);", c)
        # the point where a point is one pixel: the commissioned step() on the commissioned radius
        self.assertIn("if (hard > 0.5) { float r = d - 0.5; return step(dd, r * r); }", c)
        self.assertIn("float hit = pointHit(e, max(gauge * gaugeMul, 1.0), hard);", c)
        # the undo, and what it switches: hard points at every gauge, no dispersion, no far field
        self.assertIn("bool shipped = uLook.w >= 0.5;", c)
        self.assertIn("float hard = (shipped || gauge < 1.5) ? 1.0 : 0.0;", c)
        self.assertIn("float chroma = shipped ? 0.0 : 0.12;", c)
        self.assertRegex(c, r"if \(!shipped\) \{ float sd = 13\.0 \* scale, sk = 23\.0 \* scale;")
        self.assertEqual(len(re.findall(r"v \+= vec3\(farField\(", c)), 2)
        # green is the line the shader always returned; the void is still unpainted
        self.assertIn("vec3 light = vec3(bri * tw);", c)
        self.assertIn("vec3 v = vec3(0.0);", c)
        self.assertIn("vec3 col = FIBRE * min(v, 1.0) * clamp(uLook.z, 0.0, 2.0);", c)

    def test_no_glow_was_added_to_buy_any_of_it(self):
        # the owner's first property, by construction: no gaussian, no exp(), no pow(), no texture tap in the field
        plain = re.sub(r"#ifdef NYX_ROUND_MASK\n.*?#endif\n", "", self.code, flags=re.S)
        body = plain[plain.index("const vec3 FIBRE"):]
        for bad in ("exp(", "exp2(", "pow(", "texture(", "textureLod(", "dFdx(", "fwidth("):
            self.assertNotIn(bad, body, "%s in the field" % bad)

    def test_the_rounded_cut_is_the_smooth_one(self):
        blocks = re.findall(r"#ifdef NYX_ROUND_MASK\n(.*?)#endif", self.code, re.S)
        self.assertEqual(len(blocks), 3)
        self.assertEqual(blocks[2].strip(), "fragColor *= texture(mask, (qt_TexCoord0 - uMask.xy) * uMask.zw).a;")
        self.assertNotIn("step(", blocks[2])
        self.assertTrue(self.code.rstrip().endswith("#endif\n}"), "the cut is the last statement of main()")

    def test_compiled_files_are_fresh(self):
        if not QSB:
            self.skipTest("qsb (qt6-shadertools) is not on this machine: the compiled shaders were NOT rebuilt")
        self.assertTrue(self.plain_qsb.is_file() and self.round_qsb.is_file())
        build = (SHADERS / "build.sh").read_text(encoding="utf-8")
        self.assertIn('"$QSB" --glsl "300 es,330" -o "${src}.qsb" "${src}"', build)
        self.assertIn('"$QSB" --glsl "300 es,330" -D NYX_ROUND_MASK -o "${src%.frag}.round.frag.qsb" "${src}"', build)
        self.assertEqual(subprocess.run(["bash", "-n", str(SHADERS / "build.sh")], capture_output=True).returncode, 0)
        ver = subprocess.run([QSB, "--version"], capture_output=True, text=True).stdout.strip()
        with tempfile.TemporaryDirectory() as td:
            a, b = pathlib.Path(td) / "p.qsb", pathlib.Path(td) / "r.qsb"
            for out, extra in ((a, []), (b, ["-D", "NYX_ROUND_MASK"])):
                r = subprocess.run([QSB, "--glsl", "300 es,330"] + extra + ["-o", str(out), str(SHADERS / "headliner.frag")],
                                   capture_output=True, text=True, timeout=120, env={"LC_ALL": "C.UTF-8", "PATH": "/usr/bin:/bin"})
                self.assertEqual(r.returncode, 0, "headliner.frag does not compile: %s" % r.stderr[-600:])
                self.assertEqual(r.stderr.strip(), "", "qsb warned")
            same = a.read_bytes() == self.plain_qsb.read_bytes() and b.read_bytes() == self.round_qsb.read_bytes()
        if not same and " 6.12" not in ver:
            self.skipTest("rebuilt shaders differ from the tree under %s (the tree's were built with qsb 6.12): not compared byte for byte" % ver)
        self.assertTrue(same, "the .qsb files in the tree are not what this headliner.frag compiles to (%s): run shaders/build.sh" % ver)

    def test_compiled_files_carry_the_right_shader(self):
        plain, rnd = self.dump(self.plain_qsb), self.dump(self.round_qsb)
        for name, d in (("headliner.frag.qsb", plain), ("headliner.round.frag.qsb", rnd)):
            with self.subTest(name):
                self.assertIn("Stage: Fragment", d)
                self.assertIn("Has 3 shaders", d)
                for target in ("SPIR-V 100", "GLSL 300 es", "GLSL 330"):
                    self.assertIn(target, d)
                got = re.findall(r'"name": "(\w+)",\s*"offset": (\d+),\s*"size": (\d+)', d)
                want = [("qt_Matrix", "0", "64"), ("qt_Opacity", "64", "4"), ("uTime", "68", "4"), ("uRes", "80", "16"), ("uLook", "96", "16")]
                self.assertEqual(got[:5], want, "the std140 block HeadlinerSky.qml fills")
                # this ticket's field is what was compiled: the far field's two pitches, the undo, the dispersion
                for need in ("13.0", "23.0", "0.119999", "uLook.w >= 0.5"):
                    self.assertIn(need, d)
                self.assertNotIn("exp(", d)
        self.assertNotIn("sampler2D", plain, "the plain build samples nothing")
        self.assertNotIn("uMask", plain)
        self.assertIn(("uMask", "112", "16"), re.findall(r'"name": "(\w+)",\s*"offset": (\d+),\s*"size": (\d+)', rnd))
        cuts = [l.strip() for l in rnd.split("\n") if "fragColor *=" in l and "mask" in l]
        self.assertGreaterEqual(len(cuts), 2)
        for l in cuts:
            self.assertRegex(l, r"^fragColor \*= texture\(mask, .*\)\.w;$")
        self.assertNotIn("step(0.002", rnd)


if __name__ == "__main__":
    unittest.main(verbosity=2)
