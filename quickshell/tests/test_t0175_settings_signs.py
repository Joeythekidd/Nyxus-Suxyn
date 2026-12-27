#!/usr/bin/env python3
"""T-0175 (owner, 2026-12-23, with a picture of the Settings list: "why are some colors and others arent"), as T-0179 left it.

T-0175's rule "every leading symbol in its own strong colour" is WITHDRAWN (owner, the same night, looking at it live: "these
icons dont seem right or look right either", "the icone can go back to how they just were right before the color"). What
this file holds now:
  - a leading symbol (the list at the left, a row, Home, the search, a page's head) is white and asks for no tone;
  - the small symbol of a real thing in a row is white too (T-0179, later the same night: "still see colored little
    icons"); the name map still names the thing, and no "pale" list stands between the two;
  - of what T-0175 gave the pages' own centerpieces, the guard's colour by state stays, and the Magma and older looks as
    they were. The tone table of the small signs went with T-0185 (the owner, 2026-12-24: "every app setting pages
    everything musst match"): the centerpieces and the apps' side lists are white like the rest;
  - T-0184 (the owner, 2026-12-24) took the one strong tone back from the LARGE drawings: they are one family with the
    app icons now, white and silver on a glass tile, and only a guard still asks the map for a colour.
The tests T-0179, T-0184 and T-0185 changed say so in their first line. Usage: python3 -B quickshell/tests/test_t0175_settings_signs.py
"""
import json
import re
import subprocess
import unittest
from pathlib import Path

QS = Path(__file__).resolve().parents[1]
text = lambda n: (QS / n).read_text(encoding="utf-8")


def ink(names, fn="ink"):
    js = re.sub(r"(?m)^\.pragma.*$", "", text("SetThings.js"))
    r = subprocess.run(["node", "-"], input=js + "\nconsole.log(JSON.stringify(%s.map(%s)));" % (json.dumps(names), fn), capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)


