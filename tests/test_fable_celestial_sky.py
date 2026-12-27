#!/usr/bin/env python3
"""T-0126 Phase 1: the shooting stars of the Headliner sky.

Files: quickshell/shaders/headliner.frag (+ its two .qsb), quickshell/HeadlinerSky.qml, quickshell/Headliner.qml,
quickshell/Screensaver.qml.

What is checked
  The source    the shooting stars are reached only through `uRes.w` (0 from every host until this ticket), there is no
                glow function in them, their three colours are published palette stops, the wake's stones are the crown
                of a round brilliant lit by the head, and the follower of a doublet can be neither parallel to the first
                star nor at its depth.
  The compiled  both .qsb files are what this headliner.frag compiles to, and both carry the gate.
  The host      HeadlinerSky.qml builds the pass only for a host that asks. The desktop and the screensaver's classic sky
                ask; the lock, the greeter and SkyBehind do not. It is drawn only while an event is in flight, with a
                random seed and a calm, irregular wait, and the field's own effect still sends 0.
  The engine    the real HeadlinerSky.qml in Qt's own test runner (offscreen): nothing is built unless asked, the wait is
                within its bounds and never the same twice, an event runs on the frame clock and ends, and all of it
                stops when the sky stops.
  The picture   drawn off-screen from the shader's own portable body: seed 0 is the field without this ticket (to under
                one 8-bit level: see TWO BUILDS below); a pixel that is black in the field and outside the
                event is still exactly 0.0; the light-only pass has alpha 0 and is the difference; nothing is lit before
                an event or after its end; no two seeds give the same star; a wake has white, red-side and blue-side
                flashes in it.

TWO BUILDS. Measured on radeonsi (Mesa): the same star field, compiled inside two programs that differ only in code the
field never runs, comes out up to 2.3e-4 apart in a few hundred pixels, and one program has given two pictures some draws
apart. The likely cause, not confirmed here, is that the driver contracts multiply-adds differently from build to build:
the shader's hashes are fract() of numbers in the tens, so a last-bit change going in is about 1e-4 coming out. That is
the limit of every "same picture" comparison below; the limits used are stated where they are used. Sky.frame() draws
twice, with a pause between, the first time it uses a program at a size.

NOT checked here: the look (that is the Owner's eye, on the proof frames), the frame rate on the panel, and the live shell
(nothing here starts one). The picture tests need PyOpenGL, numpy and an EGL device that is not the NVIDIA card; without
them they are SKIPPED and say so.
"""
import hashlib
import json
import math
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]
QS = REPO / "quickshell"
SHADERS = QS / "shaders"
FRAG = SHADERS / "headliner.frag"
QSB = shutil.which("qsb") or ("/usr/lib/qt6/bin/qsb" if os.path.exists("/usr/lib/qt6/bin/qsb") else None)

RAW = FRAG.read_text(encoding="utf-8")
CODE = "\n".join(re.sub(r"//.*$", "", l).rstrip() for l in RAW.split("\n"))
FLAT = re.sub(r"\s+", " ", CODE)

# the three statements this ticket added to main(); with them removed main() is the one that shipped before it
GATE_DENS = "    if (uRes.w < 0.0) dens = 0.0;\n"
GATE_CALL = ("    if (uRes.w != 0.0)\n"
             "        col += shootingStars(fc, res, gauge, gauge < 1.5 ? 1.0 : 0.0, abs(uRes.w), uTime) * clamp(uLook.z, 0.0, 2.0);\n")
GATE_ALPHA = "    if (uRes.w < 0.0) fragColor.a = 0.0;\n"


def longest_event():
    """seconds an event can last: the follower's latest start, then the slowest crossing and the longest wake of one depth"""
    lag = re.search(r"t - ([0-9.]+) - ([0-9.]+) \* mh\(seed, 1\.0, 0\.0\)", FLAT)
    dur = re.search(r"float dur = mix\(pick3\(cls, [0-9., ]+\), pick3\(cls, ([0-9.]+), ([0-9.]+), ([0-9.]+)\), mh\(seed, k, 3\.0\)\);", FLAT)
    life = re.search(r"float life = pick3\(cls, ([0-9.]+), ([0-9.]+), ([0-9.]+)\);", FLAT)
    return float(lag.group(1)) + float(lag.group(2)) + max(float(d) + float(w) for d, w in zip(dur.groups(), life.groups()))


LONGEST = longest_event()


def qml(name):
    text = (QS / name).read_text(encoding="utf-8")
    return "\n".join(re.sub(r"//.*$", "", l).rstrip() for l in text.split("\n"))


