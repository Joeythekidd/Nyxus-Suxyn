#!/usr/bin/env python3
"""Files backend tests (Q-017): the undo stack and the copy/move conflict logic of files-io.py.

    python3 tests/test_files_undo.py

Everything runs in a throwaway HOME (tempfile): the helper is started as a subprocess with HOME and
the XDG_* dirs pointed there, so the real Trash, undo journal and files are never touched.
Covers: undo/redo of rename, new folder, new file, trash, copy, move; LIFO order; a new action
clears redo; the 20-step cap; an empty stack; conflicts detection; Replace (old one to the Trash,
never a hard delete) / Skip / Keep both, per name and mixed; undo of a Replace puts BOTH back.
Round 1 (Gate 2 D2-D4): the journal is untrusted (traversal names, relative paths, entries that name
files the action never made, files changed since: nothing is moved or trashed); Undo of a move from
another drive copies + verifies and, on a full disk, leaves no half file and keeps the step so it can be
tried again; names of 246-255 bytes go to the Trash and come back whole; read errors say "can't open".
PATH is SEALED: one stub dir of refusing stand-ins (never /usr/bin)."""
import hashlib
import json
import os
import re
import signal
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

IO = Path(__file__).resolve().parent.parent / "files-io.py"
SEALED = ("sudo", "pkexec", "run0", "doas", "paccache", "pacman", "systemctl", "flatpak", "paru", "yay",
          "grub-mkconfig", "grub-install", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl", "gdbus",
          "udisksctl", "gio", "wl-copy", "wl-paste", "xdg-open", "xdg-mime")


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
        self.stub = self.home / ".stub"              # SEALED PATH: refusing stand-ins only
        self.stub.mkdir()
        self.stublog = self.home / ".stub.log"
        self.stublog.write_text("")
        for t in SEALED:
            q = self.stub / t
            q.write_text(f'#!/bin/sh\necho "{t} $*" >> "{self.stublog}"\nexit 1\n')
            q.chmod(0o755)
        self.env["PATH"] = str(self.stub)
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

    def journal(self, entries):
        j = self.home / ".local/state/nyxus/files-undo.json"
        j.parent.mkdir(parents=True, exist_ok=True)
        j.write_text(json.dumps(entries))

    def snapshot(self):
        """Every path under HOME (except the stub and the journal) with its inode and bytes hash."""
        res = {}
        for root, dirs, files in os.walk(self.home):
            dirs[:] = [d for d in dirs if not (root == str(self.home) and d in (".stub", ".local"))]
            for n in files + dirs:
                q = os.path.join(root, n)
                st = os.lstat(q)
                h = hashlib.sha256(Path(q).read_bytes()).hexdigest() if stat.S_ISREG(st.st_mode) else ""
                res[q] = (st.st_ino, h, st.st_mtime_ns if stat.S_ISREG(st.st_mode) else 0)
        return res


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



