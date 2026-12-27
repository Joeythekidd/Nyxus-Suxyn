#!/usr/bin/env python3
"""test_wave2_apps_cleanmode.py [TREE] [--regress] [--full]: Keyboard Clean Mode, and the craft-v2 pass on Store, System
Monitor, Clock and Screenshot.

  1. bin/nyxus-clean-mode, run as a program: which devices it takes, that --dry-run changes nothing, the whole minute, and above
     all that the keyboard COMES BACK: after every signal, after kill -9 of the program, of its process group and of its watchdog
     too, after an error at any point, frozen, with a compositor that refuses, hangs or has gone, from any left-over journal
  2. every QML file of the pass is whole: qmllint, every Theme token it names exists, no property is named like a FINAL one (that
     stops an app from loading and no linter says so), no picture hangs on a mask that can be missed, no animation hard-codes its time
  3. what the new figures say, run in node straight out of the QML
  4. the house rules the pass must keep, and that none of its files names a person or a private project
  5. --regress: the existing Store tests, through scripts/run-tests.sh (its own sandbox, so it is asked for by hand and never
     from inside that runner).  --full: the minute once more on the real clock (it takes one)

Part 1 never touches the desk it runs on. The program gets a scratch HOME and runtime folder and a PATH that holds nothing but
stand-ins, and the stand-ins ask this test what to answer: it is the compositor (in the words of Hyprland 0.56 or of 0.57, over
hyprctl and over the socket), the notification server and systemd, and it writes down everything it is told, in order.

Exit 0 = all pass."""
import concurrent.futures, json, os, pwd, re, shutil, signal, socketserver, subprocess, sys, tempfile, threading, time

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
# in a checkout the program is in bin/, beside the shell. The live shell folder has nothing beside it: there it is the installed one
BESIDE = os.path.join(os.path.dirname(ROOT), "bin")
PLACES = [BESIDE] if os.path.isdir(BESIDE) else [os.path.join(pwd.getpwuid(os.getuid()).pw_dir, ".local/bin"), "/usr/local/bin", "/usr/bin"]
TOOL = next((t for t in (os.path.join(p, "nyxus-clean-mode") for p in PLACES) if os.path.exists(t)), os.path.join(PLACES[0], "nyxus-clean-mode"))
QML = ["Store.qml", "storekit/StoreHome.qml", "storekit/StoreUpdates.qml", "Sysmon.qml", "ClockApp.qml", "ClockDial.qml", "Screenshot.qml"]
PY = "/usr/bin/python3"
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:900]), flush=True)


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


# ══ 1. clean mode ════════════════════════════════════════════════════════════════════════════════════════════════
# A laptop with something of every kind on it: (list, the name Hyprland gives it, the kernel's name, bus, sysfs, keys, verdict).
TYPING = "402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe"      # a PS/2 keyboard: it lists a power key too
POWER = "10000000000000 0"
MACHINE = [
    ("keyboards", "video-bus", "Video Bus", 0x19, "LNXSYBUS:00/LNXVIDEO:00/input/input3", "3e000b00000000 0 0 0", "hotkeys"),
    ("keyboards", "power-button", "Power Button", 0x19, "LNXPWRBN:00/input/input2", POWER, ""),
    ("keyboards", "sleep-button", "Sleep Button", 0x19, "LNXSLPBN:00/input/input1", "4000 0 0", ""),
    ("keyboards", "gpio-keys", "gpio-keys", 0x19, "platform/gpio-keys.1.auto/input/input5", POWER, ""),      # its name does not say so
    ("keyboards", "acme-wmi-hotkeys", "Acme WMI hotkeys", 0x19, "platform/acme-wmi/input/input9", "800000000000 0 0 1500b00000c00 4000000200300000 e000000000000 0", "hotkeys"),
    ("keyboards", "at-translated-set-2-keyboard", "AT Translated Set 2 keyboard", 0x11, "platform/i8042/serio0/input/input4", TYPING, "keyboard"),
    ("keyboards", "acme-usb-keyboard", "Acme USB Keyboard", 0x03, "pci0000:00/usb1/1-1/1-1:1.0/input/input20", TYPING, ""),
    ("keyboards", "travel-keyboard", "Travel Keyboard", 0x05, "pci0000:00/usb1/1-9/bluetooth/hci0/input/input21", TYPING, ""),
    ("keyboards", "headset-(avrcp)", "Headset (AVRCP)", 0x05, "virtual/input/input22", "3 0 0 0", ""),
    ("keyboards", "typing-helper-virtual-device", "typing helper virtual device", 0x03, "virtual/input/input23", TYPING, ""),
    ("keyboards", "hl-virtual-keyboard", None, 0, "", "", ""),
    ("mice", "acme0001:00-06cb:ce67-mouse", "ACME0001:00 06CB:CE67 Mouse", 0x18, "platform/AMDI0010:00/i2c-1/input/input10", "30000 0 0 0 0", "touchpad"),
    ("mice", "acme0001:00-06cb:ce67-touchpad", "ACME0001:00 06CB:CE67 Touchpad", 0x18, "platform/AMDI0010:00/i2c-1/input/input11", "e520 10000 0 0 0 0", "touchpad"),
    ("mice", "acme-usb-mouse", "Acme USB Mouse", 0x03, "pci0000:00/usb1/1-2/1-2:1.0/input/input24", "1f0000 0 0 0 0", ""),
]
OFF = {m[1] for m in MACHINE if m[6]}
PADS = {m[1] for m in MACHINE if m[6] == "touchpad"}
SIG = "s1"
TMP = None            # where the desks stand; short, because a socket's path may have 107 letters

# every program clean mode calls is this one: it tells the test who it is and what it was asked, and says what it is told to
STAND_IN = """#!%s -IS
import json, os, socket, sys
s = socket.socket(socket.AF_UNIX)
s.connect(%r)
e = os.environ
s.sendall(json.dumps([os.path.basename(sys.argv[0]), sys.argv[1:], e.get("HYPRLAND_INSTANCE_SIGNATURE"), e.get("XDG_RUNTIME_DIR"), e.get("CM_T")]).encode() + b"\\n")
out, code = json.loads(s.makefile().readline() or '["", 97]')
print(out)
sys.exit(code)
"""
# the program with a line or two changed, for what cannot be had from outside: an error in the middle, a clock that jumps
DRIVER = """
import importlib.machinery, importlib.util, os, sys, time, types
loader = importlib.machinery.SourceFileLoader("cm", sys.argv[1])
cm = importlib.util.module_from_spec(importlib.util.spec_from_loader("cm", loader))
loader.exec_module(cm)
exec(sys.argv[2])
sys.exit(cm.main(sys.argv[3:]))
"""
# time that passes only while the program sleeps, so the minute is exact to the tick and takes no time
CLOCK = """
T, JUMP = [1000.0], [%r]
os.environ["CM_T"] = "1000.0"
def nap(s):
    T[0] += s
    if JUMP[0] and T[0] >= JUMP[0]:
        T[0] += 3600; JUMP[0] = 0
    os.environ["CM_T"] = str(round(T[0], 2))
cm.now, cm.CALL_S = lambda: T[0], 60
cm.time = types.SimpleNamespace(sleep=nap, time=time.time)
"""


def alive(pid):
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except OSError:
        return False


def with_home(prefix):
    """Every living process whose HOME lies there."""
    out = []
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open("/proc/%s/environ" % pid, "rb") as f:
                if any(e.startswith(b"HOME=" + prefix.encode()) for e in f.read().split(b"\0")) and alive(int(pid)):
                    out.append(int(pid))
        except OSError:
            pass
    return out


def until(cond, secs=20.0):
    """Wait for something to become true. The time is only for a machine that is busy with other things."""
    end = time.monotonic() + secs
    while not cond():
        if time.monotonic() > end:
            return False
        time.sleep(0.02)
    return True


class Server(socketserver.ThreadingUnixStreamServer):
    daemon_threads = True
    request_queue_size = 64

    def __init__(self, path, answer):
        class Ask(socketserver.BaseRequestHandler):
            def handle(self):
                try:
                    self.request.sendall(answer(self.request.recv(65536).decode()).encode())
                except OSError:
                    pass                      # it did not wait for the answer
        super().__init__(path, Ask)
        threading.Thread(target=self.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True).start()


