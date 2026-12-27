"""T-0083: three things that could leave a desktop stuck.

  bin/nyxus-shell-supervisor  "Restart shell", pressed around the start of a crash-backoff wait, could leave
                              the desktop without a shell until the fallback card was closed.
  bin/nyxus-pacman-toast      a desktop without a notification daemon, or a bus that does not answer, held
                              pacman up for a minute.
  bin/nyxus-chromium          the private XDG_CONFIG_HOME went along with every link Chromium handed to
                              another app, which then opened a blank sign-in window.

Everything is private: scratch HOME and XDG folders, and stand-ins for the shell, the card, qs, busctl,
notify-send, id, setpriv, sudo, loginctl, chromium and xdg-open. No live session, bus or display is touched
(two tests talk to a bus they start themselves, and are skipped where dbus-daemon or busctl is missing).

Run: python3 -m unittest tests/test_reliability_fixes.py      (about 45 s)
NYXUS_T0083_BIN=DIR tests the three scripts in DIR instead: that is how these tests were seen to fail on the
scripts as they were before.
"""
import json
import os
import random
import re
import shutil
import signal
import socket
import subprocess
import tempfile
import threading
import time
import unittest

BIN = os.environ.get("NYXUS_T0083_BIN") or os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bin")
SUPERVISOR = os.path.join(BIN, "nyxus-shell-supervisor")
TOAST = os.path.join(BIN, "nyxus-pacman-toast")
CHROMIUM = os.path.join(BIN, "nyxus-chromium")
BASH = shutil.which("bash") or "/bin/bash"
# The two real-bus tests need the real tools: scripts/run-tests.sh puts stand-ins that always fail first in PATH.
BUSCTL, DBUS_DAEMON, DBUS_TEST_TOOL = (shutil.which(t, path="/usr/bin:/bin") for t in ("busctl", "dbus-daemon", "dbus-test-tool"))


