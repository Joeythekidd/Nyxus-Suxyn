"""T-0140: the plain-text lint does not rely on names alone, and never skips the lock screen in silence.
Run: python3 -m unittest tests.test_t0140_lint"""
import importlib.util, subprocess, sys, tempfile, unittest
from pathlib import Path

QS = Path(__file__).resolve().parent.parent / "quickshell"
CHECK = QS / "scripts" / "check-plaintext.py"
sys.dont_write_bytecode = True          # the tree must stay clean (test_repo_clean)
_spec = importlib.util.spec_from_file_location("check_plaintext_lint", CHECK)
lint = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(lint)


def run(root):
    return subprocess.run([sys.executable, "-I", "-B", str(CHECK), str(root)], capture_output=True, text=True)


class T(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def plant(self, name, body):
        p = self.root / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("import QtQuick\n" + body + "\n", encoding="utf-8")

    def fails_on(self, name):
        r = run(self.root)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn(name, r.stdout)

    def test_strict_file_needs_no_telling_name(self):
        self.plant("MediaNow.qml", "Item { Text { text: fact.modelData.v } }")
        self.fails_on("MediaNow.qml:")

    def test_strict_file_passes_once_plain_and_fixed_words_are_free(self):
        self.plant("MediaNow.qml", 'Item {\n    Text { textFormat: Text.PlainText; text: fact.modelData.v }\n'
                                   '    Text { text: qsTr("Lyrics") }\n}')
        self.assertEqual(run(self.root).returncode, 0, run(self.root).stdout)

    def test_any_text_rooted_component_must_default_to_plain(self):
        self.plant("sub/CellThing.qml", 'Text {\n    color: "red"\n}')
        self.fails_on("sub/CellThing.qml:1: kit Text root not PlainText")

    def test_a_new_hole_on_the_lock_screen_fails(self):
        self.plant("LockExtra.qml", "Item { Text { text: media.trackTitle } }")
        self.fails_on("LockExtra.qml:")

    def lock_files(self, fixed=0):
        """Stand-ins holding the listed lines, the first `fixed` of them already plain."""
        body = {}
        for n, (rel, expr) in enumerate(lint.WAITING["T-0142"]):
            fmt = "textFormat: Text.PlainText\n" if n < fixed else ""
            body[rel] = body.get(rel, "") + "Text {\n" + fmt + "text: " + expr + "\n}\n"
        for rel, b in body.items():
            self.plant(rel, "Item {\n" + b + "}")
        return run(self.root)

    def test_the_lock_lines_are_printed_until_their_ticket_lands(self):
        r = self.lock_files()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(r.stdout.count("waiting on T-0142: Lock"), len(lint.WAITING["T-0142"]), r.stdout)

    def test_once_all_are_fixed_it_says_so_and_passes(self):
        r = self.lock_files(fixed=len(lint.WAITING["T-0142"]))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("nothing is waiting on T-0142 any more", r.stdout)

    def test_some_fixed_and_some_not_fails(self):
        r = self.lock_files(fixed=1)
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("other lines still wait on T-0142", r.stdout)

    def test_the_real_tree_is_clean_and_names_what_waits(self):
        r = run(QS)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("waiting on T-0142", r.stdout)     # also in "nothing is waiting on T-0142 any more"

    def test_inline_text_components_in_strict_files_must_be_plain(self):
        self.plant("sysmon/SmThing.qml", "Item { component Cap: Text { color: \"red\" } }")
        self.fails_on("sysmon/SmThing.qml:2: inline Text component")

    KIT = {"SetButton.qml": "Item {\n    property string text\n    Text {\n%s        text: btn._label\n    }\n}",
           "SetField.qml": "Item {\n    property string placeholder\n    Text {\n%s        text: field.placeholder\n    }\n}"}

    def test_the_shared_button_and_field_must_draw_plain(self):
        for name, body in self.KIT.items():
            with self.subTest(kit=name):
                self.plant(name, body % "")
                self.fails_on(name + ":5: no textFormat")
                self.plant(name, body % "        textFormat: Text.PlainText\n")
                self.assertNotIn(name, run(self.root).stdout)

    def test_the_real_kits_fail_once_their_line_is_gone(self):
        for name in self.KIT:
            with self.subTest(kit=name):
                src = (QS / name).read_text(encoding="utf-8")
                self.assertEqual(src.count("textFormat: Text.PlainText"), 1)
                (self.root / name).write_text(src.replace("textFormat: Text.PlainText", ""), encoding="utf-8")
                self.fails_on(name + ":")

    def test_outside_words_for_a_kit_that_is_not_there_are_found(self):
        for body in ('SetButton { text: media.title }', 'SetButton { text: "x"; confirmText: qsTr("Forget %1").arg(net.name) }',
                     'SetField { placeholder: qsTr("Search %1").arg(v.where) }'):
            with self.subTest(body=body):
                self.plant("Some.qml", "Item {\n    " + body + "\n}")
                self.fails_on("Some.qml:3: Set")
        for name, body in self.KIT.items():
            self.plant(name, body % "        textFormat: Text.PlainText\n")
        self.assertEqual(run(self.root).returncode, 0, run(self.root).stdout)

    def test_an_exception_needs_a_reason(self):
        for tail, rc in (("// plaintext-ok:", 1), ("// plaintext-ok: -", 1), ("// plaintext-ok: esc() ran on it", 0)):
            with self.subTest(tail=tail):
                self.plant("MediaNow.qml", "Item {\n    Text { text: media.title } " + tail + "\n}")
                self.assertEqual(run(self.root).returncode, rc, run(self.root).stdout)


if __name__ == "__main__":
    unittest.main()