class Source(unittest.TestCase):
    def test_the_only_way_in_is_uRes_w(self):
        for stmt in (GATE_DENS, GATE_CALL, GATE_ALPHA):
            self.assertEqual(RAW.count(stmt), 1, "main() no longer has exactly one: %s" % stmt.strip())
        self.assertEqual(CODE.count("uRes.w"), 4, "uRes.w is read somewhere this test does not know about")
        self.assertEqual(len(re.findall(r"\bshootingStars\(", CODE)), 2, "one definition and one call")
        main = CODE[CODE.index("void main()"):]
        self.assertLess(main.index("vec3 col = FIBRE * min(v, 1.0) * clamp(uLook.z, 0.0, 2.0);"), main.index("if (uRes.w != 0.0)"),
                        "the shooting stars are added after the field is whole")
        self.assertIn("w shooting stars: 0 none, else one event's seed", RAW)

    def test_no_glow_function_in_them(self):
        part = CODE[CODE.index("const vec3 M_ICE"):CODE.index("void main()")]
        for bad in ("exp(", "exp2(", "pow(", "texture(", "textureLod(", "dFdx(", "fwidth(", "sampler"):
            self.assertNotIn(bad, part, "%s in the shooting stars" % bad)

    def test_the_three_colours_are_published_stops(self):
        fixed = json.loads((REPO / "skel/nyxus/accent.json").read_text(encoding="utf-8"))["_palette_fixed"]
        got = re.findall(r"const vec3 (M_\w+)\s*=\s*vec3\(([^)]*)\);\s*//\s*(#[0-9a-fA-F]{6})\s+(\w+)", RAW)
        self.assertEqual([g[0] for g in got], ["M_ICE", "M_GOLD", "M_PLUM"])
        self.assertEqual(len(re.findall(r"const vec3 M_\w+", CODE)), 3, "a colour without a token beside it")
        for name, nums, hexv, token in got:
            with self.subTest(name):
                self.assertEqual(fixed.get(token, "").lower(), hexv.lower(), "%s is not accent.json _palette_fixed.%s" % (hexv, token))
                want = [int(hexv[i:i + 2], 16) / 255.0 for i in (1, 3, 5)]
                for a, b in zip([float(x) for x in nums.split(",")], want):
                    self.assertAlmostEqual(a, b, places=5)

    def test_a_follower_differs_from_the_star_it_follows(self):
        # sometimes, not always; never at the same depth; never parallel; a split second behind
        share = float(re.search(r"if \(mh\(seed, 0\.0, 0\.0\) < ([0-9.]+)\) \{", FLAT).group(1))
        self.assertTrue(1 / 6.5 <= share <= 1 / 4.5, "a follower is for about one event in five or six, not %.2f of them" % share)
        self.assertIn("float c1 = mod(c0 + (mh(seed, 1.0, 1.0) < 0.5 ? 1.0 : 2.0), 3.0);", FLAT)
        self.assertIn("if (k > 0.5) hth = fract(hth + 0.25 + 0.50 * mh(seed, 1.0, 5.0));", FLAT)
        self.assertIn("t - 0.22 - 0.55 * mh(seed, 1.0, 0.0)", FLAT)
        # three depths, each with its own numbers
        self.assertIn("float c0 = r0 < 0.50 ? 0.0 : (r0 < 0.86 ? 1.0 : 2.0);", FLAT)
        self.assertGreaterEqual(FLAT.count("pick3(cls,"), 10)

    def test_the_stones_are_a_brilliants_crown_lit_by_the_head(self):
        # the three rings of the crown: facets round the axis, and the cosine and sine of the standard cut's angles
        rings = re.findall(r"ring\(([0-9.]+), ([0-9.]+), ([0-9.]+), th", FLAT)
        self.assertEqual([r[2] for r in rings], ["8.0", "8.0", "16.0"], "8 stars, 8 mains, 16 upper halves")
        for (c, s, _n), deg in zip(rings, (21.0, 34.5, 42.0)):
            self.assertAlmostEqual(float(c), math.cos(math.radians(deg)), places=4)
            self.assertAlmostEqual(float(s), math.sin(math.radians(deg)), places=4)
        self.assertIn("vec3 d = max(vec3(cb), ring(", FLAT, "the table is the fourth")
        # the lobe is squared seven times, not pow(); the light is the head, the eye looks straight at the screen
        glint = FLAT[FLAT.index("vec3 glint("):FLAT.index("vec3 halfway(")]
        self.assertEqual(glint.count("d *= d;"), 7)
        self.assertIn("return normalize(normalize(vec3(along, -across, up)) + vec3(0.0, 0.0, 1.0));", FLAT)
        self.assertEqual(FLAT.count("halfway(aH - "), 2, "the dust and the brilliants both take their light from the head")
        # fire: red early, blue late, by one small angle
        disp = float(re.search(r"const float DISP = ([0-9.]+);", CODE).group(1))
        self.assertTrue(0.02 <= disp <= 0.2, disp)
        self.assertIn("+ vec3(-DISP, 0.0, DISP)", FLAT)
        # every pixel of the wake is a stone: hashed from its own pixel, no occupancy test in the dust
        dust = FLAT[FLAT.index("vec3 dust("):FLAT.index("vec3 brilliants(")]
        self.assertIn("vec2 gi = floor(fc);", dust)
        self.assertNotIn("occ", dust)

    def test_the_event_has_an_end_and_the_host_knows_it(self):
        end = float(re.search(r"const float EVENT_END = ([0-9.]+);", CODE).group(1))
        self.assertIn("if (t <= 0.0 || t >= EVENT_END) return vec3(0.0);", FLAT)
        host = float(re.search(r"readonly property real eventEnd: ([0-9.]+)", qml("HeadlinerSky.qml")).group(1))
        self.assertEqual(end, host, "HeadlinerSky.qml stops its frames at another moment than the shader's EVENT_END")
        self.assertGreater(end, LONGEST, "an event can still be alight at EVENT_END (its longest case is %.2f s)" % LONGEST)
        self.assertLess(end - LONGEST, 1.0, "the pass would draw a second or more of nothing after every event")


