#!/usr/bin/env python3
"""T-0148, VER-0341: nyxus_remstore.py is the only one that reads and writes reminders.json, and never loses what is in it.

`sync` gets the shell's list and what was changed in it, and answers with what is in the file. Closed or no ordinary file:
left alone, at once. Damaged: set aside; the backup takes its place, or the list the shell holds when it holds one. Wrong
entries: a copy of the whole file is kept. A full disk: nothing is lost and it is made good later.

The real helper in throwaway homes.
Run: python3 -B tests/test_t0148_store_file.py     (exit 0 = PASS)     T148_TREE=<checkout> tests another tree
"""
import concurrent.futures, fcntl, json, os, pathlib, resource, subprocess, sys, tempfile, time, unittest

TREE = pathlib.Path(os.environ.get("T148_TREE") or pathlib.Path(__file__).resolve().parent.parent)
FAR = 4070908800000


def item(i="a", text="Pills", **more):
    return dict({"id": i, "ts": FAR, "text": text, "kind": "reminder", "since": 1}, **more)


class Store(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(prefix="t148-")
        self.addCleanup(t.cleanup)
        self.h = pathlib.Path(t.name)
        self.f = self.h / ".local/state/nyxus/reminders.json"
        self.bak = self.f.with_name("reminders.json.bak")
        self.f.parent.mkdir(parents=True)

    def run_py(self, args, data="", full=False, **env):
        return subprocess.run([sys.executable, "-B", *args], input=data, capture_output=True, text=True, timeout=60,
                              preexec_fn=(lambda: resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))) if full else None,
                              env={"HOME": str(self.h), "PATH": "/usr/bin", "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1", **env})

    def sync(self, items=(), changed=(), gone=(), held=False, whole=False, **more):
        r = self.run_py([str(TREE / "quickshell/nyxus_remstore.py"), "sync"],
                        json.dumps({"items": list(items), "changed": list(changed), "gone": list(gone), "held": held, "whole": whole}), **more)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        return json.loads(r.stdout)

    def put(self, data, f=None):
        (f or self.f).write_bytes(data if isinstance(data, bytes) else json.dumps(data).encode())

    def texts(self, f=None):
        return [i["text"] for i in json.loads((f or self.f).read_bytes())]

    def aside(self, kind="corrupt"):
        return sorted(p.read_bytes() for p in self.f.parent.glob("reminders.json.%s-*" % kind))

    def test_everyday(self):
        self.assertEqual(self.sync(), {"ok": True, "missing": True, "note": "", "kept": False})
        self.assertFalse(self.f.exists())
        self.assertEqual([i["id"] for i in self.sync([item()], ["a"], held=True)["items"]], ["a"])
        self.assertEqual([i["id"] for i in self.sync([item(), item("b", "Tea")], ["b"], held=True)["items"]], ["a", "b"])
        self.assertEqual((self.texts(), self.texts(self.bak)), (["Pills", "Tea"], ["Pills"]))
        was = self.f.stat().st_mtime_ns
        self.assertEqual(len(self.sync(held=True, items=[item(), item("b", "Tea")])["items"]), 2)
        self.assertEqual(self.f.stat().st_mtime_ns, was, "nothing changed, nothing written")
        self.sync([item("b", "Tea")], gone=["a"], held=True)
        self.assertEqual(self.texts(), ["Tea"])
        self.f.unlink()                                                    # gone while a list is in use: it is written again
        self.assertEqual(len(self.sync([item("b", "Tea")], held=True)["items"]), 1)
        self.assertEqual(self.texts(), ["Tea"])

    def test_two_windows_lose_nothing(self):
        self.put([item()])
        self.sync([item("a", "Mine")], ["a"], held=True)
        self.assertEqual([i["text"] for i in self.sync([item(), item("b", "Theirs")], ["b"], held=True)["items"]], ["Mine", "Theirs"])
        with concurrent.futures.ThreadPoolExecutor(8) as ex:
            list(ex.map(lambda n: self.sync([item("n%d" % n, "n")], ["n%d" % n], held=True), range(24)))
        self.assertEqual(len(self.texts()), 26)

    def test_what_can_not_be_read_is_left_alone_at_once(self):
        def fifo():
            os.mkfifo(self.f)

        def closed():
            self.put([item()])
            self.f.chmod(0)
        for make in (fifo, self.f.mkdir, lambda: self.f.symlink_to("/nowhere/x"), lambda: self.f.symlink_to("/dev/zero"), *([closed] if os.getuid() else [])):
            make()
            st, t = self.f.lstat(), time.monotonic()
            for held in (False, True):
                j = self.sync([item("n", "New")], ["n"], held=held)
                self.assertEqual((j["ok"], j["unread"], j["whole"], j["note"], bool(j["why"])), (False, True, False, "", True), j)
            self.assertLess(time.monotonic() - t, 5)
            self.assertEqual((self.f.lstat().st_ino, self.f.lstat().st_mode, list(self.f.parent.glob("*.corrupt-*"))), (st.st_ino, st.st_mode, []))
            self.f.rmdir() if self.f.is_dir() else self.f.unlink()

    def test_damaged(self):
        for bad in (b'[{"id": "a", "text": "Ren\xe9", "ts": 4070908800000}]', b"", b"{half", b"null", b'{"a": 1}', b"5", b"\0" * 50, b"[" * 200 + b"]" * 200, b"[" * 100000, b"\xef\xbb\xbf[]"):
            for held in (False, True):
                with self.subTest(bad[:20], held=held):
                    for p in self.f.parent.glob("reminders.json*"):
                        p.unlink()
                    self.put([item()], self.bak)
                    self.put(bad)
                    j = self.sync([item(lastFired=7), item("b", "Last")], held=held)
                    self.assertTrue(j["ok"], j)
                    self.assertIn("damaged", j["note"])
                    self.assertEqual((self.aside(), self.texts()), ([bad], ["Pills", "Last"] if held else ["Pills"]))
                    self.assertEqual(self.texts(self.bak), ["Pills"], "the backup is never made from the damaged file")
                    self.assertEqual(self.sync(held=True, items=j["items"])["note"], "", "said once")

    def test_only_the_shell_that_rings_repairs(self):
        """The lock screen starts while a repair waits for its second try: it must not put the backup in front of the newer list."""
        self.put([item("d", "Deleted")], self.bak)
        self.put(b"{half")
        for ask in ({}, {"held": True, "items": [item("d", "Deleted")]}, {"items": [item("n", "New")], "changed": ["n"]}):
            r = self.run_py([str(TREE / "quickshell/nyxus_remstore.py"), "sync"], json.dumps(dict({"items": [], "held": False, "quiet": True, "told": []}, **ask)))
            j = json.loads(r.stdout)
            self.assertEqual((j["ok"], j["note"], self.f.read_bytes()), (False, "", b"{half"))
        j = self.sync([item(), item("b", "Last")], held=True)
        self.assertEqual((self.texts(), "is saved again" in j["note"]), (["Pills", "Last"], True))

    def test_entries_nobody_can_use(self):
        good, odd = item("b", "Tea", color="red", days=[1, "x", 9]), [1, "x", None, [2], {"note": "mine"}, item("c", ts="2026-12-24T08:00"), item("d", text=None), item("e", ts=1e999)]
        raw = json.dumps([*odd, item(), good]).encode()
        self.put(raw)
        j = self.sync()
        self.assertEqual((j["ok"], j["kept"], self.aside("kept"), self.aside()), (True, True, [raw], []))
        self.assertEqual([(i["text"], i.get("days")) for i in j["items"]], [("Pills", None), ("Tea", [1])])
        self.assertNotIn("color", j["items"][1])
        self.assertEqual(self.sync()["note"], "", "said once")
        self.sync([item(), item("b", "Coffee")], ["b"], held=True)
        self.assertEqual([i.get("color") for i in json.loads(self.f.read_text())], [None, "red"], "a field from a newer version stays")
        self.put([5])                                                      # and now somebody writes nonsense over a list that is in use
        self.assertEqual([i["text"] for i in self.sync([item(), item("b", "Coffee")], held=True)["items"]], ["Pills", "Coffee"])

    def test_the_same_id_twice_and_none(self):
        self.put([item(), item(), item("a", "Other"), {"ts": FAR, "text": "No id"}])
        j = self.sync()
        self.assertEqual(([i["text"] for i in j["items"]], len({i["id"] for i in j["items"]}), j["note"]), (["Pills", "Other", "No id"], 3, ""))
        self.assertEqual(self.sync()["items"], j["items"], "the same ids with every look")

    def test_a_full_disk(self):
        self.put([item()])
        j = self.sync([item(), item("n", "New")], ["n"], held=True, full=True)
        self.assertEqual((j["ok"], j["unread"], j["whole"], self.texts()), (False, False, False, ["Pills"]))
        self.put([item()], self.bak)                                       # damaged as well, nobody holds a list: nothing starts empty
        self.put(b"{half")
        for _ in range(2):
            j = self.sync([item("n", "New")], ["n"], full=True)
            self.assertEqual((j["ok"], j["unread"], self.f.read_bytes(), self.aside()), (False, True, b"{half", [b"{half"]))
            self.assertNotIn("restored", j["note"])
        r = self.run_py(["-c", "import sys; sys.path.insert(0, sys.argv[1]); import nyxus_remstore as r\ntry: r.load()\nexcept ValueError as e: print(e)", str(TREE / "quickshell")])
        self.assertIn("reminders.json unreadable", r.stdout, "no migration starts a new list either")
        self.assertEqual([i["text"] for i in self.sync([item("n", "New")], ["n"])["items"]], ["Pills", "New"])
        self.put(b"{again")                                                # and with a list in use, which is owed then
        mine = [item(lastFired=7), item("z", "Last")]
        j = self.sync(mine, held=True, full=True)
        self.assertEqual((j["ok"], j["whole"], "is saved again" in j["note"], "as soon as it can be saved" in j["note"]), (False, True, False, True), "what it says is true")
        self.assertEqual([i["text"] for i in self.sync(mine, held=True, whole=True)["items"]], ["Pills", "Last"])
        self.assertEqual(self.texts(), ["Pills", "Last"])

    def test_a_link_stays_a_link(self):
        real = self.h / "dots/my-list.json"
        real.parent.mkdir()
        self.put([item()], real)
        self.f.symlink_to(real)
        self.assertTrue(self.sync([item(), item("b", "Tea")], ["b"], held=True)["ok"])
        self.assertEqual((self.f.is_symlink(), self.texts(real), self.texts(self.bak)), (True, ["Pills", "Tea"], ["Pills"]))
        for held, want in ((True, ["Pills", "Tea"]), (False, ["Pills"])):
            real.write_bytes(b"{half %d" % held)
            self.assertIn("damaged", self.sync([item(), item("b", "Tea")], held=held)["note"])
            self.assertEqual((self.f.is_symlink(), self.texts(real), [p.name for p in real.parent.iterdir()]), (True, want, ["my-list.json"]))
        self.assertEqual(self.aside(), [b"{half 0", b"{half 1"])
        real.unlink()                                                      # the drive is not there: left alone
        self.assertFalse(self.sync([item()], ["a"], held=True)["ok"])
        self.assertTrue(self.f.is_symlink() and not real.exists())

    def test_no_copy_can_be_kept(self):
        raw = json.dumps([5, item()]).encode()
        self.put(raw)
        j = self.sync([item("n", "New")], ["n"], full=True)
        self.assertEqual((j["ok"], j["unread"], self.f.read_bytes(), self.aside("kept")), (False, True, raw, []))

    def test_it_gives_up_in_time(self):
        self.put([item()])
        with open(self.f.with_name(".reminders.lock"), "w") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            t = time.monotonic()
            j = self.sync([item("n", "New")], ["n"], NYXUS_REM_SECS="1")
            self.assertLess(time.monotonic() - t, 5)
        self.assertEqual((j["ok"], j["why"]), (False, "the disk did not answer in time"))
        self.assertEqual(sorted(p.name for p in self.f.parent.iterdir()), [".reminders.lock", "reminders.json"])


if __name__ == "__main__":
    unittest.main()
