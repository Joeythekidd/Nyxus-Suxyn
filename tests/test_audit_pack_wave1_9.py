#!/usr/bin/env python3
"""T-0114, audit pack 9: the Store, command-line and builder halves of C3, C4, H3 and D10. The shipped code is RUN, not only read.

  C3   store-io refuses to uninstall what the computer needs, by name or pulled along, before any password; the list and the
       dialogs say so; several programs at once are previewed with `pacman -Rsp`, and what was shown is what is uninstalled.
  C4   the package manager writes into a file, not into a pipe: it goes on when the Store's helper is killed (SIGKILL, what
       quickshell does when it exits or reloads); a closed stdout does not end the helper either.
  H3   bin/nyxus-shell-path and the four tools that use it, with an empty home, an own copy, a left-over folder and a packaged shell.
  D10  tools/build-nyxus-channel.sh with stand-ins for root and devtools: a clean chroot, no sudo rule, names checked.

Sealed: scratch folders, and every program that could change something is a stand-in. The H3 and D10 tests run in bubblewrap, so
that /etc/xdg and /usr/share/nyxus can be made up; without bwrap they are SKIPPED. No package manager is run for real, no chroot
is made and nothing is downloaded: a real clean-chroot build needs root and devtools and is NOT covered here.

    python3 tests/test_audit_pack_wave1_9.py            exit 0 = PASS
"""
import importlib.util
import json
import os
import pathlib
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
QS = ROOT / "quickshell"
IO = QS / "store-io.py"
BUILDER = ROOT / "tools/build-nyxus-channel.sh"
QT6 = pathlib.Path("/usr/lib/qt6/bin")
NEEDED = ["base", "linux", "linux-lts", "linux-firmware", "mkinitcpio", "grub", "systemd", "greetd", "hyprland", "quickshell", "nyxus-shell", "networkmanager", "pipewire",
          "polkit", "cryptsetup", "btrfs-progs", "snapper"]


class Box(unittest.TestCase):
    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0114-"))
        self.addCleanup(shutil.rmtree, self.t, True)
        (self.t / "bin").mkdir()
        (self.t / "home").mkdir()

    def stub(self, name, body, where="bin"):
        p = self.t / where / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("#!/usr/bin/bash\n" + body + "\n")
        p.chmod(0o755)
        return p

    def store(self, env=None):
        """store-io as the Store runs it, imported in a home of its own"""
        old = dict(os.environ)
        os.environ.clear()
        os.environ.update({"PATH": "%s:/usr/bin" % (self.t / "bin"), "HOME": str(self.t / "home"), "LANG": "C.UTF-8", **(env or {})})
        self.addCleanup(lambda: (os.environ.clear(), os.environ.update(old)))
        spec = importlib.util.spec_from_file_location("store_io_t0114", IO)
        m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(m)
        return m


# ══ C3 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
PACMAN = r'''echo "pacman $*" >> "$LOG"
[ "$1" = -Rsp ] || { echo "only the preview may run here: $*" >&2; exit 99; }
[ -e "$HANG" ] && exec sleep 60
shift 3
case " $* " in
  *" grim "*) echo ":: removing grim breaks dependency 'grim' required by hyprshot"; echo "error: failed to prepare transaction (could not satisfy dependencies)" >&2; exit 1 ;;
esac
for p in "$@"; do echo "$p|1-1"; case $p in desktop-extras) echo "snapper|0.13-1"; echo "libfoo|2-1" ;; gimp) echo "babl|1-1" ;; esac; done'''


