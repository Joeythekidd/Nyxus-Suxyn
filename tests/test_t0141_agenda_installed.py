#!/usr/bin/env python3
"""T-0141, PRP-0090: the agenda module in opt/nyxus is the shell's, safe load and all, and Reminders starts from an installed layout.

The opt/ copy still read a damaged agenda.json as empty, and the next save wrote that over the person's events. It needs
nyxus_safe.py beside it: without it in the package Reminders would not start at all. So this installs opt/nyxus with the
package's own copy routine, puts it at /opt/nyxus in a box (bwrap; this machine's own is not used), and starts the real
wrapper and the real window in a headless compositor, in a throwaway home.

Run: python3 -B tests/test_t0141_agenda_installed.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, os, pathlib, shutil, subprocess, sys, unittest
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (throwaway rooms, stand-in programs)

TREE = pathlib.Path(os.environ.get("T141_TREE") or A.REPO)
EVENTS = {"items": [{"id": "e1", "kind": "event", "title": "Wedding", "due": "2099-05-01T10:00"}, {"id": "r1", "kind": "reminder", "title": "Call", "due": None}]}
BROKEN = b'{"items": [{"id": "e1", "title": "Wedd\xff\xfe'
DRIVE = """
import json, os, runpy, sys
sys.argv = ["/opt/nyxus/nyxus_reminders.py"]
m = runpy.run_path(sys.argv[0], run_name="reminders")
import nyxus_agenda, nyxus_safe
GLib, app, seen = m["GLib"], m["App"](), {}
def step():
    w = app.get_windows()[0]
    seen.update(mapped=w.get_mapped(), agenda=nyxus_agenda.__file__, safe=nyxus_safe.__file__, before=[i["title"] for i in nyxus_agenda.load_agenda()])
    w.entry.set_text("Buy milk")
    w._add()
    seen["after"] = [i["title"] for i in nyxus_agenda.load_agenda()]
    app.quit()
GLib.timeout_add(1500, step)
GLib.timeout_add(20000, app.quit)
app.run([])
print("SEEN " + json.dumps(seen))
"""

CLOSED = """
import json, os, runpy, sys
sys.argv = ["/opt/nyxus/nyxus_reminders.py"]
m = runpy.run_path(sys.argv[0], run_name="reminders")
import nyxus_agenda
from gi.repository import Gtk
GLib, app, seen, store = m["GLib"], m["App"](), {}, nyxus_agenda.STORE
def words(top):
    out, walk = [], [top]
    while walk:
        x = walk.pop()
        if isinstance(x, Gtk.Label) and x.get_visible(): out.append(x.get_text())
        c = x.get_first_child()
        while c: walk.append(c); c = c.get_next_sibling()
    return " | ".join(out)
def step():
    w = app.get_windows()[0]
    it = [i for i in nyxus_agenda.load_agenda() if i["id"] == "r1"][0]
    sheet = m["EditSheet"](w, it, w._rebuild); sheet.present()
    os.chmod(store, 0)
    w._rebuild(); seen["looks"] = words(w)
    w.entry.set_text("Buy milk"); w._add(); seen["add"], seen["typed"] = words(w), w.entry.get_text()
    w._delete(None, it); seen["delete"] = words(w)
    w._snooze(None, it, 10, Gtk.Popover()); seen["snooze"] = words(w)
    sheet.title.set_text("Call Ana"); sheet._save(); seen["sheet"], seen["sheet_up"] = words(sheet), sheet.get_visible()
    os.chmod(store, 0o600)
    w._add(); seen["after"], seen["free"] = [i["title"] for i in nyxus_agenda.load_agenda()], words(w)
    app.quit()
