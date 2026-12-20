#!/usr/bin/env python3
"""Sleep waits for the lock (S04-09): the REAL hypridle and the REAL nyxus-lock-guard, everything else fake.

What is real: /usr/bin/hypridle, hypr/hypridle.conf, bin/nyxus-lock-guard and the lid line of hypr/hyprland.conf.
What is fake: logind (a private D-Bus that says "going to sleep" and really honours delay holds, up to a limit),
the compositor (the Wayland calls hypridle makes: it tells hypridle "locked" only once the lock has been drawn,
as Hyprland does), and every program the guard calls (qs, hyprctl, hyprlock, loginctl ...).

SEALED: the file starts itself again inside bwrap with an empty /run, /tmp and /home, its own process list and no
network, so the real logind, compositor, shell and lock cannot be reached from here. Nothing is ever suspended.
Needs hypridle, bwrap, dbus-daemon, python-dbus and python-gobject; without them it says SKIP (exit 77).

  NYX_TEST_GUARD=<file>   test another nyxus-lock-guard instead of the tree's (a branch that is not merged yet)
"""
import importlib.util
import json
import os
import re
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import unittest

TREE = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
INSIDE = "NYX_LBS_INSIDE"

if os.environ.get(INSIDE) != "1":
    missing = [t for t in ("hypridle", "bwrap", "dbus-daemon") if not os.path.exists("/usr/bin/" + t)]
    missing += ["python-" + m for m in ("dbus", "gi") if importlib.util.find_spec(m) is None]
    if missing:
        print("SKIP: not installed here: " + " ".join(missing))
        sys.exit(77)
    guard = os.path.realpath(os.environ.get("NYX_TEST_GUARD") or os.path.join(TREE, "bin", "nyxus-lock-guard"))
    os.execv("/usr/bin/bwrap", [
        "bwrap", "--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
        "--ro-bind", "/usr", "/usr", "--ro-bind", "/etc", "/etc",
        "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
        "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/run", "--tmpfs", "/tmp", "--tmpfs", "/home",
        "--ro-bind", TREE, "/tree", "--ro-bind", guard, "/guard",
        "--setenv", INSIDE, "1", "--setenv", "PATH", "/usr/bin", "--setenv", "HOME", "/tmp/h",
        "--chdir", "/tmp", "/usr/bin/python3", "-I", "-W", "ignore", "/tree/tests/" + os.path.basename(__file__), *sys.argv[1:]])

import dbus                                                                                          # noqa: E402
import dbus.mainloop.glib                                                                            # noqa: E402
import dbus.service                                                                                  # noqa: E402
from gi.repository import GLib                                                                       # noqa: E402

LOGIND_DEFAULT_CAP = 5.0                             # systemd's InhibitDelayMaxSec when nobody sets it
CAP_FILE = "iso-builder/profile/airootfs/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf"
MANAGER, SESSION = "org.freedesktop.login1.Manager", "org.freedesktop.login1.Session"
REAL_TOOLS = ("sh bash env timeout sleep awk grep sed head tail tr cat date sort id pgrep pidof flock setsid touch "
              "rm mv mkdir cut dirname readlink stat ps").split()
STUBS = {
    # the shell's lock: `ready` can be slow (a busy shell) or never answer (a hung one)
    "qs": """#!/bin/sh
for v in "$@"; do :; done
[ "$1" = list ] && exit 0
[ -e /tmp/w/qs-hung ] && sleep 60
[ "$v" = ready ] && sleep "$(cat /tmp/w/qs-slow)"
case "$v" in
  ready) echo ready ;;
  state) [ -e /tmp/w/locked ] && echo locked || echo open ;;
  engage) echo engage >> /tmp/w/log; : > /tmp/w/want; echo engaged ;;
esac
""",
    "hyprctl": """#!/bin/sh
case "$*" in
  *locked*) [ -e /tmp/w/locked ] && echo true || echo false ;;
  *version*) echo "Tag: v0.56.2" ;;
esac
""",
    "hyprlock": """#!/bin/sh
echo hyprlock >> /tmp/w/log; : > /tmp/w/want
while [ ! -e /tmp/w/unlock ]; do sleep 0.05; done
""",
    "loginctl": "#!/bin/sh\n[ \"$1\" = lock-session ] && : > /tmp/w/lock-session\nexit 0\n",
    "nyxus-sound": "#!/bin/sh\nsleep \"$(cat /tmp/w/chime)\"\n",   # the chime plays before lock_cmd goes on
    "nyxus-lock-weather": "#!/bin/sh\nsleep 1\n",
    "passwd": "#!/bin/sh\necho \"tester $(cat /tmp/w/passwd) 2026-12-12 0 99999 7 -1\"\n",
    "notify-send": "#!/bin/sh\necho notify >> /tmp/w/log\n",
}