class JournalIsUntrusted(FilesCase):
    """A crafted journal must not move, trash or delete anything the action itself did not make."""
    def assert_untouched(self, entries, expect_err="cannot be undone safely"):
        self.put(self.home / "Documents/notes", "his notes")
        self.put(self.home / "Documents/notes.trashinfo", "his file that only looks like a trash info")
        self.put(self.a / "orig.txt", "an original")
        before = self.snapshot()
        trash_before = self.trashed()
        self.journal(entries)
        r = self.io("undo")
        self.assertFalse(r["ok"], r)
        self.assertIn(expect_err, r["error"])
        self.assertEqual(self.snapshot(), before)
        self.assertEqual(self.trashed(), trash_before)
        self.assertEqual(self.stublog.read_text(), "")

    def test_trash_name_with_traversal(self):
        self.assert_untouched([{"t": "trash", "items": [{"orig": str(self.a / "x"),
                                                         "name": "../../../../Documents/notes"}]}])

    def test_trash_name_dot_and_dotdot(self):
        for nm in (".", ".."):
            self.assert_untouched([{"t": "trash", "items": [{"orig": str(self.a / "x"), "name": nm}]}])

    def test_trash_relative_or_unnormal_orig(self):
        self.put(self.trash / "t.txt", "in the trash")
        for orig in ("a/t.txt", str(self.a) + "/../Documents/t.txt", str(self.a) + "//t.txt", 7):
            self.assert_untouched([{"t": "trash", "items": [{"orig": orig, "name": "t.txt"}]}])
        self.assertEqual((self.trash / "t.txt").read_text(), "in the trash")

    def test_copy_entry_naming_an_original_without_ids(self):
        self.assert_untouched([{"t": "copy", "made": [str(self.a / "orig.txt")]}])

    def test_copy_entry_with_someone_elses_identity(self):
        self.put(self.a / "orig.txt", "an original")
        st = os.lstat(self.b)
        self.assert_untouched([{"t": "copy", "made": [str(self.a / "orig.txt")], "ids": [[st.st_ino, st.st_mtime_ns]]}],
                              "changed since, so Undo left it where it is")

    def test_move_pair_out_of_his_documents(self):
        st = os.lstat(self.a)
        self.assert_untouched([{"t": "move", "pairs": [[str(self.b / "loot"), str(self.home / "Documents/notes")]],
                                "ids": [[st.st_ino, 0]]}])

    def test_rename_and_chmod_entries_need_identity(self):
        self.assert_untouched([{"t": "rename", "old": str(self.a / "gone.txt"), "new": str(self.a / "orig.txt")}])
        self.assert_untouched([{"t": "chmod", "path": str(self.a / "orig.txt"), "old": "777", "new": "644"}])

    def test_a_copy_changed_since_is_left_alone(self):
        f = self.put(self.a / "c.txt", "copy me")
        self.assertTrue(self.io("xfer", "copy", self.b, "{}", f)["ok"])
        c = self.b / "c.txt"
        c.write_text("he wrote in the copy afterwards")
        os.utime(c, ns=(1, 1_700_000_000_000_000_000))
        r = self.io("undo")
        self.assertFalse(r["ok"], r)
        self.assertIn("changed since", r["error"])
        self.assertEqual(c.read_text(), "he wrote in the copy afterwards")
        self.assertEqual(self.trashed(), [])

    def test_the_real_steps_still_undo(self):
        # identity is taken right after each action, so normal use is unaffected (and survives redo)
        f = self.put(self.a / "r.txt", "x")
        self.assertTrue(self.io("rename", f, "s.txt")["ok"])
        self.assertTrue(self.io("chmod", self.a / "s.txt", "600")["ok"])
        self.assertTrue(self.io("undo")["ok"])
        self.assertTrue(self.io("undo")["ok"])
        self.assertTrue(f.exists())
        self.assertTrue(self.io("redo")["ok"])
        self.assertTrue(self.io("undo")["ok"])
        self.assertTrue(f.exists())


def _other_drive():
    """A folder on a different filesystem than the throwaway HOME (NYXUS_TEST_OTHER_DRIVE, e.g. a private
    tmpfs; else /dev/shm), or None."""
    shm = Path(os.environ.get("NYXUS_TEST_OTHER_DRIVE") or "/dev/shm")
    if not shm.is_dir() or not os.access(shm, os.W_OK):
        return None
    return Path(tempfile.mkdtemp(prefix="files-undo-drive-", dir=shm))


