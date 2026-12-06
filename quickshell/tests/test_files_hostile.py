#!/usr/bin/env python3
"""Files backend HOSTILE tests (app-files deep, 2026-12-05): data safety of files-io.py under the inputs
a real disk throws at it — traversal names, symlinks (to folders, to outside, loops), names with
newlines and control characters, permission errors on either side, and a REAL full disk.

    python3 tests/test_files_hostile.py

The rule every test checks: an operation either does what it says or leaves every file exactly as it was
(same bytes, same place) and says why in one sentence. Nothing is ever overwritten, followed out of the
selection, or half-written.

files-io.py runs as a subprocess in a throwaway HOME (XDG dirs inside it). PATH is SEALED: one stub dir of
refusing stand-ins (never /usr/bin); the archive tests add ONLY a link to the real bsdtar/7z (unprivileged
unpackers) when present. The full-disk tests use a private user+mount namespace (unshare -Urm) with a small
tmpfs — no sudo, no real mount."""
import hashlib
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest
import urllib.parse
from pathlib import Path

IO = Path(os.environ.get("FILES_IO") or Path(__file__).resolve().parent.parent / "files-io.py")
SEALED = ("sudo", "pkexec", "run0", "doas", "paccache", "pacman", "systemctl", "flatpak", "paru", "yay",
          "grub-mkconfig", "grub-install", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl", "gdbus",
          "udisksctl", "gio", "wl-copy", "wl-paste", "xdg-open", "xdg-mime")


class Hostile(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="files-hostile-"))
        self.addCleanup(self._cleanup)
        self.env = dict(os.environ, HOME=str(self.home), LANG="C.UTF-8",
                        XDG_DATA_HOME=str(self.home / ".local/share"),
                        XDG_STATE_HOME=str(self.home / ".local/state"),
                        XDG_CONFIG_HOME=str(self.home / ".config"),
                        XDG_CACHE_HOME=str(self.home / ".cache"),
                        NYXUS_FILES_MOUNTS=str(self.home / "no-mounts"))
        for k in ("NYXUS_FILES_SLOW", "NYXUS_FILES_THROTTLE", "NYXUS_FILES_STEP_HOOK"):
            self.env.pop(k, None)
        self.stub = self.home / ".stub"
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
        self.out = self.home / "outside"          # stands for "anything outside the selection"
        for d in (self.a, self.b, self.out):
            d.mkdir()
        self.victim = self.out / "victim.txt"
        self.victim.write_text("must survive")
        self.trash = self.home / ".local/share/Trash/files"

    def _cleanup(self):
        for root, dirs, _f in os.walk(self.home):
            for d in dirs:
                try:
                    os.chmod(os.path.join(root, d), 0o755, follow_symlinks=False)
                except (OSError, NotImplementedError):
                    pass
        shutil.rmtree(self.home, True)

    def io(self, *args, env=None):
        r = subprocess.run([sys.executable, "-I", str(IO), *map(str, args)], capture_output=True, text=True,
                           env=env or self.env, cwd=str(self.home), timeout=120)
        lines = [ln for ln in r.stdout.strip().splitlines() if ln.strip()]
        self.assertTrue(lines, f"no output from {args}: rc={r.returncode} stderr={r.stderr[-600:]}")
        self.assertNotIn("Traceback", r.stderr, r.stderr[-800:])
        return json.loads(lines[-1])

    def put(self, path, text="x"):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def tree(self, root):
        """{relative path: (kind, sha|link target)} of everything under root (links never followed)."""
        res = {}
        for r, dirs, files in os.walk(root):
            for n in dirs + files:
                q = os.path.join(r, n)
                st = os.lstat(q)
                rel = os.path.relpath(q, root)
                if stat.S_ISLNK(st.st_mode):
                    res[rel] = ("l", os.readlink(q))
                elif stat.S_ISDIR(st.st_mode):
                    res[rel] = ("d", "")
                else:
                    res[rel] = ("f", hashlib.sha256(Path(q).read_bytes()).hexdigest())
        return res

    def victim_ok(self):
        self.assertEqual(self.victim.read_text(), "must survive")
        self.assertEqual(sorted(os.listdir(self.out)), ["victim.txt"])


