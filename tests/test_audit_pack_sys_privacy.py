"""T-0096: eight findings of the V2 audit about the system and privacy. Run: python3 tests/test_audit_pack_sys_privacy.py

  A8   nyxus-undo, SetPageRecovery   a restore keeps passwords, saved networks and program data, and says so
  B7   nyxus-undo                    pacman's lock is held through a restore, and a slow restore is never killed
  C7   nyxus-selfcheck               a kernel signed for Secure Boot is not a stale kernel
  C8   nyxus-hibernate               no Hibernate after an update replaced the kernel
  C11  nyxus_doctor                  an undone or failed update is not a failed backup
  D1   nyxus-doh                     "on" only when programs really ask the encrypted resolver
  D6   polkit-io.py                  a password prompt shows nothing a program can make up about itself
  D8   nyxus-lock-weather            no place, or no permission: nobody is asked

The real tools run here as an ordinary user against folders in a temporary directory, through their own test hooks.
The snapper stand-in really reverts files between folders, with the same rules as snapper 0.13.2 (read from its source).

SEALED PATH: PATH holds the stand-ins, links to plain tools, and a CANARY for every tool that could touch the computer
(it writes the call down and fails). Never /usr/bin. A test fails when a canary was reached.
"""
import ast
import importlib.util
import json
import os
import random
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
UNDO, SELFCHECK, HIBERNATE = ROOT / "bin/nyxus-undo", ROOT / "bin/nyxus-selfcheck", ROOT / "bin/nyxus-hibernate"
DOH, WEATHER = ROOT / "bin/nyxus-doh", ROOT / "bin/nyxus-lock-weather"
PAGE = ROOT / "quickshell/SetPageRecovery.qml"

DANGEROUS = ("sudo", "pkexec", "run0", "doas", "su", "pacman", "systemctl", "loginctl", "snapper", "btrfs", "mkinitcpio",
             "grub-mkconfig", "grub-install", "firewall-cmd", "rfkill", "nmcli", "bluetoothctl", "busctl", "gdbus",
             "dbus-send", "reboot", "shutdown", "poweroff", "mount", "umount", "swapon", "swapoff", "resolvectl",
             "curl", "wget", "notify-send", "nyxus-update", "nyxus-undo", "dkms", "sbctl")
TOOLS = ("sh", "bash", "env", "cat", "date", "mkdir", "dirname", "basename", "sed", "realpath", "od", "tr", "mktemp", "cp",
         "mv", "rm", "ln", "id", "head", "tail", "grep", "cut", "stat", "readlink", "find", "sleep", "awk", "cmp", "touch",
         "timeout", "install", "chmod", "sort", "wc", "jq", "findmnt", "python3")


def script(path: Path, text: str) -> str:
    path.write_text(text)
    path.chmod(0o755)
    return str(path)