class Compiled(unittest.TestCase):
    def setUp(self):
        if not QSB:
            self.skipTest("qsb (qt6-shadertools) is not on this machine: the compiled shaders were NOT read")

    def test_fresh(self):
        ver = subprocess.run([QSB, "--version"], capture_output=True, text=True).stdout.strip()
        with tempfile.TemporaryDirectory() as td:
            for name, extra in (("headliner.frag.qsb", []), ("headliner.round.frag.qsb", ["-D", "NYX_ROUND_MASK"])):
                out = pathlib.Path(td) / name
                r = subprocess.run([QSB, "--glsl", "300 es,330"] + extra + ["-o", str(out), str(FRAG)],
                                   capture_output=True, text=True, timeout=120, env={"LC_ALL": "C.UTF-8", "PATH": "/usr/bin:/bin"})
                self.assertEqual(r.returncode, 0, "headliner.frag does not compile: %s" % r.stderr[-600:])
                self.assertEqual(r.stderr.strip(), "", "qsb warned")
                if out.read_bytes() != (SHADERS / name).read_bytes():
                    if " 6.12" not in ver:
                        self.skipTest("rebuilt %s differs from the tree under %s (the tree's was built with qsb 6.12): NOT compared" % (name, ver))
                    self.fail("%s in the tree is not what headliner.frag compiles to (%s): run shaders/build.sh" % (name, ver))

    def test_both_carry_the_gate(self):
        for name in ("headliner.frag.qsb", "headliner.round.frag.qsb"):
            with self.subTest(name):
                r = subprocess.run([QSB, "--dump", str(SHADERS / name)], capture_output=True, text=True, timeout=60)
                self.assertEqual(r.returncode, 0, r.stderr[-400:])
                self.assertRegex(r.stdout, r"uRes\.w != 0\.0")
                self.assertGreaterEqual(len(re.findall(r"uRes\.w < 0\.0", r.stdout)), 2)
                self.assertNotIn("exp(", r.stdout)
                got = re.findall(r'"name": "(\w+)",\s*"offset": (\d+),\s*"size": (\d+)', r.stdout)
                self.assertEqual(got[:5], [("qt_Matrix", "0", "64"), ("qt_Opacity", "64", "4"), ("uTime", "68", "4"), ("uRes", "80", "16"),
                                           ("uLook", "96", "16")], "the block HeadlinerSky.qml fills is as it was")


