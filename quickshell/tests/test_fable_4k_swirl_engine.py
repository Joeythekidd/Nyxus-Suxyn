#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0088: the Living Paint's dye at the panel's own resolution, and the last two undithered writes.

Three changes, and what each part below proves about them:

  Swirl.qml            the dye grid was fitted from the item's shape alone (2304 texels across the bar on every
                       panel), so on a 4K panel it was stretched 1.67 times. It now grows with the panel, up to one
                       dye texel per device pixel, under a ceiling and a texel budget. The solver's grid is not touched.
  edge_dissolve.frag   the bar paint's last write (PRP-0170): one level of triangular noise after the fade, only
                       where the fade has scaled the layer.
  face_fluid.frag      the fluid vessel (PRP-0170): its outline, surface and rim are one SCREEN pixel wide at any
                       scale, and its exit is dithered.

  1. sources   the words: the dye grid carries the scale and the solver grid does not; every buffer is still
               RGBA16F; both shaders keep the uniform block Qt binds by name (read back with `qsb --dump`); the two
               packs in the tree are their sources built, and scripts/build-shaders.sh --check agrees; qmllint has
               nothing to say about a line this ticket wrote.
  2. engine    Swirl.qml's own `_dyeScale` and `_fit`, the text as it is in the file, run by node over real panels:
               a 1920 panel computes the grid it always computed, to the texel; a 4K panel gets one texel per device
               pixel on the bar; chips and walls, tiers, the budget, and every degenerate input.
  3. the GPU   the two shipped packs' GLSL 330 (what Qt loads on a desktop), drawn off screen: nothing stays exactly
               nothing, a layer shown at full strength leaves bit for bit, a slow ramp under a fade is written
               without steps, alpha is not touched; the vessel is clear outside its glass, its outline is one screen
               pixel at scale 1, 2, 3 and 4, at scale 1 it is the outline it was, and its fluid has no steps.
  4. real use  the real Swirl.qml in the real Quickshell, in a sealed headless compositor whose one output is set to
               1920x1080, then 3840x2160, then 3840x2160 at scale 2: the dye grid it reports, beside a second Swirl
               pinned to the tuned grid (`dyeNativeMax: 1`), with the solver stepping.
  5. before    the three swirl tests that were already here still pass.

Parts 2, 3 and 4 need node, python-opengl with numpy and a render node, and qs + cage + wlr-randr. Without them
they are SKIPPED and say so; a skip is not a pass.

NOT checked here, and NOT done by this ticket:
  - What reaches the eye on a real 4K panel. The compositor of part 4 draws without a GPU; it proves the sizes the
    engine asks for, not the picture. swirl_view.frag measures its bloom and its relief in dye texels and is not in
    this ticket's files, so on a scale-2 panel those are finer than on a 1920 one (see the ticket's submit note).
  - PRP-0158, the sky's glass ground. Its 8-bit lift is in Headliner.qml (skyGlassGround) and shaders/plumkey.frag,
    neither of which this ticket may write; SkyBehind.qml has no such layer. `SkyGround` below says which it is on
    the tree it runs on, and SKIPS while the fault is still there.

Run:  python3 quickshell/tests/test_fable_4k_swirl_engine.py        (it writes no bytecode, however it is started)
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

# However this file is started, it leaves no bytecode beside the tests: tests/test_repo_clean.py counts a __pycache__
# as a leftover in the tree, and the import below would write one.
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import test_fable_swirls_4k as base             # noqa: E402 (the off-screen GL bench and the pack reader live there)

QS = os.path.normpath(os.path.join(HERE, ".."))
REPO = os.path.normpath(os.path.join(QS, ".."))
SHADERS = os.path.join(QS, "shaders")
QSB = base.QSB
HAVE_QSB = os.path.isfile(QSB) and os.access(QSB, os.X_OK)

# The blocks Qt binds by name, as `qsb --dump` read them from the packs BEFORE this ticket (ship bdc4d457).
ABI = {
    "edge_dissolve.frag.qsb": {
        "block": "buf binding=0 set=0 size=100",
        "members": "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 uPx:float@68+4 uH:float@72+4 uW:float@76+4 "
                   "uHole:vec4@80+16 uHoleOn:float@96+4",
        "samplers": "source:sampler2D@1",
    },
    "face_fluid.frag.qsb": {
        "block": "buf binding=0 set=0 size=240",
        "members": "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 geom:vec4@80+16 flow:vec4@96+16 colTop:vec4@112+16 "
                   "colMid:vec4@128+16 colDeep:vec4@144+16 colSwirlA:vec4@160+16 colSwirlB:vec4@176+16 "
                   "colBg:vec4@192+16 colGlass:vec4@208+16 extra:vec4@224+16",
        "samplers": "",
    },
}
TARGETS = ["SPIR-V 100 [Standard]", "GLSL 300 es [Standard]", "GLSL 330 [Standard]"]


def read(*parts):
    with open(os.path.join(QS, *parts), encoding="utf-8") as f:
        return f.read()


def qml(text):
    """QML without its // comments (a word in a note must not satisfy a check)."""
    return "\n".join(re.sub(r"//.*$", "", line) for line in text.split("\n"))