class C3_Protected(Box):
    def setUp(self):
        super().setUp()
        self.stub("pacman", PACMAN)
        self.log = self.t / "calls"
        self.m = self.store({"LOG": str(self.log), "HANG": str(self.t / "hang")})
        self.m._helper_verbs = lambda: {"install", "remove-deps"}
        self.m._rb = lambda n: "/root-owned/" + os.path.basename(n)

    def refused(self, *a):
        with self.assertRaises(RuntimeError) as e:
            self.m._plan(*a)
        self.assertIn("Nothing was changed", str(e.exception))
        return str(e.exception)

    def test_every_needed_package_is_refused_by_name(self):
        for name in NEEDED + ["linux-zen", "hyprland-git", "quickshell-git"]:
            for source in ("pacman", "aur"):
                self.assertIn(name, self.refused("remove", source, [name]))
            self.assertIn(name, self.refused("orphans", "pacman", ["libfoo", name]))
        self.assertFalse(self.log.exists(), "no need to ask pacman about it")

    def test_names_that_only_look_like_it_are_not(self):
        for name in ("baseline", "grubby", "polkit-gnome", "snapper-gui", "pipewire-jack2", "gnome-systemd", "linuxqq", "mylinux", "hyprland-qtutils"):
            self.assertFalse(self.m._is_protected(name), name)

    def test_one_that_is_pulled_along_is_refused_too(self):
        self.assertIn("would take snapper along", self.refused("remove", "pacman", ["desktop-extras"]))
        self.assertIn("would take snapper along", self.refused("orphans", "pacman", ["libbar", "desktop-extras"]))

    def test_an_ordinary_one_still_goes(self):
        self.assertEqual(self.m._plan("remove", "pacman", ["gimp"]), ["/root-owned/pkexec", "/root-owned/nyxus-pkg-helper", "remove-deps", "gimp"])
        self.assertEqual(self.m._plan("install", "pacman", ["linux-lts"])[2:], ["install", "linux-lts"], "installing is not uninstalling")

    def test_flatpak_names_are_not_packages(self):
        self.m.HAS_FLATPAK = True
        self.assertEqual(self.m._plan("remove", "flatpak", ["org.gimp.GIMP"])[:2], ["flatpak", "uninstall"])
        self.assertFalse(self.log.exists())

    def test_no_answer_is_not_a_yes(self):
        real = subprocess.run
        self.m.subprocess.run = lambda *a, **k: real(*a, **{**k, "timeout": 0.3})
        self.addCleanup(setattr, self.m.subprocess, "run", real)
        (self.t / "hang").touch()
        self.assertIn("did not answer in time", self.refused("remove", "pacman", ["gimp"]))

    def preview(self, *pkgs):
        env = {"PATH": "%s:/usr/bin" % (self.t / "bin"), "HOME": str(self.t / "home"), "LOG": str(self.log), "HANG": str(self.t / "hang"), "LANG": "C.UTF-8"}
        r = subprocess.run([sys.executable, str(IO), "preview", "remove", "pacman", *pkgs], capture_output=True, text=True, env=env, timeout=60)
        return json.loads(r.stdout)

    def test_the_preview_names_them(self):
        p = self.preview("desktop-extras")
        self.assertEqual((p["ok"], p["protected"], [i["name"] for i in p["items"]]), (True, ["snapper"], ["desktop-extras", "snapper", "libfoo"]))
        self.assertEqual(self.preview("gimp", "vlc")["protected"], [])

    def test_the_preview_says_why_it_cannot_be(self):
        p = self.preview("grim")
        self.assertEqual((p["ok"], p["error"]), (False, "hyprshot needs grim, so it cannot be uninstalled on its own. Nothing was removed."))

    def test_unneeded_does_not_offer_them(self):
        self.assertEqual(self.m._unneeded(["libfoo", "snapper", "grub", "gimp"]), ["libfoo", "gimp"])
        self.assertEqual(IO.read_text().count('_run_ex(["pacman", "-Qdtq"]'), IO.read_text().count("= _unneeded(orph_txt.split())"), "every place that reads the list")


JS = r"""
const shown = [], jobs = [], asked = [];
const qsTr = s => s; String.prototype.arg = function (v) { const n = Math.min(...[...this.matchAll(/%(\d)/g)].map(m => +m[1])); return this.replace(new RegExp("%" + n, "g"), String(v)); };
const ask = { show: (o, cb) => shown.push([o, cb]) };
const win = { previewBusy: false, status: "", fmtBytes: b => b + " B", srcLabel: () => "Arch", srcKind: a => a.repo === "nyxus" ? "nyxus" : (a.source || "pacman"),
    enqueue: j => jobs.push(j), runJson: (args, cb) => { asked.push(args); cb(PREVIEW(args)); } };
FUNCTIONS
const list = LIST; let PREVIEW = PREVIEWS;
RUN
console.log(JSON.stringify({ shown: shown.map(s => s[0]), jobs, asked, busy: win.previewBusy }));
"""


def function(text, name):
    a = text.index("    function %s(" % name)
    return text[a:text.index("\n    }\n", a) + 6]


