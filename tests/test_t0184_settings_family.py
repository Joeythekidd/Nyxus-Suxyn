"""T-0184 (the owner, 2026-12-24): the pictures of Settings are ONE family with the app icons.

The owner's words: some of the bigger icons were in colour and the smaller ones were not, so the set looked unfinished.
The rule this file holds:
  - every room's tile, page head and device card is a glyph on the app icons' own glass tile (the plate of the theme's
    files, part for part), drawn in the make of those files: pearl and silver, the same tones, the same shadow;
  - there is no purple in any of it, and colour is an accent with a meaning (the net is blue, "all good" is green,
    "look out" is amber, sound and what is live are rose): a kind that has no such meaning has no colour at all, and no
    drawing is colour alone;
  - with "White app icons" nothing is in colour, the apps of the system included;
  - a live state still changes the drawing, in colour and without it;
  - an app's own icon is a tile already and never gets a second one;
  - nothing is animated and nothing is loaded late.

T-0185, changed (the owner, 2026-12-24: "lets go with the pure white on the dark black glass system wide", "Use pure
white monochrome icons everywhere", colour "strictly for live status", and of Settings: "removing the orange accent on
Startup apps and the blue accent on Browser"). The family is the same and so is every rule above but two:
  - the make is the theme's new one: bodies pure white, a second part white at half strength, a detail cut in the
    tile's black, no gradient and no shadow under a part; the tile is the theme's new tile (three parts, not six);
  - NO drawing has an accent colour any more (the table of meanings that allowed sapphire, emerald, amber and rose by
    kind is gone). A state is told by the shape alone, with the colour switch on or off.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0184_settings_family.py"""
import colorsys
import json
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QS = ROOT / "quickshell"
APPS = ROOT / "icons/nyxus-4k/scalable/apps"

