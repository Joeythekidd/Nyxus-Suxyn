#!/usr/bin/env python3
"""nyxus-restic-backup: the restore test and its clean-up, names that are easily lost.
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_nyxus_restic_backup_faults.py
"""
import importlib.machinery
import importlib.util
import json
import os
import re
import resource
import subprocess
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("rb_harness", Path(__file__).with_name("test_nyxus_restic_backup.py"))
rb = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rb)


@unittest.skipUnless(rb.RESTIC, "restic not installed")
class ResticBackupFaultsTest(rb.Harness, unittest.TestCase):
    def cache(self):
        return self.home / ".cache/nyxus/restore-test"

    # ── the restore test and read-only folders ──
    def test_30_restore_test_with_a_read_only_folder(self):
        d = self.home / "Documents" / "From CD"
        (d / "deeper").mkdir(parents=True)
        (d / "scan.txt").write_text("private")
        (d / "deeper" / "scan2.txt").write_text("private too")
        (d / "deeper").chmod(0o555)
        d.chmod(0o555)
        self.ready()
        rc, v, p = self.run_tool("verify", "--sample", "40")        # exactly what Settings runs
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(v["ok"])
        self.assertEqual(v["match"] + v["changed_since"], v["sampled"])     # our own state file has changed since
        self.assertGreater(v["match"], 10)
        self.assertTrue(self.state()["last_verify"]["ok"])
        self.assertEqual(list(self.cache().iterdir()), [])          # no copies of private files stay behind
        self.assertEqual(d.stat().st_mode & 0o777, 0o555)

    def test_31_read_only_folder_across_two_batches(self):
        d = self.home / "ro"
        d.mkdir()
        for i in range(250):
            (d / f"f{i}").write_text(str(i))
        d.chmod(0o555)
        self.ready()
        rc, v, p = self.run_tool("verify", "--path", str(d), "--sample", "250")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertEqual(v["match"], 250)
        self.assertEqual(list(self.cache().iterdir()), [])

    def test_32_clean_up_stays_in_its_own_folder(self):
        outside = self.tmp / "outside"
        (outside / "sub").mkdir(parents=True)
        (outside / "sub" / "keep.txt").write_text("keep")
        (outside / "sub").chmod(0o555)
        outside.chmod(0o555)
        older = self.cache() / "verify-older"
        older.mkdir(parents=True)
        (older / "keep.txt").write_text("keep")
        self.ready()
        # links that lead out of the folder, one of them inside a read-only folder
        self.wrap_restic(after=f'''case " $* " in *" restore "*)
          while [ "$1" != --target ]; do shift; done
          /usr/bin/ln -s "{outside}" "$2/link"; /usr/bin/mkdir "$2/ro"
          /usr/bin/ln -s "{outside}/sub" "$2/ro/link"; /usr/bin/chmod 555 "$2/ro";; esac''')
        rc, v, p = self.run_tool("verify")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertEqual([x.name for x in self.cache().iterdir()], ["verify-older"])
        self.assertEqual((older / "keep.txt").read_text(), "keep")
        self.assertEqual((outside / "sub" / "keep.txt").read_text(), "keep")
        for d in (outside, outside / "sub"):
            self.assertEqual(d.stat().st_mode & 0o777, 0o555)

    def load_tool(self):
        """The tool's own functions, writing only into this test's folder."""
        loader = importlib.machinery.SourceFileLoader("rb_tool", str(rb.TOOL))
        tool = importlib.util.module_from_spec(importlib.util.spec_from_loader("rb_tool", loader))
        loader.exec_module(tool)
        tool.LOG_FILE = self.tmp / "log"
        return tool

    def test_33_clean_up_leaves_a_folder_that_is_not_the_one_it_made(self):
        tool = self.load_tool()
        work = tool.fresh_dir(self.tmp, "work")
        made = tool.folder_id(work)
        work.rename(self.tmp / "moved")
        other = self.tmp / "other"
        other.mkdir()
        (other / "keep.txt").write_text("keep")
        work.symlink_to(other)
        tool.discard(work, made)
        self.assertTrue(work.is_symlink())
        work.unlink()
        other.rename(work)
        tool.discard(work, made)
        self.assertEqual((work / "keep.txt").read_text(), "keep")
        (self.tmp / "moved").rename(self.tmp / "work2")
        tool.discard(self.tmp / "work2", made)          # the one it made goes
        self.assertFalse((self.tmp / "work2").exists())
        # a taken name, even by a link to nowhere, is never reused
        (self.tmp / "taken").symlink_to(self.tmp / "nowhere")
        self.assertEqual(tool.fresh_dir(self.tmp, "taken").name, "taken (2)")

    def test_46_clean_up_when_the_folder_is_swapped_half_way(self):
        """Another program puts its own folder (or a link to it) at the name after ours was recognised."""
        tool = self.load_tool()
        for point in ("empty_folder", "rmdir"):
            for kind in ("folder", "link"):
                with self.subTest(point=point, kind=kind):
                    base = self.tmp / f"{point}-{kind}"
                    base.mkdir()
                    work = tool.fresh_dir(base, "work")
                    (work / "1" / "ro").mkdir(parents=True)
                    (work / "1" / "ro" / "private").write_text("p")
                    (work / "1" / "ro").chmod(0o555)
                    other = base / "other"
                    (other / "ro").mkdir(parents=True)
                    (other / "ro" / "keep.txt").write_text("keep")
                    (other / "ro").chmod(0o555)

                    def swap():
                        work.rename(base / "moved")
                        other.rename(work) if kind == "folder" else work.symlink_to(other)
                    real = tool.empty_folder

                    def empty_folder(top):
                        if point == "empty_folder":
                            swap()
                        real(top)
                        if point == "rmdir":
                            swap()
                    tool.empty_folder = empty_folder
                    try:
                        self.assertFalse(tool.discard(work, tool.folder_id(work)))
                    finally:
                        tool.empty_folder = real
                    theirs = work if kind == "folder" else other
                    self.assertEqual((theirs / "ro" / "keep.txt").read_text(), "keep")
                    self.assertEqual((theirs / "ro").stat().st_mode & 0o777, 0o555)
                    self.assertEqual(os.listdir(base / "moved"), [])        # the private copies are gone all the same

    def test_47_clean_up_of_anything_a_backup_can_hold(self):
        tool = self.load_tool()
        work = tool.fresh_dir(self.tmp, "work")
        for i, mode in enumerate((0, 0o111, 0o444, 0o555, 0o1555, 0o200)):
            d = work / f"m{i}" / "in" / "deeper"
            d.mkdir(parents=True)
            (d / "f").write_text("x")
            (d / "f").chmod(0)
            for x in (d, d.parent, d.parent.parent):
                x.chmod(mode)
        os.mkdir(os.fsencode(str(work)) + b"/caf\xe9")
        fd = os.open(work, os.O_RDONLY)
        soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
        resource.setrlimit(resource.RLIMIT_NOFILE, (64, hard))
        self.addCleanup(resource.setrlimit, resource.RLIMIT_NOFILE, (soft, hard))
        for _ in range(1100):                   # far deeper than the open files allowed
            os.mkdir("d", dir_fd=fd)
            inner = os.open("d", os.O_RDONLY, dir_fd=fd)
            os.close(fd)
            fd = inner
        os.close(fd)
        self.assertTrue(tool.discard(work, tool.folder_id(work)), (self.tmp / "log").read_text()
                        if (self.tmp / "log").exists() else "")
        self.assertFalse(work.exists())

    def test_34_clean_up_that_fails_does_not_decide_the_result(self):
        self.ready()
        self.cache().mkdir(parents=True)
        self.wrap_restic(after=f'case " $* " in *" restore "*) /usr/bin/chmod 555 "{self.cache()}";; esac')
        rc, v, p = self.run_tool("verify")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(v["ok"] and self.state()["last_verify"]["ok"])
        self.assertIn("could not remove", (self.home / ".cache/nyxus/restic-backup.log").read_text())

    def test_35_a_restore_that_fails_leaves_no_copies(self):
        self.ready()
        self.wrap_restic(after='case " $* " in *" restore "*) echo "Fatal: connection lost" >&2; rc=1;; esac')
        rc, v, p = self.run_tool("verify")
        self.assertEqual(rc, 1, p.stdout + p.stderr)
        self.assertIn("Lost the connection", v["message"])
        self.assertEqual(list(self.cache().iterdir()), [])

    def test_48_a_sample_that_is_no_number_of_files(self):
        self.setup_repo()
        for n in ("0", "-1"):
            rc, out, p = self.run_tool("verify", "--sample", n)
            self.assertEqual(rc, 2, p.stderr)
            self.assertIn("1 or more", out["message"])

    def test_49_names_do_not_decide_what_went_wrong(self):
        tool = self.load_tool()

        def said(text, rc=1, repo="/mnt/ssh connection/eof"):
            return tool.plain_restic_error(subprocess.CompletedProcess([], rc, "", text), repo)
        lock = ("unable to create lock in backend: repository is already locked by PID 7 on sshbox by geoff (UID 1, GID 1)\n"
                "lock was created at 2026-12-23 04:08:33 (1.5s ago)")
        self.assertEqual(said(lock), tool.BUSY)
        self.assertEqual(said('{"message_type":"exit_error","code":11,"message":%s}' % json.dumps(lock), 11), tool.BUSY)
        # the place, the home folder and a file's own name are not restic's words
        self.assertEqual(said("Save: write /mnt/ssh connection/eof/data/ab: input/output error"), tool.DRIVE_GONE)
        item = "/x/wrong password, ssh command exited, eof.txt"
        self.assertEqual(said(json.dumps({"message_type": "error", "item": item, "error": {
            "message": f"open {item}: permission denied"}}) + "\nFatal: write: no space left on device"), tool.DRIVE_FULL)
        self.assertEqual(said("Fatal: geoff's sshd_config is odd"), "restic: Fatal: geoff's sshd_config is odd")
        # what a lost machine really says
        for text in ("Fatal: unable to open repository: unable to start the sftp session, error: EOF",
                     "subprocess ssh: ssh: connect to host box port 22: Connection refused", "ssh command exited: exit status 255",
                     "Fatal: connection lost", "client_loop: send disconnect: Broken pipe", "Load(<index/1>): unexpected EOF"):
            self.assertEqual(said(text, repo="sftp:me@box:/r"), tool.LOST, text)
        self.assertEqual(said("Fatal: wrong password or no key found", 12), tool.WRONG_PASSWORD)

    # ── names ──
    def test_43_a_backup_place_with_any_name(self):
        keyring = (self.stub / "secret-tool").read_text()
        for name in ("Joe's Drive", "a\"b 'c' $HOME `x` \\", "sp  ace [x]"):
            with self.subTest(name):
                self.repo = str(self.drive / name / "r")
                (self.drive / name).mkdir()
                (self.tmp / "want").write_text(self.repo)
                # like the real one, it knows the password only for exactly this place
                (self.stub / "secret-tool").write_text(keyring.replace(
                    "  lookup) ", f'  lookup) [ $# = 5 ] && [ "$5" = "$(/usr/bin/cat "{self.tmp}/want")" ] || exit 1; '))
                (self.log / "keyring.secret").unlink(missing_ok=True)
                self.setup_repo()
                rc, out, p = self.run_tool("run")
                self.assertEqual(rc, 0, p.stdout + p.stderr)
                # the command on the recovery note works in a shell as it stands
                text = self.run_tool("note")[1]["text"]
                cmd = re.search(r"restic -r (.*) snapshots  ", text).group(1)
                said = subprocess.run(["/bin/sh", "-c", f"printf %s {cmd}"], capture_output=True, text=True).stdout
                self.assertEqual(said, self.repo)

    def test_44_names_that_are_easily_lost(self):
        docs = os.fsencode(str(self.home / "Documents"))
        nel = "nel\u0085x"
        (self.home / "Documents" / nel).write_text("n")
        for n, inside in ((b"caf\xe9", b"mine"), (b"other", b"not mine")):
            os.mkdir(docs + b"/" + n)
            with open(docs + b"/" + n + b"/" + inside, "wb") as fh:
                fh.write(b"x")
        self.ready()
        ls = self.run_tool("ls", "latest", str(self.home / "Documents"))[1]
        names = [e["name"] for e in ls["entries"]]
        self.assertIn(nel, names)
        # a folder whose name is not valid text, asked for by the name `ls` shows
        shown = next(e["path"] for e in ls["entries"] if "\ufffd" in e["name"])
        rc, ls, p = self.run_tool("ls", "latest", shown)
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertEqual([e["name"] for e in ls["entries"]], ["mine"])
        # restoring into such a folder answers
        dest = os.fsencode(str(self.tmp)) + b"/to\xff"
        os.mkdir(dest)
        rc, out, p = self.run_tool("restore", "latest", str(self.home / "Documents" / "letter.txt"),
                                   "--to", os.fsdecode(dest))
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(out["ok"] and os.listdir(dest))
        # the restore test counts it, and a file that could not be read is named
        rc, v, p = self.run_tool("verify", "--path", str(self.home / "Documents"), "--sample", "500")
        self.assertEqual((rc, v["match"], v["untestable_names"]), (0, 3, 1), p.stdout)
        (self.home / "Documents" / nel).chmod(0)
        rc, out, p = self.run_tool("run")
        self.assertEqual(out["unreadable_items"], [str(self.home / "Documents" / nel)], p.stdout)


if __name__ == "__main__":
    unittest.main()
