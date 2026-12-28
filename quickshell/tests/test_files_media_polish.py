#!/usr/bin/env python3
"""test_files_media_polish.py: the Files craft pass (PRP-0140), the cover that never drew (PRP-0141), and Media with a long
library: queues of any length (audit F6), hearts and stars without a new listing (audit E7).

  1. lint      every file of the pass is clean under the repo's own qmllint gate; the new file has no finding at all
  2. Files     light under the pointer, the one focus ring, the folders of the path; tokens only (no colour, corner or time
               of its own), Reduce motion stands still; drag, drop, selection and menus are still wired
  3. keyboard  the way round the window, walked for real: FiBody's own functions on a model of the window
  4. covers    the address of a picture, when a cover is on screen, one decode per size, and the guard for the empty cover:
               no effect may take its mask from a layer
  5. queues    10,000 songs go to the helper on stdin (and the real helper plays them, in a home of its own with a stand-in
               player); songs added to a queue keep their order; every job answers once, also one that never started
  6. marks     a heart or star is one small job and no listing; the songs by rating and the smart playlists come out as the
               helper's own rules have them

The functions of the QML files are run as they are, under node. The checkers are tried on planted faults first.
Runs as a script, under `python3 -m unittest` and under pytest; the tree is the one this file lies in."""
import importlib.util
import json
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

sys.dont_write_bytecode = True
QS = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
REPO = os.path.dirname(QS)
FILES = ["files/" + n + ".qml" for n in ("FiBody", "FiColumns", "FiGridView", "FiHeadCell", "FiLight", "FiListView", "FiLocBar",
                                         "FiPane", "FiSideEntry", "FiStatusLine", "FiTile", "FiToolbar")]
MEDIA = ["MediaArt.qml", "MediaNow.qml", "MediaDeck.qml", "Media.qml"]
NEW = ["files/FiLight.qml"]


# ── reading QML ──────────────────────────────────────────────────────────────────────────────────────────────────────
def strip(src):
    """The code without its comments. Strings stay as they are."""
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            out.append(src[i:j + 1])
            i = j + 1
        elif src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
        elif src.startswith("/*", i):
            j = src.find("*/", i)
            j = n if j < 0 else j + 2
            out.append("\n" * src.count("\n", i, j))
            i = j
        else:
            out.append(c)
            i += 1
    return "".join(out)


def read(name):
    with open(os.path.join(QS, name), encoding="utf-8") as fh:
        return strip(fh.read())


def braces(src, at):
    """The text from the brace at `at` to the one that closes it."""
    depth, i = 0, at
    while i < len(src):
        c = src[i]
        if c in "\"'`":
            i += 1
            while src[i] != c:
                i += 2 if src[i] == "\\" else 1
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if not depth:
                return src[at:i + 1]
        i += 1
    raise AssertionError("a brace is never closed: " + src[at:at + 80])


def func(src, name):
    """A function of a QML file as plain JavaScript (its type notes taken off)."""
    m = re.search(r"\bfunction(\*?)\s+%s\s*\(([^)]*)\)\s*(?::\s*\w+\s*)?\{" % re.escape(name), src)
    assert m, "no function " + name
    args = ", ".join(a.split(":")[0].strip() for a in m.group(2).split(","))
    return "function%s %s(%s) %s" % (m.group(1), name, args, braces(src, m.end() - 1))


def objects(src, kind):
    """Every `Kind { … }` of a file."""
    return [braces(src, m.end() - 1) for m in re.finditer(r"(?<![\w.])%s\s*\{" % re.escape(kind), src)]


def own(block):
    """An object without what is inside its children: its own lines only."""
    out, i = [], 1
    while i < len(block) - 1:
        if block[i] == "{":
            inner = braces(block, i)
            out.append("{}")
            i += len(inner)
        else:
            out.append(block[i])
            i += 1
    return "".join(out)


def prop(block, name):
    m = re.search(r"(?:^|[;\n{\s])%s\s*:\s*([^;\n]+)" % re.escape(name), own(block))
    return m.group(1).strip() if m else None


def value(src, name):
    """What `property … name: <this>` says, over as many lines as its brackets need."""
    m = re.search(r"\bproperty\s+[\w<>.]+\s+%s\s*:\s*" % re.escape(name), src)
    assert m, "no property " + name
    i, depth = m.end(), 0
    while src[i] not in "\n;" or depth:
        depth += {"(": 1, "[": 1, "{": 1, ")": -1, "]": -1, "}": -1}.get(src[i], 0)
        i += 1
    return src[m.end():i].strip()


def handler(block, name):
    """What `onSomething: <this>` does: a block, or the rest of the line."""
    m = re.search(r"\b%s\s*:\s*" % re.escape(name), block)
    assert m, "no handler " + name
    return braces(block, m.end()) if block[m.end()] == "{" else block[m.end():block.index("\n", m.end())]


def getter(src, name):
    """A binding as a getter: worked out whenever it is read."""
    v = value(src, name)
    return "get %s() %s" % (name, v if v.startswith("{") else "{ return (%s); }" % v)


def js(code):
    r = subprocess.run(["node", "-"], input=code, capture_output=True, text=True, timeout=30)
    if r.returncode:
        raise AssertionError("node: " + r.stderr[-1500:])
    return json.loads(r.stdout)


needs_node = unittest.skipUnless(shutil.which("node"), "node is not installed")


# ── the checkers ─────────────────────────────────────────────────────────────────────────────────────────────────────
COLOUR_WORDS = r"yellow|gold|orange|amber|cream|beige|grey|gray|silver|purple|violet|pink|red|green|blue|cyan|teal|magenta|brown"


def stray_style(src):
    """A colour, a corner or a time that a file makes up for itself instead of taking the theme's."""
    bad = ["colour " + c for c in re.findall(r"[\"'](#[0-9a-fA-F]{3,8})[\"']", src)]
    bad += ["colour " + c for c in re.findall(r"color\s*:[^\n]*?[\"'](%s)[\"']" % COLOUR_WORDS, src)]
    bad += ["colour Qt.rgba(" + c + ")" for c in re.findall(r"Qt\.(?:rgba|hsla|hsva)\(\s*([\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+)", src)]
    # up to 2 is the round end of a hairline (a mark, a meter); from 3 on it is a corner, and corners are the theme's
    bad += ["corner " + r for r in re.findall(r"\bradius\s*:\s*(\d+(?:\.\d+)?)\s*(?=[;\n}])", src) if float(r) > 2]
    bad += ["time " + t for t in re.findall(r"\bduration\s*:\s*(\d+)", src)]
    return bad


def trapped(src):
    """Every effect whose mask can be missed for good: MultiEffect asks for its mask's texture once and keeps the answer, so
    the mask has to be a texture from the start. A ShaderEffectSource is; an item with a layer is one only when it is done."""
    sources = {prop(b, "id") for b in objects(src, "ShaderEffectSource")}
    bad = []
    for b in objects(src, "MultiEffect"):
        mask = prop(b, "maskSource")
        if mask and mask not in sources:
            bad.append(mask)
        if prop(b, "maskEnabled") == "true" and not mask:
            bad.append("no mask at all")
    return bad


class Checkers(unittest.TestCase):
    """They find what they are for, and nothing else."""

    def test_strip(self):
        self.assertEqual(strip('a: "file://x" // no\nb /* c\nd */ e'), 'a: "file://x" \nb \n e')

    def test_stray_style(self):
        planted = 'color: "#ffcc00"\ncolor: on ? "gold" : Theme.x\nborder.color: Qt.rgba(1, 0.8, 0, 1)\nradius: 12\nduration: 90\n'
        self.assertEqual(len(stray_style(planted)), 5, stray_style(planted))
        self.assertEqual(stray_style('color: Theme.swaTextValue\nradius: 1.5\nradius: height / 2\nradius: Theme.r1\n'
                                     'color: "transparent"\nduration: Theme.durHover\n'), [])

    def test_trapped(self):
        old = ('Item { id: mask; visible: false; layer.enabled: true; Rectangle { radius: 4 } }\n'
               'MultiEffect { source: img; maskEnabled: true; maskSource: mask }')
        self.assertEqual(trapped(old), ["mask"])
        self.assertEqual(trapped(old.replace("maskSource: mask", "")), ["no mask at all"])
        self.assertEqual(trapped('ShaderEffectSource { id: tex; sourceItem: mask }\n' + old.replace("maskSource: mask", "maskSource: tex")), [])
        self.assertEqual(trapped("MultiEffect { blurEnabled: true; source: img }"), [])