class C3_Dialogs(unittest.TestCase):
    def run_js(self, call, rows, previews, answer=None):
        if not shutil.which("node"):
            self.skipTest("node is not installed")
        text = (QS / "Store.qml").read_text(encoding="utf-8")
        fns = "\n".join(function(text, n).replace("    function %s(" % n, "win.%s = function (" % n, 1) for n in ("tellProtected", "askPlan", "askRemoveMany", "askRemovePlans", "planLines"))
        js = JS.replace("FUNCTIONS", fns).replace("LIST", json.dumps(rows)).replace("PREVIEWS", previews).replace("RUN", call + (";shown[0][1](%s)" % json.dumps(answer) if answer else ""))
        r = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr[-1500:])
        return json.loads(r.stdout)

    ROWS = [{"id": "gimp", "name": "GIMP", "source": "pacman", "size": 5}, {"id": "yay-thing", "name": "Thing", "source": "aur", "size": 6}, {"id": "org.x.Y", "name": "Y", "source": "flatpak", "size": 7}]
    ITEMS = 'a => ({ok: true, protected: [], installed: 100, items: a.slice(3).concat(a[2] === "pacman" ? ["babl"] : []).map(n => ({name: n, installed: 50}))})'

    def test_what_is_shown_is_what_pacman_says_and_what_is_done(self):
        r = self.run_js("win.askRemoveMany(list)", self.ROWS, self.ITEMS, "go")
        self.assertEqual(r["asked"], [["preview", "remove", "pacman", "gimp", "yay-thing"], ["preview", "remove", "flatpak", "org.x.Y"]])
        self.assertEqual(len(r["shown"]), 1)
        d = r["shown"][0]
        self.assertEqual(d["title"], "Uninstall 3 programs?")
        self.assertIn("4 packages uninstalled", d["detail"])
        self.assertIn("babl", d["detail"], "the part that goes along is named")
        self.assertIn("frees 200 B", d["detail"])
        self.assertEqual([(j["action"], j["source"], j["pkgs"]) for j in r["jobs"]], [("remove", "pacman", ["gimp", "yay-thing"]), ("remove", "flatpak", ["org.x.Y"])])
        self.assertFalse(r["busy"])

    def test_a_no_starts_nothing(self):
        self.assertEqual(self.run_js("win.askRemoveMany(list)", self.ROWS, self.ITEMS, "cancel")["jobs"], [])

    def test_the_needed_ones_are_left_out_and_said(self):
        rows = [*self.ROWS[:1], {"id": "hyprland", "name": "Hyprland", "source": "pacman", "protected": True}]
        r = self.run_js("win.askRemoveMany(list)", rows, self.ITEMS, "go")
        self.assertIn("hyprland", r["shown"][0]["warn"])
        self.assertEqual([j["pkgs"] for j in r["jobs"]], [["gimp"]])
        r = self.run_js("win.askRemoveMany(list)", rows[1:], self.ITEMS)
        self.assertEqual((r["asked"], r["shown"][0]["choices"]), ([], []))

    def test_one_that_would_go_along_stops_it(self):
        r = self.run_js("win.askRemoveMany(list)", self.ROWS, 'a => ({ok: true, protected: a[2] === "pacman" ? ["snapper"] : [], items: []})')
        self.assertEqual((len(r["shown"]), r["shown"][0]["choices"]), (1, []))
        self.assertIn("snapper", r["shown"][0]["body"])

    def test_a_preview_that_failed_offers_no_uninstall(self):
        for preview in ('a => ({ok: false, error: "hyprshot needs grim"})', "a => null"):
            r = self.run_js("win.askRemoveMany(list)", self.ROWS, preview)
            self.assertEqual((len(r["shown"]), r["shown"][0]["choices"], r["busy"]), (1, [], False))

    def test_a_single_one(self):
        job = '{id: "x", name: "X", action: "remove", source: "pacman", pkgs: ["x"]}'
        for preview, choices in (('{ok: true, protected: [], items: []}', ["go"]), ('{ok: true, protected: ["x"], items: []}', []), ('{ok: true, protected: ["snapper"], items: []}', []), ('{ok: false, error: "no"}', [])):
            r = self.run_js("win.askPlan(%s, {}, %s)" % (job, preview), [], "null")
            self.assertEqual([c["id"] for c in r["shown"][0]["choices"]], choices, preview)

    def test_the_list_hides_the_bin(self):
        text = (QS / "storekit/StoreInstalled.qml").read_text(encoding="utf-8")
        bins = [ln for ln in text.split("\n") if "AppGhost" in ln and '"trash"' in ln]
        self.assertEqual(len(bins), 1)
        self.assertIn("row.modelData.protected !== true", bins[0])
        self.assertIn('if (inst && a.protected !== true) rows.push({ label: qsTr("Uninstall…")', (QS / "Store.qml").read_text(encoding="utf-8"))


# ══ C4 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
DRIVE = r'''
import importlib.util, sys
s = importlib.util.spec_from_file_location("store_io", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
m._plan = lambda *a: [sys.argv[2]]
m._verify = lambda *a: ""
m.cmd_transaction("install", "pacman", ["x"])
'''
JOB = r'''echo $$ > "$T/pid"
for i in $(seq 1 30); do echo "($i/30) installing part$i" || exit 9; sleep 0.05; done
echo finished > "$T/end"'''