class Desk:
    """One scratch machine, and what was done to it."""

    def __init__(self, machine=MACHINE, lua=False, toasts="quickshell", kernel=True, without=()):
        self.dir = tempfile.mkdtemp(prefix="cm", dir=TMP)
        self.home, self.rt, self.bin = (os.path.join(self.dir, n) for n in "hrb")
        self.sock = os.path.join(self.rt, "hypr", SIG, ".socket.sock")
        for d in (self.home, self.bin, os.path.dirname(self.sock)):
            os.makedirs(d)
        self.machine, self.lua, self.toasts = machine, lua, toasts
        self.on = {m[1]: True for m in machine}
        self.ours = {m[1] for m in machine if m[6]}
        self.log, self.lock = [], threading.RLock()
        self.refuse = lambda name, on: False  # the compositor will not
        self.hold = {}                        # program -> seconds it hangs before it answers
        self.broken = set()                   # programs that only fail
        self.open, self.last_id = set(), 40   # the toasts on the screen
        self.kernel = os.path.join(self.dir, "devices")
        if kernel:
            with open(self.kernel, "w") as f:
                for i, (_part, _n, name, bus, sysfs, keys, _k) in enumerate(m for m in machine if m[2]):
                    f.write('I: Bus=%04x Vendor=0001 Product=%04x Version=0001\nN: Name="%s"\nP: Phys=x\nS: Sysfs=/devices/%s\nU: Uniq=\nH: Handlers=kbd event%d\n'
                            'B: PROP=0\nB: EV=13\nB: KEY=%s\n\n' % (bus, i, name, sysfs, i, keys))
        ctl = os.path.join(self.dir, "c")
        self.servers = [Server(self.sock, self.compositor), Server(ctl, self.program)]
        tool = os.path.join(self.bin, "hyprctl")
        with open(tool, "w") as f:
            f.write(STAND_IN % (PY, ctl))
        os.chmod(tool, 0o755)
        for n in ("notify-send", "gdbus", "systemd-run", "systemctl"):
            os.link(tool, os.path.join(self.bin, n))
        for n in without:
            os.unlink(os.path.join(self.bin, n))

    # ── the journal, and what is in place at the moment something is switched off
    @property
    def journal_file(self):
        return os.path.join(self.home, ".cache/nyxus/clean-mode-devices.json")

    def journal(self):
        try:
            with open(self.journal_file) as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def safety(self, name):
        j = self.journal()
        dog, pid = j.get("watchdog") or 0, j.get("pid") or 0
        apart = alive(dog) and alive(pid) and os.getsid(dog) != os.getsid(pid) and os.getpgid(dog) != os.getpgid(pid)
        return {"journal": name in [d["name"] for d in j.get("devices", [])], "watchdog": apart,
                "timer": any(e["what"] == "timer" and e["token"] == j.get("token") for e in self.log)}

    def note(self, what, **more):
        with self.lock:
            self.log.append({"what": what, "at": time.monotonic(), **more})

    # ── the compositor
    def compositor(self, req, t=None):
        if req == "j/version":
            return '{"tag": "v0"}'
        if req == "j/devices":
            self.note("asked")
            return json.dumps({"tablets": [], "touch": [], "switches": [{"name": "lid-switch"}],
                               **{part: [{"address": "0x1", "name": m[1]} for m in self.machine if m[0] == part] for part in ("mice", "keyboards")}})
        if req == "/reload":
            self.note("reload")
            for m in self.machine:            # as measured: the keyboards are back and the touchpad is not
                self.on[m[1]] = self.on[m[1]] or m[0] == "keyboards"
            return "ok"
        old = re.fullmatch(r"/keyword device\[(.*)\]:enabled (true|false)", req, re.S)
        new = re.fullmatch(r'/eval hl\.device\(\{ name = "((?:[^"\\]|\\.)*)", enabled = (true|false) \}\)', req, re.S)
        if old and self.lua:
            return "keyword can't work with non-legacy parsers. Use eval."
        if not (old if not self.lua else new):
            self.note("strange", req=req)
            return "unknown request"
        name, on = (old or new)[1], (old or new)[2] == "true"
        if new:
            name = re.sub(r"(?:\\\d{3})+", lambda m: bytes(int(x) for x in m[0].split("\\")[1:]).decode("utf-8", "replace"), name)
        if name not in self.on:               # Hyprland takes any name; this one is nobody's
            self.note("stranger", name=name)
            return "ok"
        with self.lock:
            if self.refuse(name, on):
                self.note("refused", name=name, on=on)
                return "error"
            self.note("on" if on else "off", name=name, t=float(t or 0), **({} if on else self.safety(name)))
            self.on[name] = on
        return "ok"

    # ── the programs
    def program(self, line):
        name, argv, sig, rt, t = json.loads(line)
        time.sleep(self.hold.get(name, 0))
        if name in self.broken:
            return json.dumps(["", 1])
        out = ""
        if name == "hyprctl":
            if (sig, rt) != (SIG, self.rt):
                return json.dumps(["HYPRLAND_INSTANCE_SIGNATURE not set! (is hyprland running?)", 1])
            out = self.compositor("j/devices" if "devices" in argv else "/" + " ".join(argv), t)      # it exits 0 for a refusal too
        elif name == "notify-send":
            with self.lock:
                old = int(argv[argv.index("-r") + 1]) if "-r" in argv else 0
                if old not in self.open:
                    self.last_id += 1
                    old = self.last_id
                self.open.add(old)
                title, body = argv[argv.index("--") + 1:]
                share = [int(a.rsplit(":", 1)[1]) for a in argv if a.startswith("int:value:")]
                self.note("toast", title=title, body=body, id=old, replaced="-r" in argv, share=share[0] if share else -1, t=float(t or 0), up=len(self.open))
                out = str(old) if "-p" in argv else ""
        elif name == "gdbus" and argv[-1].endswith("GetServerInformation"):
            out = "('%s', 'x', '1', '1.2')" % self.toasts
        elif name == "gdbus":
            self.open.discard(int(argv[-1]))
            self.note("closed", id=int(argv[-1]))
        elif name == "systemd-run":
            opt = {a.split("=", 1)[0]: a.split("=", 1)[1] for a in argv if a.startswith("--") and "=" in a and not a.startswith("--setenv")}
            cut = next(i for i, a in enumerate(argv) if not a.startswith("-"))
            self.note("timer", token=argv[-1], unit=opt["--unit"], after=float(opt["--on-active"].rstrip("s")), cmd=argv[cut:],
                      env=dict(a.split("=", 2)[1:] for a in argv if a.startswith("--setenv=")), user="--user" in argv)
        elif name == "systemctl":
            self.note("timer off", unit=argv[-1])
        return json.dumps([out, 0])

    # ── running it
    def env(self):
        return {"HOME": self.home, "PATH": self.bin, "XDG_RUNTIME_DIR": self.rt, "HYPRLAND_INSTANCE_SIGNATURE": SIG, "NYXUS_CLEAN_INPUT_DEVICES": self.kernel,
                "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "LC_ALL": "C.UTF-8"}

    def start(self, *args, patch=None, env=None, **more):
        argv = [TOOL, *args] if patch is None else [PY, "-IB", "-c", DRIVER, TOOL, patch, *args]
        return subprocess.Popen(argv, env=env or self.env(), cwd="/", stdin=subprocess.DEVNULL, start_new_session=True, text=True,
                                **{"stdout": subprocess.PIPE, "stderr": subprocess.STDOUT, **more})

    def run(self, *args, **more):
        p = self.start(*args, **more)
        out = p.communicate(timeout=120)[0]
        return p.returncode, out

    def as_systemd(self):
        """What systemd does when the timer runs out: the command, with the environment it was given and nothing else."""
        e = next(e for e in self.log if e["what"] == "timer")
        return subprocess.run(e["cmd"], env=e["env"], cwd="/", stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)

    # ── what happened
    def of(self, *what):
        with self.lock:
            return [e for e in self.log if e["what"] in what]

    def is_off(self):
        return {n for n, on in self.on.items() if not on}

    def all_off(self):
        return self.is_off() == self.ours

    def done(self):
        return not self.is_off() and not os.path.exists(self.journal_file)

    def left_running(self):
        return with_home(self.home)

    def files(self):
        return sorted(os.path.join(d, f) for d, _s, fs in os.walk(self.home) for f in fs)

    def verdict(self, what, wait=20.0, quiet=True):
        """The promise, after anything: all on, no journal, nobody left running; and nothing was ever off without its four ways back."""
        back = until(self.done, wait)
        yield back, what + ": the keyboard and touchpad are back and the journal is gone", (self.is_off(), self.journal(), [(e["what"], e.get("name")) for e in self.log][-12:])
        gone = until(lambda: not self.left_running(), 10)
        bare = [e for e in self.of("off") if not (e["journal"] and e["watchdog"] and (e["timer"] or {"systemd-run"} & self.broken or not os.path.exists(os.path.join(self.bin, "systemd-run"))))]
        wrong = {e["name"] for e in self.of("off", "refused") if not e.get("on")} - self.ours
        if not quiet or not gone or bare or wrong:
            yield gone and not bare and not wrong, what + ": nobody is left running, and nothing went off before its ways back stood", (self.left_running(), bare, wrong)
        self.close()

    def vanish(self):
        """The compositor is gone, socket and all."""
        self.broken.add("hyprctl")
        gone = self.servers.pop(0)
        gone.shutdown()
        gone.server_close()
        os.unlink(self.sock)

    def close(self):
        for s in self.servers:
            s.shutdown()
            s.server_close()
        shutil.rmtree(self.dir, ignore_errors=True)


# ── the cases. Each is a generator of (is it so, what, extra) on a desk of its own, and they run side by side ──────────────
def case_dry_run():
    d = Desk()
    rc, out = d.run("--dry-run")
    off, _, on = out.partition("Stays on:")
    rows = lambda text: dict(re.findall(r"^  (\S+) {2,}(\S.*)$", text, re.M))
    yield rc == 0 and rows(off) == {m[1]: m[6] for m in MACHINE if m[6]}, "it takes the built-in keyboard, its hotkeys and both halves of the touchpad, and nothing else", out
    yield rows(on) == {"power-button": "power button", "sleep-button": "power button", "gpio-keys": "power button", "acme-usb-keyboard": "plugged in", "acme-usb-mouse": "plugged in",
                       "travel-keyboard": "Bluetooth", "headset-(avrcp)": "Bluetooth", "typing-helper-virtual-device": "plugged in", "hl-virtual-keyboard": "virtual"}, \
        "it leaves the power button alone, also under a name that does not say so, and whatever is plugged in, paired or virtual", rows(on)
    yield d.files() == [] and not [e for e in d.log if e["what"] != "asked"] and not d.left_running(), "--dry-run leaves no file, no toast and no process, and switches nothing", (d.files(), d.log)
    d.close()
    d = Desk(kernel=False)
    rc, out = d.run("--dry-run")
    off = rows(out.partition("Stays on:")[0])
    yield set(off) == OFF, "without the kernel's list the names alone still find them, and never the power button", out
    d.close()
    d = Desk()
    codes = [d.run(*a)[0] for a in (["--seconds", "0"], ["--seconds", "301"], ["--seconds", "-5"], ["--seconds", "1.5"], ["--seconds", "soon"], ["--sec", "5"], ["now"])]
    yield codes == [2] * 7 and not d.log and not d.files(), "a time it cannot keep is refused, and nothing is touched", (codes, d.log)
    d.close()


def minute(d, *args, jump=0):
    rc, out = d.run(*args, patch=CLOCK % jump)
    return rc, [(e["t"], e["title"]) for e in d.of("toast")], sorted({e["t"] for e in d.of("off")}), sorted({e["t"] for e in d.of("on")}), out


FIRST = "Keyboard Clean Mode — let go of the keys"
LEFT = "Keyboard Clean Mode — %ds left to wipe safely..."
BACK = "Keyboard & touchpad restored!"


def case_minute(lua, server):
    d = Desk(lua=lua, toasts=server)
    rc, toasts, off, on, out = minute(d)
    say = "the minute (Hyprland %s): " % ("0.57" if lua else "0.56")
    yield rc == 0 and toasts == [(1000.0, FIRST), (1001.5, LEFT % 60), (1016.5, LEFT % 45), (1031.5, LEFT % 30), (1046.5, LEFT % 15), (1056.5, LEFT % 5), (1061.5, BACK)], say + "let go, 60, 45, 30, 15, 5, restored, each on its second", (rc, toasts, out)
    yield {e["name"] for e in d.of("off")} == OFF and off == [1001.5] and on == [1061.5], say + "off for sixty seconds, once the fingers have left the keys", (off, on)
    # a key held down as the keyboard goes off repeats in the focused window: a word about wiping too early asks for just that
    order = [e["what"] if e["what"] != "toast" else "wipe" if "wipe safely" in e["title"] or "are off" in e["body"] else "word" for e in d.of("off", "on", "toast")]
    yield order == ["word"] + ["off"] * 5 + ["wipe"] * 5 + ["on"] * 5 + ["word"] and out.index("Let go") < out.index("You can wipe") < out.index("45 s left"), say + "nobody is told to wipe before everything is off", (order, out)
    t = d.of("toast")
    yield len({e["id"] for e in t}) == (1 if server == "mako" else 7) and all(e["up"] == 1 for e in t) and [e["replaced"] for e in t] == [False] + [True] * 6, say + "never more than one toast", t
    yield len(d.of("closed")) == (0 if server == "mako" else 6), say + "the old toast is only closed for the shell that would not draw it again", d.of("closed")
    yield [e["share"] for e in t] == [-1, 100, 75, 50, 25, 8, -1], say + "its bar runs down with the time", t
    timer, stop = d.of("timer"), d.of("timer off")
    yield len(timer) == 1 and timer[0]["user"] and timer[0]["after"] >= 60 + 1.5 + 3 and [e["unit"] for e in stop] == [timer[0]["unit"] + ".timer"], say + "one timer, later than everybody else, and taken away again", (timer, stop)
    yield from d.verdict(say + "at the end", quiet=False)


def case_lengths():
    for secs, marks in ((1, [1]), (5, [5]), (10, [10, 5]), (300, [300, 240, 180, 120, 90, 60, 45, 30, 15, 5])):
        d = Desk()
        rc, toasts, off, on, out = minute(d, "--seconds", str(secs))
        yield rc == 0 and [t for _, t in toasts] == [FIRST] + [LEFT % m for m in marks] + [BACK] and round(on[0] - off[0], 2) == secs, "--seconds %d" % secs, (toasts, off, on, out)
        yield from d.verdict("--seconds %d" % secs)
    d = Desk()
    rc, toasts, off, on, out = minute(d, jump=1020)
    yield rc == 0 and [t for _, t in toasts] == [FIRST, LEFT % 60, LEFT % 45, BACK] and on == [4620.0], "the lid was shut half way: on at once when it opens, and no countdown of what is over", (toasts, on, out)
    yield from d.verdict("the lid was shut half way")
    d = Desk()
    rc, toasts, off, on, out = minute(d, jump=1001)
    yield rc == 0 and not off and [t for _, t in toasts] == [FIRST, BACK], "the lid was shut before it began: then nothing goes off when it opens, and nobody is told to wipe", (toasts, off, out)
    yield from d.verdict("the lid was shut before it began")


def off_now(d, *args, **more):
    p = d.start(*(args or ("--seconds", "40")), **more)
    if not until(d.all_off):
        p.kill()
        raise RuntimeError("it never went off: %s %s" % (p.communicate()[0], d.log))
    return p, d.journal()


def case_signal(sig):
    d = Desk()
    p, _j = off_now(d)
    for _ in range(3):                        # whoever is impatient sends it again: it must not stop the way back
        p.send_signal(sig)
    out = p.communicate(timeout=60)[0]
    here = d.done()                           # by the program itself, before it left
    yield p.returncode == 128 + sig and here and d.of("toast")[-1]["title"] == BACK, "%s: it puts everything back before it goes, and says so" % sig.name, (p.returncode, out, d.is_off())
    yield from d.verdict(sig.name)


def case_too_soon():
    d = Desk()
    p = d.start("--seconds", "40")
    until(lambda: d.of("toast"))
    p.send_signal(signal.SIGTERM)
    p.communicate(timeout=60)
    yield p.returncode == 143 and not d.of("off"), "stopped before it began: nothing was ever off", d.log
    yield from d.verdict("stopped before it began")


def case_killed():
    d = Desk()
    p, _j = off_now(d)
    p.kill()
    t = time.monotonic()
    p.communicate()
    yield from d.verdict("kill -9 of the program", quiet=False)
    yield d.of("on") and max(e["at"] for e in d.of("on")) - t < 15 and d.of("toast")[-1]["title"] == BACK, "kill -9 of the program: the watchdog notices at once, not at the end of the time", d.log
    d = Desk()
    p, _j = off_now(d)
    os.killpg(p.pid, signal.SIGKILL)
    p.communicate()
    yield from d.verdict("kill -9 of its whole process group")
    d = Desk()
    p, _j = off_now(d)
    p.kill()
    p.communicate()
    until(d.done)
    rc, out = d.run("--seconds", "1")
    yield rc == 0, "kill -9, and then clean mode once more: the dead one holds no lock", out
    yield from d.verdict("clean mode after a kill")
    d = Desk()
    p, j = off_now(d)
    known = until(lambda: "wipe safely" in d.of("toast")[-1]["title"] and d.journal().get("toast") == d.last_id)
    same = {k: v for k, v in d.journal().items() if k != "toast"} == {k: v for k, v in j.items() if k != "toast"}
    p.kill()
    p.communicate()
    until(lambda: d.of("toast")[-1]["title"] == BACK)
    t = d.of("toast")[-1]
    yield known and t["title"] == BACK and t["up"] == 1, "kill -9: the toast that says 'wipe' goes when the keyboard is back", (known, d.journal(), t)
    yield same, "the journal is written anew for the toast's number and nothing else in it changes", j
    yield from d.verdict("kill -9 with a toast up")


def case_half_written():
    """The journal is written anew when the toast changes. Killed in the middle of that, the one before it has to do."""
    d = Desk()
    rc, out = d.run("--seconds", "40", patch="real, seen = os.replace, []\ndef f(a, b):\n    seen.append(a)\n    if len(seen) == 3: os._exit(7)\n    real(a, b)\nos.replace = f")
    back = until(d.done)
    until(lambda: not d.left_running(), 10)
    yield rc == 7 and d.of("off") and back and [os.path.basename(f) for f in d.files()] == ["clean-mode.lock"], "killed while it writes the journal anew: the one before it brings everything back, and no half of a file stays", (rc, d.files(), out)
    yield from d.verdict("killed while it writes the journal")


def case_both_killed(way):
    d = Desk()
    p, j = off_now(d)
    os.kill(j["watchdog"], signal.SIGKILL)
    p.kill()
    p.communicate()
    until(lambda: not d.left_running())
    time.sleep(0.5)
    yield d.all_off() and d.journal(), "with program and watchdog both killed only the journal is left (so this proves the next line)", d.is_off()
    r = d.as_systemd() if way != "--restore" else subprocess.CompletedProcess([], *d.run("--restore"))
    yield r.returncode == 0 and d.done() and d.of("toast")[-1]["title"] == BACK, way + " brings everything back alone", (r, d.is_off())
    yield from d.verdict(way)


def case_watchdog():
    d = Desk()
    p, j = off_now(d, "--seconds", "6")
    os.kill(j["watchdog"], signal.SIGKILL)
    out = p.communicate(timeout=60)[0]
    yield p.returncode == 0, "the watchdog alone is killed: the program finishes as if nothing happened", (p.returncode, out)
    yield from d.verdict("the watchdog alone is killed")
    d = Desk()
    p, _j = off_now(d, "--seconds", "4")
    p.send_signal(signal.SIGSTOP)
    yield until(d.done) and p.poll() is None, "the program is frozen: the watchdog acts when the time is up", d.is_off()
    p.send_signal(signal.SIGCONT)
    p.communicate(timeout=60)
    yield from d.verdict("the program is frozen and wakes up later")
    d = Desk()

    def freeze(_name, on):                    # at the third device, before the answer
        if not on and len(d.is_off()) == 2:
            d.refuse = lambda name, on: False
            os.kill(d.journal()["pid"], signal.SIGSTOP)
        return False
    d.refuse = freeze
    p = d.start("--seconds", "2")
    yield until(lambda: len(d.of("off")) == 3) and until(d.done) and p.poll() is None, "frozen in the middle of switching off: the watchdog brings back what is off", d.is_off()
    p.send_signal(signal.SIGCONT)
    p.communicate(timeout=60)
    rest = [e["what"] for e in d.log if e["what"] in ("on", "off")]
    yield p.returncode == 0 and "off" not in rest[rest.index("on"):], "... and when it wakes up it switches nothing off any more", (p.returncode, rest)
    yield from d.verdict("frozen in the middle of switching off")


ERRORS = {
    "an error during the countdown": "def f(self): raise RuntimeError('planted')\ncm.Cleaning.countdown = f",
    "out of memory during the countdown": "def f(self): raise MemoryError\ncm.Cleaning.countdown = f",
    "sys.exit() during the countdown": "def f(self): sys.exit(9)\ncm.Cleaning.countdown = f",
    "an error in the middle of switching off": "real, seen = cm.Hypr.switch, []\ndef f(self, *a):\n    seen.append(a)\n    if len(seen) == 3: raise ValueError('planted')\n    return real(self, *a)\ncm.Hypr.switch = f",
    "an error in a toast": "real = cm.Toaster.left\ndef f(self, s, n):\n    if s < n: raise OSError('planted')\n    real(self, s, n)\ncm.Toaster.left = f",
    "a sudden end with no way out run at all": "cm.Cleaning.countdown = lambda self: os._exit(7)",
    "an error in the way back itself": "real, me = cm.Hypr.bring_back, os.getpid()\ndef f(self, names, reload=True):\n    if os.getpid() == me: raise RuntimeError('planted')\n    return real(self, names, reload)\ncm.Hypr.bring_back = f\ncm.Cleaning.countdown = lambda self: None",
}


def case_error(what):
    d = Desk()
    rc, out = d.run("--seconds", "20", patch=ERRORS[what])
    yield rc != 0 and d.of("off"), what + ": it says that it failed", (rc, out)
    yield from d.verdict(what)


UNSAFE = {
    "the journal cannot be written": ("", lambda d: os.makedirs(d.journal_file)),
    "the cache folder cannot be made": ("", lambda d: open(os.path.join(d.home, ".cache"), "w").close()),
    "the disk is full": ("def f(fd): raise OSError(28, 'No space left on device')\nos.fsync = f", None),
    "no process can be started": ("def f(): raise OSError(11, 'Resource temporarily unavailable')\nos.fork = f", None),
    "the watchdog dies before it is ready": ("real, me = os.fork, os.getpid()\ndef f():\n    if os.getpid() == me: return real()\n    raise OSError(11, 'Resource temporarily unavailable')\nos.fork = f", None),
}


def case_unsafe(what):
    d, (patch, prepare) = Desk(), UNSAFE[what]
    if prepare:
        prepare(d)
    rc, out = d.run("--seconds", "5", patch=patch)
    yield rc == 1 and not d.of("off") and "nyxus-clean-mode:" in out, what + ": then nothing is switched off at all", (rc, out, d.log)
    yield not d.journal() and until(lambda: not d.left_running(), 10), what + ": and nothing is left behind", (d.files(), d.left_running())
    d.close()


def case_restore():
    d = Desk()
    p, j = off_now(d)
    rc, out = d.run("--restore")
    here = d.done()
    p.communicate(timeout=60)
    yield rc == 0 and here and p.returncode == 143, "--restore ends a running clean mode", (rc, out, p.returncode)
    yield [e["title"] for e in d.of("toast")].count(BACK) == 1, "--restore during a run says it once, not twice", d.of("toast")
    yield from d.verdict("--restore during a run")
    d = Desk()
    d.on.update({n: False for n in OFF})
    rc, out = d.run("--restore")
    yield rc == 0 and d.of("toast")[-1]["title"] == BACK, "--restore without a journal switches on everything hyprctl lists", (rc, out)
    yield from d.verdict("--restore without a journal")
    for text in ("", "{", "[]", "null", '{"devices": 5, "pid": "x", "toast": [], "end": {}}', '{"devices": [1, {"name": 7}, {}], "pid": -1, "signature": 3, "runtime": null}', "\0\1\2"):
        d = Desk()
        d.on.update({n: False for n in OFF})
        os.makedirs(os.path.dirname(d.journal_file))
        with open(d.journal_file, "w") as f:
            f.write(text)
        rc, out = d.run("--restore")
        yield rc == 0 and not d.is_off(), "--restore with a damaged journal: %r" % text[:40], (rc, out, d.is_off())
        d.close()
    d = Desk()
    d.vanish()
    rc, out = d.run("--restore")
    yield rc == 1 and "nyxus-clean-mode:" in out, "--restore with no compositor to ask says so", (rc, out)
    d.close()


def case_left_over():
    """What an earlier run left (a crash of the whole machine, say) is put right before anything new begins."""
    d = Desk()
    p, j = off_now(d)
    os.kill(j["watchdog"], signal.SIGKILL)
    p.kill()
    p.communicate()
    mark = len(d.log)
    rc, out = d.run("--seconds", "1")
    first = [e["what"] for e in d.log[mark:] if e["what"] in ("on", "off")]
    yield rc == 0 and first == ["on"] * 5 + ["off"] * 5 + ["on"] * 5, "a left-over journal: first back on, then clean mode", (rc, first, out)
    yield from d.verdict("a left-over journal")
    d = Desk()
    os.makedirs(os.path.dirname(d.journal_file))
    with open(d.journal_file, "w") as f:
        json.dump({**j, "socket": os.path.join(d.rt, "hypr/before-the-restart/.socket.sock")}, f)
    rc, out = d.run("--seconds", "1")
    first = [e["what"] for e in d.log if e["what"] in ("on", "off")]
    yield rc == 0 and first == ["off"] * 5 + ["on"] * 5, "a journal from before a restart is let go: a new compositor starts with everything on", (rc, first, out)
    yield from d.verdict("a journal from before a restart")


def case_turns():
    d = Desk()
    p, _j = off_now(d)
    rc, out = d.run("--seconds", "9")
    yield rc == 3 and d.all_off() and "already on" in out, "a second one while the first runs is turned away and changes nothing", (rc, out)
    rc, _ = d.run("--failsafe", "0123456789abcdef")
    yield rc == 0 and d.all_off(), "a timer of another clean mode changes nothing", (rc, d.is_off())
    p.terminate()
    p.communicate(timeout=60)
    toasts = len(d.of("toast"))
    late = d.as_systemd()
    yield p.returncode == 143 and late.returncode == 0 and len(d.of("toast")) == toasts, "its own timer coming late finds nothing to do and says nothing", late
    yield from d.verdict("the first one")
    d = Desk(machine=[m for m in MACHINE if not m[6]])
    rc, out = d.run("--seconds", "5")
    yield rc == 4 and not d.of("off", "on", "toast", "timer") and not d.journal(), "no built-in keyboard here: it says so and does nothing", (rc, out, d.log)
    d.close()


def case_refused():
    d = Desk()
    d.refuse = lambda name, on: not on and name.endswith("touchpad")
    rc, out = d.run("--seconds", "5")
    yield rc == 1 and len(d.of("off")) and "did not switch off" in out, "one device will not go off: all or nothing", (rc, out)
    yield from d.verdict("one device will not go off")
    d = Desk()
    p, _j = off_now(d, "--seconds", "5")
    d.refuse = lambda name, on: on
    out = p.communicate(timeout=60)[0]
    yield p.returncode == 1 and d.is_off() == PADS and d.journal() and "--restore" in out, "the compositor refuses: a reload has the keyboard back at least, the journal stays, and it says what to do", (p.returncode, d.is_off(), out)
    d.refuse = lambda name, on: False
    yield from d.verdict("the compositor refuses for a while: the watchdog keeps at it", 40)


def case_logged_out():
    d = Desk()
    p, _j = off_now(d)
    d.vanish()
    p.send_signal(signal.SIGHUP)
    p.communicate(timeout=60)
    yield until(lambda: not d.left_running(), 30) and not d.journal(), "the session is over, compositor and all: the watchdog lets go too", (d.left_running(), d.journal())
    d.close()


def case_hyprctl():
    d = Desk(without=("hyprctl",))
    rc, out = d.run("--seconds", "1")
    yield rc == 0 and {e["name"] for e in d.of("off")} == OFF, "without hyprctl it speaks to the compositor itself", (rc, out)
    yield from d.verdict("without hyprctl")
    d = Desk()
    d.hold["hyprctl"] = 30
    rc, out = d.run("--seconds", "9")
    yield rc == 0 and {e["name"] for e in d.of("off")} == OFF, "hyprctl hangs: it does not wait for it", (rc, out)
    yield from d.verdict("hyprctl hangs")


def case_toasts(when):
    d = Desk()
    if when == "from the start":
        d.hold.update({"notify-send": 30, "gdbus": 30})
    p, _j = off_now(d, "--seconds", "7", patch="cm.CALL_S = 4")      # twice its patience, so that waiting past the end would show
    d.hold.update({"notify-send": 30, "gdbus": 30})
    out = p.communicate(timeout=60)[0]
    took = d.of("on")[-1]["at"] - d.of("off")[0]["at"]
    yield p.returncode == 0 and took < 7 + 3, "toasts hang %s: the time is kept all the same" % when, (p.returncode, took, out)
    yield from d.verdict("toasts hang " + when)


def case_no_timer(way):
    d = Desk(without=("systemd-run", "systemctl") if way == "missing" else ())
    d.broken.update({"systemd-run"} if way == "broken" else ())
    p, _j = off_now(d)
    p.kill()
    p.communicate()
    yield from d.verdict("no systemd timer (%s) and kill -9: the watchdog stands alone" % way)


def case_closed_terminal():
    d = Desk()
    r, w = os.pipe()
    p, _j = off_now(d, "--seconds", "7", stdout=w)
    os.close(w), os.close(r)                  # the terminal is gone, and "5 s left" has nowhere to go
    p.wait(timeout=60)
    yield p.returncode == 0, "the terminal is closed in the middle: it goes on without it", p.returncode
    yield from d.verdict("the terminal is closed")


def case_names():
    """Names come from the hardware. The new Hyprland is told in Lua, so nothing in a name may become code."""
    bad = ['nasty" }) hl.exec("x") --', "back\\slash\\", "new\nline", "tastatur-für-küche", "]]..os.exit()..[["]
    d = Desk(lua=True, machine=[("keyboards", n, "k%d" % i, 0x11, "platform/i8042/serio0/input/input%d" % i, TYPING, "keyboard") for i, n in enumerate(bad)])
    with open(d.kernel) as f:                 # the kernel's list has them under the same name
        text = f.read()
    for i, n in enumerate(bad):
        text = text.replace('"k%d"' % i, '"%s"' % n.replace("\n", " "))
    with open(d.kernel, "w") as f:
        f.write(text)
    rc, out = d.run("--seconds", "1")
    said = [e for e in d.of("strange") if not e["req"].startswith("/keyword")]
    yield rc == 0 and {e["name"] for e in d.of("off")} == set(bad) and not said, "a device with quotes, brackets or a line break in its name stays a name", (rc, out, said, d.of("off"))
    yield from d.verdict("odd names")
    d = Desk()
    code = "for s in ('/fixed', '/plugged', '/none'): print(s, cm.usb_is_fixed('/devices/usb1' + s + '/x/input1', ROOT))\nsys.exit(0)"
    for port, word in (("fixed", "fixed"), ("plugged", "removable"), ("none", "")):
        os.makedirs(os.path.join(d.dir, "sys/devices/usb1", port, "x/input1"))
        for where in (port, "") if word else ():
            with open(os.path.join(d.dir, "sys/devices/usb1", where, "removable"), "w") as f:
                f.write((word if where else "unknown") + "\n")
    rc, out = d.run(patch="ROOT = %r\n" % os.path.join(d.dir, "sys") + code)
    yield out.split() == ["/fixed", "True", "/plugged", "False", "/none", "False"], "a USB keyboard counts as built in only when its port is wired inside", out
    d.close()


def case_full():
    d = Desk()
    p, _j = off_now(d, "--seconds", "60")
    out = p.communicate(timeout=120)[0]
    t = d.of("toast")
    zero = d.of("off")[0]["at"]
    at = [round(e["at"] - zero) for e in t[2:]]
    told = t[0]["at"] < zero and d.of("off")[-1]["at"] < t[1]["at"] < zero + 5      # "let go" before, "wipe" after: late on a busy machine, never early
    yield p.returncode == 0 and at == [15, 30, 45, 55, 60] and told and d.of("on")[-1]["at"] - zero < 62, "--full: a real minute", (at, out)
    yield from d.verdict("--full", quiet=False)


def part_clean_mode():
    global TMP
    print("== 1. clean mode, and the way back")
    if not os.path.isdir(BESIDE) and not os.path.exists(TOOL):
        print("note  a shell folder on its own, and nyxus-clean-mode is not installed here: this part is left out")
        return
    ok(os.path.isfile(TOOL) and os.access(TOOL, os.X_OK), "bin/nyxus-clean-mode is there and can be run", TOOL)
    if not os.access(TOOL, os.X_OK):
        return
    base = tempfile.mkdtemp(prefix="w2")
    TMP = base
    if len(base) > 60:                        # two folders, "/r/hypr/s1/.socket.sock", and 107 letters at most
        TMP = tempfile.mkdtemp(prefix="w2", dir="/tmp")
    cases = [(case_dry_run,), (case_minute, False, "quickshell"), (case_minute, True, "mako"), (case_lengths,), *((case_signal, s) for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP, signal.SIGQUIT)),
             (case_too_soon,), (case_killed,), (case_half_written,), (case_both_killed, "the systemd timer"), (case_both_killed, "--restore"), (case_watchdog,), *((case_error, w) for w in ERRORS),
             *((case_unsafe, w) for w in UNSAFE), (case_restore,), (case_left_over,), (case_turns,), (case_refused,), (case_logged_out,), (case_hyprctl,), (case_toasts, "from the start"),
             (case_toasts, "in the middle"), (case_no_timer, "missing"), (case_no_timer, "broken"), (case_closed_terminal,), (case_names,)] + ([(case_full,)] if "--full" in sys.argv else [])
    with concurrent.futures.ThreadPoolExecutor(14) as pool:
        for case, job in [(c, pool.submit(lambda c=c: list(c[0](*c[1:])))) for c in cases]:
            try:
                for cond, what, *extra in job.result(timeout=170):
                    ok(cond, what, *extra)
            except Exception as e:
                ok(False, "%s%s could not be run to its end" % (case[0].__name__, case[1:]), "%s: %s" % (type(e).__name__, e))
    rest = with_home(TMP)                     # only after a case broke off: a watchdog would go on trying for ten minutes
    for pid in rest:
        os.kill(pid, signal.SIGKILL)
    ok(not rest, "nothing of this is left running", rest)
    for d in {base, TMP}:
        shutil.rmtree(d, ignore_errors=True)


