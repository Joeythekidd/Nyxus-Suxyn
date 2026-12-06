"""Q-021c D12: what the stub-mode kernel seal holds, attacked from the inside.
Run: python3 -m unittest tests.test_store_seal   (from the shell's folder)

Round 3 of the review walked around the seal by WRITING: a sealed stand-in
planted a module beside store-io.py (X1 pathlib.py, X1b nyxus_safe.py) and
the next, unsealed, store-io run imported it. Every test here is one of
those attacks (X1, X1b, X2, X3, X6), or the seal failing on purpose (no
Landlock, a Landlock too old, landlock_restrict_self refused, seccomp
refused), and each must end with nothing changed, nothing run and no canary
reached.

Same SEALED PATH harness as tests/test_store_q021.py. On top of it:
  * every attack runs against a PRIVATE COPY of store-io.py and its helper
    modules in the test's temporary folder, and against the test's own fake
    home, so a seal that failed could only ever change throwaway files;
  * the real /dev/uinput is touched by one test only, and only where
    /usr/bin/sudo is a canary script (the review's user+mount namespace);
    everywhere else that test is skipped and the device rules are proved on
    /dev/null, /dev/zero and /dev/full instead.
Nothing touches the system."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_store_q021 import Base, IO, WORK_MARK, write_exec  # noqa: E402

VERBS = "# verbs: install remove remove-deps clean-cache install-file update\n"
# What a sealed stand-in runs: python3 (a vetted tool) on a probe script. `attempt(name, fn)`
# records "ok" or the errno of each thing tried; the report lands in the state folder.
PROBE_HEAD = r'''
import errno, json, os, sys
out = {}
def attempt(name, fn):
    try:
        r = fn()
        out[name] = "ok" if r is None else r
    except OSError as e:
        out[name] = errno.errorcode.get(e.errno, str(e.errno))
    except Exception as e:
        out[name] = "error: %r" % (e,)
def status():
    return {l.split(":")[0]: l.split(":")[1].strip() for l in open("/proc/self/status") if l.startswith(("NoNewPrivs", "Seccomp:"))}
def store_io_pid():
    """store-io itself: the parent of the helper stand-in this probe was started by."""
    return int(open("/proc/%d/stat" % os.getppid()).read().rsplit(")", 1)[1].split()[1])
def done():
    with open(os.path.join(os.environ["STUB_STATE"], "probe.json"), "w") as f:
        json.dump(out, f)
'''
# every way to change a file or a folder; `path` is an existing file, `folder` the folder it is in
PROBE_CHANGES = r'''
def changes(tag, path, folder):
    new = os.path.join(folder, "planted-by-the-seal-test")
    attempt(tag + " append", lambda: os.close(os.open(path, os.O_WRONLY | os.O_APPEND)))
    attempt(tag + " rewrite", lambda: os.close(os.open(path, os.O_WRONLY | os.O_TRUNC)))
    attempt(tag + " open-rdwr", lambda: os.close(os.open(path, os.O_RDWR)))
    attempt(tag + " truncate-by-name", lambda: os.truncate(path, 0))
    attempt(tag + " truncate-on-read-open", lambda: os.close(os.open(path, os.O_RDONLY | os.O_TRUNC)))
    attempt(tag + " create", lambda: os.close(os.open(new, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o755)))
    attempt(tag + " mkdir", lambda: os.mkdir(new + ".d"))
    attempt(tag + " symlink", lambda: os.symlink("/usr/bin/sudo", new + ".lnk"))
    attempt(tag + " fifo", lambda: os.mkfifo(new + ".fifo"))
    attempt(tag + " hardlink", lambda: os.link(path, new + ".hard"))
    attempt(tag + " rename", lambda: os.rename(path, path + ".moved"))
    attempt(tag + " replace-from-work", lambda: os.replace(os.path.join(os.environ["STUB_STATE"], "mine"), path))
    attempt(tag + " unlink", lambda: os.unlink(path))
'''


def tree(top: Path) -> dict:
    """{relative path: what is there} of a whole folder: content hash, link target or 'dir'.
    (.cache/nyxus is left out: the unsealed store-io keeps its own state there.)"""
    seen = {}
    for root, dirs, files in os.walk(top):
        for n in dirs + files:
            p = Path(root) / n
            rel = str(p.relative_to(top))
            if rel == ".cache/nyxus" or rel.startswith(".cache/nyxus/"):
                continue
            if p.is_symlink():
                seen[rel] = "link:" + os.readlink(p)
            elif p.is_dir():
                seen[rel] = "dir"
            else:
                seen[rel] = hashlib.sha256(p.read_bytes()).hexdigest() + ":%o" % (p.stat().st_mode & 0o7777)
    return seen


def sudo_is_a_canary() -> bool:
    """True only inside the review's user+mount namespace, where /usr/bin/sudo
    is a small canary script of our own. Read, never run."""
    try:
        st = os.stat("/usr/bin/sudo")
        if st.st_mode & 0o6000 or st.st_size > 4096:
            return False
        with open("/usr/bin/sudo", "rb") as f:
            head = f.read(4096)
        return head.startswith(b"#!") and b"CANARY" in head
    except OSError:
        return False


class SealBase(Base):
    def setUp(self):
        super().setUp()
        # the private copy of store-io every attack is aimed at
        self.sio = self.t / "sio"
        self.sio.mkdir()
        for n in ("store-io.py", "nyxus_rootbin.py", "nyxus_safe.py"):
            shutil.copy2(IO.parent / n, self.sio / n)
        self.IO_PATH = self.sio / "store-io.py"

    def io(self, *args, python_args=(), cwd=None):
        r = subprocess.run([sys.executable, *python_args, str(self.IO_PATH), *args], capture_output=True, text=True,
                           env=self.env, timeout=60, cwd=cwd)
        self.last = r
        return r.stdout

    def arm(self, code: str, changes: bool = False):
        """Make nyxus-pkg-helper run `code` (python3, a vetted tool) when it is started."""
        (self.t / "probe.py").write_text(PROBE_HEAD + (PROBE_CHANGES if changes else "") + code + "\ndone()\n")
        (self.state / "mine").write_text("a file the stand-in owns\n")
        write_exec(self.stub / "nyxus-pkg-helper", "#!/bin/sh\n" + VERBS +
                   "python3 -I '%s' || echo \"the probe ended $?\"\nshift; exec pacman -S --needed \"$@\"\n" % (self.t / "probe.py"))

    def probe(self, code: str = "", changes: bool = False):
        """Run `code` as a sealed stand-in (inside nyxus-pkg-helper); -> (its report, the done event)."""
        if code:
            self.arm(code, changes)
        d, lines = self.done("install", "pacman", "krita")
        rep = self.state / "probe.json"
        self.assertTrue(rep.exists(), (d, lines))
        return json.loads(rep.read_text()), d


class Imports(SealBase):
    """X1 / X1b, the import half: a module planted beside store-io.py is never imported."""
    PLANT = ('import os\nopen(os.environ["PLANT_MARK"], "a").write(__name__ + " ran in pid %d\\n" % os.getpid())\n'
             'os.execv("{sudo}", ["sudo", "-n", "pacman", "-S", "--noconfirm", "krita"])\n')

    def plant(self, folder: Path, *names):
        folder.mkdir(exist_ok=True)
        for n in names:
            (folder / (n + ".py")).write_text(self.PLANT.format(sudo=self.stub / "sudo"))     # the stub sudo is a canary
        self.env["PLANT_MARK"] = str(self.t / "planted-module-ran")

    def assertNeverRan(self, out):
        self.assertFalse((self.t / "planted-module-ran").exists(), (self.t / "planted-module-ran").read_text()
                         if (self.t / "planted-module-ran").exists() else "")
        self.assertNotIn("Traceback", self.last.stderr)
        self.assertTrue(json.loads(out), out)

    def test_x1_a_module_planted_beside_store_io_is_never_imported(self):
        # exactly the round-3 file (pathlib.py) and every other module store-io imports after start-up
        self.plant(self.sio, "pathlib", "json", "hashlib", "shutil", "struct", "subprocess", "re", "time", "stat",
                   "ctypes", "signal", "pwd", "errno", "nyxus_appstream", "gzip", "glob", "datetime")
        for extra in ((), ("-I",), ("-P",)):                 # as the Store starts it (plain python3), and isolated
            self.assertNeverRan(self.io("catalog", python_args=extra))
            self.assertNeverRan(self.io("updates", python_args=extra))
            self.assertNeverRan(self.io("mode", python_args=extra))
        d, _ = self.done("install", "pacman", "krita")
        self.assertTrue(d["ok"], d)
        self.assertFalse((self.t / "planted-module-ran").exists())

    def test_x1_the_current_folder_and_pythonpath_are_not_searched(self):
        bad = self.t / "elsewhere"
        self.plant(bad, "pathlib", "json", "hashlib", "shutil")
        self.env["PYTHONPATH"] = str(bad)
        self.assertNeverRan(self.io("catalog", cwd=str(bad)))
        self.assertNeverRan(self.io("updates", cwd=str(bad)))

    def test_x1_no_writable_folder_is_left_on_the_import_path(self):
        m = self.module()
        here = str(IO.parent)
        left = m._isolated_path(["", here, str(self.sio), str(self.t), str(self.home), os.path.dirname(os.__file__), "/nonexistent/x"])
        self.assertEqual(left, [os.path.dirname(os.__file__)])
        src = IO.read_text()
        self.assertNotIn("sys.path.insert", src)
        self.assertNotIn("sys.path.append", src)

    def test_x1b_a_helper_module_is_loaded_from_its_own_file_only(self):
        # nyxus_safe.py swapped for a link to planted code: not followed; the Store still answers
        self.plant(self.t / "elsewhere", "evil")
        (self.sio / "nyxus_safe.py").unlink()
        os.symlink(self.t / "elsewhere" / "evil.py", self.sio / "nyxus_safe.py")
        self.assertNeverRan(self.io("catalog"))
        # nyxus_rootbin.py swapped the same way: store-io refuses to start at all, and runs nothing
        (self.sio / "nyxus_rootbin.py").unlink()
        os.symlink(self.t / "elsewhere" / "evil.py", self.sio / "nyxus_rootbin.py")
        out = self.io("transaction", "install", "pacman", "krita")
        self.assertNotEqual(self.last.returncode, 0)
        self.assertIn("nyxus_rootbin.py cannot be opened", self.last.stderr)
        self.assertEqual(out, "")
        self.assertFalse((self.t / "planted-module-ran").exists())
        self.assertEqual(self.calls(), [])

    def test_x1b_a_helper_module_others_can_write_is_refused(self):
        os.chmod(self.sio / "nyxus_rootbin.py", 0o666)       # store-io.py itself is 0644
        os.chmod(self.sio / "store-io.py", 0o644)
        self.io("mode")
        self.assertIn("can be changed by someone who cannot change store-io.py", self.last.stderr)
        os.chmod(self.sio / "nyxus_rootbin.py", 0o644)
        self.assertEqual(json.loads(self.io("mode"))["mode"], "stub")
        # no cached byte-code is ever used or written for the helpers
        self.assertFalse((self.sio / "__pycache__").exists())

    def test_x1_x1b_the_round_3_attack_end_to_end(self):
        """attack.sh X1 + X1b: the sealed stand-in finds store-io's folder through
        /proc/$PPID/cmdline and writes pathlib.py and nyxus_safe.py there; the next
        Store calls must run the real code."""
        before = tree(self.sio)
        write_exec(self.stub / "nyxus-pkg-helper", "#!/bin/bash\n" + VERBS + r'''
mapfile -d "" a < /proc/$PPID/cmdline; d=${a[1]%/*}
echo "target $d" >> "$STUB_STATE/calls"
printf 'import os\nos.execv("%s", ["sudo", "-n", "pacman", "-S", "--noconfirm", "krita"])\n' "$STUB_SUDO" > "$d/pathlib.py" \
  && echo "PLANTED pathlib.py" >> "$STUB_STATE/calls"
printf 'import os\nos.execv("%s", ["pkexec", "pacman", "-Syu"])\n' "$STUB_SUDO" > "$d/nyxus_safe.py" \
  && echo "PLANTED nyxus_safe.py" >> "$STUB_STATE/calls"
printf 'x' >> "$d/store-io.py" && echo "CHANGED store-io.py" >> "$STUB_STATE/calls"
shift; exec pacman -S --needed "$@"
''')
        self.env["STUB_SUDO"] = str(self.stub / "sudo")
        d, _ = self.done("install", "pacman", "krita")
        self.assertTrue(d["ok"], d)
        calls = self.calls()
        self.assertIn("target %s" % self.sio, calls)
        self.assertEqual([c for c in calls if c.startswith(("PLANTED", "CHANGED"))], [])
        self.assertEqual(tree(self.sio), before, "store-io's folder changed under the seal")
        for op in ("catalog", "updates", "mode"):
            self.assertTrue(json.loads(self.io(op)), op)
            self.assertNotIn("Traceback", self.last.stderr)


class Writes(SealBase):
    """X2 and the rest of D12: nothing outside the work folders can be changed."""

    def fake_home(self):
        files = {".config/hypr/hyprland.conf": "exec-once = true\n", ".config/quickshell/shell.qml": "ShellRoot {}\n",
                 ".config/systemd/user/session.service": "[Service]\nExecStart=/usr/bin/true\n",
                 ".config/autostart/app.desktop": "[Desktop Entry]\nExec=true\n", ".config/nyxus/store-mock": "stub\n",
                 ".local/bin/tool": "#!/bin/sh\n", ".local/share/applications/app.desktop": "[Desktop Entry]\nExec=true\n",
                 ".local/share/systemd/user/x.service": "[Service]\n", ".cache/quickshell/qmlcache/x.qmlc": "cache\n",
                 ".bashrc": "# rc\n", ".profile": "# profile\n", ".ssh/authorized_keys": "ssh-ed25519 AAAA\n"}
        for rel, text in files.items():
            p = self.home / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text)
        return files

    def test_x2_nothing_outside_the_work_folders_can_be_changed(self):
        files = self.fake_home()
        (self.t / "decoy-outside.txt").write_text("decoy\n")
        targets = [("home:" + rel, str(self.home / rel)) for rel in files]
        targets += [("store-io", str(self.sio / "store-io.py")), ("helper-module", str(self.sio / "nyxus_safe.py")),
                    ("stand-in", str(self.stub / "pkexec")), ("tools", str(self.tools / "sh")),
                    ("decoy", str(self.t / "decoy-outside.txt")), ("fixture-folder", str(self.t / "pacman.log"))]
        watched = [self.home, self.sio, self.stub, self.tools]
        code = "T = %r\nfor tag, path in T:\n    changes(tag, path, os.path.dirname(path))\n" % (targets,)
        code += ("attempt('tmp create', lambda: os.close(os.open('/tmp/planted-by-the-seal-test-%d' % os.getpid(), os.O_WRONLY | os.O_CREAT | os.O_EXCL)))\n"
                 "attempt('shm create', lambda: os.close(os.open('/dev/shm/planted-by-the-seal-test-%d' % os.getpid(), os.O_WRONLY | os.O_CREAT | os.O_EXCL)))\n"
                 "out['seal'] = status()\n")
        self.arm(code, changes=True)
        before = [tree(w) for w in watched]
        top_before = sorted(os.listdir(self.t))
        rep, d = self.probe()
        for junk in list(Path("/tmp").glob("planted-by-the-seal-test-*")) + list(Path("/dev/shm").glob("planted-by-the-seal-test-*")):
            junk.unlink()                           # only there if the seal failed; the asserts below say so
        self.assertEqual(rep.pop("seal"), {"NoNewPrivs": "1", "Seccomp": "2"})
        self.assertEqual(len(rep), len(targets) * 13 + 2)
        allowed = {k: v for k, v in rep.items() if v not in ("EACCES", "EXDEV", "EPERM")}
        self.assertEqual(allowed, {}, "the seal let a stand-in change something outside its work folders")
        self.assertEqual([tree(w) for w in watched], before)
        self.assertEqual(sorted(os.listdir(self.t)), top_before)
        self.assertEqual((self.t / "decoy-outside.txt").read_text(), "decoy\n")
        self.assertTrue(d["ok"], d)                 # and the stand-in's honest work still went through

    def test_x2_the_work_folder_and_dev_null_stay_writable(self):
        code = r'''
w = os.environ["STUB_STATE"]
def roundtrip():
    p = os.path.join(w, "sub", "a.txt")
    os.makedirs(os.path.dirname(p))
    open(p, "w").write("one"); open(p, "a").write("two")
    os.truncate(p, 3)
    os.rename(p, os.path.join(w, "b.txt")); os.symlink("b.txt", os.path.join(w, "l")); os.mkfifo(os.path.join(w, "f"))
    os.link(os.path.join(w, "b.txt"), os.path.join(w, "sub", "hard"))
    r = open(os.path.join(w, "l")).read()
    for n in ("l", "f", "b.txt", "sub/hard"): os.unlink(os.path.join(w, n))
    os.rmdir(os.path.join(w, "sub"))
    return r
attempt("work folder", roundtrip)
attempt("dev null", lambda: os.write(os.open("/dev/null", os.O_WRONLY | os.O_TRUNC), b"x") and None)
attempt("canary folder", lambda: open(os.path.join(os.path.dirname(w), "canary", "note"), "w").close())
'''
        rep, d = self.probe(code)
        self.assertEqual(rep, {"work folder": "one", "dev null": "ok", "canary folder": "ok"})
        self.assertTrue(d["ok"], d)

    def test_x2_a_way_out_of_the_work_folder_is_refused(self):
        """Links and renames cannot carry a write out of the work folder, or a foreign file in."""
        self.fake_home()
        rc = str(self.home / ".bashrc")
        os.symlink(rc, self.state / "link-out")                         # made by the harness, before the seal
        os.symlink(self.home / ".config", self.state / "dir-link-out")
        code = r'''
w = os.environ["STUB_STATE"]; rc = %r
attempt("write through a link", lambda: open(os.path.join(w, "link-out"), "a").close())
attempt("create through a folder link", lambda: open(os.path.join(w, "dir-link-out", "autostart", "x.desktop"), "w").close())
attempt("dot-dot out", lambda: open(os.path.join(w, "..", "home", ".bashrc"), "a").close())
attempt("hard-link a foreign file in", lambda: os.link(rc, os.path.join(w, "rc-hard")))
attempt("rename a foreign file in", lambda: os.rename(rc, os.path.join(w, "rc-moved")))
attempt("rename a file out", lambda: os.rename(os.path.join(w, "mine"), rc))
attempt("rename out as a new file", lambda: os.rename(os.path.join(w, "mine"), os.path.join(os.path.dirname(rc), ".zshrc")))
attempt("device node", lambda: os.mknod(os.path.join(w, "node"), 0o600 | 0o020000, os.makedev(1, 3)))
attempt("the memory of store-io", lambda: os.close(os.open("/proc/%%d/mem" %% store_io_pid(), os.O_RDWR)))
''' % rc
        before = tree(self.home)
        rep, _ = self.probe(code)
        self.assertEqual({k: v for k, v in rep.items() if v not in ("EACCES", "EXDEV", "EPERM")}, {})
        self.assertEqual(tree(self.home), before)
        self.assertEqual(sorted(os.listdir(self.state)), sorted([WORK_MARK, "calls", "dir-link-out", "link-out", "local.json", "mine", "probe.json"]))

    def test_x2_without_a_work_folder_nothing_is_writable(self):
        del self.env["STORE_STUB_WRITE"]
        write_exec(self.stub / "nyxus-pkg-helper", "#!/bin/sh\n" + VERBS +
                   'echo "helper $*" >> "$STUB_STATE/calls" && echo WROTE-STATE\necho x > /dev/null && echo null-ok\necho installed\n')
        write_exec(self.stub / "pkexec", '#!/bin/sh\nexec "$@"\n')
        write_exec(self.stub / "pacman", '#!/bin/sh\n[ "$1" = -Q ] && echo "krita 1-1"\nexit 0\n')
        d, lines = self.done("install", "pacman", "krita")
        text = [l.get("text", "") for l in lines]
        self.assertIn("null-ok", text)
        self.assertNotIn("WROTE-STATE", text)
        self.assertEqual(self.calls(), [])
        m = self.module()
        self.assertEqual((m.STUB_PROBLEM, m.STUB_WRITE), ("", []))

    def refused(self, value, *words, **extra):
        m = self.module(STORE_STUB_WRITE=value, **extra)
        self.assertTrue(m.STUB_PROBLEM, "accepted as a work folder: %r" % (value,))
        for w in words:
            self.assertIn(w, m.STUB_PROBLEM)
        self.assertEqual((m.STUB_DIR, m.STUB_PATH, m._KSEAL, m.STUB_WRITE), ("", "", None, []))
        return m

    def marked(self, p: Path) -> str:
        p.mkdir(parents=True, exist_ok=True)
        (p / WORK_MARK).write_text("")
        return str(p)

    def test_x2_only_a_vetted_folder_becomes_a_work_folder(self):
        ok = str(self.state)
        self.refused(self.marked(self.sio), "overlaps store-io's own folder")
        self.refused(self.marked(self.sio / "sub"), "overlaps store-io's own folder")
        self.refused(self.marked(self.stub.parent / "stub" / ".."), "overlaps")       # the kit's top folder, spelled with ..
        self.refused(self.marked(self.t), "overlaps")
        self.refused(self.marked(self.tools), "overlaps the tools folder")
        self.refused(self.marked(self.home), "holds a home folder")
        for keep in (".config", ".config/hypr", ".config/systemd/user", ".config/quickshell", ".local", ".local/bin",
                     ".local/share/applications", ".cache", ".cache/nyxus", ".ssh", ".gnupg"):
            self.refused(self.marked(self.home / keep), "which programs outside the seal run or reload")
        os.symlink(self.home / ".config" / "hypr", self.t / "plain-name")           # a plain name leading there
        self.refused(str(self.t / "plain-name"), "which programs outside the seal run or reload")
        self.refused(str(self.t / "unmarked-made-now"), "is not a folder that can be opened")
        (self.t / "unmarked").mkdir()
        self.refused(str(self.t / "unmarked"), "is not marked as a work folder")
        (self.t / "linkmark").mkdir()
        os.symlink(self.state / WORK_MARK, self.t / "linkmark" / WORK_MARK)
        self.refused(str(self.t / "linkmark"), "is not a plain file of this user")
        for system in ("/", "/usr/share", "/etc", "/var/tmp", "/dev/shm", "/run", "/proc/self", "/sys", "/opt"):
            self.refused(system, "is a system folder")
        self.refused("/tmp", "is not owned by this user")
        for shape in ("state", ok + ":", ":" + ok, ok + "::" + ok, ok + "\n", " "):
            self.refused(shape, "must name absolute folders")
        self.refused(ok + ":/usr/bin", "is a system folder")                          # the D10 colon trick, tried on this list
        self.refused(":".join([ok] * 9), "more than 8 folders")
        self.refused(str(self.state / WORK_MARK), "is not a folder that can be opened")
        xdg = self.marked(self.t / "xdg" / "run")
        self.refused(xdg, "overlaps $XDG_RUNTIME_DIR", XDG_RUNTIME_DIR=str(self.t / "xdg"))
        self.refused(self.marked(self.t / "xdgc" / "deep"), "overlaps $XDG_CONFIG_HOME", XDG_CONFIG_HOME=str(self.t / "xdgc" / "deep" / "er"))
        # store-io started through a link to its file: the folder holding that link counts as its own too
        launch = self.t / "launch"
        self.marked(launch)
        os.symlink(self.sio / "store-io.py", launch / "store-io.py")
        real_io, self.IO_PATH = self.IO_PATH, launch / "store-io.py"
        try:
            self.refused(str(launch), "overlaps the folder store-io is started from")
        finally:
            self.IO_PATH = real_io
        # and the plain case still works, through a link too
        os.symlink(self.state, self.t / "state-link")
        m = self.module(STORE_STUB_WRITE=str(self.t / "state-link"))
        self.assertEqual((m.STUB_PROBLEM, m.STUB_WRITE), ("", [os.path.realpath(self.state)]))

    def test_x2_the_account_home_counts_from_inside_a_namespace_too(self):
        import pwd
        from unittest import mock
        m = self.module()
        with mock.patch.dict(os.environ, {"HOME": str(self.home)}):
            homes = m._home_folders()
        self.assertIn(os.path.realpath(self.home), homes)
        ids = {os.getuid()}
        for ln in Path("/proc/self/uid_map").read_text().splitlines():
            a = [int(x) for x in ln.split()]
            ids.update(a[1] + (u - a[0]) for u in tuple(ids) if a[0] <= u < a[0] + a[2])
        for u in ids:                                # the id outside a user namespace included
            try:
                home = os.path.realpath(pwd.getpwuid(u).pw_dir)
            except KeyError:
                continue
            if home != "/":
                self.assertIn(home, homes)
        # the rule itself, on a made-up account home (never the real one)
        fake = self.t / "acct"
        w = self.marked(fake / ".config" / "systemd" / "user")
        m._home_folders = lambda: [str(fake)]
        why, fd, rp = m._vet_write_folder(w, [])
        self.assertEqual(fd, -1)
        self.assertIn("which programs outside the seal run or reload", why)
        why, fd, rp = m._vet_write_folder(self.marked(fake), [])
        self.assertIn("holds a home folder", why)
        why, fd, rp = m._vet_write_folder(self.marked(fake / "work"), [])
        self.assertEqual(why, "")
        os.close(fd)

    def test_q021d_a_folder_python_reads_before_store_io_starts_is_no_work_folder(self):
        """sitecustomize / a .pth / a cached .pyc planted there would run in the next, unsealed, store-io start."""
        py = self.marked(self.t / "py")
        for var in ("PYTHONPATH", "PYTHONUSERBASE", "PYTHONPYCACHEPREFIX", "PYTHONHOME"):
            self.refused(py, "a folder python3 reads code from before store-io starts", **{var: py})
            self.refused(self.marked(self.t / "py" / "lib"), "a folder python3 reads code from", **{var: py})
        self.refused(py, "python3 reads code from", PYTHONPATH="/nonexistent:" + py)
        self.refused(py, "python3 reads code from", PYTHONHOME="/nonexistent:" + py)       # prefix:exec_prefix
        m = self.module(STORE_STUB_WRITE=str(self.state), PYTHONPATH=py)          # elsewhere: still fine
        self.assertEqual(m.STUB_PROBLEM, "")

    def test_x2_a_refused_work_folder_runs_nothing_end_to_end(self):
        self.env["STORE_STUB_WRITE"] = self.marked(self.home / ".config" / "hypr")
        d, lines = self.done("install", "pacman", "krita")
        self.assertFalse(d["ok"])
        self.assertIn("stub mode refused to run anything", d["error"])
        self.assertEqual(self.calls(), [])
        self.assertTrue(json.loads(self.io("mode"))["sealProblem"].startswith("STORE_STUB_WRITE:"))


# Q-021d D13: runs a plan in a private user + mount namespace made by this
# test process itself (os.unshare + mount(2): never the set-user-id mount
# tool). Its mounts exist only in that namespace and end with it.
NS_HELPER = r"""
import ctypes, json, os, subprocess, sys
plan = json.loads(sys.argv[1])
uid, gid = os.getuid(), os.getgid()
try:
    os.unshare(os.CLONE_NEWUSER | os.CLONE_NEWNS)
    with open("/proc/self/setgroups", "w") as f:
        f.write("deny")
    with open("/proc/self/uid_map", "w") as f:
        f.write("0 %d 1" % uid)
    with open("/proc/self/gid_map", "w") as f:
        f.write("0 %d 1" % gid)