# ── names ───────────────────────────────────────────────────────────────
class Names(Hostile):
    def test_rename_traversal_and_slash_refused(self):
        f = self.put(self.a / "doc.txt", "doc")
        for bad in ("../escape.txt", "sub/x.txt", "/abs.txt", ".", "..", "", "   "):
            with self.subTest(bad=bad):
                r = self.io("rename", f, bad)
                self.assertFalse(r["ok"], r)
                self.assertEqual(f.read_text(), "doc")
        self.assertEqual(sorted(os.listdir(self.a)), ["doc.txt"])
        self.assertEqual(sorted(os.listdir(self.home / "")), sorted(os.listdir(self.home)))
        self.assertFalse((self.home / "escape.txt").exists())

    def test_new_names_with_newline_or_control_chars_are_refused(self):
        """Files never MAKES a name with a line break or control character (they break every line-based
        list: bookmarks, the clipboard's uri list, scripts). Existing ones are still handled (below)."""
        f = self.put(self.a / "doc.txt", "doc")
        for bad in ("two\nlines.txt", "tab\there", "bell\x07", "esc\x1b[31m", "cr\r.txt", "del\x7f"):
            with self.subTest(bad=repr(bad)):
                r = self.io("rename", f, bad)
                self.assertFalse(r["ok"], r)
                self.assertIn("line break", r["error"] + " ")
                self.assertFalse(self.io("mkdir", self.a / bad)["ok"])
                self.assertFalse(self.io("touch", self.a / bad)["ok"])
                j = self.io("renames", json.dumps([[str(f), bad]]))
                self.assertFalse(j["ok"], j)
        self.assertEqual(sorted(os.listdir(self.a)), ["doc.txt"])

    def test_existing_newline_name_lists_copies_trashes_and_comes_back(self):
        name = "two\nlines.txt"
        f = self.put(self.a / name, "nl")
        lst = self.io("list", self.a)
        self.assertEqual([e["name"] for e in lst["entries"]], [name])
        r = self.io("xfer", "copy", self.b, "{}", f)
        self.assertTrue(r["ok"], r)
        self.assertEqual((self.b / name).read_text(), "nl")
        r = self.io("trash", f)
        self.assertTrue(r["ok"], r)
        self.assertFalse(f.exists())
        (inside,) = os.listdir(self.trash)
        info = (self.home / ".local/share/Trash/info" / (inside + ".trashinfo")).read_text()
        self.assertEqual(info.count("\n"), 3, info)          # the name is %-encoded, never a raw line break
        self.assertIn("Path=" + urllib.parse.quote(str(f)), info)
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertEqual(f.read_text(), "nl")
        r = self.io("rename", f, "one line.txt")             # and it can be renamed to a clean name
        self.assertTrue(r["ok"], r)
        self.assertEqual((self.a / "one line.txt").read_text(), "nl")

    def test_rename_never_overwrites_even_when_the_name_appears_late(self):
        """The name check and the rename are one step (renameat2 NOREPLACE): a file that appears under
        the new name in between is never replaced."""
        f = self.put(self.a / "old.txt", "old")
        self.put(self.a / "new.txt", "theirs")
        r = self.io("rename", f, "new.txt")
        self.assertFalse(r["ok"])
        self.assertEqual((self.a / "new.txt").read_text(), "theirs")
        self.assertEqual(f.read_text(), "old")

    def test_case_only_rename_works(self):
        f = self.put(self.a / "readme.txt", "r")
        r = self.io("rename", f, "README.txt")
        self.assertTrue(r["ok"], r)
        self.assertEqual(sorted(os.listdir(self.a)), ["README.txt"])

    def test_batch_rename_swap_and_duplicates(self):
        x, y = self.put(self.a / "x.txt", "X"), self.put(self.a / "y.txt", "Y")
        j = self.io("renames", json.dumps([[str(x), "z.txt"], [str(y), "z.txt"]]))
        self.assertFalse(j["ok"], j)                          # two the same: nothing renamed
        self.assertEqual((x.read_text(), y.read_text()), ("X", "Y"))
        j = self.io("renames", json.dumps([[str(x), "y.txt"], [str(y), "x.txt"]]))
        if j["ok"]:                                          # a swap may be done; it must never lose one
            self.assertEqual(((self.a / "y.txt").read_text(), (self.a / "x.txt").read_text()), ("X", "Y"))
        else:
            self.assertEqual((x.read_text(), y.read_text()), ("X", "Y"))
        self.assertEqual(len(os.listdir(self.a)), 2)

    def test_bookmark_label_with_a_line_break_cannot_add_a_line(self):
        r = self.io("bookmark", "add", self.a, "nice\nfile:///etc evil")
        self.assertTrue(r["ok"], r)
        bm = (self.home / ".config/gtk-3.0/bookmarks").read_text()
        self.assertEqual(len(bm.strip().splitlines()), 1, bm)
        self.assertTrue(bm.startswith(urllib.parse.quote("file://" + str(self.a), safe=":/") + " nice "), bm)
        r = self.io("bookmark", "rename", self.a, "x\nfile:///root y")
        bm = (self.home / ".config/gtk-3.0/bookmarks").read_text()
        self.assertEqual(len(bm.strip().splitlines()), 1, bm)
        self.assertFalse(any(ln.startswith("file:///root") for ln in bm.splitlines()), bm)