GLib.timeout_add(1500, step)
GLib.timeout_add(20000, app.quit)
app.run([])
print("SEEN " + json.dumps(seen))
"""


class Copies(unittest.TestCase):
    def test_one_implementation(self):
        for n in ("nyxus_agenda.py", "nyxus_safe.py"):
            self.assertTrue((TREE / "opt/nyxus" / n).exists(), "opt/nyxus/%s is missing" % n)
            self.assertEqual((TREE / "opt/nyxus" / n).read_bytes(), (TREE / "quickshell" / n).read_bytes(), "the two copies of %s differ" % n)
        r = subprocess.run(["sh", str(TREE / "scripts/check-agenda-sync.sh")], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)


class Installed(unittest.TestCase):
    def setUp(self):
        self.bwrap, self.cage = A.real("bwrap"), A.real("cage")
        if not (self.bwrap and self.cage):
            self.skipTest("needs bwrap and cage")
        room = A.room("t141i")
        self.w = room.__enter__()
        self.addCleanup(room.__exit__, None, None, None)
        self.opt = self.w / "pkg/opt/nyxus"
        (self.w / "src").mkdir()
        (self.w / "src/nyxus").symlink_to(TREE)
        r = subprocess.run(["bash", "-euc", 'source "$1"; srcdir="$2"; nyxus_copy_tree opt/nyxus "$3"', "-", str(TREE / "packaging/common.sh"), str(self.w / "src"), str(self.opt)],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        for n in ("nyxus-reminders", "nyxus-app-guard.sh"):
            shutil.copy2(TREE / "bin" / n, self.w / "bin" / n)
        A.link(self.w, "bash", "sh", "env", "python3", "readlink", "dirname", "cat")
        A.stub(self.w, "notify-send")
        self.store = self.w / "h/.config/nyxus/agenda.json"
        self.store.write_bytes(BROKEN)
        self.store.with_name("agenda.json.bak").write_text(json.dumps(EVENTS))

    def box(self, *cmd, secs=40):
        e = A.env(self.w, WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1", GSK_RENDERER="cairo", GDK_BACKEND="wayland", GTK_A11Y="none")
        return subprocess.run([self.bwrap, "--dev-bind", "/", "/", "--ro-bind", str(self.opt), "/opt/nyxus", "--unshare-pid", "--proc", "/proc", "--die-with-parent", "--chdir", str(self.w),
                               "--", A.real("timeout"), "-k", "3", str(secs), self.cage, "--", *map(str, cmd)], env=e, capture_output=True, text=True, timeout=secs + 20)

    def test_the_window_reads_and_saves_safely(self):
        if not pathlib.Path("/opt/nyxus").is_dir():
            self.skipTest("no /opt/nyxus here to put the stage on")
        (self.w / "drive.py").write_text(DRIVE)
        r = self.box("python3", self.w / "drive.py")
        seen = [json.loads(ln[5:]) for ln in r.stdout.splitlines() if ln.startswith("SEEN ")]
        self.assertTrue(seen and seen[0], (r.returncode, r.stdout[-500:], r.stderr[-1500:]))
        s = seen[0]
        self.assertTrue(s["mapped"])
        self.assertEqual((s["agenda"], s["safe"]), ("/opt/nyxus/nyxus_agenda.py", "/opt/nyxus/nyxus_safe.py"))
        self.assertEqual((s["before"], s["after"]), (["Wedding", "Call"], ["Wedding", "Call", "Buy milk"]))
        self.assertEqual([i["title"] for i in json.loads(self.store.read_text())["items"]], s["after"], "nothing of the person's agenda is lost")
        self.assertEqual([p.read_bytes() for p in self.store.parent.glob("agenda.json.corrupt-*")], [BROKEN], "the damaged file is kept")

    def test_an_agenda_that_can_not_be_read(self):
        """PRP-0346: the window says so, for the list and for each change, and keeps what was typed."""
        if not pathlib.Path("/opt/nyxus").is_dir() or os.getuid() == 0:
            self.skipTest("no /opt/nyxus here to put the stage on, or root")
        self.store.write_text(json.dumps(EVENTS))
        (self.w / "closed.py").write_text(CLOSED)
        r = self.box("python3", self.w / "closed.py")
        seen = [json.loads(ln[5:]) for ln in r.stdout.splitlines() if ln.startswith("SEEN ")]
        self.assertTrue(seen and "free" in seen[0], (r.returncode, r.stdout[-500:], r.stderr[-1500:]))
        s = seen[0]
        self.assertIn("~/.config/nyxus/agenda.json can not be read", s["looks"])
        self.assertNotIn("Nothing here", s["looks"])
        for k in ("add", "delete", "snooze", "sheet"):
            self.assertIn("Not saved.", s[k], k)
            self.assertIn("agenda.json", s[k], k)
        self.assertEqual((s["typed"], s["sheet_up"]), ("Buy milk", True), "what was typed stays")
        self.assertEqual(s["after"], ["Wedding", "Call", "Buy milk"], "and is saved once the file can be read again, beside all the rest")
        self.assertNotIn("Not saved", s["free"])

    def test_the_wrapper_starts_it(self):
        if not pathlib.Path("/opt/nyxus").is_dir():
            self.skipTest("no /opt/nyxus here to put the stage on")
        r = self.box(self.w / "bin/nyxus-reminders", secs=6)
        self.assertEqual(r.returncode, 124, "it was still running when the time was up: " + r.stderr[-1500:])
        self.assertNotIn("Traceback", r.stderr)
        self.assertEqual(json.loads(self.store.read_text()), EVENTS, "it read the agenda and the backup is back")


if __name__ == "__main__":
    unittest.main(warnings="ignore")