class Host(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sky = re.sub(r"\s+", " ", qml("HeadlinerSky.qml"))
        at = cls.sky.index('Loader { objectName: "shootingStarsPass"')
        cls.before, cls.the_pass = cls.sky[:at], cls.sky[at:]

    def test_a_host_that_does_not_ask_carries_none_of_it(self):
        self.assertIn("property bool shootingStars: false", self.before)
        self.assertTrue(self.the_pass.startswith('Loader { objectName: "shootingStarsPass" anchors.fill: parent active: sky.shootingStars '
                                                 "sourceComponent: Item {"))
        self.assertEqual(self.sky.count("Loader {"), 1)
        for part in ("passWait", "passFx", "FrameAnimation", "Math.random", "-seed"):
            self.assertNotIn(part, self.before, "%s sits outside the Loader: every host would carry it" % part)
            self.assertIn(part, self.the_pass)
        # the field's own effect is the one that shipped: it still sends 0
        self.assertIn("property vector4d uRes: Qt.vector4d(width * _dpr, height * _dpr, 1.0, 0)", self.before)

    def test_who_asks(self):
        hosts = {}
        for p in sorted(QS.rglob("*.qml")):
            text = "\n".join(re.sub(r"//.*$", "", l) for l in p.read_text(encoding="utf-8", errors="replace").split("\n"))
            if "HeadlinerSky {" not in text:
                continue
            name = p.relative_to(QS).as_posix()
            hosts[name] = len(re.findall(r"\bshootingStars: Prefs\.starlightShooting\b", text))
            if not hosts[name]:
                self.assertNotIn("shootingStars", text, "%s names the shooting stars without the switch" % name)
        self.assertEqual(hosts, {"Headliner.qml": 1, "Screensaver.qml": 1, "SkyBehind.qml": 0, "shell.qml": 0, "greeter/Greeter.qml": 0},
                         "the desktop and the screensaver ask, on the starlight_shooting switch; the lock, the greeter and SkyBehind do not")
        users = sorted(p.relative_to(QS).as_posix() for p in QS.rglob("*.qml") if "headliner.frag.qsb" in p.read_text(encoding="utf-8", errors="replace"))
        self.assertEqual(users, ["HeadlinerSky.qml"], "another file loads the sky's shader")
        for name in ("Headliner.qml", "Screensaver.qml"):
            for part in ("FrameAnimation", "passFx", "passWait"):
                self.assertNotIn(part, qml(name), "%s has a piece of the pass in it" % name)

    def test_the_pass_is_the_same_shader_asked_for_light_only(self):
        m = re.search(r"ShaderEffect \{ id: passFx ([^{}]*)\}", self.the_pass)
        self.assertIsNotNone(m, "HeadlinerSky.qml has no passFx")
        for need in ("anchors.fill: parent", "visible: false", "blending: true", "fragmentShader: fx.fragmentShader",
                     "readonly property var mask: sky.cornerMask", "readonly property vector4d uMask: fx.uMask", "property real uTime: 0",
                     "readonly property real _dpr: Screen.devicePixelRatio",
                     "property vector4d uRes: Qt.vector4d(width * _dpr, height * _dpr, 1.0, -seed)",
                     "property vector4d uLook: Qt.vector4d(0, 0, sky.master, 0)"):
            self.assertIn(need, m.group(1))

    def test_nothing_ticks_while_the_sky_is_quiet(self):
        f = self.the_pass
        wait = re.search(r"Timer \{ id: passWait (.*?) \} FrameAnimation", f).group(1)
        for need in ("repeat: false", "running: sky.stepping && !passFx.visible", "onRunningChanged: if (running) interval = pass.quietMs()",
                     "passFx.seed = 1 + Math.random() * 4000;", "passFx.uTime = 0;", "passFx.visible = true;"):
            self.assertIn(need, wait)
        anim = re.search(r"FrameAnimation \{ (.*?) \} ShaderEffect \{ id: passFx", f).group(1)
        for need in ("running: passFx.visible", "passFx.uTime += Math.min(0.05, frameTime);",
                     "if (passFx.uTime >= passFx.eventEnd || !sky.stepping) passFx.visible = false;"):
            self.assertIn(need, anim)
        self.assertEqual(len(re.findall(r"\bFrameAnimation \{", self.sky)), 1)
        self.assertEqual(len(re.findall(r"\bTimer \{", f)), 1, "one single-shot timer holds the pause")
        self.assertNotIn("repeat: true", f)

    def test_the_wait_is_calm_irregular_and_bounded(self):
        m = re.search(r"return Math\.round\((\d+) \+ Math\.min\((\d+), -Math\.log\(1 - Math\.random\(\)\) \* (\d+)\)\);", self.the_pass)
        self.assertIsNotNone(m, "the wait is no longer a floor plus a capped memoryless draw")
        floor_ms, cap_ms, scale_ms = (int(v) for v in m.groups())
        mean_ms = floor_ms + scale_ms * (1.0 - math.exp(-cap_ms / scale_ms))
        # the Owner's numbers, 12-22: 15 s at the least, about 45 s on average, up to 150 s
        self.assertEqual(floor_ms, 15000)
        self.assertEqual(floor_ms + cap_ms, 150000)
        self.assertTrue(43000 <= mean_ms <= 47000, "the average wait is %.1f s" % (mean_ms / 1000))
        self.assertGreaterEqual(scale_ms, floor_ms, "a wait this regular would read as a rhythm")

    def test_the_sky_files_parse(self):
        # Qt 6's qmllint, found the way scripts/lint_gates.py finds it. /usr/bin/qmllint on Arch is Qt 5: it prints nothing
        # even for a syntax error and exits 255 on a Qt 6 pragma, so it is never taken as a pass here.
        lint = None
        for c in filter(None, [os.environ.get("QMLLINT"), "/usr/lib/qt6/bin/qmllint", shutil.which("qmllint6"), "/usr/lib64/qt6/bin/qmllint",
                               shutil.which("qmllint-qt6"), shutil.which("qmllint")]):
            if os.path.exists(c) and re.search(r"qmllint 6\.", subprocess.run([c, "--version"], stdout=subprocess.PIPE,
                                                                             stderr=subprocess.STDOUT, text=True).stdout):
                lint = c
                break
        if not lint:
            self.skipTest("NOT CHECKED, no Qt 6 qmllint on this machine: the three QML files were not parsed")
        said = {}
        for name in ("HeadlinerSky.qml", "Headliner.qml", "Screensaver.qml"):
            r = subprocess.run([lint, "--max-warnings", "-1", "-I", "/usr/lib/qt6/qml", "-I", "/usr/lib64/qt6/qml", "-I", str(QS), str(QS / name)],
                               capture_output=True, text=True, timeout=300)
            said[name] = r.stdout + r.stderr
            self.assertNotRegex(said[name], r"(?m)^Error", "%s does not parse" % name)
        # the pass is a component inside HeadlinerSky.qml that reads the file's own `sky` and `fx`: the file is Bound for that
        self.assertIn("pragma ComponentBehavior: Bound", qml("HeadlinerSky.qml"))
        self.assertNotIn("[unqualified]", said["HeadlinerSky.qml"], "the pass reads an id it is not bound to")


# ── the engine ──────────────────────────────────────────────────────────────────────────────────────────────────────
PASS_CASES = r"""import QtQuick
import QtTest
import "../shell"
Item {
    id: top
    width: 300; height: 100
    HeadlinerSky { id: plain; width: 100; height: 100 }
    HeadlinerSky { id: asked; x: 100; width: 100; height: 100; master: 0.85; shootingStars: true }
    function find(o, name) {
        if (!o) return null;
        if (o.objectName === name) return o;
        const kids = o.data;
        if (kids === undefined) return null;
        for (let i = 0; i < kids.length; ++i) {
            const r = find(kids[i], name);
            if (r) return r;
        }
        return null;
    }
    TestCase {
        name: "ShootingStars"
        when: windowShown
        property var w: null
        property var c: null
        property var fx: null
        function init() {
            Prefs.reducedMotion = false; asked.active = true;
            asked.shootingStars = false; asked.shootingStars = true;      // a fresh pass for each case
            w = top.find(asked, "passWait"); c = top.find(asked, "passClock"); fx = top.find(asked, "passFx");
            verify(w !== null && c !== null && fx !== null);
        }
        function test_1_a_host_that_does_not_ask_has_none_of_it() {
            const ld = top.find(plain, "shootingStarsPass");
            verify(ld !== null);
            verify(ld.item === null);
            verify(top.find(plain, "passFx") === null);
            verify(plain.stepping, "and its sky still twinkles");
        }
        function test_2_it_waits_first_and_draws_nothing() {
            verify(asked.stepping);
            verify(w.running); verify(!w.repeat);
            verify(w.interval >= 15000 && w.interval <= 150000, "the wait is " + w.interval + " ms");
            verify(!fx.visible); verify(!c.running);
        }
        function test_3_no_two_waits_are_alike() {
            let seen = {};
            for (let i = 0; i < 8; ++i) {
                asked.active = false; verify(!w.running);
                asked.active = true; verify(w.running);
                verify(w.interval >= 15000 && w.interval <= 150000, "the wait is " + w.interval + " ms");
                seen[w.interval] = true;
            }
            verify(Object.keys(seen).length >= 6, "8 waits gave " + Object.keys(seen).length + " lengths");
        }
        function test_4_an_event_runs_on_the_frame_clock_and_ends() {
            w.triggered();
            verify(fx.visible); verify(c.running); verify(!w.running);
            verify(fx.seed >= 1 && fx.seed <= 4001);
            fuzzyCompare(fx.uRes.w, -fx.seed, 0.001);
            compare(fx.uRes.z, 1.0);
            compare(fx.uLook.x, 0); compare(fx.uLook.y, 0); fuzzyCompare(fx.uLook.z, 0.85, 0.0001);
            verify(String(fx.fragmentShader).indexOf("shaders/headliner.frag.qsb") > 0, String(fx.fragmentShader));
            tryVerify(function() { return fx.uTime > 0.1; }, 5000, "no frame arrived in 5 s");
            verify(fx.uTime < fx.eventEnd);
            fx.uTime = fx.eventEnd - 0.01;
            tryVerify(function() { return !fx.visible; }, 5000, "the event did not end");
            verify(!c.running);
            verify(w.running, "and the next wait has begun");
        }
        function test_5_it_stops_when_the_sky_stops() {
            w.triggered(); verify(fx.visible);
            Prefs.reducedMotion = true;
            verify(!asked.stepping);
            verify(!w.running, "no wait runs while the sky is still");
            tryVerify(function() { return !fx.visible; }, 5000, "the event went on over a still sky");
            verify(!c.running);
            wait(150); verify(!w.running); verify(!fx.visible);
            Prefs.reducedMotion = false;
            verify(w.running);
        }
        function test_6_a_host_that_stops_asking_has_none_of_it() {
            asked.shootingStars = false;
            verify(top.find(asked, "shootingStarsPass").item === null);
            verify(asked.stepping);
        }
    }
}
"""


class Engine(unittest.TestCase):
    def test_in_the_real_qml_engine(self):
        runner = (shutil.which("qmltestrunner6") or shutil.which("qmltestrunner-qt6")
                  or ("/usr/lib/qt6/bin/qmltestrunner" if os.path.exists("/usr/lib/qt6/bin/qmltestrunner") else None))
        if not runner:
            self.skipTest("NOT CHECKED, Qt 6 qmltestrunner is not installed: the pass was not run in an engine")
        sys.path.insert(0, str(REPO / "tests"))
        from test_power_state_idle import STUBS          # the stand-in singletons HeadlinerSky.qml is already run beside there
        with tempfile.TemporaryDirectory(prefix="t0126.") as tmp:
            root = pathlib.Path(tmp)
            files = {rel: body for rel, body in STUBS.items() if not rel.startswith("tests/")}
            files["tests/tst_pass.qml"] = PASS_CASES
            for rel, body in files.items():
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                (root / rel).write_text(body, encoding="utf-8")
            for name in ("PowerState.qml", "HeadlinerSky.qml"):
                shutil.copy(QS / name, root / "shell" / name)
            shutil.copytree(SHADERS, root / "shell" / "shaders", ignore=lambda d, n: [f for f in n if not f.startswith("headliner")])
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH="", QML2_IMPORT_PATH="")
            r = subprocess.run([runner, "-import", str(root / "imports"), "-input", str(root / "tests/tst_pass.qml")],
                               env=env, capture_output=True, text=True, timeout=180)
        out = r.stdout + r.stderr
        self.assertEqual(r.returncode, 0, out[-6000:])
        passed = re.search(r"Totals: (\d+) passed, 0 failed, 0 skipped", out)
        self.assertIsNotNone(passed, out[-3000:])
        self.assertEqual(int(passed.group(1)), 8, "the six cases and the runner's own two")
        self.assertNotRegex(out, r"(ReferenceError|TypeError|Binding loop|is not a type|Unable to assign|Cannot assign)")


