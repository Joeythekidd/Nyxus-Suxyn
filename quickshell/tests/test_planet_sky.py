#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0177: the glass planet on the sky (PlanetSky.qml), off unless `sky_planet` is set.

What the parts below prove, from the sources alone:

  1. off      Headliner.qml loads PlanetSky in ONE place, inside a Loader whose `active` is the setting, and the
              setting is read with the default false: with it unset nothing of the planet is made. The sky's own
              star item keeps its three live numbers and its own `active` line.
  2. type     qmldir names PlanetSky (without the line the shell answers "PlanetSky is not a type").
  3. glass    the ball is StartSlab as BarFiveLayer sets it (rich false, floorOn false) with its seam off (T-0194),
              its corner radius is half its width, it is as high as it is wide, and its size comes from the item's
              HEIGHT only, so it is a circle on a 1920x1200 and on a 1920x1080 screen alike.
  4. swirls   the Swirl is the slab's content, in "shadow-bar", with the numbers the owner said yes to on 2026-12-23
              and the bar's numbers of 2026-09-06 for the rest; every property this file sets on the Swirl and on the
              slab is one those components declare (a misspelt property is an error at load, and the planet would not
              appear at all).
  5. rest     the Swirl is put on `hold` when the host says the sky cannot be seen or PowerState is "rest"; its
              battery rule and its stall gate are on; the host passes its own battery switch and quality tier.

  6. switch   2.0 does not offer it (T-0199, owner 2026-12-24: it comes after 2.0). Settings > Wallpaper has no row for
              it and its Reset does not touch the key, so a machine that has `sky_planet` set keeps it; Settings search
              has no entry for it. The sky window that hosts it is still made by the sentence in shell.qml.
  7. lint     Headliner.qml binds its inline components (the pragma), so the three names the planet reads from its
              host are found by the linter as well as by the engine.

  8. pace     T-0194 (the owner 12-24: "swirls are going way to fast"). The ball's own clock, worked out from the
              numbers in the file and from the Swirl's own rules (which are read from Swirl.qml and the two solver
              shaders, so a change there fails here): it runs at a fiftieth of the pace of 12-23, at 20 solver steps
              a second; the push and the paint a step are in the measure of that step on every tier (the same paint
              a second of the ball's clock as on 12-23); the opening keeps the old pace and the ball is not shown
              while it runs (it lasts until the Swirl's own rule frees its resting rate), and is shown at once if
              the Swirl stops before that.
  9. edge     T-0194 ("i dont like that i can see an outline around the whole things"). No seam; one layer effect,
              shaders/planet_limb.frag, whose pack is that source built. On the GPU, with the card as it was
              measured (glass 13, rim 53 on the last pixel, sky 0): no ring of the result is more than a level and a
              half from its neighbour and the last ring holds under a level (and with `limb` 0 the same pack shows
              the old cliff, so the check can fail); the middle is the card bit for bit; outside is exactly nothing;
              the fade uses every level, no bands; `show` 0 writes nothing; a poisoned card writes only numbers.

Part 9's GPU checks need python-opengl with numpy and a render node. Without them they are SKIPPED and say so; a
skip is not a pass.

NOT checked here: the picture. The real Headliner.qml is a layer-shell surface, which the sealed compositor cannot
show; the item was rendered sealed in a plain window over HeadlinerSky (1920x1200 and 1920x1080), held still, and its
load measured beside the plain sky. Those counts are in the ticket's submit note, not in this file.

Run:  python3 quickshell/tests/test_planet_sky.py        (it writes no bytecode, however it is started)
"""
import os
import re
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import test_fable_swirls_4k as base             # noqa: E402 (the off-screen GL bench and the pack reader live there)

QS = os.path.normpath(os.path.join(HERE, ".."))
HAVE_QSB = os.path.isfile(base.QSB) and os.access(base.QSB, os.X_OK)


def read(name):
    with open(os.path.join(QS, name), encoding="utf-8") as f:
        return f.read()


def code(text):
    """the file without its // comments (a number in a comment is not a setting)"""
    return "\n".join(re.sub(r"//.*$", "", ln) for ln in text.splitlines())


def block(text, opener):
    """the braces block that starts at the first `opener {`, braces included"""
    i = text.index(opener)
    j = text.index("{", i)
    depth, k = 0, j
    while True:
        if text[k] == "{":
            depth += 1
        elif text[k] == "}":
            depth -= 1
            if depth == 0:
                return text[i:k + 1]
        k += 1


def assigns(blk):
    """`name: value` pairs written at the top level of a block (children's lines left out)"""
    body = blk[blk.index("{") + 1:blk.rindex("}")]
    out, depth = {}, 0
    for ln in body.splitlines():
        if depth == 0:
            for part in ln.split(";"):
                m = re.match(r"\s*([a-z][A-Za-z0-9_.]*)\s*:\s*(.+?)\s*$", part)
                if m and "{" not in part:
                    out[m.group(1)] = m.group(2)
        depth += ln.count("{") - ln.count("}")
    return out


def declared(name):
    """property names a component file declares at its root"""
    return set(re.findall(r"^\s{4}(?:readonly\s+|default\s+|required\s+)?property\s+(?:alias|[A-Za-z0-9_.<>]+)\s+([A-Za-z_][A-Za-z0-9_]*)",
                          read(name), re.M))


def strings(text, ctx):
    """index entries of one page: (kind, label, sub) from SettingsIndex.qml's `controls` and `readings`"""
    out = []
    for m in re.finditer(r'\{ key: "%s", kind: "(\w+)",\s*label: qsTranslate\("\w+", "((?:[^"\\]|\\.)*)"\),\s*'
                         r'sub: (?:""|qsTranslate\("\w+", "((?:[^"\\]|\\.)*)"\)) \}' % ctx, text):
        out.append((m.group(1), m.group(2), m.group(3) or ""))
    return out


def word_start(text, term):
    """SettingsCatalog._wordStart"""
    at = text.find(term)
    while at > 0:
        if not re.match(r"[a-z0-9]", text[at - 1]):
            return True
        at = text.find(term, at + 1)
    return at == 0


def control_hit(entries, term):
    """SettingsCatalog._controlHit: the best entry of a page for one word, and its score"""
    best, score = None, 0
    for kind, label, sub in entries:
        lab, sb, v = label.lower(), sub.lower(), 0
        if lab.find(term) == 0:
            v = 55
        elif word_start(lab, term):
            v = 45
        elif term in lab:
            v = 12
        elif word_start(sb, term):
            v = 15
        elif term in sb:
            v = 4
        if v > score:
            best, score = label, v
    return best, score


ITEM = {"id", "x", "y", "width", "height", "opacity", "clip", "visible", "z", "anchors.fill", "layer.enabled", "layer.smooth"}
PLANET = code(read("PlanetSky.qml"))
SLAB = block(PLANET, "StartSlab")
SWIRL = block(SLAB, "Swirl")
HEAD = code(read("Headliner.qml"))
WALL = code(read("SetPageWallpaper.qml"))
SHELL = code(read("shell.qml"))

# the owner's yes, 2026-12-23 8:51 PM, to the live window that ran these (the pace is T-0194's: class Pace)
APPROVED = {"shadowGlow": "3", "shadowHaloFloor": "0.02", "shadowFlowLine": "7", "shadowFilamentW": "0.05",
            "shadowFilament": "planet.filament"}
# BarSeam.qml of 2026-09-06, the occluder branch, beat factor 1
BAR = {"paintMode": '"shadow-bar"', "liquidStrength": "0", "sweepLo": "0", "sweepHi": "1.0", "sweepGamma": "1.0",
       "impulseRadius": "0.15", "opacity": "1.0", "exposure": "1.30", "saturation": "1.45", "sheen": "0.12",
       "dissolveH": "0", "ambientVortex": "0.72",
       "ambientCurrentY": "0.0", "ambientEvenSweep": "true", "ambientDye": "0.48", "force": "5600",
       "ambientAmp": "0.86", "pointerForceMul": "1.21", "curlAmp": "1.55", "velocityDecay": "0.12",
       "alwaysAlive": "true", "decayRate": "0.36", "shadowNorm": "1.55", "shadowFilamentT": "0.30", "contourTintAmount": "0",
       "ramp": "PaintMood.ramp"}


class Off(unittest.TestCase):
    def test_loaded_in_one_place_behind_the_setting(self):
        self.assertEqual(len(re.findall(r"\bPlanetSky\b", HEAD)), 1)
        ld = [b for b in re.findall(r"Loader\s*\{", HEAD)]
        self.assertTrue(ld)
        blk = block(HEAD[HEAD.index("readonly property bool skyPlanet"):], "Loader")
        self.assertIn("PlanetSky", blk)
        self.assertEqual(assigns(blk).get("active"), "root.skyPlanet")

    def test_the_setting_is_off_unless_set(self):
        m = re.findall(r'readonly property bool skyPlanet:\s*SettingsStore\.boolValue\("sky_planet",\s*(\w+)\)', HEAD)
        self.assertEqual(m, ["false"])
        self.assertEqual(len(re.findall(r'"sky_planet"', HEAD)), 1)

    def test_the_planet_takes_the_skys_own_word(self):
        a = assigns(block(HEAD, "PlanetSky"))
        self.assertEqual(a.get("active"), "skyItem.active")
        self.assertEqual(a.get("batterySaver"), "root.batterySaver")
        self.assertEqual(a.get("qualityTier"), "root.qualityTier")

    def test_the_star_item_is_as_it_was(self):
        a = assigns(block(HEAD, "HeadlinerSky"))
        self.assertEqual((a.get("twinkleDepth"), a.get("density"), a.get("master")), ("0.45", "1.65", "1.18"))
        self.assertEqual(a.get("active"), "root.windowExposed && !root.coveredByViewport && !root.coveredByWindows")
        self.assertEqual(a.get("restWhenAway"), "true")


class Type(unittest.TestCase):
    def test_qmldir_names_it_once(self):
        lines = [ln for ln in read("qmldir").splitlines() if re.match(r"\s*PlanetSky\s", ln)]
        self.assertEqual([ln.split() for ln in lines], [["PlanetSky", "1.0", "PlanetSky.qml"]])


class Glass(unittest.TestCase):
    def test_the_slab_is_the_bars(self):
        a = assigns(SLAB)
        self.assertEqual((a.get("rich"), a.get("floorOn")), ("false", "false"))

    def test_it_is_a_circle_sized_from_the_height(self):
        a = assigns(SLAB)
        self.assertEqual(a.get("cornerRadius"), "width / 2")
        self.assertEqual(a.get("height"), "width")
        self.assertEqual(a.get("width"), "2 * planet.ballRadius")
        m = re.search(r"readonly property int ballRadius:\s*(.+)", PLANET)
        self.assertIn("planet.radius * planet.height", m.group(1))
        self.assertNotIn("planet.width", m.group(1))

    def test_only_the_slab_and_the_swirl_are_drawn(self):
        made = re.findall(r"^\s*([A-Z][A-Za-z0-9]*)\s*\{", PLANET, re.M)
        self.assertEqual(made, ["Item", "StartSlab", "Swirl"])

    def test_every_slab_property_exists(self):
        have = declared("StartSlab.qml") | ITEM
        self.assertEqual(sorted(k for k in assigns(SLAB) if k not in have), [])


class Swirls(unittest.TestCase):
    def test_it_is_the_slabs_content_cut_to_its_round(self):
        a = assigns(SWIRL)
        self.assertEqual(a.get("anchors.fill"), "parent")
        self.assertEqual(a.get("cornerRadius"), "ball.width / 2")
        self.assertEqual(a.get("opaque"), "false")

    def test_the_approved_numbers(self):
        a = assigns(SWIRL)
        self.assertEqual({k: a.get(k) for k in APPROVED}, APPROVED)
        self.assertRegex(PLANET, r"property real filament:\s*16\b")

    def test_the_bars_numbers(self):
        a = assigns(SWIRL)
        self.assertEqual({k: a.get(k) for k in BAR}, BAR)

    def test_every_swirl_property_exists(self):
        have = declared("Swirl.qml") | ITEM
        self.assertEqual(sorted(k for k in assigns(SWIRL) if k not in have), [])

    def test_the_place_and_size(self):
        for name, val in (("centreX", "0.56"), ("centreY", "0.49"), ("radius", "0.305")):
            self.assertRegex(PLANET, r"property real %s:\s*%s\b" % (name, re.escape(val)))


class Rest(unittest.TestCase):
    def test_hold_when_unseen_or_at_rest(self):
        self.assertRegex(PLANET, r'readonly property bool resting:\s*!planet\.active \|\| PowerState\.level === "rest"')
        a = assigns(SWIRL)
        self.assertEqual(a.get("hold"), "planet.resting")
        self.assertEqual(a.get("stallGate"), "true")

    def test_the_battery_rule_is_on_and_is_the_hosts(self):
        self.assertRegex(PLANET, r"property bool batterySaver:\s*true")
        a = assigns(SWIRL)
        self.assertEqual(a.get("batterySaver"), "planet.batterySaver")
        self.assertEqual(a.get("qualityTier"), "planet.qualityTier")

    def test_power_state_has_the_rest_level(self):
        self.assertRegex(read("PowerState.qml"), r'readonly property string level:.*"rest"')


class Switch(unittest.TestCase):
    """T-0199: no switch is offered in 2.0; the setting itself still works"""

    def test_no_page_offers_it(self):
        pages = [n for n in sorted(os.listdir(QS)) if n.startswith("SetPage") and n.endswith(".qml")]
        self.assertGreater(len(pages), 50)
        for n in pages:
            src = code(read(n))
            self.assertNotIn("sky_planet", src, n)
            self.assertNotRegex(src, r"(?i)glass planet", n)
        self.assertNotIn("planetShows", WALL)

    def test_reset_leaves_a_set_one_alone(self):
        keys = re.search(r"SetResetRow\s*\{[^}]*keys:\s*\[([^\]]*)\]", WALL).group(1)
        self.assertNotIn('"sky_planet"', keys)
        self.assertIn('"sky_mode"', keys)

    def test_search_does_not_lead_to_it(self):
        entries = strings(read("SettingsIndex.qml"), "wallpaper")
        self.assertEqual(control_hit(entries, "sky")[1], 55)              # the control: the page's entries are read
        self.assertEqual([e for e in entries if "planet" in (e[1] + e[2]).lower()], [])
        self.assertNotRegex(read("SettingsIndex.qml"), r"(?i)glass planet")

    def test_the_sky_window_is_made_as_before(self):
        # shell.qml makes the sky window (the planet's host) by this sentence, and by nothing else
        self.assertRegex(SHELL, r"model: \(\(shellRoot\.skyWantsHeadliner \|\| shellRoot\.magmaPlanet\)\s*"
                                r"&& SettingsStore\.loaded\s*&& !shellRoot\.livingWallpaper\)\s*"
                                r"\? Quickshell\.screens : \[\]\s*Headliner \{")
        self.assertRegex(SHELL, r'readonly property bool livingWallpaper: SettingsStore\.boolValue\("living_wallpaper", false\)')
        self.assertRegex(SHELL, r'readonly property bool magmaPlanet: Prefs\.lookSet === "magma"\s*'
                                r'&& Prefs\.layeredWallFg !== ""\s*&& Prefs\.nearPlate')
        self.assertRegex(code(read("Prefs.qml")), r'readonly property bool skyWantsHeadliner: adapter\.sky_mode === "headliner"')


def number(name):
    """a number PlanetSky.qml declares: `property real name: 0.5`"""
    m = re.search(r"property (?:real|int) %s:\s*([0-9.]+)\s*$" % name, PLANET, re.M)
    assert m, "PlanetSky.qml declares no number `%s`" % name
    return float(m.group(1))


def expression(name):
    m = re.search(r"readonly property \w+ %s:\s*(.+?)\s*$" % name, PLANET, re.M)
    assert m, "PlanetSky.qml declares no `%s`" % name
    return m.group(1)


class Pace(unittest.TestCase):
    """8. T-0194: the swirls are slow, and stay the swirls"""

    OLD = 0.5                                   # Swirl.timeScale of 12-23, 60 steps a second: what the owner called too fast

    def clock(self, tier_hz, opening=False):
        """Seconds of the ball's own clock in one real second, the length of one step, and the Swirl's own share
        for a step (`_rateMul`), by the Swirl's rules (asserted in test_the_swirls_rules_are_the_ones_counted_on)."""
        rest_hz = number("restHz")
        rest = (not opening) and tier_hz > rest_hz
        steps = rest_hz if rest else tier_hz
        scale = number("openingSpeed") if opening else number("flowSpeed")
        dt = min(1.0 / steps, 1.0 / 30.0) * scale
        return steps * dt, dt, (tier_hz / rest_hz if rest else 1.0), rest

    def per_step(self, tier_hz, opening=False):
        """PlanetSky's `perStep`, worked out as the file writes it"""
        _, _, _, rest = self.clock(tier_hz, opening)
        pace = number("openingSpeed") if opening else number("flowSpeed")
        return (pace / number("openingSpeed")) * (number("restHz") / 30.0 if rest else 1.0)

    def test_the_swirls_rules_are_the_ones_counted_on(self):
        sw = code(read("Swirl.qml"))
        self.assertIn("root.dt = dt * root.timeScale;", sw, "the clock: a step's own time is its real time by timeScale")
        self.assertIn("const dt = Math.min(root._acc, 1 / 30);", sw, "a step is never longer than 1/30 s")
        self.assertRegex(sw, r"readonly property real _rateMul: _idleRateNow \? maxStepHz / idleStepHz : 1\b")
        self.assertRegex(sw, r"\+ ambientCurrentX \* _rateMul;", "the push a step carries the rate's share")
        self.assertRegex(sw, r"strength: ambientDye \* env \* _rateMul,", "and so does the paint a step")
        self.assertRegex(sw, r"readonly property real _dyeMul: injectGain \* intensity\b")
        self.assertRegex(sw, r"readonly property bool _idleRate: idleStepHz > 0 && maxStepHz > 0 && idleStepHz < maxStepHz\s*"
                             r"&& !busy && !musicActive && _introAt < 0")
        # the solver: paint and push are ADDED a step, and taken away by the second of the step's own time
        splat = base.code(read("shaders/swirl_splat.frag"))
        self.assertIn("acc += g * col * ds;", splat)
        self.assertNotRegex(splat[splat.index("vec3 stroke("):splat.index("vec3 dollop(")], r"\bdt\b", "a stroke is not scaled by the step's time")
        adv = base.code(read("shaders/swirl_advect.frag"))
        self.assertIn("fragColor = finite(res / (1.0 + dissipation * dt));", adv)
        self.assertIn("vec2 coord = uv - dt * vel * texel.xy;", adv)

    def test_the_balls_clock_is_many_times_slower(self):
        self.assertEqual(number("openingSpeed"), self.OLD)
        was = 60 * min(1 / 60.0, 1 / 30.0) * self.OLD           # 0.5 s of its clock a second
        now, _, _, rest = self.clock(60)
        self.assertTrue(rest)
        self.assertAlmostEqual(now, 0.01, places=6)
        self.assertGreaterEqual(was / now, 8.0, '"several times slower" at the least')
        self.assertAlmostEqual(was / now, 50.0, places=3)
        self.assertLessEqual(number("flowSpeed"), 0.25 * 0.4, "and well under the bar smoke's own default dial (bar_fog_speed 0.4)")
        self.assertRegex(code(read("Prefs.qml")), r"Number\(adapter\.bar_fog_speed\) \|\| 0\.4\b")
        # on a slower tier it is never faster than on the full one
        for tier_hz in (30, 15):
            self.assertLessEqual(self.clock(tier_hz)[0], now + 1e-12)

    def test_twenty_steps_a_second_at_rest(self):
        self.assertEqual(number("restHz"), 20)
        a = assigns(SWIRL)
        self.assertEqual(a.get("idleStepHz"), "planet.opening ? 0 : planet.restHz")
        self.assertEqual(a.get("timeScale"), "planet.pace")
        self.assertEqual(expression("pace"), "planet.opening ? planet.openingSpeed : planet.flowSpeed")
        self.assertNotIn("maxStepHz", a, "the tier's own rate is not overruled")
        self.assertIn("idleStepHz", declared("Swirl.qml"))

    def test_push_and_paint_are_in_the_measure_of_the_step(self):
        a = assigns(SWIRL)
        self.assertEqual(a.get("injectGain"), "1.75 * planet.perStep")
        self.assertEqual(a.get("ambientCurrentX"), "0.055 * planet.perStep")
        self.assertEqual(a.get("ambientCurrentY"), "0.0")
        self.assertEqual(expression("restRate"), "!planet.opening && paint.maxStepHz > planet.restHz")
        self.assertEqual(expression("perStep"),
                         "(planet.pace / planet.openingSpeed) * (planet.restRate ? planet.restHz / 30 : 1)")
        # the same paint for a second of the ball's own clock as on 12-23, on every tier's step rate
        for tier_hz in (60, 30, 15):
            with self.subTest(tier_hz=tier_hz):
                _, dt0, mul0, _ = self.clock(tier_hz, opening=True)
                was = self.per_step(tier_hz, opening=True) * mul0 / dt0
                _, dt, mul, _ = self.clock(tier_hz)
                now = self.per_step(tier_hz) * mul / dt
                self.assertEqual(self.per_step(tier_hz, opening=True), 1.0, "the opening is the Swirl of 12-23, number for number")
                self.assertAlmostEqual(now / was, 1.0, places=9)
        # and without the share it would be 50 times the paint (so this check can fail)
        _, dt, mul, _ = self.clock(60)
        _, dt0, _, _ = self.clock(60, opening=True)
        self.assertGreater((1.0 * mul / dt) / (1.0 / dt0), 40.0)

    def test_the_opening_keeps_the_old_pace_out_of_sight(self):
        sw = code(read("Swirl.qml"))
        delay = float(re.search(r"property real introDelay:\s*([0-9.]+)", sw).group(1))
        strokes = float(re.search(r"property real _introT:\s*([0-9.]+)", sw).group(1))
        self.assertGreaterEqual(number("openingFor"), delay + strokes, "the Swirl's wait and its opening strokes")
        # ... and the quiet the Swirl asks for before it takes its resting rate: 2 s of its clock after its last
        # opening drop. Shown earlier, the ball would run 60 steps a second at the slow clock until then.
        bar = sw[sw.index("_introT = 3.4;"):]
        drops = [float(t) for t in re.findall(r"\{ t: ([0-9.]+), x:", bar[:bar.index("property real _introT")])]
        self.assertEqual(len(drops), 3)
        self.assertIn("if (!d.done && t >= d.t) { d.done = true; dropAt(d.x, d.y, introStrength); }", sw)
        self.assertRegex(sw, r"function dropAt\(nx, ny, strength, dirX, dirY\) \{\s*[^}]*?_lastPoke = time;")
        self.assertIn("const idle = root._idleRate && root.time - root._lastPoke > 2.0;", sw)
        quiet = delay + max(drops) * strokes + 2.0
        self.assertGreater(number("openingFor"), quiet, "the resting rate is free the moment the opening is over")
        self.assertLess(number("openingFor"), quiet + 0.5, "and the ball is not kept back longer than that")
        self.assertNotIn("introDelay", assigns(SWIRL))
        self.assertNotIn("introMode", assigns(SWIRL))
        self.assertEqual(expression("opening"), "paint.time < planet.openingFor")
        self.assertEqual(expression("shown"), "!planet.opening || (paint.time > 0 && !paint.running)")
        fx = block(SLAB, "ShaderEffect")
        self.assertRegex(fx, r"property real show:\s*planet\.shown \? 1 : 0\b")
        self.assertRegex(fx, r"Behavior on show \{ NumberAnimation \{ duration: \d+; easing\.type: Easing\.InOutSine \} \}")
        # Reduce motion stops the Swirl after 2.5 real seconds: less than the opening, so `shown` must not wait for it
        self.assertRegex(sw, r"interval: 2500\s*repeat: true\s*running: root\._rm && !root\._floorSpent && root\.running")
        self.assertLess(2.5 * number("openingSpeed"), number("openingFor"))
        for name in ("time", "running", "maxStepHz"):
            self.assertIn(name, declared("Swirl.qml"), "PlanetSky reads paint.%s" % name)


class Edge(unittest.TestCase):
    """9. T-0194: no outline (the words; the picture is class EdgeOnTheGpu)"""

    def test_no_seam_and_one_layer_effect(self):
        a = assigns(SLAB)
        self.assertEqual(a.get("seam"), "false")
        self.assertEqual(a.get("layer.enabled"), "true")
        self.assertEqual(len(re.findall(r"\bShaderEffect \{", PLANET)), 1)
        self.assertEqual(len(re.findall(r"layer\.effect", PLANET)), 1)
        fx = block(SLAB, "ShaderEffect")
        self.assertIn('fragmentShader: Qt.resolvedUrl("shaders/planet_limb.frag.qsb")', fx)
        self.assertRegex(fx, r"property real limb:\s*planet\.limb\b")
        self.assertEqual(number("limb"), 0.5)
        self.assertLess(SLAB.index("layer.effect"), SLAB.index("Swirl {"), "the effect is the slab's: glass and swirls fade together")
        self.assertEqual(SLAB.count("Swirl {"), 1)
        # the edge lights are the slab's own and are not turned up or painted over
        for k in ("edgeGlaze", "edgeEdging", "edgeBleed", "mirrorStrength", "mirrorDepth", "bloomAtRest", "lifted", "focusLevel"):
            self.assertNotIn(k, a)

    def test_the_shader_multiplies_and_paints_nothing(self):
        raw = read("shaders/planet_limb.frag")
        c = base.code(raw)
        self.assertIn("SPDX-License-Identifier: GPL-3.0-or-later", raw)
        self.assertIn("layout(std140, binding = 0) uniform buf {", c)
        self.assertEqual(len(re.findall(r"\buniform\b", c)), 2, "one block and one sampler")
        self.assertRegex(c, r"float face = sqrt\(max\(1\.0 - dot\(p, p\), 0\.0\)\);")
        self.assertRegex(c, r"float m = e \* clamp\(show, 0\.0, 1\.0\) \* qt_Opacity;")
        self.assertRegex(c, r"vec4 c = texture\(source, qt_TexCoord0\) \* m;", "colour and alpha together: what is behind shows through")
        self.assertEqual(len(re.findall(r"\btexture\(", c)), 1, "one read a pixel")
        writes = [w.strip() for w in re.findall(r"fragColor\s*=\s*([^;]+);", c)]
        self.assertEqual(writes, ["vec4(mix(c.rgb, ditherTri(c.rgb), scaled), c.a)"], "one exit, dithered where it was scaled, alpha untouched")
        noise = re.search(r"float ign\(vec2 p\) \{.*?\n\}", base.code(read("shaders/edge_dissolve.frag")), flags=re.S).group(0)
        self.assertIn(re.sub(r"\s+", " ", noise), re.sub(r"\s+", " ", c), "edge_dissolve's own noise, not a second one")

    @unittest.skipUnless(HAVE_QSB, "qsb (qt6-shadertools) is not installed")
    def test_the_pack_is_the_source_built_with_the_block_qt_binds(self):
        pack = os.path.join(QS, "shaders", "planet_limb.frag.qsb")
        got = base.reflect(pack)
        self.assertEqual(got["targets"], ["SPIR-V 100 [Standard]", "GLSL 300 es [Standard]", "GLSL 330 [Standard]"])
        self.assertEqual(got["block"], "buf binding=0 set=0 size=76")
        self.assertEqual(got["members"], "qt_Matrix:mat4@0+64 qt_Opacity:float@64+4 limb:float@68+4 show:float@72+4")
        self.assertEqual(got["samplers"], "source:sampler2D@1")
        with tempfile.TemporaryDirectory(prefix="t0194-") as d:
            out = os.path.join(d, "planet_limb.frag.qsb")
            run = base.bake("planet_limb.frag", (), out)
            self.assertEqual(run.returncode, 0, run.stderr[-2000:])
            with open(out, "rb") as a, open(pack, "rb") as b:
                self.assertEqual(a.read(), b.read(), "planet_limb.frag.qsb in the tree is not planet_limb.frag built")


class EdgeOnTheGpu(unittest.TestCase):
    """9. planet_limb.frag.qsb on the GPU: the card as it was measured goes in, a ball with no edge comes out"""

    PACK = "planet_limb.frag.qsb"
    N = 732                                     # the ball on a 1920x1200 screen (r 366)

    @classmethod
    def setUpClass(cls):
        if not HAVE_QSB:
            raise unittest.SkipTest("qsb (qt6-shadertools) is not installed")
        GL, np, name = base.gpu()
        if GL is None:
            raise unittest.SkipTest("SKIPPED, not passed: " + name)
        cls.GL, cls.np, cls.bench = GL, np, base.Bench(GL, np)
        sys.stderr.write("[the GPU checks run on: %s] " % name)
        n = cls.N
        yy, xx = np.mgrid[0:n, 0:n]
        cls.r = np.hypot(xx + 0.5 - n / 2.0, yy + 0.5 - n / 2.0)
        # THE CARD AS MEASURED on the sealed render of the ball before T-0194 (levels of 255, opaque inside its round):
        # the glass 13.7 / 9.4 / 14.3, its swirls up to 33, the rim light rising over the last 4 px to 53 on the last
        # pixel, nothing outside.
        R = n / 2.0
        card = np.zeros((n, n, 4), np.float32)
        inside = cls.r < R
        body = np.array([14.0, 9.0, 14.0], np.float32)
        card[inside, :3] = body / 255.0
        swirl = 19.0 * (0.5 + 0.5 * np.sin(xx / 23.0) * np.cos(yy / 31.0)) ** 4
        card[..., :3] += (np.round(swirl)[..., None] / 255.0) * inside[..., None]
        for d, lv in ((4, 15.0), (3, 19.0), (2, 26.0), (1, 53.0)):
            ring = (cls.r >= R - d) & (cls.r < R - d + 1)
            card[ring, :3] = lv / 255.0
        card[inside, 3] = 1.0
        cls.card = card
        cls.tex = cls.bench.texture(card)

    def draw(self, limb=0.5, show=1.0, opacity=1.0, eight=True, tex=None):
        return self.bench.draw(self.PACK, self.N, self.N, {"qt_Opacity": opacity, "limb": limb, "show": show},
                               {"source": self.tex if tex is None else tex}, eight_bit=eight)

    def rings(self, out):
        """the mean light of every 1 px ring, from the centre out to 8 px beyond the edge"""
        np = self.np
        lum = out[..., :3].max(axis=2)
        k = np.minimum(self.r.astype(int), self.N // 2 + 8)
        return (np.bincount(k.ravel(), weights=lum.ravel()) / np.maximum(np.bincount(k.ravel()), 1))[:self.N // 2 + 8]

    def test_no_ring_stands_out_and_the_edge_holds_under_a_level(self):
        np, R = self.np, self.N // 2
        prof = self.rings(self.draw())
        step = np.abs(np.diff(prof))
        self.assertLess(float(step[R - 150:].max()), 1.5, "no ring is a level and a half from its neighbour, from the fade's start to the sky")
        self.assertLess(float(prof[R - 1]), 0.5, "the last ring of the ball holds under half a level of 255")
        self.assertLess(float(prof[R - 4:R].max()), 1.0, "where the rim light stood at 53")
        self.assertEqual(float(prof[R:].max()), 0.0, "and the sky begins at exactly nothing")
        self.assertGreater(float(prof[R - 20]), 2.0, "(the ball is still there 20 px in)")
        # the fault it replaces, so this check can fail: the same card through the same pack with no fade
        was = self.rings(self.draw(limb=0.0))
        self.assertGreater(float(np.abs(np.diff(was))[R - 150:].max()), 25.0, "the old cliff")
        self.assertGreater(float(was[R - 1]), 40.0, "the old rim")

    def test_the_middle_is_the_card_bit_for_bit(self):
        np = self.np
        out = self.draw()
        whole = self.r < 0.86 * (self.N / 2.0)                   # the face stands higher than `limb` 0.5 inside 0.866 of the radius
        want = np.round(self.card * 255.0)
        self.assertTrue((out[whole] == want[whole]).all(), "inside 0.86 of the radius nothing is scaled and nothing is dithered")
        self.assertGreater(int(whole.sum()), 300000)

    def test_outside_is_exactly_nothing_and_alpha_follows_the_light(self):
        np = self.np
        out = self.draw(eight=False)
        outside = self.r >= self.N / 2.0 + 0.75
        self.assertEqual(float(np.abs(out[outside]).max()), 0.0)
        band = (self.r > 0.90 * self.N / 2.0) & (self.r < self.N / 2.0 - 12)
        ratio = out[band][:, 3] / self.card[band][:, 3]
        light = out[band][:, :3].max(axis=1) / self.card[band][:, :3].max(axis=1)
        self.assertLess(float(np.abs(ratio - light).max()), 1.2 / 14.0, "light and alpha fall together (to the one level of dither)")
        self.assertTrue(((ratio > 0.0) & (ratio < 1.0)).all(), "the faded part lets what is behind it through")

    def test_the_fade_uses_every_level_and_has_no_bands(self):
        np, R = self.np, self.N / 2.0
        flat = np.zeros_like(self.card)
        flat[self.r < R, :3] = 13.0 / 255.0
        flat[self.r < R, 3] = 1.0
        tex = self.bench.texture(flat)
        eight = self.draw(tex=tex)
        exact = self.draw(tex=tex, eight=False) * 255.0
        used = set(np.unique(eight[..., 0]).astype(int).tolist())
        self.assertEqual(sorted(set(range(0, 14)) - used), [], "a level between black and the glass is never written")
        a, b = self.rings(eight), self.rings(exact)
        self.assertLess(float(np.abs(a - b)[:int(R)].max()), 0.35, "ring for ring the 8-bit write follows the curve")
        # without the dither the same fade lands in steps (so this check can fail)
        m = np.clip(np.sqrt(np.maximum(1.0 - (self.r / R) ** 2, 0.0)) / 0.5, 0.0, 1.0)
        plain = np.round(13.0 * (m * m * (3.0 - 2.0 * m)) ** 2)
        k = np.minimum(self.r.astype(int), int(R) + 7)
        rp = (np.bincount(k.ravel(), weights=plain.ravel()) / np.maximum(np.bincount(k.ravel()), 1))[:int(R)]
        self.assertGreater(float(np.abs(rp - b[:int(R)]).max()), 0.35)

    def test_show_nothing_writes_nothing(self):
        np = self.np
        self.assertEqual(float(self.draw(show=0.0, eight=False).max()), 0.0)
        self.assertEqual(float(self.draw(opacity=0.0, eight=False).max()), 0.0)
        half, full = self.draw(show=0.5, eight=False), self.draw(eight=False)
        mid = self.r < 0.5 * self.N / 2.0
        self.assertLess(float(np.abs(half[mid] - 0.5 * full[mid]).max()) * 255.0, 1.0 + 1e-3, "half shown is half the ball, to its level of dither")
        self.assertTrue((self.draw(show=7.0, eight=False) == full).all(), "and more than shown is shown")

    def test_a_poisoned_card_writes_only_numbers(self):
        np = self.np
        d = np.random.default_rng(194).random((64, 64, 4), dtype=np.float32)
        d[0:8, 0:8] = np.nan
        d[8:16, 0:8] = np.inf
        d[16:24, 0:8] = -3.0
        tex = self.bench.texture(d)
        for limb in (0.5, 0.0, -1.0, float("nan")):
            for show in (1.0, float("nan"), -2.0):
                out = self.bench.draw(self.PACK, 64, 64, {"qt_Opacity": 1.0, "limb": limb, "show": show}, {"source": tex})
                ok = np.ones((64, 64), bool)
                ok[0:24, 0:8] = False
                self.assertEqual(int((~np.isfinite(out[ok])).sum()), 0)


class Lint(unittest.TestCase):
    def test_inline_components_are_bound(self):
        src = read("Headliner.qml")
        self.assertEqual(len(re.findall(r"^pragma ComponentBehavior: Bound$", src, re.M)), 1)
        self.assertLess(src.index("pragma ComponentBehavior: Bound"), re.search(r"^import ", src, re.M).start())


if __name__ == "__main__":
    unittest.main(verbosity=2)
