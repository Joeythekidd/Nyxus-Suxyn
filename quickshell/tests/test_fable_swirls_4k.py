#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0086: the Living Paint swirl shaders and the black glass, sharper and without steps, on the layout they had.

Swirl.qml, the Bar files and MbGlass.qml bind these shaders by uniform NAME and sampler NAME and were not changed, so
the first thing checked is that nothing they bind has moved:

  1. layout    every source compiles with qsb, plain and with NYX_OPEN_TOP; the uniform block (every member, its type,
               offset and size, the block's size and binding) and every sampler binding are the ORIGINAL ones, written
               out below as they were read from the packs before this ticket; the packs in the tree are those sources
               built, byte for byte, and build.sh still finds the open-top switch in the four swirl sources.
  2. hazards   in the sources: the guards against a division by nothing, a power of nothing, an unbounded loop and a
               non-finite feedback are where they belong, and every exit of the view is dithered but the reference one.
  3. the GPU   the shipped GLSL 330 (what Qt loads on a desktop) run off screen, no window and no shell: the solver
               passes are handed NaN, infinity and degenerate settings and must write finite numbers; the sharp
               advection must stay inside what it carries; a ramp of three 8-bit levels across the paint, and the
               glass's feather, must come out without steps (the mean of what is written follows the ramp to a fifth
               of a level) while nothing stays exactly nothing and the glass's body stays between its two blacks.
  4. before    the swirl test that was already here (swirl_pressure_bits.py) still passes.

Part 3 and 4 need python-opengl, numpy and a render node; without them they are SKIPPED and say so.
NOT checked here: what reaches the eye on the real bar. That takes the live shell, which a builder does not touch.

Run:  PYTHONDONTWRITEBYTECODE=1 python3 -m unittest quickshell/tests/test_fable_swirls_4k.py
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SHADERS = os.path.normpath(os.path.join(HERE, "..", "shaders"))
QSB = shutil.which("qsb") or "/usr/lib/qt6/bin/qsb"
TARGETS = "300 es,330"                      # build.sh's set for these five
SWIRLS = ("swirl_view", "swirl_splat", "swirl_vorticity", "swirl_advect")
SOURCES = SWIRLS + ("mbglass",)

# The layout Swirl.qml / MbGlass.qml bind, read with `qsb --dump` from the packs as they were BEFORE this ticket
# (ship 368a3b96). name:type@offset+size, in block order; samplers as name:type@binding.
# T-0185, changed: the display shader (swirl_view, both packs) has ONE more member, `contourTint2`, the last of its block
# (a colour of its own for the second contour, for the bar's wine and plum threads). Every member that was there is at
# the offset it had; the block is 16 bytes longer (256 -> 272, 720 -> 736). Swirl.qml hands it over; 0 = as before.
ABI = {
    "swirl_view.frag.qsb": {
        "block": "buf binding=0 set=0 size=272",
        "samplers": "dye:sampler2D@1 bg:sampler2D@2",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 time:float@68+4 cornerRadius:float@72+4 size:vec4@80+16 "
            "look:vec4@96+16 audio:vec4@112+16 base:vec4@128+16 shadow:vec4@144+16 dissolve:vec4@160+16 "
            "filament:vec4@176+16 liquid:vec4@192+16 liquidPool:vec4@208+16 contourTint:vec4@224+16 "
            "refractCfg:vec4@240+16 contourTint2:vec4@256+16"
        ),
    },
    "swirl_view.open.frag.qsb": {
        "block": "buf binding=0 set=0 size=736",
        "samplers": "dye:sampler2D@1 bg:sampler2D@2 vel:sampler2D@3 inlay:sampler2D@4 calm:sampler2D@5 puff:sampler2D@6",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 time:float@68+4 cornerRadius:float@72+4 size:vec4@80+16 "
            "look:vec4@96+16 audio:vec4@112+16 base:vec4@128+16 shadow:vec4@144+16 dissolve:vec4@160+16 "
            "filament:vec4@176+16 liquid:vec4@192+16 liquidPool:vec4@208+16 contourTint:vec4@224+16 "
            "refractCfg:vec4@240+16 tank:vec4@256+16 fogA:vec4@272+16 fogB:vec4@288+16 fogC:vec4@304+16 "
            "fogD:vec4@320+16 fogKey:vec4@336+16 fogAmb:vec4@352+16 fogGlow:vec4@368+16 fogLight:vec4@384+16 "
            "bolt0:vec4@400+16 bolt1:vec4@416+16 fogE:vec4@432+16 boltCol:vec4@448+16 boltCol1:vec4@464+16 "
            "inlayCfg:vec4@480+16 inlayC0:vec4@496+16 inlayC1:vec4@512+16 inlayC2:vec4@528+16 fogQ:vec4@544+16 "
            "fogQ2:vec4@560+16 ribbon:vec4@576+16 ribbonC0:vec4@592+16 ribbonC1:vec4@608+16 fogQ3:vec4@624+16 "
            "inlayBox:vec4@640+16 fogP:vec4@656+16 simTx:vec4@672+16 fogR:vec4@688+16 fogBow:vec4@704+16 "
            "contourTint2:vec4@720+16"
        ),
    },
    "swirl_splat.frag.qsb": {
        "block": "buf binding=0 set=0 size=544",
        "samplers": "uTarget:sampler2D@1",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 mode:float@68+4 aspect:float@72+4 time:float@76+4 "
            "sweep:vec4@80+16 sA0:vec4@96+16 sA1:vec4@112+16 sA2:vec4@128+16 sA3:vec4@144+16 sA4:vec4@160+16 "
            "sA5:vec4@176+16 sB0:vec4@192+16 sB1:vec4@208+16 sB2:vec4@224+16 sB3:vec4@240+16 sB4:vec4@256+16 "
            "sB5:vec4@272+16 sC0:vec4@288+16 sC1:vec4@304+16 sC2:vec4@320+16 sC3:vec4@336+16 sC4:vec4@352+16 "
            "sC5:vec4@368+16 dolA:vec4@384+16 dolB:vec4@400+16 pls:vec4@416+16 r0:vec4@432+16 r1:vec4@448+16 "
            "r2:vec4@464+16 r3:vec4@480+16 r4:vec4@496+16 r5:vec4@512+16 r6:vec4@528+16"
        ),
    },
    "swirl_splat.open.frag.qsb": {
        "block": "buf binding=0 set=0 size=592",
        "samplers": "uTarget:sampler2D@1",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 mode:float@68+4 aspect:float@72+4 time:float@76+4 "
            "sweep:vec4@80+16 sA0:vec4@96+16 sA1:vec4@112+16 sA2:vec4@128+16 sA3:vec4@144+16 sA4:vec4@160+16 "
            "sA5:vec4@176+16 sB0:vec4@192+16 sB1:vec4@208+16 sB2:vec4@224+16 sB3:vec4@240+16 sB4:vec4@256+16 "
            "sB5:vec4@272+16 sC0:vec4@288+16 sC1:vec4@304+16 sC2:vec4@320+16 sC3:vec4@336+16 sC4:vec4@352+16 "
            "sC5:vec4@368+16 dolA:vec4@384+16 dolB:vec4@400+16 pls:vec4@416+16 r0:vec4@432+16 r1:vec4@448+16 "
            "r2:vec4@464+16 r3:vec4@480+16 r4:vec4@496+16 r5:vec4@512+16 r6:vec4@528+16 tank:vec4@544+16 "
            "heat:vec4@560+16 bed:vec4@576+16"
        ),
    },
    "swirl_vorticity.frag.qsb": {
        "block": "buf binding=0 set=0 size=96",
        "samplers": "uVelocity:sampler2D@1 uCurl:sampler2D@2",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 curl:float@68+4 dt:float@72+4 texel:vec4@80+16"
        ),
    },
    "swirl_vorticity.open.frag.qsb": {
        "block": "buf binding=0 set=0 size=148",
        "samplers": "uVelocity:sampler2D@1 uCurl:sampler2D@2 uDye:sampler2D@3",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 curl:float@68+4 dt:float@72+4 texel:vec4@80+16 "
            "tank:vec4@96+16 lift:vec4@112+16 wind:vec4@128+16 time:float@144+4"
        ),
    },
    "swirl_advect.frag.qsb": {
        "block": "buf binding=0 set=0 size=96",
        "samplers": "uVelocity:sampler2D@1 uSource:sampler2D@2",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 dt:float@68+4 dissipation:float@72+4 texel:vec4@80+16"
        ),
    },
    "swirl_advect.open.frag.qsb": {
        "block": "buf binding=0 set=0 size=160",
        "samplers": "uVelocity:sampler2D@1 uSource:sampler2D@2",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 dt:float@68+4 dissipation:float@72+4 texel:vec4@80+16 "
            "tank:vec4@96+16 air:vec4@112+16 flow:vec4@128+16 src:vec4@144+16"
        ),
    },
    "mbglass.frag.qsb": {
        "block": "buf binding=0 set=0 size=208",
        "samplers": "grain:sampler2D@1",
        "members": (
            "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 pad:float@68+4 radius:float@72+4 sink:float@76+4 "
            "inset:float@80+4 bodyA:float@84+4 featherA:float@88+4 blurB:float@92+4 spreadS:float@96+4 "
            "lipPx:float@100+4 thickPx:float@104+4 veil:float@108+4 recFace:float@112+4 meltPx:float@116+4 "
            "e0:float@120+4 base:float@124+4 cut:float@128+4 depth:float@132+4 rim:float@136+4 size:vec2@144+8 "
            "seed:vec2@152+8 shift:vec2@160+8 jet:vec4@176+16 floorC:vec4@192+16"
        ),
    },
}