# ── the picture ─────────────────────────────────────────────────────────────────────────────────────────────────────
ADAPT = """#version 330
out vec4 fragColor;
uniform float hTime; uniform vec4 hRes; uniform vec4 hLook;
const float qt_Opacity = 1.0;
vec2 qt_TexCoord0;
#define uTime hTime
#define uRes hRes
#define uLook hLook
#define main headliner_main
"""
TAIL = """
#undef main
void main() {
    qt_TexCoord0 = vec2(gl_FragCoord.x / hRes.x, 1.0 - gl_FragCoord.y / hRes.y);
    headliner_main();
}
"""
VERT = """#version 330
void main() { vec2 p = vec2((gl_VertexID & 1) * 2, gl_VertexID & 2); gl_Position = vec4(p * 2. - 1., 0, 1); }"""


def portable(src):
    """the shader's own body, byte for byte: everything under its PORTABLE BODY marker"""
    return src[src.index("PORTABLE BODY BELOW"):].split("\n", 1)[1]


class Sky:
    """an off-screen GL 3.3 context on any EGL device that is not the NVIDIA card (that one holds the Owner's own models)"""

    def __init__(self):
        os.environ.setdefault("PYOPENGL_PLATFORM", "egl")
        import numpy as np
        from OpenGL import EGL, GL
        from OpenGL.EGL.EXT.device_base import egl_get_devices
        from OpenGL.EGL.EXT.platform_base import eglGetPlatformDisplayEXT
        from OpenGL.EGL.EXT.platform_device import EGL_PLATFORM_DEVICE_EXT
        self.np, self.GL, self.name = np, GL, None
        for dev in egl_get_devices():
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
                    if "NVIDIA" in name.upper():
                        EGL.eglMakeCurrent(dpy, EGL.EGL_NO_SURFACE, EGL.EGL_NO_SURFACE, EGL.EGL_NO_CONTEXT)
                        continue
                    self.name = name
                    break
            except Exception:                                             # noqa: BLE001 (a device that cannot is not the one)
                continue
        if self.name is None:
            raise RuntimeError("no EGL device other than the NVIDIA card gave an off-screen GL 3.3 context")
        self.fbo = GL.glGenFramebuffers(1)
        GL.glBindVertexArray(GL.glGenVertexArrays(1))
        GL.glDisable(GL.GL_DITHER)
        GL.glDisable(GL.GL_BLEND)
        self.progs, self.tex, self.size, self.settled = {}, None, None, set()

    def program(self, body):
        GL = self.GL
        if body not in self.progs:
            p = GL.glCreateProgram()
            for kind, src in ((GL.GL_VERTEX_SHADER, VERT), (GL.GL_FRAGMENT_SHADER, ADAPT + body + TAIL)):
                s = GL.glCreateShader(kind)
                GL.glShaderSource(s, src)
                GL.glCompileShader(s)
                if not GL.glGetShaderiv(s, GL.GL_COMPILE_STATUS):
                    raise RuntimeError("the shader's body does not compile as desktop GLSL: %s" % GL.glGetShaderInfoLog(s))
                GL.glAttachShader(p, s)
            GL.glLinkProgram(p)
            if not GL.glGetProgramiv(p, GL.GL_LINK_STATUS):
                raise RuntimeError("link failed: %s" % GL.glGetProgramInfoLog(p))
            self.progs[body] = p
        return self.progs[body]

    def frame(self, body, W, H, t, seed, look=(0.45, 1.65, 1.18, 0.0)):
        """float32 (H, W, 4), row 0 = top: what the shader wrote at every pixel centre"""
        GL, np = self.GL, self.np
        p = self.program(body)
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, self.fbo)
        if self.size != (W, H):
            if self.tex is not None:
                GL.glDeleteTextures([self.tex])
            self.tex = GL.glGenTextures(1)
            GL.glBindTexture(GL.GL_TEXTURE_2D, self.tex)
            GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA32F, W, H, 0, GL.GL_RGBA, GL.GL_FLOAT, None)
            GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_NEAREST)
            GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_NEAREST)
            GL.glFramebufferTexture2D(GL.GL_FRAMEBUFFER, GL.GL_COLOR_ATTACHMENT0, GL.GL_TEXTURE_2D, self.tex, 0)
            if GL.glCheckFramebufferStatus(GL.GL_FRAMEBUFFER) != GL.GL_FRAMEBUFFER_COMPLETE:
                raise RuntimeError("the off-screen target is not complete")
            self.size = (W, H)
        GL.glViewport(0, 0, W, H)
        GL.glUseProgram(p)
        GL.glUniform1f(GL.glGetUniformLocation(p, "hTime"), float(t))
        GL.glUniform4f(GL.glGetUniformLocation(p, "hRes"), float(W), float(H), 1.0, float(seed))
        GL.glUniform4f(GL.glGetUniformLocation(p, "hLook"), *[float(x) for x in look])
        GL.glClearColor(0, 0, 0, 0)
        GL.glClear(GL.GL_COLOR_BUFFER_BIT)
        GL.glDrawArrays(GL.GL_TRIANGLES, 0, 3)
        GL.glFinish()
        if (body, W, H) not in self.settled:                              # see TWO BUILDS: first use of this program at this size
            self.settled.add((body, W, H))
            time.sleep(0.4)
            GL.glClear(GL.GL_COLOR_BUFFER_BIT)
            GL.glDrawArrays(GL.GL_TRIANGLES, 0, 3)
            GL.glFinish()
        out = np.empty((H, W, 4), np.float32)
        GL.glReadPixels(0, 0, W, H, GL.GL_RGBA, GL.GL_FLOAT, out)
        return out[::-1].copy()