class UndoAcrossDrives(FilesCase):
    def test_undo_of_a_move_from_another_drive_is_byte_exact(self):
        other = _other_drive()
        if other is None or os.stat(other).st_dev == os.stat(self.home).st_dev:
            self.skipTest("no second filesystem to move from")
        self.addCleanup(shutil.rmtree, other, True)
        f = other / "photo.bin"
        f.write_bytes(os.urandom(700_000))
        os.chmod(f, 0o640)
        os.utime(f, ns=(1, 1_600_000_000_123_456_789))
        want = (hashlib.sha256(f.read_bytes()).hexdigest(), 0o640, 1_600_000_000_123_456_789)
        self.assertTrue(self.io("xfer", "move", self.b, "{}", f)["ok"])
        self.assertFalse(f.exists())
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        st = f.stat()
        self.assertEqual((hashlib.sha256(f.read_bytes()).hexdigest(), stat.S_IMODE(st.st_mode), st.st_mtime_ns), want)
        self.assertEqual(list(self.b.iterdir()), [])
        self.assertTrue(self.io("redo")["ok"])                       # and back again, verified the same way
        self.assertEqual(hashlib.sha256((self.b / "photo.bin").read_bytes()).hexdigest(), want[0])

    def test_undo_onto_a_full_disk_loses_nothing_and_can_be_retried(self):
        """A REAL full disk: a 3 MiB tmpfs in a private user+mount namespace (unshare -Urm)."""
        unshare = shutil.which("unshare")
        if not unshare or subprocess.run([unshare, "-Urm", "/bin/true"], capture_output=True).returncode != 0:
            self.skipTest("user namespaces are not available here")
        small = self.home / "small"
        small.mkdir()
        sh = f"""set -u
/usr/bin/mount -t tmpfs -o size=3m files-undo-test "{small}" || exit 77
/usr/bin/head -c 1500000 /dev/urandom > "{small}/orig.bin"
/usr/bin/sha256sum "{small}/orig.bin" | /usr/bin/cut -c1-64
"{sys.executable}" "{IO}" xfer move "{self.b}" "{{}}" "{small}/orig.bin" | /usr/bin/tail -1
/usr/bin/head -c 2000000 /dev/urandom > "{small}/filler.bin" 2>/dev/null
"{sys.executable}" "{IO}" undo | /usr/bin/tail -1
/usr/bin/ls -A "{small}"
/usr/bin/sha256sum "{self.b}/orig.bin" | /usr/bin/cut -c1-64
echo ---
/usr/bin/rm -f "{small}/filler.bin"
"{sys.executable}" "{IO}" undo | /usr/bin/tail -1
/usr/bin/sha256sum "{small}/orig.bin" | /usr/bin/cut -c1-64
"""
        r = subprocess.run([unshare, "-Urm", "/bin/sh", "-c", sh], capture_output=True, text=True,
                           env=self.env, timeout=120)
        if r.returncode == 77:
            self.skipTest("could not mount a tmpfs in the namespace")
        first, second = r.stdout.split("---\n")
        lines = first.strip().splitlines()
        h0, moved, full = lines[0], json.loads(lines[1]), json.loads(lines[2])
        self.assertTrue(moved["ok"], moved)
        self.assertFalse(full["ok"])
        self.assertIn("Not enough free space", full["error"])
        self.assertTrue(full["retry"])
        self.assertEqual(full["nextUndo"], full["label"])                          # the step is still there
        self.assertEqual(lines[3:], ["filler.bin", h0])          # no truncated orig.bin; the good copy intact
        again = second.strip().splitlines()
        retry = json.loads(again[0])
        self.assertTrue(retry["ok"], retry)
        self.assertEqual(again[1], h0)                                             # put back, byte-exact
        self.assertFalse((self.b / "orig.bin").exists())


class LongNames(FilesCase):
    def roundtrip(self, name):
        f = self.put(self.a / name, "long " + name[:8])
        r = self.io("trash", f)
        self.assertTrue(r["ok"], r)
        self.assertFalse(f.exists())
        (inside,) = self.trashed()
        self.assertLessEqual(len(os.fsencode(inside + ".trashinfo")), 255)
        info = (self.home / ".local/share/Trash/info" / (inside + ".trashinfo")).read_text()
        import urllib.parse
        self.assertIn("Path=" + urllib.parse.quote(str(f)), info)                # the full name is kept
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertEqual(f.read_text(), "long " + name[:8])                     # back under its full name
        self.assertEqual(self.trashed(), [])

    def test_246_to_255_bytes(self):
        for n in (245, 246, 250, 255):
            with self.subTest(n=n):
                self.roundtrip("L" * (n - 4) + ".txt")

    def test_multibyte_name_is_cut_on_a_character(self):
        self.roundtrip("é" * 125 + ".md")                      # 253 bytes
        self.roundtrip("あ" * 84 + ".j")                       # 254 bytes

    def test_two_long_names_that_share_a_start(self):
        a = self.put(self.a / ("S" * 250 + "-a"), "a")
        b = self.put(self.a / ("S" * 250 + "-b"), "b")
        self.assertTrue(self.io("trash", a, b)["ok"])
        self.assertEqual(len(self.trashed()), 2)
        self.assertTrue(self.io("undo")["ok"])
        self.assertEqual((a.read_text(), b.read_text()), ("a", "b"))