# every state a page hands a drawing (SetLive.qml's artState and the device cards), by kind
STATES = {
    "monitor": [{}, {"vol": 0.6, "on": True}, {"vol": 0.6, "on": False}],
    "speaker": [{}, {"v": 0.35, "on": True}, {"v": 0.9, "on": True}, {"v": 0.5, "on": False}],
    "headphones": [{}, {"vol": 0.5, "on": True}, {"on": False}],
    "bluetooth": [{}, {"on": True, "n": 2}, {"on": False}],
    "wifi": [{}, {"on": True, "v": 0.3}, {"on": True, "v": 0.6}, {"on": False}],
    "wired": [{}, {"on": False}],
    "shield": [{"m": 3, "n": 3}, {"m": 3, "n": 1}, {"m": 3, "n": 0}, {"on": False}, {"m": 3, "n": 0, "wait": True}],
    "wall": [{"on": True}, {"on": False}, {"wait": True}],
    "battery": [{"v": 1}, {"v": 0.6}, {"v": 0.15}, {"v": 0}, {"v": 0.6, "on": True}],
    "disk": [{}, {"v": 0.4}, {"v": 0.95}],
    "update": [{}, {"n": 25, "on": True}, {"n": 3, "on": True}, {"n": 0, "on": False}],
    "vault": [{}, {"v": 0.4}],
    "bell": [{}, {"on": True, "n": 3}, {"on": True, "n": 12}, {"on": False}],
    "eye": [{}, {"on": True}], "key": [{}, {"on": True}], "drives": [{}, {"v": 0.5}, {"on": False}], "person": [{}, {"t": "J"}], "calendar": [{}, {"d": 24}], "box": [{}, {"n": 25}],
    "cloud": [{}, {"n": 2}], "find": [{}, {"n": 7}], "play": [{}, {"on": True, "v": 0.7}], "lock": [{}, {"on": False}],
    "mouse": [{}, {"on": False}], "keyboard": [{}, {"on": False}], "laptop": [{}, {"on": False}], "phone": [{}, {"on": False}],
    "cast": [{"on": True}, {"on": False}], "saver": [{}, {"on": False}], "rooms": [{"n": 3}, {"n": 2}, {"n": 5}],
    "chip": [{}, {"v": 0.5}], "log": [{}, {"n": 2}], "printer": [{}, {"on": False}, {"n": 2}],
    "stick": [{}, {"on": False}], "share": [{}, {"on": False}], "type": [{}, {"face": "Inter", "v": 0.8}],
    "mic": [{}, {"on": False}], "signal": [{"n": 2}, {"n": 4}],
}
NODE = r"""
const fs = require("fs");
const src = fs.readFileSync(process.argv[1], "utf8").replace(".pragma library", "");
const A = new Function(src + "; return { GLYPH: GLYPH, KIND: KIND, WHITE: WHITE, HALF: HALF, FLAT: FLAT, PAGE: PAGE, ROOM: ROOM, TILE: TILE, glyph: glyph, svg: svg };")();
const things = new Function(fs.readFileSync(process.argv[2], "utf8").replace(".pragma library", "") + "; return { art: art, artInk: artInk };")();
const pick = new Function(fs.readFileSync(process.argv[3], "utf8").replace(".pragma library", "") + "; return { THING: THING, thing: thing };")();
const states = JSON.parse(process.argv[4]);
const out = { kinds: Object.keys(A.GLYPH), old: Object.keys(A.KIND), white: A.WHITE, half: A.HALF, flat: A.FLAT, used: [], cases: [], art: {}, pick: pick.THING,
              pickNone: pick.thing("wheel-classic") + pick.thing("constructor") };
for (const m of [A.PAGE, A.ROOM, A.TILE]) for (const k in m) out.used.push(m[k]);
for (const k of out.kinds) {
    out.art[k] = things.art(k, null);
    for (const st of (states[k] || [{}])) for (const mono of [false, true]) {
        const accent = mono ? "" : things.artInk(k, st), L = A.glyph(k, st, { mono: mono, accent: accent });
        out.cases.push({ k: k, s: JSON.stringify(st), mono: mono, accent: accent, paints: L.map(e => e.f !== undefined ? e.f : e.s),
                         shape: L.map(e => (e.d || e.t) + "|" + e.o).join(";"), svg: A.svg(k, st, { mono: mono, accent: accent }) });
    }
}
out.guard = [["shield", { on: false }], ["wall", { on: false }], ["shield", { n: 1, m: 3 }], ["shield", { n: 3, m: 3 }], ["wall", { on: true }],
             ["shield", { wait: true }], ["wall", { wait: true }], ["battery", { v: 0.1 }], ["globe", {}]].map(c => things.artInk(c[0], c[1]));
console.log(JSON.stringify(out));
"""


ROOMS = r"""
const fs = require("fs");
const A = new Function(fs.readFileSync(process.argv[1], "utf8").replace(".pragma library", "") + "; return { forTile: forTile };")();
const cat = fs.readFileSync(process.argv[2], "utf8"), out = {};
for (const m of cat.matchAll(/\{[^{}]*\bkey: "([a-z_-]+)"[^{}]*\}/g)) {
    const c = /\bcat: "([a-z]+)"/.exec(m[0]);
    if (c) (out[c[1]] = out[c[1]] || []).push([m[1], A.forTile(m[1])]);
}
console.log(JSON.stringify(out));
"""


def purple(h):
    hue, light, sat = colorsys.rgb_to_hls(*(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)))
    return 235 <= hue * 360 <= 330 and sat > 0.12 and light > 0.06


def key(state):
    """a state as JSON.stringify writes it"""
    return json.dumps(state, separators=(",", ":"))


def text(name):
    return (QS / name).read_text(encoding="utf-8")


def code(name):
    """a QML file without its comments"""
    return re.sub(r"(?m)//.*$", "", text(name))