SEEDS = [1.0 + 37.77 * i for i in range(24)]


class Picture(unittest.TestCase):
    W, H = 1920, 1200

    @classmethod
    def setUpClass(cls):
        try:
            cls.sky = Sky()
        except Exception as e:                                            # noqa: BLE001
            raise unittest.SkipTest("NOT CHECKED, no off-screen GL here (%s: %s): the picture tests did not run" % (type(e).__name__, e))
        cls.np = cls.sky.np
        cls.body = portable(RAW)

    def lit(self, img):
        return img[..., :3].max(-1) > 0

    def to8(self, img):
        return (self.np.clip(img[..., :3], 0.0, 1.0) * 255.0 + 0.5).astype(self.np.uint8)

    def test_seed_zero_is_the_field_without_this_ticket(self):
        np = self.np
        before = RAW
        for stmt in (GATE_DENS, GATE_CALL, GATE_ALPHA):
            before = before.replace(stmt, "")
        self.assertNotIn("uRes.w", "\n".join(re.sub(r"//.*$", "", l) for l in before.split("\n")))
        old = portable(before)
        for W, H in ((1920, 1200), (3840, 2400)):
            for t in (0.0, 7.0):
                with self.subTest(size="%dx%d" % (W, H), t=t):
                    a, b = self.sky.frame(old, W, H, t, 0.0), self.sky.frame(self.body, W, H, t, 0.0)
                    self.assertLess(float(np.abs(a - b).max()), 2e-3, "more than half an 8-bit level from the field without this ticket")
                    d8 = np.abs(self.to8(a).astype(np.int16) - self.to8(b).astype(np.int16))
                    self.assertLessEqual(int(d8.max()), 1, "a pixel differs by more than one level at the 8 bits a screen shows")
                    self.assertTrue(bool((b[..., 3] == 1.0).all()), "the field is no longer opaque")
                    self.assertGreater(int(self.lit(b).sum()), 1000, "no stars were drawn: this compared nothing")

    def test_black_stays_black_and_the_pass_is_only_light(self):
        np = self.np
        W, H = 3840, 2400
        stars = self.sky.frame(self.body, W, H, 0.5, 0.0)
        for seed in (2.37, 6.37, 151.08):
            with self.subTest(seed=seed):
                full = self.sky.frame(self.body, W, H, 0.5, seed)
                light = self.sky.frame(self.body, W, H, 0.5, -seed)
                self.assertGreater(int(self.lit(light).sum()), 200, "no shooting star in flight at 0.5 s: this compared nothing")
                self.assertTrue(bool((light[..., 3] == 0.0).all()), "the light-only pass covers something (alpha is not 0)")
                self.assertTrue(bool((full[..., 3] == 1.0).all()))
                void = ~self.lit(stars) & ~self.lit(light)
                self.assertGreater(float(void.mean()), 0.97, "less than 97% of the sky is void")
                self.assertTrue(bool((full[..., :3][void] == 0.0).all()), "a pixel outside the stars and the event is not exactly 0.0")
                # 0.05 of full white, on lights that reach 5. Between two builds (see TWO BUILDS) a stone's spin moves by
                # about 1e-4 and its flash, a 128th power, by up to a few thousandths; a missing or doubled star would be
                # out by 0.5 or more.
                self.assertLess(float(np.abs(full[..., :3] - stars[..., :3] - light[..., :3]).max()), 0.05,
                                "the event over the field is not the field plus the light-only pass")
                self.assertLess(float(self.lit(light).mean()), 0.02, "an event lights more than 2% of the screen: that is not a streak")

    def test_nothing_before_an_event_and_nothing_after_it(self):
        end = float(re.search(r"const float EVENT_END = ([0-9.]+);", CODE).group(1))
        for seed in SEEDS[:16]:
            for t in (0.0, LONGEST + 0.02, end, 100.0):                   # LONGEST: the last moment any event has light in it
                img = self.sky.frame(self.body, self.W, self.H, t, -seed)
                self.assertEqual(int(self.lit(img).sum()), 0, "seed %s still has light at t=%s" % (seed, t))

    def test_no_two_seeds_give_the_same_star(self):
        np = self.np
        rows, seen = [], set()
        for seed in SEEDS:
            img = self.sky.frame(self.body, self.W, self.H, 0.5, -seed)
            m = self.lit(img)
            ys, xs = np.nonzero(m)
            self.assertGreater(len(xs), 8, "seed %s: no star in flight half a second in" % seed)
            seen.add(hashlib.sha256(np.packbits(m).tobytes()).hexdigest())
            pts = np.stack([xs, ys], 1).astype(np.float64)
            c = pts.mean(0)
            w, v = np.linalg.eigh(np.cov((pts - c).T))
            axis = v[:, int(np.argmax(w))]
            along = (pts - c) @ axis
            rows.append((c[0] / self.W, c[1] / self.H, math.degrees(math.atan2(axis[1], axis[0])) % 180.0, float(along.max() - along.min()), len(xs)))
        self.assertEqual(len(seen), len(SEEDS), "two seeds drew the same pixels")
        r = np.array(rows)
        self.assertGreater(float(r[:, 0].std()), 0.12, "the stars all cross the same part of the screen (x)")
        self.assertGreater(float(r[:, 1].std()), 0.10, "the stars all cross the same part of the screen (y)")
        self.assertGreaterEqual(len({int(a // 15) for a in r[:, 2]}), 6, "the headings fall in fewer than 6 of the 12 fifteen-degree bins")
        self.assertGreater(float(r[:, 3].max() / r[:, 3].min()), 1.5, "half a second in, the lit lengths differ by less than 1.5x")
        self.assertGreater(float(r[:, 4].max() / r[:, 4].min()), 4.0, "half a second in, far and close light less than 4x apart")

    def test_a_wake_has_brilliance_and_fire(self):
        np = self.np
        light = self.sky.frame(self.body, 3840, 2400, 1.1, -2.37)[..., :3]
        hi, lo = light.max(-1), light.min(-1)
        flash = hi > 0.5
        self.assertGreater(int(flash.sum()), 1000, "fewer than a thousand stones are flashing in a close star's wake")
        white = flash & (lo > 0.85 * hi)
        red = flash & (light[..., 0] > 1.3 * light[..., 2])
        blue = flash & (light[..., 2] > 1.3 * light[..., 0])
        self.assertGreater(int(white.sum()), 300, "no white return (brilliance)")
        self.assertGreater(int(red.sum()), 100, "no flash caught on its red side (fire)")
        self.assertGreater(int(blue.sum()), 100, "no flash caught on its blue side (fire)")
        # and it is stones, not a glow: most of the lit wake is far darker than its flashes
        lit = hi > 0
        self.assertLess(float(np.median(hi[lit])), 0.25, "the wake's median pixel is bright: that is a band of light, not stones")

    def test_the_same_star_at_1080p_and_at_4k(self):
        np = self.np
        for seed in (2.37, 6.37):
            got = []
            for W, H in ((1920, 1080), (3840, 2160)):
                m = self.lit(self.sky.frame(self.body, W, H, 0.3, -seed))
                ys, xs = np.nonzero(m)
                self.assertGreater(len(xs), 8)
                got.append((xs.mean() / W, ys.mean() / H, len(xs)))
            self.assertAlmostEqual(got[0][0], got[1][0], delta=0.02)
            self.assertAlmostEqual(got[0][1], got[1][1], delta=0.02)
            self.assertGreater(got[1][2], got[0][2], "4K does not have more facets than 1080p")


if __name__ == "__main__":
    unittest.main(verbosity=2)