# ── 1. lint ──────────────────────────────────────────────────────────────────────────────────────────────────────────
class Lint(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        gate = os.path.join(REPO, "scripts", "lint_gates.py")
        base = os.path.join(REPO, "scripts", "lint-baseline", "qml.txt")
        if not (os.path.exists(gate) and os.path.exists(base)):
            raise unittest.SkipTest("the lint gate is not beside this tree")
        spec = importlib.util.spec_from_file_location("lint_gates", gate)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        tool = mod.find_qmllint()
        if not tool:
            raise unittest.SkipTest("Qt 6 qmllint is not installed")
        cls.counts, cls.errors = mod.gate_qml(REPO, ["quickshell/" + f for f in FILES + MEDIA], tool)
        cls.base = {}
        with open(base, encoding="utf-8") as fh:
            for line in fh:
                p = line.rstrip("\n").split("\t")
                if len(p) == 3 and p[0].isdigit():
                    cls.base[(p[1], p[2])] = int(p[0])

    def test_no_errors(self):
        self.assertEqual(self.errors, [])

    def test_nothing_new(self):
        self.assertTrue(self.base, "the baseline was read")
        worse = {k: (n, self.base.get(k, 0)) for k, n in self.counts.items() if n > self.base.get(k, 0)}
        self.assertEqual(worse, {}, "findings above the baseline (now, baseline)")

    def test_the_new_file_has_none(self):
        self.assertEqual({k: n for k, n in self.counts.items() if k[0] in ["quickshell/" + f for f in NEW]}, {})


# ── 2. Files ─────────────────────────────────────────────────────────────────────────────────────────────────────────
class FilesLook(unittest.TestCase):
    def test_tokens_only(self):
        for f in FILES:
            self.assertEqual(stray_style(read(f)), [], f)

    def test_no_screen_per_item(self):
        for f in FILES:
            self.assertNotRegex(read(f), r"(?<![\w.])Screen\.", f)

    def test_light_under_the_pointer(self):
        for f in ("files/FiListView.qml", "files/FiGridView.qml", "files/FiColumns.qml", "files/FiSideEntry.qml"):
            lights = objects(read(f), "FiLight")
            self.assertEqual(len(lights), 1, f)
            on, at = prop(lights[0], "on"), prop(lights[0], "at")
            self.assertRegex(on, r"^\w+\.hovered$", f)
            self.assertIn(on.split(".")[0] + ".point.position.x", at, f + ": the light follows the pointer")

    def test_the_light_itself(self):
        s = read("files/FiLight.qml")
        self.assertRegex(s, r"Behavior on opacity \{ NumberAnimation \{ duration: Theme\.durHover;")
        self.assertIn("height: Theme.hair", s)
        self.assertRegex(s, r"Theme\.stillMotion \?", "Reduce motion: it does not follow the pointer")
        self.assertEqual(set(re.findall(r"color:\s*(Theme\.\w+)", s)), {"Theme.mbA"}, "white light only")
        self.assertIn("active: lt._woke", s, "nothing is built for a row nobody pointed at")
        self.assertNotRegex(s, r"MouseArea|TapHandler|HoverHandler|DropArea", "it never stands between the pointer and the row")

    def test_the_tile_rises(self):
        s = read("files/FiGridView.qml")
        self.assertRegex(s, r"scale: cellMouse\.pressed \? 0\.98 : cellHov\.hovered \? 1\.05 : 1\s*\n\s*Behavior on scale \{ NumberAnimation \{ duration: Theme\.durHover")

    def test_type_badge_is_the_windows_own(self):
        self.assertIn("gridView.win.typeBadge(cell.modelData)", read("files/FiGridView.qml"))
        self.assertRegex(read("Files.qml"), r"function typeBadge\(")

    def test_selected_count_is_said_once(self):
        self.assertNotIn("selected", read("files/FiStatusLine.qml"))
        self.assertIn('qsTr("%1 of %2 selected")', read("Files.qml"), "the foot strip right under it says it")

    def test_one_focus_ring(self):
        """The shell's own ring everywhere, shown by nothing but the keyboard being there."""
        for f in ("files/FiListView.qml", "files/FiGridView.qml"):
            s = read(f)
            self.assertEqual(len(objects(s, "FocusRing")), 1, f)
            self.assertRegex(s, r"active: body\.activeFocus && \w+\.pn\.ringAt\(", f)
            self.assertNotIn("Theme.aFocus", s, f + ": the old faint ring is gone")
        for f in ("files/FiSideEntry.qml", "files/FiTile.qml", "files/FiLocBar.qml"):
            rings = objects(read(f), "FocusRing")
            self.assertEqual(len(rings), 1, f)
            self.assertRegex(prop(rings[0], "active"), r"^\w+\.activeFocus$", f)

    @needs_node
    def test_when_a_row_wears_the_ring(self):
        s = read("files/FiPane.qml")
        got = js(func(s, "ringAt") + """
            const out = [];
            for (const [active, cursor, byKeys, idx, chosen] of [
                [true, 3, true, 3, true], [true, 3, true, 3, false], [true, 3, false, 3, true], [true, 3, false, 3, false],
                [true, 3, true, 4, true], [false, 3, true, 3, true]]) {
                globalThis.pn = { isActive: active, cursorIdx: cursor, byKeys };
                out.push(ringAt(idx, chosen));
            }
            console.log(JSON.stringify(out));""")
        self.assertEqual(got, [True, True, False, True, False, False],
                         "keys: on the row they reached, chosen or not; a click: the chosen look alone; never in the other pane")

    def test_who_put_the_cursor_there(self):
        s = read("files/FiPane.qml")
        for name, says in (("moveCursor", "true"), ("typeAhead", "true"), ("selectOnly", "false"), ("clickRow", "false"),
                           ("bandSelectList", "false"), ("bandSelectGrid", "false")):
            self.assertRegex(func(s, name), r"pn\.byKeys = %s;" % says, name)

    def test_nothing_was_unwired(self):
        """What the rows, tiles, places and folders of the path did before the pass, they still do."""
        for f, marks in {
            "files/FiListView.qml": ("pn.clickRow(rowItem.index, rowItem.modelData, mouse.modifiers)", "pn.bandSelectList(", "onDoubleClicked",
                                     "win.openViewMenu(", "win.dropUrls(drop, rowItem.modelData.path)", "pn.startFileDrag(", "FiNameEdit {",
                                     "Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton"),
            "files/FiGridView.qml": ("pn.clickRow(cell.index, cell.modelData, mouse.modifiers)", "pn.bandSelectGrid(", "onDoubleClicked",
                                     "win.openViewMenu(", "win.dropUrls(drop, cell.modelData.path)", "pn.startFileDrag(", "FiNameEdit {",
                                     "Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton"),
            "files/FiColumns.qml": ("win.dropUrls(drop, colRowItem.modelData.path)", "win.newTab(e.path)", "onDoubleClicked"),
            "files/FiLocBar.qml": ("win.dropUrls(drop, crumbItem.modelData.path)", "win.newTab(crumbItem.modelData.path)", "pn.startPathEdit()",
                                   "Keys.onTabPressed: function (e) { pn.complete(); e.accepted = true; }"),
            "files/FiSideEntry.qml": ("win.dropToTrash(drop)", "win.dropUrls(drop, se.path)", "win.newTab(se.path, false)", "win.unmountDev(se.info)",
                                      "signal activated()"),
            "files/FiTile.qml": ("signal tapped()", "onTapped: t.tapped()"),
        }.items():
            s = read(f)
            for m in marks:
                self.assertIn(m, s, f)

    def test_toolbar_keeps_every_button(self):
        s = read("files/FiToolbar.qml")
        tiles = objects(s, "FiTile")
        self.assertEqual(len(tiles), 11)
        for t in tiles:
            self.assertEqual(prop(t, "win"), "tb.win")
            self.assertTrue(prop(t, "onTapped"), t[:80])


class Breadcrumbs(unittest.TestCase):
    def setUp(self):
        self.s = read("files/FiLocBar.qml")

    def test_weight_says_where_you_are(self):
        self.assertIn("font.weight: crumbItem.last ? Font.DemiBold : Font.Normal", self.s)
        self.assertIn("color: crumbItem.lit ? Theme.swaTextValue : Theme.swaTextSoft", self.s)

    def test_separator(self):
        chev = next(b for b in objects(self.s, "SetGlyph") if prop(b, "id") == "crumbChev")
        self.assertEqual(prop(chev, "name"), '"chev"')
        self.assertEqual(prop(chev, "visible"), "crumbItem.index > 0", "none before the first folder")
        self.assertEqual(prop(chev, "color"), "Theme.swaTextLabel")
        self.assertIsNone(prop(chev, "opacity"), "crisp: at the colour's own strength")

    def test_pill_under_the_pointer(self):
        pills = [b for b in objects(self.s, "Rectangle") if "crumbHov.hovered" in (prop(b, "opacity") or "")]
        self.assertEqual(len(pills), 1)
        self.assertEqual(prop(pills[0], "radius"), "height / 2")
        self.assertEqual(prop(pills[0], "border.width"), "Theme.hair")
        self.assertRegex(pills[0], r"Behavior on opacity \{ NumberAnimation \{ duration: Theme\.durHover")

    @needs_node
    def test_long_path_shows_whole_folders(self):
        self.assertRegex(self.s, r"visible: crumbItem\.whole")
        for when in ("onContentXChanged", "onWidthChanged", "onKbChanged", "onPositioningComplete"):
            self.assertIn(when + ": locRow.fit()", self.s)
        got = js("""const row = [[0, 0, 80], [80, 14, 100], [180, 14, 120], [300, 14, 150]].map(([x, arrow, width], i) => ({ x, arrow, width, last: i === 3 }));
            const crumbRep = { count: 4, itemAt: i => row[i] }, crumbFlick = {}, out = [];
            const locRow = { fitOne: c => fitOne(c) };
            %s %s
            const at = (width, contentX, kb) => { Object.assign(crumbFlick, { width, contentX, kb }); fit(); out.push(row.map(c => c.whole ? 1 : 0).join("")); };
            at(500, 0, null); at(280, 170, null); at(280, 80, row[1]); at(280, 0, row[0]); at(100, 350, null); fitOne(null);
            console.log(JSON.stringify(out));""" % (func(self.s, "fit"), func(self.s, "fitOne")))
        self.assertEqual(got, ["1111", "0011", "0110", "1100", "0001"],
                         "it all fits; the end of a long one; the keyboard further up; at the start; narrower than one name: the folder shown")

    def test_a_name_longer_than_the_bar(self):
        label = next(b for b in objects(self.s, "Text") if prop(b, "id") == "crumbLabel")
        self.assertRegex(prop(label, "width"), r"^Math\.min\(implicitWidth, .*locRow\.nameRoom - x")
        self.assertRegex(value(self.s, "nameRoom"), r"^crumbFlick\.width - .*searchTag\.visible \?")
        self.assertEqual(prop(label, "elide"), "Text.ElideMiddle")

    @needs_node
    def test_press(self):
        got = js("const log = []; const locRow = { pn: { searchMode: false, go: p => log.push('go ' + p), startPathEdit: () => log.push('type') } };\n"
                 + func(self.s, "crumbPress") + """
            crumbPress("/a", false); crumbPress("/a/b", true); locRow.pn.searchMode = true; crumbPress("/a/b", true);
            console.log(JSON.stringify(log));""")
        self.assertEqual(got, ["go /a", "type", "go /a/b"], "a folder above opens, the one shown is typed over, a search goes back to it")


# ── 3. the keyboard's way round the window ───────────────────────────────────────────────────────────────────────────
@needs_node
class Keyboard(unittest.TestCase):
    """FiBody's functions as they are, on a model of the window: rail, toolbar, path, filter, and the window's own button."""
    WINDOW = """
        const Qt = new Proxy({ ShiftModifier: 1, ControlModifier: 2, AltModifier: 4, NoModifier: 0 }, { get: (t, k) => k in t ? t[k] : k });
        const Theme = new Proxy({}, { get: () => 8 });
        const scope = { name: "scope", parent: null };
        const chain = [], log = [];
        let kb = null;
        const item = (name, part, more) => { const it = Object.assign({ name, tabPart: part, parent: body, on: true, height: 20,
            press() { log.push("press " + name); }, forceActiveFocus() { kb = it; },
            nextItemInFocusChain(f) { const live = chain.filter(x => x.on || x === it), i = live.indexOf(it); return live[(i + (f ? 1 : live.length - 1)) % live.length]; } }, more || {});
            chain.push(it); return it; };
        const body = { name: "folder", parent: scope, get kb() { return kb; }, get lost() { return LOST; },
            forceActiveFocus() { kb = body; }, nextItemInFocusChain(f) { return f ? chain[0] : chain[chain.length - 1]; } };
        const win = { open: true, sheet: "", did: [], handleKey(ev) { if (WINKEYS.includes(ev.key)) { win.did.push(ev.key); return true; } return false; } };
        let WINKEYS = ["Key_F3", "Key_T", "Key_Return", "Key_Down", "Key_Up", "Key_Delete", "Key_Escape"];
        const places = ["Home", "Music", "Samples", "Trash"].map(n => item(n, "places", { tabHome: n === "Samples", menu() { log.push("menu " + n); } }));
        const tools = ["Back", "Up", "List", "Grid", "More"].map(n => item(n, "tools", { tabHome: n === "List" }));
        const path = ["~", "Pictures", "2026"].map(n => item(n, "path", { tabHome: n === "2026" }));
        const filter = item("filter", undefined);
        const close = item("close", undefined, { parent: scope });
        win.ap = { folderView: { nextItemInFocusChain: f => f ? close : filter } };
        body.win = win;
        FUNCS
        const key = (k, mods) => { const ev = { key: k, modifiers: mods || 0, accepted: false }; pressed(ev); return ev.accepted; };
        const walk = keys => keys.map(k => { const s = k.startsWith("+"); key("Key_" + k.replace("+", ""), s ? 1 : 0); return kb.name; });
        body.forceActiveFocus();
    """

    def run_js(self, code, lost="!kb"):
        s = read("files/FiBody.qml")
        funcs = "\n".join(func(s, n) for n in ("partOf", "inBody", "tabTo", "partKey", "around", "keep"))
        funcs += "\nObject.assign(body, { partOf, inBody, tabTo, partKey, around, keep });\n"
        m = re.search(r"Keys\.onPressed:\s*function \((\w+)\) \{", s)
        self.assertTrue(m, "the body hears the keys")
        funcs += "function pressed(%s) %s\n" % (m.group(1), braces(s, m.end() - 1))
        return js(self.WINDOW.replace("FUNCS", funcs).replace("LOST", lost) + code)

    def walk(self, *keys):
        return self.run_js("console.log(JSON.stringify(walk(%s)));" % json.dumps(keys))

    def test_tab_goes_from_part_to_part(self):
        self.assertEqual(self.walk("Tab", "Tab", "Tab", "Tab", "Tab"), ["Samples", "List", "2026", "filter", "close"],
                         "each part is entered at what is shown now")

    def test_and_back_the_same_way(self):
        self.assertEqual(self.walk("Tab", "Tab", "Tab", "+Tab", "+Tab", "+Tab", "+Tab"),
                         ["Samples", "List", "2026", "List", "Samples", "folder", "filter"])

    def test_backtab_is_shift_tab(self):
        self.assertEqual(self.walk("Tab", "Tab", "Backtab", "Backtab"), ["Samples", "List", "Samples", "folder"])

    def test_arrows_walk_inside_a_part(self):
        self.assertEqual(self.walk("Tab", "Up", "Up", "Up"), ["Samples", "Music", "Home", "Home"], "and stop at its end")
        self.assertEqual(self.walk("Tab", "Tab", "Right", "Left", "Left", "Left", "Left"), ["Samples", "List", "Grid", "List", "Up", "Back", "Back"])
        self.assertEqual(self.walk("Tab", "Tab", "Tab", "Left", "Left", "Up"), ["Samples", "List", "2026", "Pictures", "~", "~"])

    def test_the_way_back_to_the_folder(self):
        self.assertEqual(self.walk("Tab", "Escape", "Tab", "Right"), ["Samples", "folder", "Samples", "folder"])
        self.assertEqual(self.walk("Tab", "Tab", "Down", "Tab", "Tab", "Escape"), ["Samples", "List", "folder", "Samples", "List", "folder"])

    def test_enter_space_and_menu(self):
        got = self.run_js("""walk(["Tab", "Return", "Space", "Enter", "Menu", "Tab", "Menu", "Space"]);
                             console.log(JSON.stringify([log, win.did, kb.name]));""")
        self.assertEqual(got, [["press Samples"] * 3 + ["menu Samples", "press List"], [], "List"], "they are the stop's, never the folder's")

    def test_delete_on_a_place_never_reaches_the_files(self):
        got = self.run_js("""walk(["Tab", "Delete", "Tab", "Delete", "Tab", "Delete"]); const there = kb.name;
                             kb = body; key("Key_Delete"); console.log(JSON.stringify([there, win.did]));""")
        self.assertEqual(got, ["2026", ["Key_Delete"]], "only the folder's own Delete is the folder's")

    def test_nor_does_delete_with_shift_ctrl_or_alt(self):
        """Shift+Delete is the window's "delete for good" and asks about the files chosen in the folder: never from the rail."""
        got = self.run_js("""const out = [];
            for (const stop of [places[1], tools[2], path[0], body]) for (const mods of [0, 1, 2, 4, 3, 5, 6, 7]) {
                kb = stop; win.did = []; out.push([stop.name, mods, key("Key_Delete", mods), win.did.length, kb.name]);
            }
            console.log(JSON.stringify(out));""")
        for name, mods, taken, reached, now in got:
            self.assertEqual((taken, reached, now), (True, 1 if name == "folder" else 0, name), "Delete with modifiers %d on %s" % (mods, name))
        self.assertEqual(len(got), 32)

    def test_a_shortcut_with_ctrl_is_still_the_windows(self):
        got = self.run_js("""kb = places[1]; const a = key("Key_T", 2); kb = tools[1]; const b = key("Key_Return", 4);
                             console.log(JSON.stringify([a, b, win.did, log]));""")
        self.assertEqual(got, [True, True, ["Key_T", "Key_Return"], []], "Ctrl+T, Alt+Enter: not a press of the button")

    def test_any_other_key_is_the_folders(self):
        got = self.run_js("""walk(["Tab", "T"]); const a = kb.name; walk(["Tab", "F3"]);
                             console.log(JSON.stringify([a, kb.name, win.did, key("Key_F9")]));""")
        self.assertEqual(got, ["folder", "folder", ["Key_T", "Key_F3"], False], "a letter or a shortcut works, and the keyboard goes along")

    def test_a_stop_that_is_off_is_passed_over(self):
        got = self.run_js("""tools[0].on = tools[1].on = false; walk(["Tab", "Tab", "Left"]); console.log(JSON.stringify(kb.name));""")
        self.assertEqual(got, "List")

    def test_no_home_the_first_one(self):
        got = self.run_js("""places[2].tabHome = false; console.log(JSON.stringify(walk(["Tab", "Tab"])));""")
        self.assertEqual(got, ["Home", "List"], "a folder that is no place of the rail")

    def test_a_sheet_keeps_its_own_order(self):
        got = self.run_js("""win.sheet = "keys"; console.log(JSON.stringify([key("Key_Tab"), kb.name]));""")
        self.assertEqual(got, [False, "folder"])

    def test_the_keyboard_is_never_lost(self):
        got = self.run_js("""const out = []; kb = null; keep(); out.push(kb.name);
                             kb = null; win.sheet = "keys"; keep(); out.push(kb);
                             win.sheet = ""; win.open = false; keep(); out.push(kb);
                             out.push(around(scope), around(filter), inBody(filter), inBody(close)); console.log(JSON.stringify(out));""")
        self.assertEqual(got, ["folder", None, None, True, False, True, False])

    def test_every_stop_hands_its_keys_over(self):
        """Qt lets an item with activeFocusOnTab walk Tab itself, entry by entry, before anything above it hears the key; and it
        refuses (with a warning) to take that mark off the item that has the keyboard."""
        for f, name in (("files/FiSideEntry.qml", "se"), ("files/FiTile.qml", "t"), ("files/FiLocBar.qml", "crumbItem")):
            s = read(f)
            self.assertRegex(s, r"readonly property string tabPart: \"(places|tools|path)\"", f)
            self.assertRegex(s, r"Keys\.forwardTo: .*\.desk\]", f)
            self.assertRegex(s, r"activeFocusOnTab: %s\.activeFocus \|\| " % name, f)
            self.assertRegex(s, r"function press\(", f)
        self.assertRegex(read("files/FiPane.qml"), r"readonly property Item desk: body")


# ── 4. covers ────────────────────────────────────────────────────────────────────────────────────────────────────────
class Covers(unittest.TestCase):
    def setUp(self):
        self.s = read("MediaArt.qml")

    def test_no_effect_takes_its_mask_from_a_layer(self):
        """The empty big cover (PRP-0141)."""
        for f in MEDIA:
            self.assertEqual(trapped(read(f)), [], f)
        effects = [b for b in objects(self.s, "MultiEffect") if prop(b, "maskSource")]
        self.assertEqual(len(effects), 1, "the cover is cut round")
        tex = next(b for b in objects(self.s, "ShaderEffectSource") if prop(b, "id") == prop(effects[0], "maskSource"))
        shape = next(b for b in objects(self.s, "Item") if prop(b, "id") == prop(tex, "sourceItem"))
        self.assertNotIn("layer.", shape)
        self.assertIn("radius: root.radius", shape)

    @needs_node
    def test_address(self):
        cases = {
            "/home/a/Music/Low Hum/cover.jpg": "file:///home/a/Music/Low Hum/cover.jpg",
            "/m/Album #1/c.jpg": "file:///m/Album %231/c.jpg",
            "/m/Who?/c.jpg": "file:///m/Who%3F/c.jpg",
            "/m/100% Hits/c.jpg": "file:///m/100%25 Hits/c.jpg",
            "/m/a%20b/c.jpg": "file:///m/a%2520b/c.jpg",                    # a folder really called that
            "/m/Björk/ça.jpg": "file:///m/Björk/ça.jpg",
            "file:///m/Album%20%231/c.jpg": "file:///m/Album%20%231/c.jpg",  # already an address: not written twice
            "file:///m/Album #1/c.jpg": "file:///m/Album %231/c.jpg",
            "file:///m/Who?/c.jpg": "file:///m/Who%3F/c.jpg",
            "file:///m/c.jpg?v=2": "file:///m/c.jpg?v=2",
            "FILE:///m/a#b/c.jpg": "FILE:///m/a%23b/c.jpg",
            "https://i.example/image/ab?size=640&x=/1": "https://i.example/image/ab?size=640&x=/1",
            "http://127.0.0.1:8080/art#1": "http://127.0.0.1:8080/art#1",
            "data:image/png;base64,iVBORw0K/+==": "data:image/png;base64,iVBORw0K/+==",
            "": "",
        }
        got = js(func(self.s, "_url") + "console.log(JSON.stringify([%s.map(_url), [_url(null), _url(undefined)]]));" % json.dumps(list(cases)))
        self.assertEqual(dict(zip(cases, got[0])), cases)
        self.assertEqual(got[1], ["", ""], "no art is no address, never the word null")

    @needs_node
    def test_when_a_cover_is_on_screen(self):
        got = js("""const Image = { Null: 0, Ready: 1, Loading: 2, Error: 3 }, out = {};
            for (const [n, status, w, late] of [["first load", 2, 0, false], ["ready", 1, 300, false], ["next song, old cover held", 2, 300, false],
                ["next song, slow", 2, 300, true], ["failed", 3, 0, false], ["no art", 0, 0, false], ["failed, picture still held", 3, 300, false]]) {
                const img = { status, implicitWidth: w }, root = { _late: late };
                const ready = %s; root.ready = ready;
                out[n] = [ready, !!(%s)];
            }
            console.log(JSON.stringify(out));""" % (value(self.s, "ready"), self.letter()))
        self.assertEqual(got, {
            "first load": [False, False], "ready": [True, True], "next song, old cover held": [True, False], "next song, slow": [False, True],
            "failed": [False, True], "no art": [False, True], "failed, picture still held": [False, True]},
            "[the cover is drawn, the sleeve under it has its letter]")

    def letter(self):
        return next(prop(b, "visible") for b in objects(self.s, "Text") if prop(b, "text") == "root._initial")

    def test_one_of_the_two_is_always_drawn(self):
        """The cover or the sleeve: there is no state in which both are off, which is what an empty square is."""
        effect = next(b for b in objects(self.s, "MultiEffect") if prop(b, "maskSource"))
        self.assertEqual(prop(effect, "visible"), "root.ready")
        sleeve = next(b for b in objects(self.s, "Rectangle") if "root._initial" in b)
        self.assertEqual(prop(sleeve, "visible"), "!root.ready")

    @needs_node
    def test_patience(self):
        img = next(b for b in objects(self.s, "Image") if prop(b, "id") == "img")
        m = re.search(r"onStatusChanged:\s*\{", img)
        got = js("""const Image = { Null: 0, Ready: 1, Loading: 2, Error: 3 }, img = {}, root = {}, out = []; let run = false;
            const patience = { restart() { run = true; }, stop() { run = false; } };
            const changed = () => %s;
            for (const s of [2, 1, 2, 3, 2, 0]) { img.status = s; root._late = true; changed(); out.push([run, root._late]); }
            console.log(JSON.stringify(out));""" % braces(img, m.end() - 1))
        self.assertEqual(got, [[True, True], [False, False]] * 3, "it runs while a picture loads and is over with any answer")
        timer = next(b for b in objects(self.s, "Timer") if prop(b, "id") == "patience")
        self.assertEqual(prop(timer, "onTriggered"), "root._late = true")
        self.assertTrue(200 <= int(prop(timer, "interval")) <= 1000, "long enough for a file, short enough for a wrong cover")

    @needs_node
    def test_one_decode_per_size(self):
        img = next(b for b in objects(self.s, "Image") if prop(b, "id") == "img")
        for k, v in (("asynchronous", "true"), ("cache", "true"), ("retainWhileLoading", "true"), ("source", "root._url(root.art)")):
            self.assertEqual(prop(img, k), v, k)
        self.assertEqual(len(re.findall(r"sourceSize", img)), 1, "one size, written once: two bindings decode every picture twice")
        m = re.search(r"sourceSize:\s*\{", img)
        got = js("""const Qt = { size: (w, h) => [w, h] }, size = (width, height, dpr) => { const root = { width, height }, Theme = { dpr }; return (() => %s)(); };
            console.log(JSON.stringify([size(0, 0, 1), size(40, 40, 1), size(340, 340, 1), size(340, 340, 1.25), size(300, 168, 2)]));""" % braces(img, m.end() - 1))
        self.assertEqual(got, [[64, 64], [64, 64], [340, 340], [425, 425], [600, 600]], "device pixels, never a decode at nothing")

    def test_every_cover_of_the_pass_is_this_one(self):
        for f in ("MediaNow.qml", "MediaDeck.qml"):
            covers = objects(read(f), "MediaCover")             # T-0258: the sleeve with its cut edge; without a picture it is drawn from title and artist
            self.assertTrue(covers, f)
            for c in covers:
                self.assertTrue(prop(c, "art"), f)
                self.assertTrue(prop(c, "title"), f + ": the sleeve has a name to go by")


# ── 5. queues ────────────────────────────────────────────────────────────────────────────────────────────────────────
def song(i, folder="Music"):
    return "/home/a/%s/Artist %03d/Älbum %d/%02d Song number %05d.mp3" % (folder, i % 400, i % 3, i % 20, i)


class MediaWindow(unittest.TestCase):
    """Media.qml's own functions and bindings on a model of the window. Its jobs are started and answered by hand, and the
    player at the other end does what `media-io.py ctl` has it do."""
    STATE = ("lines", "jobsOn", "over", "marks", "markN", "marksWritten", "handed", "dealt", "sorts")
    BINDINGS = ("tracks", "songsByMark", "albumOrder", "songsRows", "newest", "recentRows", "lovedRows", "keptRows")
    FUNCS = ("io", "run", "runInLine", "_nextInLine", "forgetWaiting", "parts", "mixWords", "workOut", "refresh", "careToo", "refreshCare", "lovedOf", "ratingOf", "_put", "_mark", "love",
             "rate", "smartAgain", "smartPaths", "ctl", "ctlLast", "list", "playPaths", "queueSongs", "playNext", "addToQueue",
             "queueClear", "onKey", "sortedRows", "sortSteps", "_merge", "_places", "_each", "sayOf")
    MODEL = """
        const Qt = new Proxy({ ShiftModifier: 1, ControlModifier: 2, AltModifier: 4 }, { get: (t, k) => k in t ? t[k] : k });
        const qsTr = x => x, sheets = { open: false }, Quickshell = { shellPath: n => "/shell/" + n };
        String.prototype.arg = function (x) { return this.replace(/%1/, x); };
        const ML = (() => { LIB; return { sorted, fold, cmp, FIELDS, fieldKind, ruleMatch }; })();
        const smartSoon = { on: false, restart() { this.on = true; } }, refreshSoon = { on: false, restart() { this.on = true; } }, workLater = { running: false, restart() { this.running = true; } };
        const jobs = [], said = [], player = { list: [], at: 0, playing: false };
        const jobComp = { createObject(parent, given) {
            const job = Object.assign({ answered: false, running: true, gone: 0, wrote: "" }, given);
            ANSWER
            job.answer = answer;
            job.stdinEnabled = STDIN;
            job.write = x => { if (!job.stdinEnabled) throw new Error("its stdin is closed"); job.wrote += x; };
            job.destroy = () => { job.gone++; };
            job.starts = () => { STARTED };
            job.says = text => (function () STREAM).call({ text });
            job.ends = () => { job.running = false; RUNNING };
            jobs.push(job); return job; } };
        const win = { STATE, BINDINGS,
            lib: {}, byPath: {}, loading: false, reloadAgain: false, autoMixesKey: null, enriching: false, loaded: false, working: false, workedKey: "", nowTs: 1700000000, curTable: null, songsSort: "title", songsDesc: false,
            viaIpc: true, shuffle: false, polls: 0, pollNow() { win.polls++; }, say(x) { said.push(x); }, enrich() {} };
        FUNCS
        // the helper and the player: one job from start to end
        const ran = [];
        const finish = job => {
            job.starts();
            const [verb, how, ...rest] = job.command.slice(2), waits = !how && verb === "play";
            if (waits && job.stdinEnabled) throw new Error("the helper would wait for the end of its stdin for ever");
            ran.push([verb].concat(how ? [how] : []).join(" "));
            if (verb === "play") { player.list = JSON.parse(job.wrote || how).paths; player.at = JSON.parse(job.wrote || how).start; player.playing = true; }
            if (how === "append") { player.list.push(...rest); player.playing = true; }
            if (how === "insert-next") player.list.splice(player.at + 1, 0, ...rest);
            if (how === "clear") { player.list = player.list.slice(player.at, player.at + 1); player.at = 0; }
            if (how === "stop") { player.list = []; player.playing = false; }
            job.says('{"ok": true}'); job.ends(); };
        const open = () => jobs.filter(j => !j.answered);
        const finishAll = () => { let most = 0; while (open().length) { most = Math.max(most, open().length); finish(open()[0]); } return most; };
        const biggest = () => Math.max(...jobs.map(j => Math.max(...j.command.map(a => Buffer.byteLength(a)))));
        const whole = () => Math.max(...jobs.map(j => j.command.reduce((n, a) => n + Buffer.byteLength(a) + 9, 0)));
        const library = tracks => { win.lib = { tracks, smart: [] }; win.byPath = {}; tracks.forEach(t => { win.byPath[t.path] = t; }); };
        const show = x => console.log(JSON.stringify(x));
    """

    def run_js(self, code, **data):
        s = read("Media.qml")
        job = next(b for b in objects(s, "Process") if prop(b, "id") == "job")
        with open(os.path.join(QS, "MediaLib.js"), encoding="utf-8") as fh:
            lib = re.sub(r"(?m)^\.pragma.*$", "", fh.read())
        model = self.MODEL
        for mark, text in (("LIB", lib), ("ANSWER", func(job, "answer")), ("STDIN", prop(job, "stdinEnabled")), ("STARTED", handler(job, "onStarted")),
                           ("STREAM", handler(job, "onStreamFinished")), ("RUNNING", handler(job, "onRunningChanged")),
                           ("STATE", ", ".join("%s: %s" % (n, value(s, n)) for n in self.STATE)),
                           ("BINDINGS", ", ".join(getter(s, n) for n in self.BINDINGS)),
                           ("FUNCS", "\n".join(func(s, n) for n in self.FUNCS) + "\nObject.assign(win, { %s });" % ", ".join(self.FUNCS))):
            model = re.sub(r"\b%s\b" % mark, lambda m, text=text: text, model, count=1)
        return js(model + "".join("const %s = %s;\n" % (k, json.dumps(v)) for k, v in data.items()) + code)


@needs_node
class Queues(MediaWindow):
    ONE_ARGUMENT = 128 * 1024           # what Linux takes in one argument, whatever the whole command line may have
    ALL = [song(i) for i in range(10000)]

    def test_ten_thousand_songs_go_by_stdin(self):
        got = self.run_js("""win.playPaths(ALL, 5000, false, "Songs"); const job = jobs[0], big = biggest(); finish(job);
            show([jobs.length, job.command, big, JSON.parse(job.wrote), job.stdinEnabled, player.list.length, win.jobsOn, said, win.playingFrom]);""", ALL=self.ALL)
        jobs, command, big, sent, still_open, played, on, said, came_from = got
        self.assertEqual((jobs, command), (1, ["python3", "/shell/media-io.py", "play"]))
        self.assertLess(big, 200)
        self.assertEqual(sent, {"paths": self.ALL, "start": 5000, "shuffle": False})
        self.assertFalse(still_open, "its stdin is closed, or the helper reads on for ever")
        self.assertEqual((played, on, said, came_from), (10000, 0, [], "Songs"))
        self.assertGreater(len(json.dumps(self.ALL[:2500])), self.ONE_ARGUMENT, "a quarter of them would not have fitted into an argument")

    def test_a_job_answers_once(self):
        got = self.run_js("""const out = [];
            const one = (does, cb) => { const heard = []; win.run(["x"], cb || (j => heard.push(j))); const job = jobs[jobs.length - 1]; does(job); out.push([heard, win.jobsOn, job.gone]); };
            one(j => { j.starts(); j.says('{"ok": true}'); j.ends(); });
            one(j => { j.starts(); j.says("Traceback"); j.ends(); });
            one(j => { j.ends(); });
            const log = console.log; console.log = () => {}; one(j => { j.starts(); j.says("{}"); j.ends(); }, () => { throw new Error("x"); }); console.log = log;
            show(out);""")
        self.assertEqual(got, [[[{"ok": True}], 0, 1], [[None], 0, 1], [[None], 0, 1], [[], 0, 1]],
                         "an answer; no JSON; one that never started; a callback that fails")

    def test_a_play_that_never_started_is_said(self):
        got = self.run_js("""win.playPaths(["/a.mp3"], 0); jobs[0].ends(); const first = said.slice(), on = win.jobsOn;
            win.playPaths(["/b.mp3"], 0); finish(jobs[1]); show([first, on, said.length, player.list, win.polls]);""")
        self.assertEqual(got, [["Could not play that."], 0, 1, ["/b.mp3"], 2], "and the next one goes through")

    def test_songs_added_to_a_queue_keep_their_order(self):
        """The player takes some 280 songs in one go and drops the rest, so they go in parts, one after the other."""
        q, new = [song(i, "Queue") for i in range(3)], self.ALL[:1400]
        for how, want in (("addToQueue", q + new), ("playNext", q[:1] + new + q[1:])):
            got = self.run_js("""player.list = Q.slice(); win[HOW](NEW); const at_once = finishAll();
                show([player.list, at_once, Math.max(...jobs.map(j => j.command.length - 4)), whole(), win.jobsOn, win.polls, said]);""", Q=q, NEW=new, HOW=how)
            self.assertEqual(got[0], want, how)
            self.assertEqual(got[1], 1, how + ": never two at the same time")
            self.assertLessEqual(got[2], 200, how)
            self.assertLess(got[3], 1 << 20, how)
            self.assertEqual(got[4:6], [0, 1], how)
            self.assertEqual(len(got[6]), 1, how + ": said once")

    def test_parts(self):
        got = self.run_js("""const long = "x".repeat(4000), sizes = p => p.map(x => x.length);
            show([sizes(win.parts(ALL.slice(0, 450), 200)), sizes(win.parts(Array(120).fill(long), 200)), win.parts([], 200),
                  [].concat(...win.parts(ALL, 200)).length, sizes(win.parts(["y".repeat(300000), "a"], 5))]);""", ALL=self.ALL)
        self.assertEqual(got, [[200, 200, 50], [50, 50, 20], [], 10000, [1, 1]], "by number and by length, none left out")

    def test_a_new_list_drops_what_still_waited(self):
        got = self.run_js("""player.list = ["/old.mp3"]; win.addToQueue(ALL.slice(0, 1000)); win.playPaths(["/new.mp3", "/n2.mp3"], 0); win.playPaths(["/last.mp3"], 0);
            finishAll(); show([player.list, ran, win.jobsOn, win.lines.player.length]);""", ALL=self.ALL)
        self.assertEqual(got, [["/last.mp3"], ["ctl append", "play"], 0, 0])

    def test_stop_and_clear_have_the_last_word(self):
        """A song that goes in after a stop starts the player again."""
        got = self.run_js("""const out = [];
            for (const last of [() => win.onKey({ key: "Key_MediaStop", modifiers: 0 }), () => win.queueClear()]) {
                player.list = ["/now.mp3"]; player.at = 0; ran.length = 0; win.addToQueue(ALL.slice(0, 1000)); last(); finishAll();
                out.push([player.list, player.playing, ran.slice()]);
            }
            show(out);""", ALL=self.ALL)
        self.assertEqual(got, [[[], False, ["ctl append", "ctl stop"]], [["/now.mp3"], True, ["ctl append", "ctl clear"]]])

    def test_the_end_of_a_long_queue_is_known_by_its_count(self):
        """The helper names the first 800 songs of a queue. "Sleep at the end of Up Next" must not take song 800 for the last."""
        s = read("Media.qml")
        m = re.search(r"if \((\(win\.viaIpc \?.*?\))\s*&& win\.lenSec > 0 && win\.lenSec - win\.posSec < 1\.2\) win\.sleepNow\(\);", s)
        self.assertTrue(m, "the sleep timer's own question")
        got = js("""const out = []; for (const [viaIpc, qIndex, count, left] of [[true, 799, 10000, 0], [true, 9999, 10000, 0], [true, 0, 2, 1], [true, 1, 2, 0], [false, 0, 0, 0], [false, 0, 0, 3]]) {
            const win = { viaIpc, qIndex, ipc: { count }, upNext: Array(left) }; out.push(%s); } console.log(JSON.stringify(out));""" % m.group(1))
        self.assertEqual(got, [False, True, False, True, True, False])


class RealHelper(unittest.TestCase):
    """media-io.py itself, in a home of its own: no bus, no sound, and a player that only writes down how it was called."""
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="nyxus-media-test-")
        self.addCleanup(tmp.cleanup)
        self.home = tmp.name
        for d in ("bin", "run", ".cache/nyxus"):
            os.makedirs(os.path.join(self.home, d))
        with open(os.path.join(self.home, "bin", "mpv"), "w", encoding="utf-8") as fh:
            fh.write('#!/bin/sh\nfor a; do echo "$a"; done > "$HOME/mpv.txt.new"\n: > "$HOME/.cache/nyxus/media.sock"\n'
                     'read_all() { while IFS= read -r l; do echo "$l"; done; }\nread_all < "$HOME/mpv.txt.new" > "$HOME/mpv.txt"\n')
        os.chmod(os.path.join(self.home, "bin", "mpv"), 0o755)
        self.env = {"HOME": self.home, "PATH": os.path.join(self.home, "bin"), "XDG_RUNTIME_DIR": os.path.join(self.home, "run"), "LANG": "C.UTF-8",
                    "NYXUS_MEDIA_NO_MPRIS": "1", "NYXUS_MEDIA_AO": "null", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
                    "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent", "PYTHONDONTWRITEBYTECODE": "1"}

    def helper(self, *args, **more):
        return subprocess.run([sys.executable, "-I", "-B", os.path.join(QS, "media-io.py"), *args], capture_output=True, text=True, timeout=60,
                              cwd=self.home, env=self.env, **more)

    def test_it_plays_ten_thousand_songs_from_stdin(self):
        paths = [song(i).replace("/home/a", self.home) for i in range(10000)]
        os.makedirs(os.path.dirname(paths[5000]))       # its drive is there: without that the helper says so instead
        ask = json.dumps({"paths": paths, "start": 5000, "shuffle": False})
        r = self.helper("play", input=ask)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual(json.loads(r.stdout), {"ok": True, "n": 10000, "via": "mpv"})
        with open(os.path.join(self.home, ".cache/nyxus/media-queue.m3u8"), encoding="utf-8") as fh:
            self.assertEqual(fh.read().splitlines(), ["#EXTM3U"] + paths, "every one of them, in order")
        for _ in range(100):
            if os.path.exists(os.path.join(self.home, "mpv.txt")):
                break
            time.sleep(0.05)
        with open(os.path.join(self.home, "mpv.txt"), encoding="utf-8") as fh:
            argv = fh.read().split("\n")
        self.assertIn("--playlist-start=5000", argv)
        self.assertIn(os.path.join(self.home, ".cache/nyxus/media-queue.m3u8"), argv, "the player reads them from the file")
        with self.assertRaises(OSError, msg="as an argument, as it was before, the helper does not even start"):
            self.helper("play", ask)