# ══ 2. the QML files ═════════════════════════════════════════════════════════════════════════════════════════════
LEX = re.compile(r'''(//[^\n]*|/\*.*?\*/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)|((?:[(,=:\[!&|?{};+\-*%<>~^]|\breturn)\s*)(/(?![/*])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])+/)''', re.S)
PROP = re.compile(r"\b(?:default\s+|required\s+|readonly\s+)*property\s+(?:alias|[A-Za-z_][\w.]*(?:<[^>]*>)?)\s+([A-Za-z_]\w*)")


def blank(src):
    """The source with comments, strings and regular expressions blanked: same length, same lines."""
    gone = lambda s: re.sub(r"[^\n]", " ", s)
    return LEX.sub(lambda m: gone(m[1]) if m[1] else m[2][0] + gone(m[2][1:-1]) + m[2][0] if m[2] else m[3] + gone(m[4]), src)


def close(code, i):
    """Where the bracket opened at `i` is closed."""
    depth = 0
    for k in range(i, len(code)):
        depth += {"{": 1, "}": -1}.get(code[k], 0)
        if depth == 0:
            return k + 1
    raise SystemExit("FAIL  a block never closes")


FINAL = set("parent x y z width height opacity visible childrenRect anchors left right horizontalCenter top bottom verticalCenter baseline focus activeFocus "
            "activeFocusOnTab transform layer".split())      # QQuickItem's, from Qt's own plugins.qmltypes (isFinal)