class Wording(FilesCase):
    def setUp(self):
        super().setUp()
        if os.geteuid() == 0:
            self.skipTest("root can read everything")

    def test_unreadable_folder_says_cant_open(self):
        d = self.a / "locked"
        d.mkdir()
        d.chmod(0)
        self.addCleanup(d.chmod, 0o755)
        r = self.io("list", d)
        self.assertFalse(r["ok"])
        self.assertEqual(r["error"], "Can't open “locked”: no permission to read it.")
        self.assertEqual(r["label"], "locked")                    # the tab / title name the folder he is in

    def test_read_error_during_a_move_says_cant_open(self):
        d = self.a / "proj"
        self.put(d / "one.txt", "1")
        q = self.put(d / "two.txt", "2")
        q.chmod(0)
        self.addCleanup(q.chmod, 0o644)
        other = _other_drive()
        if other is None or os.stat(other).st_dev == os.stat(self.home).st_dev:
            self.skipTest("no second filesystem")
        self.addCleanup(shutil.rmtree, other, True)
        r = self.io("xfer", "move", other, "{}", d)
        self.assertFalse(r["ok"])
        self.assertTrue(r["error"].startswith("Can't open “proj”"), r["error"])
        self.assertEqual(sorted(p.name for p in d.iterdir()), ["one.txt", "two.txt"])   # source untouched
        self.assertEqual(list(other.iterdir()), [])                                       # half copy removed

    def test_write_side_still_says_change(self):
        f = self.put(self.a / "w.txt", "w")
        self.b.chmod(0o500)
        self.addCleanup(self.b.chmod, 0o755)
        r = self.io("xfer", "copy", self.b, "{}", f)
        self.assertFalse(r["ok"])
        self.assertIn("No permission to change", r["error"])