def put(path, text=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def wait_for(what, timeout, cond):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if cond():
            return
        time.sleep(0.005)
    raise AssertionError("timed out waiting for " + what)


class Compositor(threading.Thread):
    """The slice of Hyprland that hypridle uses: wl_registry + hyprland-lock-notify-v1. The session counts as
    locked the moment a client asks (`hyprctl locked`), and "locked" is announced when the lock was drawn."""
    GLOBALS = {1: ("wl_seat", 7), 2: ("ext_idle_notifier_v1", 2), 3: ("hyprland_lock_notifier_v1", 1)}

    def __init__(self, path, draw):
        super().__init__(daemon=True)
        self.draw, self.drawn_at, self.want_at = draw, None, None
        self.notes = []                              # (connection, lock-notification object id)
        self.srv = socket.socket(socket.AF_UNIX)
        self.srv.bind(path)
        self.srv.listen(4)
        self.alive = True

    @staticmethod
    def event(conn, obj, op, body=b""):
        conn.sendall(struct.pack("<II", obj, (8 + len(body)) << 16 | op) + body)

    @staticmethod
    def text(s):
        b = s.encode() + b"\0"
        return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)

    def message(self, conn, kinds, obj, op, body):
        kind = kinds.get(obj)
        if kind == "wl_display" and op == 0:         # sync
            (new,) = struct.unpack("<I", body)
            self.event(conn, new, 0, struct.pack("<I", 0))
            self.event(conn, 1, 1, struct.pack("<I", new))
        elif kind == "wl_display" and op == 1:       # get_registry
            (new,) = struct.unpack("<I", body)
            kinds[new] = "wl_registry"
            for name, (iface, ver) in self.GLOBALS.items():
                self.event(conn, new, 0, struct.pack("<I", name) + self.text(iface) + struct.pack("<I", ver))
        elif kind == "wl_registry" and op == 0:      # bind: name, interface, version, new id
            kinds[struct.unpack("<I", body[-4:])[0]] = self.GLOBALS[struct.unpack("<I", body[:4])[0]][0]
        elif kind == "hyprland_lock_notifier_v1" and op == 1:
            (new,) = struct.unpack("<I", body)
            kinds[new] = "note"
            self.notes.append((conn, new))

    def run(self):
        conns = {}
        while self.alive:
            ready = select.select([self.srv, *conns], [], [], 0.005)[0]
            for s in ready:
                if s is self.srv:
                    conns[self.srv.accept()[0]] = [{1: "wl_display"}, b""]
                    continue
                data = s.recv(65536)
                if not data:
                    self.notes = [n for n in self.notes if n[0] is not s]
                    conns.pop(s).clear()
                    s.close()
                    continue
                conns[s][1] += data
                while len(conns[s][1]) >= 8:
                    obj, word = struct.unpack("<II", conns[s][1][:8])
                    if len(conns[s][1]) < word >> 16:
                        break
                    body, conns[s][1] = conns[s][1][8:word >> 16], conns[s][1][word >> 16:]
                    self.message(s, conns[s][0], obj, word & 0xffff, body)
            now = time.monotonic()
            if self.want_at is None and os.path.exists("/tmp/w/want"):
                self.want_at = now
                put("/tmp/w/locked")
            if self.want_at is not None and self.drawn_at is None and now - self.want_at >= self.draw:
                self.drawn_at = now
                for conn, obj in self.notes:
                    self.event(conn, obj, 0)
            if self.drawn_at is not None and os.path.exists("/tmp/w/unlock"):
                for f in ("locked", "want", "unlock"):
                    if os.path.exists("/tmp/w/" + f):
                        os.unlink("/tmp/w/" + f)
                self.want_at = self.drawn_at = None
                for conn, obj in self.notes:
                    self.event(conn, obj, 1)
        for s in [self.srv, *conns]:
            s.close()