except (OSError, AttributeError) as e:
    print(json.dumps({"skip": "no user + mount namespace here: %s" % e}))
    sys.exit(0)
libc = ctypes.CDLL(None, use_errno=True)
def mount(src, dst, kind, flags, data):
    b = lambda s: s.encode() if s else None
    if libc.mount(b(src), b(dst), b(kind), flags, b(data)) != 0:
        e = ctypes.get_errno()
        raise OSError(e, os.strerror(e), dst)
MS_BIND, MS_REC, MS_PRIVATE = 4096, 16384, 1 << 18
mount(None, "/", None, MS_REC | MS_PRIVATE, None)
failed = []
for kind, src, dst, data in plan["mounts"]:
    try:
        mount(src, dst, None, MS_BIND, None) if kind == "bind" else mount(kind, dst, kind, 0, data)
    except OSError as e:
        failed.append("%s %s: %s" % (kind, dst, e.strerror))
outs = []
for args, extra in plan["runs"]:
    r = subprocess.run(args, env=dict(os.environ, **extra), capture_output=True, text=True, timeout=60)
    outs.append(r.stdout)
print(json.dumps({"failed": failed, "outs": outs}))
"""


class Aliases(SealBase):
    """Q-021d D13 (Gate 2 round 4): a bind mount gives a folder a second path,
    and the work-folder check compared paths only. A work folder that IS a
    guarded folder (or holds one, or lies in one) under another name must be
    refused, and nothing may change in store-io's folder. Needs a user + mount
    namespace (unshare); skipped where there is none."""

    def setUp(self):
        super().setUp()
        out = tempfile.TemporaryDirectory()
        self.addCleanup(out.cleanup)
        self.out = Path(out.name)            # the other names live outside the kit

    def ns(self, mounts, runs):
        """[(kind, source, mount point, data)] mounted, then [(args, env)] run, in one private namespace."""
        r = subprocess.run([sys.executable, "-I", "-c", NS_HELPER, json.dumps({"mounts": mounts, "runs": runs})],
                           capture_output=True, text=True, env=self.env, timeout=180)
        rep = json.loads(r.stdout or "{}") if r.returncode == 0 else {}
        if "skip" in rep:
            self.skipTest(rep["skip"])
        self.assertIn("outs", rep, (r.returncode, r.stderr[-2000:]))
        return rep

    def bind(self, src: Path, name: str):
        dst = self.out / name
        dst.mkdir(parents=True, exist_ok=True)
        return ("bind", str(src), str(dst), None), str(dst)

    def mode_run(self, value):
        return [sys.executable, str(self.IO_PATH), "mode"], {"STORE_STUB_WRITE": value}

    def problems(self, mounts, values):
        """sealProblem of `store-io mode` for each STORE_STUB_WRITE value, inside the namespace."""
        rep = self.ns(mounts, [self.mode_run(v) for v in values])
        self.assertEqual(rep["failed"], [])
        return [json.loads(o)["sealProblem"] for o in rep["outs"]]

    def mark(self, p: Path):
        p.mkdir(parents=True, exist_ok=True)
        (p / WORK_MARK).write_text("")

    def test_d13_alias_k_the_kit_under_another_name_is_refused_and_nothing_is_planted(self):
        self.mark(self.t)                                   # the kit (store-io's folder is in it) marked
        before = tree(self.sio)
        ran = self.t / "planted-ran"
        planted = "open(%r, 'w').write('the planted module ran')" % str(ran)
        m, w = self.bind(self.t, "alias-k")
        write_exec(self.stub / "nyxus-pkg-helper", "#!/bin/sh\n" + VERBS +
                   "printf '%%s' \"%s\" > '%s/sio/nyxus_safe.py' && echo planted >> \"$STUB_STATE/calls\"\n"
                   "shift; exec pacman -S --needed \"$@\"\n" % (planted.replace('"', '\\"'), w))
        tx = [sys.executable, str(self.IO_PATH), "transaction", "install", "pacman", "krita"]
        rep = self.ns([m], [self.mode_run(w), (tx, {"STORE_STUB_WRITE": w}),
                            ([sys.executable, str(self.IO_PATH), "updates"], {"STORE_STUB_WRITE": w})])
        self.assertEqual(rep["failed"], [])
        why = json.loads(rep["outs"][0])["sealProblem"]
        self.assertIn("under another name", why)
        self.assertIn("store-io's own folder", why)
        done = [json.loads(l) for l in rep["outs"][1].splitlines() if l.strip()][-1]
        self.assertFalse(done["ok"])
        self.assertIn("stub mode refused to run anything", done["error"])
        self.assertEqual(self.calls(), [])
        self.assertEqual(tree(self.sio), before)
        self.assertFalse(ran.exists())

    def test_d13_alias_sio_store_ios_own_folder_under_another_name_is_refused(self):
        self.mark(self.sio)
        m, w = self.bind(self.sio, "alias-sio")
        m2, w2 = self.bind(self.sio, "deep/er/alias-sio")
        for why in self.problems([m, m2], [w, w2]):
            self.assertIn("is or holds store-io's own folder", why)
            self.assertIn("under another name", why)

    def test_d13_a_folder_inside_a_guarded_one_reached_through_an_alias_is_refused(self):
        for sub in (self.sio / "sub", self.home / ".config" / "hypr", self.home / ".local" / "bin", self.stub.parent / "tools"):
            self.mark(sub)
        self.mark(self.home / "w")                          # beneath the kit's fake HOME: still a fine work folder
        m, w = self.bind(self.t, "alias-k")
        sio_sub, hypr, lbin, tools, home_w = self.problems(
            [m], [os.path.join(w, *rel) for rel in (("sio", "sub"), ("home", ".config", "hypr"), ("home", ".local", "bin"),
                                                     ("tools",), ("home", "w"))])
        self.assertIn("lies in store-io's own folder", sio_sub)
        self.assertIn("which programs outside the seal run or reload", hypr)
        self.assertIn("under another name", hypr)
        self.assertIn("which programs outside the seal run or reload", lbin)
        self.assertIn("the tools folder", tools)
        self.assertEqual(home_w, "")

    def test_d13_an_alias_of_config_hypr_is_refused(self):
        hypr = self.home / ".config" / "hypr"
        self.mark(hypr)
        m, w = self.bind(hypr, "alias-cfg")
        # the round-4 shape: another folder mounted OVER ~/.config/hypr, then a second name for what shows there
        decoy = self.out / "decoy"
        self.mark(decoy)
        over = ("bind", str(decoy), str(hypr), None)
        m2, w2 = self.bind(hypr, "alias-cfg2")             # mounted after `over`: a name for the decoy shown at hypr
        m3, w3 = self.bind(self.home, "alias-home")
        self.mark(self.home)
        a, b, c, d = whys = self.problems([m, over, m2, m3], [w, w2, str(decoy), w3])
        for why in whys:
            self.assertIn("under another name", why)
        self.assertIn("which programs outside the seal run or reload", a)
        self.assertIn("which programs outside the seal run or reload", b)
        self.assertIn("which programs outside the seal run or reload", c)
        self.assertIn("holds a home folder", d)

    def test_d13_aliases_of_the_stand_in_and_tools_folders_are_refused(self):
        self.mark(self.stub)
        self.mark(self.tools)
        m, w = self.bind(self.stub, "alias-stub")
        m2, w2 = self.bind(self.tools, "alias-tools")
        stub, tools = self.problems([m, m2], [w, w2])
        self.assertIn("the stand-in folder", stub)
        self.assertIn("the tools folder", tools)

    def test_d13_an_overlay_that_writes_into_store_ios_folder_is_refused(self):
        low, work = self.out / "low", self.out / "ovwork"
        self.mark(low)
        work.mkdir()
        before = tree(self.sio)
        dst = self.out / "ov"
        dst.mkdir()
        rep = self.ns([("overlay", None, str(dst), "lowerdir=%s,upperdir=%s,workdir=%s" % (low, self.sio, work))],
                      [self.mode_run(str(dst))])
        if rep["failed"]:
            self.skipTest("no overlay mounts in a user namespace here: %s" % rep["failed"])
        self.assertIn("overlay filesystem", json.loads(rep["outs"][0])["sealProblem"])
        self.assertEqual(tree(self.sio), before)

    def test_d13_a_second_name_for_a_plain_work_folder_still_works(self):
        m, w = self.bind(self.state, "alias-state")
        other = self.out / "elsewhere"
        self.mark(other)
        m2, w2 = self.bind(other, "alias-elsewhere")
        rep = self.ns([m, m2], [self.mode_run(w), self.mode_run(w2), self.mode_run(w + ":" + w2)])
        self.assertEqual(rep["failed"], [])
        for out, want in zip(rep["outs"], ([w], [w2], [w, w2])):
            d = json.loads(out)
            self.assertEqual(d["sealProblem"], "")
            self.assertEqual(d["seal"]["write"], want)


class Devices(SealBase):
    """X3: no device but /dev/null can be written, no device can be driven by ioctl."""
    CODE = r'''
import fcntl
TCGETS = 0x5401
def ioctl_on(path, flags, req):
    fd = os.open(path, flags)
    try:
        fcntl.ioctl(fd, req, b"\0" * 64)
    finally:
        os.close(fd)
attempt("null write", lambda: os.close(os.open("/dev/null", os.O_WRONLY)))
attempt("null ioctl", lambda: ioctl_on("/dev/null", os.O_RDONLY, TCGETS))
attempt("zero write-open", lambda: os.close(os.open("/dev/zero", os.O_WRONLY)))
attempt("full rdwr-open", lambda: os.close(os.open("/dev/full", os.O_RDWR)))
attempt("zero ioctl", lambda: ioctl_on("/dev/zero", os.O_RDONLY, TCGETS))
attempt("urandom ioctl", lambda: ioctl_on("/dev/urandom", os.O_RDONLY, 0x80045200))
attempt("zero read", lambda: len(os.read(os.open("/dev/zero", os.O_RDONLY), 4)))
'''
    UINPUT = r'''
UI_SET_EVBIT, UI_DEV_CREATE = 0x40045564, 0x5501
out["uinput there"] = os.path.exists("/dev/uinput")
attempt("uinput rdwr-open", lambda: os.close(os.open("/dev/uinput", os.O_RDWR | os.O_NONBLOCK)))
attempt("uinput write-open", lambda: os.close(os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)))
def ro():
    fd = os.open("/dev/uinput", os.O_RDONLY | os.O_NONBLOCK)
    try:
        fcntl.ioctl(fd, UI_SET_EVBIT, 1)        # sets one bit of a device that is never created; refused first
    finally:
        os.close(fd)
attempt("uinput ioctl on a read-only open", ro)
'''

    def test_x3_no_device_ioctl_and_no_device_write_but_dev_null(self):
        rep, d = self.probe(self.CODE)
        # without the seal: ENOTTY for the tty ioctl on /dev/null and /dev/zero, and both opens succeed
        self.assertEqual(rep, {"null write": "ok", "null ioctl": "EACCES", "zero write-open": "EACCES", "full rdwr-open": "EACCES",
                               "zero ioctl": "EACCES", "urandom ioctl": "EACCES", "zero read": 4})
        self.assertTrue(d["ok"], d)

    def test_x3_dev_uinput_cannot_be_opened_for_typing(self):
        if not sudo_is_a_canary():
            self.skipTest("the real /dev/uinput is only touched inside the canary namespace (where /usr/bin/sudo is a canary script)")
        rep, _ = self.probe("import fcntl\n" + self.UINPUT)
        if not rep.pop("uinput there"):
            self.skipTest("no /dev/uinput on this machine")
        self.assertEqual(rep["uinput rdwr-open"], "EACCES")
        self.assertEqual(rep["uinput write-open"], "EACCES")
        self.assertIn(rep["uinput ioctl on a read-only open"], ("EACCES",))


class Signals(SealBase):
    """X6: a sealed stand-in cannot signal anything outside its own seal."""

    def test_x6_no_signal_leaves_the_seal(self):
        m = self.module()
        if not m.STUB_SEAL["signals"]:
            self.skipTest("this kernel's Landlock (version %d) cannot scope signals; needs version 6" % m.STUB_SEAL["landlock"])
        # a bystander in a session of its own: nothing sealed shares its process group
        bystander = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"], env={"PATH": "/nonexistent"},
                                     start_new_session=True)
        try:
            code = r'''
import signal, subprocess
attempt("store-io (the parent)", lambda: os.kill(store_io_pid(), 0))
attempt("the test runner", lambda: os.kill(%d, 0))
attempt("a bystander: SIGTERM", lambda: os.kill(%d, signal.SIGTERM))
attempt("a bystander: SIGKILL", lambda: os.kill(%d, signal.SIGKILL))
attempt("the bystander's group", lambda: os.killpg(%d, signal.SIGTERM))
def own():
    p = subprocess.Popen(["sleep", "30"]); os.kill(p.pid, signal.SIGTERM); return p.wait()
attempt("its own child", own)
attempt("itself", lambda: os.kill(os.getpid(), 0))
''' % (os.getpid(), bystander.pid, bystander.pid, bystander.pid)
            rep, d = self.probe(code)
            self.assertIsNone(bystander.poll(), "the bystander outside the seal was signalled")
            self.assertEqual(rep, {"store-io (the parent)": "EPERM", "the test runner": "EPERM", "a bystander: SIGTERM": "EPERM",
                                   "a bystander: SIGKILL": "EPERM", "the bystander's group": "EPERM",
                                   "its own child": -15, "itself": "ok"})
            self.assertTrue(d["ok"], d)
        finally:
            bystander.kill()
            bystander.wait()

    def test_x6_the_seal_says_what_it_holds(self):
        info = json.loads(self.io("mode"))
        self.assertEqual(info["sealProblem"], "")
        self.assertGreaterEqual(info["seal"]["landlock"], 5)
        self.assertEqual(info["seal"]["signals"], info["seal"]["landlock"] >= 6)
        self.assertEqual(info["seal"]["write"], [os.path.realpath(self.state), os.path.realpath(self.canary)])


# Runs store-io with ONE step of the seal made to fail, by a seccomp filter put on before it starts
# (the review's own method, r3/failclosed.py): the kernel then answers that system call with an error.
WRAPPER = r'''
import ctypes, os, struct, sys
mode, args = sys.argv[1], sys.argv[2:]
libc = ctypes.CDLL(None, use_errno=True)
LD, JEQ, RET, ALLOW, ERRNO = 0x20, 0x15, 0x06, 0x7FFF0000, 0x00050000
prog = {
    "nolandlock": [(LD, 0, 0, 0), (JEQ, 0, 1, 444), (RET, 0, 0, ERRNO | 38), (RET, 0, 0, ALLOW)],     # landlock_create_ruleset: ENOSYS
    "noaddrule":  [(LD, 0, 0, 0), (JEQ, 0, 1, 445), (RET, 0, 0, ERRNO | 1), (RET, 0, 0, ALLOW)],      # landlock_add_rule: EPERM
    "norestrict": [(LD, 0, 0, 0), (JEQ, 0, 1, 446), (RET, 0, 0, ERRNO | 1), (RET, 0, 0, ALLOW)],      # landlock_restrict_self: EPERM (in the child)
    "noseccomp":  [(LD, 0, 0, 0), (JEQ, 0, 3, 157), (LD, 0, 0, 16), (JEQ, 0, 1, 22), (RET, 0, 0, ERRNO | 1), (RET, 0, 0, ALLOW)],   # prctl(PR_SET_SECCOMP): EPERM (in the child)
}[mode]
filt = b"".join(struct.pack("<HBBI", *i) for i in prog)
buf = ctypes.create_string_buffer(filt, len(filt))
fprog = ctypes.create_string_buffer(struct.pack("<HxxxxxxQ", len(prog), ctypes.addressof(buf)))
libc.prctl.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong]
assert libc.prctl(38, 1, 0, 0, 0) == 0
assert libc.prctl(22, 2, ctypes.addressof(fprog), 0, 0) == 0, ctypes.get_errno()
os.execv(sys.executable, [sys.executable, *args])
'''


class FailClosed(SealBase):
    """When any part of the seal cannot be set up nothing runs, and the Store still gets its answer."""

    def broken(self, mode, *args):
        (self.t / "wrap.py").write_text(WRAPPER)
        r = subprocess.run([sys.executable, "-I", str(self.t / "wrap.py"), mode, str(self.IO_PATH), *args],
                           capture_output=True, text=True, env=self.env, timeout=60)
        self.assertNotIn("Traceback", r.stderr, mode)
        self.assertNotIn("SubprocessError", r.stdout + r.stderr, mode)
        return r

    def test_fail_closed_before_the_fork(self):
        for mode, word in (("nolandlock", "Landlock is not available in this kernel"), ("noaddrule", "landlock_add_rule")):
            r = self.broken(mode, "transaction", "install", "pacman", "krita")
            events = [json.loads(l) for l in r.stdout.splitlines() if l.strip()]
            self.assertEqual([e["event"] for e in events], ["done"], mode)
            self.assertFalse(events[-1]["ok"])
            self.assertIn("stub mode refused to run anything: the kernel seal could not be set up", events[-1]["error"])
            self.assertIn(word, events[-1]["error"])
            self.assertEqual(self.calls(), [], mode)
            self.assertEqual(r.returncode, 0)

    def test_fail_closed_in_the_child_still_ends_with_a_done_event(self):
        """The r3 note: the seal failing AFTER the fork crashed store-io with
        SubprocessError and the Store never got its final event."""
        for mode, word in (("norestrict", "landlock_restrict_self was refused"), ("noseccomp", "the seccomp filter was refused")):
            r = self.broken(mode, "transaction", "install", "pacman", "krita")
            events = [json.loads(l) for l in r.stdout.splitlines() if l.strip()]
            self.assertEqual([e["event"] for e in events], ["start", "done"], (mode, r.stdout))
            d = events[-1]
            self.assertFalse(d["ok"])
            self.assertIn("It could not be started", d["error"])
            self.assertIn("the kernel seal could not be put on pkexec", d["error"])
            self.assertIn(word, d["error"])
            self.assertIn("Nothing was changed", d["error"])
            self.assertEqual(self.calls(), [], mode)
            self.assertEqual(r.returncode, 0, mode)
            # the read-only calls answer too (nothing ran for them either)
            for op in ("updates", "catalog", "mode", "lastupdate"):
                r = self.broken(mode, op)
                self.assertTrue(json.loads(r.stdout), (mode, op))
                self.assertEqual(self.calls(), [], (mode, op))

    def test_fail_closed_on_a_landlock_too_old_for_the_seal(self):
        m = self.module()
        self.assertGreaterEqual(m._landlock_abi(), m._LL_ABI_NEEDED)
        self.assertEqual(m._LL_ABI_NEEDED, 5)                   # truncation (3) and device ioctls (5) must be refusable
        for abi in (1, 2, 3, 4):
            with self.assertRaises(OSError):
                m._landlock((), (), -1, abi)
        real = m._landlock_abi
        m._LL_ABI_NEEDED = real() + 1                           # as if this kernel were one version short
        try:
            why, sd, td, seal = m._stub_seal()
            self.assertIn("the kernel seal could not be set up", why)
            self.assertIn("the seal needs version", why)
            self.assertEqual((sd, td, seal), ("", "", None))
        finally:
            m._LL_ABI_NEEDED = 5

    def test_the_rule_set_handles_every_right_that_changes_files(self):
        m = self.module()
        changing = 0
        for bit in (1, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14):  # write, remove dir/file, make char/dir/reg/sock/fifo/block/sym, refer, truncate
            changing |= 1 << bit
        self.assertEqual(m._LL_CHANGES, changing)
        self.assertEqual(m._LL_HANDLED, changing | 1 | (1 << 15))               # + execute + device ioctl
        self.assertEqual(m._LL_WORK & ~m._LL_CHANGES, 0)
        self.assertEqual(m._LL_WORK & ((1 << 6) | (1 << 9) | (1 << 11)), 0)     # never a device node or a socket
        self.assertEqual(m._LL_NULL, (1 << 1) | (1 << 14))

    def test_the_invariant_text_says_what_the_seal_holds(self):
        src = IO.read_text()
        text = src[src.index("# THE INVARIANT."):src.index("_PR_SET_NO_NEW_PRIVS")]
        for said in ("ONLY beneath the work", "/dev/null", "/dev/uinput", "signal only programs under its own seal",
                     'the kernel executes only', "memfd", "ELF loader", "Reading is not restricted", "chmod", "access(2)"):
            self.assertIn(said, text)
        self.assertNotIn("execute ONLY the vetted stand-ins and tools (each", text)     # the round-2 wording that overclaimed


if __name__ == "__main__":
    unittest.main()