def final_names(src):
    """Properties an item declares under a name Qt will not have overridden. A window or a Scope is no item: its own are let be."""
    code, out = blank(src), []
    head = re.search(r"^(\w+)\s*\{", code, re.M)
    own = head and head[1] in ("AppWindow", "Scope", "QtObject")
    for m in PROP.finditer(code):
        if m[1] in FINAL and not (own and code.count("{", 0, m.start()) - code.count("}", 0, m.start()) == 1):
            out.append("line %d: %s" % (code.count("\n", 0, m.start()) + 1, m[1]))
    return out


def tokens():
    theme = read("Theme.qml")
    return set(PROP.findall(blank(theme))) | set(re.findall(r"\b(?:function|signal)\s+(\w+)", theme))


def unknown_tokens(code, known):
    return sorted({t for t in re.findall(r"(?<![\w.])Theme\.(\w+)", code) if t not in known and not t.endswith("Changed")})


def hard_times(code):
    return [ln.strip() for ln in code.split("\n") if re.search(r"\bduration\s*:\s*\d", ln)]


def lost_masks(code):
    """Effects whose mask can be missed for good. MultiEffect looks its mask up once and keeps the answer; an item with a layer is a
    texture only when it is complete, and in a page that is built in slices a frame may come first. A ShaderEffectSource always is."""
    sound = set(re.findall(r"\bShaderEffectSource\s*\{\s*id\s*:\s*(\w+)", code))
    return [m for m in re.findall(r"\bmaskSource\s*:\s*([\w.]+)", code) if m not in sound]