def write(path, text, mode=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    if mode is not None:
        os.chmod(path, mode)
    return path


def script(folder, name, text):
    return write(os.path.join(folder, name), "#!%s\n%s\n" % (BASH, text), 0o755)


def read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def until(check, seconds, step=0.004):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            return True
        time.sleep(step)
    return bool(check())


def proc_state(pid):
    """R, S, Z ... or "" when the process is gone."""
    return (read("/proc/%d/stat" % pid).rpartition(")")[2].split() or [""])[0]


def make_socket(path):
    """A socket file that nobody listens on."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with socket.socket(socket.AF_UNIX) as s:
        s.bind(path)


class Scratch(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="t83.")            # short: sockets live in it
        self.addCleanup(self._remove)

    def _remove(self):
        for folder, dirs, _ in os.walk(self.root):
            for d in dirs:
                p = os.path.join(folder, d)
                if not os.path.islink(p):
                    os.chmod(p, 0o700)
        shutil.rmtree(self.root, ignore_errors=True)

    def path(self, *parts):
        return os.path.join(self.root, *parts)


# ── the shell supervisor ─────────────────────────────────────────────────────────────────────────────────
class Desk:
    """The real supervisor, looking after a pretend shell, with a fallback card that nobody closes."""

    def __init__(self, test, root, *, shell, first_wait=250, longest_wait=300):
        self.root, self.bin = root, os.path.join(root, "bin")
        for d in ("bin", "run", "cache", "state"):
            os.makedirs(os.path.join(root, d))
        os.chmod(os.path.join(root, "run"), 0o700)
        make_socket(os.path.join(root, "run", "wayland-t"))               # "the session is alive"
        script(self.bin, "qs", "exit 0")
        script(self.bin, "card", "echo $$ > %s/card\nexec sleep 600" % root)
        # Every start is written down, and so is a start while another shell is still there.
        script(self.bin, "shell", 'exec 9>>%s/lock\nflock -n 9 || echo $$ >> %s/twice\necho $$ >> %s/starts\n%s'
               % (root, root, root, shell))
        self.env = {
            "PATH": self.bin + ":/usr/bin:/bin", "HOME": root, "WAYLAND_DISPLAY": "wayland-t",
            "XDG_RUNTIME_DIR": root + "/run", "XDG_CACHE_HOME": root + "/cache", "XDG_STATE_HOME": root + "/state",
            "NYXUS_TRANSLATOR_PLUGIN": "/nonexistent", "NYXUS_SHELL_FALLBACK": self.bin + "/card",
            "NYXUS_SHELL_FALLBACK_AFTER": "1", "NYXUS_SHELL_FALLBACK_HIDE_AFTER": "900",
            "NYXUS_SHELL_BACKOFF_INITIAL": str(first_wait), "NYXUS_SHELL_BACKOFF_MAX": str(longest_wait)}
        self.proc = subprocess.Popen([BASH, SUPERVISOR, self.bin + "/shell"], env=self.env, start_new_session=True,
                                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        test.addCleanup(self.close)

    def close(self):
        self.proc.terminate()
        try:
            self.proc.wait(5)
        except subprocess.TimeoutExpired:
            pass
        try:
            os.killpg(self.proc.pid, signal.SIGKILL)                      # whatever is left of it
        except ProcessLookupError:
            pass
        self.proc.wait()

    def starts(self):
        return [int(n) for n in read(self.root + "/starts").split()]

    def log(self):
        return read(self.root + "/cache/nyxus/shell.log")

    def state(self):
        try:
            return json.loads(read(self.root + "/run/nyxus-shell-state-wayland-t.json"))
        except ValueError:
            return {}

    def children(self):
        out = subprocess.run(["ps", "-o", "pid=,args=", "--ppid", str(self.proc.pid)], capture_output=True, text=True).stdout
        return [(int(l.split(None, 1)[0]), l.split(None, 1)[1]) for l in out.splitlines() if len(l.split(None, 1)) == 2]

    def restart(self):
        """The card's "Restart shell"."""
        self.proc.send_signal(signal.SIGUSR1)

    def nap(self):
        """The `sleep` a backoff wait consists of: (pid, seconds)."""
        if self.state().get("phase") == "waiting":
            for pid, args in self.children():
                if re.fullmatch(r"sleep \d+", args) and str(pid) != read(self.root + "/card").strip():
                    return pid, int(args.split()[1])
        return None

    def waiting(self, seconds=10):
        return until(self.nap, seconds, 0.02)

    def stuck(self):
        return "no shell came up\nstate: %s\nchildren: %s\nlog:\n%s" % (
            self.state(), self.children(), "\n".join(self.log().splitlines()[-8:]))


class Supervisor(Scratch):
    def desk(self, name="d", **kw):
        return Desk(self, self.path(name), **kw)

    def test_restart_ends_a_long_wait_at_once(self):
        desk = self.desk(shell="exit 139")                               # dies at once, then waits 250 s
        for n in range(1, 6):
            self.assertTrue(desk.waiting(), desk.stuck())
            self.assertEqual(len(desk.starts()), n)
            asked = time.monotonic()
            desk.restart()
            self.assertTrue(until(lambda: len(desk.starts()) == n + 1, 5), desk.stuck())
            self.assertLess(time.monotonic() - asked, 2.0)
        self.assertTrue(os.path.exists("/proc/" + read(desk.root + "/card").strip()), "the card was open all along")

    def test_a_request_in_the_instant_the_shell_ends(self):
        """The race itself, made to happen every time: the shell ends and the request arrives before the
        supervisor gets to run again. bash then throws the exit away and goes on listing the shell as running."""
        desk = self.desk(shell="exec sleep 500 9>&-")
        self.assertTrue(until(desk.starts, 10))
        os.kill(desk.starts()[-1], signal.SIGKILL)
        self.assertTrue(desk.waiting(), desk.stuck())                    # the card is up now
        desk.restart()
        self.assertTrue(until(lambda: len(desk.starts()) == 2, 5), desk.stuck())
        cpus = os.sched_getaffinity(0)
        for n in range(2, 8):
            time.sleep(0.3)                                              # it is back to waiting for the shell
            shell = desk.starts()[-1]
            busy = subprocess.Popen([BASH, "-c", "while :; do :; done"], start_new_session=True)
            try:
                for pid in (busy.pid, desk.proc.pid):                    # one processor for both
                    os.sched_setaffinity(pid, {max(cpus)})
                time.sleep(0.05)
                os.kill(shell, signal.SIGKILL)
                while proc_state(shell) not in ("Z", "X", ""):
                    pass
                desk.restart()
            finally:
                busy.kill()
                busy.wait()
                os.sched_setaffinity(desk.proc.pid, cpus)
            self.assertTrue(until(lambda: len(desk.starts()) == n + 1, 5), desk.stuck())
        self.assertEqual(read(desk.root + "/twice"), "")

    def test_requests_while_the_shell_is_crashing(self):
        """Six desktops for 15 s. On three the shell keeps crashing by itself and the request comes at any moment; on
        three it is ended here and the request follows within 1.5 ms, while the supervisor is finding out."""
        failures, pressed = [], []

        def play(desk, life, seed):
            rnd, end = random.Random(seed), time.monotonic() + 15
            if not until(desk.starts, 10):
                failures.append(desk.stuck())
            while time.monotonic() < end and not failures:
                if life:
                    time.sleep(rnd.uniform(0, life + 0.12))
                    n = len(desk.starts())
                else:
                    time.sleep(rnd.uniform(0.06, 0.09))                  # it is waiting for the shell again
                    n, late = len(desk.starts()), time.perf_counter() + rnd.uniform(0, 0.0015)
                    os.kill(desk.starts()[-1], signal.SIGKILL)
                    while time.perf_counter() < late:
                        pass
                desk.restart()
                pressed.append(1)
                if not until(lambda: len(desk.starts()) > n, 6):
                    failures.append(desk.stuck())
            if read(desk.root + "/twice"):
                failures.append("two shells at once")

        threads = []
        for i, life in enumerate((0.05, 0.1, 0.2, 0, 0, 0)):
            desk = self.desk("d%d" % i, shell="sleep %s 9>&-\nexit 139" % life if life else "exec sleep 500 9>&-")
            threads.append(threading.Thread(target=play, args=(desk, life, 83 + i)))
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(failures, [])
        self.assertGreater(len(pressed), 40)

    def test_many_presses_start_one_shell(self):
        desk = self.desk(shell='[[ -e %s/live ]] && exec sleep 500 9>&-\nexit 139' % self.path("d"))
        self.assertTrue(desk.waiting(), desk.stuck())
        write(desk.root + "/live", "")
        for _ in range(12):
            desk.restart()
            time.sleep(0.01)
        self.assertTrue(until(lambda: len(desk.starts()) == 2, 5), desk.stuck())
        time.sleep(1.5)
        self.assertEqual(len(desk.starts()), 2, "one start answers them all")
        self.assertEqual(proc_state(desk.starts()[-1]), "S", "and that shell is left running")
        self.assertEqual(read(desk.root + "/twice"), "")
        self.assertEqual(desk.state().get("phase"), "running")

    def test_the_backoff_starts_over(self):
        desk = self.desk(shell="exit 139", first_wait=2)
        waits = []
        for _ in range(5):                                               # 2, 4, 8, 16, 32: ended from outside, by pid
            self.assertTrue(desk.waiting(), desk.stuck())
            nap, wait = desk.nap()
            waits.append(wait)
            n = len(desk.starts())
            os.kill(nap, signal.SIGTERM)
            self.assertTrue(until(lambda: len(desk.starts()) == n + 1, 5), desk.stuck())
        self.assertEqual(waits, [2, 4, 8, 16, 32], "ending the wait's sleep still climbs the ladder")
        self.assertTrue(desk.waiting(), desk.stuck())
        self.assertEqual(desk.state()["backoff"], 64)
        desk.restart()
        self.assertTrue(until(lambda: len(desk.starts()) == 7, 5), desk.stuck())
        self.assertTrue(until(lambda: desk.state().get("backoff") == 4 and desk.waiting(), 5), desk.stuck())
        self.assertIn("the backoff starts over (next wait 4s, was 128s)", desk.log())

    def test_no_break_where_a_request_can_arrive(self):
        """bash runs no command between a `break` or `continue` and the end of the loop, not even those of a trap: a
        request that lands there is gone without a trace. So the main loop may use neither."""
        code = read(SUPERVISOR).split("\ntrap on_restart_request USR1\n", 1)[1]
        used = [l.strip() for l in code.splitlines() if re.search(r"\b(break|continue)\b", l.split("#")[0].split('log "')[0])]
        self.assertEqual(used, [])

    def test_a_lost_exit_is_not_waited_for(self):
        """reap(), taken out of the script: bash says the child is running, the kernel says it is gone."""
        body = read(SUPERVISOR)
        self.assertIn("\nreap() {", body)
        reap = "reap() {" + body.split("\nreap() {", 1)[1].split("\n}\n", 1)[0] + "\n}\n"
        run = subprocess.run([BASH, "-u", "-c", reap + '''
requests=0
sleep 30 & card=$!
sleep 30 & lost=$!
(exit 7) & kept=$!; builtin wait "$kept"
kill() { [[ "$1 $2" == "-0 $lost" ]] && return 1; builtin kill "$@"; }
reap "$lost"; echo "lost: [${reap_rc}] still listed: $(jobs -rp | grep -cx "$lost")"
reap "$kept"; echo "kept: [${reap_rc}]"
builtin kill "$card" "$lost"; reap "$card"; echo "ended: [${reap_rc}]"
'''], capture_output=True, text=True, timeout=10)
        self.assertEqual(run.stdout.splitlines(), ["lost: [] still listed: 0", "kept: [7]", "ended: [143]"], run.stderr)


# ── the pacman toast ─────────────────────────────────────────────────────────────────────────────────────
LONGEST = 2.0                                                            # what a transaction may be held up for
HANG = "trap '' TERM\nexec sleep 25"                                     # does not answer, and ignores a polite end


class Hook:
    """bin/nyxus-pacman-toast, started the way libalpm starts a hook: the package names come through a socket
    on stdin, and pacman goes on when the hook has ended AND everybody has closed its output."""

    def __init__(self, root, users, *, me=0, bus="yes", notify="", packages=("one", "two", "three"), stdin_stays_open=False,
                 real_bus=None):
        self.root, self.run = root, real_bus or os.path.join(root, "run")
        tools = os.path.join(root, "bin")
        for uid in users:
            if not os.path.exists(os.path.join(self.run, str(uid), "bus")):
                make_socket(os.path.join(self.run, str(uid), "bus"))
            mode = bus[uid] if isinstance(bus, dict) else bus
            write(os.path.join(root, "answers", str(uid)), {"yes": "echo b true", "no": "echo b false", "hang": HANG}[mode])
        # Who somebody is, is read off the folder their bus is in.
        whose = 'dir="${DBUS_SESSION_BUS_ADDRESS#unix:path=}"; dir="${dir%/bus}"; uid="${dir##*/}"\n'
        if not real_bus:
            script(tools, "busctl", whose + 'echo busctl >> %s/called\n. "%s/answers/$uid"' % (root, root))
        script(tools, "notify-send", whose + 'export -p > "%s/env.$uid"\nprintf "%%s\\n" "$@" > "%s/said.$uid"\n%s' % (root, root, notify))
        script(tools, "id", 'n="${*: -1}"; [[ "$n" == user* ]] && echo "${n#user}" || echo %d' % me)
        script(tools, "setpriv", 'echo "$@" >> %s/setpriv\nwhile [[ "$1" != -- ]]; do shift; done; shift; exec "$@"' % root)
        # What it used before, and must not need any more (they work, so that the old script can be tested too).
        script(tools, "loginctl", "echo loginctl >> %s/called\n%s" % (root, "\n".join("echo '%d user%d no active'" % (u, u) for u in users)))
        script(tools, "sudo", 'echo sudo >> %s/called\nshift 2; exec env "$@"' % root)
        env = {"PATH": tools + ":/usr/bin:/bin", "HOME": root, "NYXUS_TOAST_RUN": self.run, "ROOTS_OWN": "secret"}
        ours, theirs = socket.socketpair()
        began = time.monotonic()
        self.proc = subprocess.Popen([BASH, TOAST], env=env, stdin=theirs, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     start_new_session=True)
        theirs.close()
        ours.sendall("".join(p + "\n" for p in packages).encode())
        if not stdin_stays_open:
            ours.close()
        self.output, closed = b"", threading.Event()

        def drain():
            with self.proc.stdout:
                self.output = self.proc.stdout.read()
            closed.set()
        threading.Thread(target=drain, daemon=True).start()
        try:
            self.code = self.proc.wait(8)
            closed.wait(max(0.0, 8 - (time.monotonic() - began)))
        except subprocess.TimeoutExpired:
            self.code = "still running"
        self.held = time.monotonic() - began if closed.is_set() else 99.0
        if self.code == "still running" or not closed.is_set():
            os.killpg(self.proc.pid, signal.SIGKILL)
            for pid in self.left():
                os.kill(pid, signal.SIGKILL)
            self.proc.wait()
        ours.close()

    def left(self):
        """Processes the hook started for somebody's desktop that are still there."""
        out = []
        for pid in filter(str.isdigit, os.listdir("/proc")):
            try:
                with open("/proc/%s/environ" % pid, "rb") as f:
                    if (self.run + "/").encode() in f.read() and proc_state(int(pid)) != "Z":
                        out.append(int(pid))
            except OSError:
                pass
        return out

    def message(self, uid):
        return read(os.path.join(self.root, "said.%d" % uid)).splitlines()

    def called(self):
        return set(read(os.path.join(self.root, "called")).split())


class PacmanToast(Scratch):
    TEXT = ["-a", "NYXUS", "-i", "system-software-update", "System update complete"]

    def background(self, command, env=None):
        p = subprocess.Popen(command, env=dict(os.environ, **(env or {})), stdout=subprocess.DEVNULL, start_new_session=True)
        self.addCleanup(p.wait)
        self.addCleanup(p.terminate)

    def hook(self, name="h", users=(61001,), **kw):
        """A run that took a little too long is tried again: a busy machine can do that, a hook that hangs does it
        every time."""
        for attempt in range(3):
            h = Hook(self.path("%s%d" % (name, attempt)), users, **kw)
            if h.held <= LONGEST or h.held > 4:
                break
        self.assertEqual(h.code, 0)
        self.assertLessEqual(h.held, LONGEST, "held pacman up")
        return h

    def test_a_desktop_with_a_daemon_gets_the_toast(self):
        h = self.hook()
        self.assertEqual(h.message(61001), self.TEXT + ["3 package transaction(s) processed."])
        env = read(h.root + "/env.61001")
        self.assertIn('DBUS_SESSION_BUS_ADDRESS="unix:path=%s/61001/bus"' % h.run, env)
        self.assertIn('XDG_RUNTIME_DIR="%s/61001"' % h.run, env)
        self.assertNotIn("ROOTS_OWN", env, "root's environment stays with root")
        self.assertEqual(h.called(), {"busctl"}, "neither sudo nor logind is needed")
        self.assertEqual(h.output, b"", "nothing is printed between pacman's own lines")
        self.assertEqual(h.left(), [])

    def test_the_count(self):
        self.assertEqual(self.hook("none", packages=()).message(61001)[-1], "0 package transaction(s) processed.")
        many = self.hook("many", packages=["package-with-a-long-name-%d" % i for i in range(3000)])
        self.assertEqual(many.message(61001)[-1], "3000 package transaction(s) processed.")

    def test_without_a_daemon_nothing_is_sent_or_started(self):
        h = self.hook(bus="no")
        self.assertEqual(h.message(61001), [])
        self.assertEqual(h.left(), [])

    def test_nobody_logged_in(self):
        self.assertEqual(self.hook(users=()).called(), set())

    def test_nothing_that_hangs_holds_pacman_up(self):
        """All at the same time: a bus that never answers, a daemon that never answers, stdin that never closes."""
        runs, errors = {}, []

        def go(name, **kw):
            try:
                runs[name] = self.hook(name, **kw)
            except Exception as e:                                       # noqa: BLE001 — reported below
                errors.append("%s: %s" % (name, e))
        jobs = [threading.Thread(target=go, args=(n,), kwargs=kw) for n, kw in (
            ("bus", {"bus": "hang"}), ("daemon", {"notify": HANG}),
            ("stdin", {"stdin_stays_open": True}), ("everything", {"bus": "hang", "notify": HANG, "stdin_stays_open": True}))]
        for j in jobs:
            j.start()
        for j in jobs:
            j.join()
        self.assertEqual(errors, [])
        self.assertEqual(runs["stdin"].message(61001)[:5], self.TEXT, "without a count, but the toast is there")
        for name, h in runs.items():
            self.assertTrue(until(lambda h=h: not h.left(), 12, 0.2), "%s left something behind: %s" % (name, h.left()))

    def test_one_hanging_desktop_does_not_cost_the_others_their_toast(self):
        users = (61001, 61002, 61003)
        h = self.hook(users=users, bus={61001: "hang", 61002: "yes", 61003: "yes"})
        self.assertEqual([bool(h.message(u)) for u in users], [False, True, True])
        gid = os.stat(os.path.join(h.run, "61002")).st_gid
        for uid in (61002, 61003):                                       # root steps down to the owner of each bus
            self.assertIn("--reuid %d --regid %d --clear-groups --" % (uid, gid), read(h.root + "/setpriv"))

    def test_run_by_hand_it_only_tells_yourself(self):
        h = self.hook(users=(61001, 61002), me=61002)
        self.assertEqual([bool(h.message(u)) for u in (61001, 61002)], [False, True])
        self.assertEqual(read(h.root + "/setpriv"), "")

    @unittest.skipUnless(BUSCTL and DBUS_DAEMON, "needs busctl and dbus-daemon")
    def test_real_bus_where_a_daemon_could_be_started(self):
        """dunst and swaync are started by the bus itself when somebody sends a notification: not from here."""
        run, services = self.path("run"), self.path("services")
        address = "unix:path=%s/61001/bus" % run
        script(services, "daemon", "touch %s\nexec sleep 20" % self.path("started"))
        write(services + "/n.service", "[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=%s/daemon\n" % services)
        write(self.path("bus.conf"), '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
              '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd"><busconfig><type>session</type>'
              '<listen>%s</listen><servicedir>%s</servicedir><policy context="default">'
              '<allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>'
              % (address, services))
        os.makedirs(run + "/61001")
        self.background([DBUS_DAEMON, "--nofork", "--config-file=" + self.path("bus.conf")])
        ask = [BUSCTL, "--address=" + address, "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
               "NameHasOwner", "s", "org.freedesktop.Notifications"]

        def answer(expected):
            return until(lambda: subprocess.run(ask, capture_output=True, text=True, timeout=10).stdout == expected, 10, 0.05)
        self.assertTrue(answer("b false\n"), "the bus is up and nobody shows notifications")
        self.assertEqual(self.hook(real_bus=run).message(61001), [])
        self.assertFalse(os.path.exists(self.path("started")), "a notification daemon was started")
        if DBUS_TEST_TOOL:                                               # now with one that is running
            self.background([DBUS_TEST_TOOL, "echo", "--session", "--name=org.freedesktop.Notifications"],
                            {"DBUS_SESSION_BUS_ADDRESS": address})
            self.assertTrue(answer("b true\n"))
            self.assertEqual(self.hook("again", real_bus=run).message(61001), self.TEXT + ["3 package transaction(s) processed."])

    @unittest.skipUnless(BUSCTL, "needs busctl")
    def test_real_bus_that_never_answers(self):
        os.makedirs(self.path("run", "61001"))
        with socket.socket(socket.AF_UNIX) as deaf:                      # takes connections and says nothing
            deaf.bind(self.path("run", "61001", "bus"))
            deaf.listen(8)
            h = self.hook(real_bus=self.path("run"))
            self.assertEqual(h.message(61001), [])
            self.assertTrue(until(lambda: not h.left(), 12, 0.2))


# ── the Chromium launcher ────────────────────────────────────────────────────────────────────────────────
PRIVATE = "nyxus/chromium-xdg"


class Chromium(Scratch):
    def setUp(self):
        super().setUp()
        self.home, tools = self.path("home"), self.path("bin")
        os.makedirs(self.home)
        note = 'echo "${XDG_CONFIG_HOME-unset}" > %s/env.' % self.root
        # Chromium starts xdg-open with its own environment, and so does xdg-open with the app the link belongs to.
        self.browser = script(tools, "browser", 'printf "%%s\\n" "$@" > %s/args\n%schromium\nxdg-open exampleapp://signed-in' % (self.root, note))
        script(tools, "xdg-open", note + 'app\nconf="${XDG_CONFIG_HOME:-$HOME/.config}"\n'
               '[[ -L "$conf/ExampleApp/SingletonLock" ]] && echo "the running copy" > %s/app || echo "a blank window" > %s/app'
               % (self.root, self.root))
        script(tools, "secret-tool", "exit 1")
        self.env = {"PATH": tools + ":/usr/bin:/bin", "HOME": self.home, "NYXUS_CHROMIUM_BIN": self.browser}

    def config(self, *parts):
        return os.path.join(self.home, ".config", *parts)

    def launch(self, *args, config_home=None):
        """→ (the profile folder Chromium is given, its XDG_CONFIG_HOME, the one the app behind a link gets)"""
        env = dict(self.env, **({} if config_home is None else {"XDG_CONFIG_HOME": config_home}))
        run = subprocess.run([BASH, CHROMIUM, *args], env=env, capture_output=True, text=True, timeout=20)
        self.assertEqual((run.returncode, run.stderr), (0, ""))
        given = [a.split("=", 1)[1] for a in read(self.path("args")).splitlines() if a.startswith("--user-data-dir=")]
        self.assertEqual(len(given), 1, "exactly one profile is named")
        return given[0], read(self.path("env.chromium")).strip(), read(self.path("env.app")).strip()

    def profile(self, folder, what="Local State"):
        if what == "Local State":
            write(os.path.join(folder, "Local State"), "{}")
        for name in ("Cookies", "Bookmarks", "Sessions/Tabs_1"):
            write(os.path.join(folder, "Default", name), "%s of %s" % (name, folder))

    def tree(self):
        out = {}
        for folder, dirs, files in os.walk(self.config()):
            for n in dirs + files:
                p = os.path.join(folder, n)
                out[p] = (os.readlink(p) if os.path.islink(p) else os.path.isfile(p) and os.access(p, os.R_OK) and read(p), os.lstat(p).st_mtime_ns)
        return out

    def test_links_reach_the_running_app(self):
        os.makedirs(self.config("ExampleApp"))
        os.symlink("host-1234", self.config("ExampleApp", "SingletonLock"))
        self.assertEqual(self.launch(), (self.config("chromium"), "unset", "unset"))
        self.assertEqual(read(self.path("app")).strip(), "the running copy")
        self.assertFalse(os.path.exists(self.config(PRIVATE)), "no private folder is made")

    def test_a_config_folder_of_your_own_is_kept(self):
        for own in (self.path("own"), self.path("own") + "/", self.config()):
            with self.subTest(own):
                self.assertEqual(self.launch(config_home=own), (own + "/chromium", own, own))

    def test_the_old_private_folder_is_taken_off_again(self):
        """Handed on by an app that a browser started before this fix; twice when that had happened twice."""
        self.profile(self.config("chromium"))
        for times in (1, 2, 3):
            with self.subTest(times):
                leaked = "/".join([self.config()] + [PRIVATE] * times)
                self.assertEqual(self.launch("https://example.invalid/", config_home=leaked),
                                 (self.config("chromium"), self.config(), self.config()))
        own = self.path("own")
        self.assertEqual(self.launch(config_home=own + "/" + PRIVATE), (own + "/chromium", own, own))
        self.assertEqual(self.launch(config_home=self.config(PRIVATE + "-2"))[1], self.config(PRIVATE + "-2"), "only that folder")

    def test_the_settings_page_flags_are_found_from_a_leaked_launch(self):
        write(self.config("nyxus/browser/flags"), "--force-dark-mode\n--from-settings\n")
        self.launch(config_home=self.config(PRIVATE))
        self.assertIn("--from-settings", read(self.path("args")).splitlines())

    def test_which_profile_opens(self):
        """The real one ($XDG_CONFIG_HOME/chromium) whenever it holds anything; the one a leaked launch made in the
        private folder only when it is the only one. And no file of either is touched."""
        main, second = self.config("chromium"), self.config(PRIVATE, "chromium")
        elsewhere = self.path("home", "drive")

        def link(target):
            os.makedirs(os.path.dirname(main), exist_ok=True)
            os.symlink(target, main)
        mains = {
            # name: (how to make it, does it hold a profile or may it?)
            "none": (lambda: None, False),
            "empty": (lambda: os.makedirs(main), False),
            "theme file and crash reports only": (lambda: (write(main + "/External Extensions/a.json", "{}"), os.makedirs(main + "/Crash Reports")), False),
            "link to an empty folder": (lambda: (os.makedirs(elsewhere), link(elsewhere)), False),
            "used": (lambda: self.profile(main), True),
            "restored without Local State": (lambda: self.profile(main, "Default"), True),
            "link to a used folder": (lambda: (self.profile(elsewhere), link(elsewhere)), True),
            "link to a drive that is not there": (lambda: link(self.path("not-mounted")), True),
            "cannot be looked into": (lambda: (self.profile(main), os.chmod(main, 0)), True),
        }
        seconds = {"none": (lambda: None, False), "empty": (lambda: os.makedirs(second), False),
                   "used": (lambda: self.profile(second), True), "used, no Local State": (lambda: self.profile(second, "Default"), True)}
        for m, (make_main, main_counts) in mains.items():
            if m == "cannot be looked into" and os.geteuid() == 0:
                continue                                                 # root can look into anything
            for s, (make_second, second_used) in seconds.items():
                with self.subTest(main=m, second=s):
                    self._remove()
                    self.setUp()
                    main, second, elsewhere = self.config("chromium"), self.config(PRIVATE, "chromium"), self.path("home", "drive")
                    make_main()
                    make_second()
                    before = self.tree()
                    for config_home in (None, self.config(PRIVATE)):     # a clean launch and a leaked one agree
                        opened = self.launch(config_home=config_home)[0]
                        self.assertEqual(opened, second if second_used and not main_counts else main)
                    self.assertEqual(self.tree(), before, "a launch must not move or change anything")

    def test_a_profile_you_name_yourself_wins(self):
        self.profile(self.config(PRIVATE, "chromium"))
        self.assertEqual(self.launch("--user-data-dir=" + self.path("mine"))[0], self.path("mine"))


if __name__ == "__main__":
    unittest.main()