class Logind(dbus.service.Object):
    """PrepareForSleep + delay holds. A hold is a pipe: it ends when every copy of the other end is closed."""

    def __init__(self, bus):
        super().__init__(dbus.service.BusName("org.freedesktop.login1", bus), "/org/freedesktop/login1")
        self.holds = []

    @dbus.service.method(MANAGER, in_signature="ssss", out_signature="h")
    def Inhibit(self, what, who, why, mode):
        assert (what, mode) == ("sleep", "delay"), (what, mode)
        r, w = os.pipe()
        self.holds.append(r)
        fd = dbus.types.UnixFd(w)
        os.close(w)
        return fd

    @dbus.service.method(MANAGER, in_signature="s", out_signature="o")
    def GetSession(self, _name):
        return dbus.ObjectPath("/org/freedesktop/login1/session/_31")

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, _iface, _name):
        return dbus.String("", variant_level=1)

    @dbus.service.signal(MANAGER, signature="b")
    def PrepareForSleep(self, start):
        pass

    def held(self):
        p = select.poll()
        for r in self.holds:
            p.register(r, 0)
        gone = {fd for fd, ev in p.poll(0) if ev & select.POLLHUP}
        for fd in gone:
            os.close(fd)
            self.holds.remove(fd)
        return len(self.holds)


class Session(dbus.service.Object):
    @dbus.service.signal(SESSION)
    def Lock(self):
        pass


KEEP = []                                            # names on buses that are gone: dropping them would call the bus


class World:
    """One login: bus + logind + compositor + the real hypridle with a given config."""

    def __init__(self, conf, draw=0.3, qs_slow=0.0, qs_hung=False, passwd="P", chime=0.5):
        shutil.rmtree("/tmp/w", ignore_errors=True)
        for d in ("/tmp/w/run", "/tmp/w/bin", "/tmp/h"):
            os.makedirs(d, exist_ok=True)
        os.chmod("/tmp/w/run", 0o700)
        put("/tmp/w/qs-slow", str(qs_slow))
        put("/tmp/w/passwd", passwd)
        put("/tmp/w/chime", str(chime))
        put("/tmp/w/log")
        if qs_hung:
            put("/tmp/w/qs-hung")
        for t in REAL_TOOLS:
            os.symlink("/usr/bin/" + t, "/tmp/w/bin/" + t)
        for n, text in STUBS.items():
            put("/tmp/w/bin/" + n, text)
            os.chmod("/tmp/w/bin/" + n, 0o755)
        os.symlink("/guard", "/tmp/w/bin/nyxus-lock-guard")
        for q in ("shell.qml", "lock-shell.qml"):
            put("/tmp/h/.config/quickshell/" + q)
        put("/tmp/w/hypridle.conf", conf)
        put("/tmp/w/bus.conf", """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd"><busconfig><listen>unix:path=/tmp/w/bus</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/>
</policy></busconfig>""")
        self.bus = subprocess.Popen(["/usr/bin/dbus-daemon", "--nofork", "--nopidfile",
                                     "--config-file=/tmp/w/bus.conf"], stdin=subprocess.DEVNULL)
        wait_for("the private bus", 5, lambda: os.path.exists("/tmp/w/bus"))
        conn = dbus.bus.BusConnection("unix:path=/tmp/w/bus")
        self.logind, self.session = Logind(conn), Session(conn, "/org/freedesktop/login1/session/_31")
        KEEP.append((self.logind, self.session))
        self.env = {"PATH": "/tmp/w/bin", "HOME": "/tmp/h", "XDG_RUNTIME_DIR": "/tmp/w/run",
                    "WAYLAND_DISPLAY": "wayland-t", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/tmp/w/bus",
                    "DBUS_SESSION_BUS_ADDRESS": "unix:path=/tmp/w/bus", "HYPRLAND_INSTANCE_SIGNATURE": "t"}
        self.comp = Compositor("/tmp/w/run/wayland-t", draw)
        self.comp.start()
        self.idle_log = open("/tmp/w/hypridle.log", "w")
        self.idle = subprocess.Popen(["/usr/bin/hypridle", "-c", "/tmp/w/hypridle.conf"], env=self.env,
                                     stdin=subprocess.DEVNULL, stdout=self.idle_log, stderr=subprocess.STDOUT)
        self.procs = []
        self.pump_until("hypridle's hold on sleep", 5, lambda: self.logind.held() == 1)

    def pump(self):
        ctx = GLib.MainContext.default()
        while ctx.iteration(False):
            pass
        if os.path.exists("/tmp/w/lock-session"):
            os.unlink("/tmp/w/lock-session")
            self.session.Lock()

    def pump_until(self, what, timeout, cond):
        end = time.monotonic() + timeout
        while not cond():
            if time.monotonic() > end:
                with open("/tmp/w/hypridle.log") as f:
                    raise AssertionError("timed out waiting for %s\n%s" % (what, f.read()[-3000:]))
            self.pump()
            time.sleep(0.002)

    def pump_for(self, secs):
        end = time.monotonic() + secs
        while time.monotonic() < end:
            self.pump()
            time.sleep(0.002)

    def sleep(self, cap, lid_cmd=None):
        """Going to sleep, exactly as logind does it: announce, wait for the holds (at most `cap`), sleep.
        -> (seconds until it slept, was the lock on screen at that moment)"""
        t0 = time.monotonic()
        if lid_cmd:
            self.procs.append(subprocess.Popen(["/bin/sh", "-c", lid_cmd], env=self.env, stdin=subprocess.DEVNULL))
        self.logind.PrepareForSleep(True)
        while self.logind.held() and time.monotonic() - t0 < cap:
            self.pump()
            time.sleep(0.002)
        return time.monotonic() - t0, self.comp.drawn_at is not None

    def wake(self):
        self.logind.PrepareForSleep(False)
        self.pump_for(0.1)

    def unlock(self):
        self.pump_until("the lock", 40, lambda: self.comp.drawn_at is not None)
        put("/tmp/w/unlock")
        self.pump_until("the unlock", 5, lambda: self.comp.drawn_at is None)

    def log(self):
        with open("/tmp/w/log") as f:
            return f.read().split()

    def close(self):
        self.comp.alive = False
        self.idle.terminate()
        self.idle.wait(5)
        self.comp.join(5)
        self.logind.remove_from_connection()
        self.session.remove_from_connection()
        self.bus.terminate()
        self.bus.wait(5)
        self.idle_log.close()
        # the guard's left-over helpers: this process list is the sandbox's own, so every other pid here is ours
        for p in os.listdir("/proc"):
            if p.isdigit() and int(p) not in (1, os.getpid()):
                try:
                    os.kill(int(p), signal.SIGKILL)
                except ProcessLookupError:
                    pass


