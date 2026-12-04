#!/usr/bin/env python3
"""Files backend tests (Q-017): the undo stack and the copy/move conflict logic of files-io.py.

    python3 tests/test_files_undo.py

Everything runs in a throwaway HOME (tempfile): the helper is started as a subprocess with HOME and
the XDG_* dirs pointed there, so the real Trash, undo journal and files are never touched.
Covers: undo/redo of rename, new folder, new file, trash, copy, move; LIFO order; a new action
clears redo; the 20-step cap; an empty stack; conflicts detection; Replace (old one to the Trash,
never a hard delete) / Skip / Keep both, per name and mixed; undo of a Replace puts BOTH back."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

IO = Path(__file__).resolve().parent.parent / "files-io.py"


class FilesCase(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="files-undo-test-"))
        self.addCleanup(shutil.rmtree, self.home, True)
        self.env = dict(os.environ, HOME=str(self.home),
                        XDG_DATA_HOME=str(self.home / ".local/share"),
                        XDG_STATE_HOME=str(self.home / ".local/state"),
                        XDG_CONFIG_HOME=str(self.home / ".config"),
                        XDG_CACHE_HOME=str(self.home / ".cache"),
                        NYXUS_FILES_MOUNTS=str(self.home / "no-mounts"))
        self.env.pop("NYXUS_FILES_SLOW", None)
        self.a = self.home / "a"
        self.b = self.home / "b"
        self.a.mkdir()
        self.b.mkdir()
        self.trash = self.home / ".local/share/Trash/files"

    def io(self, *args):
        r = subprocess.run([sys.executable, str(IO), *map(str, args)], capture_output=True, text=True,
                           env=self.env, cwd=str(self.home), timeout=60)
        lines = [ln for ln in r.stdout.strip().splitlines() if ln.strip()]
        self.assertTrue(lines, f"no output from {args}: rc={r.returncode} stderr={r.stderr[-400:]}")
        return json.loads(lines[-1])

    def put(self, path, text="x"):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def labels(self):
        j = self.io("undolist")
        return j["items"], j["redo"]

    def trashed(self):
        return sorted(p.name for p in self.trash.iterdir()) if self.trash.is_dir() else []


class UndoStack(FilesCase):
    def test_empty_stack(self):
        r = self.io("undo")
        self.assertFalse(r["ok"])
        self.assertTrue(r.get("empty"))
        self.assertEqual(r["error"], "Nothing to undo")
        r = self.io("redo")
        self.assertFalse(r["ok"])
        self.assertEqual(r["error"], "Nothing to redo")

    def test_rename_undo_redo(self):
        f = self.put(self.a / "one.txt", "1")
        self.assertTrue(self.io("rename", f, "uno.txt")["ok"])
        self.assertTrue((self.a / "uno.txt").exists() and not f.exists())
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertIn("Renamed", r["label"])
        self.assertTrue(f.exists() and not (self.a / "uno.txt").exists())
        self.assertEqual(f.read_text(), "1")
        r = self.io("redo")
        self.assertTrue(r["ok"], r)
        self.assertTrue((self.a / "uno.txt").exists() and not f.exists())
        self.assertTrue(self.io("undo")["ok"])           # and back again: redo re-armed undo
        self.assertTrue(f.exists())

    def test_rename_undo_refuses_when_old_name_taken(self):
        f = self.put(self.a / "one.txt", "1")
        self.io("rename", f, "uno.txt")
        self.put(self.a / "one.txt", "squatter")
        r = self.io("undo")
        self.assertFalse(r["ok"])
        self.assertIn("taken", r["error"])
        self.assertEqual((self.a / "one.txt").read_text(), "squatter")     # nothing overwritten
        self.assertEqual((self.a / "uno.txt").read_text(), "1")

    def test_new_folder_and_file_undo_go_to_trash(self):
        self.assertTrue(self.io("mkdir", self.a / "Fresh")["ok"])
        self.assertTrue(self.io("touch", self.a / "blank.txt")["ok"])
        self.assertTrue(self.io("undo")["ok"])           # newest first: the file
        self.assertFalse((self.a / "blank.txt").exists())
        self.assertTrue((self.a / "Fresh").is_dir())
        self.assertTrue(self.io("undo")["ok"])
        self.assertFalse((self.a / "Fresh").exists())
        self.assertEqual(self.trashed(), ["Fresh", "blank.txt"])           # undone = in the Trash, not deleted
        self.assertTrue(self.io("redo")["ok"])           # redo brings the folder back out of the Trash
        self.assertTrue((self.a / "Fresh").is_dir())

    def test_trash_undo_moves_it_back(self):
        f = self.put(self.a / "keep.txt", "precious")
        d = self.a / "dir"
        self.put(d / "inner.txt", "in")
        r = self.io("trash", f, d)
        self.assertTrue(r["ok"])
        self.assertEqual(r["count"], 2)
        self.assertFalse(f.exists() or d.exists())
        self.assertEqual(self.trashed(), ["dir", "keep.txt"])
        info = self.home / ".local/share/Trash/info/keep.txt.trashinfo"
        self.assertIn("Path=", info.read_text())
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertEqual(f.read_text(), "precious")
        self.assertEqual((d / "inner.txt").read_text(), "in")
        self.assertEqual(self.trashed(), [])
        self.assertFalse(info.exists())
        self.assertTrue(self.io("redo")["ok"])           # redo = trashed again
        self.assertFalse(f.exists())
        self.assertEqual(self.trashed(), ["dir", "keep.txt"])

    def test_trash_undo_never_overwrites(self):
        f = self.put(self.a / "keep.txt", "old")
        self.io("trash", f)
        self.put(self.a / "keep.txt", "new one made meanwhile")
        self.assertTrue(self.io("undo")["ok"])
        self.assertEqual((self.a / "keep.txt").read_text(), "new one made meanwhile")
        self.assertEqual((self.a / "keep (2).txt").read_text(), "old")

    def test_copy_undo(self):
        f = self.put(self.a / "c.txt", "copy me")
        r = self.io("xfer", "copy", self.b, "{}", f)
        self.assertTrue(r["ok"] and r["undoable"], r)
        self.assertEqual((self.b / "c.txt").read_text(), "copy me")
        self.assertTrue(self.io("undo")["ok"])
        self.assertFalse((self.b / "c.txt").exists())
        self.assertTrue(f.exists())                      # the original is never touched
        self.assertEqual(self.trashed(), ["c.txt"])      # the undone copy is in the Trash
        self.assertTrue(self.io("redo")["ok"])
        self.assertEqual((self.b / "c.txt").read_text(), "copy me")

    def test_move_undo(self):
        f = self.put(self.a / "m.txt", "move me")
        d = self.a / "tree"
        self.put(d / "leaf.txt", "leaf")
        r = self.io("xfer", "move", self.b, "{}", f, d)
        self.assertTrue(r["ok"], r)
        self.assertFalse(f.exists() or d.exists())
        self.assertTrue(self.io("undo")["ok"])
        self.assertEqual(f.read_text(), "move me")
        self.assertEqual((d / "leaf.txt").read_text(), "leaf")
        self.assertEqual(sorted(p.name for p in self.b.iterdir()), [])
        self.assertTrue(self.io("redo")["ok"])
        self.assertEqual((self.b / "tree/leaf.txt").read_text(), "leaf")

    def test_lifo_order_and_labels(self):
        f = self.put(self.a / "one.txt")
        self.io("rename", f, "two.txt")
        self.io("mkdir", self.a / "Box")
        self.io("trash", self.a / "two.txt")
        items, redo = self.labels()
        self.assertEqual(len(items), 3)
        self.assertIn("Trash", items[0])
        self.assertIn("New folder", items[1])
        self.assertIn("Renamed", items[2])
        self.assertEqual(redo, [])
        r = self.io("undo")
        self.assertIn("Trash", r["label"])
        self.assertIn("New folder", r["nextUndo"])
        self.assertIn("Trash", r["nextRedo"])
        self.io("undo")
        self.io("undo")
        self.assertTrue(f.exists())
        self.assertFalse((self.a / "Box").exists())
        items, redo = self.labels()
        self.assertEqual(items, [])
        self.assertEqual(len(redo), 3)

    def test_new_action_clears_redo(self):
        f = self.put(self.a / "one.txt")
        self.io("rename", f, "two.txt")
        self.io("undo")
        self.assertEqual(len(self.labels()[1]), 1)
        self.io("mkdir", self.a / "Box")
        items, redo = self.labels()
        self.assertEqual(redo, [])
        self.assertEqual(len(items), 1)
        self.assertFalse(self.io("redo")["ok"])

    def test_stack_is_capped_at_twenty(self):
        for i in range(24):
            self.assertTrue(self.io("mkdir", self.a / f"d{i:02d}")["ok"])
        items, _ = self.labels()
        self.assertEqual(len(items), 20)
        self.assertIn("d23", items[0])
        self.assertIn("d04", items[-1])

    def test_undo_when_the_thing_is_gone(self):
        f = self.put(self.a / "one.txt")
        self.io("rename", f, "two.txt")
        (self.a / "two.txt").unlink()
        r = self.io("undo")
        self.assertFalse(r["ok"])
        self.assertIn("gone", r["error"])


class Conflicts(FilesCase):
    def clash_names(self, dest, *paths):
        return [c["name"] for c in self.io("conflicts", dest, *paths)["clashes"]]

    def test_conflicts_lists_only_real_clashes(self):
        f1 = self.put(self.a / "same.txt", "new")
        f2 = self.put(self.a / "free.txt", "f")
        self.put(self.b / "same.txt", "old")
        r = self.io("conflicts", self.b, f1, f2)
        self.assertTrue(r["ok"])
        self.assertEqual([c["name"] for c in r["clashes"]], ["same.txt"])
        c = r["clashes"][0]
        self.assertFalse(c["dir"])
        self.assertEqual(c["src"], str(f1))
        self.assertEqual(c["dst"], str(self.b / "same.txt"))
        self.assertIn("old", c)
        self.assertIn("new", c)

    def test_copy_into_its_own_folder_is_not_a_clash(self):
        f = self.put(self.a / "same.txt")
        self.assertEqual(self.clash_names(self.a, f), [])
        r = self.io("xfer", "copy", self.a, "{}", f)
        self.assertTrue(r["ok"])
        self.assertTrue((self.a / "same (2).txt").exists())

    def test_newer_flag(self):
        f = self.put(self.a / "same.txt", "new")
        o = self.put(self.b / "same.txt", "old")
        os.utime(o, (1_000_000_000, 1_000_000_000))
        self.assertTrue(self.io("conflicts", self.b, f)["clashes"][0]["newer"])
        os.utime(f, (900_000_000, 900_000_000))
        self.assertFalse(self.io("conflicts", self.b, f)["clashes"][0]["newer"])

    def test_folder_clash_is_marked(self):
        d = self.a / "pics"
        self.put(d / "1.txt")
        (self.b / "pics").mkdir()
        c = self.io("conflicts", self.b, d)["clashes"][0]
        self.assertTrue(c["dir"] and c["srcDir"])

    def test_keep_both_is_the_default(self):
        f = self.put(self.a / "same.txt", "new")
        self.put(self.b / "same.txt", "old")
        r = self.io("xfer", "copy", self.b, "{}", f)
        self.assertTrue(r["ok"])
        self.assertEqual((self.b / "same.txt").read_text(), "old")
        self.assertEqual((self.b / "same (2).txt").read_text(), "new")
        self.assertEqual(self.trashed(), [])

    def test_keep_both_numbering_and_extensions(self):
        self.put(self.b / "same.txt", "old")
        self.put(self.b / "same (2).txt", "old2")
        self.put(self.b / "pack.tar.gz", "old")
        f = self.put(self.a / "same.txt", "new")
        g = self.put(self.a / "pack.tar.gz", "new")
        pol = json.dumps({"same.txt": "both", "pack.tar.gz": "both"})
        self.assertTrue(self.io("xfer", "copy", self.b, pol, f, g)["ok"])
        self.assertEqual((self.b / "same (3).txt").read_text(), "new")
        self.assertEqual((self.b / "pack (2).tar.gz").read_text(), "new")

    def test_skip(self):
        f = self.put(self.a / "same.txt", "new")
        self.put(self.b / "same.txt", "old")
        r = self.io("xfer", "copy", self.b, json.dumps({"same.txt": "skip"}), f)
        self.assertEqual(r["skipped"], ["same.txt"])
        self.assertEqual(r["made"], [])
        self.assertEqual((self.b / "same.txt").read_text(), "old")
        self.assertEqual(sorted(p.name for p in self.b.iterdir()), ["same.txt"])
        self.assertIn("Skipped 1", r["summary"])
        self.assertFalse(r["undoable"])                  # nothing happened: no undo step
        self.assertEqual(self.labels()[0], [])

    def test_skip_on_move_keeps_the_source(self):
        f = self.put(self.a / "same.txt", "new")
        self.put(self.b / "same.txt", "old")
        self.io("xfer", "move", self.b, json.dumps({"same.txt": "skip"}), f)
        self.assertEqual(f.read_text(), "new")
        self.assertEqual((self.b / "same.txt").read_text(), "old")

    def test_replace_sends_the_old_one_to_the_trash(self):
        f = self.put(self.a / "same.txt", "new")
        self.put(self.b / "same.txt", "old")
        r = self.io("xfer", "copy", self.b, json.dumps({"same.txt": "replace"}), f)
        self.assertTrue(r["ok"], r)
        self.assertEqual(r["replaced"], ["same.txt"])
        self.assertEqual((self.b / "same.txt").read_text(), "new")
        self.assertEqual(self.trashed(), ["same.txt"])
        self.assertEqual((self.trash / "same.txt").read_text(), "old")     # never a hard delete
        self.assertIn("Trash", r["summary"])

    def test_undo_of_replace_puts_both_back(self):
        f = self.put(self.a / "same.txt", "new")
        self.put(self.b / "same.txt", "old")
        self.io("xfer", "move", self.b, json.dumps({"same.txt": "replace"}), f)
        self.assertFalse(f.exists())
        self.assertEqual((self.b / "same.txt").read_text(), "new")
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertEqual(f.read_text(), "new")                             # the moved one is back at its source
        self.assertEqual((self.b / "same.txt").read_text(), "old")         # the replaced one is back out of the Trash
        self.assertEqual(self.trashed(), [])

    def test_mixed_policy_per_name(self):
        names = ["r.txt", "s.txt", "k.txt", "free.txt"]
        srcs = [self.put(self.a / n, "new-" + n) for n in names]
        for n in names[:3]:
            self.put(self.b / n, "old-" + n)
        self.assertEqual(sorted(self.clash_names(self.b, *srcs)), ["k.txt", "r.txt", "s.txt"])
        pol = json.dumps({"r.txt": "replace", "s.txt": "skip", "k.txt": "both"})
        r = self.io("xfer", "copy", self.b, pol, *srcs)
        self.assertTrue(r["ok"], r)
        self.assertEqual((self.b / "r.txt").read_text(), "new-r.txt")
        self.assertEqual((self.b / "s.txt").read_text(), "old-s.txt")
        self.assertEqual((self.b / "k.txt").read_text(), "old-k.txt")
        self.assertEqual((self.b / "k (2).txt").read_text(), "new-k.txt")
        self.assertEqual((self.b / "free.txt").read_text(), "new-free.txt")
        self.assertEqual(r["skipped"], ["s.txt"])
        self.assertEqual(r["replaced"], ["r.txt"])
        self.assertEqual(self.trashed(), ["r.txt"])
        self.assertEqual(len(self.labels()[0]), 1)                         # ONE undo step for the whole copy
        self.assertTrue(self.io("undo")["ok"])
        self.assertEqual((self.b / "r.txt").read_text(), "old-r.txt")
        self.assertEqual(sorted(p.name for p in self.b.iterdir()), ["k.txt", "r.txt", "s.txt"])

    def test_unknown_policy_value_falls_back_to_keep_both(self):
        f = self.put(self.a / "same.txt", "new")
        self.put(self.b / "same.txt", "old")
        self.assertTrue(self.io("xfer", "copy", self.b, json.dumps({"same.txt": "overwrite"}), f)["ok"])
        self.assertEqual((self.b / "same.txt").read_text(), "old")
        self.assertEqual((self.b / "same (2).txt").read_text(), "new")

    def test_folder_cannot_go_inside_itself(self):
        d = self.a / "box"
        self.put(d / "x.txt")
        r = self.io("xfer", "copy", d, "{}", d)
        self.assertFalse(r["ok"])
        self.assertIn("inside itself", r["error"])

    def test_destination_must_be_a_folder(self):
        f = self.put(self.a / "same.txt")
        r = self.io("xfer", "copy", self.a / "nope", "{}", f)
        self.assertFalse(r["ok"])
        self.assertIn("not a folder", r["error"])


if __name__ == "__main__":
    unittest.main(verbosity=1)
