"""python3 -I tests/test_check_pdeathsig.py — scripts/check-pdeathsig.py, mutation-tested (Q-034c).

Every case writes a tiny QML tree into a temp folder and runs the linter on it; the mutations take the
REAL NetWatch.qml / NearbyShare.qml, strip their `setpriv --pdeathsig TERM` prefix, and require the
linter to catch it (before Q-034c it skipped every Python child)."""
import subprocess, sys, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
LINT = ROOT / "scripts" / "check-pdeathsig.py"
PREFIX = '"setpriv", "--pdeathsig", "TERM", '


def lint(files: dict):
    with tempfile.TemporaryDirectory() as d:
        for name, text in files.items():
            (Path(d) / name).write_text(text)
        r = subprocess.run([sys.executable, "-I", str(LINT), d], capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr


def proc(cmd):
    return "import Quickshell.Io\nItem {\n    Process {\n        command: [%s]\n    }\n}\n" % cmd


class Python(unittest.TestCase):
    def test_python_daemon_without_pdeathsig_fails(self):
        for cmd in ('"python3", io, "daemon", "--dir", d', '"python3", io, "portal", "stream"', '"python", "-u", x',
                    '"python3", Quickshell.shellPath("x.py"), "monitor"', '"python3", io, "watch"', '"python3", io, "--follow"',
                    '"python3", io, "serve", "--port", "1"', '"python3", io, "listen"', '"python3", io, "subscribe"'):
            rc, out = lint({"A.qml": proc(cmd)})
            self.assertEqual(rc, 1, cmd)
            self.assertIn("python daemon/stream", out, cmd)

    def test_python_daemon_with_pdeathsig_passes(self):
        rc, out = lint({"A.qml": proc(PREFIX + '"python3", io, "portal", "stream"')})
        self.assertEqual(rc, 0, out)

    def test_one_shot_python_is_not_flagged(self):
        for cmd in ('"python3", io, "portal", "open", uri', '"python3", io, "airplane", "status", "--bt", b',
                    '"python3", io, "vpn", "import", f', '"python3", io, "hotspot", "qr"'):
            rc, out = lint({"A.qml": proc(cmd)})
            self.assertEqual(rc, 0, cmd + out)

    def test_opt_out_comment(self):
        rc, out = lint({"A.qml": "Item {\n  // pdeathsig-ok: ends by itself after one answer\n  Process { command: [\"python3\", io, \"stream\"] }\n}\n"})
        self.assertEqual(rc, 0, out)

    def test_quoted_pdeathsig_in_a_comment_does_not_count(self):
        # Q-034c D7: the verifier's bypass, a quoted "--pdeathsig" inside a comment just before the command
        for c in ('    // was: "setpriv", "--pdeathsig", "TERM",\n', '    /* "setpriv", "--pdeathsig", "TERM", */\n'):
            src = "import Quickshell.Io\nItem {\n    Process {\n%s        command: [\"python3\", io, \"daemon\"]\n    }\n}\n" % c
            rc, out = lint({"A.qml": src})
            self.assertEqual(rc, 1, c + out)

    def test_quoted_pdeathsig_in_an_unrelated_string_does_not_count(self):
        # Q-034d: the verifier's contrived bypass -- a quoted "--pdeathsig" in another property or string
        # within a few characters of the command; only the command array's own elements count
        for pre in ('property string note: "--pdeathsig"\n        ', 'property var other: ["setpriv", "--pdeathsig", "TERM"]\n        ',
                    'property string why: "x \\"--pdeathsig\\" y"\n        '):
            src = "import Quickshell.Io\nItem {\n    Process {\n        %scommand: [\"python3\", io, \"daemon\"]\n    }\n}\n" % pre
            rc, out = lint({"A.qml": src})
            self.assertEqual(rc, 1, pre + out)
        # a "--pdeathsig" element WITHOUT setpriv in front, or in the wrong order, is not the wrapper either
        for cmd in ('"--pdeathsig", "python3", io, "daemon"', '"--pdeathsig", "setpriv", "python3", io, "daemon"',
                    '"python3", io, "daemon", "setpriv", "--pdeathsig"'):
            rc, out = lint({"A.qml": proc(cmd)})
            self.assertEqual(rc, 1, cmd + out)

    def test_pdeathsig_in_a_nested_expression_still_wraps(self):
        # the real pattern: the wrapper elements are direct elements of the command array
        rc, out = lint({"A.qml": proc(PREFIX + '"sh", "-c", "while :; do sleep 5; done"')})
        self.assertEqual(rc, 0, out)

    def test_absolute_and_versioned_interpreters(self):
        for cmd in ('"/usr/bin/python3", io, "daemon"', '"/usr/local/bin/python3.12", io, "stream"', '"python3.13", "-u", x',
                    '"/usr/bin/env", "python3", io, "monitor"', '"/usr/bin/python", io, "listen"'):
            rc, out = lint({"A.qml": proc(cmd)})
            self.assertEqual(rc, 1, cmd + out)
            rc, out = lint({"A.qml": proc(PREFIX + cmd)})
            self.assertEqual(rc, 0, cmd + out)

    def test_slashes_in_strings_and_regexes_are_not_comments(self):
        # a "//" inside a string or a regex literal must not blank the code after it (that would hide a command)
        for pre in ('var u = "http://x"; ', "var r = s.replace(/^file:\\/\\//, \"\"); "):
            src = "import Quickshell.Io\nItem {\n    Process {\n        command: { %sreturn [\"python3\", io, \"daemon\"]; }\n    }\n}\n" % pre
            rc, out = lint({"A.qml": src})
            self.assertEqual(rc, 1, pre + out)

    def test_commented_line_is_ignored(self):
        rc, out = lint({"A.qml": "Item {\n// command: [\"python3\", io, \"daemon\"]\n}\n"})
        self.assertEqual(rc, 0, out)


class Mutations(unittest.TestCase):
    def mutate(self, name, needle):
        real = (ROOT / name).read_text()
        self.assertIn(PREFIX + needle, real, "%s must start it through setpriv" % name)
        rc, out = lint({name: real})
        self.assertEqual(rc, 0, out)
        rc, out = lint({name: real.replace(PREFIX + needle, needle)})
        self.assertEqual(rc, 1, "the linter must catch %s without setpriv" % name)
        self.assertIn(name, out)

    def test_netwatch_portal_stream(self):
        self.mutate("NetWatch.qml", '"python3", nw.io, "portal", "stream"')

    def test_nearby_daemon(self):
        self.mutate("NearbyShare.qml", '"python3", ns.io, "daemon"')

    def test_nearby_daemon_absolute_python(self):
        # the verifier's second bypass: name the interpreter by its absolute path AND drop setpriv
        real = (ROOT / "NearbyShare.qml").read_text()
        mut = real.replace(PREFIX + '"python3", ns.io, "daemon"', '"/usr/bin/python3", ns.io, "daemon"')
        self.assertNotEqual(mut, real)
        rc, out = lint({"NearbyShare.qml": mut})
        self.assertEqual(rc, 1, out)

    def test_existing_python_children_still_caught(self):
        self.mutate("BtPair.qml", '"python3", "-u", bp.agentPath()')

    def test_whole_tree_is_clean(self):
        r = subprocess.run([sys.executable, "-I", str(LINT), str(ROOT)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=1)