# what the linter may say about these files: habits of the whole tree, counted by scripts/lint_gates.py. Anything else is a fault.
TOLERATED = {"block-scope-var-declaration", "unqualified", "id-shadows-member", "comma"}
KNOWN = [("Store.qml", "missing-property", "createObject")]


def lint(files, folder):
    tool = next((c for c in ("/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint", shutil.which("qmllint6"), shutil.which("qmllint")) if c and os.path.exists(c)), None)
    if not tool:
        return None
    r = subprocess.run([tool, "-I", ROOT, "--json", "-", *files], cwd=folder, capture_output=True, text=True, timeout=170)
    out = {}
    for f in json.loads(r.stdout)["files"]:
        name = os.path.relpath(os.path.join(folder, f["filename"]), folder)
        out[name] = ["line %s: %s [%s]" % (w.get("line"), w["message"].split("\n")[0], w.get("id")) for w in f["warnings"]
                     if w["type"] != "info" and w.get("id") not in TOLERATED and not any(name == n and w.get("id") == i and t in w["message"] for n, i, t in KNOWN)]
    return out


def part_qml():
    print("== 2. the QML files are whole")
    known = tokens()
    good = 'import QtQuick\nItem { id: a; property int x2: 1\n  function f(s) { return s.replace(/[{"]/g, "}"); } // {\n}\n'
    ok(blank(good).count("{") == blank(good).count("}") == 2 and len(blank(good)) == len(good), "self-check: brackets in words are not brackets", blank(good))
    ok(final_names("Item { Item { property var top: 1 } }") == ["line 1: top"] and final_names("AppWindow { property var focus: 1 }") == [], "self-check: a FINAL name is seen")
    ok(unknown_tokens("color: Theme.noSuchToken", known) == ["noSuchToken"], "self-check: an unknown Theme token is seen")
    ok(len(hard_times("NumberAnimation { duration: 120 }")) == 1, "self-check: a hard-coded time is seen")
    ok(lost_masks("Item { id: m; layer.enabled: true } MultiEffect { maskSource: m }") == ["m"] and not lost_masks("ShaderEffectSource { id: t; sourceItem: m } MultiEffect { maskSource: t }"), "self-check: a mask that can be missed is seen")
    with tempfile.TemporaryDirectory() as d:
        for name, text in (("Whole.qml", good), ("Open.qml", good.rstrip()[:-1]), ("Twice.qml", good.replace("x2: 1", "x2: 1; property int x2: 2")), ("Alien.qml", good.replace("Item {", "Itme {"))):
            with open(os.path.join(d, name), "w", encoding="utf-8") as f:
                f.write(text)
        seen = lint(["Whole.qml", "Open.qml", "Twice.qml", "Alien.qml"], d)
    if seen is None:
        print("note  qmllint is not installed here: syntax is only checked by its brackets")
    else:
        ok([bool(seen[n]) for n in ("Whole.qml", "Open.qml", "Twice.qml", "Alien.qml")] == [False, True, True, True], "self-check: qmllint sees a missing bracket, a property declared twice and an unknown type", seen)
        rows = lint(QML, ROOT)
    for f in QML:
        src = read(f)
        code = blank(src)
        ok(all(code.count(a) == code.count(b) for a, b in ("{}", "()", "[]")), f + ": brackets close")
        if seen is not None:
            ok(rows.get(f) == [], f + ": qmllint finds no fault", rows.get(f))
        ok(not unknown_tokens(code, known), f + ": every Theme token exists", unknown_tokens(code, known))
        ok(not final_names(src), f + ": no property is named like a FINAL one", final_names(src))
        ok(not lost_masks(code), f + ": no picture hangs on a mask that can be missed", lost_masks(code))
        ok(not hard_times(code), f + ": every animation takes its time from the Theme (so Reduce motion works)", hard_times(code))