class C4_KeepsGoing(Box):
    def start(self, io=IO, job=JOB):
        self.stub("job", job)
        env = {"PATH": "/usr/bin", "HOME": str(self.t / "home"), "T": str(self.t), "LANG": "C.UTF-8", "TMPDIR": str(self.t)}
        p = subprocess.Popen([sys.executable, "-c", DRIVE, str(io), str(self.t / "bin/job")], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
        self.addCleanup(lambda: (p.poll() is None and p.kill(), p.wait(), p.stdout.close(), p.stderr.close()))
        return p

    def until(self, p, word):
        for line in p.stdout:
            if word in line:
                return
        self.fail("never said %r: %s" % (word, p.stderr.read()[-1500:]))

    def ended(self, secs=12):
        end = time.time() + secs
        while time.time() < end:
            if (self.t / "end").exists():
                return True
            try:
                os.kill(int((self.t / "pid").read_text()), 0)
            except ProcessLookupError:
                return (self.t / "end").exists()
            time.sleep(0.05)
        return False

    def test_it_outlives_a_killed_helper(self):
        p = self.start()
        self.until(p, "installing part3")
        p.send_signal(signal.SIGKILL)
        p.wait(10)
        self.assertTrue(self.ended(), "the job stopped when the helper was killed")

    def test_with_the_old_pipe_it_did_not(self):
        text = IO.read_text(encoding="utf-8")
        for a, b in (("stdout=wr, stderr=subprocess.STDOUT", "stdout=subprocess.PIPE, stderr=subprocess.STDOUT"), ("in _follow(proc, rd):", "in (ln.decode().rstrip() for ln in proc.stdout):")):
            self.assertEqual(text.count(a), 1, a)
            text = text.replace(a, b)
        old = self.t / "store-io.py"
        old.write_text(text, encoding="utf-8")
        for f in QS.glob("*.py"):
            if f.name != "store-io.py":
                shutil.copy(f, self.t / f.name)
        p = self.start(old)
        self.until(p, "installing part3")
        p.send_signal(signal.SIGKILL)
        p.wait(10)
        self.assertFalse(self.ended(), "this test proves nothing: the job survives a pipe as well")

    def test_a_closed_stdout_does_not_end_the_helper(self):
        p = self.start()
        self.until(p, "installing part3")
        p.stdout.close()
        self.assertEqual(p.wait(20), 0, p.stderr.read()[-1500:])
        self.assertTrue(self.ended())
        self.assertNotIn("BrokenPipe", p.stderr.read())

    def test_every_line_arrives_in_order(self):
        p = self.start(job='for i in $(seq 1 3000); do echo "line $i"; done; printf "a\\rb\\r\\nc\\n\\n\\xff\\nno newline"; exit 0')
        out, err = p.communicate(timeout=60)
        ev = [json.loads(x) for x in out.splitlines()]
        self.assertEqual([e["text"] for e in ev if e["event"] == "line"], ["line %d" % i for i in range(1, 3001)] + ["a", "b", "c", "\ufffd", "no newline"], err[-800:])
        self.assertEqual((ev[-1]["event"], ev[-1]["ok"]), ("done", True))

    def test_nothing_is_left_behind_and_a_failure_is_one(self):
        p = self.start(job="echo 'error: target not found: x'; exit 1")
        done = json.loads(p.communicate(timeout=30)[0].splitlines()[-1])
        self.assertEqual((done["ok"], done["returncode"], done["fix"]), (False, 1, "upgrade"))
        self.assertEqual(list(self.t.glob("nyxus-store-job-*")), [])

    def job_file(self, before=""):
        """A 200-line job run with no folder for temporary files at all: its events."""
        self.stub("job", 'for i in $(seq 1 200); do echo "line $i"; done; exit 0')
        drive = DRIVE.replace("m._plan =", "import tempfile; tempfile._candidate_tempdir_list = lambda: ['/proc/nowhere']; tempfile.tempdir = None\n" + before + "\nm._plan =", 1)
        r = subprocess.run([sys.executable, "-c", drive, str(IO), str(self.t / "bin/job")], capture_output=True, text=True, timeout=30,
                           env={"PATH": "/usr/bin", "HOME": str(self.t / "home"), "T": str(self.t), "LANG": "C.UTF-8"})
        self.assertEqual(r.returncode, 0, r.stderr[-1500:])
        return [json.loads(x) for x in r.stdout.splitlines()]

    LINES = ["line %d" % i for i in range(1, 201)]
    NO_MEMFD = "def no(*a): raise OSError(38, 'Function not implemented')\nm.os.memfd_create = no"

    def test_it_needs_no_folder_for_temporary_files(self):
        ev = self.job_file()
        self.assertEqual([e["text"] for e in ev if e["event"] == "line"], self.LINES)
        self.assertEqual((ev[-1]["event"], ev[-1]["ok"]), ("done", True))

    def test_without_a_memory_file_it_uses_a_temporary_one(self):
        ev = self.job_file(self.NO_MEMFD + "\ntempfile.tempdir = %r" % str(self.t))
        self.assertEqual([e["text"] for e in ev if e["event"] == "line"], self.LINES)
        self.assertTrue(ev[-1]["ok"])
        self.assertEqual(list(self.t.glob("nyxus-store-job-*")), [])

    def test_with_neither_it_says_so_and_runs_nothing(self):
        ev = self.job_file(self.NO_MEMFD)
        self.assertEqual([e for e in ev if e["event"] == "line"], [])
        self.assertFalse(ev[-1]["ok"])
        self.assertIn("Nothing was changed.", ev[-1]["error"])

    def test_a_background_child_does_not_hold_the_end_up(self):
        t0 = time.time()
        p = self.start(job="echo hello; sleep 20 & exit 0")
        p.communicate(timeout=15)
        self.assertLess(time.time() - t0, 10)


# ══ H3, D10: in bubblewrap ════════════════════════════════════════════════════════════════════════════════════════════
def no_bwrap():
    if not shutil.which("bwrap"):
        return "bwrap is not installed"
    r = subprocess.run(["bwrap", "--unshare-all", "--ro-bind", "/", "/", "true"], capture_output=True, text=True, timeout=20)
    return "" if r.returncode == 0 else "bwrap cannot make a sandbox here"


class Sealed(Box):
    def setUp(self):
        why = no_bwrap()
        if why:
            self.skipTest(why)
        super().setUp()
        for d in ("xdg", "nyxus", "run", "tmp"):
            (self.t / d).mkdir()

    def sealed(self, *cmd, env=None, extra=()):
        """/usr without the machine's own Nyxus, a made-up /etc/xdg/quickshell and /usr/share/nyxus, the repo read-only at /repo"""
        shares = [x for p in sorted(pathlib.Path("/usr/share").iterdir()) if p.name not in ("nyxus", "devtools") for x in (("--symlink", os.readlink(p), str(p)) if p.is_symlink() else ("--ro-bind", str(p), str(p)))]
        args = ["bwrap", "--unshare-all", "--die-with-parent", "--tmpfs", "/usr", *[x for p in sorted(pathlib.Path("/usr").iterdir()) if p.name not in ("share", "local") for x in
                (("--symlink", os.readlink(p), str(p)) if p.is_symlink() else ("--ro-bind", str(p), str(p)))], *shares, "--bind", str(self.t / "nyxus"), "/usr/share/nyxus",
                "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin", "--dir", "/etc/xdg", "--bind", str(self.t / "xdg"), "/etc/xdg/quickshell",
                "--ro-bind", "/etc/passwd", "/etc/passwd", "--ro-bind", str(ROOT), "/repo", "--ro-bind", str(self.t / "bin"), "/stubs", "--bind", str(self.t / "home"), "/home/me", "--proc", "/proc", "--dev", "/dev",
                "--bind", str(self.t / "tmp"), "/tmp", "--bind", str(self.t / "run"), "/run/me", *extra, "--clearenv"]
        for k, v in {"HOME": "/home/me", "PATH": "/stubs:/usr/bin", "XDG_RUNTIME_DIR": "/run/me", "LANG": "C.UTF-8", "OUT": "/tmp/calls", **(env or {})}.items():
            args += ["--setenv", k, v]
        return subprocess.run([*args, *cmd], capture_output=True, text=True, timeout=60)

    def calls(self):
        p = self.t / "tmp/calls"
        return p.read_text().splitlines() if p.exists() else []

    def tree(self, where, *files):
        d = self.t / where
        d.mkdir(parents=True, exist_ok=True)
        for f in files:
            (d / f).write_text("// " + f + "\n")


class H3_ShellPath(Sealed):
    ALL = ("shell.qml", "lock-shell.qml", "Clipboard.qml", "screenshot-io.py")

    def path(self, *a, **env):
        r = self.sealed("/repo/bin/nyxus-shell-path", *a, env=env)
        return r.returncode, r.stdout.strip()

    def test_the_order(self):
        self.assertEqual(self.path(), (1, ""), "nothing anywhere")
        self.tree("nyxus/quickshell", *self.ALL)
        self.assertEqual(self.path(), (0, "/usr/share/nyxus/quickshell"))
        self.tree("xdg", *self.ALL)
        self.assertEqual(self.path(), (0, "/etc/xdg/quickshell"), "an empty home: the packaged shell")
        self.tree("home/.config/quickshell", "notes.txt", "Clipboard.qml")
        self.assertEqual(self.path(), (0, "/etc/xdg/quickshell"), "a left-over folder is not a shell")
        self.assertEqual(self.path("Clipboard.qml"), (0, "/etc/xdg/quickshell/Clipboard.qml"))
        self.tree("home/.config/quickshell", "shell.qml")
        self.assertEqual(self.path(), (0, "/home/me/.config/quickshell"))
        self.assertEqual(self.path("lock-shell.qml"), (0, "/etc/xdg/quickshell/lock-shell.qml"), "one file the own copy lacks")
        self.tree("home/preview", *self.ALL)
        self.assertEqual(self.path(NYXUS_QS_DIR="/home/me/preview"), (0, "/home/me/preview"))
        self.assertEqual(self.path(NYXUS_QS_DIR="/home/me/nowhere"), (0, "/home/me/.config/quickshell"))
        self.assertEqual(self.path(XDG_CONFIG_HOME="/home/me/elsewhere"), (0, "/etc/xdg/quickshell"))

    def test_only_names_inside_it(self):
        self.tree("xdg", *self.ALL)
        for bad in ("../passwd", "/etc/passwd", "a/../../x", "--help"):
            self.assertEqual(self.path(bad), (2, ""), bad)

    def test_the_screenshot_tool_with_an_empty_home(self):
        self.tree("xdg", *self.ALL)
        (self.t / "xdg/screenshot-io.py").write_text('import sys, json; open("/tmp/calls", "a").write("io " + " ".join(sys.argv[1:]) + "\\n"); print(json.dumps({"ok": False, "error": "cancelled"}))\n')
        self.assertEqual(self.sealed("/repo/bin/nyxus-screenshot", "region").returncode, 0)
        self.sealed("/repo/bin/nyxus-screenshot", "list")
        self.assertEqual(self.calls(), ["io region", "io list"])

    def test_the_screenshot_tool_without_any_shell_says_so(self):
        self.stub("notify-send", 'echo "toast $*" >> "$OUT"')
        r = self.sealed("bash", "-c", "/repo/bin/nyxus-screenshot region; rc=$?; sleep 0.4; exit $rc")
        self.assertEqual(r.returncode, 1)
        self.assertIn("were not found", " ".join(self.calls()))

    def test_the_clipboard_opens_the_packaged_app(self):
        self.stub("qs", 'echo "qs $*" >> "$OUT"')
        self.tree("xdg", *self.ALL)
        self.sealed("/repo/bin/nyxus-clipboard", "app")
        self.assertEqual(self.calls(), ["qs -n -d -p /etc/xdg/quickshell/Clipboard.qml"])
        self.assertNotIn("/usr/share/nyxus/shell", (ROOT / "bin/nyxus-clipboard").read_text())

    def test_the_restart_tool_asks_the_packaged_shell(self):
        self.tree("xdg", *self.ALL)
        text = (ROOT / "bin/nyxus-shell-restart").read_text()
        head = text[:text.index("HYPRCTL=")]
        (self.t / "tmp/b").mkdir()
        shutil.copy(ROOT / "bin/nyxus-shell-path", self.t / "tmp/b/nyxus-shell-path")
        (self.t / "tmp/b/t").write_text(head + 'echo "$QS_CONFIG"\n')
        for env, want in (({}, "/etc/xdg/quickshell/shell.qml"), ({"NYXUS_QS_CONFIG": "/x/shell.qml"}, "/x/shell.qml")):
            self.assertEqual(self.sealed("bash", "/tmp/b/t", env=env).stdout.strip(), want)

    def lock(self, **env):
        """Which file the lock's supervisor hands to qs. The stand-in ends at once, so the supervisor is stopped by `timeout`."""
        self.stub("qs", 'while [ $# -gt 0 ]; do [ "$1" = -p ] && echo "$2" >> "$OUT"; shift; done')
        self.stub("hyprlock", 'exit 0')
        if (self.t / "tmp/calls").exists():
            (self.t / "tmp/calls").unlink()
        if not (self.t / "run/wayland-test").exists():          # the supervisor ends when its display is gone
            with socket.socket(socket.AF_UNIX) as sock:
                sock.bind(str(self.t / "run/wayland-test"))
        self.sealed("timeout", "-k", "1", "2", env.pop("TOOL", "/repo/bin/nyxus-lock-shell"), env={"WAYLAND_DISPLAY": "wayland-test", **env})
        self.assertTrue(self.calls(), "the lock was never started")
        return self.calls()[0]

    def test_the_lock_always_finds_its_file(self):
        self.tree("nyxus/quickshell", *self.ALL)
        self.assertEqual(self.lock(), "/usr/share/nyxus/quickshell/lock-shell.qml")
        self.tree("xdg", *self.ALL)
        self.assertEqual(self.lock(), "/etc/xdg/quickshell/lock-shell.qml")
        self.tree("home/.config/quickshell", "shell.qml")
        self.assertEqual(self.lock(), "/etc/xdg/quickshell/lock-shell.qml", "an own copy from before the lock had a process of its own")
        self.tree("home/.config/quickshell", *self.ALL)
        self.assertEqual(self.lock(), "/home/me/.config/quickshell/lock-shell.qml")
        # the tool alone, without nyxus-shell-path beside it: as before
        (self.t / "tmp/alone").mkdir()
        shutil.copy(ROOT / "bin/nyxus-lock-shell", self.t / "tmp/alone/nyxus-lock-shell")
        self.assertEqual(self.lock(TOOL="/tmp/alone/nyxus-lock-shell"), "/home/me/.config/quickshell/lock-shell.qml")


SRCINFO = "pkgbase = %s\n\tmakedepends = cmake>=4.5.1\n\tcheckdepends = python\n\tdepends = libkpmcore.so=13-64\n\tdepends_x86_64 = qt6-base\n\toptdepends = --not-asked: words\n%s"


class D10_CleanChroot(Sealed):
    def setUp(self):
        super().setUp()
        for conf in ("pacman.conf.d/extra.conf", "makepkg.conf.d/x86_64.conf"):
            p = self.t / "home/devtools" / conf
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("# " + conf + "\n")
        say = 'echo "%s $*" >> "$OUT"'
        self.stub("id", 'case "$*" in "-u") echo "${FAKE_UID:-0}" ;; *) exit 0 ;; esac')
        self.stub("getent", "echo 'nyxbuild:x:990:990::/home/nyxbuild:/bin/bash'")
        for name in ("chown", "useradd", "gpg", "sudo", "repo-add", "findmnt", "ldconfig"):
            self.stub(name, say % name)
        self.stub("repo-add", (say % "repo-add") + '\nfor a in "$@"; do case $a in *.db.tar.gz) : > "$a" ;; esac; done')
        self.stub("runuser", (say % "runuser") + '\nshift 3; exec "$@"')
        self.stub("git", r'''case "$*" in
  *clone*) d="${@: -1}"; mkdir -p "$d"; echo "pkgname=${d##*/}" > "$d/PKGBUILD"; ln -s /home/me/victim "$d/.SRCINFO"; echo "git $*" >> "$OUT" ;;
  *archive*) while [ $# -gt 0 ]; do [ "$1" = -o ] && : > "$2"; shift; done ;;
  *rev-list*) echo 7 ;; *"log -1"*) echo 20261222 ;; *rev-parse*) echo abc1234 ;; esac''')
        self.stub("makepkg", 'echo "makepkg $*" >> "$OUT"; [ "$1" = --printsrcinfo ] || exit 1; . /tmp/srcinfo; printf "$SRC" "${PWD##*/}"')
        self.stub("mkarchroot", (say % "mkarchroot") + '\nmkdir -p "${@: -2:1}"')
        self.stub("arch-nspawn", (say % "arch-nspawn") + '\n[ ! -e /tmp/missing ]')
        self.stub("makechrootpkg", (say % "makechrootpkg") + r'''
[ ! -e /tmp/fails ] || exit 1
n="${PWD##*/}"; n="${n#local-}"; v=1.0-1; [ "$n" = nyxus-media ] && v=7.20261222-1
: > "$PKGDEST/$n-$v-x86_64.pkg.tar.zst"; : > "$PKGDEST/$n-debug-$v-x86_64.pkg.tar.zst"''')
        self.chan = self.t / "tmp/ch/x86_64"
        self.chan.mkdir(parents=True)
        (self.chan / "kpmcore-26.08.3-1-x86_64.pkg.tar.zst").touch()
        (self.chan / "kpmcore-26.08.3-1-x86_64.pkg.tar.zst.sig").touch()
        self.src("")

    def src(self, more):
        (self.t / "tmp/srcinfo").write_text("SRC=%s\n" % ("'" + (SRCINFO % ("%s", more)) + "'"))

    def build(self, **env):
        return self.sealed("bash", "/repo/tools/build-nyxus-channel.sh", "/tmp/ch", env={"NYXUS_DEVTOOLS_DIR": "/home/me/devtools", "TMPDIR": "/tmp", **env})

    def ran(self, name):
        return [c for c in self.calls() if c.split()[0] == name]

    def test_each_package_in_a_clean_chroot(self):
        r = self.build()
        self.assertEqual(r.returncode, 0, (r.stdout + r.stderr)[-2500:])
        self.assertEqual(len(self.ran("mkarchroot")), 1)
        self.assertRegex(self.ran("mkarchroot")[0], r"-C /home/me/devtools/pacman\.conf\.d/extra\.conf -M \S+x86_64\.conf \S+/root base-devel$")
        builds = self.ran("makechrootpkg")
        self.assertEqual(len(builds), 3)
        for b in builds:
            self.assertRegex(b, r"^makechrootpkg -c -r \S+ -l build -U nyxbuild\b")
        self.assertEqual([("kpmcore-26.08.3-1-x86_64.pkg.tar.zst" in b, ".sig" in b) for b in builds], [(True, False), (False, False), (False, False)], "only calamares, against the channel's kpmcore")
        self.assertEqual(sorted(p.name for p in self.chan.glob("*.zst")), ["calamares-1.0-1-x86_64.pkg.tar.zst", "kpmcore-26.08.3-1-x86_64.pkg.tar.zst", "nyxus-media-7.20261222-1-x86_64.pkg.tar.zst", "wlogout-1.0-1-x86_64.pkg.tar.zst"])
        self.assertEqual(list((self.t / "tmp").glob("nyxus-channel-chroot.*")), [], "the chroot is cleaned up")

    def test_the_names_go_behind_two_dashes(self):
        self.build()
        asked = self.ran("arch-nspawn")
        self.assertEqual(len(asked), 3)
        for a in asked:
            self.assertTrue(a.endswith("pacman -Sp --print-format %n -- cmake>=4.5.1 python libkpmcore.so=13-64 qt6-base"), a)

    def test_a_name_that_is_none_stops_it(self):
        for bad in ("--overwrite=*", "-U", "foo bar", "../x", "a;reboot", "$(id)", "https://x/y.pkg.tar.zst", "a>=1 --hookdir=/x", "/tmp/x"):
            self.src("\tdepends = %s\n" % bad)
            r = self.build()
            self.assertNotEqual(r.returncode, 0, bad)
            self.assertIn("not a package name", r.stderr, bad)
            self.assertEqual((self.ran("makechrootpkg"), self.ran("arch-nspawn")), ([], []), bad)

    def test_no_rights_for_the_build_user(self):
        self.build()
        self.assertEqual(self.ran("sudo"), [])
        self.assertEqual({c for c in self.ran("makepkg")}, {"makepkg --printsrcinfo"}, "never a build on this machine")
        code = "\n".join(ln for ln in BUILDER.read_text().split("\n") if not ln.lstrip().startswith("#"))
        for word in ("NOPASSWD", "makepkg -s", "> \"/etc/", "chmod 0440", "--skippgpcheck"):
            self.assertNotIn(word, code)
        for c in self.ran("runuser"):
            self.assertRegex(c, r"^runuser -u nyxbuild -- env HOME=/home/nyxbuild (git|gpg|makepkg) ")

    def test_a_link_in_a_cloned_repository_is_not_written_through(self):
        (self.t / "home/victim").write_text("mine")
        self.assertEqual(self.build().returncode, 0)
        self.assertEqual((self.t / "home/victim").read_text(), "mine")

    def test_it_stops_with_a_reason(self):
        self.assertIn("run it as root", self.build(FAKE_UID="1000").stderr)
        self.assertEqual(self.ran("mkarchroot"), [])
        (self.t / "tmp/missing").touch()
        self.assertIn("not in Arch's repositories", self.build().stderr)
        (self.t / "tmp/missing").unlink()
        (self.t / "tmp/fails").touch()
        self.assertIn("the clean build of calamares failed", self.build().stderr)
        self.assertEqual(self.ran("repo-add"), [], "a failed build is never indexed")
        (self.t / "tmp/fails").unlink()
        (self.chan / "kpmcore-26.08.3-1-x86_64.pkg.tar.zst").unlink()
        self.assertIn("needs exactly one kpmcore", self.build().stderr)
        (self.t / "bin/makechrootpkg").unlink()
        if not shutil.which("makechrootpkg"):
            self.assertIn("devtools is not installed", self.build().stderr)

    def test_the_old_grant_is_pointed_out(self):
        (self.t / "home/sudoers").write_text("x")
        r = self.sealed("bash", "/repo/tools/build-nyxus-channel.sh", "/tmp/ch", env={"NYXUS_DEVTOOLS_DIR": "/home/me/devtools", "TMPDIR": "/tmp"},
                        extra=("--dir", "/etc/sudoers.d", "--ro-bind", str(self.t / "home/sudoers"), "/etc/sudoers.d/nyxbuild"))
        self.assertEqual(r.returncode, 0, r.stderr[-1500:])
        self.assertIn("WARNING /etc/sudoers.d/nyxbuild", r.stdout)

    def test_a_complete_channel_needs_nothing(self):
        for n in ("calamares-1.0-1", "wlogout-1.0-1", "nyxus-media-7.20261222-1"):
            (self.chan / (n + "-x86_64.pkg.tar.zst")).touch()
        (self.chan / "nyxus-channel.db.tar.gz").touch()
        r = self.build(FAKE_UID="1000")
        self.assertEqual((r.returncode, self.ran("mkarchroot")), (0, []), r.stderr[-800:])


# ══ Lint ══════════════════════════════════════════════════════════════════════════════════════════════════════════════
class Lint(unittest.TestCase):
    def test_bash(self):
        for f in ("bin/nyxus-shell-path", "bin/nyxus-screenshot", "bin/nyxus-shell-restart", "bin/nyxus-lock-shell", "bin/nyxus-clipboard", "tools/build-nyxus-channel.sh"):
            r = subprocess.run(["bash", "-n", str(ROOT / f)], capture_output=True, text=True, timeout=20)
            self.assertEqual((r.returncode, os.access(ROOT / f, os.X_OK)), (0, True), f + r.stderr)

    def test_qmllint(self):
        if not (QT6 / "qmllint").exists():
            self.skipTest("Qt 6 qmllint is not installed")
        r = subprocess.run([str(QT6 / "qmllint"), "-I", str(QS), str(QS / "Store.qml"), str(QS / "storekit/StoreInstalled.qml")], capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, (r.stdout + r.stderr)[-3000:])


if __name__ == "__main__":
    unittest.main(verbosity=2 if "-v" in sys.argv else 1)