def real(tool):
    """The real program, by full path: under scripts/run-tests.sh the first qs and cage on PATH are stand-ins."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


# ── 1. sources ───────────────────────────────────────────────────────────────────────────────────────────────────────
class Sources(unittest.TestCase):
    """1. The words in the three files, and the two packs."""

    @classmethod
    def setUpClass(cls):
        cls.swirl_raw = read("Swirl.qml")
        cls.swirl = qml(cls.swirl_raw)
        cls.edge = base.code(read("shaders", "edge_dissolve.frag"))
        cls.fluid = base.code(read("shaders", "face_fluid.frag"))

    def line(self, name):
        m = re.search(r"readonly property (?:int|real) %s:\s*([^\n]+)" % re.escape(name), self.swirl)
        self.assertIsNotNone(m, "Swirl.qml has no `%s`" % name)
        return m.group(1)

    def test_the_dye_grid_carries_the_scale_and_the_solver_grid_does_not(self):
        self.assertIn("_dyeUp", self.line("_dyeW"))
        self.assertIn("_dyeUp", self.line("_dyeH"))
        for name in ("_simW", "_simH"):
            self.assertNotIn("_dyeUp", self.line(name), "%s must stay the solver's own grid" % name)
            self.assertNotIn("_dpr", self.line(name))
        self.assertEqual(self.line("_simW").strip(), "_fit(simShort, simCap, true)")
        self.assertEqual(self.line("_simH").strip(), "_rows(_fit(simShort, simCap, false))")
        self.assertRegex(self.swirl, r"readonly property vector4d _texel:\s*Qt\.vector4d\(1 / _simW, 1 / _simH, 0, 0\)")

    def test_every_consumer_reads_the_one_dye_size(self):
        # the two dye passes, their two buffers, the advection's `src` and the view's `size` all read _dyeW / _dyeH
        self.assertEqual(len(re.findall(r"textureSize:\s*Qt\.size\(root\._dyeW, root\._dyeH\)", self.swirl)), 2)
        self.assertEqual(len(re.findall(r"width:\s*root\._dyeW;\s*height:\s*root\._dyeH", self.swirl)), 2)
        self.assertIn("Qt.vector4d(1 / root._dyeW, 1 / root._dyeH, root._dyeW, root._dyeH)", self.swirl)
        self.assertRegex(self.swirl, r"1 / root\._dyeW, 1 / root\._dyeH\)")

    def test_every_buffer_is_still_half_float(self):
        sources = len(re.findall(r"\bShaderEffectSource\s*\{", self.swirl))
        half = len(re.findall(r"format:\s*ShaderEffectSource\.RGBA16F", self.swirl))
        self.assertEqual(half, 11, "the eleven solver / dye buffers are RGBA16F")
        self.assertGreaterEqual(sources, half)
        self.assertNotIn("RGBA32F", self.swirl, "no buffer was widened: 16-bit float is what the field needs")
        self.assertNotIn("ShaderEffectSource.RGBA8", self.swirl)

    def test_the_scale_has_its_ceiling_its_budget_and_its_undo(self):
        self.assertRegex(self.swirl, r"property real dyeNativeMax:\s*2\.0\b")
        m = re.search(r"property int dyeTexelBudget:\s*(\d+)", self.swirl)
        self.assertIsNotNone(m)
        self.assertLessEqual(int(m.group(1)) * 8 * (1 + 4 / 3) / 2 ** 20, 48, "two RGBA16F dye buffers, one with mips, under 48 MB")
        self.assertIn("_panelPx / 1920, tier, dyeNativeMax, dyeTexelBudget)", self.swirl, "the panel's share: its device width over 1920")
        m = re.search(r"on_DyeUpChanged:\s*\{(.*?)\n    \}", self.swirl, flags=re.S)
        self.assertIsNotNone(m, "a new scale is new, unwritten textures: Swirl.qml must prime again")
        body = " ".join(m.group(1).split())
        self.assertEqual(body, "if (_primeSteps === 0) return; _primeSteps = 0; if (playIntroOnLoad) ignite();",
                         "nothing before the first step; after it, prime again and repaint a surface that paints itself on load")

    def test_the_panel_is_read_without_the_attached_screen_object(self):
        # settings-freeze-1212: tearing down an item that holds the attached screen object walks every connection on the
        # QScreen, and Start cards and Settings pages build and drop swirls. scripts/check-freeze.py holds the rule.
        self.assertIn("property var dyeScreen: null", self.swirl)
        self.assertIn("readonly property var _panel: dyeScreen ? dyeScreen : Prefs.deskScreen", self.swirl)
        self.assertIn("readonly property real _dpr: Theme.dprFor(_panel)", self.swirl)
        self.assertIn("readonly property real _panelPx: (_panel && _panel.width > 0) ? _panel.width * _dpr : 0", self.swirl)
        self.assertNotRegex(self.swirl, r"(?<![\w.])Screen\.\w+", "Swirl.qml reads the attached screen object")
        gate = os.path.join(QS, "scripts", "check-freeze.py")
        if not os.path.isfile(gate):
            self.skipTest("SKIPPED, not passed: scripts/check-freeze.py is not in this tree")
        run = subprocess.run([sys.executable, gate, QS], capture_output=True, text=True, timeout=600)
        out = run.stdout + run.stderr
        self.assertNotRegex(out, r"(?m)^check-freeze: (?:Swirl|SwirlChip|SkyBehind|Bar|BarFiveLayer)\.qml:", out[-2500:])
        self.assertEqual(run.returncode, 0, "the freeze gate is not clean on this tree:\n" + out[-2500:])

    def test_the_bar_dissolve_dithers_after_its_multiply(self):
        e = self.edge
        self.assertIn("gl_FragCoord.xy", e, "fixed to the screen pixel")
        self.assertIn("min(vec3(1.0), min(pm, 1.0 - pm) * 255.0)", e, "limited by the light and by the room above it")
        self.assertRegex(e, r"float m = a \* qt_Opacity;\s*vec4 c = texture\(source, qt_TexCoord0\) \* m;")
        self.assertRegex(e, r"float scaled = clamp\(\(1\.0 - m\) \* 255\.0, 0\.0, 1\.0\);")
        self.assertRegex(e, r"fragColor = vec4\(mix\(c\.rgb, ditherTri\(c\.rgb\), scaled\), c\.a\);", "colour only: alpha is not noise")
        self.assertEqual(len(re.findall(r"fragColor\s*=", e)), 1)

    def test_the_vessel_measures_its_edges_in_screen_pixels_and_dithers_its_exit(self):
        f = self.fluid
        self.assertRegex(f, r"vec2 fw = fwidth\(p\);\s*float px = clamp\(max\(fw\.x, fw\.y\), 0\.125, 4\.0\);")
        self.assertLess(f.index("fwidth(p)"), f.index("return;"), "the derivative is taken before the early return")
        self.assertIn("float inside = clamp(0.5 - d / px, 0.0, 1.0);", f)
        self.assertIn("float fl = clamp(dist / px + 0.5, 0.0, 1.0) * has;", f)
        self.assertIn("smoothstep(rw * 0.5, rw * 0.5 + 0.8 * px, abs(d + rw * 0.5))", f)
        self.assertIn("if (inside <= 0.0) { fragColor = vec4(0.0); return; }", f, "outside the glass is still exactly clear")
        self.assertIn("fragColor = vec4(ditherTri(col.rgb * a), a);", f)
        self.assertIn("min(vec3(1.0), min(pm, 1.0 - pm) * 255.0)", f)

    def test_both_shaders_dither_with_swirl_views_own_noise(self):
        view = base.code(base.source("swirl_view"))
        want = "return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));"
        self.assertIn(want, view)
        for name, text in (("edge_dissolve", self.edge), ("face_fluid", self.fluid)):
            self.assertIn(want, text, name)
            self.assertIn("float t = sign(u) * (1.0 - sqrt(1.0 - abs(u)));", text, name + ": triangular, as swirl_view's")

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_the_packs_keep_the_layout_qt_binds(self):
        for pack, want in ABI.items():
            with self.subTest(pack=pack):
                got = base.reflect(os.path.join(SHADERS, pack))
                self.assertEqual(got["targets"], TARGETS)
                self.assertEqual(got["blocks"], 1)
                for key in ("block", "members", "samplers"):
                    self.assertEqual(got.get(key, ""), want[key], "%s: %s moved" % (pack, key))

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_the_packs_in_the_tree_are_these_sources_built(self):
        with tempfile.TemporaryDirectory(prefix="t0088-") as d:
            for pack in ABI:
                with self.subTest(pack=pack):
                    out = os.path.join(d, pack)
                    run = base.bake(pack[:-len(".qsb")], (), out)
                    self.assertEqual(run.returncode, 0, "qsb refused it:\n%s%s" % (run.stdout, run.stderr))
                    with open(out, "rb") as a, open(os.path.join(SHADERS, pack), "rb") as b:
                        self.assertEqual(a.read(), b.read(), "%s in the tree is stale: scripts/build-shaders.sh %s" % (pack, pack[:-9]))

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_build_shaders_check_is_clean(self):
        script = os.path.join(REPO, "scripts", "build-shaders.sh")
        if not os.path.isfile(script):
            self.skipTest("SKIPPED, not passed: no scripts/build-shaders.sh beside this tree")
        run = subprocess.run(["bash", script, "--check"], capture_output=True, text=True, timeout=600)
        self.assertEqual(run.returncode, 0, "build-shaders.sh --check:\n%s%s" % (run.stdout[-3000:], run.stderr[-2000:]))

    def test_qmllint_has_nothing_to_say_about_these_lines(self):
        lint = shutil.which("qmllint") or "/usr/lib/qt6/bin/qmllint"
        if not (os.path.isfile(lint) and os.access(lint, os.X_OK)):
            self.skipTest("SKIPPED, not passed: qmllint (Qt 6) is not installed")
        path = os.path.join(QS, "Swirl.qml")
        run = subprocess.run([lint, path], capture_output=True, text=True, timeout=300)
        out = run.stdout + run.stderr
        self.assertNotRegex(out, r"(?m)^Error", "Swirl.qml does not parse:\n" + out[-2000:])
        words = ("_dyeScale", "_dyeUp", "_dpr", "dyeNativeMax", "dyeTexelBudget", "dyeScreen", "_panel")
        mine = {i + 1 for i, text in enumerate(qml(self.swirl_raw).split("\n")) if any(w in text for w in words)}
        self.assertGreaterEqual(len(mine), 8)
        hit = sorted(int(n) for n in re.findall(r"Swirl\.qml:(\d+):\d+", out) if int(n) in mine)
        self.assertEqual(hit, [], "qmllint reports a line this ticket wrote:\n" + out[-2000:])


# ── 2. the engine's own arithmetic ───────────────────────────────────────────────────────────────────────────────────
# The item's own properties stand as globals, so `_dyeUp`'s binding runs as the text it is in the file. `_tankH`, `_k`
# and `_asp` are set the way Swirl.qml derives them (three one-line expressions, quoted beside each).
NODE_DRIVER = r"""
let width = 0, height = 0, _tankH = 1, _k = 1, _asp = 1, _dpr = 1, _panel = null, _panelPx = 0;
let dyeShort = 224, dyeCap = 2304, dyeNativeMax = 2, dyeTexelBudget = 0;
const Theme = { swirlTiers: { full: { dye_cap: 2304 } } };
%(fit)s
%(rows)s
%(scale)s
function _dyeUp() %(up)s
function panelPx() { return %(px)s; }
const out = [];
for (const c of JSON.parse(require("fs").readFileSync(0, "utf8"))) {
    width = c.w; height = c.h; _dpr = c.dpr; _panel = c.screen === "none" ? null : { width: c.screen }; _panelPx = panelPx();
    dyeShort = c.short; dyeCap = c.cap; dyeNativeMax = c.most; dyeTexelBudget = c.budget;
    _tankH = Math.max(height - Math.max(0, c.head), 1);             // Math.max(height - Math.max(0, headroom), 1)
    _k = height > 0 ? Math.max(height, 1) / _tankH : 1;             // height > 0 ? Math.max(height, 1) / _tankH : 1
    _asp = (width > 0 && height > 0) ? width / _tankH : 1;          // (width > 0 && height > 0) ? width / _tankH : 1
    const up = _dyeUp(), w0 = _fit(dyeShort, dyeCap, true), h0 = _fit(dyeShort, dyeCap, false);
    out.push({ up: up, w0: w0, h0: _rows(h0), w: Math.max(8, Math.round(w0 * up)), h: _rows(Math.max(8, Math.round(h0 * up))) });
}
console.log(JSON.stringify(out));
"""
BUDGET = 2621440


def panel(w, h, head=0, dpr=1.0, screen=None, short=224, cap=2304, most=2.0, budget=BUDGET):
    return {"w": w, "h": h, "head": head, "dpr": dpr, "screen": w if screen is None else screen,
            "short": short, "cap": cap, "most": most, "budget": budget}


class Engine(unittest.TestCase):
    """2. Swirl.qml's `_dyeUp` binding and its `_dyeScale`, `_fit` and `_rows`, the text that is in the file, over real panels."""

    @classmethod
    def setUpClass(cls):
        cls.node = shutil.which("node")
        if not cls.node:
            raise unittest.SkipTest("SKIPPED, not passed: node is not installed (it runs Swirl.qml's own functions)")
        text = read("Swirl.qml")
        got = {}
        for name in ("_fit", "_rows", "_dyeScale"):
            # a one-line function, or everything up to the brace that closes it at the function's own indent
            m = re.search(r"^    function %s\([^)]*\) \{(?:[^\n]*\}$|.*?^    \}$)" % name, text, flags=re.S | re.M)
            if m is None:
                raise AssertionError("Swirl.qml has no function %s" % name)
            got[name] = m.group(0)
        m = re.search(r"^    readonly property real _dyeUp: (\{.*?^    \})$", text, flags=re.S | re.M)
        if m is None:
            raise AssertionError("Swirl.qml has no `_dyeUp` binding")
        px = re.search(r"^    readonly property real _panelPx: ([^\n]+)$", text, flags=re.M)
        if px is None:
            raise AssertionError("Swirl.qml has no `_panelPx`")
        cls.driver = NODE_DRIVER % {"fit": got["_fit"], "rows": got["_rows"], "scale": got["_dyeScale"], "up": m.group(1), "px": px.group(1)}
        for derived, expr in (("_tankH", "Math.max(height - Math.max(0, headroom), 1)"), ("_k", "height > 0 ? Math.max(height, 1) / _tankH : 1")):
            if not re.search(r"readonly property real %s:\s*%s" % (derived, re.escape(expr)), text):
                raise AssertionError("Swirl.qml derives %s another way now: bring NODE_DRIVER in step" % derived)
        for line in ("readonly property int _dyeW: Math.max(8, Math.round(_fit(dyeShort, dyeCap, true) * _dyeUp))",
                     "readonly property int _dyeH: _rows(Math.max(8, Math.round(_fit(dyeShort, dyeCap, false) * _dyeUp)))"):
            if line not in text:
                raise AssertionError("Swirl.qml sizes the dye another way now: bring NODE_DRIVER in step (%s)" % line)
        body = base.code(got["_dyeScale"])
        for word in ("root.", "Theme.", "Prefs.", "Screen.", "_panel", "_dpr", "width", "height", "_asp", "_k"):
            if word in body:
                raise AssertionError("_dyeScale is meant to read nothing but its arguments; it reads `%s`" % word)

    def grid(self, cases):
        run = subprocess.run([self.node, "-e", self.driver], input=json.dumps(cases), capture_output=True, text=True, timeout=60)
        self.assertEqual(run.returncode, 0, run.stderr[-2000:])
        return json.loads(run.stdout)

    def test_a_1920_panel_computes_the_grid_it_always_did(self):
        cases = {"the bar, air open": panel(1920, 294, 126), "the bar, plain": panel(1920, 168),
                 "a chip": panel(120, 40, short=160, cap=1536, screen=1920), "a tall chip": panel(56, 220, short=160, cap=1536, screen=1920),
                 "a wall": panel(1920, 1200), "a 1080p wall": panel(1920, 1080), "a 1366 bar": panel(1366, 168),
                 "the bar on the low tier": panel(1920, 294, 126, short=112, cap=1024)}
        want = {"the bar, air open": (2304, 354), "the bar, plain": (2304, 202), "a wall": (358, 224)}
        for (name, _), g in zip(cases.items(), self.grid(list(cases.values()))):
            with self.subTest(surface=name):
                self.assertEqual(g["up"], 1, "no growth on the panel the paint was tuned on")
                self.assertEqual((g["w"], g["h"]), (g["w0"], g["h0"]), "the tuned grid, to the texel")
                if name in want:
                    self.assertEqual((g["w"], g["h"]), want[name], "the number this surface has always had")

    def test_the_bar_gets_one_texel_per_device_pixel_on_a_denser_panel(self):
        cases = {"4K at scale 2": panel(1920, 294, 126, dpr=2.0), "4K at scale 2, plain": panel(1920, 168, dpr=2.0),
                 "4K as a 3840 layout": panel(3840, 294, 126), "4K at scale 1.5": panel(2560, 294, 126, dpr=1.5),
                 "1440p": panel(2560, 294, 126), "1600p": panel(2560, 168)}
        for (name, c), g in zip(cases.items(), self.grid(list(cases.values()))):
            with self.subTest(panel=name):
                px_w, px_h = c["w"] * c["dpr"], c["h"] * c["dpr"]
                self.assertGreater(g["up"], 1)
                self.assertGreaterEqual(g["w"], px_w, "a dye texel for every device pixel across")
                self.assertGreaterEqual(g["h"], px_h - 1, "and down")
                self.assertLessEqual(g["w"], px_w + 8, "and none to throw away")
                self.assertLessEqual(g["h"], px_h + 8)
                self.assertLessEqual(g["w"] * g["h"], BUDGET)
        four_k = self.grid([panel(1920, 294, 126, dpr=2.0)])[0]
        self.assertEqual((four_k["w0"], four_k["h0"]), (2304, 354), "what it was given before: 0.6 of a texel a pixel")
        self.assertEqual((four_k["w"], four_k["h"]), (3840, 590))

    def test_a_chip_already_past_native_stays_as_it_is(self):
        cases = [panel(120, 40, dpr=d, short=160, cap=1536, screen=1920) for d in (1.0, 1.5, 2.0)]
        cases += [panel(300, 56, dpr=2.0, short=160, cap=1536, screen=1920), panel(44, 19, dpr=2.0, short=160, cap=1536, screen=3840)]
        for c, g in zip(cases, self.grid(cases)):
            with self.subTest(chip="%dx%d @%s" % (c["w"], c["h"], c["dpr"])):
                self.assertEqual(g["up"], 1)
                self.assertGreaterEqual(g["w"], c["w"] * c["dpr"], "it already holds a texel a device pixel")

    def test_a_wall_keeps_the_softness_it_was_tuned_with(self):
        one, two, wide = self.grid([panel(1920, 1200), panel(1920, 1200, dpr=2.0), panel(3840, 2160)])
        self.assertEqual((one["w"], one["h"]), (358, 224))
        self.assertEqual((two["w"], two["h"]), (716, 448), "twice the texels for twice the pixels: the same softness per pixel")
        self.assertEqual(wide["up"], 2)
        self.assertLess(two["w"] * two["h"], 400000, "nowhere near a texel a pixel: a wall is 8 M pixels")

    def test_a_lower_tier_keeps_its_share(self):
        full, medium, low = self.grid([panel(1920, 294, 126, dpr=2.0), panel(1920, 294, 126, dpr=2.0, short=160, cap=1536),
                                       panel(1920, 294, 126, dpr=2.0, short=112, cap=1024)])
        self.assertAlmostEqual(medium["w"] / full["w"], 1536 / 2304, delta=0.01)
        self.assertAlmostEqual(low["w"] / full["w"], 1024 / 2304, delta=0.01)
        self.assertLess(medium["w"] * medium["h"], 0.5 * full["w"] * full["h"], "medium still costs under half of full")

    def test_the_ceiling_and_the_budget_hold(self):
        off = self.grid([panel(1920, 294, 126, dpr=2.0, most=1.0), panel(3840, 294, 126, most=1.0), panel(1920, 294, 126, dpr=2.0, most=0.0)])
        for g in off:
            self.assertEqual(g["up"], 1, "dyeNativeMax 1 (or less) is the tuned grid on every panel")
        huge = [panel(7680, 294, 126, dpr=2.0), panel(5120, 600, 300, dpr=3.0), panel(3840, 2160, dpr=4.0), panel(1920, 294, 126, dpr=2.0, budget=900000),
                panel(15360, 294, 126, most=64.0), panel(3840, 1200, 600, dpr=2.0, most=64.0)]
        for c, g in zip(huge, self.grid(huge)):
            with self.subTest(panel="%dx%d @%s" % (c["w"], c["h"], c["dpr"])):
                self.assertLessEqual(g["up"], max(c["most"], 1.0))
                self.assertGreaterEqual(g["up"], 1)
                tuned = g["w0"] * g["h0"]
                self.assertLessEqual(g["w"] * g["h"], max(c["budget"] * 1.01, tuned), "never past the budget, never under the tuned grid")

    def test_nothing_degenerate_moves_the_grid(self):
        bad = [panel(0, 40, dpr=2.0, screen=1920), panel(-2, 19, dpr=2.0, screen=1920), panel(1920, 0, dpr=2.0), panel(1920, 294, 126, dpr=2.0, screen=0),
               panel(1920, 294, 126, dpr=2.0, screen="none"), panel(1920, 294, 126, dpr=2.0, screen=-1920)]
        for g in self.grid(bad):
            self.assertEqual(g["up"], 1)
            self.assertGreaterEqual(min(g["w"], g["h"]), 8, "no ShaderEffect is handed a side under 8 (TRK-2937)")
        raw = r"""
%s
const N = NaN, I = Infinity;
const rows = [[2304,202,354,3840,336,2,1,2,2621440], [0,202,354,3840,336,2,1,2,2621440], [2304,0,354,3840,336,2,1,2,2621440],
  [2304,202,0,3840,336,2,1,2,2621440], [2304,202,354,0,336,2,1,2,2621440], [2304,202,354,3840,0,2,1,2,2621440],
  [2304,202,354,N,336,2,1,2,2621440], [2304,202,354,3840,336,N,1,2,2621440], [2304,202,354,3840,336,2,N,2,2621440],
  [2304,202,354,3840,336,2,1,N,2621440], [2304,202,354,3840,336,2,1,2,N], [2304,202,354,3840,336,2,1,2,0],
  [2304,202,354,3840,336,2,1,2,-5], [2304,202,354,I,I,I,1,I,I], [2304,202,354,3840,336,-1,1,2,2621440], [N,N,N,N,N,N,N,N,N]];
console.log(JSON.stringify(rows.map(r => _dyeScale.apply(null, r))));
""" % re.search(r"function _dyeScale.*?^    \}", read("Swirl.qml"), flags=re.S | re.M).group(0)
        run = subprocess.run([self.node, "-e", raw], capture_output=True, text=True, timeout=60)
        self.assertEqual(run.returncode, 0, run.stderr[-2000:])
        got = json.loads(run.stdout)
        self.assertAlmostEqual(got[0], 3840 / 2304, places=9)
        self.assertEqual(got[1:], [1] * (len(got) - 1), "every degenerate or non-finite input answers 1, the tuned grid")