# ══ 3. what the figures say ══════════════════════════════════════════════════════════════════════════════════════
def fn(src, name):
    """One function out of a QML file, by its brackets."""
    code = blank(src)
    m = re.search(r"\bfunction\s+%s\s*\(" % name, code)
    if not m:
        raise SystemExit("FAIL  no function " + name)
    return src[m.start():close(code, code.index("{", m.start()))]


def value(src, name):
    """A property whose value is a block of script, as a function without arguments."""
    code = blank(src)
    m = re.search(r"\bproperty\s+\w+\s+%s\s*:\s*\{" % name, code)
    if not m:
        raise SystemExit("FAIL  no block for " + name)
    return "function () " + src[m.end() - 1:close(code, m.end() - 1)]


CASES = r"""
let bad = 0;
function eq(got, want, what) {
    const g = JSON.stringify(got), w = JSON.stringify(want);
    if (g !== w) bad++;
    console.log((g === w ? "ok    " : "FAIL  ") + what + (g === w ? "" : ": got " + g + ", want " + w));
}
const S = 1000, M = 60 * S, H = 60 * M, D = 24 * H;

// ── Clock ──
eq([6 * H + 14 * M, 3 * H, 14 * M, 2 * D + 5 * H, 7 * D].map(clock.shortDur), ["6h 14m", "3h", "14m", "2d 5h", "7d"], "clock: how long until the next alarm");
eq([0, 1, 1000, 59 * S, M - 1, M].map(clock.shortDur), ["0s", "1s", "1s", "59s", "59s", "1m"], "clock: the last minute in seconds, and never \"60s\"");
eq([H - 1, H, D - 1, D].map(clock.shortDur), ["1h", "1h", "1d", "1d"], "clock: never \"60m\" or \"24h\"");
eq([M, 59 * S, 30 * S, S, 0, 90 * S].map(clock.secondOf), [0, 1, 30, 59, 0, 30], "clock: a countdown's hand runs clockwise and stands at twelve on 00");
eq(Array.from({ length: 121 }, (_, i) => clock.secondOf(120 * S - i * S)).every((s, i) => s === i % 60), true, "clock: one tick for every second of it");

// ── the second hand ──
function face(sweep, still) {
    const d = { sweep, second: -1, _glide: 0, visible: true, flown: 0 };
    Object.defineProperty(d, "_glides", { get: () => d.sweep && d.second >= 0 && !still });
    d.to = s => { d.second = s; follow(d); return d._glide; };
    return d;
}
function follow(d) { dial = d; flyBack = { restart() { d.flown++; }, stop() {} }; _follow(); }
var dial, flyBack;
let f = face(true, false);
eq([f.to(0), f.to(12.5), f.to(59.9), f.to(0.2)].map(x => Math.round(x)), [0, 75, 359, 1], "clock: a stopwatch's hand glides with every reading, over the top too");
f.to(30); f.to(0);
eq([f.flown, f._glide], [1, 180], "clock: a reset flies it back to twelve");
f = face(true, true); f.to(12.5);
eq(f._glide, 0, "clock: under Reduce motion nothing glides");

// ── Store ──
const T = a => win.trustOf(a).label;
eq([{ source: "pacman", repo: "extra" }, { source: "pacman", repo: "nyxus" }, { source: "flatpak", verified: true }, { source: "flatpak" }, { source: "aur" }, null].map(T),
   ["Official Repo", "Verified", "Verified", "Sandboxed", "Local Signed", ""], "store: who vouches for a package");
eq([{ source: "flatpak", verified: "yes" }, { source: "flatpak", verified: 1 }].map(T), ["Sandboxed", "Sandboxed"], "store: \"Verified\" is only said when it is known");
eq(win.trustIn([{ source: "aur" }, { source: "aur" }, { source: "pacman", repo: "extra" }, null, { source: "aur" }]).map(t => t.id), ["local", "official"], "store: a group names each kind of trust once");
eq([win.trustIn(undefined), win.trustIn([])], [[], []], "store: a group of nothing vouches for nothing");
eq([win.sizeOf([{ dlSize: 300 }, { dlSize: "62" }, {}, { dlSize: null }]), win.sizeOf(undefined)], [362, 0], "store: what there is to download, unknown sizes left out");

// ── System Monitor ──
win.hasNum = v => v !== null && v !== undefined && isFinite(Number(v)) && v !== "";
const band = (c, limit, was) => win.heatBand(c, limit, was === undefined ? 0 : was);
eq([20, 74.9, 75, 84.9, 85, 104].map(c => band(c, 85)), [0, 0, 1, 1, 2, 2], "system monitor: COOL, WARM from 75, HOT at the limit");
eq([64.9, 65, 74.9, 75].map(c => band(c, 75)), [0, 1, 1, 2], "system monitor: a lower limit brings WARM down with it");
eq([[82.1, 2], [82, 2], [72.1, 1], [72, 1], [72.1, 0]].map(([c, was]) => band(c, 85, was)), [2, 1, 1, 0, 0], "system monitor: the word goes back three degrees under the line, so it never flickers");
eq([null, undefined, NaN].map(c => band(c, 85, 2)), [-1, -1, -1], "system monitor: no sensor, no word");
win.histNow = 100000; win.rangeSecs = 60; win.histRev = 1;
win.hist = { t: [10000, 41000, 60000, 80000, 100000], cpu: [99, 20, 40, null, 60], gpu: [null, null, null, null, null], one: [null, null, null, null, 7] };
eq(win.spanOf("cpu"), { peak: 60, avg: 40, n: 3 }, "system monitor: peak and mean of the range on show, a gap left out and not counted as nothing");
eq([win.spanOf("gpu"), win.spanOf("no such")], [null, null], "system monitor: a sleeping GPU has no peak");
eq([win.spanText("cpu", "%", "-"), win.spanText("gpu", "%", "asleep"), win.spanText("one", "%", "gathering")], ["peak 60 · avg 40%", "asleep", "gathering"], "system monitor: the subtitle, and what stands there before there is one");

// ── Screenshot ──
eq([[0, 0, 1], [1920, 1200, 1], [1600, 1000, 1.6]].map(a => root.sizeText(...a)), ["0 × 0", "1920 × 1200", "2560 × 1600"], "screenshot: a size in the picture's own pixels");
eq([["12,30 640x400", 1], ["0,0 640x400", 1.6], ["", 1], [undefined, 1], ["rubbish", 1]].map(a => root.regionSize(...a)), ["640 × 400", "1024 × 640", "", "", ""], "screenshot: the last region, and nothing before there is one");
const desk = (...m) => { Quickshell.screens = m.map(([x, y, width, height, w, h]) => ({ x, y, width, height, devicePixelRatio: 1, w, h })); root.pxPer = pxPer(); return deskSize(); };
eq([desk([0, 0, 1920, 1200, 1920, 1200], [1920, 0, 1920, 1080, 1920, 1080]), desk([0, 0, 1600, 1000, 2560, 1600], [1600, 0, 1920, 1080, 1920, 1080]), desk([0, 0, 1280, 800, 1920, 1200]), desk([0, 0, 1200, 1920, 1920, 1200]), desk()],
   ["3840 × 1200", "5632 × 1728", "1920 × 1200", "1200 × 1920", ""], "screenshot: the whole desk, as grim draws it (two screens, mixed scales, one turned)");
root._pick = "region";
const walk = d => { root.movePick(d); return root._pick; };
eq([walk(1), walk(1), walk(1), walk(-1), walk(-1)], ["window", "fullscreen", "region", "fullscreen", "window"], "screenshot: the arrows go round the three cards");
hub.delay = 0;
const step = (d, round) => { root.stepDelay(d, round); return hub.delay; };
eq([step(1), step(1), step(1), step(1), step(-1), step(1, true), step(1, true)], [3, 5, 10, 10, 5, 10, 0], "screenshot: the delay stops at its ends by arrow and goes round by key");
eq([[500, 90, 6, 12], [900, 300, 6, 12], [900, 300, 6, 2], [320, 60, 6, 12]].map(a => root.stripCols(...a)).every((n, i) => n >= 3 && n <= 8), true, "screenshot: the strip has three to eight captures side by side");
eq([root.stripCols(900, 300, 6, 2) <= root.stripCols(900, 300, 6, 12), root.stripCols(900, 700, 6, 12) <= root.stripCols(900, 300, 6, 12)], [true, true], "screenshot: fewer captures or more room make them bigger, never smaller");
const go = (at, across, n, ...keys) => keys.map(k => at = root.stripStep(at, "Key_" + k, across, n));
eq(go(0, 4, 7, "Down", "Right", "Down", "Up", "Up", "End", "Right", "Home", "Left"), [4, 5, 5, 1, 1, 6, 6, 0, 0], "screenshot: the arrows go among the captures by one and by row, and stop at the ends");
eq([go(3, 4, 7, "Down"), go(1, 3, 8, "Down", "Down")], [[6], [4, 7]], "screenshot: down into a short last row goes to its last one");
eq([[0, "Down", 8, 7], [0, "Up", 8, 7], [2, "A", 4, 7]].map(([at, k, across, n]) => root.stripStep(at, "Key_" + k, across, n)), [-1, -1, -1], "screenshot: with a single row, up and down stay with the timer");
process.exit(bad ? 1 : 0);
"""