class Family(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        r = subprocess.run(["node", "-e", NODE, str(QS / "SetHeroArt.js"), str(QS / "SetThings.js"), str(QS / "SetPickArt.js"), json.dumps(STATES)],
                           capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            raise AssertionError(r.stderr)
        cls.d = json.loads(r.stdout)

    def test_every_kind_is_drawn_in_the_family(self):
        d = self.d
        self.assertGreaterEqual(len(d["kinds"]), 64)
        self.assertIn("phone", d["used"])       # (the Phone page stood under a window, the drawing of "no drawing")
        # every drawing the house had (a part of another drawing aside), and every one a page, a room or a tile asks for
        self.assertEqual(sorted(set(d["old"]) - {"cloudBody"}), sorted(d["kinds"]))
        self.assertLessEqual(set(d["used"]), set(d["kinds"]))
        self.assertLessEqual(set(STATES), set(d["kinds"]))
        for c in d["cases"]:
            self.assertGreater(len(c["paints"]), 0, c["k"] + c["s"])

    def test_the_make_is_the_app_icons_own_white(self):
        d = self.d
        files = "".join(f.read_text(encoding="utf-8") for f in sorted(APPS.glob("*.svg")) if not f.is_symlink())
        self.assertEqual((d["white"], d["half"]), ("#FFFFFF", 0.5))
        self.assertIn('<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.5"/>', files)   # the files' second part: the same half
        for h in d["flat"].values():
            self.assertLess(max(int(h[i:i + 2], 16) for i in (1, 3, 5)), 0x30, h)     # ink, not a colour
            self.assertIn('"%s"' % h, files)                                          # ... and the cut the files make
        for c in d["cases"]:
            self.assertLessEqual(set(c["paints"]), set("pvkx"), c["k"] + c["s"])
            self.assertLessEqual({h.upper() for h in re.findall(r"#[0-9A-Fa-f]{6}", c["svg"])}, {"#FFFFFF"} | set(d["flat"].values()), c["k"] + c["s"])
            for bad in ("Gradient", "url(", "translate(0 5)"):                        # flat, and no shadow under a part
                self.assertNotIn(bad, c["svg"], c["k"] + c["s"])

    def test_no_drawing_has_a_colour(self):
        for c in self.d["cases"]:
            self.assertFalse(set(c["paints"]) & set("esar"), "%s %s is in a colour" % (c["k"], c["s"]))
            self.assertTrue(set(c["paints"]) & set("pv"), c["k"] + c["s"])             # white is always in it
        src = text("SetHeroArt.js")
        family = src[:src.index("the house line drawings")]
        self.assertEqual({h.upper() for h in re.findall(r"#[0-9A-Fa-f]{6}", re.sub(r"(?m)//.*$", "", family))}, {"#FFFFFF", "#08070A"})

    def test_white_app_icons_leaves_no_colour(self):
        for c in self.d["cases"]:
            if c["mono"]:
                self.assertLessEqual(set(c["paints"]), set("pvkx"), c["k"] + c["s"])
        h = code("SetHeroArt.qml")
        self.assertIn('readonly property string realName: LookIcons.colour ? SetThings.art(a.kind, a.state_) : ""', h)   # an app is drawn white too
        self.assertIn("Art.paintTile(c, a.width, a.height, a.kind, { mono: !LookIcons.colour, accent: a.toneName }, a.state_)", h)
        self.assertIn('readonly property string toneName: a.tile && LookIcons.colour ? SetThings.artInk(a.kind, a.state_) : ""', h)

    def test_a_live_state_changes_the_drawing_with_and_without_colour(self):
        for mono in (False, True):
            for k, states in STATES.items():
                if k == "type":
                    continue        # (its second state is another face: the same shapes in another letter)
                if k == "drives":
                    states = [states[0], states[2]]     # (the page hands it a fixed reading, which it does not draw)
                shapes = [(c["shape"], c["paints"]) for c in self.d["cases"] if c["k"] == k and c["mono"] == mono and json.loads(c["s"]) in states]
                self.assertEqual(len(shapes), len(states))
                for i in range(len(shapes)):
                    for j in range(i + 1, len(shapes)):
                        if k == "shield" and {json.dumps(states[i]), json.dumps(states[j])} == {json.dumps({"m": 3, "n": 0}), json.dumps({"on": False})}:
                            continue        # none of three on and "off" are the same answer
                        self.assertNotEqual(shapes[i], shapes[j], "%s %s / %s (white: %s)" % (k, states[i], states[j], mono))
                        if mono:            # without colour the SHAPE has to say it
                            self.assertNotEqual(shapes[i][0], shapes[j][0], "%s %s / %s" % (k, states[i], states[j]))

    def test_a_guard_says_how_things_stand(self):
        self.assertEqual(self.d["guard"], ["A", "A", "A", "E", "E", "", "", "", ""])
        # T-0185, changed: the drawing said it in emerald and amber. It says it in its shape now (the mark in the shield,
        # the wall's state); the answer above still feeds the words beside it.
        by = {(c["k"], c["s"]): c for c in self.d["cases"] if not c["mono"]}
        whole, part, off, wait = (by[("shield", key(s))] for s in STATES["shield"][:3] + STATES["shield"][4:])
        self.assertEqual(len({whole["shape"], part["shape"], wait["shape"]}), 3)
        self.assertNotEqual(whole["shape"], off["shape"])
        up, down, unread = (by[("wall", key(s))] for s in STATES["wall"])
        self.assertEqual(len({up["shape"], down["shape"], unread["shape"]}), 3)
        for c in (whole, part, off, wait, up, down, unread):
            self.assertFalse(set(c["paints"]) & set("esar"))

    def test_the_tile_is_the_app_plate_part_for_part(self):
        plate = text("art-plate.svg")
        app = (APPS / "nyxus-settings.svg").read_text(encoding="utf-8")
        grads = re.findall(r"<(linearGradient|radialGradient) id=\"(\w+)\".*?</\1>", plate)
        self.assertEqual([g[1] for g in grads], ["sh", "pb", "pr"])          # T-0185: the theme's tile is shadow, glass and one thin rim
        for m in re.finditer(r"<(linearGradient|radialGradient) id=\"\w+\".*?</\1>", plate):
            self.assertIn(m.group(0), app)
        parts = re.findall(r"<(?:ellipse|path)[^>]*/>", plate)
        self.assertEqual(len(parts), 3)                                     # shadow, glass, rim
        at = [app.index(p) for p in parts]                                  # each is in the app's file, in this order,
        self.assertEqual(at, sorted(at))
        self.assertEqual(app[at[0]:at[-1] + len(parts[-1])].replace("\n", ""), "".join(parts))   # ... with nothing between them
        self.assertEqual([h for h in re.findall(r"#[0-9A-Fa-f]{6}", plate) if purple(h)], [])
        for bad in ("<filter", "<mask", "<clipPath", "<text", "<style", "<script", "<image", "href"):
            self.assertNotIn(bad, plate)

    def test_the_tile_is_there_in_the_first_frame_and_nothing_moves(self):
        h = code("SetHeroArt.qml")
        self.assertIn("readonly property bool tile: !Theme.lookMagma", h)
        self.assertIn("readonly property bool plate: a.tile && !a.real", h)
        self.assertIn('source: a.plate ? "art-plate.svg" : ""', h)          # a file of the shell: read as the page is built
        self.assertIn("z: -1", h)                                           # under the painted glyph
        for bad in ("asynchronous: true", "data:image", "Animation", "Behavior", "FrameAnimation", "ShaderEffect", "layer.enabled"):
            self.assertNotIn(bad, h)
        self.assertEqual(len(re.findall(r"\bTimer\s*\{", h)), 1)            # the one that asks again for a lost first paint, then rests
        self.assertIn("running: a.visible && a.available && !a._done", h)
        self.assertIn("a.tile + LookIcons.colour + a.toneName", h)          # repainted when the look or the colour switch changes
        js = text("SetHeroArt.js")
        family = js[:js.index("// ════════ the house line drawings")]          # (the house clock shows the hour it is painted at)
        self.assertIn("function paintTile(", family)
        for bad in ("Date", "Math.random", "requestPaint", "setTimeout"):
            self.assertNotIn(bad, family)

    def test_an_apps_own_icon_gets_no_second_tile(self):
        h = code("SetHeroArt.qml")
        self.assertIn('readonly property string realSrc: a.realName.indexOf("nyxus-") === 0 ? LookIcons.own(a.realName) : ""', h)
        self.assertIn("readonly property bool real: a.realSrc !== \"\"", h)
        self.assertIn("visible: a.plate", h)
        self.assertIn("if (a.real) { c.reset(); return; }", h)              # and no glyph is painted over the app's file
        own = sorted(k for k, v in self.d["art"].items() if v.startswith("nyxus-"))
        self.assertGreaterEqual(len(own), 6)
        for k in own:
            f = APPS / (self.d["art"][k] + ".svg")
            self.assertTrue(f.exists(), f.name)
            self.assertIn('fill="url(#pb)"', f.read_text(encoding="utf-8"), f.name)      # it is a tile already
        self.assertNotIn("update", own)     # the updates picture is drawn here: it carries the count

    def test_the_other_places_draw_the_same_tiles(self):
        d = self.d
        self.assertEqual(d["pick"], {"out-speaker": "speaker", "out-headphones": "headphones", "out-display": "monitor"})
        self.assertLessEqual(set(d["pick"].values()), set(d["kinds"]))
        self.assertEqual(d["pickNone"], "")
        p = code("SetPick.qml")
        self.assertIn('readonly property string thing: Theme.lookMagma ? "" : SetPickArt.thing(String(tile.modelData.art || ""))', p)
        self.assertIn("sourceComponent: SetHeroArt { kind: art.thing }", p)
        self.assertIn("readonly property color ink: Theme.mbW", p)          # the line drawings of a choice are white, not plum
        pa = text("SetPickArt.js")
        self.assertNotRegex(pa, r"lineWidth = 1(\.[0-4])?;")                # no hair line is left in them
        self.assertIn("opacity: t.on || tArt.real || tArt.tile ? 1 : 0.5", code("SetDeviceTile.qml"))   # a tile is never half-seen
        for f in ("SetRoomTile.qml", "SetHero.qml", "SetDeviceTile.qml"):
            self.assertIn("SetHeroArt {", code(f), f)

    def test_no_two_pages_of_a_room_share_a_drawing(self):
        """T-0185 (the owner, 2026-12-24): Privacy and App permissions both stood under the eye, and Storage and Drives under
        one disk. Pages that stand side by side in a room each have their own drawing, and those two pairs differ in the
        SHAPE they are made of, so they are told apart on a 47 px tile and without colour."""
        r = subprocess.run(["node", "-e", ROOMS, str(QS / "SetHeroArt.js"), str(QS / "SettingsCatalog.qml")], capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        rooms = json.loads(r.stdout)
        self.assertGreater(len(rooms), 8)
        seen = 0
        for room, pages in rooms.items():
            by = {}
            for key, kind in pages:
                by.setdefault(kind, []).append(key)
                seen += 1
            self.assertEqual({k: v for k, v in by.items() if len(v) > 1 and k != "window"}, {}, room)
        self.assertGreater(seen, 50)
        used = dict(p for pages in rooms.values() for p in pages)
        self.assertEqual((used["privacy"], used["permissions"], used["storage"], used["drives"]), ("eye", "key", "disk", "drives"))
        self.assertEqual((used["compositor"], used["sessions"]), ("windows", "layout"))     # (the third such pair, found by this test)
        first = {c["k"]: c["shape"].split(";")[0] for c in reversed(self.d["cases"])}
        self.assertNotEqual(first["eye"], first["key"])
        self.assertNotEqual(first["disk"], first["drives"])
        # the disk is an outline with its platter in it; the drive is solid under the mark of "eject"
        disk = [c for c in self.d["cases"] if c["k"] == "disk" and not c["mono"]][0]
        drive = [c for c in self.d["cases"] if c["k"] == "drives" and not c["mono"]][0]
        self.assertIn('fill="none" stroke="#FFFFFF" stroke-width="10"', disk["svg"])
        self.assertIn('<path d="M128 60l46 42H82z" fill="#FFFFFF"', drive["svg"])

    def test_magma_keeps_its_house_drawings(self):
        h = code("SetHeroArt.qml")
        self.assertIn("if (a.tile) { Art.paintTile(", h)
        self.assertRegex(h, r"(?s)if \(a\.tile\) \{ Art\.paintTile\(.*?return; \}\s*Art\.paint\(c, a\.width, a\.height, a\.kind, \{ jet: ")


if __name__ == "__main__":
    unittest.main()