def packs():
    for name in SOURCES:
        yield name + ".frag", name + ".frag.qsb", ()
        if name in SWIRLS:
            yield name + ".frag", name + ".open.frag.qsb", ("-D", "NYX_OPEN_TOP")


def source(name):
    with open(os.path.join(SHADERS, name + ".frag"), encoding="utf-8") as f:
        return f.read()


def code(text):
    """The source without its comments (a guard quoted in a note is not a guard)."""
    return re.sub(r"//[^\n]*", "", re.sub(r"/\*.*?\*/", "", text, flags=re.S))


def bake(frag, defines, out):
    return subprocess.run([QSB, "--glsl", TARGETS, *defines, "-o", out, os.path.join(SHADERS, frag)],
                          capture_output=True, text=True)


def reflect(pack):
    out = subprocess.run([QSB, "--dump", pack], capture_output=True, text=True, check=True).stdout
    head, _, rest = out.partition("Reflection info: ")
    refl, _ = json.JSONDecoder().raw_decode(rest)
    blocks = refl.get("uniformBlocks", [])
    got = {"targets": [l.split(":", 1)[1].strip() for l in head.splitlines() if l.strip().startswith("Shader ")],
           "inputs": ["%s:%s@%d" % (v["name"], v["type"], v["location"]) for v in refl.get("inputs", [])],
           "outputs": ["%s:%s@%d" % (v["name"], v["type"], v["location"]) for v in refl.get("outputs", [])],
           "blocks": len(blocks),
           "samplers": " ".join("%s:%s@%d" % (s["name"], s["type"], s["binding"])
                                for s in sorted(refl.get("combinedImageSamplers", []), key=lambda s: s["binding"]))}
    if blocks:
        b = blocks[0]
        got["block"] = "%s binding=%d set=%d size=%d" % (b["blockName"], b["binding"], b.get("set", 0), b["size"])
        got["members"] = " ".join("%s:%s@%d+%d" % (m["name"], m["type"], m["offset"], m["size"]) for m in b["members"])
    return got