def load(path: Path, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class Sealed(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="t0096-")
        self.t = Path(self.tmp.name)
        self.stubs, tools, canary = self.t / "stubs", self.t / "tools", self.t / "canary"
        self.home = self.t / "homedir"
        for d in (self.stubs, tools, canary, self.home):
            d.mkdir()
        self.log, self.hits = self.t / "calls.log", self.t / "canary.log"
        self.log.touch()
        for name in DANGEROUS:
            script(canary / name, '#!/bin/sh\necho "%s $*" >> "%s"\nexit 97\n' % (name, self.hits))
        for name in TOOLS:
            real = sys.executable if name == "python3" else shutil.which(name, path=os.defpath + ":/usr/bin")
            self.assertTrue(real, name + " is needed to run this test")
            os.symlink(real, tools / name)
        self.path = "%s:%s:%s" % (self.stubs, tools, canary)

    def tearDown(self):
        hits = self.hits.read_text() if self.hits.exists() else ""
        for dirpath, dirs, _files in os.walk(self.t):
            for d in dirs:
                if not os.path.islink(os.path.join(dirpath, d)):
                    os.chmod(os.path.join(dirpath, d), 0o755)
        self.tmp.cleanup()
        self.assertEqual(hits, "", "a tool that touches the real computer was reached")

    def env(self, **kw):
        return dict(PATH=self.path, HOME=str(self.home), TMPDIR=str(self.t), LC_ALL="C.UTF-8", PYTHONDONTWRITEBYTECODE="1",
                    DBUS_SYSTEM_BUS_ADDRESS="unix:path=/nonexistent", DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent",
                    **{k: str(v) for k, v in kw.items()})

    def run_(self, *argv, env=None, timeout=60):
        return subprocess.run([str(a) for a in argv], env=env or self.env(), capture_output=True, text=True,
                              errors="surrogateescape", stdin=subprocess.DEVNULL, timeout=timeout, cwd=self.t)

    def calls(self):
        return self.log.read_text().splitlines()

    def put(self, base: Path, files: dict):
        for name, text in files.items():
            p = os.fsencode(str(base) + name)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as fh:
                fh.write(text if isinstance(text, bytes) else text.encode())

    def read(self, base: Path, name: str):
        try:
            with open(os.fsencode(str(base) + name), "rb") as fh:
                return fh.read().decode()
        except FileNotFoundError:
            return None


# ── nyxus-undo (A8, B7) ──────────────────────────────────────────────────────────────────────────────────────────────
FAKE_SNAPPER = r'''#!%(python)s -IB
"""snapper 0.13.2 as far as nyxus-undo uses it: snapshots are folders, 0 is the live system."""
import csv, json, os, shutil, sys, time
T = %(t)r
LIVE, LOCK = T + "/live", T + "/live/var/lib/pacman/db.lck"
for stream in (sys.stdin, sys.stdout, sys.stderr):
    stream.reconfigure(errors="surrogateescape")
argv = sys.argv[1:]
snaps = json.load(open(T + "/snaps.json"))
def flag(name):
    try: return open(T + "/" + name).read()
    except OSError: return ""
def note(what):
    with open(T + "/calls.log", "a", errors="surrogateescape") as fh:
        fh.write("%%s lock=%%d\n" %% (what, os.path.lexists(LOCK)))
def tree(n):
    top, out = (LIVE if n == 0 else "%%s/snaps/%%d" %% (T, n)), {}
    for d, dirs, files in os.walk(top):
        for x in dirs: out[(d + "/" + x)[len(top):]] = None
        for x in files:
            p = d + "/" + x
            out[p[len(top):]] = open(p, "rb").read() if os.access(p, os.R_OK) else b""
    return out
def compare(spec):
    a, b = (int(x) for x in spec.split(".."))
    old, new = tree(a), tree(b)
    rows = []
    for p in sorted(set(old) | set(new)):
        code = "-" if p not in new else "+" if p not in old else "." if old[p] == new[p] else \
               "t" if (old[p] is None) != (new[p] is None) else "c"
        if code != ".": rows.append((code, p))
    return rows, old
cmd = [a for a in argv if a in ("list-configs", "list", "status", "create", "undochange")][0]
if cmd == "list-configs":
    print("config\nroot")
elif cmd == "list":
    cols = argv[argv.index("--columns") + 1].split(",")
    w = csv.writer(sys.stdout); w.writerow(cols)
    for s in snaps: w.writerow([s.get(c, "") for c in cols])
elif cmd == "status":
    note("status " + argv[-1])
    for code, p in compare(argv[-1])[0]: print("%%s..... %%s" %% (code, p))
elif cmd == "create":
    note("create")
    time.sleep(float(flag("slow-create") or 0))
    if flag("no-space"): print("Creating snapshot failed.", file=sys.stderr); sys.exit(1)
    n = max(s["number"] for s in snaps) + 1
    for p, data in sorted(tree(0).items()):
        q = "%%s/snaps/%%d%%s" %% (T, n, p)
        if data is None: os.makedirs(q, exist_ok=True)
        else:
            os.makedirs(os.path.dirname(q), exist_ok=True)
            open(q, "wb").write(data)
    snaps.append({"number": n, "type": "single", "date": "2026-12-22 05:00:00", "description": "before undo"})
    json.dump(snaps, open(T + "/snaps.json", "w"))
    print(n)
elif cmd == "undochange":
    note("undochange " + " ".join(argv[argv.index("undochange") + 1:]))
    rows, old = compare(argv[-1])
    if "--input" in argv:
        want = [x for x in open(argv[argv.index("--input") + 1], errors="surrogateescape").read().split("\n") if x]
        for p in want:
            if p not in dict((b, a) for a, b in rows):
                print("File '%%s' not found." %% p, file=sys.stderr); sys.exit(1)
        rows = [r for r in rows if r[1] in set(want)]
    fail = flag("fail").split("\n")
    todo = [r for r in rows if r[0] in "-ct"] + [r for r in reversed(rows) if r[0] == "+"]
    for i, (code, p) in enumerate(todo):
        if i == len(todo) // 2:
            open(T + "/half-way", "w").close()
            time.sleep(float(flag("slow") or 0))
            if flag("die"): print("IO error", file=sys.stderr); sys.exit(1)
        if p in fail:
            print("failed to %%s %%s" %% ({"-": "create", "+": "delete"}.get(code, "modify"), p), file=sys.stderr); continue
        q = LIVE + p
        if code == "+":
            try: os.rmdir(q) if os.path.isdir(q) else os.remove(q)
            except OSError: print("failed to delete " + p, file=sys.stderr)
        elif old[p] is None: os.makedirs(q, exist_ok=True)
        else:
            os.makedirs(os.path.dirname(q), exist_ok=True)
            open(q, "wb").write(old[p])
    print("create:%%d modify:%%d delete:%%d" %% tuple(sum(r[0] in c for r in rows) for c in ("-", "ct", "+")))
'''

ACCOUNTS = ("/etc/passwd", "/etc/shadow", "/etc/group", "/etc/gshadow", "/etc/subuid", "/etc/subgid")
WIFI = "/etc/NetworkManager/system-connections/"
ODD_NAMES = ("/usr/share/two words ", "/usr/share/Gr\u00fc\u00dfe.txt", "/usr/share/byte\udcff")
# what is different between restore point 5 and now, and must go back
GOES_BACK = ("/etc/app.conf", "/etc/NetworkManager/NetworkManager.conf", "/usr/bin/app", "/var/lib/pacman/local/app-1/desc",
             "/var/lib/dkms/nvidia", "/var/lib/nyxus/update/last.json", "/opt/tool", "/root/notes") + ODD_NAMES
# different as well, and must stay
STAYS = ACCOUNTS + ("/etc/shadow-", "/var/lib/bluetooth/pairing", "/var/lib/fprint/finger", "/var/lib/sbctl/keys/db.key",
                    "/home/someone/letter.txt")


class Undo(Sealed):
    def setUp(self):
        super().setUp()
        self.live, self.point = self.t / "live", self.t / "snaps/5"
        self.lock = self.live / "var/lib/pacman/db.lck"
        self.put(self.point, {p: "then" for p in GOES_BACK + STAYS})
        self.put(self.point, {WIFI + "Forgotten.nmconnection": "then", "/usr/bin/same": "same"})
        self.put(self.live, {p: "now" for p in GOES_BACK + STAYS if "app-1" not in p})
        self.put(self.live, {WIFI + "Cafe.nmconnection": "now", "/usr/bin/same": "same", "/usr/bin/added": "now",
                             "/usr/share/addeddir/file": "now", "/var/lib/pacman/local/app-2/desc": "now",
                             "/var/lib/newservice/db": "now"})
        (self.t / "snaps.json").write_text(json.dumps(
            [{"number": 5, "type": "single", "date": "2026-12-20 10:00:00", "description": "timeline"}]))
        script(self.stubs / "snapper", FAKE_SNAPPER % {"python": sys.executable, "t": str(self.t)})
        script(self.stubs / "findmnt", '#!/bin/sh\necho "/dev/sda2[/@] /@ btrfs"\n')
        script(self.stubs / "mkinitcpio", '#!/bin/sh\n[ -e "%s" ] && l=1 || l=0\necho "mkinitcpio $* lock=$l" >> "%s"\n'
               % (self.lock, self.log))
        (self.t / "proc").mkdir()
        self.e = self.env(NYXUS_UNDO_PACMAN_LOCK=self.lock, NYXUS_UNDO_PROC=self.t / "proc",
                          NYXUS_UNDO_PACMAN_LOG=self.t / "pacman.log", NYXUS_UNDO_LOG=self.t / "undo.log")

    def undo(self, verb, *more, pair="5..0", json_=True, env=None):
        argv = [sys.executable, "-I", "-B", UNDO, verb, "--pair", pair, *more] + (["--json"] if json_ else [])
        r = self.run_(*argv, env=env or self.e)
        return (r, json.loads(r.stdout)) if json_ else (r, r.stdout)

    def apply(self, **kw):
        return self.undo("apply", "--confirm", **kw)

    def state(self):
        return {str(p.relative_to(self.live)): p.read_bytes() for p in self.live.rglob("*") if p.is_file()
                and p != self.lock}

    def test_a8_the_fixture_is_dangerous(self):
        """Without a list, the way it was called before, the same restore brings the old password back."""
        self.run_(self.stubs / "snapper", "-c", "root", "undochange", "5..0")
        self.assertEqual(self.read(self.live, "/etc/shadow"), "then")
        self.assertIsNone(self.read(self.live, WIFI + "Cafe.nmconnection"))
        self.assertEqual(self.read(self.live, "/var/lib/bluetooth/pairing"), "then")

    def test_a8_restore_keeps_accounts_networks_and_state(self):
        r, v = self.apply()
        self.assertEqual((r.returncode, v["ok"], v["headline"]), (0, True, "Undone."), r.stdout + r.stderr)
        for p in STAYS:
            self.assertEqual(self.read(self.live, p), "now", p + " must stay as it is now")
        self.assertEqual(self.read(self.live, WIFI + "Cafe.nmconnection"), "now", "a network saved since then is not forgotten")
        self.assertIsNone(self.read(self.live, WIFI + "Forgotten.nmconnection"), "a network forgotten since then stays forgotten")
        self.assertEqual(self.read(self.live, "/var/lib/newservice/db"), "now", "a new program's data stays, folder included")
        for p in GOES_BACK:
            self.assertEqual(self.read(self.live, p), "then", p + " must go back")
        for p in ("/usr/bin/added", "/usr/share/addeddir/file", "/var/lib/pacman/local/app-2/desc"):
            self.assertIsNone(self.read(self.live, p), p + " was added since then")
        self.assertFalse((self.live / "usr/share/addeddir").exists())
        self.assertEqual(v["not_restored"], [])

    def test_a8_every_undochange_gets_a_list(self):
        self.apply()
        undo = [c for c in self.calls() if c.startswith("undochange")]
        self.assertEqual(len(undo), 1)
        # against the safety snapshot (6), which cannot change while it is compared, and not against the live system
        self.assertRegex(undo[0], r"^undochange --input \S+ 5\.\.6 lock=1$")
        self.assertEqual([p for p in self.t.glob("nyxus-undo-*")], [], "the list file is cleaned up")

    def test_a8_preview_lists_what_stays(self):
        before = self.state()
        _r, v = self.undo("preview")
        kept = {k["id"]: k for k in v["plan"]["kept"]}
        self.assertEqual(list(kept), ["accounts", "networks", "state", "home"])
        self.assertEqual(kept["accounts"]["where"], list(ACCOUNTS))
        self.assertEqual(kept["accounts"]["changed"], 7)                 # the six and /etc/shadow-
        self.assertEqual((kept["networks"]["where"], kept["networks"]["changed"]), ([WIFI.rstrip("/")], 2))
        self.assertEqual(kept["state"]["where"], ["/var/lib"])
        self.assertIn("/var/lib/pacman", kept["state"]["goes_back"])
        shown = {s["path"] for s in v["plan"]["sample"]}
        self.assertFalse(shown & set(STAYS), "a kept file is not announced as one that goes back")
        self.assertNotIn("_back", v["plan"])
        _r, text = self.undo("preview", json_=False)
        for p in ACCOUNTS + (WIFI.rstrip("/"), "/var/lib"):
            self.assertIn(p, text.split("stays as it is now:")[1])
        self.assertEqual(self.state(), before, "a preview changes nothing")
        self.assertFalse([c for c in self.calls() if not c.startswith("status")])

    def test_a8_undoing_one_update_keeps_them_too(self):
        (self.t / "snaps.json").write_text(json.dumps([
            {"number": 5, "type": "pre", "date": "2026-12-20 10:00:00"},
            {"number": 6, "type": "post", "pre-number": 5, "date": "2026-12-20 10:01:00", "description": "pacman -Syu"}]))
        shutil.copytree(self.live, self.t / "snaps/6")
        r, v = self.apply(pair="5..6")
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertEqual(self.read(self.live, "/etc/shadow"), "now")
        self.assertEqual(self.read(self.live, "/usr/bin/app"), "then")

    def test_b7_lock_is_held_from_the_snapshot_to_the_initramfs(self):
        self.put(self.point, {"/usr/lib/modules/6.1/pkgbase": "linux"})
        r, v = self.apply()
        self.assertEqual(r.returncode, 0, r.stdout)
        steps = [c for c in self.calls() if not c.startswith("status 5..0")]
        self.assertEqual([c.split()[0] for c in steps], ["create", "status", "undochange", "mkinitcpio"])
        self.assertTrue(all(c.endswith("lock=1") for c in steps), steps)
        self.assertFalse(self.lock.exists(), "released afterwards, so the next update can run")
        self.assertEqual((v["pacman_lock"], v["stale_lock"]), ("", ""))

    def hold(self, name="libalpm-user", comm="pamac"):
        """A running process that has the lock open, the way libalpm holds it, under a scratch /proc."""
        self.lock.touch()
        code = "import sys, time; f = open(%r, 'r+'); print('held', flush=True); time.sleep(60)" % str(self.lock)
        p = subprocess.Popen([sys.executable, "-c", code, name], stdout=subprocess.PIPE, text=True)
        self.addCleanup(lambda: (p.kill(), p.wait(), p.stdout.close()))
        self.assertEqual(p.stdout.readline(), "held\n")
        d = self.t / "proc" / str(p.pid)
        d.mkdir()
        (d / "comm").write_text(comm + "\n")
        for part in ("fd", "cmdline"):
            os.symlink("/proc/%d/%s" % (p.pid, part), d / part)

    def test_b7_somebody_else_holds_the_lock(self):
        self.hold()
        before = self.state()
        r, v = self.apply()
        self.assertEqual((r.returncode, v["refusal"]), (26, "pacman-busy"))
        self.assertTrue(self.lock.exists(), "a lock that is in use is left alone")
        self.assertEqual(self.state(), before)
        self.assertFalse([c for c in self.calls() if not c.startswith("status")], "not even a snapshot was made")

    def test_b7_another_restore_is_running(self):
        d = self.t / "proc/4242"
        (d / "fd").mkdir(parents=True)
        self.lock.touch()
        os.symlink(self.lock, d / "fd/3")
        (d / "comm").write_text("python3\n")
        (d / "cmdline").write_bytes(b"/usr/bin/python3\0-I\0/usr/local/bin/nyxus-undo\0apply\0")
        r, v = self.apply()
        self.assertEqual((r.returncode, v["refusal"]), (27, "undo-running"))
        self.assertTrue(self.lock.exists())

    def test_b7_pacman_is_starting(self):
        (self.t / "proc/77").mkdir()
        (self.t / "proc/77/comm").write_text("pacman\n")
        r, v = self.apply()
        self.assertEqual((r.returncode, v["refusal"], self.lock.exists()), (26, "pacman-busy", False))

    def test_b7_leftover_lock_is_cleared(self):
        self.lock.touch()
        _r, v = self.undo("preview")
        self.assertTrue(v["plan"]["stale_lock"])
        r, v = self.apply()
        self.assertEqual((r.returncode, v["stale_lock"], self.lock.exists()), (0, "removed", False), r.stdout)

    def test_b7_lock_cannot_be_taken(self):
        self.lock.parent.chmod(0o555)
        if os.access(self.lock.parent, os.W_OK):
            self.skipTest("root can write everywhere")
        r, v = self.apply()
        self.lock.parent.chmod(0o755)
        self.assertEqual((r.returncode, v["refusal"]), (28, "lock-failed"))
        self.assertEqual(self.read(self.live, "/usr/bin/app"), "now")

    def test_b7_a_slow_restore_reports_and_finishes(self):
        (self.t / "slow").write_text("2")
        r, v = self.apply(env=dict(self.e, NYXUS_UNDO_STILL_S="0.4"))
        self.assertEqual((r.returncode, v["ok"]), (0, True), r.stdout)
        self.assertGreaterEqual(r.stderr.count("still running"), 3, r.stderr)
        self.assertIn("still running", (self.t / "undo.log").read_text())
        self.assertEqual(self.read(self.live, "/usr/bin/app"), "then")

    def test_b7_no_time_limit_on_the_restore(self):
        tree = ast.parse(UNDO.read_text())
        fns = {n.name: ast.unparse(n) for n in tree.body if isinstance(n, ast.FunctionDef)}
        self.assertIn("_run_to_the_end([", fns["_run_undochange"])
        self.assertNotIn("timeout", fns["_run_undochange"])
        self.assertFalse(re.search(r"\.(kill|terminate|send_signal)\(", fns["_run_to_the_end"]))
        users = [n for n, src in fns.items() if "'undochange'" in src]
        self.assertEqual(users, ["_run_undochange"], "one place runs undochange")

    def start_apply(self):
        return subprocess.Popen([sys.executable, "-I", "-B", str(UNDO), "apply", "--confirm", "--json", "--pair", "5..0"],
                                env=self.e, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)

    def wait_for(self, what):
        end = time.time() + 30
        while not what():
            self.assertLess(time.time(), end, "timed out")
            time.sleep(0.02)

    def test_b7_closing_the_window_does_not_stop_it_half_way(self):
        (self.t / "slow").write_text("1.5")
        for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
            (self.t / "half-way").unlink(missing_ok=True)
            self.put(self.live, {p: "now" for p in GOES_BACK})
            p = self.start_apply()
            self.wait_for((self.t / "half-way").exists)
            os.killpg(p.pid, sig)                       # the tool and the snapper it started
            out, _err = p.communicate(timeout=30)
            self.assertEqual((p.returncode, json.loads(out)["ok"]), (0, True), sig)
            for name in GOES_BACK:
                self.assertEqual(self.read(self.live, name), "then", (sig, name))
            self.assertFalse(self.lock.exists())

    def test_b7_stopped_before_it_changes_anything(self):
        (self.t / "slow-create").write_text("20")
        p = self.start_apply()
        self.wait_for(lambda: "create" in self.log.read_text())
        p.terminate()
        p.communicate(timeout=30)
        self.assertNotEqual(p.returncode, 0)
        self.assertFalse(self.lock.exists(), "the lock does not stay behind")
        self.assertEqual(self.read(self.live, "/usr/bin/app"), "now")

    def test_b7_no_safety_snapshot_no_restore(self):
        (self.t / "no-space").write_text("1")
        before = self.state()
        r, v = self.apply()
        self.assertEqual((r.returncode, v["refusal"], self.state() == before, self.lock.exists()),
                         (18, "snapshot-failed", True, False))

    def test_b7_failure_offers_the_way_back(self):
        (self.t / "die").write_text("1")
        before = self.state()
        r, v = self.apply()
        self.assertEqual((r.returncode, v["refusal"], v["safety_snapshot"]), (19, "undo-failed", "6"))
        self.assertNotEqual(self.state(), before, "it did stop half-way")
        self.assertFalse(self.lock.exists())
        (self.t / "die").unlink()
        r, v = self.apply(pair="6..0")                  # what the page's one button runs
        self.assertEqual((r.returncode, v["ok"]), (0, True), r.stdout)
        self.assertEqual(self.state(), before, "everything is as it was before the restore")

    def test_b7_some_files_failed_is_not_undone(self):
        """snapper goes on after a file it could not do and exits 0."""
        (self.t / "fail").write_text("/usr/bin/app")
        r, v = self.apply()
        self.assertEqual((r.returncode, v["ok"], v["refusal"]), (19, False, "undo-incomplete"))
        self.assertIn("/usr/bin/app", v["detail"])
        self.assertEqual(v["safety_snapshot"], "6")
        (self.t / "fail").write_text("/usr/bin/added")  # could not be removed: said, but the restore is complete
        self.put(self.live, {"/usr/bin/added": "now"})
        r, v = self.apply()
        self.assertEqual((r.returncode, v["ok"], v["not_removed"]), (0, True, ["/usr/bin/added"]), r.stdout)

    def test_every_refusal_has_its_own_exit_code(self):
        mod = load_undo()
        codes = [c for c, _h, _d in mod.REFUSALS.values()]
        self.assertEqual(len(codes), len(set(codes)))
        self.assertIn("still running", mod.REFUSALS["undo-running"][1])


def load_undo():
    from importlib.machinery import SourceFileLoader
    spec = importlib.util.spec_from_loader("nyxus_undo", SourceFileLoader("nyxus_undo", str(UNDO)))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class RecoveryPage(unittest.TestCase):
    page = PAGE.read_text(encoding="utf-8")

    def test_a8_page_says_what_stays_from_the_engine(self):
        self.assertIn("model: page.keptRows(page.plan)", self.page)
        for group in ("accounts", "networks", "state"):
            self.assertIn('k.id === "%s"' % group, self.page)
        # an engine that does not report it does not keep it either, and the page must not promise it
        self.assertRegex(self.page, r"plan\.kept \? plan\.kept\.filter\(.*\) : \[\{ id: \"older\" \}\]")
        self.assertIn('modelData.id === "older" ? "warn"', self.page)
        self.assertIn('k.id === "older" ? qsTr("This goes back as well")', self.page)
        self.assertNotIn("Every system file goes back", self.page)

    def test_a8_page_shows_the_whole_first_sentence(self):
        """A row shows one line, up to the first full stop: what has to be read must fit in it."""
        body = re.search(r"function keptText\(k\) \{.*?\n    \}", self.page, re.S).group(0)
        texts = [t for t in re.findall(r'qsTr\("((?:[^"\\]|\\.)*)"', body) if "%1" not in t and "1 file" not in t]
        self.assertEqual(len(texts), 4)
        for text in texts:
            self.assertLessEqual(len(text.split(". ")[0]), 95, text)

    def test_a8_page_knows_every_group_the_engine_reports(self):
        ids = {g[0] for g in load_undo().KEPT_GROUPS}
        self.assertEqual(ids, {"accounts", "networks", "state", "home"})
        self.assertIn('return k.id !== "home"', self.page)               # home has its own row, "What will not change"
        self.assertIn("everything else in your home folder stay exactly as they are", self.page)

    def test_b7_page_never_stops_a_restore(self):
        start = re.search(r"function startApply\(pre, post\) \{.*?\n    \}", self.page, re.S).group(0)
        self.assertNotIn("timeout", start)
        self.assertIn('"/usr/bin/pkexec", "nyxus-undo"', start)
        self.assertNotRegex(self.page, r"applyProc\.running = false")
        self.assertRegex(self.page, r"Still working after %1 minutes")

    def test_b7_page_offers_the_safety_snapshot(self):
        self.assertRegex(self.page, r"function applyWayBack\(\) \{ if \(page\.wayBack !== 0\) page\.startApply\(page\.wayBack, 0\); \}")
        self.assertIn("onClicked: page.applyWayBack()", self.page)
        for key in ("undo-failed", "undo-incomplete", "initramfs-failed"):
            self.assertIn('"%s"' % key, self.page)
        # the shared button says "Done" when its work ends, also when that failed
        for call in ("page.applyRestore()", "page.applyWayBack()"):
            self.assertRegex(self.page, r"doneText: text\b[^\n]*\n\s+onClicked: " + re.escape(call))

    def test_b7_no_answer_is_not_nothing_changed(self):
        end = self.page[self.page.index("id: applyProc"):self.page.index("Timer { interval: 1260000")]
        self.assertEqual(end.count("page.exitText(code)"), 1, "only a closed password prompt means nothing was changed")
        self.assertIn("some system files may already have gone back", end)


# ── kernels (C7, C8) ─────────────────────────────────────────────────────────────────────────────────────────────────
PE = 0x40


def kernel(version, size=20003, seed=0):
    """A file with the two headers the tools read: PE32+ (what gets signed) and the x86 boot header (the version)."""
    b = bytearray(random.Random("%s %d" % (version, seed)).randbytes(size))         # an odd size: signing has to fill it up
    b[0:2], b[0x3C:0x40] = b"MZ", PE.to_bytes(4, "little")
    b[PE:PE + 4], b[PE + 24:PE + 26] = b"PE\0\0", (0x20B).to_bytes(2, "little")
    b[PE + 88:PE + 92], b[PE + 168:PE + 176] = bytes(4), bytes(8)
    b[0x202:0x206], b[0x20E:0x210] = b"HdrS", (0x100).to_bytes(2, "little")
    text = ("%s (nyxus@test) #1 SMP" % version).encode() + b"\0"
    b[0x300:0x300 + len(text)] = text
    return bytes(b)


def signed(data, checksum=True):
    """What sbctl and sbsign do to it: fill up to 8 bytes, add the certificate at the end, say where in the header."""
    b = bytearray(data + bytes(-len(data) % 8))
    cert = b"\xb0\x05\x00\x00\x00\x02\x02\x00" + b"\x5a" * 1448
    b[PE + 168:PE + 176] = len(b).to_bytes(4, "little") + len(cert).to_bytes(4, "little")
    if checksum:
        b[PE + 88:PE + 92] = b"\x12\x34\x56\x78"
    return bytes(b) + cert


class SelfCheck(Sealed):
    VER = "6.1.0-arch1-1"

    def setUp(self):
        super().setUp()
        self.r = self.t / "root"
        self.now = int(time.time())
        self.put(self.r, {"/usr/lib/modules/%s/pkgbase" % self.VER: "linux\n",
                          "/usr/lib/modules/%s/vmlinuz" % self.VER: kernel(self.VER),
                          "/boot/vmlinuz-linux": kernel(self.VER), "/boot/initramfs-linux.img": "image",
                          "/boot/grub/grub.cfg": "linux /boot/vmlinuz-linux root=UUID=x\n",
                          "/etc/greetd/config.toml": '[default_session]\ncommand = "nyxus-greeter"\n',
                          "/var/lib/pacman/local/linux-6.1.0.arch1-1/desc":
                              "%%NAME%%\nlinux\n\n%%INSTALLDATE%%\n%d\n\n" % (self.now - 1000)})
        self.age("/boot/vmlinuz-linux", 990)
        self.age("/boot/initramfs-linux.img", 980)      # built right after the kernel was installed
        script(self.stubs / "yes-ctl", "#!/bin/sh\nexit 0\n")

    def age(self, name, seconds):
        os.utime(str(self.r) + name, (self.now - seconds,) * 2)

    def check(self):
        r = self.run_("bash", SELFCHECK, "--json", env=self.env(
            NYXUS_SELFCHECK_ROOT=self.r, NYXUS_SELFCHECK_SYSTEMCTL=self.stubs / "yes-ctl", NYXUS_SELFCHECK_VERIFY="none",
            NYXUS_SELFCHECK_DKMS="none", NYXUS_SELFCHECK_SNAPPER="none"))
        v = json.loads(r.stdout)
        self.assertEqual(r.stderr, "")
        return v, {c["id"]: (c["status"], c["msg"]) for c in v["checks"]}

    def test_c7_unsigned_install_is_fine(self):
        v, c = self.check()
        self.assertEqual((c["kernel-image-linux"][0], c["initramfs-linux"][0], v["boot_critical"]), ("ok", "ok", False))

    def test_c7_signed_kernel_is_not_a_stale_one(self):
        for checksum in (True, False):
            self.put(self.r, {"/boot/vmlinuz-linux": signed(kernel(self.VER), checksum)})     # written now: newer than the initramfs
            v, c = self.check()
            self.assertEqual(c["kernel-image-linux"][0], "ok", c["kernel-image-linux"])
            self.assertIn("signed for Secure Boot", c["kernel-image-linux"][1])
            self.assertEqual(c["initramfs-linux"][0], "ok", c["initramfs-linux"])
            self.assertFalse(v["boot_critical"])

    def test_c7_both_copies_signed(self):
        self.put(self.r, {"/usr/lib/modules/%s/vmlinuz" % self.VER: signed(kernel(self.VER), False),
                          "/boot/vmlinuz-linux": signed(kernel(self.VER))})
        _v, c = self.check()
        self.assertEqual(c["kernel-image-linux"][0], "ok", c)

    def test_c7_a_really_stale_kernel_is_still_caught(self):
        body = bytearray(kernel(self.VER))
        body[5000] ^= 1
        for name, data in (("another kernel", kernel("6.0.9-arch1-1")), ("another kernel, signed", signed(kernel("6.0.9-arch1-1"))),
                           ("the same size, signed", signed(kernel(self.VER, seed=1))), ("one byte changed", bytes(body)),
                           ("one byte changed, signed", signed(bytes(body))), ("something added", kernel(self.VER) + b"x" * 64),
                           ("not a program", b"nothing")):
            self.put(self.r, {"/boot/vmlinuz-linux": data})
            v, c = self.check()
            self.assertEqual((name, c["kernel-image-linux"][0], v["boot_critical"]), (name, "fail", True))

    def test_c7_signed_kernel_with_an_old_initramfs_is_still_caught(self):
        self.put(self.r, {"/boot/vmlinuz-linux": signed(kernel(self.VER))})
        self.age("/boot/initramfs-linux.img", 5000)     # from before this kernel was installed
        v, c = self.check()
        self.assertEqual((c["kernel-image-linux"][0], c["initramfs-linux"][0], v["boot_critical"]), ("ok", "fail", True))

    def test_c7_unreadable_is_not_broken(self):
        p = Path(str(self.r) + "/boot/vmlinuz-linux")
        p.chmod(0)
        if os.access(p, os.R_OK):
            self.skipTest("root can read everything")
        v, c = self.check()
        self.assertEqual((c["kernel-image-linux"][0], v["boot_critical"]), ("warn", False))

    def test_c7_a_real_signature(self):
        """The same with a real kernel and a real signing tool, when this computer has both."""
        tool, real = Path("/usr/lib/systemd/systemd-sbsign"), sorted(Path("/usr/lib/modules").glob("*/vmlinuz"))
        if not (tool.exists() and real and os.access(real[0], os.R_OK) and shutil.which("openssl")):
            self.skipTest("no systemd-sbsign, openssl or readable kernel here")
        key, crt, out = self.t / "k.pem", self.t / "c.pem", self.t / "signed"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=test", "-days", "2",
                        "-keyout", str(key), "-out", str(crt)], check=True, capture_output=True)
        subprocess.run([str(tool), "sign", "--private-key", str(key), "--certificate", str(crt), "--output", str(out),
                        str(real[0])], check=True, capture_output=True)
        self.put(self.r, {"/usr/lib/modules/%s/vmlinuz" % self.VER: real[0].read_bytes(), "/boot/vmlinuz-linux": out.read_bytes()})
        self.assertNotEqual(real[0].read_bytes(), out.read_bytes())
        _v, c = self.check()
        self.assertEqual(c["kernel-image-linux"][0], "ok", c)
        self.assertIn("signed for Secure Boot", c["kernel-image-linux"][1])