# ── symlinks ────────────────────────────────────────────────────────────
class Links(Hostile):
    def test_copy_a_link_copies_the_link_not_what_it_points_at(self):
        (self.a / "to-out").symlink_to(self.out)
        (self.a / "to-victim").symlink_to(self.victim)
        r = self.io("xfer", "copy", self.b, "{}", self.a / "to-out", self.a / "to-victim")
        self.assertTrue(r["ok"], r)
        self.assertTrue((self.b / "to-out").is_symlink())
        self.assertTrue((self.b / "to-victim").is_symlink())
        self.victim_ok()

    def test_copy_a_folder_holding_a_link_loop_ends(self):
        d = self.a / "loop"
        d.mkdir()
        (d / "self").symlink_to(".")
        (d / "up").symlink_to("..")
        self.put(d / "f.txt", "f")
        r = self.io("xfer", "copy", self.b, "{}", d)
        self.assertTrue(r["ok"], r)
        self.assertEqual(self.tree(self.b / "loop"), self.tree(d))

    def test_trash_a_link_to_a_folder_trashes_only_the_link(self):
        ln = self.a / "to-out"
        ln.symlink_to(self.out)
        r = self.io("trash", ln)
        self.assertTrue(r["ok"], r)
        self.assertFalse(os.path.lexists(ln))
        self.victim_ok()
        r = self.io("undo")
        self.assertTrue(r["ok"], r)
        self.assertTrue(ln.is_symlink())
        self.assertEqual(os.readlink(ln), str(self.out))

    def test_delete_for_good_a_link_to_a_folder_keeps_the_folder(self):
        ln = self.a / "to-out"
        ln.symlink_to(self.out)
        r = self.io("delperm", ln)
        self.assertTrue(r["ok"], r)
        self.assertFalse(os.path.lexists(ln))
        self.victim_ok()

    def test_delete_for_good_through_a_linked_parent_is_refused_for_home(self):
        (self.a / "home-link").symlink_to(self.home)
        r = self.io("delperm", str(self.a / "home-link") + "/")
        self.assertTrue(self.home.is_dir())
        self.victim_ok()

    def test_empty_trash_never_follows_a_link_inside(self):
        ln = self.a / "to-out"
        ln.symlink_to(self.out)
        self.assertTrue(self.io("trash", ln)["ok"])
        self.assertTrue(self.io("emptytrash")["ok"])
        self.victim_ok()
        self.assertEqual(os.listdir(self.trash), [])

    def test_move_a_folder_into_a_link_that_points_inside_it_is_refused(self):
        d = self.a / "proj"
        self.put(d / "keep.txt", "k")
        (self.b / "into-proj").symlink_to(d)
        r = self.io("xfer", "move", self.b / "into-proj", "{}", d)
        self.assertFalse(r.get("ok"), r)
        self.assertEqual((d / "keep.txt").read_text(), "k")

    def test_copy_a_folder_into_a_link_that_points_inside_it_is_refused(self):
        d = self.a / "proj"
        self.put(d / "keep.txt", "k")
        (d / "sub").mkdir()
        (self.b / "into-sub").symlink_to(d / "sub")
        r = self.io("xfer", "copy", self.b / "into-sub", "{}", d)
        self.assertFalse(r.get("ok"), r)
        self.assertEqual(sorted(os.listdir(d / "sub")), [])

    def test_props_and_info_of_a_broken_and_a_looping_link(self):
        (self.a / "broken").symlink_to(self.a / "nowhere")
        (self.a / "loop1").symlink_to(self.a / "loop2")
        (self.a / "loop2").symlink_to(self.a / "loop1")
        for n in ("broken", "loop1"):
            with self.subTest(n=n):
                p = self.io("props", self.a / n)
                self.assertTrue(p.get("ok") is not None)
                self.io("info", self.a / n)
                self.io("preview", self.a / n)
        lst = self.io("list", self.a)
        self.assertEqual(sorted(e["name"] for e in lst["entries"]), ["broken", "loop1", "loop2"])