@unittest.skipUnless(os.path.isfile(QSB) and os.access(QSB, os.X_OK), "qsb (qt6-shadertools) is not installed")
class Layout(unittest.TestCase):
    """1. Nothing the locked QML binds has moved."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="t0086-")
        cls.fresh = {}
        for frag, pack, defines in packs():
            out = os.path.join(cls.tmp.name, pack)
            cls.fresh[pack] = (bake(frag, defines, out), out)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_the_table_names_every_pack_of_the_ticket(self):
        self.assertEqual(sorted(ABI), sorted(pack for _, pack, _ in packs()))

    def test_every_source_compiles_plain_and_open_top(self):
        for pack, (run, out) in self.fresh.items():
            with self.subTest(pack=pack):
                self.assertEqual(run.returncode, 0, "qsb refused it:\n%s%s" % (run.stdout, run.stderr))
                self.assertTrue(os.path.getsize(out) > 0)

    def check(self, pack, path):
        got, want = reflect(path), ABI[pack]
        self.assertEqual(got["blocks"], 1, "one uniform block")
        self.assertEqual(got["block"], want["block"], "the block's name, binding and SIZE")
        self.assertEqual(got["members"].split(), want["members"].split(), "every member: name, type, offset, size")
        self.assertEqual(got["samplers"], want["samplers"], "every sampler's name and binding")
        self.assertEqual(got["inputs"], ["qt_TexCoord0:vec2@0"])
        self.assertEqual(got["outputs"], ["fragColor:vec4@0"])
        self.assertEqual(got["targets"], ["SPIR-V 100 [Standard]", "GLSL 300 es [Standard]", "GLSL 330 [Standard]"])

    def test_a_fresh_build_has_the_original_layout(self):
        for pack, (run, out) in self.fresh.items():
            with self.subTest(pack=pack):
                self.assertEqual(run.returncode, 0, run.stderr)
                self.check(pack, out)

    def test_the_packs_in_the_tree_have_the_original_layout(self):
        for pack in ABI:
            with self.subTest(pack=pack):
                self.check(pack, os.path.join(SHADERS, pack))

    def test_the_packs_in_the_tree_are_these_sources_built(self):
        for pack, (run, out) in self.fresh.items():
            with self.subTest(pack=pack):
                self.assertEqual(run.returncode, 0, run.stderr)
                with open(out, "rb") as a, open(os.path.join(SHADERS, pack), "rb") as b:
                    self.assertEqual(a.read(), b.read(), "%s is stale: run quickshell/shaders/build.sh" % pack)

    def test_build_sh_still_finds_the_open_top_switch(self):
        # build.sh bakes <name>.open.frag.qsb when the source has a line that STARTS with this
        for name in SWIRLS:
            with self.subTest(source=name):
                self.assertRegex(source(name), r"(?m)^#ifdef NYX_OPEN_TOP")
        self.assertNotRegex(source("mbglass"), r"(?m)^#ifdef NYX_OPEN_TOP")
        self.assertFalse(os.path.exists(os.path.join(SHADERS, "mbglass.open.frag.qsb")))

    def test_the_uniform_block_is_declared_once_and_std140_at_binding_0(self):
        for name in SOURCES:
            with self.subTest(source=name):
                self.assertEqual(len(re.findall(r"layout\(std140, binding = 0\) uniform buf \{", source(name))), 1)


class Hazards(unittest.TestCase):
    """2. The guards, in the code (comments stripped)."""

    def test_advect_writes_nothing_non_finite_and_limits_its_sharp_step(self):
        c = code(source("swirl_advect"))
        self.assertEqual(len(re.findall(r"fragColor\s*=", c)), 2, "one write per build")
        self.assertEqual(len(re.findall(r"fragColor\s*=\s*finite\(", c)), 2, "both go through finite()")
        self.assertRegex(c, r"any\(isnan\(v\)\)\s*\|\|\s*any\(isinf\(v\)\)")
        self.assertRegex(c, r"return clamp\(corr, min\(min\(a, b\), min\(c, d\)\), max\(max\(a, b\), max\(c, d\)\)\);",
                         "MacCormack is clamped to the four texels it came from (no new extremes, no ringing)")
        self.assertRegex(c, r"max\(ss, ivec2\(1\)\)", "a size of nothing is not divided by")

    def test_vorticity_cannot_blow_up(self):
        c = code(source("swirl_vorticity"))
        self.assertRegex(c, r"force /= length\(force\) \+ 0\.0001 \+ ", "the length it divides by cannot be 0")
        self.assertRegex(c, r"push \*= min\(1\.0, 500\.0 / max\(length\(push\), 1e-6\)\);", "one step's push is capped")
        self.assertRegex(c, r"if \(any\(isnan\(velocity\)\) \|\| any\(isinf\(velocity\)\)\) velocity = vec2\(0\.0\);")
        self.assertRegex(c, r"clamp\(velocity, -1000\.0, 1000\.0\)", "and the field is still held to +-1000")
        self.assertRegex(c, r"smoothstep\(lift\.z, max\(lift\.w, lift\.z \+ 1e-3\), alt\)", "no smoothstep over an empty band")
        self.assertEqual(len(re.findall(r"texture\(uCurl,", c)), 9, "the gradient reads all eight neighbours")

    def test_splat_cannot_divide_by_nothing_or_loop_without_end(self):
        c = code(source("swirl_splat"))
        self.assertRegex(c, r"dot\(p, p\) / max\(radius, gTexel\)", "a radius of 0 is not divided by")
        self.assertNotRegex(c, r"/ radius\b", "and nowhere else either")
        self.assertRegex(c, r"pow\(max\(clamp\(x, 0\.0, 1\.0\), 1e-6\), sweep\.z\)", "no pow(0, 0)")
        loops = re.findall(r"int N = ([^;]+);", c)
        self.assertTrue(loops and all(l.strip() == "min(int(n), 32)" for l in loops), "every stroke loop is capped: %s" % loops)
        guards = re.findall(r"any\(isnan\((\w+)\)\) \|\| any\(isinf\(\1\)\)", c)
        self.assertEqual(sorted(guards), ["prev", "was"], "the fed-back texel is checked in BOTH builds")

    def test_view_has_no_power_of_a_negative_and_no_empty_division(self):
        c = code(source("swirl_view"))
        self.assertEqual(len(re.findall(r"pow\(max\(raw, 0\.0\), vec3\(1\.12\)\)", c)), 2, "both builds")
        self.assertNotRegex(c, r"pow\((body|raw), vec3\(1\.12\)\)")
        self.assertRegex(c, r"acc\.rgb / max\(acc\.a, 0\.5\)")
        self.assertRegex(c, r"fwidth\(uv\) / max\(size\.zw, vec2\(1e-6\)\)")

    def test_every_exit_of_the_view_is_dithered_but_the_reference_one(self):
        c = code(source("swirl_view"))
        writes = [w.strip() for w in re.findall(r"fragColor\s*=\s*([^;]+);", c)]
        plain = [w for w in writes if "dither" not in w]
        self.assertEqual(sorted(plain), ["vec4(0.0)", "vec4(base.rgb + c, 1.0)"],
                         "undithered: only the reference-exact exit and the empty-field one")
        self.assertEqual(sum("ditherTri(" in w for w in writes), 2, "the paint and the fog")
        self.assertEqual(sum("ditherFlat(" in w for w in writes), 3, "the shadow glow and the liquid sheet's two")
        self.assertRegex(c, r"float ign\(vec2 p\)", "interleaved gradient noise")
        self.assertRegex(c, r"ign\(gl_FragCoord\.xy\)", "fixed to the screen pixel: it has no clock, it cannot crawl")
        self.assertRegex(c, r"sign\(u\) \* \(1\.0 - sqrt\(1\.0 - abs\(u\)\)\)", "triangular")
        self.assertEqual(len(re.findall(r"min\(vec3\(1\.0\), min\(pm, 1\.0 - pm\) \* 255\.0\)", c)), 2,
                         "never larger than the light it is added to, or than the room above it")

    def test_view_keeps_the_reference_exact_mode_out_of_it(self):
        c = code(source("swirl_view"))
        self.assertRegex(c, r"float fine = step\(base\.w, 0\.5\);")
        self.assertRegex(c, r"float fine = \(base\.w > 0\.5 \|\| fogA\.x > 0\.0\) \? 0\.0 : ")
        self.assertEqual(len(re.findall(r"if \(fine \* crisp > 0\.0\) raw = mix\(raw, dyeCrisp\(uv\), fine \* crisp\);", c)), 2)
        self.assertEqual(len(re.findall(r"if \(fine > 0\.0\) c = max\(c \+ 0\.18 \* fine", c)), 2)
        self.assertRegex(c, r"spec \+= fine \* \(")
        self.assertRegex(c, r"if \(look\.w > 0\.0 \|\| base\.w > 0\.5\) \{", "no sheen asked for is still no sheen")
        self.assertRegex(c, r"c \+= spec \* look\.w \* ", "and what there is, is the host's measure of it")

    def test_glass_dithers_its_feather_and_leaves_its_body_alone(self):
        c = code(source("mbglass"))
        self.assertRegex(c, r"col = clamp\(col, lo, jet\.rgb\);", "the body's law: nothing over Jet, nothing under Onyx")
        self.assertRegex(c, r"smoothstep\(0\., \.06, lvl\)", "and no dither on the flat Onyx core")
        self.assertRegex(c, r"if \(d > 0\.\) \{", "the new dither is outside the body only")
        self.assertRegex(c, r"min\(1\., min\(o\.a, 1\. - o\.a\) \* 255\.\)", "never larger than the alpha it is added to")
        self.assertNotIn("texture(grain", c.split("if (d > 0.) {")[1], "nothing behind or beside the glass is sampled for it")
        self.assertEqual(len(re.findall(r"\btexture\w*\(", c)), 1, "the black is still opaque: one texture read, the wear grain")


def gpu():
    """An off-screen GL 3.3 context on a render node (EGL device platform: no window, no session). (gl, np, name) or a reason."""
    os.environ.setdefault("PYOPENGL_PLATFORM", "egl")
    try:
        import numpy as np
        from OpenGL import EGL, GL
        from OpenGL.EGL.EXT.device_base import egl_get_devices
        from OpenGL.EGL.EXT.platform_base import eglGetPlatformDisplayEXT
        from OpenGL.EGL.EXT.platform_device import EGL_PLATFORM_DEVICE_EXT
    except Exception as e:                                    # noqa: BLE001 (any import trouble is a skip, and is said)
        return None, None, "python-opengl / numpy not usable: %s" % e
    try:
        devices = egl_get_devices()
    except Exception as e:                                    # noqa: BLE001
        return None, None, "no EGL device list: %s" % e
    for dev in devices:
        try:
            dpy = eglGetPlatformDisplayEXT(EGL_PLATFORM_DEVICE_EXT, dev, None)
            if not EGL.eglInitialize(dpy, None, None):
                continue
            EGL.eglBindAPI(EGL.EGL_OPENGL_API)
            want = (EGL.EGLint * 5)(EGL.EGL_SURFACE_TYPE, EGL.EGL_PBUFFER_BIT, EGL.EGL_RENDERABLE_TYPE, EGL.EGL_OPENGL_BIT, EGL.EGL_NONE)
            cfg, n = (EGL.EGLConfig * 1)(), EGL.EGLint()
            EGL.eglChooseConfig(dpy, want, cfg, 1, n)
            if not n.value:
                continue
            ctx = EGL.eglCreateContext(dpy, cfg[0], EGL.EGL_NO_CONTEXT, (EGL.EGLint * 5)(0x3098, 3, 0x30FB, 3, EGL.EGL_NONE))
            if ctx and EGL.eglMakeCurrent(dpy, EGL.EGL_NO_SURFACE, EGL.EGL_NO_SURFACE, ctx):
                name = GL.glGetString(GL.GL_RENDERER).decode()
                if "NVIDIA" not in name.upper():              # (the test that was here first uses the AMD node too)
                    return GL, np, name
        except Exception:                                     # noqa: BLE001 (a device that cannot do it is not the one)
            continue
    return None, None, "no render node gave an off-screen GL 3.3 context"


VERT = """#version 330
out vec2 qt_TexCoord0;
void main() { vec2 p = vec2((gl_VertexID & 1) * 2, gl_VertexID & 2); qt_TexCoord0 = p; gl_Position = vec4(p * 2. - 1., 0, 1); }"""


class Bench:
    """The shipped packs' GLSL 330, drawn into an off-screen target."""

    def __init__(self, GL, np):
        self.GL, self.np, self.progs = GL, np, {}
        self.fbo = GL.glGenFramebuffers(1)
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, self.fbo)
        GL.glBindVertexArray(GL.glGenVertexArrays(1))
        GL.glDisable(GL.GL_BLEND)
        GL.glDisable(GL.GL_DITHER)                               # the only dither measured is the shader's own

    def program(self, pack):
        GL = self.GL
        if pack not in self.progs:
            with tempfile.TemporaryDirectory(prefix="t0086-") as d:
                out = os.path.join(d, "f.glsl")
                subprocess.run([QSB, "-x", "glsl,330", "-o", out, os.path.join(SHADERS, pack)], check=True, capture_output=True)
                with open(out, encoding="utf-8") as f:
                    frag = f.read()
            p = GL.glCreateProgram()
            for kind, src in ((GL.GL_VERTEX_SHADER, VERT), (GL.GL_FRAGMENT_SHADER, frag)):
                s = GL.glCreateShader(kind)
                GL.glShaderSource(s, src)
                GL.glCompileShader(s)
                if not GL.glGetShaderiv(s, GL.GL_COMPILE_STATUS):
                    raise AssertionError("%s: the driver refused it: %s" % (pack, GL.glGetShaderInfoLog(s)))
                GL.glAttachShader(p, s)
            GL.glLinkProgram(p)
            if not GL.glGetProgramiv(p, GL.GL_LINK_STATUS):
                raise AssertionError("%s: link: %s" % (pack, GL.glGetProgramInfoLog(p)))
            names = {}
            for i in range(GL.glGetProgramiv(p, GL.GL_ACTIVE_UNIFORMS)):
                name = GL.glGetActiveUniform(p, i)[0]
                name = name.decode() if isinstance(name, bytes) else str(name)
                names[name.split(".")[-1]] = GL.glGetUniformLocation(p, name)
            self.progs[pack] = (p, names)
        return self.progs[pack]

    def texture(self, data, smooth=False, mips=False):
        """data: float32 array (h, w, 4), kept as RGBA32F so NaN and infinity arrive as they are."""
        GL = self.GL
        h, w = data.shape[:2]
        t = GL.glGenTextures(1)
        GL.glBindTexture(GL.GL_TEXTURE_2D, t)
        GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA32F, w, h, 0, GL.GL_RGBA, GL.GL_FLOAT, self.np.ascontiguousarray(data, self.np.float32))
        if mips:
            GL.glGenerateMipmap(GL.GL_TEXTURE_2D)
        lo = GL.GL_LINEAR_MIPMAP_LINEAR if mips else (GL.GL_LINEAR if smooth else GL.GL_NEAREST)
        for key, v in ((GL.GL_TEXTURE_MIN_FILTER, lo), (GL.GL_TEXTURE_MAG_FILTER, GL.GL_LINEAR if smooth or mips else GL.GL_NEAREST),
                       (GL.GL_TEXTURE_WRAP_S, GL.GL_CLAMP_TO_EDGE), (GL.GL_TEXTURE_WRAP_T, GL.GL_CLAMP_TO_EDGE)):
            GL.glTexParameteri(GL.GL_TEXTURE_2D, key, v)
        return t

    def draw(self, pack, w, h, uniforms, textures, eight_bit=False):
        """One full-target draw. Returns float32 (h, w, 4): what was written, or the 8-bit levels when eight_bit."""
        GL, np = self.GL, self.np
        p, names = self.program(pack)
        target = GL.glGenTextures(1)
        GL.glBindTexture(GL.GL_TEXTURE_2D, target)
        if eight_bit:
            GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA8, w, h, 0, GL.GL_RGBA, GL.GL_UNSIGNED_BYTE, None)
        else:
            GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA32F, w, h, 0, GL.GL_RGBA, GL.GL_FLOAT, None)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_NEAREST)
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, self.fbo)
        GL.glFramebufferTexture2D(GL.GL_FRAMEBUFFER, GL.GL_COLOR_ATTACHMENT0, GL.GL_TEXTURE_2D, target, 0)
        if GL.glCheckFramebufferStatus(GL.GL_FRAMEBUFFER) != GL.GL_FRAMEBUFFER_COMPLETE:
            raise AssertionError("the off-screen target is not complete")
        GL.glViewport(0, 0, w, h)
        GL.glUseProgram(p)
        black = self.texture(np.zeros((1, 1, 4), np.float32))
        samplers = [n for n in names if n in textures or n in ("dye", "bg", "vel", "inlay", "calm", "puff", "grain",
                                                               "uVelocity", "uSource", "uCurl", "uDye", "uTarget")]
        for unit, n in enumerate(samplers):
            GL.glActiveTexture(GL.GL_TEXTURE0 + unit)
            GL.glBindTexture(GL.GL_TEXTURE_2D, textures.get(n, black))
            GL.glUniform1i(names[n], unit)
        for n, v in uniforms.items():
            if n not in names:
                continue                                         # (a member the driver dropped as unused)
            v = v if isinstance(v, (tuple, list)) else (v,)
            (GL.glUniform1f, GL.glUniform2f, GL.glUniform3f, GL.glUniform4f)[len(v) - 1](names[n], *[float(x) for x in v])
        GL.glDrawArrays(GL.GL_TRIANGLES, 0, 3)
        if eight_bit:
            px = np.frombuffer(GL.glReadPixels(0, 0, w, h, GL.GL_RGBA, GL.GL_UNSIGNED_BYTE), np.uint8).astype(np.float32)
        else:
            px = np.frombuffer(GL.glReadPixels(0, 0, w, h, GL.GL_RGBA, GL.GL_FLOAT), np.float32)
        GL.glDeleteTextures([target, black])
        return px.reshape(h, w, 4).copy()