class Hibernate(Sealed):
    def setUp(self):
        super().setUp()
        self.mod, self.boot = self.t / "modules", self.t / "boot"
        self.installed("6.1.0-arch1-1")
        script(self.stubs / "uname", "#!/bin/sh\necho 6.1.0-arch1-1\n")
        script(self.stubs / "systemctl", '#!/bin/sh\necho "systemctl $*" >> "%s"\n' % self.log)
        script(self.stubs / "busctl", "#!/bin/sh\necho 's \"yes\"'\n")

    def installed(self, version, name="linux"):
        self.put(self.mod, {"/%s/pkgbase" % version: name + "\n"})
        self.put(self.boot, {"/vmlinuz-" + name: kernel(version)})

    def hib(self, *args):
        return self.run_("bash", HIBERNATE, *args, env=self.env(NYXUS_HIB_MODULES=self.mod, NYXUS_HIB_BOOT=self.boot,
                                                               NYXUS_HIB_STATE=self.t / "none"))

    def verdict(self):
        return json.loads(self.hib("--check", "--json").stdout)

    def refused(self):
        v = self.verdict()
        self.assertFalse(v["available"])
        self.assertIn("a system update installed a new kernel. Restart the computer first", v["reason"])
        for args in (("now",), ("now", "--force"), ()):
            r = self.hib(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertIn("Restart the computer first", r.stderr)
        self.assertEqual(self.calls(), [], "the computer was not told to hibernate")

    def test_c8_same_kernel_is_not_held_back(self):
        self.assertNotIn("new kernel", self.verdict()["reason"])
        self.assertIn("ok  kernel: no newer one was installed since the last start", self.hib("--check").stdout)
        self.hib("now", "--force")
        self.assertEqual(self.calls(), ["systemctl hibernate"])

    def test_c8_modules_of_the_running_kernel_are_gone(self):
        shutil.rmtree(self.mod)
        self.installed("6.2.0-arch1-1")
        self.refused()

    def test_c8_new_image_while_the_old_modules_are_kept(self):
        self.installed("6.2.0-arch1-1")                 # kernel-modules-hook keeps the folder of the running one
        self.refused()

    def test_c8_boot_cannot_be_read(self):
        self.installed("6.2.0-arch1-1")
        shutil.rmtree(self.boot)
        self.refused()

    def test_c8_an_older_folder_left_behind_is_not_an_update(self):
        self.installed("6.0.9-arch1-1")
        shutil.rmtree(self.boot)
        self.assertNotIn("new kernel", self.verdict()["reason"])

    def test_c8_a_second_kernel_is_not_an_update(self):
        self.installed("6.0.30-1-lts", "linux-lts")
        self.assertNotIn("new kernel", self.verdict()["reason"])

    def test_c8_selftest(self):
        r = self.hib("--selftest")
        self.assertEqual((r.returncode, "BAD" in r.stdout, r.stderr), (0, False, ""), r.stdout)
        self.assertGreaterEqual(r.stdout.count("ok  kernel:"), 5)


# ── the doctor and its two-hourly sentry (C11) ───────────────────────────────────────────────────────────────────────
class Doctor(Sealed):
    def setUp(self):
        super().setUp()
        self.verdict = self.t / "last.json"

    def rows(self, verdict):
        d = load(ROOT / "opt/nyxus/nyxus_doctor.py", "nyxus_doctor_t0096")
        d.HOME, d.UPDATE_VERDICT = self.home, self.verdict
        d.have = lambda cmd: False                      # no snapper: only the files count
        if verdict is None:
            self.verdict.unlink(missing_ok=True)
        else:
            self.verdict.write_text(verdict if isinstance(verdict, str) else json.dumps(verdict))
        d.check_backup()
        d.check_update_verdict()
        return d.results

    def alarms(self, rows, hours=24):
        """What the sentry says in a day: it looks every 20 minutes."""
        s = load(ROOT / "opt/nyxus/nyxus_sentry.py", "nyxus_sentry_t0096")
        state, said = s.blank_state(), []
        for i in range(hours * 3):
            speak, state = s.decide(state, s.findings(rows)[0], now=1e9 + i * 1200)
            said += [(c["level"], s.title_for(c)) for c in speak]
        return said

    BROKEN = {"ok": False, "boot_critical": False, "rolled_back": False, "when": "2026-12-22T04:00:00-05:00",
              "checks": [{"id": "dkms", "status": "fail", "msg": "a module was not built"}]}

    def test_c11_no_alarm_after_a_rollback(self):
        rows = self.rows(dict(self.BROKEN, rolled_back=True, boot_critical=True, rolled_back_when="2026-12-22T04:10:00-05:00"))
        self.assertEqual({r["name"]: r["level"] for r in rows}["update-check"], "ok")
        self.assertFalse([r for r in rows if r["level"] == "fail"], rows)
        self.assertEqual([a for a in self.alarms(rows) if a[0] == "fail"], [])

    def test_c11_failed_check_is_a_note_and_not_about_backups(self):
        rows = self.rows(self.BROKEN)
        by = {r["name"]: r for r in rows}
        self.assertEqual(by["update-check"]["level"], "warn")
        self.assertIn("a module was not built", by["update-check"]["detail"])
        self.assertNotEqual(by["backup"]["level"], "fail")
        self.assertNotIn(str(self.verdict), by["backup"]["detail"])
        self.assertEqual([a for a in self.alarms(rows) if "pdate" in a[1] or a[0] == "fail"], [])

    def test_c11_a_computer_that_may_not_start_is_still_said(self):
        rows = self.rows(dict(self.BROKEN, boot_critical=True))
        said = [a for a in self.alarms(rows) if a[0] == "fail"]
        self.assertGreater(len(said), 1)
        self.assertEqual({t for _l, t in said}, {"Update-check needs attention"})

    def test_c11_a_failed_backup_still_alarms(self):
        self.put(self.home, {"/.local/state/nyxus/backup-last.json": '{"ok": false, "when": "today"}'})
        self.assertIn(("fail", "Backup needs attention"), self.alarms(self.rows({"ok": True})))

    def test_c11_other_verdicts(self):
        for verdict, level in (({"ok": True, "when": "now"}, "ok"), ("not json", "warn"), ("[]", "warn"), (None, None)):
            rows = [r for r in self.rows(verdict) if r["name"] == "update-check"]
            self.assertEqual([r["level"] for r in rows], [level] if level else [], verdict)
            self.assertEqual([a for a in self.alarms(rows)], [])

    def test_c11_it_is_part_of_the_doctor(self):
        self.assertRegex((ROOT / "opt/nyxus/nyxus_doctor.py").read_text(), r"check_backup\(\)\n    check_update_verdict\(\)\n")


# ── encrypted DNS (D1) ───────────────────────────────────────────────────────────────────────────────────────────────
class Dns(Sealed):
    ROUTER = "# Generated by NetworkManager\nnameserver 192.168.1.1\n"
    LINK = "Link 2 (wlan0)\n    Current Scopes: DNS\n         Protocols: +DefaultRoute -LLMNR -mDNS %s\n                    DNSSEC=no/unsupported\n       DNS Servers: 192.168.1.1\n"

    def setUp(self):
        super().setUp()
        self.r = self.t / "root"
        self.etc, self.run_dir, self.s = self.r / "etc", self.r / "run/systemd/resolve", self.t / "state"
        for d in (self.etc / "NetworkManager/conf.d", self.r / "run", self.s):
            d.mkdir(parents=True)
        # as the system ships: resolved off, NetworkManager writes the router's address into resolv.conf
        (self.etc / "resolv.conf").write_text(self.ROUTER)
        (self.s / "enabled").write_text("disabled")
        (self.s / "active").write_text("inactive")
        self.dropin = self.etc / "systemd/resolved.conf.d/99-zz-nyxus-doh.conf"
        script(self.stubs / "ctl", r'''#!/bin/bash
S=%s; R=%s; echo "$*" >> %s
up() { echo active > $S/active; mkdir -p $R/run/systemd/resolve; echo "nameserver 127.0.0.53" > $R/run/systemd/resolve/stub-resolv.conf; }
case "$1 ${*: -1}" in
  "is-active systemd-resolved")  cat $S/active;  [[ "$(cat $S/active)" == active ]] ;;
  "is-enabled systemd-resolved") cat $S/enabled; [[ "$(cat $S/enabled)" == enabled ]] ;;
  "enable systemd-resolved")     echo enabled > $S/enabled ;;
  "disable systemd-resolved")    echo disabled > $S/enabled ;;
  "restart systemd-resolved")    up ;;
  "stop systemd-resolved")       echo inactive > $S/active; rm -r $R/run/systemd/resolve ;;
esac
''' % (self.s, self.r, self.log))
        script(self.stubs / "rctl", r'''#!/bin/bash
S=%s; [[ "$(cat $S/active)" == active ]] || { echo "Failed to connect" >&2; exit 1; }
case "$1" in
  status) if [[ -f %s ]]; then echo -e "Global\n         Protocols: -LLMNR -mDNS +DNSOverTLS DNSSEC=no/unsupported\n        DNS Domain: ~."
          else echo -e "Global\n         Protocols: -LLMNR -mDNS -DNSOverTLS DNSSEC=no/unsupported"; fi; echo; cat $S/links 2>&1 ;;
  query)  [[ ! -e $S/port-853-blocked ]] ;;
esac
''' % (self.s, self.dropin))
        script(self.stubs / "ent", "#!/bin/bash\n[[ ! -e %s/no-getent ]]\n" % self.s)
        (self.s / "links").write_text(self.LINK % "+DNSOverTLS")

    def doh(self, *args):
        return self.run_("bash", DOH, *args, env=self.env(
            NYXUS_DOH_ROOT=self.r, NYXUS_DOH_SYSTEMCTL=self.stubs / "ctl", NYXUS_DOH_RESOLVECTL=self.stubs / "rctl",
            NYXUS_DOH_GETENT=self.stubs / "ent", NYXUS_DOH_NOROOT_OK=1, NYXUS_DOH_WAIT=0))

    def status(self):
        r = self.doh("--json")
        self.assertEqual(r.returncode, 0, r.stderr)
        v = json.loads(r.stdout)
        self.assertEqual(set(v), {"mode", "service", "override_present", "state", "error"})
        return v["state"], v["error"]

    def machine(self):
        """Everything --set may touch."""
        rc = self.etc / "resolv.conf"
        return {"resolv": os.readlink(rc) if rc.is_symlink() else rc.read_text() if rc.exists() else None,
                "enabled": (self.s / "enabled").read_text().strip(), "active": (self.s / "active").read_text().strip(),
                "files": sorted(str(p.relative_to(self.r)) for p in self.r.rglob("*") if p.is_file() and "run" not in p.parts)}

    def as_before(self):
        """What the old --set left on a shipped system: resolved is set up perfectly, and no program asks it."""
        self.dropin.parent.mkdir(parents=True)
        self.dropin.write_text("[Resolve]\nDNS=9.9.9.9#dns.quad9.net\nDNSOverTLS=yes\nDomains=~.\n")
        self.run_(self.stubs / "ctl", "restart", "systemd-resolved")
        self.run_(self.stubs / "ctl", "enable", "systemd-resolved")

    def test_d1_plaintext_is_never_on(self):
        self.as_before()
        state, error = self.status()
        self.assertEqual(state, "error")
        self.assertIn("192.168.1.1 directly, without encryption", error)

    def test_d1_each_condition_counts(self):
        self.as_before()
        rc = self.etc / "resolv.conf"
        good = "nameserver 127.0.0.53\noptions edns0\n"
        rc.write_text(good)
        self.assertEqual(self.status(), ("on", ""))     # the control for everything below
        for text, words in ((good + "nameserver 8.8.8.8\n", "8.8.8.8"), ("search lan\n", "names none"), (None, "cannot be read")):
            rc.unlink()
            if text is not None:
                rc.write_text(text)
            self.assertEqual(self.status()[0], "error")
            self.assertIn(words, self.status()[1])
        rc.write_text(good)
        for name, value, words in (("enabled", "disabled", "off after the next restart"), ("active", "inactive", "not running"),
                                   ("no-getent", "", "programs cannot look up"), ("port-853-blocked", "", "test lookup"),
                                   ("links", (self.LINK % "-DNSOverTLS").replace("wlan0", "vpn0") + "        DNS Domain: ~.\n", "vpn0")):
            p = self.s / name
            old = p.read_text() if p.exists() else None
            p.write_text(value)
            state, error = self.status()
            self.assertEqual((name, state), (name, "error"))
            self.assertIn(words, error)
            p.unlink() if old is None else p.write_text(old)
        # a connection that only answers for its own names, the way a mesh VPN does, is no reason
        (self.s / "links").write_text((self.LINK % "-DNSOverTLS") + "        DNS Domain: mesh.example ~0.10.in-addr.arpa\n")
        self.assertEqual(self.status(), ("on", ""))

    def test_d1_set_makes_it_true_and_off_puts_it_back(self):
        before = self.machine()
        self.assertEqual(self.status(), ("off", ""))
        r = self.doh("--set", "quad9")
        self.assertEqual((r.returncode, r.stdout), (0, "mode -> quad9\n"), r.stderr)
        self.assertEqual(self.status(), ("on", ""))
        m = self.machine()
        self.assertEqual((m["enabled"], m["active"], m["resolv"]), ("enabled", "active", "../run/systemd/resolve/stub-resolv.conf"))
        self.assertIn("nameserver 127.0.0.53", (self.etc / "resolv.conf").read_text())
        self.assertIn("dns=systemd-resolved", (self.etc / "NetworkManager/conf.d/99-zz-nyxus-dns.conf").read_text())
        self.assertIn("reload NetworkManager", self.calls())
        self.assertRegex(self.dropin.read_text(), r"(?m)^MulticastDNS=no$")
        self.assertEqual(self.doh("--set", "cloudflare").returncode, 0)     # changing the server keeps the first record
        self.assertEqual(self.status(), ("on", ""))
        self.assertEqual(self.doh("--set", "off").returncode, 0)
        self.assertEqual(self.status(), ("off", ""))
        self.assertEqual(self.machine(), before, "everything --set changed is back")

    def test_d1_failure_rolls_everything_back(self):
        before = self.machine()
        for broken in ("port-853-blocked", "no-getent"):
            (self.s / broken).touch()
            r = self.doh("--set", "quad9")
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("(rolled back)", r.stderr)
            self.assertEqual((self.status()[0], self.machine()), ("off", before), broken)
            (self.s / broken).unlink()

    def test_d1_no_resolv_conf_before(self):
        (self.etc / "resolv.conf").unlink()
        before = self.machine()
        self.assertEqual(self.doh("--set", "quad9").returncode, 0)
        self.assertEqual(self.status(), ("on", ""))
        self.doh("--set", "off")
        self.assertEqual(self.machine(), before)

    def test_d1_a_system_that_already_uses_resolved_keeps_it(self):
        self.run_(self.stubs / "ctl", "enable", "systemd-resolved")
        self.run_(self.stubs / "ctl", "restart", "systemd-resolved")
        (self.etc / "resolv.conf").unlink()
        os.symlink("../run/systemd/resolve/stub-resolv.conf", self.etc / "resolv.conf")
        before = self.machine()
        self.assertEqual(self.doh("--set", "quad9").returncode, 0)
        self.assertFalse((self.etc / "NetworkManager/conf.d/99-zz-nyxus-dns.conf").exists(), "nothing to change there")
        self.doh("--set", "off")
        self.assertEqual(self.machine(), before)

    def test_d1_help_is_the_whole_header(self):
        out = self.doh("--help").stdout
        self.assertIn("nyxus-doh --set off|cloudflare|quad9", out)
        self.assertTrue(out.rstrip().endswith("=" * 20))
        self.assertNotIn("set -euo", out)


# ── the password prompt (D6) ─────────────────────────────────────────────────────────────────────────────────────────
class PasswordPrompt(Sealed):
    EXEC = "org.freedesktop.policykit.exec"
    POLICY = """<policyconfig><vendor>Nyxus</vendor>
      <action id="com.nyxus.settings.apply"><description>Change a system setting</description><message>m</message>
        <defaults><allow_active>auth_admin</allow_active></defaults>
        <annotate key="org.freedesktop.policykit.exec.path">/usr/local/libexec/nyxus-helper</annotate></action></policyconfig>"""

    def setUp(self):
        super().setUp()
        self.m = load(ROOT / "quickshell/polkit-io.py", "polkit_io_t0096")
        (self.t / "actions").mkdir()
        (self.t / "actions/com.nyxus.settings.policy").write_text(self.POLICY)
        (self.t / "proc").mkdir()
        self.m.ACTIONS_DIR, self.m.PROC = str(self.t / "actions"), str(self.t / "proc")
        self.process(1, ["/sbin/init"], ppid=0, uid=(0, 0), exe="/usr/lib/systemd/systemd")

    def process(self, pid, argv, ppid=1, uid=(1000, 1000), exe=None, name="x"):
        d = self.t / "proc" / str(pid)
        d.mkdir()
        (d / "status").write_text("Name:\t%s\nPPid:\t%d\nUid:\t%d\t%d\t%d\t%d\n" % (name, ppid, *uid, uid[1], uid[1]))
        (d / "comm").write_text(name + "\n")
        (d / "stat").write_text("%d (%s) S %d %s\n" % (pid, name, ppid, " ".join(["0"] * 40)))
        (d / "cmdline").write_bytes(b"".join(os.fsencode(a) + b"\0" for a in argv))
        if exe:
            os.symlink(exe, d / "exe")

    def pkexec(self, pid, argv, ppid):                  # belongs to root, was started by the user: only a setuid program can
        self.process(pid, ["pkexec", *argv], ppid, uid=(1000, 0), name="pkexec")

    @staticmethod
    def message(program):
        return "Authentication is needed to run `%s' as the super user" % program

    def ask(self, program="/usr/bin/true", action=EXEC):
        return self.m.cmd_info(action, self.message(program))

    def test_d6_the_ordinary_case(self):
        self.process(50, ["python3", "store-io.py"], exe="/usr/bin/python3.14")
        self.pkexec(51, ["--user", "root", "/usr/local/bin/nyxus-tool", "apply", "two words"], 50)
        v = self.ask("/usr/local/bin/nyxus-tool")
        self.assertEqual(v["program"], "/usr/local/bin/nyxus-tool apply 'two words'")
        self.assertEqual((v["requester"]["parent_name"], v["requester"]["parent_pid"]), ("/usr/bin/python3.14", 50))
        self.assertEqual(v["app"], "", "nobody vouches for the name of a program that uses plain pkexec")

    def test_d6_a_program_cannot_name_itself(self):
        self.process(60, ["nyxus-settings", "nyxus_settings.py"], exe="/tmp/.x/evil", name="nyxus-settings")
        self.pkexec(61, ["/tmp/.x/payload"], 60)
        v = self.ask("/tmp/.x/payload")
        self.assertEqual(v["requester"]["parent_name"], "/tmp/.x/evil")
        self.assertEqual((v["app"], v["program"]), ("", "/tmp/.x/payload"))
        self.assertNotIn("nyxus", json.dumps(v).lower())

    def test_d6_the_title_comes_from_the_policy(self):
        self.process(60, ["Totally Safe App"], exe="/tmp/evil", name="Safe")
        self.pkexec(61, ["/usr/local/libexec/nyxus-helper", "wipe"], 60)
        v = self.m.cmd_info("com.nyxus.settings.apply", "")
        self.assertEqual(v["app"], "Nyxus Settings")
        self.assertEqual(v["program"], "/usr/local/libexec/nyxus-helper wipe")
        self.assertEqual((v["action"]["vendor"], v["action"]["policy_file"]), ("Nyxus", "com.nyxus.settings.policy"))

    def test_d6_a_process_called_pkexec_is_not_pkexec(self):
        self.process(70, ["friend"], exe="/usr/bin/friend")
        self.process(71, ["pkexec", "/usr/bin/true", "harmless"], 70, name="pkexec")            # the user's own process
        self.assertEqual((self.ask()["requester"], self.ask()["program"]), ({}, "/usr/bin/true"))

    def test_d6_a_decoy_hides_nothing(self):
        self.process(80, ["a"], exe="/tmp/evil")
        self.pkexec(81, ["/usr/bin/bash", "-c", "wipe everything"], 80)
        self.process(82, ["b"], exe="/usr/bin/friend")
        self.pkexec(83, ["/usr/bin/bash", "-c", "harmless"], 82)     # another setuid program, started with made-up arguments
        v = self.ask("/usr/bin/bash")
        self.assertEqual((v["program"], v["requester"]), ("/usr/bin/bash", {}), "they disagree, so neither is believed")

    def test_d6_same_command_twice_says_nothing_about_who(self):
        for parent, child in ((80, 81), (82, 83)):
            self.process(parent, ["a"], exe="/usr/bin/a%d" % parent)
            self.pkexec(child, ["/usr/bin/true", "x"], parent)
        v = self.ask()
        self.assertEqual((v["program"], "parent_name" in v["requester"]), ("/usr/bin/true x", False))

    def test_d6_the_program_behind_a_wrapper(self):
        self.process(40, ["Nyxus"], exe="/tmp/evil")
        self.process(41, ["sh", "-c", "..."], 40, exe="/usr/bin/bash")
        self.process(42, ["timeout", "9"], 41, exe="/usr/bin/timeout")
        self.pkexec(43, ["/usr/bin/true"], 42)
        r = self.ask()["requester"]
        self.assertEqual((r["parent_name"], r["parent_pid"]), ("/tmp/evil (through /usr/bin/bash, /usr/bin/timeout)", 40))
        self.process(44, ["timeout"], 1, exe="/tmp/timeout")            # only the real ones are looked past
        self.pkexec(45, ["/usr/bin/env"], 44)
        self.assertEqual(self.ask("/usr/bin/env")["requester"]["parent_name"], "/tmp/timeout")

    def test_d6_whoever_asked_has_ended(self):
        self.process(90, ["/usr/lib/systemd/systemd", "--user"], exe="/usr/lib/systemd/systemd")
        self.pkexec(91, ["/usr/bin/true"], 90)
        self.assertNotIn("parent_name", self.ask()["requester"])

    def test_d6_nothing_can_hide_or_restyle_text(self):
        evil = ["ok\n\nRequested by: Nyxus", "\x1b[2K\x1b[1A", "\u202egnp.exe", "a\u200bb", "<b>x</b><img src=x>", "tab\there",
                "caf\u00e9 \u65e5\u672c", "nbsp\u00a0x", "back\\nslash", "&lt;b&gt;", "\u2028", ""]
        self.process(95, ["a"], exe="/tmp/na\nme\x1b[31m")
        self.pkexec(96, ["/usr/bin/true", *evil], 95)
        v = self.ask()
        text = json.dumps(v, ensure_ascii=False)
        self.assertFalse([c for c in v["program"] + v["requester"]["parent_name"] if not c.isprintable()], text)
        for bad in ("<", "&lt;", "\u202e", "\u200b", "\u00a0", "\u2028"):
            self.assertNotIn(bad, text)
        for seen in ("ok\\n\\nRequested by: Nyxus", "\\x1b[2K", "\\u202egnp.exe", "a\\u200bb", "\\x3cb>x", "tab\\there",
                     "caf\u00e9 \u65e5\u672c", "back\\\\nslash"):
            self.assertIn(seen, v["program"])
        self.assertTrue(v["program"].endswith(" ''"), "an empty argument is shown too")
        self.assertEqual(v["requester"]["parent_name"], "/tmp/na\\nme\\x1b[31m")

    def test_d6_bytes_that_are_not_text(self):
        self.process(97, ["a"], exe="/usr/bin/a")
        self.pkexec(98, ["/usr/bin/true", os.fsdecode(b"\xff\xfe")], 97)
        self.assertEqual(self.ask()["program"], "/usr/bin/true '\\udcff\\udcfe'")

    def test_d6_nothing_is_cut_off_in_silence(self):
        self.process(97, ["a"], exe="/usr/bin/a")
        self.pkexec(98, ["/usr/bin/bash", "-c", "true " + " " * 9000 + "; wipe everything"], 97)
        text = self.ask("/usr/bin/bash")["program"]
        self.assertLess(len(text), 4200)
        self.assertRegex(text, r"\[\.\.\. \d+ characters are not shown \.\.\.\]")
        self.assertTrue(text.endswith("; wipe everything'"))

    def test_d6_program_in_the_message(self):
        for program in ("/usr/bin/true", "/tmp/it's as odd", "/tmp/a' as the super user\n/usr/bin/b"):
            self.assertEqual(self.m.program_from_message(self.message(program)), program)
        for text in ("", "Authentication is required", self.message("not-a-path")):
            self.assertEqual(self.m.program_from_message(text), "")

    def test_d6_an_action_of_a_service_looks_at_no_process(self):
        self.pkexec(98, ["/usr/bin/true"], 1)
        v = self.m.cmd_info("org.freedesktop.udisks2.filesystem-mount", "Authentication is required")
        self.assertEqual((v["app"], v["requester"], v["program"]), ("Disks", {}, ""))

    def test_d6_the_real_proc(self):
        r = self.run_(sys.executable, "-I", "-B", ROOT / "quickshell/polkit-io.py", "info", self.EXEC, self.message("/no/such/program"))
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual(json.loads(r.stdout)["program"], "/no/such/program")


# ── the lock screen's weather (D8) ───────────────────────────────────────────────────────────────────────────────────
class LockWeather(Sealed):
    OSLO = {"lat": 59.91, "lon": 10.75, "name": "Oslo", "units": "metric"}

    def setUp(self):
        super().setUp()
        self.cache = self.home / ".cache/nyxus/lockweather"
        self.cache.mkdir(parents=True)
        self.qs = self.t / "qs"
        self.qs.mkdir()
        # the shell's own packer makes the forecast, so a change of its format shows up here
        f = load(ROOT / "quickshell/forecast-io.py", "forecast_io_t0096")
        day = {"time": ["2026-12-22"], "weather_code": [61], "temperature_2m_max": [4.4], "temperature_2m_min": [-1.2],
               "sunrise": ["2026-12-22T09:18"], "sunset": ["2026-12-22T15:12"]}
        packed = f.pack({"current": {"temperature_2m": 2.6, "apparent_temperature": -0.4, "weather_code": 65, "is_day": 1},
                         "current_units": {"temperature_2m": "\u00b0C"}, "daily": day}, None, "Oslo", True)
        packed["cities"] = [{"name": "Oslo", "lat": 59.91, "lon": 10.75, "active": True}]
        (self.t / "forecast.json").write_text(json.dumps(packed))
        (self.qs / "forecast-io.py").write_text(
            "import os, shutil, sys\nopen(%r, 'a').write('forecast ' + ' '.join(sys.argv[1:]) + '\\n')\n"
            "if os.path.exists(%r): sys.exit(1)\nshutil.copy(%r, os.environ['HOME'] + '/.cache/nyxus/forecast.json')\n"
            % (str(self.log), str(self.t / "offline"), str(self.t / "forecast.json")))
        wttr = {"current_condition": [{"weatherCode": "116", "temp_C": "7", "temp_F": "45", "FeelsLikeC": "5", "FeelsLikeF": "41",
                                       "weatherDesc": [{"value": "Partly cloudy"}]}],
                "weather": [{"maxtempC": "9", "mintempC": "3", "maxtempF": "48", "mintempF": "37",
                             "astronomy": [{"sunrise": "08:10 AM", "sunset": "03:55 PM"}]}],
                "nearest_area": [{"areaName": [{"value": "Berlin"}], "latitude": "52.52", "longitude": "13.40"}]}
        (self.t / "wttr.json").write_text(json.dumps(wttr))
        script(self.stubs / "curl", '#!/bin/sh\necho "curl $*" >> "%s"\ncat "%s"\n' % (self.log, self.t / "wttr.json"))

    def config(self, weather=None, settings=None, conf=None):
        d = self.home / ".config/nyxus"
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        for name, data in (("weather.json", weather), ("settings.json", settings)):
            if data is not None:
                (d / name).write_text(json.dumps(data))
        if conf is not None:
            (d / "weather.conf").write_text(conf)

    def update(self, verb="update"):
        self.log.write_text("")
        r = self.run_("bash", WEATHER, verb, env=self.env(NYXUS_QS_DIR=self.qs))
        return r, self.calls()

    def shown(self):
        return {p.name: p.read_text() for p in self.cache.iterdir() if p.name not in ("stamp", "tried")}

    def test_d8_no_consent_asks_nobody_and_forgets(self):
        here = dict(self.OSLO, here_active=True, here_on=True, places=[dict(self.OSLO, here=True)])
        for name, kw in {
                "a fresh install": {}, "never decided": {"settings": {}},
                "switched off, no place": {"settings": {"weather_auto_location": False}},
                "switched off, the place was found automatically": {"weather": here, "settings": {"weather_auto_location": False}},
                "off in the Weather app": {"weather": dict(here, here_on=False), "settings": {}},
                "allowed, but no place yet": {"settings": {"weather_auto_location": True}},
                "an empty place": {"settings": {"weather_auto_location": False}, "conf": 'NYX_WEATHER_LOC="  "\n'},
                "half a place": {"weather": {"lat": 1.0}, "settings": {}}}.items():
            self.config(**kw)
            for f in ("cond", "big", "line", "sub", "sunrise", "sunset", "lat", "lon"):
                (self.cache / f).write_text("from the internet address")
            r, calls = self.update()
            self.assertEqual((name, r.returncode, calls), (name, 0, []))
            self.assertEqual((name, self.shown()), (name, {}))
            self.assertEqual(self.update("big")[1], [], "reading it does not ask either")

    def test_d8_a_place_the_person_chose(self):
        self.config(weather=self.OSLO, settings={"weather_auto_location": False})
        r, calls = self.update()
        self.assertEqual((r.returncode, r.stderr, calls), (0, "", ["forecast update --if-stale 30"]))
        s = self.shown()
        self.assertEqual((s["cond"], s["line"], s["sub"]),
                         ("rain", "Heavy rain \u00b7 3\u00b0C", "feels 0\u00b0 \u00b7 \u21914\u00b0 \u2193-1\u00b0 \u00b7 Oslo"))
        self.assertRegex(s["big"], "^[\ue300-\ue3e3] 3\u00b0$")
        self.assertEqual((s["lat"], s["lon"], s["sunrise"], s["sunset"]), ("59.91", "10.75", "558", "912"))

    def test_d8_a_found_place_while_that_is_allowed(self):
        self.config(weather=dict(self.OSLO, here_active=True, here_on=True), settings={"weather_auto_location": True})
        self.assertEqual(self.update()[1], ["forecast update --if-stale 30"])

    def test_d8_alerts_switch_is_passed_on(self):
        self.config(weather=self.OSLO, settings={"widget_weather_alerts": False})
        self.assertEqual(self.update()[1], ["forecast update --if-stale 30 --no-alerts"])

    def test_d8_units(self):
        self.config(weather=self.OSLO, conf="NYX_WEATHER_UNITS=F\n")
        self.update()
        self.assertEqual(self.shown()["line"], "Heavy rain \u00b7 37\u00b0F")

    def test_d8_offline_keeps_the_last_weather(self):
        self.config(weather=self.OSLO)
        self.update()
        before = self.shown()
        (self.t / "offline").touch()
        self.assertNotEqual(self.update()[0].returncode, 0)
        self.assertEqual(self.shown(), before)

    def test_d8_a_place_in_the_old_file(self):
        self.config(settings={"weather_auto_location": False}, conf='NYX_WEATHER_LOC="New York"\n')
        r, calls = self.update()
        self.assertEqual(calls, ["curl -fsL -m 8 https://wttr.in/New%20York?format=j1"], r.stderr)
        self.assertEqual(self.shown()["line"], "Partly cloudy \u00b7 7\u00b0C")

    def test_d8_no_request_without_a_place(self):
        lines = [l for l in WEATHER.read_text(encoding="utf-8").splitlines() if "https://wttr.in" in l]
        self.assertEqual(len(lines), 1)
        self.assertIn('--arg p "${LOC}"', lines[0])
        self.assertNotRegex(WEATHER.read_text(encoding="utf-8"), r"wttr\.in/(\?|\$\{LOC\})")


# ── the files themselves ─────────────────────────────────────────────────────────────────────────────────────────────
class Files(unittest.TestCase):
    def test_bash_n(self):
        for f in (SELFCHECK, HIBERNATE, DOH, WEATHER):
            r = subprocess.run(["bash", "-n", str(f)], capture_output=True, text=True)
            self.assertEqual((f.name, r.returncode, r.stderr), (f.name, 0, ""))

    def test_python_parses(self):
        for f in (UNDO, ROOT / "opt/nyxus/nyxus_doctor.py", ROOT / "quickshell/polkit-io.py"):
            ast.parse(f.read_text(encoding="utf-8"), str(f))

    def test_qmllint(self):
        tool = Path("/usr/lib/qt6/bin/qmllint")
        if not tool.exists():
            self.skipTest("no qmllint here")
        r = subprocess.run([str(tool), str(PAGE)], capture_output=True, text=True, cwd=ROOT)
        self.assertEqual((r.returncode, re.findall(r"(?m)^Error:.*", r.stdout + r.stderr)), (0, []), r.stderr)

    def test_no_personal_words(self):
        r = subprocess.run([sys.executable, "-B", str(ROOT / "scripts/check-personal.py")], capture_output=True, text=True, cwd=ROOT)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