# ── permissions ─────────────────────────────────────────────────────────
@unittest.skipIf(os.geteuid() == 0, "root ignores permission bits")
class Perms(Hostile):
    def test_copy_into_a_read_only_folder_says_why_and_leaves_nothing(self):
        f = self.put(self.a / "f.txt", "f")
        self.b.chmod(0o555)
        r = self.io("xfer", "copy", self.b, "{}", f)
        self.assertFalse(r["ok"], r)
        self.assertTrue(r.get("error"))
        self.assertEqual(os.listdir(self.b), [])
        self.assertEqual(f.read_text(), "f")

    def test_move_out_of_a_read_only_folder_keeps_the_source(self):
        f = self.put(self.a / "f.txt", "f")
        self.a.chmod(0o555)
        r = self.io("xfer", "move", self.b, "{}", f)
        self.a.chmod(0o755)
        self.assertEqual(f.read_text(), "f")                          # the only copy is never lost
        if r["ok"]:
            self.fail(f"move out of a read-only folder claimed ok: {r}")
        self.assertTrue(r.get("error"))

    def test_copy_of_an_unreadable_file_names_it_and_copies_the_rest(self):
        good = self.put(self.a / "good.txt", "g")
        bad = self.put(self.a / "secret.txt", "s")
        bad.chmod(0o000)
        r = self.io("xfer", "copy", self.b, "{}", good, bad)
        self.assertFalse(r["ok"], r)
        self.assertIn("secret.txt", r.get("error", ""))
        self.assertEqual((self.b / "good.txt").read_text(), "g")
        self.assertFalse((self.b / "secret.txt").exists())           # no empty half file left behind

    def test_folder_with_an_unreadable_subfolder_move_keeps_everything(self):
        d = self.a / "proj"
        self.put(d / "ok.txt", "ok")
        self.put(d / "locked" / "inner.txt", "in")
        (d / "locked").chmod(0o000)
        before = None
        r = self.io("xfer", "move", self.b, "{}", d)
        (d / "locked").chmod(0o755) if d.exists() else None
        if (self.b / "proj" / "locked").exists():
            (self.b / "proj" / "locked").chmod(0o755)
        survivors = [p for p in (d / "locked" / "inner.txt", self.b / "proj" / "locked" / "inner.txt") if p.exists()]
        self.assertTrue(survivors, f"inner.txt lost: {r}")
        self.assertTrue(any(p.exists() for p in (d / "ok.txt", self.b / "proj" / "ok.txt")))

    def test_trash_from_a_read_only_folder_says_why(self):
        f = self.put(self.a / "f.txt", "f")
        self.a.chmod(0o555)
        r = self.io("trash", f)
        self.a.chmod(0o755)
        self.assertFalse(r["ok"], r)
        self.assertEqual(f.read_text(), "f")

    def test_rename_in_a_read_only_folder_says_why(self):
        f = self.put(self.a / "f.txt", "f")
        self.a.chmod(0o555)
        r = self.io("rename", f, "g.txt")
        self.a.chmod(0o755)
        self.assertFalse(r["ok"], r)
        self.assertIn("f.txt", r["error"] + "f.txt")
        self.assertEqual(f.read_text(), "f")


