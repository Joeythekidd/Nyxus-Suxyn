#!/usr/bin/env python3
"""T-0141, PRP-0335: nyxus_safe sets EVERY damaged file aside and brings the backup back; no kind of damage ends the helper.

A few broken bytes (no UTF-8 any more) and brackets nested thousands deep both raised something read_json did not expect:
the helper ended with a traceback, nothing was kept aside and the good backup was not used.

Run: python3 -B tests/test_t0141_damaged_files.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, os, pathlib, subprocess, sys, tempfile, unittest

TREE = pathlib.Path(os.environ.get("T141_TREE") or pathlib.Path(__file__).resolve().parent.parent)
GOOD = {"items": [{"id": "a", "title": "Dentist"}]}
DAMAGE = {"broken bytes": b'{"items": [{"id": "a", "title": "Caf\xe9 \xff\xfe"}]}', "cut in the middle of a letter": '{"items": "caf\u00e9'.encode()[:-1],
          "nested too deep": b"[" * 200000, "half a file": b'{"items": [{"id"', "nothing but zeros": b"\0" * 512, "empty": b"",
          "another shape": b"[1, 2]"}


def run(code, home, *args):
    env = {"HOME": str(home), "PATH": "/usr/bin", "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"}
    pre = "import json, pathlib, sys\nsys.path.insert(0, %r)\nimport nyxus_safe as s\n" % str(TREE / "quickshell")
    return subprocess.run([sys.executable, "-c", pre + code, *map(str, args)], env=env, capture_output=True, text=True, timeout=60)


class Damaged(unittest.TestCase):
    def setUp(self):
        self._t = tempfile.TemporaryDirectory(prefix="t141-")
        self.addCleanup(self._t.cleanup)
        self.h = pathlib.Path(self._t.name)
        self.f = self.h / "agenda.json"

    def read(self):
        r = run("print(json.dumps(s.read_json(pathlib.Path(sys.argv[1]), validate=lambda d: isinstance(d, dict))))", self.h, self.f)
        self.assertEqual(r.returncode, 0, r.stderr[-400:])
        return json.loads(r.stdout)

    def aside(self):
        return [p for p in self.h.iterdir() if ".corrupt-" in p.name]

    def test_set_aside_and_backup_restored(self):
        for what, raw in DAMAGE.items():
            with self.subTest(what):
                for p in self.h.glob("agenda*"):
                    p.unlink()
                self.f.write_bytes(raw)
                (self.h / "agenda.json.bak").write_text(json.dumps(GOOD))
                data, note = self.read()
                self.assertEqual(data, GOOD)
                self.assertIn("was restored", note)
                self.assertEqual([p.read_bytes() for p in self.aside()], [raw], "the damaged copy is kept, byte for byte")
                self.assertEqual(json.loads(self.f.read_text()), GOOD)

    def test_no_backup(self):
        for what, raw in DAMAGE.items():
            with self.subTest(what):
                for p in self.h.glob("agenda*"):
                    p.unlink()
                self.f.write_bytes(raw)
                data, note = self.read()
                self.assertIsNone(data)
                self.assertIn("no backup was found", note)
                self.assertEqual([p.read_bytes() for p in self.aside()], [raw])

    def test_a_damaged_backup_is_passed_over(self):
        self.f.write_bytes(DAMAGE["broken bytes"])
        (self.h / "agenda.json.bak").write_bytes(DAMAGE["nested too deep"])
        (self.h / "agenda.json.bak-1").write_text(json.dumps(GOOD))
        self.assertEqual(self.read()[0], GOOD)

    def test_a_good_file_is_left_alone(self):
        text = '{"items": [{"title": "Caf\u00e9 \U0001f600"}]}'
        self.f.write_text(text, encoding="utf-8")
        self.assertEqual(self.read(), [json.loads(text), ""])
        self.assertEqual(self.f.read_text(encoding="utf-8"), text)
        self.assertEqual(self.aside(), [])

    def test_save_never_keeps_a_damaged_file_as_the_backup(self):
        for what in ("broken bytes", "nested too deep"):
            with self.subTest(what):
                self.f.write_bytes(DAMAGE[what])
                (self.h / "agenda.json.bak").write_text(json.dumps(GOOD))
                r = run("print(repr(s.write_json(pathlib.Path(sys.argv[1]), {'items': []})))", self.h, self.f)
                self.assertEqual((r.returncode, r.stdout.strip()), (0, "''"), r.stderr[-400:])
                self.assertEqual(json.loads((self.h / "agenda.json.bak").read_text()), GOOD)

    def test_a_damaged_list_of_seen_notices(self):
        ack = self.h / ".local/state/nyxus/data-notices-acked.json"
        ack.parent.mkdir(parents=True)
        kept = self.h / "agenda.json.corrupt-2026-12-01"
        kept.write_text("x")
        for raw in (b"5", b"[[1], {}]", b"\xff\xfe", b"null", DAMAGE["nested too deep"]):
            with self.subTest(raw[:8]):
                ack.write_bytes(raw)
                r = run("p = pathlib.Path(sys.argv[1])\na = len(s.pending_notices([p]))\ns.ack_notices([sys.argv[2]])\nprint(a, len(s.pending_notices([p])))", self.h, self.f, kept)
                self.assertEqual((r.returncode, r.stdout.split()), (0, ["1", "0"]), r.stderr[-400:])


if __name__ == "__main__":
    unittest.main()