class UndoSurvivesAStop(FilesCase):
    """Q-017c: an Undo copying back from another drive is stopped (SIGTERM = Cancel / log-out, SIGKILL = a
    crash) at chosen points. The real name is never a truncated file, the good copy stays, Undo stays
    offered, the next run tidies only its own temp names, and a retry ends byte-exact with no duplicate."""
    TMP = re.compile(r"^\.nyxus-undo-[0-9]+-[0-9a-f]{8}\.part$")

    def setUp(self):
        super().setUp()
        self.other = _other_drive()
        if self.other is None or os.stat(self.other).st_dev == os.stat(self.home).st_dev:
            self.skipTest("no second filesystem to move from")
        self.addCleanup(shutil.rmtree, self.other, True)
        self.f = self.other / "big.bin"
        self.f.write_bytes(os.urandom(6 << 20))
        self.h0 = hashlib.sha256(self.f.read_bytes()).hexdigest()
        self.assertTrue(self.io("xfer", "move", self.b, "{}", self.f)["ok"])

    def start_undo(self, **env):
        e = dict(self.env, **env)
        p = subprocess.Popen([sys.executable, str(IO), "undo"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             text=True, env=e, cwd=str(self.home))
        def stop():
            if p.poll() is None:
                p.kill()
            p.communicate()
        self.addCleanup(stop)
        return p

    def wait_line(self, p, key, value):
        for line in p.stdout:
            try:
                j = json.loads(line)
            except ValueError:
                continue
            if j.get(key) == value:
                return j
        self.fail(f"the helper ended before {key}={value}")

    def temps(self):
        return [n for n in os.listdir(self.other) if self.TMP.match(n)]

    def state(self):
        orig = None
        if self.f.exists():
            orig = "whole" if hashlib.sha256(self.f.read_bytes()).hexdigest() == self.h0 else "TRUNCATED"
        good = self.b / "big.bin"
        return orig, (hashlib.sha256(good.read_bytes()).hexdigest() == self.h0) if good.exists() else None

    def assert_retry_finishes(self):
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertEqual(sorted(os.listdir(self.other)), ["big.bin"])          # no "big (2).bin", no temp
        self.assertEqual(self.state(), ("whole", None))
        self.assertEqual(self.labels(), ([], ["Moved “big.bin”"]))

    def test_sigkill_mid_copy(self):
        p = self.start_undo(NYXUS_FILES_THROTTLE="0.02")
        self.wait_line(p, "phase", "copy")
        for _ in range(500):
            if self.temps():
                break
            time.sleep(0.01)
        p.kill()
        p.wait()
        orig, good = self.state()
        self.assertIsNone(orig)                                 # never a truncated file under the real name
        self.assertTrue(good)
        self.assertEqual(len(self.temps()), 1)                  # its hidden temp copy, until the next run
        self.assertEqual(self.labels()[0], ["Moved “big.bin”"])  # undolist: still offered, and tidies up
        self.assertEqual(self.temps(), [])
        self.assert_retry_finishes()

    def test_sigterm_mid_copy_stops_cleanly(self):
        p = self.start_undo(NYXUS_FILES_THROTTLE="0.02")
        self.wait_line(p, "phase", "copy")
        p.send_signal(signal.SIGTERM)
        out = p.communicate(timeout=60)[0].strip().splitlines()
        r = json.loads(out[-1])
        self.assertTrue(r["final"] and not r["ok"] and r["cancelled"] and r["retry"], r)
        self.assertIn("Nothing was lost", r["error"])
        self.assertEqual(self.temps(), [])
        self.assertEqual(self.state(), (None, True))
        self.assertEqual(r["nextUndo"], "Moved “big.bin”")
        self.assert_retry_finishes()

    def kill_at(self, point):
        p = self.start_undo(NYXUS_FILES_STEP_HOOK=point + ":30")
        self.wait_line(p, "hook", point)
        p.kill()
        p.wait()
        orig, good = self.state()
        self.assertIn(orig, (None, "whole"))
        self.assertTrue(good)                   # the source is only removed after the rename, verified
        self.assertEqual(self.labels()[0], ["Moved “big.bin”"])
        self.assertEqual(self.temps(), [])
        self.assert_retry_finishes()

    def test_sigkill_just_before_the_rename(self):
        self.kill_at("before-rename")

    def test_sigkill_just_after_the_rename(self):
        self.kill_at("after-rename")

    def test_a_second_undo_while_one_runs_is_refused_not_doubled(self):
        p = self.start_undo(NYXUS_FILES_STEP_HOOK="before-rename:30")
        self.wait_line(p, "hook", "before-rename")
        r = self.io("undo")
        self.assertTrue(r.get("busy"), r)
        p.send_signal(signal.SIGTERM)                   # verified already: it finishes the step
        p.communicate(timeout=60)
        self.assertEqual(self.state(), ("whole", None))
        self.assertEqual(self.labels(), ([], ["Moved “big.bin”"]))

    def test_a_forged_step_note_never_removes_his_only_copy(self):
        """files-step.json is untrusted like the journal: a note that names the same file (or a folder
        inside itself, or a link back to it) as both sides of a placed move never removes anything."""
        docs = self.put(self.a / "docs" / "only.txt", "his only copy").parent
        (self.a / "link").symlink_to(docs)
        note = self.home / ".local/state/nyxus/files-step.json"
        for src, dst in ((docs, docs), (docs, docs / "only.txt"), (self.a, docs), (docs, self.a / "link")):
            note.write_text(json.dumps({"pid": 1, "list": "undo", "entry": {}, "items": [
                {"src": str(src), "dst": str(dst), "tmp": str(Path(dst).parent / ".nyxus-undo-1-0badc0de.part"),
                 "state": "placed"}]}))
            self.labels()
            self.assertEqual((docs / "only.txt").read_text(), "his only copy", (src, dst))

    def test_only_its_own_recorded_temps_are_tidied(self):
        foreign = self.other / ".nyxus-undo-1-0badc0de.part"     # the right shape, but no step recorded it
        foreign.write_bytes(b"his")
        self.labels()
        self.assertEqual(foreign.read_bytes(), b"his")


if __name__ == "__main__":
    unittest.main(verbosity=1)
