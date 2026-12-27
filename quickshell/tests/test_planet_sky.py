#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0177: the glass planet on the sky (PlanetSky.qml), off unless `sky_planet` is set.

What the parts below prove, from the sources alone:

  1. off      Headliner.qml loads PlanetSky in ONE place, inside a Loader whose `active` is the setting, and the
              setting is read with the default false: with it unset nothing of the planet is made. The sky's own
              star item keeps its three live numbers and its own `active` line.
  2. type     qmldir names PlanetSky (without the line the shell answers "PlanetSky is not a type").
  3. glass    the ball is StartSlab as BarFiveLayer sets it (rich false, seam true, floorOn false), its corner radius
              is half its width, it is as high as it is wide, and its size comes from the item's HEIGHT only, so it is
              a circle on a 1920x1200 and on a 1920x1080 screen alike.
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

NOT checked here: the picture. The real Headliner.qml is a layer-shell surface, which the sealed compositor cannot
show; the item was rendered sealed in a plain window over HeadlinerSky (1920x1200 and 1920x1080), held still, and its
load measured beside the plain sky. Those counts are in the ticket's submit note, not in this file.

Run:  python3 quickshell/tests/test_planet_sky.py        (it writes no bytecode, however it is started)
"""
import os
import re
import sys
import unittest

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
QS = os.path.normpath(os.path.join(HERE, ".."))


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


ITEM = {"id", "x", "y", "width", "height", "opacity", "clip", "visible", "z", "anchors.fill"}
PLANET = code(read("PlanetSky.qml"))
SLAB = block(PLANET, "StartSlab")
SWIRL = block(SLAB, "Swirl")
HEAD = code(read("Headliner.qml"))
WALL = code(read("SetPageWallpaper.qml"))
SHELL = code(read("shell.qml"))

# the owner's yes, 2026-12-23 8:51 PM, to the live window that ran these
APPROVED = {"shadowGlow": "3", "shadowHaloFloor": "0.02", "shadowFlowLine": "7", "shadowFilamentW": "0.05",
            "shadowFilament": "planet.filament", "timeScale": "planet.flowSpeed"}
# BarSeam.qml of 2026-09-06, the occluder branch, beat factor 1
BAR = {"paintMode": '"shadow-bar"', "liquidStrength": "0", "sweepLo": "0", "sweepHi": "1.0", "sweepGamma": "1.0",
       "impulseRadius": "0.15", "opacity": "1.0", "exposure": "1.30", "saturation": "1.45", "sheen": "0.12",
       "dissolveH": "0", "injectGain": "1.75", "ambientVortex": "0.72", "ambientCurrentX": "0.055",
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
        self.assertEqual((a.get("rich"), a.get("seam"), a.get("floorOn")), ("false", "true", "false"))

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
        self.assertRegex(PLANET, r"property real flowSpeed:\s*0\.5\b")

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


class Lint(unittest.TestCase):
    def test_inline_components_are_bound(self):
        src = read("Headliner.qml")
        self.assertEqual(len(re.findall(r"^pragma ComponentBehavior: Bound$", src, re.M)), 1)
        self.assertLess(src.index("pragma ComponentBehavior: Bound"), re.search(r"^import ", src, re.M).start())


if __name__ == "__main__":
    unittest.main(verbosity=2)