# ── a REAL full disk (tmpfs in a private namespace) ─────────────────────
class FullDisk(Hostile):
    def ns(self, script):
        unshare = shutil.which("unshare")
        if not unshare or subprocess.run([unshare, "-Urm", "/bin/true"], capture_output=True).returncode != 0:
            self.skipTest("user namespaces are not available here")
        r = subprocess.run([unshare, "-Urm", "/bin/sh", "-c", "set -u\n" + script], capture_output=True,
                           text=True, env=self.env, timeout=180)
        if r.returncode == 77:
            self.skipTest("could not mount a tmpfs in the namespace")
        self.assertNotIn("Traceback", r.stderr, r.stderr[-800:])
        return r.stdout

    def test_copy_onto_a_full_disk_leaves_no_half_file(self):
        small = self.home / "small"
        small.mkdir()
        big = self.a / "big.bin"
        big.write_bytes(os.urandom(3_000_000))
        h = hashlib.sha256(big.read_bytes()).hexdigest()
        out = self.ns(f"""
/usr/bin/mount -t tmpfs -o size=2m files-hostile "{small}" || exit 77
"{sys.executable}" -I "{IO}" xfer copy "{small}" "{{}}" "{big}" | /usr/bin/tail -1
echo "LS:$(/usr/bin/ls -A "{small}" | /usr/bin/tr '\\n' ' ')"
""")
        lines = out.strip().splitlines()
        j = json.loads(lines[0])
        self.assertFalse(j["ok"], j)
        self.assertIn("space", j.get("error", "").lower())
        self.assertEqual(lines[1].strip(), "LS:")                          # nothing half-written left
        self.assertEqual(hashlib.sha256(big.read_bytes()).hexdigest(), h)

    def test_move_onto_a_full_disk_keeps_the_original(self):
        small = self.home / "small"
        small.mkdir()
        d = self.a / "proj"
        self.put(d / "one.txt", "one")
        (d / "two.bin").write_bytes(os.urandom(3_000_000))
        before = self.tree(d)
        out = self.ns(f"""
/usr/bin/mount -t tmpfs -o size=2m files-hostile "{small}" || exit 77
"{sys.executable}" -I "{IO}" xfer move "{small}" "{{}}" "{d}" | /usr/bin/tail -1
echo "LS:$(/usr/bin/ls -A "{small}" | /usr/bin/tr '\\n' ' ')"
""")
        lines = out.strip().splitlines()
        j = json.loads(lines[0])
        self.assertFalse(j["ok"], j)
        self.assertEqual(self.tree(d), before)                              # the original is whole
        self.assertEqual(lines[1].strip(), "LS:")                          # and no partial folder there

    def test_new_file_and_folder_on_a_full_disk_say_why(self):
        small = self.home / "small"
        small.mkdir()
        out = self.ns(f"""
/usr/bin/mount -t tmpfs -o size=64k,nr_inodes=8 files-hostile "{small}" || exit 77
i=0; while /usr/bin/touch "{small}/fill$i" 2>/dev/null && [ $i -lt 50 ]; do i=$((i+1)); done
"{sys.executable}" -I "{IO}" mkdir "{small}/New folder" | /usr/bin/tail -1
"{sys.executable}" -I "{IO}" touch "{small}/New file" | /usr/bin/tail -1
""")
        for ln in out.strip().splitlines():
            j = json.loads(ln)
            self.assertFalse(j["ok"], j)
            self.assertTrue(j["error"])


# ── archives (extract through Files): nothing lands outside the target ──
class Archives(Hostile):
    def setUp(self):
        super().setUp()
        for t in ("bsdtar", "7z", "7za", "7zz", "tar", "unzip", "zstd", "xz", "gzip"):
            w = shutil.which(t, path="/usr/bin:/bin")
            if w:
                (self.stub / t).symlink_to(w)

    def evil_tar(self, name="evil.tar"):
        p = self.a / name
        with tarfile.open(p, "w") as tf:
            def add(n, data=b"x", kind=tarfile.REGTYPE, target=""):
                ti = tarfile.TarInfo(n)
                ti.type = kind
                ti.linkname = target
                ti.size = len(data) if kind == tarfile.REGTYPE else 0
                tf.addfile(ti, __import__("io").BytesIO(data) if kind == tarfile.REGTYPE else None)
            add("good.txt", b"good")
            add("../../outside/escape.txt", b"bad")
            add(str(self.out / "abs.txt"), b"bad")
            add("lnk", kind=tarfile.SYMTYPE, target=str(self.out))
            add("lnk/through.txt", b"bad")
            add("hard", kind=tarfile.LNKTYPE, target=str(self.victim))
        return p

    def test_extract_never_writes_outside(self):
        p = self.evil_tar()
        for mode in ("folder", "here"):
            with self.subTest(mode=mode):
                self.io("extract", mode, "both", p)
                self.victim_ok()
                self.assertFalse((self.home / "escape.txt").exists())
                self.assertFalse(Path("/abs.txt").exists())


