#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0099: the sky's glass ground fades into the black without a step (PRP-0158 / PRP-0191), and the Living Paint's
glow and fog relief hold their size on a denser panel (PRP-0192).

Two changes, and what each part below proves about them:

  Headliner.qml + plumkey.frag   the ground's layer was 8-bit, so the lift turned the first step above black into
                                 red 7 / blue 9 with nothing in between. The layer is 16-bit now; the shader keeps the
                                 black area exactly where the 8-bit layer had it (everything under half a level of the
                                 layer), rises to the lift's own curve across the next half level, and dithers its
                                 one write.
  swirl_view.frag (both packs)   the bloom's mip levels, the micro-contrast tap, the sheen's slope and the fog's relief
                                 were counted in DYE TEXELS. Since T-0088 the dye grid grows with the panel, so on a
                                 4K one they came out at 0.6 of their tuned size. They are now measured against the
                                 tuned grid, worked out in the shader from the item's own shape. The pigment keeps the
                                 real texel.

  1. sources   the words: the one new QML line and where it is; plumkey's block, scale and lift are the ones they
               were; no fixed dye level is left in the view and the pigment's taps are untouched; the three packs keep
               the layout Qt binds (read back with `qsb --dump`), are their sources built, and
               scripts/build-shaders.sh --check agrees; qmllint has nothing to say about the line this ticket wrote.
  2. ground    plumkey's pack on the GPU: a slow slope from black uses every level 1 to 12 with no jump (and the same
               slope through an 8-bit layer and the same pack shows the old cliff, so the check can fail); what was
               black is black; an 8-bit source gives the picture it always gave; above one level the tone is the
               lift's own curve; alpha is not touched; nothing non-finite comes out of a poisoned layer.
  3. paint     both swirl_view packs on the GPU, beside the same source with this ticket's terms taken out again:
               on the tuned grid the two write the same picture on every path (to two float rounding steps, which is
               the driver ordering the same sums its own way; measured on the Radeon 780M: the plain pack bit for
               bit, the open pack within 1.8e-7); on a grid twice as fine a real field's picture is the tuned
               picture again, where the old arithmetic leaves it; at any growth (1.25, 1.5, the bar's own 5/3, 2, 3)
               every blur and every slope reads the footprint it was tuned with, shown with a dye whose mip chain is
               written by hand; the shader's own measure of the growth, compiled alone, against Swirl.qml's own
               `_dyeUp` run by node over real panels; nothing stays nothing and everything stays finite on a grown
               grid.

THE SCALE THIS FILE HOLDS THE GROUND TO (T-0190, T-0200, T-0194). This file was written against the velvet scale of
12-18 (blue over red at every stop) and failed when T-0190 (12-24) made the scale the 2.0 look's black, plum and wine:
its copy of the scale, `LADDER`, was the velvet text, and three checks followed the BLUE channel as the strongest one
(levels 1 to 12, the 8-bit cliff at 9, the slow slope), which is red in the 2.0 scale. T-0200 gave it the 2.0 text
and turned those checks to red. Since T-0194 the 2.0 scale is also held as COLOUR, on the GPU, from what the pack
writes (class Ground, the two checks named "2.0"): every stop is the stop the owner settled, at no brightness is
blue over red or green over blue, and under the wine stop nothing is brighter than the velvet stop it replaced. The
text check alone passes for any scale that is copied into both files.

A grid that grew by a factor that is not a power of two (the bar's 5/3) has a mip chain that does not line up with
the tuned one, level for level: a real field's two pictures cannot be equal pixel for pixel there, with or without
this ticket (measured: both about 10% apart in the mean, the new one nearer). So a real field is held to equality
only at the doubling, and the other growths are proven on the hand-written chain, which has no phase.

Parts 2 and 3 need python-opengl with numpy and a render node (and node for one check). Without them they are
SKIPPED and say so; a skip is not a pass.

NOT checked here: what reaches the eye on a real 4K panel, and the real Headliner.qml on a layer-shell surface (the
sealed compositor cannot show one). The ground was rendered sealed, before and after, from a copy of the item in a
plain window; those counts are in the ticket's submit note, not in this file.

Run:  python3 quickshell/tests/test_fable_4k_sky_final.py        (it writes no bytecode, however it is started)
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

# However this file is started, it leaves no bytecode beside the tests (tests/test_repo_clean.py counts a __pycache__).
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import test_fable_swirls_4k as base             # noqa: E402 (the off-screen GL bench and the pack reader live there)
import test_fable_4k_swirl_engine as engine     # noqa: E402 (Swirl.qml's own functions, run by node)

QS = os.path.normpath(os.path.join(HERE, ".."))
REPO = os.path.normpath(os.path.join(QS, ".."))
SHADERS = os.path.join(QS, "shaders")
QSB = base.QSB
HAVE_QSB = os.path.isfile(QSB) and os.access(QSB, os.X_OK)
TARGETS = ["SPIR-V 100 [Standard]", "GLSL 300 es [Standard]", "GLSL 330 [Standard]"]
PACKS = (("plumkey.frag", "plumkey.frag.qsb", ()),
         ("swirl_view.frag", "swirl_view.frag.qsb", ()),
         ("swirl_view.frag", "swirl_view.open.frag.qsb", ("-D", "NYX_OPEN_TOP")))

# plumkey's block as `qsb --dump` read it from the pack BEFORE this ticket (ship 8ffa5bed). The two swirl_view packs
# are held against test_fable_swirls_4k.ABI, which was read the same way before T-0086.
PLUM_ABI = {"block": "buf binding=0 set=0 size=72",
            "members": "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 lift:float@68+4",
            "samplers": "source:sampler2D@1"}

# The plum scale: every stop and every threshold, as T-0099 left them in everything but the colours.
# T-0190 (12-24): the scale of the 2.0 look, plum and wine with red level with or ahead of blue. The strongest channel
# is red now, so the checks below that follow the strongest channel read red.
LADDER = """    if      (l < 0.031) p = mix(vec3(0.0),        hx(6,2,5),      l / 0.031);
    else if (l < 0.078) p = mix(hx(6,2,5),        hx(15,6,13),    (l - 0.031) / 0.047);
    else if (l < 0.122) p = mix(hx(15,6,13),      hx(23,8,19),    (l - 0.078) / 0.044);
    else if (l < 0.133) p = mix(hx(23,8,19),      hx(26,9,21),    (l - 0.122) / 0.011);
    else if (l < 0.153) p = mix(hx(26,9,21),      hx(29,10,24),    (l - 0.133) / 0.020);
    else if (l < 0.176) p = mix(hx(29,10,24),      hx(34,10,27),    (l - 0.153) / 0.023);
    else if (l < 0.361) p = mix(hx(34,10,27),      hx(70,16,46),   (l - 0.176) / 0.185);
    else if (l < 0.569) p = mix(hx(70,16,46),     hx(112,24,72), (l - 0.361) / 0.208);
    else if (l < 0.80)  p = mix(hx(112,24,72),   hx(202,122,160),(l - 0.569) / 0.231);
    else                p = mix(hx(202,122,160),  vec3(1.0),      (l - 0.80) / 0.20);"""


# The same scale as numbers: (where on the brightness axis, red, green, blue), read out of LADDER itself so the two
# cannot drift apart. The first row is black at 0, the last is white at 1.
def stops(ladder):
    rows = [(0.0, 0.0, 0.0, 0.0)]
    for m in re.finditer(r"\(l < ([0-9.]+)\)\s+p = mix\([^,]+(?:\([^)]*\))?,\s*hx\((\d+),(\d+),(\d+)\)", ladder):
        rows.append((float(m.group(1)),) + tuple(float(m.group(k)) for k in (2, 3, 4)))
    return rows + [(1.0, 255.0, 255.0, 255.0)]


STOPS = stops(LADDER)
# the velvet scale T-0190 replaced (ship 8ffa5bed), for the "black leads" check: no 2.0 stop is brighter than its own
VELVET = [(6, 0, 8), (16, 1, 20), (25, 1, 31), (28, 1, 34), (33, 1, 39), (37, 7, 45), (76, 12, 92), (123, 36, 145)]


def read(*parts):
    with open(os.path.join(QS, *parts), encoding="utf-8") as f:
        return f.read()


def before(text):
    """swirl_view.frag with this ticket's terms taken out again: every level and offset the number it was."""
    s = re.sub(r" \+ gLod\b", "", text)
    s = re.sub(r"\((\d+\.\d+) \* gGrow\)", r"\1", s)
    s = s.replace(", gLod).rgb", ").rgb")
    s = re.sub(r"(?m)^    gGrow = [^\n]+\n    gLod = [^\n]+\n", "", s)
    return s


# ── 1. sources ───────────────────────────────────────────────────────────────────────────────────────────────────────
class Sources(unittest.TestCase):
    """1. The words in the three files, and the three packs."""

    @classmethod
    def setUpClass(cls):
        cls.head_raw = read("Headliner.qml")
        cls.head = engine.qml(cls.head_raw)
        cls.plum = base.code(read("shaders", "plumkey.frag"))
        cls.view_raw = read("shaders", "swirl_view.frag")
        cls.view = base.code(cls.view_raw)

    def test_the_ground_layer_is_16_bit_and_nothing_else_moved(self):
        m = re.search(r"id: skyGlassGround\b(.*?)layer\.effect: ShaderEffect \{(.*?)\}", self.head, flags=re.S)
        self.assertIsNotNone(m, "Headliner.qml has no skyGlassGround with a layer effect")
        layer, effect = m.group(1), m.group(2)
        self.assertRegex(layer, r"layer\.format:\s*ShaderEffectSource\.RGBA16F\b")
        self.assertRegex(layer, r"layer\.enabled:\s*root\.skyGlass\b")
        self.assertRegex(layer, r"layer\.smooth:\s*true\b")
        self.assertIn('Qt.resolvedUrl("shaders/plumkey.frag.qsb")', effect)
        self.assertIn('property real lift: SettingsStore.numberValue("sky_glass_lift", 1.8)', effect)
        self.assertEqual(len(re.findall(r"layer\.format", self.head)), 1, "one layer changed: the stars and the picture layers are as they were")

    def test_plumkey_keeps_its_block_its_scale_and_its_lift(self):
        raw = read("shaders", "plumkey.frag")
        self.assertIn("layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lift; };", raw)
        self.assertIn("layout(binding = 1) uniform sampler2D source;", raw)
        self.assertEqual(len(re.findall(r"\buniform\b", self.plum)), 2, "one block and one sampler, as before")
        self.assertIn(LADDER, raw, "the plum scale is the scale it was, stop for stop")
        self.assertIn("float l = max(rgb.r, max(rgb.g, rgb.b)) * 0.6 + dot(rgb, vec3(0.2126, 0.7152, 0.0722)) * 0.4;", raw)
        self.assertIn("l = pow(clamp(l, 0.0, 1.0), 1.0 / max(lift, 0.2));", raw)

    def test_plumkey_keeps_the_black_and_dithers_its_one_exit(self):
        c = self.plum
        self.assertRegex(c, r"float toe = smoothstep\(0\.5 / 255\.0, 1\.0 / 255\.0, max\(c\.r, max\(c\.g, c\.b\)\)\);",
                         "black under half a level of the layer, the lift's own curve from one whole level up")
        self.assertRegex(c, r"vec4 o = vec4\(p \* \(c\.a \* toe\), c\.a\) \* qt_Opacity;")
        writes = [w.strip() for w in re.findall(r"fragColor\s*=\s*([^;]+);", c)]
        self.assertEqual(writes, ["vec4(ditherTri(o.rgb), o.a)"], "one exit, dithered after the opacity, alpha untouched")
        self.assertRegex(c, r"ign\(gl_FragCoord\.xy\)", "fixed to the screen pixel: it cannot crawl")
        self.assertRegex(c, r"sign\(u\) \* \(1\.0 - sqrt\(1\.0 - abs\(u\)\)\)", "triangular")
        self.assertRegex(c, r"min\(vec3\(1\.0\), min\(pm, 1\.0 - pm\) \* 255\.0\)", "never larger than the light it is added to")
        self.assertRegex(c, r"if \(any\(isnan\(c\)\) \|\| any\(isinf\(c\)\)\) c = vec4\(0\.0\);")
        self.assertRegex(c, r"c = clamp\(c, 0\.0, 1\.0\);", "what an 8-bit layer could not hold is put back first")
        view_noise = re.search(r"float ign\(vec2 p\) \{.*?\n\}", self.view, flags=re.S).group(0)
        self.assertIn(re.sub(r"\s+", " ", view_noise), re.sub(r"\s+", " ", c), "the paint's own noise function, not a second one")

    def test_the_view_lifts_every_fixed_dye_level_and_keeps_the_pigment(self):
        c = self.view
        taps = re.findall(r"textureLod\(dye, [^;]*?, ([^,()]*(?:\([^()]*\)[^,()]*)*)\)\.rgb", c)
        self.assertGreaterEqual(len(taps), 40)
        left = sorted(set(t.strip() for t in taps if "gLod" not in t))
        self.assertEqual(left, ["0.0", "20.0"], "only the full-size rebuild (level 0) and the whole-field mean (level 20) are not lifted")
        for n in ("3.0", "1.25", "13.0"):
            self.assertIn("size.zw * (%s * gGrow);" % n, c, "the fog's slope offset of %s texels is a tuned distance" % n)
        self.assertNotRegex(c, r"size\.zw \* \d", "no offset is a bare count of texels any more")
        self.assertIn("size.z * (1.5 * gGrow)", c)
        self.assertIn("size.w * (1.5 * gGrow)", c)
        # the measure is set once, before anything reads the dye, and never in the reference-exact mode
        self.assertRegex(c, r"gGrow = base\.w > 0\.5 \? 1\.0 : dyeGrow\(\);\s*gLod = gGrow > 1\.0 \? log2\(gGrow\) : 0\.0;")
        self.assertLess(c.index("gGrow = base.w > 0.5"), c.index("vec3 raw = texture(dye, uv).rgb;"))
        self.assertRegex(c, r"return g > 1\.01 \? min\(g, 4\.0\) : 1\.0;", "1 on the tuned grid and under it; a number that is not one answers 1")
        self.assertRegex(c, r"if \(!\(size\.x > 0\.0\) \|\| !\(tankPx > 0\.0\) \|\| !\(size\.z > 0\.0\) \|\| !\(size\.w > 0\.0\)\) return 1\.0;")
        # the pigment keeps the real texel
        self.assertIn("vec3 raw = texture(dye, uv).rgb;", c)
        self.assertIn("vec3 raw = texture(dye, uv, bias).rgb;", c)
        self.assertIn("vec2 tx = max(size.zw, vec2(1e-6));", c)
        self.assertIn("vec2 perPx = fwidth(uv) / max(size.zw, vec2(1e-6));", c)
        crisp = re.search(r"vec3 dyeCrisp\(vec2 uv\) \{.*?\n\}", c, flags=re.S).group(0)
        self.assertNotIn("gGrow", crisp)
        self.assertNotIn("gLod", crisp)

    def test_taking_the_terms_out_again_leaves_no_trace_of_them(self):
        old = base.code(before(self.view_raw))
        body = old[old.index("void main()"):]
        self.assertNotIn("gLod", body)
        self.assertNotIn("gGrow", body)
        fog = old[old.index("float dyeGrow()") + 10:old.index("void main()")]
        fog = fog[fog.index("\n}\n"):]
        self.assertNotIn("gLod", fog)
        self.assertNotIn("gGrow", fog)

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_the_three_packs_keep_the_layout_qt_binds(self):
        for _frag, pack, _defines in PACKS:
            with self.subTest(pack=pack):
                got = base.reflect(os.path.join(SHADERS, pack))
                want = PLUM_ABI if pack.startswith("plumkey") else base.ABI[pack]
                self.assertEqual(got["targets"], TARGETS)
                self.assertEqual(got["blocks"], 1)
                for key in ("block", "members", "samplers"):
                    self.assertEqual(got[key], want[key], "%s: %s" % (pack, key))
                self.assertEqual(got["inputs"], ["qt_TexCoord0:vec2@0"])
                self.assertEqual(got["outputs"], ["fragColor:vec4@0"])

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_the_three_packs_are_these_sources_built(self):
        with tempfile.TemporaryDirectory(prefix="t0099-") as d:
            for frag, pack, defines in PACKS:
                with self.subTest(pack=pack):
                    out = os.path.join(d, pack)
                    run = base.bake(frag, defines, out)
                    self.assertEqual(run.returncode, 0, run.stderr[-2000:])
                    with open(out, "rb") as a, open(os.path.join(SHADERS, pack), "rb") as b:
                        self.assertEqual(a.read(), b.read(), "%s in the tree is not %s built" % (pack, frag))

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_build_shaders_check_is_clean(self):
        script = os.path.join(REPO, "scripts", "build-shaders.sh")
        if not os.path.isfile(script):
            self.skipTest("SKIPPED, not passed: no scripts/build-shaders.sh beside this tree")
        run = subprocess.run(["bash", script, "--check"], capture_output=True, text=True, timeout=600)
        self.assertEqual(run.returncode, 0, "build-shaders.sh --check:\n%s%s" % (run.stdout[-3000:], run.stderr[-2000:]))

    def test_qmllint_has_nothing_to_say_about_the_new_line(self):
        lint = shutil.which("qmllint") or "/usr/lib/qt6/bin/qmllint"
        if not (os.path.isfile(lint) and os.access(lint, os.X_OK)):
            self.skipTest("SKIPPED, not passed: qmllint (Qt 6) is not installed")
        run = subprocess.run([lint, os.path.join(QS, "Headliner.qml")], capture_output=True, text=True, timeout=300)
        out = run.stdout + run.stderr
        self.assertNotRegex(out, r"(?m)^Error", "Headliner.qml does not parse:\n" + out[-2000:])
        mine = {i + 1 for i, text in enumerate(self.head.split("\n")) if "layer.format" in text}
        self.assertEqual(len(mine), 1)
        hit = sorted(int(n) for n in re.findall(r"Headliner\.qml:(\d+):\d+", out) if int(n) in mine)
        self.assertEqual(hit, [], "qmllint reports the line this ticket wrote:\n" + out[-2000:])


class Gpu(unittest.TestCase):
    """The off-screen bench of test_fable_swirls_4k.py, shared by parts 2 and 3."""

    @classmethod
    def setUpClass(cls):
        if not HAVE_QSB:
            raise unittest.SkipTest("qsb (qt6-shadertools) is not installed")
        GL, np, name = base.gpu()
        if GL is None:
            raise unittest.SkipTest("SKIPPED, not passed: " + name)
        cls.GL, cls.np, cls.bench, cls.renderer = GL, np, base.Bench(GL, np), name
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0099-gpu-")
        sys.stderr.write("[the GPU checks run on: %s] " % name)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()


# ── 2. the ground ────────────────────────────────────────────────────────────────────────────────────────────────────
class Ground(Gpu):
    """2. plumkey.frag.qsb: what the sky's glass ground writes."""

    PACK = "plumkey.frag.qsb"
    W, H = 1024, 96

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        # the same shader with this ticket's toe and dither taken out: the curve the lift always was
        text = read("shaders", "plumkey.frag")
        old = text.replace("p * (c.a * toe)", "p * c.a").replace("vec4(ditherTri(o.rgb), o.a)", "o")
        assert old != text and "toe)" not in old.split("void main()")[1].replace("float toe", "")
        src = os.path.join(cls.tmp.name, "plumkey_before.frag")
        with open(src, "w", encoding="utf-8") as f:
            f.write(old)
        cls.OLD = os.path.join(cls.tmp.name, "plumkey_before.frag.qsb")
        subprocess.run([QSB, "--glsl", base.TARGETS, "-o", cls.OLD, src], check=True, capture_output=True)

    def slope(self, top, eight_bit_layer=False):
        """The glass near black as the layer holds it: red and blue rising together from nothing to `top` levels."""
        np = self.np
        x = np.linspace(0.0, top, self.W, dtype=np.float32)
        if eight_bit_layer:
            x = np.round(x)
        d = np.zeros((self.H, self.W, 4), np.float32)
        d[..., 0] = d[..., 2] = (x / 255.0)[None, :]
        d[..., 3] = 1.0
        return d

    def draw(self, layer, pack=None, eight=True, lift=1.8, opacity=1.0):
        tex = self.bench.texture(layer)
        return self.bench.draw(pack or self.PACK, layer.shape[1], layer.shape[0], {"qt_Opacity": opacity, "lift": lift},
                               {"source": tex}, eight_bit=eight)

    def test_every_level_from_black_is_used_and_nothing_jumps(self):
        np = self.np
        out = self.draw(self.slope(3.0))
        for ch, name, top in ((0, "red", 12), (2, "blue", 9)):
            used = set(np.unique(out[..., ch]).astype(int).tolist())
            self.assertEqual(sorted(set(range(0, top + 1)) - used), [], "%s: a level between black and %d is never written" % (name, top))
            col = out[..., ch].mean(axis=0)                      # the dither is zero-mean down a column
            self.assertLess(float(np.abs(np.diff(col)).max()), 1.0, "%s: no column steps a whole level from its neighbour" % name)
            self.assertEqual(float(col[0]), 0.0)
        # and the fault it replaces, so this check can fail: the same slope through an 8-bit layer, the lift as it was
        was = self.draw(self.slope(3.0, eight_bit_layer=True), pack=self.OLD)
        red = set(np.unique(was[..., 0]).astype(int).tolist())
        self.assertEqual(sorted(red & set(range(1, 7))), [], "the old cliff: black, then nothing until red 7")
        self.assertIn(0, red)
        self.assertGreaterEqual(min(red - {0}), 7)

    def grey(self, levels):
        """An opaque grey layer, one column a brightness: for a grey the shader's own brightness IS the grey."""
        np = self.np
        l = np.asarray(levels, np.float32)
        d = np.zeros((self.H, l.size, 4), np.float32)
        d[..., 0] = d[..., 1] = d[..., 2] = l[None, :]
        d[..., 3] = 1.0
        return d

    def test_the_stops_written_are_the_2_0_scale(self):
        np = self.np
        self.assertEqual(len(STOPS), 11, "black, the nine stops of the scale, white")
        self.assertEqual(STOPS[1][1:], (6.0, 2.0, 5.0))
        self.assertEqual(STOPS[8][1:], (112.0, 24.0, 72.0), "the wine, where the velvet scale had #7b2491")
        self.assertEqual(STOPS[9][1:], (202.0, 122.0, 160.0))
        at = [st[0] for st in STOPS[1:-1]]
        # lift 1: the brightness axis as measured. Each column's mean is free of the one level of dither.
        out = self.draw(self.grey(at), eight=False, lift=1.0)[..., :3].mean(axis=0) * 255.0
        for (where, r, g, b), got in zip(STOPS[1:-1], out):
            with self.subTest(stop=(r, g, b), at=where):
                self.assertLess(float(np.abs(got - np.array([r, g, b])).max()), 0.75,
                                "at %.3f the ground is %s, the scale says %s" % (where, np.round(got, 1).tolist(), (r, g, b)))
        # and the shipped lift (1.8) only moves WHERE on the axis a layer lands, not the colours: the same stops
        out = self.draw(self.grey([w ** 1.8 for w in at]), eight=False, lift=1.8)[..., :3].mean(axis=0) * 255.0
        checked = 0
        for (where, r, g, b), got in zip(STOPS[1:-1], out):
            with self.subTest(stop=(r, g, b), lifted=True):
                if where ** 1.8 < 1.0 / 255.0:
                    # under one level of the layer the toe holds the ground black (test_what_was_black_is_black):
                    # the first stop is reached only by a layer finer than 8 bits
                    self.assertEqual(float(got.max()), 0.0)
                    continue
                self.assertLess(float(np.abs(got - np.array([r, g, b])).max()), 1.5)
                checked += 1
        self.assertEqual(checked, 8)

    def test_the_whole_scale_is_black_plum_and_wine_2_0(self):
        np = self.np
        x = np.linspace(1.0 / 255.0, 1.0, self.W, dtype=np.float32)
        for lift in (1.0, 1.8):
            with self.subTest(lift=lift):
                out = self.draw(self.grey(x), eight=False, lift=lift)[..., :3].mean(axis=0) * 255.0
                r, g, b = out[:, 0], out[:, 1], out[:, 2]
                self.assertGreaterEqual(float((r - b).min()), -0.3, "no purple: blue is never over red (the velvet scale's fault)")
                self.assertGreaterEqual(float((b - g).min()), -0.3, "no green or teal: green is never over blue")
                self.assertGreater(float((np.diff(r) >= -0.3).mean()), 0.999, "and it only gets lighter")
                wine = x ** (1.0 / lift) <= 0.569
                self.assertLessEqual(float(out[wine].max()), 112.0 + 0.5, "up to the wine stop red leads and stops at 112")
                dark = x ** (1.0 / lift) <= 0.176
                self.assertLessEqual(float(out[dark].max()), 34.0 + 0.5, "the glass body's part of the scale stays under 34: black leads")
                self.assertGreater(float((r - g)[wine & (x > 0.05)].min()), 3.0, "it is a colour, not a grey")
        for (_, r, g, b), (vr, vg, vb) in zip(STOPS[1:9], VELVET):
            self.assertLessEqual(max(r, g, b), max(vr, vg, vb), "no 2.0 stop is brighter than the velvet stop it replaced")
            self.assertGreaterEqual(r, b, "red level with or ahead of blue at every stop")
            self.assertGreater(vb, vr, "(and the velvet stops had blue ahead, so this check can fail)")
        # the same check DOES fail on a velvet stop: blue over red by more than the margin
        self.assertLess(min(vr - vb for vr, _, vb in VELVET), -0.3)

    def test_what_was_black_is_black(self):
        np = self.np
        self.assertEqual(float(self.draw(np.zeros((16, 16, 4), np.float32)).max()), 0.0, "nothing in, nothing out")
        d = self.slope(0.4999)                                   # everything an 8-bit layer rounded to nothing
        d[..., 1] = d[..., 0] * 0.9
        for opacity in (1.0, 0.4):
            out = self.draw(d, opacity=opacity)
            self.assertEqual(float(out[..., :3].max()), 0.0, "under half a level of the layer the ground is exactly black")
        self.assertGreater(float(self.draw(d, pack=self.OLD).max()), 0.0, "(without the toe this area is lit, so the check can fail)")

    def test_an_8_bit_source_gives_the_picture_it_always_gave(self):
        np = self.np
        rng = np.random.default_rng(99)
        d = np.zeros((64, 256, 4), np.float32)
        lv = np.round(rng.random((64, 256)) ** 3 * 255.0)
        d[..., 0], d[..., 1], d[..., 2] = lv / 255.0, np.round(lv * 0.2) / 255.0, np.minimum(np.round(lv * 1.2), 255.0) / 255.0
        d[..., 3] = 1.0
        d[:8] = 0.0
        new, old = self.draw(d, eight=False) * 255.0, self.draw(d, pack=self.OLD, eight=False) * 255.0
        self.assertTrue(np.isfinite(new).all())
        self.assertLessEqual(float(np.abs(new - old).max()), 1.0 + 1e-3, "no pixel leaves the old picture by more than its one level of dither")
        self.assertLess(abs(float((new - old)[..., :3].mean())), 0.02, "and on average by nothing")
        self.assertTrue((new[old[..., :3].max(axis=2) == 0.0][:, :3] == 0.0).all(), "its black is the old black")
        self.assertTrue((new[..., 3] == old[..., 3]).all(), "alpha is not touched")

    def test_above_one_level_the_tone_is_the_lifts_own_curve(self):
        np = self.np
        x = np.linspace(1.0 / 255.0, 1.0, self.W, dtype=np.float32)
        d = np.zeros((self.H, self.W, 4), np.float32)
        d[..., 0], d[..., 1], d[..., 2], d[..., 3] = x[None, :], (x * 0.3)[None, :], x[None, :], 1.0
        for lift in (1.0, 1.8, 2.6):
            with self.subTest(lift=lift):
                new, old = self.draw(d, eight=False, lift=lift) * 255.0, self.draw(d, pack=self.OLD, eight=False, lift=lift) * 255.0
                self.assertLessEqual(float(np.abs(new - old).max()), 1.0 + 1e-3)
                self.assertLess(float(np.abs((new - old)[..., :3].mean(axis=0)).max()), 0.35, "column means follow the curve")
                self.assertLess(abs(float((new - old)[..., :3].mean())), 0.02)

    def test_a_slow_slope_is_written_without_steps(self):
        np = self.np
        x = np.linspace(40.0, 43.0, self.W, dtype=np.float32) / 255.0
        d = np.zeros((self.H, self.W, 4), np.float32)
        d[..., 0], d[..., 2], d[..., 3] = x[None, :], x[None, :], 1.0
        eight, exact = self.draw(d), self.draw(d, pack=self.OLD, eight=False) * 255.0
        truth = exact[..., 0].mean(axis=0)
        self.assertGreater(float(truth.max() - truth.min()), 1.5, "the slope under test crosses levels")
        self.assertGreater(float(np.abs(np.round(truth) - truth).max()), 0.3, "without dither it would land in steps")
        self.assertLess(float(np.abs(eight[..., 0].mean(axis=0) - truth).max()), 0.25, "the mean of what is written follows the slope")

    def test_alpha_and_opacity_are_carried_as_before(self):
        np = self.np
        d = self.slope(200.0)
        d[..., :3] = d[..., :3] * 0.5 + 2.0 / 255.0              # half-covered glass, all of it above the toe
        d[..., 1] = 0.0
        d[..., 3] = 0.5
        for opacity in (1.0, 0.4):
            new = self.draw(d, eight=False, opacity=opacity)
            old = self.draw(d, pack=self.OLD, eight=False, opacity=opacity)
            self.assertTrue((new[..., 3] == old[..., 3]).all())
            self.assertLessEqual(float(np.abs(new - old).max()) * 255.0, 1.0 + 1e-3)

    def test_a_poisoned_layer_writes_only_numbers(self):
        np = self.np
        d = np.random.default_rng(5).random((32, 64, 4), dtype=np.float32)
        d[0:4, 0:8] = np.nan
        d[4:8, 0:8] = np.inf
        d[8:12, 0:8] = -3.0
        d[12:16, 0:8] = 40.0
        d[16:20, 0:8, 3] = 0.0
        for lift in (1.8, 0.0):
            out = self.draw(d, eight=False, lift=lift)
            self.assertEqual(int((~np.isfinite(out)).sum()), 0)
            self.assertGreaterEqual(float(out.min()), 0.0)
            self.assertLessEqual(float(out.max()), 1.0)


# ── 3. the paint ─────────────────────────────────────────────────────────────────────────────────────────────────────
class Paint(Gpu):
    """3. swirl_view.frag.qsb and swirl_view.open.frag.qsb: the glow and the relief against the tuned grid."""

    ITEM = (640.0, 160.0)                                        # a shape of 4 to 1: its tuned grid is 896 x 224
    TUNED = (896, 224)

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        src = os.path.join(cls.tmp.name, "swirl_view_before.frag")
        with open(src, "w", encoding="utf-8") as f:
            f.write(before(read("shaders", "swirl_view.frag")))
        cls.OLD = {}
        for open_top in (False, True):
            out = os.path.join(cls.tmp.name, "before%s.qsb" % (".open" if open_top else ""))
            subprocess.run([QSB, "--glsl", base.TARGETS, *(("-D", "NYX_OPEN_TOP") if open_top else ()), "-o", out, src],
                           check=True, capture_output=True)
            cls.OLD[open_top] = out

    def pack(self, open_top):
        return "swirl_view%s.frag.qsb" % (".open" if open_top else "")

    def ribbon(self, w, h):
        """One soft ribbon along the item, the SAME field whatever grid holds it (it is given in UV, not in texels)."""
        np = self.np
        u = (np.arange(w, dtype=np.float32) + 0.5) / w
        v = (np.arange(h, dtype=np.float32) + 0.5) / h
        s = 3.0 / 224.0
        f = 0.9 * np.exp(-((v[:, None] - 0.5) / s) ** 2) * (0.75 + 0.25 * np.sin(2.0 * np.pi * 3.0 * u[None, :]))
        d = np.zeros((h, w, 4), np.float32)
        d[..., 0], d[..., 1], d[..., 2], d[..., 3] = f, f * 0.8, f * 0.9, 1.0
        return d

    def uniforms(self, open_top, grid, item=None, **over):
        item = item or self.ITEM
        # EVERY member of the block, each draw: a GL program keeps what an earlier draw set, and two programs that
        # are compared must not differ by what was drawn with them before
        u = {}
        for m in base.ABI[self.pack(open_top)]["members"].split():
            name, kind = m.split("@")[0].split(":")
            if kind != "mat4":
                u[name] = 0.0 if kind == "float" else (0.0, 0.0, 0.0, 0.0)
        u.update({"qt_Opacity": 1.0, "time": 12.0, "cornerRadius": 0.0,
                  "size": (item[0], item[1], 1.0 / grid[0], 1.0 / grid[1]),
                  "look": (1.0, 1.0, 1.0, 0.0), "base": (0, 0, 0, 0)})
        if open_top:
            u["tank"] = (1.0, 0.0, item[1], 0.0)
        u.update(over)
        return u

    PATHS = {"paint": {},
             "paint, sheen": {"look": (4.0, 0.4, 1.1, 0.8)},
             "reference": {"base": (0.02, 0.01, 0.03, 1.0), "look": (1.0, 1.0, 1.0, 0.5)},
             "shadow glow": {"shadow": (8.0, 0.8, 1.6, 0.5), "contourTint": (0.5, 0.2, 0.6, 0.5)},
             "liquid": {"liquid": (1.0, 1.4, 0.5, 0.9), "liquidPool": (0.3, 0.2, 0.4, 0.6)},
             "liquid, bent": {"liquid": (1.0, 1.4, 0.5, 0.9), "liquidPool": (0.3, 0.2, 0.4, 0.6), "refractCfg": (1.0, 6.0, 0.5, 0.2)}}
    # the fog with its relief, its billows, its veil and its self-shadow all on (each reads the dye's soft levels)
    FOG = {"fogA": (1.0, 0.5, 0.4, 60.0), "fogB": (2.0, 0.5, 0.5, 0.5), "fogKey": (0.6, 0.5, 0.7, 1.0),
           "fogAmb": (0.1, 0.05, 0.12, 1.0), "fogC": (0.2, 0.5, 0.5, 0.5), "fogD": (1.0, 0.5, 0.3, 0.2),
           "fogLight": (0.4, -0.5, 0.75, 1.0), "fogE": (0.0, 0.0, 0.6, 0.0), "simTx": (1.0 / 384.0, 1.0 / 96.0, 0.0, 0.5)}

    def paths(self, open_top):
        p = dict(self.PATHS)
        if open_top:
            p["open top"] = {"tank": (1.4, 0.4, self.ITEM[1] / 1.4, 1.0), "fogA": (0.0, 0.5, 0.4, 60.0), "fogB": (2.0, 0, 0, 0)}
            p["fog"] = dict(self.FOG)
        return p

    def test_on_the_tuned_grid_it_is_the_picture_it_was(self):
        np, b = self.np, self.bench
        rng = np.random.default_rng(7)
        bg = b.texture(rng.random((32, 32, 4), dtype=np.float32), smooth=True)
        same, drawn, worst = 0, 0, 0.0
        # the tuned grid itself, and a lower tier's coarser one (medium: 160 on the short side)
        for grid in (self.TUNED, (640, 160)):
            field = self.ribbon(*grid) + (rng.random((grid[1], grid[0], 4), dtype=np.float32) ** 3) * 0.3
            dye = b.texture(field, mips=True)
            tex = {"dye": dye, "bg": bg, "vel": dye, "inlay": bg, "calm": bg, "puff": bg}
            for open_top in (False, True):
                for name, extra in self.paths(open_top).items():
                    with self.subTest(grid=grid, pack=self.pack(open_top), path=name):
                        u = self.uniforms(open_top, grid, **extra)
                        if name == "open top":                   # an item with headroom: its tank is what was fitted
                            u["size"] = (self.ITEM[0], self.ITEM[1], 1.0 / grid[0], 1.0 / round(grid[1] * 1.4))
                        new = b.draw(self.pack(open_top), 640, 160, u, tex)
                        old = b.draw(self.OLD[open_top], 640, 160, u, tex)
                        self.assertTrue(np.isfinite(new).all())
                        worst = max(worst, float(np.abs(new - old).max()))
                        # two float rounding steps (2.4e-7 of full, 1/16000 of an 8-bit level): the same sums,
                        # ordered by the driver's compiler. Anything this ticket's terms did would be far above it.
                        self.assertLessEqual(float(np.abs(new - old).max()), 2.4e-7)
                        same += int(np.array_equal(new, old))
                        drawn += 1
        sys.stderr.write("[tuned grid: %d of %d draws bit for bit, the rest within %.3g] " % (same, drawn, worst))
        self.assertGreaterEqual(same, drawn // 2, "most paths are the same picture to the bit")

    def blobs(self, w, h, shape, seed=42, n=120):
        """Soft lumps of paint, 2 to 7 tuned texels across, the SAME field whatever grid holds it (given in UV)."""
        np = self.np
        rng = np.random.default_rng(seed)
        cx, cy = rng.random(n), 0.15 + 0.7 * rng.random(n)
        sg, am = (2.0 + 5.0 * rng.random(n)) / 224.0, 0.3 + 0.7 * rng.random(n)
        u = (np.arange(w, dtype=np.float32) + 0.5) / w
        v = (np.arange(h, dtype=np.float32) + 0.5) / h
        f = np.zeros((h, w), np.float32)
        for i in range(n):
            f += am[i] * np.exp(-(((u[None, :] - cx[i]) * shape) ** 2 + (v[:, None] - cy[i]) ** 2) / (sg[i] ** 2))
        d = np.zeros((h, w, 4), np.float32)
        d[..., 0], d[..., 1], d[..., 2], d[..., 3] = f, f * 0.8, f * 0.9, 1.0
        return d

    def picture(self, pack, open_top, grid, item, **over):
        """The field on `grid`, drawn at two device pixels per pixel of `item`."""
        b = self.bench
        dye = b.texture(self.blobs(grid[0], grid[1], item[0] / item[1]), mips=True)
        tex = {"dye": dye, "vel": dye}
        out = b.draw(pack, int(item[0]) * 2, int(item[1]) * 2, self.uniforms(open_top, grid, item=item, **over), tex)
        self.GL.glDeleteTextures([dye])
        return out[..., :3]

    def test_on_a_grid_twice_as_fine_the_picture_is_the_tuned_picture(self):
        np = self.np
        grid = (self.TUNED[0] * 2, self.TUNED[1] * 2)
        cases = [(False, "paint", {}), (False, "paint, a host's bloom of 0.4", {"look": (1.0, 0.4, 1.0, 0.0)}),
                 (True, "paint", {}), (True, "fog", dict(self.FOG))]
        for open_top, name, over in cases:
            with self.subTest(pack=self.pack(open_top), path=name):
                tuned = self.picture(self.pack(open_top), open_top, self.TUNED, self.ITEM, **over)
                new = self.picture(self.pack(open_top), open_top, grid, self.ITEM, **over)
                old = self.picture(self.OLD[open_top], open_top, grid, self.ITEM, **over)
                self.assertGreater(float(tuned.mean()), 0.005, "there is a picture to compare")
                e_new = float(np.abs(new - tuned).mean() / tuned.mean())
                e_old = float(np.abs(old - tuned).mean() / tuned.mean())
                sys.stderr.write("[x2 %s %s: off the tuned picture by %.4f, counted in texels %.4f] " % (self.pack(open_top), name, e_new, e_old))
                self.assertLess(e_new, 0.01, "the tuned picture again, to under 1% of its light")
                self.assertGreater(e_old, 5.0 * e_new, "and counted in texels it was not (so this check can fail)")
                if name != "fog":
                    self.assertGreater(e_old, 0.04, "the paint's glow, counted in texels, leaves the tuned picture")

    def coded(self, w, h, grow, slope):
        """A dye whose mip chain is written by hand: every level holds the same slope along the item, plus a mark
        that says how wide that level's texel is IN TUNED TEXELS (0.05 a doubling, nothing up to one tuned texel).
        So a tap's value tells which footprint it read, whatever grid the chain belongs to: the tuned grid's level 3
        and a 5/3 grid's level 3.737 carry the same mark. No field's detail and no chain's phase is in it."""
        GL, np = self.GL, self.np
        t = GL.glGenTextures(1)
        GL.glBindTexture(GL.GL_TEXTURE_2D, t)
        c, j = np.log2(grow), 0
        while True:
            wj, hj = max(1, w >> j), max(1, h >> j)
            r = slope * ((np.arange(wj, dtype=np.float32) + 0.5) / wj)[None, :] + 0.05 * max(j - c, 0.0)
            d = np.zeros((hj, wj, 4), np.float32)
            d[..., 0], d[..., 1], d[..., 2], d[..., 3] = r, 0.8 * r, 0.9 * r, 1.0
            GL.glTexImage2D(GL.GL_TEXTURE_2D, j, GL.GL_RGBA32F, wj, hj, 0, GL.GL_RGBA, GL.GL_FLOAT, np.ascontiguousarray(d, np.float32))
            if wj == 1 and hj == 1:
                break
            j += 1
        for key, v in ((GL.GL_TEXTURE_MIN_FILTER, GL.GL_LINEAR_MIPMAP_LINEAR), (GL.GL_TEXTURE_MAG_FILTER, GL.GL_LINEAR),
                       (GL.GL_TEXTURE_WRAP_S, GL.GL_CLAMP_TO_EDGE), (GL.GL_TEXTURE_WRAP_T, GL.GL_CLAMP_TO_EDGE)):
            GL.glTexParameteri(GL.GL_TEXTURE_2D, key, v)
        return t

    def reads(self, pack, open_top, grow, slope, **over):
        grid = (round(self.TUNED[0] * grow), round(self.TUNED[1] * grow))
        dye = self.coded(grid[0], grid[1], grid[0] / self.TUNED[0], slope)
        # Drawn at the finest grid's own size (twice the tuned one): a host never holds more than one dye texel for
        # a device pixel (Swirl.qml grows the grid up to that and no further), so the pigment's own tap stays on
        # level 0 here as it does on a panel.
        out = self.bench.draw(pack, 1792, 448, self.uniforms(open_top, grid, **over), {"dye": dye, "vel": dye})
        self.GL.glDeleteTextures([dye])
        return out[56:392, 224:1568, :3]                         # clear of the ends, where a coarse level's edge texel is clamped

    def test_every_tap_reads_its_tuned_footprint_at_any_growth(self):
        np = self.np
        # The hand-written chain is exact from the grown chain's level 1 up. The paint's finest soft tap is level 1.5:
        # above it at every growth. The fog's finest is 0.4: above it from the bar's 5/3 up. (Up to 2, the most a
        # host grows its grid.)
        # What the fog row shows and what it does not: on this smooth slope the fog's picture hangs on its soft
        # levels only a little (counted in texels it leaves the tuned picture by under 1e-4 of its light), so the row
        # shows that every fog tap reads its tuned footprint (to float rounding) and that the old arithmetic did not;
        # it is no measure of how much fog a real field would have lost. The real field is the 2x check above.
        cases = [(False, "paint", 0.3, {}, (1.25, 1.5, 5.0 / 3.0, 2.0)), (True, "paint", 0.3, {}, (1.25, 1.5, 5.0 / 3.0, 2.0)),
                 (True, "fog", 0.06, dict(self.FOG), (5.0 / 3.0, 2.0))]
        for open_top, name, slope, over, grows in cases:
            tuned = self.reads(self.pack(open_top), open_top, 1.0, slope, **over)
            self.assertGreater(float(tuned.mean()), 0.01, "there is a picture to compare")
            was = self.reads(self.OLD[open_top], open_top, 1.0, slope, **over)
            self.assertLessEqual(float(np.abs(tuned - was).max()), 2.4e-7, "on the tuned grid: the picture it was")
            for grow in grows:
                with self.subTest(pack=self.pack(open_top), path=name, grow=round(grow, 3)):
                    new = self.reads(self.pack(open_top), open_top, grow, slope, **over)
                    old = self.reads(self.OLD[open_top], open_top, grow, slope, **over)
                    e_new = float(np.abs(new - tuned).mean() / tuned.mean())
                    e_old = float(np.abs(old - tuned).mean() / tuned.mean())
                    sys.stderr.write("[x%.3g %s %s: %.2e, counted in texels %.2e] " % (grow, self.pack(open_top), name, e_new, e_old))
                    self.assertLess(e_new, 0.004, "every blur and every slope reads the footprint it was tuned with")
                    self.assertGreater(e_old, 8.0 * e_new, "and counted in texels it did not (so this check can fail)")

    def measure(self, open_top, size, tank):
        """The shader's own `dyeGrow`, the text that is in the file, compiled alone and asked for one number."""
        GL = self.GL
        text = base.code(read("shaders", "swirl_view.frag"))
        fn = re.search(r"float dyeGrow\(\) \{.*?\n\}", text, flags=re.S).group(0)
        frag = "#version 330\n%suniform vec4 size;\nuniform vec4 tank;\nout vec4 fragColor;\n%s\nvoid main() { fragColor = vec4(dyeGrow(), tank.x * 0.0, 0.0, 1.0); }\n" % (
            "#define NYX_OPEN_TOP\n" if open_top else "", fn)
        key = "probe%d" % open_top
        if key not in self.bench.progs:
            p = GL.glCreateProgram()
            for kind, src in ((GL.GL_VERTEX_SHADER, base.VERT), (GL.GL_FRAGMENT_SHADER, frag)):
                s = GL.glCreateShader(kind)
                GL.glShaderSource(s, src)
                GL.glCompileShader(s)
                if not GL.glGetShaderiv(s, GL.GL_COMPILE_STATUS):
                    raise AssertionError("the measure alone does not compile: %s" % GL.glGetShaderInfoLog(s))
                GL.glAttachShader(p, s)
            GL.glLinkProgram(p)
            self.bench.progs[key] = (p, {"size": GL.glGetUniformLocation(p, "size"), "tank": GL.glGetUniformLocation(p, "tank")})
        p, loc = self.bench.progs[key]
        target = GL.glGenTextures(1)
        GL.glBindTexture(GL.GL_TEXTURE_2D, target)
        GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA32F, 1, 1, 0, GL.GL_RGBA, GL.GL_FLOAT, None)
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, self.bench.fbo)
        GL.glFramebufferTexture2D(GL.GL_FRAMEBUFFER, GL.GL_COLOR_ATTACHMENT0, GL.GL_TEXTURE_2D, target, 0)
        GL.glViewport(0, 0, 1, 1)
        GL.glUseProgram(p)
        GL.glUniform4f(loc["size"], *[float(x) for x in size])
        if loc["tank"] >= 0:
            GL.glUniform4f(loc["tank"], *[float(x) for x in tank])
        GL.glDrawArrays(GL.GL_TRIANGLES, 0, 3)
        out = self.np.frombuffer(GL.glReadPixels(0, 0, 1, 1, GL.GL_RGBA, GL.GL_FLOAT), self.np.float32)
        GL.glDeleteTextures([target])
        return float(out[0])

    def test_the_measure_agrees_with_the_engine_on_real_panels(self):
        if not shutil.which("node"):
            self.skipTest("SKIPPED, not passed: node is not installed (it runs Swirl.qml's own `_dyeUp`)")
        engine.Engine.setUpClass()
        eng = engine.Engine("grid")
        shapes = {"the bar's tank": (1920, 186, 0), "the bar with its air": (1920, 294, 108), "a wall": (1920, 1080, 0),
                  "a chip": (88, 38, 0), "a card": (420, 260, 0), "a tall strip": (60, 400, 0), "a tall strip with air": (60, 400, 80)}
        panels = {"1920 at scale 1": (1.0, 1.0), "4K at scale 2": (2.0, 1.0), "4K laid out 3840 wide": (1.0, 2.0),
                  "2560 at scale 1": (1.0, 4.0 / 3.0)}
        tiers = {"full": (224, 2304), "medium": (160, 1536), "low": (112, 1024)}
        cases, names = [], []
        for sname, (w, h, head) in shapes.items():
            for pname, (dpr, wide) in panels.items():
                for tname, (short, cap) in tiers.items():
                    # a bar or a wall spans its panel, so on the wide layout it is that much wider; the others keep their size
                    span = wide if w == 1920 else 1.0
                    cases.append(engine.panel(w * span, h, head=head, dpr=dpr, screen=1920 * wide, short=short, cap=cap))
                    names.append((sname, pname, tname))
        grown = 0
        for (sname, pname, tname), c, g in zip(names, cases, eng.grid(cases)):
            with self.subTest(shape=sname, panel=pname, tier=tname):
                tank_h = max(c["h"] - c["head"], 1)
                k = c["h"] / tank_h
                size, tank = (c["w"], c["h"], 1.0 / g["w"], 1.0 / g["h"]), (k, k - 1.0, tank_h, 0.0)
                for open_top in (False, True):
                    if c["head"] and not open_top:
                        continue                                 # an item with headroom loads the open build
                    got = self.measure(open_top, size, tank)
                    if pname == "1920 at scale 1":
                        self.assertEqual(got, 1.0, "the grid a 1920 panel always had: exactly 1, on every tier")
                    elif tname == "full":
                        want = g["up"] if g["up"] > 1.01 else 1.0
                        self.assertAlmostEqual(got, want, delta=0.006 * want, msg="the engine grew the grid by %.4f" % g["up"])
                        grown += got > 1.0
                    else:
                        # a lower tier is held against the grid the paint was TUNED on (the full tier's): never
                        # under 1, never more than the engine grew it
                        self.assertGreaterEqual(got, 1.0)
                        self.assertLessEqual(got, g["up"] * 1.006)
        self.assertGreater(grown, 8, "the table holds panels where the grid really grows")

    def test_the_measure_answers_one_for_anything_degenerate(self):
        nan, inf = float("nan"), float("inf")
        for open_top in (False, True):
            for size, tank in (((0, 0, 0, 0), (0, 0, 0, 0)), ((640, 160, 0, 0), (1, 0, 160, 0)), ((0, 160, 1 / 896, 1 / 224), (1, 0, 160, 0)),
                               ((640, 0, 1 / 896, 1 / 224), (1, 0, 0, 0)), ((640, 160, nan, nan), (1, 0, 160, 0)),
                               ((nan, nan, 1 / 896, 1 / 224), (nan, nan, nan, 0)), ((640, 160, -1, -1), (1, 0, 160, 0)),
                               ((inf, 160, 1 / 896, 1 / 224), (1, 0, 160, 0))):
                with self.subTest(open_top=open_top, size=size, tank=tank):
                    self.assertEqual(self.measure(open_top, size, tank), 1.0)
            # and it never asks for more than four tuned texels a texel, whatever it is handed
            self.assertEqual(self.measure(open_top, (640, 160, 1 / 89600.0, 1 / 22400.0), (1, 0, 160, 0)), 4.0)

    def test_a_grown_grid_stays_finite_and_nothing_stays_nothing(self):
        np, b = self.np, self.bench
        rng = np.random.default_rng(11)
        grid = (1792, 448)
        d = rng.random((grid[1], grid[0], 4), dtype=np.float32) ** 3 * 3.0
        d[40:44, 60:70, :3] = 3.0e4                               # the most the solver lets through
        dye, bg = b.texture(d, mips=True), b.texture(rng.random((32, 32, 4), dtype=np.float32), smooth=True)
        empty = b.texture(np.zeros((grid[1], grid[0], 4), np.float32), mips=True)
        for open_top in (False, True):
            for name, extra in self.paths(open_top).items():
                with self.subTest(pack=self.pack(open_top), path=name):
                    u = self.uniforms(open_top, grid, **extra)
                    out = b.draw(self.pack(open_top), 640, 160, u, {"dye": dye, "bg": bg, "vel": dye, "inlay": bg, "calm": bg, "puff": bg})
                    self.assertEqual(int((~np.isfinite(out)).sum()), 0)
                    self.assertGreaterEqual(float(out.min()), 0.0, "nothing under black")
            for name, extra in (("paint", {}), ("sheen", {"look": (1.0, 0.4, 1.0, 0.6)})):
                with self.subTest(pack=self.pack(open_top), empty=name):
                    out = b.draw(self.pack(open_top), 640, 160, self.uniforms(open_top, grid, **extra), {"dye": empty}, eight_bit=True)
                    self.assertEqual(float(out.max()), 0.0, "black stays black on a grown grid too")


if __name__ == "__main__":
    unittest.main(verbosity=2)