def part_figures():
    print("== 3. what the figures say")
    clock, dial, store, mon, shot = (read(f) for f in ("ClockApp.qml", "ClockDial.qml", "Store.qml", "Sysmon.qml", "Screenshot.qml"))
    of = lambda src, names: "{ " + ", ".join(re.sub(r"^function\s+", "", fn(src, n)) for n in names) + " }"
    js = "\n".join([
        "String.prototype.arg = function (v) { const n = Math.min(...(this.match(/%\\d/g) || ['%9']).map(x => +x[1])); return this.replaceAll('%' + n, String(v)); };",
        "const qsTr = s => s, Theme = new Proxy({}, { get: (_, k) => String(k) }), Qt = Theme, Quickshell = {}, Hyprland = { monitorFor: s => ({ width: s.w, height: s.h }) };",
        "const clock = " + of(clock, ["shortDur", "secondOf"]) + ";",
        "const win = Object.assign(" + of(store, ["srcKind", "trustOf", "trustIn", "sizeOf"]) + ", " + of(mon, ["heatBand", "spanOf", "spanText"]) + ");",
        "const hub = { delay: 0, setPref(k, v) { this[k] = v; } };",
        "const root = Object.assign(" + of(shot, ["movePick", "stepDelay", "stripCols", "stripStep", "sizeText", "regionSize"]) + ", { _pick: '',",
        "    modes: %s, delays: %s });\nObject.defineProperty(root, 'pick', { get() { return this._pick; } });" % tuple(re.search(r"property var %s:\s*(\[[^\]]*\])" % n, shot)[1] for n in ("modes", "delays")),
        "const pxPer = " + value(shot, "pxPer") + ", deskSize = " + value(shot, "deskSize") + ";",
        fn(dial, "_follow"),
        CASES])
    node = shutil.which("node")
    if not node:
        ok(False, "node is needed to run the figures")
        return
    r = subprocess.run([node, "-"], input=js, capture_output=True, text=True, timeout=60)
    sys.stdout.write(r.stdout)
    ok(r.returncode == 0, "every figure is right", r.stderr or "see the FAIL lines above")


