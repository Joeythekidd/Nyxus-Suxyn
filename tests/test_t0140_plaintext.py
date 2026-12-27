"""T-0140: in the views check-plaintext.py calls STRICT, text from outside is drawn as plain text.

A QML Text defaults to Text.AutoText: a song title, author, folder name or process name that looks like HTML is
rendered as HTML. So in these files every Text whose `text:` is not a fixed string must say PlainText.
Run: python3 -m unittest tests.test_t0140_plaintext"""
import importlib.util, re, sys, unittest
from pathlib import Path

QS = Path(__file__).resolve().parent.parent / "quickshell"
# our own bold round words that are escaped first: the expression has to stay what it was when it was read
MARKUP = {"Notes.qml": "snip.length > 0 ? snip", "PhotosInfo.qml": 'replace(/</g, "&lt;")'}

_spec = importlib.util.spec_from_file_location("check_plaintext", QS / "scripts" / "check-plaintext.py")
cp = importlib.util.module_from_spec(_spec)
_argv, sys.argv = sys.argv, ["check-plaintext", str(QS)]
sys.dont_write_bytecode = True          # the tree must stay clean (test_repo_clean)
_spec.loader.exec_module(cp)
sys.argv = _argv

# a fixed string, or qsTr() of one: nothing from outside can be in it
FIXED = re.compile(r'\s*(qsTr\(\s*""\s*\)|"")\s*')


def dynamic_texts(src):
    """(line, expression, has PlainText) for every Text/Label whose text is computed."""
    for m in cp.OPEN.finditer(src):
        if m.group(1) in cp.PLAIN_DEFAULT:
            continue
        own = cp.own_level(src[m.end():cp.block_end(src, m.end()) - 1])
        expr, at = cp.text_expr(own)
        if expr is None or FIXED.fullmatch(cp.strip_strings(expr)):
            continue
        fmt = cp.RICH.search(own)
        yield (src.count("\n", 0, m.end()) + own.count("\n", 0, at) + 1, " ".join(expr.split()),
               bool(fmt) and fmt.group(1).strip() == "Text.PlainText")


class T(unittest.TestCase):
    def test_every_computed_text_is_plain(self):
        files = [p for p in sorted(QS.rglob("*.qml")) if cp.STRICT.match(p.relative_to(QS).as_posix())]
        for want in ("MediaNow.qml", "Reader.qml", "RecoveryBrowser.qml", "Notes.qml", "Archive.qml", "PhotosInfo.qml",
                     "KitTip.qml", "sysmon/SmProcesses.qml", "files/FiInfoView.qml"):
            self.assertIn(QS / want, files)
        total = 0
        for p in files:
            found = list(dynamic_texts(p.read_text(encoding="utf-8")))
            total += len(found)
            bad = ["%s:%d: %s" % (p.name, line, expr[:90]) for line, expr, plain in found
                   if not plain and MARKUP.get(p.name, "\0") not in expr]
            with self.subTest(file=p.name):
                self.assertEqual(bad, [], "\n" + "\n".join(bad))
        self.assertGreater(total, 300, "the scan is broken")

    def test_process_table_cell_is_plain_by_default(self):
        src = (QS / "sysmon" / "SmCellText.qml").read_text(encoding="utf-8")
        root = cp.own_level(src[src.index("Text {") + len("Text {"):src.rindex("}")])
        self.assertRegex(root, r"\btextFormat\s*:\s*Text\.PlainText\b")


if __name__ == "__main__":
    unittest.main()
