#!/usr/bin/env python3
"""T-0166, Settings: a real thing shows its real icon in its own strong colour (the owner's rule, Dec 23).

  1. The ONE name map (SetThings.js): every name it gives is an icon the theme really draws, by one of the three shared
     routes of LookIcons (a colour state sign, a device picture, an app's / place's / sheet's own art). Controls are
     not in it.
  2. The shared parts ask the map and draw through the shared parts only: no colour and no drawing of their own.
  3. A real thing is not dimmed, and nothing changes with "White app icons" on, on Magma or in the older look.

Static and node only: no session is started.

    python3 tests/test_t0166_settings_colour.py [quickshell tree]
"""
import json
import os
import re
import subprocess
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(sys.argv.pop(1)) if len(sys.argv) > 1 and os.path.isdir(sys.argv[1]) else os.path.dirname(HERE)
THEME = os.path.join(os.path.dirname(ROOT), "icons", "nyxus-4k", "scalable")


def code(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


def table(src, name):
    m = re.search(r"readonly property var %s: \(\{(.*?)\n    \}\)" % name, src, re.S)
    return set(re.findall(r'^\s+"([a-z0-9-]+)":', m.group(1), re.M)) if m else set()


def node(expr):
    js = code("SetThings.js").replace(".pragma library", "")
    r = subprocess.run(["node", "-e", js + ";console.log(JSON.stringify(" + expr + "));"], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError(r.stderr[-600:])
    return json.loads(r.stdout)


LOOK = code("LookIcons.qml")
TINTS, THINGS = table(LOOK, "tints"), table(LOOK, "things")
ALIAS = dict(re.findall(r'"([a-z0-9-]+)": "([a-z0-9-]+)"', re.search(r"readonly property var thingAlias: \(\{(.*?)\}\)", LOOK, re.S).group(1)))
OWN = {d: {f[:-4] for f in os.listdir(os.path.join(THEME, d)) if f.endswith(".svg")} for d in ("apps", "places", "devices", "mimetypes")}


def route(name):
    """Which shared route draws this name, as SetDisc decides it."""
    if name in TINTS:
        return "sign"
    if ALIAS.get(name, name) in THINGS:
        return "thing"
    return "own" if any(name in OWN[d] for d in OWN) else ""


class TheMap(unittest.TestCase):
    def test_every_name_is_an_icon_the_theme_draws(self):
        real, art = node("REAL"), node("ART")
        self.assertGreater(len(real), 50)
        missing = {k: v for k, v in list(real.items()) + list(art.items()) if route(v) == ""}
        self.assertEqual(missing, {}, "the map names an icon no shared route draws")
        self.assertEqual({node("art('bluetooth', {on: false})"), node("art('bluetooth', {})")}, {"bluetooth-disabled", "bluetooth-active"})
        self.assertTrue({"bluetooth-disabled", "bluetooth-active"} <= TINTS)

    def test_states_devices_and_places_take_their_own_route(self):
        """T-0179, changed: a guard's shield (security-high, -medium, -low, shieldok) is no longer a thing in colour. It
        states a condition, and such a symbol keeps what it had before the colour: the white shield."""
        for k in ("shieldok", "security-high", "security-medium", "security-low"):
            self.assertEqual(node("name('', %s, %s)" % (json.dumps(k), json.dumps(k))), "", k)
        want = {"wifi": "sign", "bt": "sign", "bell": "sign", "mic-off": "sign", "sound-off": "sign",
                "disk": "thing", "usb": "thing", "kb": "thing", "mouse": "thing", "printer": "thing", "phone": "thing", "display": "thing", "cam": "thing",
                "folder": "own", "trash": "own", "home": "own", "box": "own", "cal": "own", "calc": "own", "term": "own"}
        got = {k: route(node("name('', '', %s)" % json.dumps(k))) for k in want}
        self.assertEqual(got, want)

    def test_controls_and_settings_stay_quiet(self):
        for k in ("gear", "refresh", "search", "key", "lock", "clock", "check", "plus", "trash-x", "eye", "list", "filter", "play", "power", "shield", "globe",
                  "warn", "info", "undo", "history", "x", "", "constructor", "__proto__", "toString"):
            self.assertEqual(node("name(%s, %s, %s)" % (json.dumps(k), json.dumps(k), json.dumps(k))), "", k)
        self.assertEqual(node("art('windows', null) + art('layers', null) + art('pulse', null) + art('constructor', null)"), "")

    def test_the_callers_own_name_is_asked_first_and_our_apps_name_themselves(self):
        """T-0179, changed: the disc that is asked second is a drive here, where it was a guard's shield (white again)."""
        self.assertEqual(node("name('nyxus-notes', '', 'note')"), "nyxus-notes")
        self.assertEqual(node("name('folder', 'security-high', 'gear')"), "folder")
        self.assertEqual(node("name('', 'drive-harddisk', 'gear')"), "drive-harddisk")
        self.assertEqual(node("name('', 'security-medium', 'shield')"), "")
        self.assertEqual(node("name('', '', 'wifi-2')"), "network-wireless-signal-ok")
        self.assertEqual(node("name('Nyxus-Notes; rm', '', '')"), "")

    def test_the_search_finds_every_page_about_a_real_thing_by_its_own_icon(self):
        """The check's find (round 1): the search hands name() what art() answered; six pages came back empty (white)."""
        kinds = code("SetHeroArt.js").replace(".pragma library", "")
        pages = json.loads(subprocess.run(["node", "-e", kinds + ";console.log(JSON.stringify(Object.keys(PAGE).map(function (k) { return [k, forPage(k)]; })));"],
                                          capture_output=True, text=True, timeout=60, check=True).stdout)
        self.assertGreater(len(pages), 30)
        got = node("%s.map(function (p) { var a = art(p[1], null); return [p[0], a, name(a, '', '')]; })" % json.dumps(pages))
        same = {"network-wireless": "network-wireless-signal-excellent"}      # the plain name of Wi-Fi is its full sign
        self.assertEqual([g for g in got if same.get(g[1], g[1]) != g[2]], [])
        self.assertTrue({"bluetooth", "sound", "mouse", "keyboard", "notifications", "about"} <= {g[0] for g in got if g[2]})

    def test_a_game_controller_is_not_a_touchpad_and_num_lock_not_an_app(self):
        self.assertEqual(node("name('pad', 'pad', 'pad')"), "")
        self.assertNotIn('icon: "calc"', code("SetPageKeyboard.qml"))

    def test_the_missing_drawings_are_named(self):
        self.assertTrue({"user", "network-vpn", "chip", "log"} <= set(node("NOT_DRAWN")))
        self.assertFalse(set(node("NOT_DRAWN")) & set(node("Object.keys(REAL)")))


class TheSharedParts(unittest.TestCase):
    def test_the_disc_draws_a_real_thing_through_the_shared_parts_only(self):
        d = code("SetDisc.qml")
        self.assertIn("SetThings.name(d.want, d.disc, d.glyph)", d)
        for part in ("LookIcons.tint(d.realName)", "LookIcons.thingName(d.realName)", "LookIcons.own(d.realName)", "LookIcons.Sign {", "LookIcons.thing(d.thingId, false)"):      # (T-0185: a device is white whoever asks; the third argument said "in colour")
            self.assertIn(part, d)
        self.assertIn("d.quiet || !d.bleed || !LookIcons.colour ? \"\"", d, "white icons, Magma and the older look keep today's drawing")
        added = d[d.index("// ---- T-0166"):d.index("readonly property real dpr")] + d[d.index("// the real thing:"):]
        self.assertEqual(re.findall(r"#[0-9a-fA-F]{6}\b", added), [], "a colour of its own in the disc")
        self.assertIn("visible: !d.real;", d)                      # the white glyph goes when the thing is shown

    def test_rows_tiles_and_the_page_title_reach_the_route(self):
        self.assertIn('onLoaded: (item as SetDisc).want = Qt.binding(function() { return row.icon; }) }', code("SetRow.qml"))
        for f in ("SetNavTile.qml", "SetIndexRow.qml", "SetBanner.qml", "SetEmpty.qml", "SetStateTile.qml"):
            self.assertIn("SetDisc {", code(f), f)
        self.assertIn("SetDisc { id: haloThing; visible: haloThing.real;", code("SetPage.qml"))
        self.assertIn("want: SetThings.art(SetHeroKinds.forPage(String(hit.modelData.key || \"\")), null)", code("Settings.qml"))

    def test_a_real_thing_is_never_dimmed(self):
        """T-0184, changed: a device's card names the tile too. Its picture stands on a glass tile now, and a half-seen
        tile would look broken: the glyph on it says "not connected" (quiet silver) or "off" (the slash)."""
        self.assertIn("opacity: t.lit || tDisc.real ? 1 : 0.6", code("SetStateTile.qml"))
        self.assertIn("opacity: t.on || tArt.real || tArt.tile ? 1 : 0.5", code("SetDeviceTile.qml"))

    def test_the_large_drawing_of_a_thing_is_the_things_icon(self):
        """T-0184, changed (the owner, 2026-12-24: the large pictures in colour beside white small ones "look unfined";
        one set, white and silver). It demanded the theme's device picture in its own colour, and a state sign, as the
        large drawing. Now only an app of the system is the theme's own file there (it is a tile of the family already);
        a device, a connection and a reading are drawn on the same tile by SetHeroArt.js, which also shows their state.
        A picture choice that is a thing shows that same tile."""
        h = code("SetHeroArt.qml")
        self.assertIn("LookIcons.colour ? SetThings.art(a.kind, a.state_) : \"\"", h)
        self.assertIn("if (a.real) { c.reset(); return; }", h)
        self.assertIn('readonly property string realSrc: a.realName.indexOf("nyxus-") === 0 ? LookIcons.own(a.realName) : ""', h)
        self.assertNotIn("LookIcons.thing(", h)
        self.assertNotIn("LookIcons.Sign", h)
        p = code("SetPick.qml")
        self.assertIn("SetPickArt.thing(String(tile.modelData.art || \"\"))", p)
        self.assertIn("sourceComponent: SetHeroArt { kind: art.thing }", p)
        self.assertNotIn("LookIcons.thing(", p)
        kinds = set(re.findall(r"^    ([a-z]+): function \(c, k, s\)", code("SetHeroArt.js"), re.M)) | {"out-headphones", "out-display", "out-speaker"}
        unknown = set(node("Object.keys(ART)")) - kinds
        self.assertEqual(unknown, set(), "the map names a drawing that does not exist")


class ThePages(unittest.TestCase):
    """Rows that list apps show each app's own icon; a few pages named the wrong thing."""

    def test_rows_that_list_apps_show_the_apps_own_icon(self):
        self.assertIn("DesktopEntries.heuristicLookup(n)", code("SetPage.qml"))
        for f, lead in (("SetPageNotifications.qml", "lead: SetAppIcon { icon: page.appIconFor(ar.modelData);"),
                        ("SetPagePrivacy.qml", "lead: SetAppIcon { icon: page.appIconFor(permRow.modelData.app);"),
                        ("SetPageDock.qml", "lead: SetAppIcon { icon: String(pinRow.modelData.icon || \"\") !== \"\" ? String(pinRow.modelData.icon) : page.appIconFor("),
                        ("SetPageSound.qml", "lead: SetAppIcon { icon: page.streamIcon(appRow.modelData);"),
                        ("SetPageSound.qml", "lead: SetAppIcon { icon: page.streamIcon(inRow.modelData);")):
            self.assertIn(lead, code(f), f)
        self.assertEqual(code("SetPageBrowser.qml").count('lead: SetAppIcon { icon: "chromium";'), 3)

    def test_pages_name_the_right_thing(self):
        self.assertEqual(code("SetPageWeather.qml").count('icon: "nyxus-weather"'), 3)       # with the drawn centerpiece's own (T-0146)
        # the one cloud left is the glyph of the "Open Weather" button (T-0146): a control stays quiet
        rest = [l for l in code("SetPageWeather.qml").splitlines() if 'icon: "cloud"' in l and "SetButton {" not in l]
        self.assertEqual(rest, [])
        self.assertIn('icon: "nyxus-notes"', code("SetPageNotes.qml"))
        d = code("SetPageDisplay.qml")
        self.assertIn('? "computer-laptop" : "video-display"', d)       # an outside monitor is not a laptop
        self.assertEqual(node("name('shield', 'security-low', 'shield')"), "")       # T-0179, changed: a guard's state is a white shield again, in every state
        self.assertEqual(node("name('', 'network-wired-disconnected', '')"), "network-wired")
        # the connection that carries the traffic: a cable is a cable, Wi-Fi is Wi-Fi (a row's `icon` is asked before its `disc`)
        self.assertIn('icon: page.det.type === "ethernet" ? "net" : "wifi"', code("SetPageNetwork.qml"))
        self.assertEqual(node("name('net', 'network-wired', 'net')"), "network-wired")
        self.assertEqual(node("name('wifi', 'network-wireless', 'wifi')"), "network-wireless-signal-excellent")


if __name__ == "__main__":
    unittest.main(verbosity=1)