# ══ 4. the house rules ═══════════════════════════════════════════════════════════════════════════════════════════
def part_rules():
    print("== 4. the pass keeps the house rules")
    src = {f: read(f) for f in QML}
    dial = src["ClockDial.qml"]
    ok(re.search(r"property bool _glides:[^\n]*!Theme\.stillMotion", dial) and re.search(r"model: Theme\.stillMotion \? 1", dial) and re.search(r"!Theme\.stillMotion[^\n]*beat\.restart\(\)", dial),
       "the second hand neither glides, trails nor beats under Reduce motion")
    for f, words in {"ClockApp.qml": ["Next alarm in %1"], "Sysmon.qml": ["COOL", "WARM", "HOT", "peak %1", "avg %1"], "Store.qml": ["Official Repo", "Verified", "Local Signed"],
                     "Screenshot.qml": ["Region", "Window", "Full Screen", "Delay Timer"]}.items():
        ok(all('qsTr("%s")' % w in src[f] for w in words), "%s says %s, and can be translated" % (f, ", ".join(words)), [w for w in words if 'qsTr("%s")' % w not in src[f]])
    ok(re.search(r'component CaptureDeck: Item \{\s*id: face\s*enabled: hub\.askTrash === ""', src["Screenshot.qml"]), "the captures take no click through the question that lies over them")
    ok(not [f for f in QML if re.search(r"^[^/\n]*(#[0-9a-fA-F]{6}\b)", src[f], re.M) and f in ("ClockDial.qml", "Screenshot.qml")], "no colour of their own: the Theme gives them all")
    # No private word stands in this file, not even in pieces: it is public too. The account's name is asked of the machine, every
    # other word comes from NYX_PERSONAL_WORDS (one regex), as in scripts/check-personal.py.
    me, more = pwd.getpwuid(os.getuid()).pw_name, os.environ.get("NYX_PERSONAL_WORDS")
    words = [re.escape(me)] if len(me) >= 5 and me not in ("nyxus", "builder", "runner", "admin") else []
    words += [more] if more else []

    def personal(text, words):
        return sorted({m[0] for m in re.finditer("|".join([r"/home/(?!me\b|user\b)\w+", r"\b\d+\.\d+\.\d+\.\d+\b", *words]), text, re.I)})
    ok(personal("by Zaphodia, in /home/" "zaphodia", ["zaphodia"]) == ["/home/" "zaphodia", "Zaphodia"] and not personal("Path.home() / 0.57.2", ["zaphodia"]), "self-check: a private word is seen")
    if not more:
        print("note  NYX_PERSONAL_WORDS is not set: only the account's name, home folders and network addresses are looked for")
    files = {f: os.path.join(ROOT, f) for f in QML}
    files.update({"bin/nyxus-clean-mode": TOOL, "this test": os.path.abspath(__file__)} if os.path.exists(TOOL) else {"this test": os.path.abspath(__file__)})
    for f, path in files.items():
        with open(path, encoding="utf-8") as fh:
            seen = personal(fh.read(), words)
        ok(not seen, f + ": nothing personal", seen)


def part_regress():
    print("== 5. the existing Store tests")
    listed = re.findall(r"^'(test_store[^|']*)\|", read("scripts/run-tests.sh"), re.M)
    there = [f for f in os.listdir(os.path.join(ROOT, "tests")) if f.startswith("test_store")]
    ok(listed and sorted(listed) == sorted(there), "every one of them is in the runner's manifest", set(there) ^ set(listed))
    r = subprocess.run(["bash", os.path.join(ROOT, "scripts/run-tests.sh"), "--only", ",".join(listed), ROOT], capture_output=True, text=True, timeout=1500)
    ran = re.search(r"pass (\d+), fail (\d+)", r.stdout)
    ok(bool(ran) and (int(ran[1]), int(ran[2])) == (len(listed), 0), "all %d pass: %s" % (len(listed), ", ".join(sorted(listed))), (r.stdout + r.stderr)[-900:])


if __name__ == "__main__":
    part_clean_mode()
    part_qml()
    part_figures()
    part_rules()
    if "--regress" in sys.argv:
        part_regress()
    print("test_wave2_apps_cleanmode: " + ("%d FAILED" % fails if fails else "PASS"))
    sys.exit(1 if fails else 0)
