#!/usr/bin/env python3
"""T-0179: in Settings, colour belongs to a real thing drawn as its full icon; a plain symbol is white again.

The owner, 2026-12-23, of the list at the left and the rows after T-0175: "these icons dont seem right or look right
either", "the icone can go back to how they just were right before the color". So:

  1. the list at the left: all thirteen white, one set, one style and one size; none in colour, none on a tile;
  2. a plain symbol (clock, key, list, person, lock, shield, refresh, search ...) at the start of a row, on Home, in
     the search results and at a page's head: white, as before the colour;
  3. "still see colored little icons" (the owner, 11:30 PM): the small icon of a real thing (Wi-Fi, Bluetooth, sound, the
     bell, a drive ...) is white too; an app's own logo in a list of apps and the large pictures keep their colour;
  4. a symbol that states a condition keeps what it had before the colour, nothing new: a guard's shield is white in
     every state.

All of it is decided where the colour is given: the one disc (SetDisc) and the one name map (SetThings.js). These
tests read the sources and ask the map through node; nothing is drawn and nothing is started.
"""
import json
import os
import re
import subprocess
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def code(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as f:
        return f.read()


def node(expr):
    src = code("SetThings.js").replace(".pragma library", "")
    out = subprocess.run(["node", "-e", src + ";console.log(JSON.stringify(" + expr + "));"],
                         capture_output=True, text=True, timeout=60, check=True).stdout
    return json.loads(out)


def no_comments(src):
    return "\n".join(l.split("//")[0] for l in src.splitlines())


PLAIN = ["clock", "key", "list", "user", "lock", "shield", "refresh", "search", "history", "save", "eye", "globe", "warn",
         "check", "info", "gear", "dl", "power", "undo", "filter", "plus", "x"]


class TheListAtTheLeft(unittest.TestCase):
    def test_all_thirteen_are_white_and_one_size(self):
        row = code("SetIndexRow.qml")
        discs = [l for l in no_comments(row).splitlines() if "SetDisc {" in l]
        self.assertEqual(len(discs), 1)
        self.assertIn("size: 22", discs[0])
        self.assertIn("quiet: true", discs[0])                 # quiet = never a thing's colour icon, whatever the page is about
        self.assertNotIn("SetThings", no_comments(row))
        self.assertNotIn("bare", discs[0])                     # one way of standing for all thirteen
        s = code("Settings.qml")
        nav = [l for l in s.splitlines() if "SetIcons.CATEGORY_DISC[navEntry.modelData.id]" in l]
        self.assertEqual(len(nav), 1)
        self.assertNotIn("SetThings", nav[0])                  # no page is taken out of the set for a colour sign
        self.assertEqual(len(re.findall(r"^\s*SetIndexRow\s*\{", s, re.M)), 1)       # one list, one kind of row


class APlainSymbolIsWhite(unittest.TestCase):
    def test_the_disc_gives_no_tone(self):
        d = no_comments(code("SetDisc.qml"))
        for gone in ("SetThings.ink", "SetThings.sign", "SetThings.coloured", "inked", "inkColor", "LookIcons.stop(", "LookIcons.strong"):
            self.assertNotIn(gone, d, gone)
        glyphs = [l for l in d.splitlines() if re.search(r"\bSetGlyph\s*\{", l)]
        self.assertTrue(glyphs)
        for l in glyphs:
            self.assertIn("color: Theme.mbW", l)
        asks = re.findall(r"SetThings\.[A-Za-z]+\(", d)
        self.assertEqual(asks, ["SetThings.name("])            # the one question it asks: is this a real thing

    def test_the_map_names_no_plain_symbol(self):
        for k in PLAIN:
            self.assertEqual(node("name(%s, '', %s)" % (json.dumps(k), json.dumps(k))), "", k)

    def test_the_parts_every_page_shares_paint_white(self):
        for f in ("SetPage.qml", "SetHero.qml", "SetInstWifi.qml", "SetIndexRow.qml", "SetRow.qml", "SetDisc.qml"):
            src = no_comments(code(f))
            self.assertNotIn("SetThings.sign", src, f)
            self.assertNotIn("SetThings.ink", src, f)
        for f in ("SetPage.qml", "SetHero.qml", "SetInstWifi.qml", "SetIndexRow.qml"):
            self.assertNotIn("SetThings", no_comments(code(f)), f)

    def test_a_search_result_is_a_real_things_icon_or_the_white_mark(self):
        s = code("Settings.qml")
        at = s.index("id: hitThing")
        hit = s[s.rfind("\n", 0, s.rfind("SetDisc", 0, at)):s.index("\n", s.index("visible: !hitThing.real", at))]
        self.assertIn("visible: hitThing.real", hit)
        self.assertNotIn("inked", hit)
        self.assertNotIn("SetThings.sign", hit)
        self.assertNotIn("SetThings.ink", hit)


class TheSmallIconOfARealThing(unittest.TestCase):
    def test_it_is_white_unless_a_caller_asks(self):
        self.assertRegex(no_comments(code("SetDisc.qml")), r"property bool quiet: true")
        for base, _dirs, files in os.walk(ROOT):
            for f in files:
                if f.endswith(".qml"):
                    with open(os.path.join(base, f), encoding="utf-8") as fh:
                        for l in no_comments(fh.read()).splitlines():
                            if "SetDisc {" in l:
                                self.assertNotIn("quiet: false", l, f)

    def test_devices_networks_apps_and_places_are_still_named(self):
        want = {"disk": "drive-harddisk", "usb": "drive-removable-media", "printer": "printer", "kb": "input-keyboard",
                "mouse": "input-mouse", "wifi": "network-wireless-signal-excellent", "folder": "folder"}
        self.assertEqual({k: node("name('', '', %s)" % json.dumps(k)) for k in want}, want)
        self.assertEqual(node("name('nyxus-notes', '', 'note')"), "nyxus-notes")
        self.assertTrue(node("name('', '', 'bt')"))
        self.assertTrue(node("name('', '', 'bell')"))

    def test_no_real_thing_gives_way_to_a_tinted_sign(self):
        t = code("SetThings.js")
        self.assertNotIn("PALE", t)
        self.assertNotIn("function pale", t)
        self.assertIn('readonly property string realName: d.quiet || !d.bleed || !LookIcons.colour ? "" : SetThings.name(d.want, d.disc, d.glyph)',
                      code("SetDisc.qml"))

    def test_rows_that_list_apps_keep_the_apps_own_icon(self):
        self.assertIn("lead: SetAppIcon {", code("SetPageSound.qml"))
        self.assertEqual(code("SetPageBrowser.qml").count('lead: SetAppIcon { icon: "chromium";'), 3)


class AConditionKeepsWhatItHad(unittest.TestCase):
    def test_a_guards_shield_is_white_in_every_state(self):
        for k in ("shieldok", "security-high", "security-medium", "security-low"):
            self.assertEqual(node("name(%s, %s, %s)" % (json.dumps(k), json.dumps(k), json.dumps(k))), "", k)
        real = node("REAL")
        self.assertEqual([k for k, v in real.items() if "security" in k or "security" in v], [])


class NothingDeadIsLeft(unittest.TestCase):
    def test_every_function_of_the_map_has_a_caller(self):
        t = code("SetThings.js")
        names = re.findall(r"^function ([A-Za-z]+)\(", t, re.M)
        # T-0185, changed: "ink", "sign" and "coloured" stood here too. The owner, 2026-12-24: every app and Settings page
        # must match, so the apps' side lists and the pages' centerpieces are white as well and the tone map is gone.
        self.assertEqual(sorted(names), sorted(["art", "given", "name", "artInk"]))
        all_src = ""
        for base, _dirs, files in os.walk(ROOT):
            if os.sep + "tests" in base or os.sep + "i18n" in base:
                continue
            for f in files:
                if f.endswith(".qml"):
                    with open(os.path.join(base, f), encoding="utf-8") as fh:
                        all_src += fh.read()
        inside = {"given": "given("}       # also asked inside the map itself
        for n in names:
            asked = ("SetThings.%s(" % n) in all_src or (n in inside and t.count(inside[n]) > 1)
            self.assertTrue(asked, "nobody asks SetThings.%s any more" % n)
        for table in re.findall(r"^var ([A-Z_]+) = ", t, re.M):
            self.assertGreater(len(re.findall(r"\b%s\b" % table, t)), 1, "the table %s is read by nobody" % table)


if __name__ == "__main__":
    unittest.main()