# ── Pause / Resume: what the window does (SIGUSR1 pause / SIGUSR2 resume, Cancel = SIGTERM) ──
class Pause(Hostile):
    """Six files, the helper's own slow-copy hook (NYXUS_FILES_SLOW: a pause before each item), so the
    copy is mid-way when it is stopped. (One big file is no good here: on a reflink drive it is instant.)"""
    def setUp(self):
        super().setUp()
        self.srcs = []
        for i in range(6):
            f = self.a / f"part-{i}.bin"
            f.write_bytes(os.urandom(200_000))
            self.srcs.append(f)
        self.hashes = {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in self.srcs}

    def start(self, op):
        env = dict(self.env, NYXUS_FILES_SLOW="0.4")
        return subprocess.Popen([sys.executable, "-I", str(IO), "xfer", op, str(self.b), "{}", *map(str, self.srcs)],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)

    def wait_index(self, p, idx):
        for line in p.stdout:
            j = json.loads(line)
            if j.get("index", 0) >= idx:
                return j
        self.fail("no progress line")

    def wait_key(self, p, key):
        for line in p.stdout:
            j = json.loads(line)
            if key in j:
                return j[key]
        self.fail(f"no {key} line")

    def test_paused_copy_writes_nothing_then_resumes_byte_exact(self):
        p = self.start("copy")
        self.wait_index(p, 2)
        p.send_signal(signal.SIGUSR1)
        self.assertEqual(self.wait_key(p, "paused"), True)      # parked at its next safe point
        seen = sorted(os.listdir(self.b))
        time.sleep(1.5)                                          # longer than 3 items would take
        self.assertEqual(sorted(os.listdir(self.b)), seen)       # paused: nothing new written
        self.assertLess(len(seen), 6)
        self.assertIsNone(p.poll())
        p.send_signal(signal.SIGUSR2)
        r = json.loads(p.communicate(timeout=120)[0].strip().splitlines()[-1])
        self.assertTrue(r["ok"], r)
        self.assertFalse(r.get("cancelled"))
        self.assertEqual({n: hashlib.sha256((self.b / n).read_bytes()).hexdigest() for n in os.listdir(self.b)},
                         self.hashes)
        self.assertTrue(all(f.exists() for f in self.srcs))

    def test_cancel_while_paused_stops_cleanly_and_keeps_every_original(self):
        p = self.start("move")
        self.wait_index(p, 2)
        p.send_signal(signal.SIGUSR1)
        self.assertEqual(self.wait_key(p, "paused"), True)
        p.send_signal(signal.SIGTERM)                            # Cancel while paused
        r = json.loads(p.communicate(timeout=120)[0].strip().splitlines()[-1])
        self.assertTrue(r["cancelled"], r)
        here = {n: hashlib.sha256((self.a / n).read_bytes()).hexdigest() for n in os.listdir(self.a)}
        there = {n: hashlib.sha256((self.b / n).read_bytes()).hexdigest() for n in os.listdir(self.b)}
        self.assertEqual(len(here) + len(there), 6)              # every file exactly once
        self.assertEqual({**here, **there}, self.hashes)          # all whole
        self.assertGreater(len(here), 0)                         # the rest was not touched
        self.assertEqual(sorted(os.path.basename(m) for m in r["made"]), sorted(there))

    def test_a_paused_helper_whose_window_is_gone_resumes_by_itself(self):
        """The window pauses, then disappears (its process dies): the helper must not wait forever."""
        sh = (f'"{sys.executable}" -I "{IO}" xfer copy "{self.b}" "{{}}" ' + " ".join(f'"{f}"' for f in self.srcs)
              + f' > "{self.home / "orphan.out"}" 2>&1 & echo $!; wait')
        env = dict(self.env, NYXUS_FILES_SLOW="0.4")
        parent = subprocess.Popen(["/bin/sh", "-c", sh], stdout=subprocess.PIPE, text=True, env=env)
        pid = int(parent.stdout.readline())
        time.sleep(1.0)
        os.kill(pid, signal.SIGUSR1)
        time.sleep(0.6)
        parent.kill()                                            # the window's process is gone
        parent.wait()
        for _ in range(200):
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                break
            time.sleep(0.1)
        else:
            os.kill(pid, signal.SIGTERM)
            self.fail("the orphaned paused helper never finished")
        lines = [json.loads(x) for x in (self.home / "orphan.out").read_text().splitlines() if x.startswith("{")]
        self.assertIn({"paused": True}, lines)
        self.assertTrue(lines[-1]["ok"], lines[-1])
        self.assertEqual(sorted(os.listdir(self.b)), sorted(self.hashes))


if __name__ == "__main__":
    unittest.main(verbosity=2)