# ── 3. what the two shaders write ────────────────────────────────────────────────────────────────────────────────────
class OnTheGpu(unittest.TestCase):
    """3. The shipped GLSL 330 of edge_dissolve and face_fluid, drawn off screen."""
    W, H, BAND = 512, 256, 32

    @classmethod
    def setUpClass(cls):
        if not HAVE_QSB:
            raise unittest.SkipTest("qsb (qt6-shadertools) is not installed")
        GL, np, name = base.gpu()
        if GL is None:
            raise unittest.SkipTest("SKIPPED, not passed: " + name)
        cls.np, cls.bench = np, base.Bench(GL, np)
        sys.stderr.write("[the GPU checks run on: %s] " % name)

    # ── edge_dissolve ───────────────────────────────────────────────────────
    def fade(self, opacity=1.0, band=None, **over):
        u = {"qt_Opacity": opacity, "uPx": self.BAND if band is None else band, "uH": self.H, "uW": self.W,
             "uHole": (0, 0, 0, 0), "uHoleOn": 0.0}
        u.update(over)
        return u

    def layer(self, rgb, alpha=1.0):
        np = self.np
        a = np.empty((self.H, self.W, 4), np.float32)
        a[..., :3] = rgb
        a[..., 3] = alpha
        return a

    def test_dissolve_nothing_stays_exactly_nothing(self):
        np, b = self.np, self.bench
        clear = b.texture(np.zeros((self.H, self.W, 4), np.float32))
        black = b.texture(self.layer(0.0, 1.0))
        for opacity in (1.0, 0.45, 0.02):
            out = b.draw("edge_dissolve.frag.qsb", self.W, self.H, self.fade(opacity), {"source": clear}, eight_bit=True)
            self.assertEqual(float(out.max()), 0.0, "a clear layer leaves clear at opacity %s" % opacity)
            out = b.draw("edge_dissolve.frag.qsb", self.W, self.H, self.fade(opacity), {"source": black}, eight_bit=True)
            self.assertEqual(float(out[..., :3].max()), 0.0, "black paint is black, on every pixel, at opacity %s" % opacity)

    def test_dissolve_a_layer_at_full_strength_leaves_bit_for_bit(self):
        np, b = self.np, self.bench
        levels = np.random.default_rng(88).integers(0, 256, (self.H, self.W, 4)).astype(np.float32)
        levels[..., 3] = 255.0
        out = b.draw("edge_dissolve.frag.qsb", self.W, self.H, self.fade(1.0), {"source": b.texture(levels / 255.0)}, eight_bit=True)
        body = slice(self.BAND + 1, self.H)                       # under the fade band the layer is not scaled
        self.assertTrue((out[body] == levels[body]).all(), "the body of an unfaded layer is the picture it was")
        self.assertFalse((out[: self.BAND // 2, :, :3] == levels[: self.BAND // 2, :, :3]).all(), "(and the band above it does fade)")

    def test_dissolve_a_ramp_under_a_fade_is_written_without_steps(self):
        np, b = self.np, self.bench
        ramp = np.linspace(10.0, 13.0, self.W, dtype=np.float32) / 255.0      # three 8-bit levels across the layer
        src = b.texture(self.layer(np.repeat(ramp[None, :, None], self.H, axis=0)))
        body = slice(self.BAND + 1, self.H)
        for opacity in (0.45, 0.62, 0.8):
            with self.subTest(opacity=opacity):
                u = self.fade(opacity)
                eight = b.draw("edge_dissolve.frag.qsb", self.W, self.H, u, {"source": src}, eight_bit=True)[body]
                exact = b.draw("edge_dissolve.frag.qsb", self.W, self.H, u, {"source": src})[body] * 255.0
                truth = ramp * opacity * 255.0
                for ch in range(3):
                    err = float(np.abs(eight[..., ch].mean(axis=0) - truth).max())
                    self.assertLess(err, 0.2, "the mean of what is written leaves the ramp by %.3f of a level" % err)
                plain = float(np.abs(np.round(truth) - truth).max())
                self.assertGreater(plain, 0.4, "(without the noise the same write is %.2f of a level off: a step)" % plain)
                noise = exact[..., 0] - truth[None, :]
                self.assertLessEqual(float(np.abs(noise).max()), 1.0 + 0.05, "one level of noise, no more")
                self.assertGreater(float(np.abs(noise).max()), 0.5, "and a whole level, not the fraction the layer carried in")
                self.assertTrue((exact[..., 0] == exact[..., 1]).all() and (exact[..., 1] == exact[..., 2]).all(), "it has no colour")
                self.assertEqual(float(eight[..., 3].min()), float(eight[..., 3].max()), "alpha is one level everywhere: it is not noise")
                self.assertLessEqual(abs(float(eight[0, 0, 3]) - opacity * 255.0), 0.5 + 1e-3, "and it is the layer's own alpha, rounded")

    def test_dissolve_the_fade_band_itself_has_no_steps(self):
        np, b = self.np, self.bench
        src = b.texture(self.layer(24.0 / 255.0))
        u = self.fade(1.0, band=self.H)                            # the whole height is one eased fade of a dark layer
        eight = b.draw("edge_dissolve.frag.qsb", self.W, self.H, u, {"source": src}, eight_bit=True)
        t = (np.arange(self.H, dtype=np.float64) + 0.5) / self.H
        e = t * t * (3.0 - 2.0 * t)
        truth = 24.0 * e * e
        err = np.abs(eight[..., 0].mean(axis=1) - truth)
        self.assertLess(float(err[truth > 1.5].max()), 0.2, "the eased band follows its curve between the levels")
        self.assertEqual(float(eight[0].max()), 0.0, "and starts at exactly nothing")

    def test_dissolve_full_stays_full_and_the_hole_is_exactly_clear(self):
        b = self.bench
        white = b.texture(self.layer(1.0))
        out = b.draw("edge_dissolve.frag.qsb", self.W, self.H, self.fade(1.0), {"source": white}, eight_bit=True)
        self.assertEqual(float(out[self.BAND + 1:].min()), 255.0)
        u = self.fade(0.6, uHole=(100, 300, 180, 12), uHoleOn=1.0)
        out = b.draw("edge_dissolve.frag.qsb", self.W, self.H, u, {"source": white}, eight_bit=True)
        self.assertEqual(float(out[self.BAND + 1:160, 120:280].max()), 0.0, "inside the hole there is no layer and no noise")
        self.assertGreater(float(out[self.BAND + 1:160, 340:].min()), 140.0, "beside it the layer is there")

    # ── face_fluid ──────────────────────────────────────────────────────────
    def vessel(self, w, h, **over):
        u = {"qt_Opacity": 1.0, "geom": (w, h, 10.0, 0.0), "flow": (0.0, 0.0, 1.0, 0.0),
             "colTop": (0, 0, 0, 0), "colMid": (0, 0, 0, 0), "colDeep": (0, 0, 0, 0), "colSwirlA": (0, 0, 0, 0),
             "colSwirlB": (0, 0, 0, 0), "colBg": (1.0, 1.0, 1.0, 1.0), "colGlass": (0, 0, 0, 0), "extra": (0.0, 0.0, 1.0, 0.0)}
        u.update(over)
        return u

    def test_vessel_outside_the_glass_is_exactly_clear(self):
        b = self.bench
        for scale in (1, 2):
            out = b.draw("face_fluid.frag.qsb", 40 * scale, 100 * scale, self.vessel(40, 100), {}, eight_bit=True)
            for corner in (out[0, 0], out[0, -1], out[-1, 0], out[-1, -1]):
                self.assertEqual(float(corner.max()), 0.0, "the corner outside the rounded glass, at scale %d" % scale)
            self.assertEqual(float(out[50 * scale, 20 * scale, 3]), 255.0, "(and the glass is there)")

    def test_vessel_outline_is_one_screen_pixel_at_any_scale(self):
        np, b = self.np, self.bench
        for scale in (1, 2, 3, 4):
            with self.subTest(scale=scale):
                out = b.draw("face_fluid.frag.qsb", 40 * scale, 100 * scale, self.vessel(40, 100), {})
                row = out[50 * scale, : 20 * scale, 3]                      # mid height, from the left edge to the middle
                soft = int(((row > 0.02) & (row < 0.98)).sum())
                self.assertLessEqual(soft, 1, "the left edge is soft over %d screen pixels at scale %d" % (soft, scale))
                col = out[: 50 * scale, 20 * scale, 3]
                soft = int(((col > 0.02) & (col < 0.98)).sum())
                self.assertLessEqual(soft, 1, "the foot edge is soft over %d screen pixels at scale %d" % (soft, scale))
                # a layout-pixel edge, which is what this was, is `scale` screen pixels wide
                x = (np.arange(20 * scale) + 0.5) / scale
                was = np.clip(0.5 - (np.abs(x - 20.0) - 19.5), 0.0, 1.0)
                self.assertEqual(int(((was > 0.02) & (was < 0.98)).sum()), scale)

    def test_vessel_at_scale_1_is_the_outline_it_was(self):
        np, b = self.np, self.bench
        w, h, r = 40, 100, 10.0
        out = b.draw("face_fluid.frag.qsb", w, h, self.vessel(w, h), {})
        ys, xs = np.mgrid[0:h, 0:w]
        px, py = xs + 0.5 - w / 2.0, ys + 0.5 - h / 2.0
        qx, qy = np.abs(px) - (w / 2.0 - 0.5) + r, np.abs(py) - (h / 2.0 - 0.5) + r
        d = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r
        was = np.clip(0.5 - d, 0.0, 1.0)
        self.assertLess(float(np.abs(out[..., 3] - was).max()), 2e-3, "`inside` is clamp(0.5 - d) again when a screen pixel is a layout pixel")

    def test_vessel_fluid_is_written_without_steps(self):
        np, b = self.np, self.bench
        w, h = 400, 900
        mid, deep = (10 / 255.0,) * 3 + (1.0,), (13 / 255.0,) * 3 + (1.0,)
        u = self.vessel(w, h, geom=(w, h, 4.0, 0.0), flow=(1.0, 0.0, 1.0, 0.0), colTop=mid, colMid=mid, colDeep=deep, colBg=(0, 0, 0, 0))
        eight = b.draw("face_fluid.frag.qsb", w, h, u, {}, eight_bit=True)
        exact = b.draw("face_fluid.frag.qsb", w, h, u, {}) * 255.0
        g = (np.arange(h, dtype=np.float64) + 0.5) / h
        truth = np.where(g < 0.3, 10.0, 10.0 + 3.0 * (g - 0.3) / 0.7)
        rows, cols = slice(8, h - 8), slice(12, w - 12)
        for ch in range(3):
            err = float(np.abs(eight[rows, cols, ch].mean(axis=1) - truth[rows]).max())
            self.assertLess(err, 0.2, "the mean of what is written leaves the fluid's ramp by %.3f of a level" % err)
        self.assertGreater(float(np.abs(np.round(truth) - truth).max()), 0.4, "(the same ramp rounded is a step)")
        noise = exact[rows, cols, 0] - truth[rows, None]
        self.assertLessEqual(float(np.abs(noise).max()), 1.0 + 0.05, "one level of noise, no more")
        self.assertTrue((eight[rows, cols, 0] == eight[rows, cols, 2]).all(), "it has no colour")
        self.assertEqual(float(eight[rows, cols, 3].min()), 255.0, "alpha is not noise")

    def test_vessel_is_finite_with_nothing_set_and_at_every_size(self):
        np, b = self.np, self.bench
        zero = {k: (0.0, 0.0, 0.0, 0.0) if isinstance(v, tuple) else 0.0 for k, v in self.vessel(1, 1).items()}
        self.assertTrue(np.isfinite(b.draw("face_fluid.frag.qsb", 32, 32, zero, {})).all())
        full = dict(flow=(0.6, 3.7, 1.0, 2.2), colTop=(0.5, 0.7, 0.9, 0.95), colMid=(0.2, 0.3, 0.6, 0.85), colDeep=(0.05, 0.02, 0.1, 0.95),
                    colSwirlA=(0.7, 0.5, 0.9, 0.3), colSwirlB=(0.9, 0.9, 1.0, 0.3), colBg=(0.02, 0.0, 0.03, 0.55),
                    colGlass=(0.8, 0.7, 0.9, 0.45), extra=(6.0, 0.18, 1.0, 0.0))
        for w, h, horiz in ((1, 1, 0.0), (3, 2, 1.0), (40, 100, 0.0), (160, 14, 1.0)):
            for scale in (1, 2):
                out = b.draw("face_fluid.frag.qsb", w * scale, h * scale, self.vessel(w, h, geom=(w, h, 10.0, horiz), **full), {})
                self.assertTrue(np.isfinite(out).all(), "%dx%d at scale %d" % (w, h, scale))
                self.assertLessEqual(float(out.max()), 1.0 + 1.0 / 255.0)
                self.assertGreaterEqual(float(out.min()), 0.0)


# ── 4. the real Swirl.qml in the real Quickshell ─────────────────────────────────────────────────────────────────────
ENTRY = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    FloatingWindow {
        visible: true; implicitWidth: 640; implicitHeight: 400; color: "black"
        // the bar's paint as BarSeam hosts it with its air open: the whole width, paintH 168 with 126 of air above
        Swirl { id: paint; anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 294; headroom: 126; openTop: 1
                interactive: false; alwaysAlive: true; batterySaver: false; restOpacity: 1.0; maxStepHz: 60 }
        // the same surface pinned to the tuned grid: what every panel was given before
        Swirl { id: tuned; anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 294; headroom: 126; openTop: 1; dyeNativeMax: 1
                interactive: false; alwaysAlive: false; batterySaver: false }
    }
    // read after 2.5 s, or on a busy machine as soon as the solver has stepped 10 times, 12 s at most: a solver that
    // stands still is still caught, a slow computer is not taken for one
    property int waited: 0
    Timer { interval: 500; repeat: true; running: true; onTriggered: {
        root.waited += interval;
        if (root.waited < 2500 || (paint._stepCount < 10 && root.waited < 12000)) return;
        running = false;
        console.log("T88 " + JSON.stringify({ w: paint.width, h: paint.height, dpr: paint._dpr, sw: paint._panel ? paint._panel.width : 0, px: paint._panelPx, up: paint._dyeUp,
            dyeW: paint._dyeW, dyeH: paint._dyeH, simW: paint._simW, simH: paint._simH, tunedW: tuned._dyeW, tunedH: tuned._dyeH,
            tunedUp: tuned._dyeUp, steps: paint._stepCount, primed: paint._primed, running: paint.running, open: paint._open }));
        Qt.quit(); } }
}
"""


class RealUse(unittest.TestCase):
    """4. Sealed: its own HOME and runtime folder, no session bus, no system bus, a headless compositor of its own."""

    @classmethod
    def setUpClass(cls):
        cls.qs, cls.cage, cls.randr = real("qs"), real("cage"), real("wlr-randr")
        if not (cls.qs and cls.cage and cls.randr):
            raise unittest.SkipTest("SKIPPED, not passed: needs qs, cage and wlr-randr (found: qs %s, cage %s, wlr-randr %s)"
                                    % (cls.qs, cls.cage, cls.randr))
        cls.work = tempfile.mkdtemp(prefix="t88-")
        cls.run_dir = os.path.join(cls.work, "r")
        if len(os.path.join(cls.run_dir, "wayland-0")) > 100:        # a socket path over 107 bytes makes the compositor abort
            cls.run_dir = tempfile.mkdtemp(prefix="t88-", dir="/tmp")
        os.makedirs(cls.run_dir, mode=0o700, exist_ok=True)
        cls.tree = os.path.join(cls.work, "tree", "quickshell")
        shutil.copytree(QS, cls.tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        with open(os.path.join(cls.tree, "zz_t0088.qml"), "w", encoding="utf-8") as f:
            f.write(ENTRY)
        home, stub = os.path.join(cls.work, "h"), os.path.join(cls.work, "bin")
        os.makedirs(os.path.join(home, ".config", "nyxus"))
        os.makedirs(stub)
        with open(os.path.join(home, ".config", "nyxus", "settings.json"), "w", encoding="utf-8") as f:
            json.dump({"schema_version": 5}, f)                       # every setting at its default
        for tool in ("hyprctl", "loginctl", "systemctl", "udevadm", "nyxus-brightness", "nyxus-set-wallpaper"):
            with open(os.path.join(stub, tool), "w", encoding="utf-8") as f:
                f.write("#!/bin/sh\necho '[]'\nexit 0\n" if tool == "hyprctl" else "#!/bin/sh\nexit 0\n")
            os.chmod(os.path.join(stub, tool), 0o755)
        cls.env = {"PATH": "%s%s%s" % (stub, os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": home,
                   "USER": "newuser", "TMPDIR": cls.work, "XDG_RUNTIME_DIR": cls.run_dir, "PYTHONDONTWRITEBYTECODE": "1",
                   "NYXUS_LOOK_SOCK": os.path.join(cls.work, "no-look.sock"),
                   "NYXUS_LOOK_FILE": os.path.join(cls.work, "no-look-state", "look"),
                   "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0088-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0088-bus",
                   "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
                   "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_LOGGING_RULES": "qt.qpa.*=false"}

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.work, ignore_errors=True)
        if not cls.run_dir.startswith(cls.work):
            shutil.rmtree(cls.run_dir, ignore_errors=True)

    def reading(self, mode, scale):
        inner = '"$1" --output HEADLESS-1 --custom-mode "$2" --scale "$3" || exit 9; exec "$4" -p "$5"'
        run = subprocess.run(["timeout", "-k", "5", "60", self.cage, "--", "/bin/sh", "-c", inner, "sh", self.randr, mode, str(scale),
                              self.qs, os.path.join(self.tree, "zz_t0088.qml")], env=self.env, cwd=self.work, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", run.stdout + run.stderr)
        keep = os.environ.get("T0088_KEEP")
        if keep:
            os.makedirs(keep, exist_ok=True)
            with open(os.path.join(keep, "real-use-%s-at-%s.log" % (mode, scale)), "w", encoding="utf-8") as f:
                f.write(log)
        self.assertNotIn("TRIPWIRE", log, "the run reached a real system tool")
        m = re.search(r"T88 (\{.*\})", log)
        self.assertIsNotNone(m, "no reading came back from the %s output at scale %s:\n%s" % (mode, scale, log[-2500:]))
        self.assertNotRegex(log, r"is not a type|is not defined|Cannot assign|Unable to assign", log[-2500:])
        return json.loads(m.group(1))

    def alive(self, r):
        self.assertTrue(r["running"] and r["open"], "the paint is running, on the open-top build, as the bar hosts it")
        self.assertGreaterEqual(r["steps"], 10, "the solver stepped (%d steps)" % r["steps"])
        self.assertTrue(r["primed"], "and its buffers were primed")

    def test_a_1080p_output_is_the_tuned_grid(self):
        r = self.reading("1920x1080", 1)
        self.alive(r)
        self.assertEqual((r["w"], r["h"], r["dpr"], r["sw"], r["px"]), (1920, 294, 1, 1920, 1920))
        self.assertEqual(r["up"], 1)
        self.assertEqual((r["dyeW"], r["dyeH"]), (2304, 354), "the bar's dye on the panel it was tuned on, to the texel")
        self.assertEqual((r["dyeW"], r["dyeH"]), (r["tunedW"], r["tunedH"]))
        self.assertEqual((r["simW"], r["simH"]), (1024, 158))

    def test_a_4k_output_at_scale_2_gets_a_texel_per_device_pixel(self):
        r = self.reading("3840x2160", 2)
        self.alive(r)
        self.assertEqual((r["w"], r["h"], r["dpr"], r["sw"], r["px"]), (1920, 294, 2, 1920, 3840), "the same layout, twice the pixels")
        self.assertEqual((r["tunedW"], r["tunedH"], r["tunedUp"]), (2304, 354, 1), "before: 2304 texels across 3840 pixels")
        self.assertEqual((r["dyeW"], r["dyeH"]), (3840, 590), "now: one for each (the item is 3840 x 588 device pixels)")
        self.assertEqual((r["simW"], r["simH"]), (1024, 158), "the solver's grid is the one it has on a 1080p output")

    def test_a_4k_output_laid_out_3840_wide_gets_a_texel_per_pixel(self):
        r = self.reading("3840x2160", 1)
        self.alive(r)
        self.assertEqual((r["w"], r["h"], r["dpr"], r["sw"], r["px"]), (3840, 294, 1, 3840, 3840))
        self.assertEqual((r["tunedW"], r["tunedH"]), (2304, 177), "before: 0.6 of a texel a pixel, both ways")
        self.assertEqual((r["dyeW"], r["dyeH"]), (3840, 294))
        self.assertEqual((r["simW"], r["simH"]), (1024, 79), "the solver's grid is what the tuned fit gives this shape")


# ── PRP-0158 ─────────────────────────────────────────────────────────────────────────────────────────────────────────
class SkyGround(unittest.TestCase):
    """PRP-0158 is NOT part of what this ticket built. This says which state the tree is in, and never passes for it."""

    def test_the_sky_ground_lift(self):
        sky = qml(read("SkyBehind.qml"))
        self.assertNotIn("plumkey", sky, "SkyBehind.qml has no lift of its own: it is black and the stars")
        self.assertNotIn("ShaderEffect {", sky)
        head = qml(read("Headliner.qml"))
        m = re.search(r"id: skyGlassGround\b(.*?)layer\.effect:", head, flags=re.S)
        self.assertIsNotNone(m, "Headliner.qml no longer has skyGlassGround: re-read PRP-0158 against the new code")
        if "RGBA16F" not in m.group(1) and "RGBA32F" not in m.group(1):
            self.skipTest("PRP-0158 IS STILL OPEN, not passed: Headliner.qml's skyGlassGround lifts an 8-bit layer through "
                          "plumkey.frag (black, then level 9). Neither file is in T-0088's ticket; the fix is one line there "
                          "(layer.format: ShaderEffectSource.RGBA16F).")


# ── 5. before ────────────────────────────────────────────────────────────────────────────────────────────────────────
class Before(unittest.TestCase):
    """5. The swirl tests that were already here (test_fable_swirls_4k.py runs swirl_pressure_bits.py itself)."""

    def run_script(self, path, timeout=900):
        if not os.path.isfile(path):
            self.skipTest("SKIPPED, not passed: %s is not beside this tree" % os.path.relpath(path, REPO))
        env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
        run = subprocess.run([sys.executable, path], capture_output=True, text=True, env=env, timeout=timeout)
        if run.returncode == 77:
            self.skipTest("SKIPPED, not passed: %s said it could not run here (its exit 77)" % os.path.basename(path))
        self.assertEqual(run.returncode, 0, "%s:\n%s\n%s" % (os.path.basename(path), run.stdout[-2500:], run.stderr[-2500:]))
        return run.stdout + run.stderr

    def test_bar_swirl_t0057_still_passes(self):
        self.assertIn("test_bar_swirl_t0057: PASS", self.run_script(os.path.join(REPO, "tests", "test_bar_swirl_t0057.py")))

    def test_fable_swirls_4k_still_passes(self):
        out = self.run_script(os.path.join(HERE, "test_fable_swirls_4k.py"))
        self.assertRegex(out, r"(?m)^OK")

    def test_swirl_pressure_bits_still_passes(self):
        self.assertIn("identical", self.run_script(os.path.join(HERE, "swirl_pressure_bits.py")))


if __name__ == "__main__":
    unittest.main()
