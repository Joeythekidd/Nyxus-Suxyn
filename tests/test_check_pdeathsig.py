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

    def test_existing_python_children_still_caught(self):
        self.mutate("BtPair.qml", '"python3", "-u", bp.agentPath()')

    def test_whole_tree_is_clean(self):
        r = subprocess.run([sys.executable, "-I", str(LINT), str(ROOT)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=1)