# ── 6. marks ─────────────────────────────────────────────────────────────────────────────────────────────────────────
@needs_node
class Marks(MediaWindow):
    """Hearts and stars, audit E7: each one used to list the whole library again."""
    NAMES = "Slow Rain Glass Harbor Neon Été Straße Übung Ärger Señor Night River Paper".split()

    def library(self, n, seed=1):
        r, now = random.Random(seed), int(time.time())
        def name(k): return " ".join(r.choice(self.NAMES) for _ in range(k))
        def day(p): return now - r.randint(0, 90) * 86400 - 43200 if r.random() < p else 0
        # titles are all different: only then is the order of equal songs one that can be compared
        rows = [{"path": song(i), "title": "%s %05d" % (name(2), i), "artist": name(1), "album": name(1), "albumArtist": "", "genre": r.choice(["Rock", "Jazz", ""]),
                 "year": r.choice([0, 1999, 2020]), "plays": r.randint(0, 3), "skips": r.randint(0, 2), "rating": r.choice([0, 0, 0, 1, 3, 5]), "loved": r.random() < .2,
                 "added": day(1), "last": day(.5), "duration": float(r.randint(60, 400)), "format": r.choice(["mp3", "flac"]), "kept": r.random() < .1,
                 "track": r.randint(1, 12), "disc": 1, "art": r.choice(["", "/c/1.jpg", "/c/2.jpg", "/c/3.jpg", "/c/4.jpg", "/c/5.jpg"])} for i in range(n)]
        return sorted(rows, key=lambda t: t["title"].casefold())

    def test_one_small_job_and_no_listing(self):
        got = self.run_js("""library(T); const p = T.find(t => !t.loved).path, had = win.lovedRows.length;
            win.love([p], true); const at_once = [win.lovedOf(win.byPath[p]), win.byPath[p].loved, win.lovedRows.length - had, win.lovedOf({ path: p, loved: false })];
            win.rate([p], 4); finishAll(); if (smartSoon.on) win.smartAgain();
            show([at_once, win.ratingOf(win.byPath[p]), win.byPath[p].rating, jobs.map(j => j.command.slice(2).map(a => a === p ? "SONG" : a)), refreshSoon.on, win.loading, win.jobsOn]);""",
                          T=self.library(60))
        self.assertEqual(got[0], [True, True, 1, True], "drawn at once, also on a row that holds a copy of the song")
        self.assertEqual(got[1:3], [4, 4])
        self.assertEqual(got[3], [["love", "on", "SONG"], ["rate", "4", "SONG"]])
        self.assertEqual(got[4:], [False, False, 0], "no listing, now or later")

    def test_two_stars_are_written_in_the_order_they_were_given(self):
        got = self.run_js("""library(T); const p = T[0].path; win.rate([p], 5); win.rate([p], 2); const first = open().length; const most = finishAll();
            show([first, most, ran, win.byPath[p].rating, win.marksWritten]);""", T=self.library(5))
        self.assertEqual(got, [1, 1, ["rate 5", "rate 2"], 2, 2])

    def test_every_song_at_once(self):
        got = self.run_js("""library(T); win.love(T.map(t => t.path), true); const most = finishAll();
            show([most, jobs.length > 1, whole(), [].concat(...jobs.map(j => j.command.slice(4))).length, win.lovedRows.length, win.marksWritten, win.jobsOn]);""", T=self.library(9000))
        self.assertEqual(got[:2], [1, True])
        self.assertLess(got[2], 1 << 20)
        self.assertEqual(got[3:], [9000, 9000, 1, 0])

    def test_a_heart_given_while_the_library_is_listed(self):
        """The listing may have read the file before the heart was in it: the heart stays, and so does its place in a playlist."""
        smart = {"name": "L", "rules": [{"field": "loved", "op": "is", "value": "true"}], "match": "all", "limit": 0, "sort": "title", "paths": [], "count": 0, "art": []}
        lib = [dict(t, loved=False) for t in self.library(20)]
        got = self.run_js("""library(T); const p = T[7].path, fresh = () => JSON.stringify({ tracks: T0, smart: [SMART] });
            win.refresh(); const listing = jobs[0]; win.love([p], true); finish(jobs[1]); win.smartAgain(); smartSoon.on = false;
            listing.says(fresh()); listing.ends(); const out = [win.byPath[p].loved, win.lovedOf(win.byPath[p]), win.marks.length, smartSoon.on];
            win.smartAgain(); out.push(win.lib.smart[0].paths.length, win.lib.smart[0].count);
            win.refresh(); const next = jobs[jobs.length - 1]; next.says(fresh()); next.ends(); out.push(win.byPath[p].loved, win.marks.length, Object.keys(win.over).length);
            show(out);""", T=lib, T0=[dict(t) for t in lib], SMART=smart)
        self.assertEqual(got, [True, True, 1, True, 1, 1, False, 0, 0], "and the next listing, begun after it was written, has the say")

    def test_names_and_mixes_are_worked_out_when_the_songs_change_and_not_for_a_heart(self):
        got = self.run_js("""const out = []; let at = 0;
            const more = () => { const x = jobs.slice(at).map(j => j.command.slice(2)); at = jobs.length; return x; };
            library(T); win.loaded = true; Object.assign(win.lib, { trackCount: 20, totalSec: 900, folders: ["/m"] });
            win.workOut(); win.workOut(); out.push(more()); jobs[0].says('{"ok": true}'); jobs[0].ends(); out.push(more());
            jobs[1].says('{"ok": true, "same": true, "pending": 0}'); jobs[1].ends(); out.push(more());
            win.love([T[3].path], true); const heart = more(); win.workOut(); out.push(heart[0][0], more());
            win.lib.trackCount = 21; win.workOut(); out.push(more()); jobs[jobs.length - 1].says('{"ok": true, "busy": true}'); jobs[jobs.length - 1].ends(); out.push(workLater.running, more());
            workLater.running = false; win.autoMixesKey = false; win.workOut(); out.push(more()); win.working = false; win.enriching = true; win.nowTs += 86400; win.workOut(); out.push(more());
            show(out);""", T=self.library(20))
        self.assertEqual(got, [[["refresh", "quick"]], [["list", "names", "--known"]], [], "love", [], [["refresh", "quick"]], True, [], [["refresh", "quick", "--auto-mixes=off"]], []])

    def test_a_heart_that_could_not_be_written(self):
        got = self.run_js("""library(T); const p = T.find(t => !t.loved).path; win.love([p], true); jobs[0].ends();
            const again = jobs[1].command.slice(2); jobs[1].says(JSON.stringify({ tracks: T0, smart: [] })); jobs[1].ends();
            show([again, win.lovedOf(win.byPath[p]), win.marks.length, win.jobsOn]);""", T=self.library(20), T0=self.library(20))
        self.assertEqual(got, [["list", "names", "--known"], False, 0, 0], "then the library is listed after all, and the window shows what is in it")

    def test_songs_by_hearts_and_stars(self):
        """Dealt out over the album order, they stand as a full sort would have them."""
        got = self.run_js("""library(T); const bad = [], names = r => r.map(t => t.title).join();
            for (const key of ["loved", "rating"]) for (const desc of [false, true]) {
                win.songsSort = key; win.songsDesc = desc;
                for (let i = 0; i < 6; i++) { win.rate([T[i * 31].path], i % 6); win.love([T[i * 17].path], i % 2 > 0); }
                if (names(win.songsRows) !== names(ML.sorted(win.tracks, key, desc))) bad.push([key, desc]);
            }
            const dealt = win.dealt; T[3].rating = 9; T[4].rating = -1;
            show([bad, win.songsRows.length, dealt]);""", T=self.library(400))
        self.assertEqual(got, [[], 400, 24], "the rows are dealt out again for their own mark only; stars no one can give lose no song")

    def test_a_heart_sorts_nothing_again(self):
        s = read("Media.qml")
        for name in ("albumOrder", "songsRows", "newest", "albumsShown", "artistsShown", "historyRows", "recentlyPlayedAlbums"):
            self.assertNotRegex(value(s, name), r"win\.(over|lib|marks|lovedOf|ratingOf)\b", name)
        self.assertRegex(value(s, "songsRows"), r"win\.dealt")

    def test_a_table_sorted_by_them_gets_its_rows_anew(self):
        got = self.run_js("""library(T); const out = [], p = T[0].path;
            for (const key of ["", "title", "loved", "rating"]) { win.curTable = { sortKey: key }; const was = win.handed; win.love([p], true); out.push(win.handed - was); }
            show(out);""", T=self.library(5))
        self.assertEqual(got, [0, 0, 1, 0])
        s = read("Media.qml")
        self.assertIn("win.handed", func(s, "rowsOf"))
        for name in ("recentRows", "keptRows"):
            self.assertIn("win.handed", value(s, name), name)

    def test_smart_playlists_come_out_as_the_helper_has_them(self):
        r, lib = random.Random(5), self.library(260)
        texts = ["été", "Ete", "strasse", "STRASSE", "Straße", "r", "Rain", "", "Jazz", "mp3"]
        def rule():
            f = r.choice(["loved", "loved", "rating", "rating", "title", "artist", "album", "genre", "format", "year", "plays", "skips", "duration", "added", "last", "kept", "nosuch"])
            if f in ("loved", "kept"): return {"field": f, "op": r.choice(["is", "isnot"]), "value": r.choice(["true", "false"])}
            if f in ("added", "last"): return {"field": f, "op": r.choice(["within", "notwithin"]), "value": r.choice(["7", "30", "1.9", ""])}
            if f in ("rating", "year", "plays", "skips", "duration"):
                return {"field": f, "op": r.choice(["gt", "lt", "is", "isnot", "gte", "lte"]), "value": r.choice(["0", "2", "3", "5", "200", "2000", "x"])}
            return {"field": f, "op": r.choice(["is", "isnot", "contains", "notcontains", "starts"]), "value": r.choice(texts)}
        defs = [{"name": "S%d" % i, "match": r.choice(["all", "any"]), "rules": [rule() for _ in range(r.randint(0, 3))], "limit": r.choice([0, 0, 5, 25, 100]),
                 "sort": r.choice(["added", "last", "plays", "rating", "year", "title", "artist", "album", "none", ""])} for i in range(240)]
        marks = [[[r.choice(lib)["path"] for _ in range(r.randint(1, 4))], r.choice([{"loved": True}, {"loved": False}, {"rating": r.randint(0, 5)}])] for _ in range(12)]
        after = {t["path"]: dict(t) for t in lib}
        steps = []                                          # the library after each third of the marks
        for i, (paths, patch) in enumerate(marks):
            for p in paths:
                after[p].update(patch)
            if i % 4 == 3:
                steps.append([dict(t) for t in after.values()])
        code = ("import importlib.util, json, sys\n"
                "s = importlib.util.spec_from_file_location('io', sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
                "defs, libs = json.load(sys.stdin)\n"
                "json.dump([[[m._smart_eval(d, l), m._mix_art([t for q in m._smart_eval(d, l)[:40] for t in l if t['path'] == q])] for d in defs] for l in libs], sys.stdout)\n")
        with tempfile.TemporaryDirectory(prefix="nyxus-media-test-") as home:
            p = subprocess.run([sys.executable, "-I", "-B", "-c", code, os.path.join(QS, "media-io.py")], input=json.dumps([defs, [lib] + steps]), capture_output=True,
                               text=True, timeout=60, cwd=home, env={"HOME": home, "XDG_RUNTIME_DIR": home, "PATH": "/nonexistent", "LANG": "C.UTF-8"})
        self.assertEqual((p.returncode, p.stderr), (0, ""))
        helper = json.loads(p.stdout)
        got = self.run_js("""library(T); win.lib.smart = DEFS.map((d, i) => Object.assign(d, { paths: FIRST[i][0], count: FIRST[i][0].length, art: FIRST[i][1] }));
            const out = []; MARKS.forEach(([paths, patch], i) => { patch.loved === undefined ? win.rate(paths, patch.rating) : win.love(paths, patch.loved);
                if (i % 4 === 3) { win.smartAgain(); out.push(win.lib.smart.map(d => [d.paths, d.art, d.count])); } });
            show(out);""", T=lib, DEFS=[dict(d) for d in defs], FIRST=helper[0], MARKS=marks)
        moved = 0
        for want, have, before in zip(helper[1:], got, helper):
            for d, w, h, b in zip(defs, want, have, before):
                self.assertEqual(h[0], w[0], d)
                self.assertEqual(h[2], len(w[0]), d)
                if h[0] != b[0]:
                    moved += 1
                    self.assertEqual(h[1], w[1], d)
        self.assertGreater(moved, 60, "the marks did change many of them")

    def test_a_shuffled_playlist_keeps_its_order(self):
        """The helper shuffles anew when it lists; for one heart the window does not."""
        d = {"name": "R", "rules": [{"field": "loved", "op": "is", "value": "true"}], "match": "all", "limit": 0, "sort": "random"}
        got = self.run_js("""library(T); const l = T.filter(t => t.loved).map(t => t.path).reverse(), n = T.find(t => !t.loved).path;
            win.lib.smart = [Object.assign(D, { paths: l, count: l.length, art: [] })]; win.love([n], true); win.love([l[1]], false); win.smartAgain();
            show(JSON.stringify(win.lib.smart[0].paths) === JSON.stringify(l.filter(p => p !== l[1]).concat([n])));""", T=self.library(60), D=d)
        self.assertTrue(got)


if __name__ == "__main__":
    unittest.main(verbosity=2)
