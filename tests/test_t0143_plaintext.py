"""T-0143: text from outside is drawn as it is, never as HTML, in the rest of the shell's views.

A QML Text defaults to Text.AutoText: a Bluetooth device, song, driver or package whose name looks like HTML is rendered
as HTML. So in these files every Text whose `text:` is not a fixed string says PlainText, whatever the value is called.
Where our own markup is meant, the words from outside are escaped first. One test per group of views.
Run: python3 -m unittest tests.test_t0143_plaintext"""
import importlib.util, re, sys, unittest
from pathlib import Path

QS = Path(__file__).resolve().parent.parent / "quickshell"

_spec = importlib.util.spec_from_file_location("check_plaintext", QS / "scripts" / "check-plaintext.py")
cp = importlib.util.module_from_spec(_spec)
_argv, sys.argv = sys.argv, ["check-plaintext", str(QS)]
sys.dont_write_bytecode = True          # the tree must stay clean (test_repo_clean)
_spec.loader.exec_module(cp)
sys.argv = _argv

# a fixed string, or qsTr() of one: nothing from outside can be in it
FIXED = re.compile(r'\s*(qsTr\(\s*""\s*\)|"")\s*')
INLINE = re.compile(r"(?<![\w.$])component\s+(\w+)\s*:\s*(?:Text|Label)\s*\{")
# markup on purpose: (file, the whole expression as it was when it was read)
MARKUP = {
    ("ClockApp.qml", """qsTr("Next alarm in %1").arg("<b><font color='" + Theme.swaTextValue + "'>" + win.shortDur(np.away) + "</font></b>")"""),
    ("ClockApp.qml", """win.esc(sg.modelData.city) + " <font color='" + Theme.swaTextSoft + "'>" + win.esc(sg.modelData.region) + " · " + CW.utcLabel(sg.modelData.utc) + "</font>\""""),
    ("DropGlance.qml", "Syn.highlight(ed.text, g.lang, g.pal)"),       # ScratchSyntax.js escapes every token
    ("ReaderSide.qml", "row.title"),                                   # rich only where Reader.markSnip has escaped it
}


def loose(name):
    """Every computed text of the file that is not drawn as plain text, and how many there are in all."""
    src = (QS / name).read_text(encoding="utf-8")
    bad, total = [], 0
    for m in cp.OPEN.finditer(src):
        if m.group(1) in cp.PLAIN_DEFAULT:
            continue
        own = cp.own_level(src[m.end():cp.block_end(src, m.end()) - 1])
        expr, at = cp.text_expr(own)
        if expr is None or FIXED.fullmatch(cp.strip_strings(expr)):
            continue
        total += 1
        fmt, expr = cp.RICH.search(own), " ".join(expr.split())
        if not (fmt and fmt.group(1).strip() == "Text.PlainText") and (name, expr) not in MARKUP:
            bad.append("%s:%d: %s" % (name, src.count("\n", 0, m.end()) + own.count("\n", 0, at) + 1, expr[:90]))
    for m in INLINE.finditer(src):
        own = cp.own_level(src[m.end():cp.block_end(src, m.end()) - 1])
        if not re.search(r"\btextFormat\s*:\s*Text\.PlainText", own):
            bad.append("%s: component %s is not plain by default" % (name, m.group(1)))
    return bad, total


class T(unittest.TestCase):
    def plain(self, *names):
        for name in names:
            with self.subTest(file=name):
                bad, total = loose(name)
                self.assertGreater(total, 0, "the scan is broken")
                self.assertEqual(bad, [], "\n" + "\n".join(bad))

    def test_bluetooth_pairing(self):
        self.plain("BtPair.qml")

    def test_a_device_name_stands_in_its_own_box_only(self):
        src = re.sub(r"(?m)^\s*//.*$", "", (QS / "BtPair.qml").read_text(encoding="utf-8"))
        # read in: once. Shown: once, in the DEVICE row. In no sentence, title or label of ours.
        self.assertEqual(re.findall(r".*\b(?:cur|e|r)\.name\b.*", src), [
            "            e.name = bp.oneLine(e.name);",
            '    readonly property string dev: bp.cur ? bp.cur.name : ""          // the stranger\'s words: for the DEVICE row only'])
        box = src[src.index('objectName: "btpair-name"'):src.index("text: bp.cur ? bp.cur.address")]
        self.assertEqual(len(re.findall(r"\bbp\.dev\b", src)), len(re.findall(r"\bbp\.dev\b", box)))
        self.assertIn("clip: true", box)

    def test_settings_rows_and_choices(self):
        self.plain("SetRow.qml", "SetChoice.qml")

    def test_print_and_password_sheets(self):
        self.plain("appkit/PrintSheet.qml", "PolkitSheet.qml")

    def test_desktop_music_and_rooms(self):
        self.plain("DropGlance.qml", "RoomGrid.qml", "Station.qml")

    def test_health_store_and_hardware(self):
        self.plain("Condition.qml", "storekit/StoreUpdates.qml", "hardware/HwDrivers.qml", "hardware/HwProfiles.qml",
                   "hardware/HwSystem.qml")

    def test_app_parts_calculator_and_help(self):
        self.plain("AppRow.qml", "AppStat.qml", "Calculator.qml", "Help.qml")

    def test_clock(self):
        self.plain("ClockApp.qml")
        src = (QS / "ClockApp.qml").read_text(encoding="utf-8")
        body = re.search(r"function esc\(t\) \{(.*)\}", src)
        self.assertIsNotNone(body, "no escaper")
        for a, b in (("&", "&amp;"), ("<", "&lt;"), (">", "&gt;")):
            self.assertIn('.replace(/%s/g, "%s")' % (a, b), body.group(1))
        self.assertLess(body.group(1).index("&amp;"), body.group(1).index("&lt;"), "& has to go first")

    def test_media_and_reader(self):
        self.plain("MediaTone.qml", "MediaArt.qml", "MediaHead.qml", "MediaRail.qml", "MediaCover.qml", "MediaWall.qml", "ReaderFlow.qml", "ReaderLook.qml", "ReaderSide.qml")


if __name__ == "__main__":
    unittest.main()