class Signs(unittest.TestCase):
    def test_every_symbol_has_a_strong_tone(self):
        """T-0185, changed: it demanded a strong tone for every name (plum for any not listed), and a second case that a
        name stands in one tone only. The owner's words now: every app and page must match, white and silver. So the
        table is gone and no file of the shell asks the map for the colour of a line symbol."""
        js = text("SetThings.js")
        for gone in ("var INK", "function ink(", "function sign(", "function coloured("):
            self.assertNotIn(gone, js)
        for f in sorted(QS.rglob("*.qml")):
            if "tests" in f.parts:
                continue
            src = f.read_text(encoding="utf-8")
            for gone in ("SetThings.ink(", "SetThings.sign(", "SetThings.coloured("):
                self.assertNotIn(gone, src, f.name)

    def test_the_disc_asks_for_it(self):
        """T-0179, changed: it demanded the tone; now the disc asks for none. A symbol that is not a thing is the white house glyph."""
        d = text("SetDisc.qml")
        for gone in ("inked", "inkColor", "houseName", "SetThings.ink", "SetThings.sign", "SetThings.pale", "LookIcons.stop("):
            self.assertNotIn(gone, d, gone)
        self.assertIn("SetGlyph { mx: true; visible: !d.real; anchors.centerIn: parent; size: Math.round(d.size * 0.5); color: Theme.mbW", d)
        self.assertIn("return SetIcons.glyphSmUrl(g, String(Theme.swBase));", d)          # under 21 px: the base ink, as before the colour
        self.assertEqual(d.count("glyphSmUrl("), 1)

    def test_every_large_drawing_has_a_tone(self):
        """T-0184, changed: it demanded one strong tone for every large drawing (plum for most). The owner's words now: one
        set, white and silver, colour only where it means something. So the map gives a large drawing no tone, a guard
        apart, and the house line drawing (Magma's) is white light alone again."""
        art = text("SetHeroArt.js")
        kinds = re.findall(r"(?m)^    ([a-z]+): function \(c, k, s\)", art)
        self.assertGreater(len(kinds), 40)
        self.assertEqual(set(ink([k for k in kinds if k not in ("shield", "wall")], "artInk")), {""})
        self.assertNotIn("k.tone", art)
        self.assertNotIn("ART_INK", text("SetThings.js"))
        self.assertIn('a.tile && LookIcons.colour ? SetThings.artInk(a.kind, a.state_) : ""', text("SetHeroArt.qml"))

    def test_a_pale_thing_gives_way_to_its_sign_in_a_row(self):
        """T-0179, changed: it demanded that a drive, a printer or a keyboard give way to a tinted sign in a row. The list
        that named them is gone; the map still names each thing, and the disc draws its small symbol white (it is `quiet`
        wherever it stands: the owner's "still see colored little icons")."""
        js = text("SetThings.js")
        self.assertNotIn("PALE", js)
        self.assertNotIn("function pale", js)
        got = ink(["disk", "usb", "printer", "kb", "mouse", "phone", "cam", "headphones", "bell", "mic"], "function (g) { return name('', '', g); }")
        self.assertEqual(got, ["drive-harddisk", "drive-removable-media", "printer", "input-keyboard", "input-mouse", "phone", "camera-web",
                               "audio-headphones", "notifications", "microphone-sensitivity-high"])
        self.assertIn('readonly property string realName: d.quiet || !d.bleed || !LookIcons.colour ? "" : SetThings.name(d.want, d.disc, d.glyph)', text("SetDisc.qml"))

    def test_a_guard_says_how_things_stand(self):
        """The check's find: a large green shield over "Secure Boot is off"."""
        js = re.sub(r"(?m)^\.pragma.*$", "", text("SetThings.js"))
        cases = [["shield", {"on": False}], ["wall", {"on": False}], ["shield", {"n": 3, "m": 6}], ["shield", {"n": 6, "m": 6}], ["wall", {"on": True}],
                 ["shield", {"on": False, "wait": True}], ["shield", None], ["clock", {"on": False}]]
        r = subprocess.run(["node", "-"], input=js + "\nconsole.log(JSON.stringify(%s.map(function (c) { return artInk(c[0], c[1]); })));" % json.dumps(cases),
                           capture_output=True, text=True, timeout=30, check=True)
        # T-0184, changed: a wall that is up is emerald like a whole shield (it was plum, the tone of "everything else");
        # a guard nobody has read yet has no colour (it was a quiet blue); a clock is no guard and gets none.
        self.assertEqual(json.loads(r.stdout), ["A", "A", "A", "E", "E", "", "E", ""])

    def test_every_colour_a_page_paints_itself_keeps_the_older_looks(self):
        """Nobody asks LookIcons.colour alone (the check's find). T-0185, changed: it also demanded sign(); that is gone."""
        for f in list(QS.glob("Set*.qml")) + [QS / "RecoveryBrowser.qml"]:
            if f.name in ("SetDisc.qml", "SetHeroArt.qml"):        # they have their own gate / exist in that look only
                continue
            for line in f.read_text(encoding="utf-8").splitlines():
                if "LookIcons.colour" in line and not line.strip().startswith("//"):
                    self.assertIn("mxBleed && LookIcons.colour", line, f.name)

    def test_search_wifi_and_the_drawings_take_part(self):
        """T-0179, changed: it demanded a tinted sign in every search result and Wi-Fi row. Now a result shows a real thing's
        own icon or the quiet white mark, and a network's sign is white as before the colour. The drawings keep their tone."""
        s = text("Settings.qml")
        self.assertIn("visible: hitThing.real\n", s)
        self.assertIn('bare: true; size: 18; glyph: ""', s)
        self.assertIn("visible: !hitThing.real\n", s)
        self.assertNotIn("hitThing.inked", s)
        w = text("SetInstWifi.qml")
        self.assertNotIn("SetThings", w)
        self.assertIn('SetGlyph { id: far; mx: Theme.mx; name: "wifi"; size: 18; color: Theme.mbA(0.26); x: 1; y: 3 }', w)
        self.assertIn('SetGlyph { mx: Theme.mx; name: "wifi"; size: 18; color: Theme.mbW; y: parent.height - 18 } }', w)
        self.assertIn('name: "lock"; size: 10; color: Theme.mxBleed ? Theme.mbT2 : Theme.okMi; x: 20; y: 19 }', w)
        for f in ("SetNetPath", "SetSpeakerStage", "SetPagePrinters", "SetClockFace", "SetMachinePortrait"):
            self.assertNotIn("SetThings.", text(f + ".qml"), f)       # T-0185, changed: each stood in a tone of its own; white now
            self.assertIn("Theme.mbW", text(f + ".qml"), f)
        self.assertNotIn("SetThings", text("SetPick.qml"))        # T-0184, changed: the picture choices stood in plum; white now
        for f in ("SetPageBluetooth", "SetPageSound", "SetPageOnline", "SetEmpty"):       # small marks: white (T-0179)
            self.assertNotIn("SetThings.", text(f + ".qml"), f)

    def test_the_index_is_one_set_and_the_search_field_is_quiet(self):
        """T-0179, changed: it demanded thirteen coloured signs. Now all thirteen are white, one style and one size in every
        look (the set that stood there before the colour), and none wears a thing's colour icon."""
        self.assertIn("disc: nav.disc; glyph: nav.glyph; size: 22; quiet: true }", text("SetIndexRow.qml"))
        self.assertNotIn("SetThings", text("SetIndexRow.qml"))
        s = text("Settings.qml")
        self.assertIn('disc: navEntry.modelData.id === "privacy" ? win.protDisc\n' + " " * 78 + ': (SetIcons.CATEGORY_DISC[navEntry.modelData.id] || "")', s)
        self.assertNotIn("SetThings.coloured", s)
        self.assertIn('disc: "edit-find"; glyph: "search"; size: 18; quiet: true', s)


    def test_the_second_checks_finds(self):
        """Round 2: the clock's short marks were black, two drawings and the left list had moved in the older looks, a picture tile
        that is not chosen was too dark, and a shield nobody has read yet was amber."""
        for f in sorted(QS.glob("Set*.qml")):
            src = f.read_text(encoding="utf-8")
            self.assertNotIn("Theme.soften(SetThings.sign(", src, f.name + ": soften() reads .r/.g/.b, sign() may give a text")
        # T-0185, changed: the three strengths had a second value for a coloured line; the lines are white, so the first holds
        self.assertIn("? mark.ink : Theme.soften(mark.ink, 0.34)", text("SetClockFace.qml"))
        net = text("SetNetPath.qml")
        self.assertIn("on ? 0.9 : 0.32", net)
        self.assertIn("MbPaint.css(cv.ink3, 0.55)", net)
        self.assertIn('(SetIcons.CATEGORY_DISC[navEntry.modelData.id] || "")', text("Settings.qml"))
        self.assertIn("readonly property color ink: Theme.mbW", text("SetPick.qml"))      # T-0184, changed: it was the light end of plum
        self.assertIn('wait: page.sb !== "1" && page.sb !== "0" })', text("SetPageSecboot.qml"))
        self.assertIn("wait: !page.postureRead })", text("SetPageSecurity.qml"))
        # T-0242, changed: a protection that was not read waits as well, each by its own reading, in the drawing and in the words
        live = text("SetLive.qml")
        self.assertIn('wait: !m.prot || !lv.mfKnown(m, "allKnown") };', live)
        self.assertIn('wait: !m.prot || !lv.mfKnown(m, "sbKnown") };', live)
        self.assertIn('wait: m.prot !== true || !lv.mfKnown(m, "fwKnown") };', live)
        for claim, flag in (("m.enc ?", "encKnown"), ("m.fw ?", "fwKnown"), ("m.sb ? qsTr", "sbKnown"), ("m.score)", "allKnown")):
            lines = [x for x in live.splitlines() if claim in x]
            self.assertTrue(lines and all('mfKnown(m, "%s")' % flag in x for x in lines), claim)


if __name__ == "__main__":
    unittest.main()
