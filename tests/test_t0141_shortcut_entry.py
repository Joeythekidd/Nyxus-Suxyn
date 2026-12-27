#!/usr/bin/env python3
"""T-0141, PRP-0336: a desktop shortcut is one clean entry whatever name, command or icon it is made from, and its Exec= is
read as the desktop entry format says.

A line break in a name or a command added lines to the entry (another Exec=, for one). "%%" stayed two percent signs, and
"%%f" lost its "%f", so a correct entry opened the wrong name. An entry GLib refuses was read with its escapes left in.

A name too long for a file name, a name or command that is no UTF-8 and a full disk ended in a traceback, the last three
with an empty shortcut on the Desktop; a link of the shortcut's name that led nowhere was written through.

write_desktop_shortcut and _exec_argv as they stand in nyxus_desktop.py, on a throwaway folder; nothing is started.
Run: python3 -B tests/test_t0141_shortcut_entry.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import ast, logging, os, pathlib, shlex, subprocess, tempfile, time, types, typing, unittest
from gi.repository import GLib

TREE = pathlib.Path(os.environ.get("T141_TREE") or pathlib.Path(__file__).resolve().parent.parent)


def code(folder):
    tree = ast.parse((TREE / "opt/nyxus/desktop/nyxus_desktop.py").read_text())
    want = [n for n in ast.walk(tree) if isinstance(n, ast.FunctionDef) and n.name in ("write_desktop_shortcut", "_exec_argv")]
    log = logging.getLogger("t0141")
    log.setLevel(100)
    no_gio = types.SimpleNamespace(run=lambda *a, **k: None, DEVNULL=None)        # "gio set trusted" goes to the session: not from a test
    ns = {"DESKTOP_DIR": folder, "GLib": GLib, "shlex": shlex, "subprocess": no_gio, "log": log, "Optional": typing.Optional}
    exec(compile(ast.Module(body=want, type_ignores=[]), "nyxus_desktop", "exec"), ns)
    return ns["write_desktop_shortcut"], ns["_exec_argv"]


class Entry(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(prefix="t141-")
        self.addCleanup(t.cleanup)
        self.dir = pathlib.Path(t.name)
        self.write, self._argv = code(self.dir)

    def argv(self, path, info=None):
        return self._argv(types.SimpleNamespace(path=pathlib.Path(path), app_info=info))

    def make(self, *a):
        ok, where = self.write(*a)
        self.assertTrue(ok, where)
        raw = pathlib.Path(where).read_text()
        kf = GLib.KeyFile()
        kf.load_from_file(where, GLib.KeyFileFlags.NONE)
        return where, raw, {k: kf.get_string("Desktop Entry", k) for k in kf.get_keys("Desktop Entry")[0]}

    def test_nothing_adds_a_line(self):
        for name, line, icon in (("a\nExec=touch RAN", "xdg-open /x", "folder"), ("a", "xdg-open /x\nTerminal=true\n[Desktop Action x]", "folder"),
                                 ("a", "xdg-open /x", "folder\nExec=touch RAN"), ("a\r\nb", "xdg-open /x\r\nExec=y", "f\r\n")):
            with self.subTest((name, line, icon)):
                _w, raw, got = self.make(line, name, icon)
                self.assertEqual(len(raw.splitlines()), 7, raw)
                self.assertEqual(sorted(got), ["Exec", "Icon", "Name", "StartupNotify", "Terminal", "Type"])
                self.assertEqual((raw.count("\nExec="), got["Terminal"]), (1, "false"))
                self.assertTrue(got["Exec"].startswith("xdg-open /x"))

    def test_a_name_is_read_back_as_it_was(self):
        for name in ("back\\slash", "new\\name", "end\\", "naïve ☂", "50% off; $(x)"):
            with self.subTest(name):
                self.assertEqual(self.make("true", name, "")[2]["Name"], name)

    def test_the_command_comes_back_as_it_was_meant(self):
        for line, want in (("firefox", ["firefox"]), ('sh -c "echo hi; true"', ["sh", "-c", "echo hi; true"]),
                           ('xdg-open "/a/\\\\$HOME \\\\\\\\ b"', ["xdg-open", "/a/$HOME \\ b"]),       # as Tasks.openEntry writes it
                           ('sh -c "echo \\$HOME"', ["sh", "-c", "echo $HOME"]),                       # a plain shell line
                           ('xdg-open "/a/tab\\there"', ["xdg-open", "/a/tab\there"]), ('xdg-open "/a/line\nbreak"', ["xdg-open", "/a/line\nbreak"])):
            with self.subTest(line):
                self.assertEqual(self.argv(self.make(line, "x", "")[0]), want)

    def test_a_name_too_long_for_a_file(self):
        for name in ("a" * 300, "☂" * 200, "雨" * 90, "é" * 5000, "x" * 254):
            with self.subTest(name[:3]):
                made = [self.make("true", name, "") for _ in range(3)]
                self.assertEqual([m[2]["Name"] for m in made], [name] * 3, "the entry has the whole name")
                files = [pathlib.Path(m[0]).name for m in made]
                self.assertEqual(len(set(files)), 3)
                for f in files:
                    self.assertLessEqual(len(os.fsencode(f)), 255)
                    self.assertTrue(f.endswith(".desktop"))
                    f.encode("utf-8")

    def test_bytes_that_are_no_text(self):
        bad = os.fsdecode(b"caf\xe9 \xff")
        _w, raw, got = self.make("true", bad, "")
        self.assertEqual(got["Name"], "caf\ufffd \ufffd")
        self.assertEqual(self.make("true", "x", "/a/" + bad)[2]["Icon"], "application-x-executable")
        self.make("true", "\ud800 half", "")
        before = sorted(self.dir.iterdir())
        for line in ("xdg-open /a/" + bad, "xdg-open /a\0b"):
            ok, why = self.write(line, "x", "")
            self.assertFalse(ok)
            self.assertIn("command", why)
            why.encode("utf-8")
        self.assertEqual(sorted(self.dir.iterdir()), before, "nothing was made, no empty shortcut either")

    def test_a_link_is_never_written_through(self):
        out = pathlib.Path(tempfile.mkdtemp(dir=self.dir))
        there = out / "there.txt"
        there.write_text("mine")
        for name, to in (("gone", out / "gone.txt"), ("there", there), ("loop", self.dir / "loop.desktop"), ("up", self.dir / "nowhere/x")):
            with self.subTest(name):
                link = self.dir / (name + ".desktop")
                link.symlink_to(to)
                where = self.make("true", name, "")[0]
                self.assertEqual(pathlib.Path(where).name, name + "-2.desktop")
                self.assertEqual(os.readlink(link), str(to), "the link is as it was")
        self.assertEqual([p.name for p in out.iterdir()], ["there.txt"])
        self.assertEqual(there.read_text(), "mine")

    def test_a_write_that_fails_leaves_nothing(self):
        import resource, signal
        old, was = resource.getrlimit(resource.RLIMIT_FSIZE), signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
        try:
            resource.setrlimit(resource.RLIMIT_FSIZE, (20, old[1]))         # the file stops at 20 bytes, as on a full disk
            ok, why = self.write("true", "x", "")
        finally:
            resource.setrlimit(resource.RLIMIT_FSIZE, old)
            signal.signal(signal.SIGXFSZ, was)
        self.assertEqual((ok, list(self.dir.iterdir())), (False, []), why)
        blocked = self.dir / "Desktop"
        blocked.symlink_to(self.dir / "not there")
        ok, why = code(blocked)[0]("true", "x", "")
        self.assertFalse(ok, "a Desktop folder that is a link to nowhere")
        self.assertEqual(list(self.dir.iterdir()), [blocked])

    def test_the_program_itself(self):
        """The real command line: one plain sentence and a notification, never a traceback."""
        home, stubs = self.dir / "h", self.dir / "bin"
        (home / "Desktop").mkdir(parents=True)
        stubs.mkdir()
        for n in ("notify-send", "gio", "swaybg"):
            (stubs / n).write_text('#!/bin/sh\necho "%s $*" >> "%s/calls"\n' % (n, self.dir))
            (stubs / n).chmod(0o755)
        env = {"HOME": str(home), "PATH": "%s:/usr/bin" % stubs, "XDG_RUNTIME_DIR": str(self.dir), "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"}

        def run(*a):
            return subprocess.run([b"python3", os.fsencode(TREE / "opt/nyxus/desktop/nyxus_desktop.py"), b"--add-shortcut", *map(os.fsencode, a)], env=env, capture_output=True, timeout=60)
        r = run("true", "n" * 400, "")
        if b"unavailable" in r.stderr:
            self.skipTest("needs GTK 4 and its layer shell")
        self.assertEqual((r.returncode, len(list((home / "Desktop").iterdir()))), (0, 1), r.stderr[-400:])
        r = run(b"xdg-open /a/caf\xe9", b"caf\xe9", "")
        self.assertEqual((r.returncode, len(list((home / "Desktop").iterdir()))), (1, 1), r.stderr[-400:])
        self.assertNotIn(b"Traceback", r.stderr)
        for _ in range(50):
            if "notify-send" in (self.dir / "calls").read_text():
                break
            time.sleep(0.1)
        self.assertIn("No shortcut was made", (self.dir / "calls").read_text())

    def test_field_codes(self):
        info = lambda s: types.SimpleNamespace(get_commandline=lambda: s)     # noqa: E731  (what GLib hands over)
        for line, want in (("app %U", ["app"]), ("app --open=%f -x", ["app", "--open=", "-x"]), ("xdg-open /a/100%%.txt", ["xdg-open", "/a/100%.txt"]),
                           ("xdg-open '/a/100%%free %%U'", ["xdg-open", "/a/100%free %U"]), ("xdg-open file:///a/100%25%20x", ["xdg-open", "file:///a/100%25%20x"]),
                           ('app "" %i %c %k', ["app", ""]), ("%U", None), ("", None)):
            with self.subTest(line):
                f = self.dir / "e.desktop"
                f.write_text("[Desktop Entry]\nType=Application\nName=x\nExec=%s\n" % line)
                self.assertEqual(self.argv(f), want)
                if line:
                    self.assertEqual(self.argv(f, info(line)), want)

    def test_only_the_entry_s_own_exec(self):
        f = self.dir / "e.desktop"
        f.write_text("[Desktop Entry]\nType=Application\nName=x\nExec=right one\n[Desktop Action new]\nExec=wrong\n")
        self.assertEqual(self.argv(f), ["right", "one"])
        f.write_text("[Desktop Action new]\nExec=wrong\n[Desktop Entry]\nExec=right\n")
        self.assertEqual(self.argv(f), ["right"])
        f.write_text("[Desktop Action new]\nExec=wrong\n[Desktop Entry]\nName=x\n")
        self.assertIsNone(self.argv(f))
        f.write_text("[Desktop Entry]\nExec=sh -c \"echo \\$HOME\"\n")
        self.assertEqual(self.argv(f), ["sh", "-c", "echo $HOME"], "an escape that is none, as it is written")
        f.write_bytes(b"[Desktop Entry]\nName=\xff\njunk\nExec=still starts\n")
        self.assertEqual(self.argv(f), ["still", "starts"], "a damaged entry that started before still does")
        f.write_text("not an entry")
        self.assertIsNone(self.argv(f))
        self.assertIsNone(self.argv(self.dir / "gone.desktop"))


if __name__ == "__main__":
    unittest.main(warnings="ignore")