class OnTheGpu(unittest.TestCase):
    """3. What the shipped shaders write."""

    @classmethod
    def setUpClass(cls):
        if not (os.path.isfile(QSB) and os.access(QSB, os.X_OK)):
            raise unittest.SkipTest("qsb (qt6-shadertools) is not installed")
        GL, np, name = gpu()
        if GL is None:
            raise unittest.SkipTest("SKIPPED, not passed: " + name)
        cls.np, cls.bench, cls.renderer = np, Bench(GL, np), name
        sys.stderr.write("[the GPU checks run on: %s] " % name)

    # ── the solver: nothing non-finite out, whatever comes in ──────────────
    def poisoned(self, w, h, seed):
        np = self.np
        rng = np.random.default_rng(seed)
        a = (rng.random((h, w, 4), dtype=np.float32) * 2.0 - 1.0) * 40.0
        a[2:6, 2:9] = np.nan
        a[10:13, 20:30] = np.inf
        a[20:23, 5:15] = -np.inf
        a[30:34, 30:40] = 6.0e4
        return a

    def test_the_solver_passes_write_finite_numbers_from_poisoned_fields(self):
        np, b = self.np, self.bench
        w, h = 64, 48
        vel, src, curl = (b.texture(self.poisoned(w, h, s), smooth=True) for s in (1, 2, 3))
        big = b.texture(self.poisoned(160, 96, 4), smooth=True)
        cases = []
        for open_top in (False, True):
            sfx = ".open" if open_top else ""
            for dt in (0.0, 0.016, 1.0e6):
                for degenerate in (True, False):
                    one = 0.0 if degenerate else 1.0
                    cases.append(("swirl_advect%s.frag.qsb" % sfx, {"uVelocity": vel, "uSource": big if dt else src},
                                  {"dt": dt, "dissipation": one * 0.4, "texel": (one / w, one / h, 0, 0),
                                   "tank": (1, 0, h, one), "air": (one, one, one, one), "flow": (one, one, 1.0, 0),
                                   "src": (one / 160, one / 96, one * 160, one * 96)}))
                    cases.append(("swirl_vorticity%s.frag.qsb" % sfx, {"uVelocity": vel, "uCurl": curl, "uDye": src},
                                  {"dt": dt, "curl": 30.0 if not degenerate else 1.0e9, "texel": (one / w, one / h, 0, 0),
                                   "tank": (1, 0, h, 1.0), "lift": (one, one, 0.5, 0.5), "wind": (one, one, one, one), "time": 7.0}))
                    u = {"mode": one, "aspect": one * 4.0, "time": 3.0, "sweep": (0, 1, 0.0 if degenerate else 2.2, one),
                         "dolA": (0.5, 0.5, one, 0), "dolB": (0.0, one, one, one), "pls": (0.5, 0.5, one, 0.0),
                         "tank": (1, 0, h, one), "heat": (one, one, one, one), "bed": (one, one, one, one)}
                    for i in range(6):
                        u["sA%d" % i] = (0.2, 0.3, 0.8, 0.6)
                        u["sB%d" % i] = (1.0e9 if degenerate else 6.0, 0.0 if degenerate else 0.004, 300.0, -200.0)
                        u["sC%d" % i] = (0.5, float(i), one, one)
                    for i in range(7):
                        u["r%d" % i] = (one * 0.5, one * 0.2, one * 0.9, one)
                    cases.append(("swirl_splat%s.frag.qsb" % sfx, {"uTarget": src}, u))
        for pack, tex, uniforms in cases:
            with self.subTest(pack=pack, dt=uniforms.get("dt"), mode=uniforms.get("mode")):
                out = b.draw(pack, w, h, dict(uniforms, qt_Opacity=1.0), tex)
                bad = int((~np.isfinite(out)).sum())
                self.assertEqual(bad, 0, "%d non-finite values written" % bad)

    def test_the_solver_passes_are_finite_with_every_uniform_unset(self):
        np, b = self.np, self.bench
        clean = b.texture(np.random.default_rng(9).random((48, 64, 4), dtype=np.float32), smooth=True)
        for _, pack, _ in packs():
            if pack.startswith("swirl_view") or pack.startswith("mbglass"):
                continue
            with self.subTest(pack=pack):
                out = b.draw(pack, 64, 48, {}, {n: clean for n in ("uVelocity", "uSource", "uCurl", "uDye", "uTarget")})
                self.assertTrue(np.isfinite(out).all())

    def test_sharp_advection_stays_inside_what_it_carries(self):
        np, b = self.np, self.bench
        rng = np.random.default_rng(5)
        w, h, sw, sh = 64, 48, 160, 120
        v = np.zeros((h, w, 4), np.float32)
        v[..., :2] = (rng.random((h, w, 2), dtype=np.float32) * 2.0 - 1.0) * 30.0
        s = np.zeros((sh, sw, 4), np.float32)
        s[..., :3] = (rng.random((sh, sw, 3), dtype=np.float32) > 0.6) * 1.0      # hard edges: the worst case for ringing
        s[..., 3] = 1.0
        vel, dye = b.texture(v, smooth=True), b.texture(s, smooth=True)
        common = {"dt": 0.016, "dissipation": 0.0, "texel": (1.0 / w, 1.0 / h, 0, 0), "qt_Opacity": 1.0}
        plain = b.draw("swirl_advect.frag.qsb", sw, sh, common, {"uVelocity": vel, "uSource": dye})
        opened = b.draw("swirl_advect.open.frag.qsb", sw, sh, dict(common, tank=(1, 0, sh, 0), flow=(0, 0, 1.0, 0),
                                                                   src=(1.0 / sw, 1.0 / sh, sw, sh)), {"uVelocity": vel, "uSource": dye})
        soft = b.draw("swirl_advect.open.frag.qsb", sw, sh, dict(common, tank=(1, 0, sh, 0), flow=(0, 0, 0.0, 0),
                                                                 src=(1.0 / sw, 1.0 / sh, sw, sh)), {"uVelocity": vel, "uSource": dye})
        for name, out in (("plain", plain), ("open", opened)):
            with self.subTest(build=name):
                self.assertTrue(np.isfinite(out).all())
                self.assertGreaterEqual(float(out[..., :3].min()), 0.0, "no dye under nothing")
                self.assertLessEqual(float(out[..., :3].max()), 1.0 + 1e-6, "no dye over the most there was")
        # the plain build's dye pass (a source finer than the velocity) now takes the same sharp step the open one does
        self.assertLess(float(np.abs(plain - opened).max()), 1e-5)
        # and sharp IS sharper: it keeps more of the hard edges' contrast than the first-order step
        self.assertGreater(float(opened[..., :3].var()), float(soft[..., :3].var()) * 1.02)
        # a velocity pass (source and velocity the same grid) is still the first-order step, to the bit
        same = b.texture(v, smooth=True)
        first = b.draw("swirl_advect.frag.qsb", w, h, common, {"uVelocity": vel, "uSource": same})
        ref = b.draw("swirl_advect.open.frag.qsb", w, h, dict(common, tank=(1, 0, h, 0), flow=(0, 0, 0, 0), src=(1.0 / w, 1.0 / h, w, h)),
                     {"uVelocity": vel, "uSource": same})
        self.assertEqual(float(np.abs(first - ref).max()), 0.0)

    # ── the view: no steps, and nothing stays nothing ──────────────────────
    W, H = 512, 256

    def ramp(self):
        np = self.np
        d = np.zeros((self.H, self.W, 4), np.float32)
        d[..., :3] = np.linspace(0.020, 0.032, self.W, dtype=np.float32)[None, :, None]   # about three 8-bit levels of paint
        d[..., 3] = 1.0
        return d

    def view_uniforms(self, open_top):
        u = {"qt_Opacity": 1.0, "time": 12.0, "cornerRadius": 0.0, "size": (self.W, self.H, 1.0 / self.W, 1.0 / self.H),
             "look": (1.0, 0.4, 1.0, 0.0), "base": (0, 0, 0, 0)}
        if open_top:
            u["tank"] = (1.0, 0.0, float(self.H), 0.0)
        return u

    def assert_no_steps(self, eight, exact, what):
        """eight: the 8-bit levels written; exact: the same draw into a float target, in levels. Both (rows, cols)."""
        np = self.np
        truth = exact.mean(axis=0)                               # the dither is zero-mean down a column
        self.assertGreater(float(truth.max() - truth.min()), 1.5, "%s: the ramp under test crosses levels" % what)
        would = np.abs(np.round(truth) - truth).max()
        self.assertGreater(float(would), 0.3, "%s: without dither this ramp would land in steps (the check can fail)" % what)
        err = np.abs(eight.mean(axis=0) - truth).max()
        self.assertLess(float(err), 0.2, "%s: the mean of what is written leaves the ramp by %.3f of a level" % (what, err))
        self.assertLessEqual(float(np.abs(eight - exact).max()), 1.0 + 1e-3, "%s: no pixel is moved by more than rounding" % what)

    def test_the_paint_is_written_without_steps(self):
        np, b = self.np, self.bench
        dye = b.texture(self.ramp(), mips=True)
        rows, cols = slice(self.H // 4, 3 * self.H // 4), slice(self.W // 8, 7 * self.W // 8)
        for open_top in (False, True):
            pack = "swirl_view%s.frag.qsb" % (".open" if open_top else "")
            with self.subTest(pack=pack):
                u = self.view_uniforms(open_top)
                eight = b.draw(pack, self.W, self.H, u, {"dye": dye}, eight_bit=True)
                exact = b.draw(pack, self.W, self.H, u, {"dye": dye}) * 255.0
                self.assertTrue(np.isfinite(exact).all())
                for ch in range(3):
                    self.assert_no_steps(eight[rows, cols, ch], exact[rows, cols, ch], "%s channel %d" % (pack, ch))
                noise = exact[rows, cols, 0] - exact[rows, cols, 0].mean(axis=0)
                self.assertLessEqual(float(np.abs(noise).max()), 1.0 + 0.05, "one level of noise, no more")
                self.assertTrue((exact[rows, cols, 0] == exact[rows, cols, 1]).all(), "the same on every channel: it has no colour")

    def test_an_empty_field_is_exactly_nothing(self):
        np, b = self.np, self.bench
        dye = b.texture(np.zeros((self.H, self.W, 4), np.float32), mips=True)
        for open_top in (False, True):
            pack = "swirl_view%s.frag.qsb" % (".open" if open_top else "")
            for name, extra in (("paint", {}), ("sheen", {"look": (1.0, 0.4, 1.0, 0.6)})):
                with self.subTest(pack=pack, path=name):
                    out = b.draw(pack, self.W, self.H, dict(self.view_uniforms(open_top), **extra), {"dye": dye}, eight_bit=True)
                    self.assertEqual(float(out.max()), 0.0, "black stays black: the dither adds nothing to nothing")

    def test_the_view_is_finite_on_every_path_and_with_nothing_set(self):
        np, b = self.np, self.bench
        rng = np.random.default_rng(11)
        d = rng.random((96, 192, 4), dtype=np.float32) ** 3 * 3.0
        d[40:44, 60:70, :3] = 3.0e4                               # the most the solver lets through
        dye, bg = b.texture(d, mips=True), b.texture(rng.random((32, 32, 4), dtype=np.float32), smooth=True)
        for open_top in (False, True):
            pack = "swirl_view%s.frag.qsb" % (".open" if open_top else "")
            base = dict(self.view_uniforms(open_top), size=(384, 192, 1.0 / 192, 1.0 / 96))
            paths = {"nothing set": {},
                     "paint": base,
                     "paint, sheen": dict(base, look=(4.0, 0.4, 1.1, 0.8)),
                     "reference": dict(base, base=(0.02, 0.01, 0.03, 1.0), look=(1.0, 1.0, 1.0, 0.5)),
                     "shadow glow": dict(base, shadow=(8.0, 0.8, 1.6, 0.5), contourTint=(0.5, 0.2, 0.6, 0.5)),
                     "liquid": dict(base, liquid=(1.0, 1.4, 0.5, 0.9), liquidPool=(0.3, 0.2, 0.4, 0.6)),
                     "liquid, bent": dict(base, liquid=(1.0, 1.4, 0.5, 0.9), liquidPool=(0.3, 0.2, 0.4, 0.6), refractCfg=(1.0, 6.0, 0.5, 0.2)),
                     "small (the mip chain's turn)": dict(base, size=(48, 24, 1.0 / 192, 1.0 / 96))}
            if open_top:
                paths["open top"] = dict(base, tank=(1.4, 0.4, 192.0, 1.0), fogA=(0.0, 0.5, 0.4, 60.0), fogB=(2.0, 0, 0, 0))
                paths["fog"] = dict(base, tank=(1.4, 0.4, 192.0, 1.0), fogA=(1.0, 0.5, 0.4, 60.0), fogB=(2.0, 0.5, 0.5, 0.5),
                                    fogKey=(0.6, 0.5, 0.7, 1.0), fogAmb=(0.1, 0.05, 0.12, 1.0), fogC=(0.2, 0.5, 0.5, 0.5))
            for name, u in paths.items():
                with self.subTest(pack=pack, path=name):
                    out = b.draw(pack, 384, 192, u, {"dye": dye, "bg": bg, "vel": dye, "inlay": bg, "calm": bg, "puff": bg})
                    bad = int((~np.isfinite(out)).sum())
                    self.assertEqual(bad, 0, "%d non-finite values written" % bad)
                    self.assertGreaterEqual(float(out.min()), 0.0, "nothing under black")

    def test_sharper_where_the_dye_is_drawn_at_its_own_size_or_larger(self):
        np, b = self.np, self.bench
        d = np.zeros((64, 128, 4), np.float32)
        d[:, 40:44, :3] = 0.6                                     # one thin ribbon, four texels wide
        d[..., 3] = 1.0
        dye = b.texture(d, mips=True)
        for open_top in (False, True):
            pack = "swirl_view%s.frag.qsb" % (".open" if open_top else "")
            with self.subTest(pack=pack):
                u = dict(self.view_uniforms(open_top), size=(256, 128, 1.0 / 128, 1.0 / 64), look=(1.0, 0.0, 1.0, 0.0))
                if open_top:
                    u["tank"] = (1.0, 0.0, 128.0, 0.0)
                out = b.draw(pack, 256, 128, u, {"dye": dye})[64, :, 0]          # the ribbon, drawn at twice its size
                ref = b.draw(pack, 256, 128, dict(u, base=(0, 0, 0, 1.0)), {"dye": dye})[64, :, 0]   # the reference: bilinear
                self.assertTrue(np.isfinite(out).all())
                self.assertGreater(float(np.abs(np.diff(out)).max()), float(np.abs(np.diff(ref)).max()) * 1.1,
                                   "the ribbon's edge is steeper than the bilinear one")
                self.assertEqual(float(out[:40].max()), 0.0, "and it rings into nothing: bare glass beside it stays bare")

    # ── the glass ──────────────────────────────────────────────────────────
    GW, GH, PAD = 640, 400, 160
    JET, ONYX = (14, 12, 17), (5, 4, 7)

    def glass(self, **over):
        u = {"qt_Opacity": 1.0, "pad": self.PAD, "radius": 18.0, "sink": 0.0, "inset": 0.0, "bodyA": 1.0, "featherA": 0.55,
             "blurB": 150.0, "spreadS": 0.0, "lipPx": 16.0, "thickPx": 13.0, "veil": 0.40, "recFace": 0.40, "meltPx": 3.0,
             "size": (self.GW, self.GH), "shift": (-3.0, 0.0), "jet": tuple(c / 255.0 for c in self.JET) + (1.0,),
             "floorC": tuple(c / 255.0 for c in self.ONYX) + (1.0,)}
        u.update(over)
        return u

    def test_the_glass_feather_has_no_steps_and_the_body_keeps_its_two_blacks(self):
        np, b = self.np, self.bench
        eight = b.draw("mbglass.frag.qsb", self.GW, self.GH, self.glass(), {}, eight_bit=True)
        exact = b.draw("mbglass.frag.qsb", self.GW, self.GH, self.glass(), {}) * 255.0
        self.assertTrue(np.isfinite(exact).all())
        P = self.PAD
        # the body, right up to its edge, as two bands that leave out only the four rounded corners
        for body in (eight[P + 1:self.GH - P - 1, P + 20:self.GW - P - 20], eight[P + 20:self.GH - P - 20, P + 1:self.GW - P - 1]):
            self.assertTrue((body[..., 3] == 255).all(), "the body is opaque")
            for ch in range(3):
                self.assertLessEqual(float(body[..., ch].max()), self.JET[ch], "no pixel of the body over Jet (channel %d)" % ch)
                self.assertGreaterEqual(float(body[..., ch].min()), self.ONYX[ch], "none under Onyx (channel %d)" % ch)
        # the feather: the band left of the body, well clear of the edge's melt and of the item's own border
        rows, cols = slice(P + 20, self.GH - P - 20), slice(12, P - 12)
        self.assert_no_steps(eight[rows, cols, 3], exact[rows, cols, 3], "the feather's alpha")
        self.assertLessEqual(float(np.abs(exact[rows, cols, 3] - exact[rows, cols, 3].mean(axis=0)).max()), 0.5 + 0.02,
                             "half a level of noise, no more")
        rgb, a = eight[rows, cols, :3], eight[rows, cols, 3:4]
        self.assertTrue((rgb <= np.ceil(a * (np.array(self.JET, np.float32) / 255.0)) + 1).all(), "the feather is no lighter than Jet")

    def test_the_glass_with_no_feather_writes_nothing_outside_and_is_finite_unset(self):
        np, b = self.np, self.bench
        out = b.draw("mbglass.frag.qsb", self.GW, self.GH, self.glass(featherA=0.0), {}, eight_bit=True)
        P = self.PAD
        self.assertEqual(float(out[:, :P - 12].max()), 0.0, "no feather asked for: still nothing there")
        self.assertTrue(np.isfinite(b.draw("mbglass.frag.qsb", 64, 64, {}, {})).all(), "every uniform unset")
        worn = b.draw("mbglass.frag.qsb", self.GW, self.GH, self.glass(depth=0.3, e0=0.5, base=0.2, cut=1.0, rim=0.0), {})
        self.assertTrue(np.isfinite(worn).all())


class Before(unittest.TestCase):
    """4. The swirl test that was already in this folder."""

    def test_swirl_pressure_bits_still_passes(self):
        script = os.path.join(HERE, "swirl_pressure_bits.py")
        env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
        run = subprocess.run([sys.executable, "-I", script], capture_output=True, text=True, env=env, timeout=600)
        if run.returncode == 77:
            self.skipTest("SKIPPED, not passed: swirl_pressure_bits.py found no such GPU (its exit 77)")
        self.assertEqual(run.returncode, 0, "swirl_pressure_bits.py:\n%s\n%s" % (run.stdout[-2000:], run.stderr[-2000:]))
        self.assertIn("identical", run.stdout)


if __name__ == "__main__":
    unittest.main()