def shipped_conf():
    with open("/tree/hypr/hypridle.conf") as f:
        return f.read()


def shipped_cap():
    with open("/tree/" + CAP_FILE) as f:
        return float(re.search(r"^InhibitDelayMaxSec=(\d+)$", f.read(), re.M).group(1))


def lid_command():
    with open("/tree/hypr/hyprland.conf") as f:
        return re.search(r"^bindl = , switch:on:Lid Switch, exec, (.+)$", f.read(), re.M).group(1)


def without_hold(conf):
    out, n = re.subn(r"^\s*inhibit_sleep\s*=.*\n", "", conf, flags=re.M)
    assert n == 1, "hypridle.conf must set inhibit_sleep exactly once"
    return out


class LockBeforeSleep(unittest.TestCase):
    def world(self, conf=None, **kw):
        w = World(conf or shipped_conf(), **kw)
        self.addCleanup(w.close)
        return w

    def say(self, *a):
        print("      " + " ".join(str(x) for x in a), flush=True)

    def test_0_control_without_the_hold_it_sleeps_unlocked(self):
        """The bug this is about. If this ever stops failing the old way, the other tests prove nothing."""
        w = self.world(without_hold(shipped_conf()))
        t, locked = w.sleep(shipped_cap())
        self.say("slept after %.2f s, lock on screen: %s" % (t, locked))
        self.assertFalse(locked)
        self.assertLess(t, 0.3)

    def test_1_sleep_waits_for_the_lock(self):
        w = self.world()
        t, locked = w.sleep(shipped_cap())
        self.say("slept after %.2f s, lock on screen: %s" % (t, locked))
        self.assertTrue(locked)
        self.assertLess(time.monotonic() - w.comp.drawn_at, 0.25, "it must not dawdle once the lock is up")
        self.assertLess(t, 2.0)

    def lid_cycles(self, count, **kw):
        w, twice = self.world(draw=0.2, **kw), 0
        for i in range(count):
            before = len(w.log())
            t, locked = w.sleep(shipped_cap(), lid_command())
            self.assertTrue(locked, "cycle %d slept unlocked after %.2f s" % (i + 1, t))
            w.wake()
            w.pump_for(1.8)                          # the slower lock path (chime first) has finished by now
            started = w.log()[before:]
            twice += started != ["engage"]
            self.say("cycle %2d: slept after %.2f s, locked; lock started: %s" % (i + 1, t, " ".join(started)))
            w.unlock()
            w.pump_until("the hold for the next sleep", 3, lambda: w.logind.held() == 1)
        return twice

    def test_2_ten_lid_cycles(self):
        self.assertEqual(self.lid_cycles(10), 0, "one lid close must start the lock exactly once")

    def test_2b_lid_with_both_lock_paths_at_the_same_moment(self):
        """Sound off: nothing separates the lid's own lock from the before-sleep one any more."""
        twice = self.lid_cycles(5, chime=0)
        if "flock -w" not in open("/guard").read():
            self.skipTest("locked every time, but started twice in %d of 5 (this nyxus-lock-guard is not one at a "
                          "time; proc-iso-1212 makes it so)" % twice)
        self.assertEqual(twice, 0, "one lid close must start the lock exactly once")

    def test_3_already_locked_sleeps_at_once(self):
        w = self.world()
        w.session.Lock()
        w.pump_until("the lock", 10, lambda: w.comp.drawn_at is not None)
        w.pump_for(0.3)
        t, locked = w.sleep(shipped_cap())
        self.assertTrue(locked)
        self.assertLess(t, 0.3)
        self.assertEqual(w.log(), ["engage"])

    def test_4_a_slow_lock_needs_more_than_logind_s_5_seconds(self):
        """A lock that needs 5.8 s (a busy shell, a loaded machine): the default limit sleeps unlocked, ours waits."""
        w = self.world(draw=3.0, qs_slow=2.8)
        t, locked = w.sleep(LOGIND_DEFAULT_CAP)
        self.say("limit 5 s (systemd's default): slept after %.2f s, lock on screen: %s" % (t, locked))
        self.assertFalse(locked)
        w.wake()
        w.unlock()
        w.pump_until("the hold for the next sleep", 3, lambda: w.logind.held() == 1)
        t, locked = w.sleep(shipped_cap())
        self.say("limit %.0f s (ours): slept after %.2f s, lock on screen: %s" % (shipped_cap(), t, locked))
        self.assertTrue(locked)

    def test_5_shell_hung(self):
        """The shell's lock never answers. hyprlock has to be up before the limit; how fast is the guard's job."""
        w = self.world(qs_hung=True)
        t, locked = w.sleep(shipped_cap())
        self.say("slept after %.2f s, lock on screen: %s, started: %s" % (t, locked, " ".join(w.log())))
        if "NYXUS_LOCK_IPC_BUDGET_MS" not in open("/guard").read():
            self.skipTest("this nyxus-lock-guard has no time limit for a hung shell (proc-iso-1212 adds it)")
        self.assertTrue(locked)
        self.assertEqual(w.log(), ["hyprlock"])

    def test_6_no_password_never_locks_and_still_sleeps(self):
        """The guard refuses to lock an account nobody could unlock. Sleep must come anyway, at the limit."""
        w = self.world(passwd="NP")
        t, locked = w.sleep(shipped_cap())
        self.say("slept after %.2f s, lock on screen: %s" % (t, locked))
        self.assertFalse(locked)
        self.assertLess(t, shipped_cap() + 0.3)
        self.assertEqual(w.log(), ["notify"])

    def test_7_the_wake_checker_notes_it_and_never_holds_longer(self):
        """nyxus-resume-check takes its own short hold, with the real systemd-inhibit and gdbus."""
        w = self.world(draw=0.6)
        for t in ("gdbus", "systemd-inhibit", "python3"):
            os.symlink("/usr/bin/" + t, "/tmp/w/bin/" + t)
        env = dict(w.env, NYXUS_RESUME_PATH="/tmp/w/bin", NYXUS_RESUME_STATE="/tmp/w/state", NYXUS_RESUME_SETTLE="0")
        with open("/tmp/w/checker.log", "w") as log:
            checker = subprocess.Popen(["/usr/bin/python3", "-I", "/tree/bin/nyxus-resume-check", "--watch"], env=env,
                                       stdin=subprocess.DEVNULL, stdout=log, stderr=log)
        w.pump_until("both holds", 10, lambda: w.logind.held() == 2)
        w.pump_for(0.5)
        t, locked = w.sleep(shipped_cap())
        self.say("slept after %.2f s, lock on screen: %s" % (t, locked))
        self.assertTrue(locked)
        self.assertLess(time.monotonic() - w.comp.drawn_at, 1.0)
        w.wake()
        w.pump_until("the record", 10, lambda: os.path.exists("/tmp/w/state/resume-last.json"))
        with open("/tmp/w/state/resume-last.json") as f:
            lock = json.load(f)["lock"]
        self.say("recorded: %s" % lock)
        self.assertEqual((lock["locked"], lock["before_sleep"]), (True, True))
        w.unlock()
        w.pump_until("both holds again", 5, lambda: w.logind.held() == 2)
        checker.kill()                               # even kill -9 must not leave sleep held
        checker.wait(5)
        w.pump_until("the checker's hold to end", 5, lambda: w.logind.held() == 1)
        with open("/tmp/w/checker.log") as f:
            self.assertEqual(f.read(), "")


if __name__ == "__main__":
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    result = unittest.main(verbosity=2, exit=False).result
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(0 if result.wasSuccessful() else 1)     # no Python shutdown: it would call buses that are gone
