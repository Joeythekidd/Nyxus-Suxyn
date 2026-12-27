#!/usr/bin/env python3
"""take-pictures.py: take the pictures and clips of docs/PICTURES.md from a given tree.

    python3 docs/dev/take-pictures.py --tree TREE --out DIR [--hyprland DIR] [--only NAME,NAME] [--list] [--keep]

A sealed session is built for each file: a root of its own (only /usr, /etc and the graphics devices of the
computer are let in, read only), the home of an invented person, no network, its own runtime
folder, and a stand-in for every tool that could reach the real machine. Inside it a real Hyprland runs
(nested in a headless cage, in bwrap) with the tree's own desktop, and the steps of each picture are sent to
the desktop the way a key or a click would be. Nothing of the computer it runs on is in a picture: not its
user, its files, its name, its drives, its places or its screen.

Every session is the same invented computer at the same time of day: the clock starts at DAY, the drive, the
memory, the sensors and the battery are the ones below, the notes, songs, pictures and dates are invented, and
its Wi-Fi is a link made for the session with test data going over it. What the desktop shows of that, it
measured or read itself.

TREE is a checkout of the repository (the pictures are of THAT tree). DIR gets one file per row, named as in
docs/PICTURES.md. --hyprland names the folder that holds bin/Hyprland when it is not /usr. One session at a
time, at low priority; nothing is left running.

Needs: bwrap, cage, Hyprland, qs (quickshell), grim, wf-recorder, ffmpeg, cc, ip, unshare, python3 with Pillow.
`--list` prints the rows it takes, and the rows of PICTURES.md it does not take (so nobody thinks those are
fresh): the sign-in and lock screens, the boot loop (draw-boot-clip.py), the shaders' own stills and the bar with music need the
finished image or a sound server, and stay as they are until somebody takes them there.
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent.parent
W, H = 1920, 1200                       # the screen of the session
MID = "320,200 1280x800"                # the middle of it
BAR = "0,1108 1920x92"                  # the bar
DAY, ZONE = "2026-12-26 10:05", "America/New_York"      # when every session starts: the clocks and dates of all pictures agree
GB = 1024 ** 3
DISK = {"model": "Demo SSD 1 TB", "size": 1000204886016, "part": 999130399744, "used": 236 * 10 ** 9, "boot": 1072693248, "boot_used": 94371840}
RAM_KB, RAM_BASE_KB = 32 * 1024 * 1024, 7_800_000       # 32 GB; what the session's own programs hold comes on top of the base

# the session's clock: the computer's own, moved to DAY (preloaded into the desktop and everything it starts)
CLOCK = r"""
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>
static long off; static int (*real_)(clockid_t, struct timespec *);
__attribute__((constructor)) static void go(void) { const char *s = getenv("PICTURE_CLOCK"); off = s ? atol(s) : 0; real_ = dlsym(RTLD_NEXT, "clock_gettime"); }
int clock_gettime(clockid_t c, struct timespec *t) {
    if (!real_) go();
    int r = real_(c, t); if (!r && (c == CLOCK_REALTIME || c == CLOCK_REALTIME_COARSE)) t->tv_sec += off; return r; }
int gettimeofday(struct timeval *v, void *z) { struct timespec t; (void)z; clock_gettime(CLOCK_REALTIME, &t); v->tv_sec = t.tv_sec; v->tv_usec = t.tv_nsec / 1000; return 0; }
time_t time(time_t *p) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); if (p) *p = t.tv_sec; return t.tv_sec; }
int timespec_get(struct timespec *t, int base) { return base == TIME_UTC && !clock_gettime(CLOCK_REALTIME, t) ? base : 0; }
"""

# what is round the session: its network (this runs inside `unshare -n`), and the readings of its sensors, memory and load. The link is
# real to the kernel (a tunnel device named wlan0) and so are the bytes on it: test data in both directions, a few MB a second.
ROOM = r'''import fcntl, glob, math, os, random, socket, struct, subprocess, sys, threading, time
n = sys.argv[1]
tun = os.open("/dev/net/tun", os.O_RDWR); fcntl.ioctl(tun, 0x400454ca, struct.pack("16sH", b"wlan0", 0x1001))
subprocess.run("ip link set lo up; ip addr add 192.168.1.20/24 dev wlan0; ip link set wlan0 mtu 9000 up; ip route add default via 192.168.1.1", shell=True, check=True)
box = subprocess.Popen(sys.argv[2:])
def smooth(t, per, seed):                   # a line that wanders between -1 and 1 and never repeats
    def at(i): return random.Random(i * 7919 + seed).uniform(-1, 1)
    i, f = int(t // per), t % per / per; f = f * f * (3 - 2 * f); return at(i) * (1 - f) + at(i + 1) * f
def rate(t, base, amp, seed): return max(.02, base + amp * (.7 * smooth(t, 5, seed) + .5 * smooth(t, 1.7, seed + 1)))
quiet = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); quiet.bind(("192.168.1.20", 40000))
def down():
    data = os.urandom(8000)
    udp = struct.pack("!HHHH", 443, 40000, 8 + len(data), 0) + data
    head = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(udp), 0, 0, 64, 17, 0, socket.inet_aton("192.168.1.1"), socket.inet_aton("192.168.1.20"))
    s = sum(struct.unpack("!10H", head)); s = (s >> 16) + (s & 0xffff); s = ~(s + (s >> 16)) & 0xffff
    pkt = head[:10] + struct.pack("!H", s) + head[12:] + udp
    while True: os.write(tun, pkt); time.sleep(len(pkt) / 1e6 / rate(time.time(), 3.1, 2.6, 11))
def up():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); data = os.urandom(4000)
    while True: s.sendto(data, ("192.168.1.1", 9)); time.sleep(len(data) / 1e6 / rate(time.time(), .55, .4, 23))
def sink():
    while True: os.read(tun, 65536)
for f in (down, up, sink): threading.Thread(target=f, daemon=True).start()
door = socket.socket(); door.bind(("192.168.1.20", 8443)); door.listen(8); open_ = []
for i in range(6): c = socket.create_connection(("192.168.1.20", 8443)); open_ += [c, door.accept()[0]]
def put(path, text):                        # the same file stays: it is bound into the session
    with open(path, "r+") as f: f.write(text); f.truncate()
HZ, CPUS = os.sysconf("SC_CLK_TCK"), 16
begun = int(9900 * HZ); count = [[int(begun * .055) + 37 * c, int(begun * .017) + 11 * c, 0] for c in range(CPUS)]; seen, first = {}, True      # user, system, and how much of the second is used, of every thread of the processor
def session():                              # the programs of the session: what the box started, in rooms of their own
    up = {}
    for d in glob.glob("/proc/[0-9]*"):
        try: up[int(d[6:])] = int(open(d + "/stat").read().rsplit(")", 1)[1].split()[1])
        except (OSError, IndexError): continue
    mine = {box.pid}; more = True
    while more: more = {p for p, a in up.items() if a in mine} - mine; mine |= more
    for p in mine:
        try:
            if os.readlink("/proc/%d/ns/pid" % p) != me: yield "/proc/%d" % p
        except OSError: continue
def counters(secs):                         # /proc/stat of the demo computer: each thread's time on the processor it last ran on, and never more than there is
    global first
    room = max(1, int(secs * HZ)); spent = [[0, 0] for _ in range(CPUS)]; now = {}
    for d in session():
        for f in glob.glob(d + "/task/*/stat"):
            try: v = open(f).read().rsplit(")", 1)[1].split()
            except (OSError, IndexError): continue
            u, s, c = int(v[11]), int(v[12]), int(v[36]) % CPUS; now[f] = (u, s); a, b = seen.get(f, (u, s) if first else (0, 0)); spent[c][0] += u - a; spent[c][1] += s - b
    seen.clear(); seen.update(now); first = False
    over = [0, 0]
    for c in range(CPUS):
        for i in (0, 1):
            cut = max(0, sum(spent[c]) - room); cut = min(cut, spent[c][i]); spent[c][i] -= cut; over[i] += cut
    for c in sorted(range(CPUS), key=lambda c: sum(spent[c])):
        for i in (0, 1): add = min(over[i], room - sum(spent[c])); spent[c][i] += add; over[i] -= add
    for c in range(CPUS): count[c][0] += spent[c][0]; count[c][1] += spent[c][1]; count[c][2] += room - sum(spent[c])
    return sum(map(sum, spent)) / (room * CPUS)
def write_stat(running):
    rows = [(a, b, int(begun * .928) + i) for a, b, i in count]; rest = [x for x in open("/proc/stat") if x.split()[0] in ("intr", "ctxt", "processes", "softirq")]
    line = lambda name, r: "%s %d 0 %d %d 0 0 0 0 0 0\n" % (name, r[0], r[1], r[2])
    boot = int([x for x in open("/proc/stat") if x.startswith("btime")][0].split()[1]) + int(open(n + "/offset").read())
    put(n + "/stat", line("cpu ", [sum(c) for c in zip(*rows)]) + "".join(line("cpu%d" % i, r) for i, r in enumerate(rows)) + "".join(rest) + "btime %d\nprocs_running %d\nprocs_blocked 0\n" % (boot, max(1, running)))
me, then, load, heat, k, run = os.readlink("/proc/self/ns/pid"), time.monotonic(), None, 52.0, 0, 1
ram, base = map(int, open(n + "/ram").read().split())
while box.poll() is None:
    t = time.monotonic(); busy = counters(t - then); then = t; write_stat(run); t = time.time()
    heat += (46 + 24 * busy + 1.5 * smooth(t, 9, 3) - heat) * .12
    chip = n + "/hwmon/"
    for f, v in (("hwmon0/temp1_input", heat), ("hwmon1/temp1_input", 47 + 2.5 * smooth(t, 21, 5)), ("hwmon2/temp1_input", 37 + 1.2 * smooth(t, 40, 6)), ("hwmon3/temp1_input", 41 + .6 * smooth(t, 60, 7)), ("hwmon4/temp1_input", 44 + 1.1 * smooth(t, 30, 8))):
        put(chip + f, "%d\n" % (v * 1000))
    for f, v in (("hwmon5/fan1_input", 1320 + 16 * (heat - 46) + 40 * smooth(t, 8, 9)), ("hwmon5/fan2_input", 1240 + 60 * smooth(t, 11, 10))): put(chip + f, "%d\n" % v)
    if k % 5 == 0:                          # the session's own programs: how many run, how many threads, what they hold
        run = threads = rss = procs = 0
        for d in session():
            try:
                for s in glob.glob(d + "/task/*/stat"): threads += 1; run += open(s).read().rsplit(")", 1)[1].split()[0] in "RD"
                rss += int(open(d + "/statm").read().split()[1]) * 4; procs += 1
            except (OSError, IndexError): continue
        load = [run * 1.0] * 3 if load is None else [a * math.exp(-5 / m) + run * (1 - math.exp(-5 / m)) for a, m in zip(load, (60, 300, 900))]
        put(n + "/loadavg", "%.2f %.2f %.2f %d/%d %d\n" % (*load, max(1, run), max(1, threads), 4000 + procs))
        used = base + rss; cached = int(ram * .19)
        put(n + "/meminfo", "".join("%-16s%8d kB\n" % (a + ":", b) for a, b in (("MemTotal", ram), ("MemFree", ram - used - cached), ("MemAvailable", ram - used), ("Buffers", 204800), ("Cached", cached - 204800),
            ("SwapCached", 0), ("Shmem", 312000), ("SReclaimable", 256000), ("SwapTotal", 8388604), ("SwapFree", 8388604))))
    k += 1; time.sleep(max(.05, 1 - (time.monotonic() - then)))
'''

# ── a Wayland connection passed through: cage offers xdg_wm_base v5, Hyprland asks for v6 ──
RELAY = r'''import os, socket, struct, sys, threading
real, listen = sys.argv[1:3]
OLD = struct.pack("<I", 12) + b"xdg_wm_base\0" + struct.pack("<I", 6)
NEW = OLD[:-4] + struct.pack("<I", 5)
def pump(a, b, fix):
    while True:
        try:
            data, fds, _, _ = socket.recv_fds(a, 65536, 28)
            if not data:
                break
            data = data.replace(OLD, NEW) if fix else data
            n = socket.send_fds(b, [data], fds) if fds else b.send(data)
            b.sendall(data[n:])
        except OSError:
            break
        for f in fds:
            os.close(f)
    for s in (a, b):
        try: s.shutdown(socket.SHUT_RDWR)
        except OSError: pass
srv = socket.socket(socket.AF_UNIX); srv.bind(listen); srv.listen(8)
while True:
    c, _ = srv.accept(); p = socket.socket(socket.AF_UNIX); p.connect(real)
    threading.Thread(target=pump, args=(c, p, True), daemon=True).start()
    threading.Thread(target=pump, args=(p, c, False), daemon=True).start()
'''

# a system bus address where somebody listens and nobody answers: pages that only look whether one is there go on
NOBUS = r'''import socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(8)
while True:
    c, _ = s.accept(); c.close()
'''

# ── inside the session: start the desktop, walk the steps, write down what happened ──
INSIDE = r'''#!/usr/bin/python3 -B
import json, os, subprocess, time
N = "/mnt/n"
hl = os.environ["HL"]
envh = dict(os.environ, LD_LIBRARY_PATH=hl + "/lib") if hl != "/usr" else None
def hc(*a):
    r = subprocess.run([hl + "/bin/hyprctl", *a], capture_output=True, text=True, timeout=15, env=envh); return (r.stdout + r.stderr).strip()
QS = ["qs", "-p", N + "/tree/quickshell"]
def ipc(*a):
    try: r = subprocess.run(QS + ["ipc", "call", *a], capture_output=True, text=True, timeout=20); return (r.stdout + r.stderr).strip()
    except subprocess.TimeoutExpired: return "no answer"
plan = json.load(open(N + "/plan.json"))
log = {"steps": []}
W, H = plan["size"]
# the demo user's home, on the session's own drive: what a new account finds in its first hour (the tree's own script
# puts it there: the Welcome note, the wallpapers as an album, the guide for Reader), then the invented files
log["seed"] = subprocess.run(["python3", N + "/tree/quickshell/firstrun-io.py", "seed"], capture_output=True, text=True).stdout.strip()[:300]
subprocess.run(["cp", "-a", N + "/h/.", "/home/robin/"])
shift = int(os.environ["PICTURE_CLOCK"])        # what the first start put there is two weeks old
for d, _, files in os.walk("/home/robin"):
    for f in files:
        p = os.path.join(d, f); s = os.lstat(p)
        if s.st_mtime > time.time() + shift - 1: os.utime(p, (s.st_mtime + shift - 14 * 86400,) * 2, follow_symlinks=False)
os.environ["LD_PRELOAD"] = N + "/clock.so"      # from here on: the desktop and all it starts
hc("output", "create", "headless", "PIC")
time.sleep(0.4)
for m in json.loads(hc("-j", "monitors")):
    hc("keyword", "monitor", m["name"] + ("," + str(W) + "x" + str(H) + "@60,0x0,1" if m["name"] == "PIC" else ",disable"))
time.sleep(0.6)
log["monitors"] = [[m["name"], m["width"], m["height"]] for m in json.loads(hc("-j", "monitors"))]
hc("keyword", "cursor:invisible", "true")
for st in plan["steps"]:                    # settings a row asks for, written before the desktop starts
    if st[0] == "prefs":
        f = "/home/robin/.config/nyxus/settings.json"; d = json.load(open(f)); d.update(st[1]); json.dump(d, open(f, "w"))
if any(st[0] == "sound" for st in plan["steps"]):      # a row with music: the session's own message bus and sound server, with one output that leads nowhere
    R = os.environ["XDG_RUNTIME_DIR"]
    subprocess.run(["dbus-daemon", "--session", "--address=unix:path=" + R + "/bus", "--fork", "--nopidfile"])
    os.environ["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + R + "/bus"
    for prog in ("pipewire", "wireplumber", "pipewire-pulse"):
        subprocess.Popen([prog], stdout=open(N + "/sound.log", "a"), stderr=subprocess.STDOUT); time.sleep(1)
    r = subprocess.run(["pw-cli", "create-node", "adapter", '{ factory.name=support.null-audio-sink node.name=demo-out node.description="Demo Output" '
                        'media.class=Audio/Sink object.linger=true audio.position=[FL FR] }'], capture_output=True, text=True)
    log["sound"] = (r.stdout + r.stderr).strip()[:200]
    time.sleep(1)
qs = subprocess.Popen(QS, stdout=open(N + "/qs.log", "a"), stderr=subprocess.STDOUT)
for _ in range(150):
    if "pong" in ipc("nyxus", "ping"): break
    time.sleep(0.2)
if plan.get("show"):
    log["ipc"] = subprocess.run(QS + ["ipc", "show"], capture_output=True, text=True, timeout=20).stdout
hc("dismissnotify")                         # Hyprland's own notes about how it was started are not part of the desktop
rec = None
# a pointer of the session's own (zwlr_virtual_pointer_v1), moved the way a hand moves a mouse; standard library only
import socket, struct
class Wl:
    def __init__(self):
        path = os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ.get("WAYLAND_DISPLAY", "wayland-0"))
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); self.s.connect(path); self.buf = b""; self.next = 2; self.globals = {}
    def new(self): i = self.next; self.next += 1; return i
    def send(self, obj, op, payload=b""): self.s.sendall(struct.pack("<IHH", obj, op, 8 + len(payload)) + payload)
    @staticmethod
    def string(t): b = t.encode() + b"\0"; return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)
    def events(self, until_obj, until_op=0):
        while True:
            while len(self.buf) >= 8:
                obj, op, size = struct.unpack("<IHH", self.buf[:8])
                if len(self.buf) < size: break
                body, self.buf = self.buf[8:size], self.buf[size:]
                if obj == self.registry and op == 0:
                    name, ln = struct.unpack("<II", body[:8]); iface = body[8:8 + ln - 1].decode(); ver = struct.unpack("<I", body[8 + ln + (-ln % 4):][:4])[0]
                    self.globals[iface] = (name, ver)
                if obj == 1 and op == 0: raise SystemExit("wayland error: %r" % body)
                if obj == until_obj and op == until_op: return
            d = self.s.recv(65536)
            if not d: raise SystemExit("compositor closed the connection")
            self.buf += d
    def roundtrip(self): cb = self.new(); self.send(1, 0, struct.pack("<I", cb)); self.events(cb)
    def start(self):
        self.registry = self.new(); self.send(1, 1, struct.pack("<I", self.registry)); self.roundtrip()
        if "zwlr_virtual_pointer_manager_v1" not in self.globals: return False
        name, ver = self.globals["zwlr_virtual_pointer_manager_v1"]; mgr = self.new()
        self.send(self.registry, 0, struct.pack("<I", name) + self.string("zwlr_virtual_pointer_manager_v1") + struct.pack("<II", 1, mgr))
        self.ptr = self.new(); self.send(mgr, 0, struct.pack("<II", 0, self.ptr)); self.roundtrip(); return True
    @staticmethod
    def ms(): return int(time.monotonic() * 1000) & 0xffffffff
    def move(self, x, y, w=1920, h=1200):
        self.send(self.ptr, 1, struct.pack("<IIIII", self.ms(), int(x), int(y), w, h)); self.send(self.ptr, 4); self.roundtrip()
    def button(self, down):
        self.send(self.ptr, 2, struct.pack("<III", self.ms(), 0x110, 1 if down else 0)); self.send(self.ptr, 4); self.roundtrip()
    def click(self):
        for down in (1, 0):
            self.send(self.ptr, 2, struct.pack("<III", self.ms(), 0x110, down)); self.send(self.ptr, 4); self.roundtrip(); time.sleep(0.06)
hand = Wl()
log["hand"] = hand.start()
at = [W // 2, H // 3]
def glide(x1, y1, secs):                    # by the clock, not by a count of steps: on a busy computer a clip keeps its length
    x0, y0 = at; secs = max(0.02, float(secs)); t0 = time.monotonic()
    while True:
        k = min(1.0, (time.monotonic() - t0) / secs); e = k * k * (3 - 2 * k)
        hand.move(x0 + (x1 - x0) * e, y0 + (y1 - y0) * e, W, H)
        if k >= 1.0: break
        time.sleep(0.01)
    at[0], at[1] = x1, y1
def windows():
    return [c for c in json.loads(hc("-j", "clients")) if c.get("mapped", True)]
def box(c):
    return "%d,%d %dx%d" % (c["at"][0], c["at"][1], c["size"][0], c["size"][1])
def front():
    w = windows(); return w[-1] if w else None
want = None
def sized(w, h):
    """The newest window, w x h in the middle of the screen. An app that is still loading may go back to a size of its own: it is
    asked again until the window has kept this one for two seconds."""
    c = front()
    if not c: return "no window"
    a = "address:" + c["address"]; at = [(W - w) // 2, (H - h) // 2]
    hc("dispatch", "focuswindow", a); hc("dispatch", "setfloating", a)
    end = time.monotonic() + 20; since = None
    while time.monotonic() < end:
        now = [c2 for c2 in windows() if c2["address"] == c["address"]]
        if now and list(now[0]["size"]) == [w, h] and list(now[0]["at"]) == at:
            since = since or time.monotonic()
            if time.monotonic() - since > 2: return "ok"
        else:
            since = None
            hc("dispatch", "resizewindowpixel", "exact %d %d,%s" % (w, h, a)); hc("dispatch", "movewindowpixel", "exact %d %d,%s" % (at[0], at[1], a))
        time.sleep(0.3)
    return "the window did not become %dx%d" % (w, h)
def record(name, geom):
    return subprocess.Popen(["wf-recorder", "-y", "-r", "30", "-c", "libx264", "-p", "crf=14", "-p", "preset=ultrafast"]
                            + (["-g", geom] if geom else ["-o", "PIC"]) + ["-f", N + "/out/" + name + ".raw.mp4"],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for st in plan["steps"]:
    got = ""
    k = st[0]
    try:
        if k == "wait": time.sleep(float(st[1]))
        elif k in ("ipc", "ask"):               # an app that has not loaded yet answers "loading" and does nothing: asked again until it has,
            args = st[1:] if k == "ipc" else st[2:]                 # for 45 seconds, or with "ask" for as many as the row says
            end = time.monotonic() + (45.0 if k == "ipc" else float(st[1]))
            while True:
                got = ipc(*[str(x) for x in args])
                if got.strip() != "loading" or time.monotonic() > end: break
                time.sleep(0.5)
        elif k == "hypr": got = hc(*st[1:])
        elif k == "sh": got = subprocess.run(st[1], shell=True, capture_output=True, text=True, timeout=60).stdout.strip()[-400:]
        elif k == "pointer": got = hc("keyword", "cursor:invisible", "false" if st[1] == "on" else "true")
        elif k == "move": hand.move(st[1], st[2], W, H); at[0], at[1] = st[1], st[2]
        elif k == "glide": glide(st[1], st[2], st[3])       # the pointer travels to x y in so many seconds
        elif k == "click": hand.click()
        elif k == "drag": hand.button(True); time.sleep(0.1); glide(st[1], st[2], st[3]); time.sleep(0.1); hand.button(False)    # held down on the way
        elif k == "clients": got = json.dumps([[c["class"], c["title"], c["at"], c["size"], c["floating"]] for c in windows()])
        elif k == "win":                        # the newest window becomes w x h in the middle of the screen
            got = sized(int(st[1]), int(st[2])); want = (int(st[1]), int(st[2]))
        elif k == "shotwin":                    # only the newest window
            slip = sized(*want) if want and list(front()["size"]) != list(want) else ""     # an app that finished loading since then took its own size back
            if slip: time.sleep(2)
            c = front()
            r = subprocess.run(["grim", "-g", box(c), N + "/out/" + st[1] + ".png"], capture_output=True, text=True, timeout=30)
            got = " ".join((box(c), slip, (r.stdout + r.stderr).strip()))
        elif k == "shot":
            a = ["grim"] + (["-g", st[2]] if len(st) > 2 and st[2] else ["-o", "PIC"]) + [N + "/out/" + st[1] + ".png"]
            r = subprocess.run(a, capture_output=True, text=True, timeout=30); got = (r.stdout + r.stderr).strip()
        elif k == "liveliest":                  # several pictures half a second apart, and the one with the most light in it is kept: the
            from PIL import Image               # spectrum in the bar comes and goes with the tune, and a single picture can fall between two beats
            best = -1
            for i in range(int(st[3])):
                tmp = N + "/out/.try-" + st[1] + ".png"
                r = subprocess.run(["grim"] + (["-g", st[2]] if st[2] else ["-o", "PIC"]) + [tmp], capture_output=True, text=True, timeout=30)
                if r.returncode == 0:
                    lit = sum(Image.open(tmp).convert("L").point(lambda v: 255 if v > 170 else 0).histogram()[255:])
                    if lit > best: best = lit; os.replace(tmp, N + "/out/" + st[1] + ".png")
                time.sleep(0.5)
            got = "most light: %d" % best
        elif k == "rec": rec = record(st[1], st[2] if len(st) > 2 else ""); rec0 = time.monotonic(); got = "%.2f" % (time.time() + shift); time.sleep(0.8)
        elif k == "keep": got = "%.2f %.2f" % (time.monotonic() - rec0, st[1]); time.sleep(st[1] + 0.8)     # these seconds stay in the clip; the recorder starts a little late
        elif k == "recwin": c = front(); rec = record(st[1], box(c)); got = box(c); time.sleep(0.8)
        elif k == "stop" and rec:
            rec.send_signal(2)
            try: rec.wait(10)
            except Exception: rec.kill()
            rec = None
    except Exception as e:
        got = "FAILED " + repr(e)[:200]
    log["steps"].append([st, got[:300]])
    json.dump(log, open(N + "/log.part", "w"))
qs.terminate()
json.dump(log, open(N + "/log.new", "w")); os.rename(N + "/log.new", N + "/log.json")
'''

# tools the desktop may call: in a picture session they answer nothing, or what is written here (all of it invented)
SILENT = ("pkexec sudo run0 systemctl loginctl nmcli bluetoothctl rfkill busctl gsettings notify-send xdg-open wl-copy wl-paste openrgb "
          "lscpu lspci lsusb sensors dmidecode hostnamectl upower "
          "nyxus-bootstrap nyxus-publish-look nyxus-qt-look nyxus-sound nyxus-backup nyxus-undo nyxus-phone-link nyxus-login-bridge "
          "easyeffects hypridle hyprlock snapper curl wget ssh udisksctl lpinfo lpadmin cupsctl ippfind udevadm").split()
PRINTER = "Studio_Printer"
ANSWERS = {
    "lpstat": r'''#!/bin/sh
# an invented printer, idle, with nothing waiting
case "$*" in
  -r) echo "scheduler is running" ;;
  -d) echo "system default destination: %(p)s" ;;
  -e) echo "%(p)s" ;;
  -o*) : ;;
  -v*) echo "device for %(p)s: ipp://studio-printer.invalid/ipp/print" ;;
  -a*) echo "%(p)s accepting requests since Mon 01 Jan 2029 09:00:00" ;;
  "-l -p"*) printf 'printer %(p)s is idle.  enabled since Mon 01 Jan 2029 09:00:00\n\tDescription: Studio Printer\n\tLocation: Study\n' ;;
  -p*) echo "printer %(p)s is idle.  enabled since Mon 01 Jan 2029 09:00:00" ;;
esac
''' % {"p": PRINTER},
    "ipptool": r'''#!/bin/sh
# the invented printer's answer: four inks
cat <<EOF
    Get printer attributes using get-printer-attributes                  [PASS]
        status-code = successful-ok (successful-ok)
        printer-make-and-model (textWithoutLanguage) = Studio Inkjet 7200 series
        printer-state-reasons (1setOf keyword) = none
        marker-change-time (integer) = $(date +%s)
        marker-names (1setOf nameWithoutLanguage) = black ink,cyan ink,magenta ink,yellow ink
        marker-colors (1setOf nameWithoutLanguage) = #000000,#00FFFF,#FF00FF,#FFFF00
        marker-low-levels (1setOf integer) = 10,10,10,10
        marker-high-levels (1setOf integer) = 100,100,100,100
        marker-levels (1setOf integer) = 72,54,38,81
EOF
''',
    # an invented graphics card, a little busy
    "nvidia-smi": "#!/bin/sh\nn=$(( $(date +%s) % 17 )); u=$(( 9 + (n * 7) % 13 ))\necho \"$u, $(( 1180 + n * 6 )), 8192, $(( 44 + n % 3 )), $(( 21 + n % 5 )).4, 115.00, $(( 1050 + n * 15 )), Demo Graphics 8 GB\"\n",
    # some helpers ask for an isolated Python, which would not read DRIVE below: here it is only kept off the script's own folder
    "python3": '#!/bin/sh\nif [ "$1" = -I ]; then shift; exec /usr/bin/python3 -P "$@"; fi\nexec /usr/bin/python3 "$@"\n',
    "df": r'''#!/bin/sh
# the demo computer's drive as df tells it (DRIVE below says the same to Python)
case "$*" in
  "-hP /") printf 'Filesystem Size Used Avail Use%% Mounted on\n/dev/nvme0n1p2 931G 220G 711G 24%% /\n' ;;
  "--output=pcent /") printf 'Use%%\n 24%%\n' ;;
  "-B1 --output=size,used,avail /") printf '1B-blocks Used Avail\nPART USED FREE\n' ;;
  "-P -B1 "*) t=$(/usr/bin/df "$@"); r=$?
     printf '%s\n' "$t" | awk '$NF == "/" { print "/dev/nvme0n1p2 PART USED FREE 24% /"; next } { print }'; exit $r ;;
  *) exec /usr/bin/df "$@" ;;
esac
'''.replace("PART", str(DISK["part"])).replace("USED", str(DISK["used"])).replace("FREE", str(DISK["part"] - DISK["used"])),
    # what could be freed on it, in the words of the tools Storage asks
    "pacman": "#!/bin/sh\nexec /usr/bin/pacman --config /mnt/n/pacman.conf -b /mnt/n/pacman --noconfirm \"$@\"\n",
    "paccache": "#!/bin/sh\ncase \"$*\" in *-dk2*) echo '==> finished dry run: 34 candidates (disk space saved: 1.86 GiB)' ;; *-duk0*) echo '==> finished dry run: 9 candidates (disk space saved: 412.30 MiB)' ;; *) exit 1 ;; esac\n",
    "journalctl": "#!/bin/sh\ncase \"$*\" in *--disk-usage*) echo 'Archived and active journals take up 184.0M in the file system.' ;; *) exit 1 ;; esac\n",
    "flatpak": """#!/bin/sh
case "$1 $2" in
  "uninstall --unused") printf ' 1.  org.freedesktop.Platform.GL.default  24.08  r\\n 2.  org.gnome.Platform                   47     r\\n' ;;
  "remotes "*) case "$*" in *url*) printf 'flathub\\thttps://dl.flathub.org/repo/\\tsystem\\n' ;; *) echo flathub ;; esac ;;
  "remote-ls --updates"|list*|history*) : ;;
  *) exit 1 ;;
esac
""",
    "systemctl": "#!/bin/sh\ncase \"$*\" in *nyxus-autoupdate*) echo LoadState=not-found ;; *) exec /usr/bin/systemctl \"$@\" ;; esac\n",       # no such timer comes with the system
    "checkupdates": "#!/bin/sh\nexit 2\n",       # its answer for "nothing to update"
    "du": "#!/bin/sh\ncase \"$*\" in *' /var/cache/pacman/pkg') printf '4831838208\\t/var/cache/pacman/pkg\\n' ;; *) exec /usr/bin/du \"$@\" ;; esac\n",
    "scanimage": "#!/bin/sh\nprintf 'airscan:e0:Studio Printer\\tStudio\\tInkjet 7200\\teSCL network scanner\\n'\n",
    "lsblk": r'''#!/bin/sh
# an invented computer: one drive inside, and a memory stick with two parts
cat <<'EOF'
{"blockdevices": [
 {"name":"nvme0n1","kname":"nvme0n1","path":"/dev/nvme0n1","type":"disk","size":1000204886016,"rm":false,"hotplug":false,"tran":"nvme","model":"Demo SSD 1 TB","vendor":null,"fstype":null,"label":null,"mountpoint":null,"mountpoints":[null],"children":[
   {"name":"nvme0n1p1","kname":"nvme0n1p1","path":"/dev/nvme0n1p1","type":"part","size":1073741824,"rm":false,"hotplug":false,"fstype":"vfat","label":"EFI","mountpoint":"/boot","mountpoints":["/boot"],"fsused":"94371840","fsavail":"978321408","fssize":"1072693248"},
   {"name":"nvme0n1p2","kname":"nvme0n1p2","path":"/dev/nvme0n1p2","type":"part","size":999130399744,"rm":false,"hotplug":false,"fstype":"btrfs","label":"Nyxus","mountpoint":"/","mountpoints":["/"],"fsused":"236000000000","fsavail":"763130399744","fssize":"999130399744"}]},
 {"name":"sda","kname":"sda","path":"/dev/sda","type":"disk","size":63350767616,"rm":true,"hotplug":true,"tran":"usb","model":"Demo Stick","vendor":"Demo","fstype":null,"label":null,"mountpoint":null,"mountpoints":[null],"children":[
   {"name":"sda1","kname":"sda1","path":"/dev/sda1","type":"part","size":32212254720,"rm":true,"hotplug":true,"fstype":"exfat","label":"PHOTOS","mountpoint":"/run/media/robin/PHOTOS","mountpoints":["/run/media/robin/PHOTOS"],"fsused":"9663676416","fsavail":"22548578304","fssize":"32212254720"},
   {"name":"sda2","kname":"sda2","path":"/dev/sda2","type":"part","size":31137513472,"rm":true,"hotplug":true,"fstype":"ext4","label":"BACKUP","mountpoint":null,"mountpoints":[null]}]}
]}
EOF
''',
}

# the songs of the demo library: album, artist, genre, year, the wallpaper its cover is cut from, and the songs with their lengths
ALBUMS = [("First Light", "Halden Row", "Electronic", 2026, "signature", (("Night Drive", 218), ("Paper Planes Over Water", 251), ("Slow Orbit", 304))),
          ("Low Tide", "Glass Harbour", "Ambient", 2025, "glass-bridge", (("Copper Sky", 242), ("Tide Tables", 197), ("Quiet Machines", 286))),
          ("Far Side", "Vela North", "Electronic", 2026, "twin-moons", (("Perigee", 233), ("Dust and Signal", 265), ("Return Leg", 311))),
          ("Winter Roads", "Marrow and Pine", "Folk", 2024, "pillars", (("Kindling", 188), ("The Long Way Home", 226), ("Snowlight", 203))),
          ("Afterglow", "Copper Hour", "Soul", 2025, "ringed-eclipse", (("Amber", 214), ("Half Past Blue", 239), ("Stay a While", 208))),
          ("Northern Static", "Ada Lune", "Indie", 2026, "supernova-veil", (("Overhead Wires", 176), ("Kitchen Radio", 192), ("Satellite Weather", 221)))]
STAMP = datetime.datetime.fromisoformat(DAY)


def need(*tools):
    gone = [t for t in tools if not shutil.which(t)]
    if gone:
        sys.exit("take-pictures: not installed: " + ", ".join(gone))


def day(offset, clock="09:00"):
    """A moment `offset` days from the pictures' own day, as a number."""
    import zoneinfo
    h, m = map(int, clock.split(":"))
    return (STAMP.replace(hour=h, minute=m, tzinfo=zoneinfo.ZoneInfo(ZONE)) + datetime.timedelta(days=offset)).timestamp()


def demo_clock():
    """How far the clock of a session is from the computer's own, in seconds."""
    return int(day(0, DAY.split()[1]) - time.time())


NOTES = {
    "Trips/Island weekend.txt": (0, "Island weekend\n\nFerry at 10:40 on Sunday, back on Tuesday evening.\nThe cabin has a stove. Bring dry kindling.\n\nPack:\n- telescope and red torch\n- camera, two batteries\n- coffee, oats, apples\n- the good blanket\n\nThe sky should be clear on Monday after ten.\n"),
    "Trips/What to see in March.txt": (-6, "What to see in March\n\nThe lighthouse, early.\nThe old observatory opens on Saturdays.\nAsk Nora about the coast path.\n"),
    "Home/Recipes.txt": (-3, "Recipes\n\nLentil soup: onions, two carrots, red lentils, cumin, lemon at the end.\nFlat bread: 300 g flour, 180 g water, salt, a spoon of oil. Rest for an hour.\n"),
    "Home/Shopping.txt": (-1, "Shopping\n\n- coffee filters\n- lemons\n- lamp for the hall, warm white\n- bread flour\n"),
    "Ideas/A clock made of light.txt": (-9, "A clock made of light\n\nTwelve small lamps behind frosted glass. The hour glows, the minute breathes.\nTry it on paper first.\n"),
    "Ideas/Photo wall.txt": (-13, "Photo wall\n\nNine prints, one frame size, the horizon at the same height in all of them.\n"),
    "Reading list.txt": (-4, "Reading list\n\nThe one about the lighthouse keepers.\nThe history of glass, chapter six onwards.\nThe star atlas Sam lent me.\n"),
}
EVENTS = [      # days from DAY, start, end, title, kind, last day (all day), repeat
    (-25, "10:00", "11:00", "Planning", "Work", None, "weekly"), (-23, "15:30", "16:15", "Dentist", "Health", None, ""), (-21, "17:00", "20:00", "Market", "Personal", None, ""),
    (-18, "", "", "Library", "General", None, ""), (-15, "19:00", "22:00", "Dinner, Nora", "Personal", None, ""), (-12, "14:00", "15:30", "Review", "Work", None, ""),
    (-10, "18:30", "20:30", "Concert", "Personal", None, ""), (-8, "", "", "Sam's birthday", "Birthday", None, ""), (-2, "18:00", "22:00", "Family", "Personal", None, ""),
    (0, "11:30", "12:30", "Coffee, Sam", "Personal", None, ""), (0, "16:00", "17:00", "Packing", "Travel", None, ""), (0, "21:00", "23:00", "Star party", "Personal", None, ""),
    (1, "10:40", "11:55", "Ferry", "Travel", None, ""), (1, "", "", "Island weekend", "Travel", 3, ""), (5, "20:00", "23:59", "Fireworks", "Personal", None, ""), (9, "14:00", "15:30", "Review", "Work", None, "")]


CUTS = {"signature": (.36, .02, .60), "glass-bridge": (.22, .16, .56), "twin-moons": (.52, .18, .46), "pillars": (.26, .10, .52), "ringed-eclipse": (.24, .10, .54), "supernova-veil": (.34, .04, .58)}


def cover(tree, wall, album, artist, out):
    """An album cover: a square cut from one of the project's wallpapers, with the album's name under it."""
    from PIL import Image, ImageDraw, ImageFont
    im = Image.open(tree / "hypr" / "walls" / ("nyxus-%s-4k.png" % wall)).convert("RGB")
    x, y, w = CUTS[wall]
    s = min(int(w * im.width), im.height - int(y * im.height))
    im = im.crop((int(x * im.width), int(y * im.height), int(x * im.width) + s, int(y * im.height) + s)).resize((900, 900), Image.LANCZOS).point([min(255, int(v * 1.25)) for v in range(256)] * 3)
    shade = Image.linear_gradient("L").resize((900, 340))
    im.paste((0, 0, 0), (0, 560), shade)
    pen = ImageDraw.Draw(im)
    face = ImageFont.truetype(str(tree / "fonts" / "nyxus" / "Orbitron.ttf"), 92 if len(album) < 12 else 72)
    face.set_variation_by_axes([700])
    pen.text((54, 772), album.upper(), font=face, fill=(255, 255, 255), anchor="ls")
    pen.text((56, 836), artist, font=ImageFont.truetype(str(tree / "fonts" / "nyxus" / "Orbitron.ttf"), 44), fill=(222, 214, 219), anchor="ls")
    im.save(out, quality=92)


def song(home, tree, tmp, a, k):
    """One test song, made here: a chord that swells four times a second over soft noise."""
    album, artist, genre, year, wall, songs = ALBUMS[a]
    title, secs = songs[k]
    hz = (220, 262, 330, 392, 440, 294)[(a * 3 + k) % 6]
    folder = home / "Music" / artist / album
    folder.mkdir(parents=True, exist_ok=True)
    tune = ("sine=frequency=%d:duration=%d[a];sine=frequency=%d:duration=%d[b];sine=frequency=%d:duration=%d[c];sine=frequency=%d:duration=%d[d];"
            "anoisesrc=color=pink:amplitude=0.25:duration=%d:seed=%d[e];[a][b][c][d][e]amix=inputs=5:normalize=0,tremolo=f=4:d=0.7,volume=0.5"
            % (hz // 2, secs, hz, secs, hz * 3 // 2, secs, hz * 4, secs, secs, a * 9 + k))
    dst = folder / ("%02d %s.mp3" % (k + 1, title))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", tune, "-i", str(tmp / (wall + ".jpg")), "-map", "0:a", "-map", "1:v", "-ac", "2", "-c:a", "libmp3lame", "-b:a", "192k", "-c:v", "copy",
                    "-disposition:v", "attached_pic", "-id3v2_version", "3", "-metadata", "title=" + title, "-metadata", "artist=" + artist, "-metadata", "album=" + album, "-metadata", "album_artist=" + artist,
                    "-metadata", "genre=" + genre, "-metadata", "date=%d" % year, "-metadata", "track=%d" % (k + 1), str(dst)], check=True)
    os.utime(dst, (day(-40 + 5 * a, "20:00"),) * 2)
    return "/home/robin/" + str(dst.relative_to(home))


_HOMES = {}


def demo_home(home, tree):
    """The demo user's home, made once for a run and copied for each session."""
    if tree not in _HOMES:
        import atexit
        d = pathlib.Path(tempfile.mkdtemp(prefix="nyxus-demo-home-"))
        atexit.register(shutil.rmtree, d, ignore_errors=True)
        make_home(d / "h", tree, d)
        settle(d / "h")
        _HOMES[tree] = d / "h"
    subprocess.run(["cp", "-a", str(_HOMES[tree]) + "/.", str(home) + "/"], check=True)
    subprocess.run([sys.executable, "-c", FORECAST, str(home), str(tree / "quickshell")], env=dict(os.environ, HOME=str(home), TZ=ZONE, PICTURE_CLOCK=str(demo_clock()), LD_PRELOAD=str(home.parent / "clock.so")), check=True)


def settle(home):
    """What was made just now carries this hour's date: nothing is younger than ten to ten on the pictures' morning, and a folder is as old as the newest thing in it."""
    last = day(0, "09:50")
    for d, _, names in os.walk(home, topdown=False):
        for n in names:
            f = os.path.join(d, n)
            if os.lstat(f).st_mtime > last:
                os.utime(f, (last, last), follow_symlinks=False)
        inside = [os.lstat(os.path.join(d, n)).st_mtime for n in os.listdir(d)]
        os.utime(d, (max(inside) if inside else day(-30),) * 2)


def make_home(home, tree, tmp):
    """A home in daily use, with invented content: no file, name or place of a real person."""
    from concurrent.futures import ThreadPoolExecutor
    from urllib.parse import quote
    from PIL import Image
    home.mkdir()
    cfg, state, data = home / ".config" / "nyxus", home / ".local/state/nyxus", home / ".local/share/nyxus"
    for d in (cfg, state, data / "media"):
        d.mkdir(parents=True)
    (cfg / "settings.json").write_text(json.dumps({"schema_version": 5, "look_set": "ice", "account_display_name": "Robin", "media_bar_pop": False}) + "\n")
    (home / ".local/share/fonts").mkdir(parents=True)
    os.symlink("/mnt/n/tree/fonts/nyxus", home / ".local/share/fonts/nyxus")      # the tree's own fonts, as an installed system has them
    icons = home / ".local/share/icons"
    icons.mkdir(parents=True)
    os.symlink("/mnt/n/tree/icons/nyxus-4k", icons / "nyxus-4k")
    os.symlink("/mnt/n/tree/bin", home / ".local" / "bin")              # the tree's own tools, as an installed system has them
    for d in ("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos"):
        (home / d).mkdir()
    # cut from the project's own wallpapers, these stand in for a camera's pictures: name, wallpaper, the part of it, the day
    for name, wall, (x, y, w), ago in (("Crescent", "horizon-crescent", (.58, .0, .42), -2), ("Spiral", "spiral-galaxy", (.12, .10, .76), -5), ("Two moons", "twin-moons", (.10, .06, .80), -9),
                                       ("Pillars", "pillars", (.18, .12, .70), -16), ("Rings", "ringed-eclipse", (.14, .10, .74), -24), ("Veil", "supernova-veil", (.08, .10, .78), -31),
                                       ("Dark star", "black-hole", (.16, .12, .68), -37), ("Giant", "banded-giant", (.42, .20, .58), -44), ("Meteors", "cosmos-v2", (.10, .08, .78), -52),
                                       ("Night bridge", "glass-bridge", (.12, .20, .76), -61), ("First orbit", "signature", (.16, .10, .78), -73), ("Nebula", "velvet-nebula", (.10, .12, .80), -88)):
        im = Image.open(tree / "hypr" / "walls" / ("nyxus-%s-4k.png" % wall)).convert("RGB")
        im = im.crop((int(x * im.width), int(y * im.height), int((x + w) * im.width), int(y * im.height + w * im.width / 1.6)))
        im.resize((1920, 1200), Image.LANCZOS).save(home / "Pictures" / (name + ".jpg"), quality=92)
        os.utime(home / "Pictures" / (name + ".jpg"), (day(ago, "21:40"),) * 2)
    (home / "Pictures" / "Island").mkdir()
    for a, b in (("Two moons", "Over the bay"), ("Pillars", "The old rocks"), ("Night bridge", "Last ferry")):
        shutil.copy2(home / "Pictures" / (a + ".jpg"), home / "Pictures" / "Island" / (b + ".jpg"))
    docs = home / "Documents"
    for f, ago, text in (("Trip plan.md", 0, "# Trip plan\n\n- Book the cabin\n- Pack the telescope\n- Charge the camera\n\n## Sunday\n\nLeave at nine. Bring the star chart.\n"),
                         ("Budget.csv", -1, "item,cost\ncabin,240\nfuel,60\nfood,85\n"), ("Star chart notes.txt", -3, "Orion is high after ten.\nThe Pleiades first, then the double cluster.\n"),
                         ("tides.py", -2, TIDES)):
        (docs / f).write_text(text)
        os.utime(docs / f, (day(ago, "08:52" if not ago else "17:20"),) * 2)
    import zipfile
    with zipfile.ZipFile(docs / "Island.zip", "w", zipfile.ZIP_DEFLATED) as z:
        for f, at in (*((home / "Pictures" / (x + ".jpg"), "Pictures/" + x + ".jpg") for x in ("Two moons", "Night bridge", "Pillars", "Rings", "Spiral", "Veil", "Crescent")),
                      *((docs / x, x) for x in ("Trip plan.md", "Budget.csv", "Star chart notes.txt", "tides.py"))):
            z.writestr(zipfile.ZipInfo("Island/" + at, (2026, 12, 21, 9, 30, 0)), f.read_bytes(), zipfile.ZIP_DEFLATED)
    os.utime(docs / "Island.zip", (day(-5, "09:31"),) * 2)
    # what gathers in a home over the months: old downloads, a trash, small previews (files with a size and nothing in them)
    trash, small = home / ".local/share/Trash", home / ".cache/thumbnails/large"
    for d in (trash / "files", trash / "info", small):
        d.mkdir(parents=True)
    for d, name, mb, ago in ((home / "Downloads", "Telescope manual.pdf", 18, -46), (home / "Downloads", "Island map.pdf", 6, -52), (home / "Downloads", "Lighthouse tour.mp4", 742, -104),
                             (trash / "files", "Old recording.wav", 214, -12), (trash / "files", "Draft poster.xcf", 96, -8), *((small, "%032x.png" % (i * 7919 ** 6), .11, -i % 40) for i in range(1, 181))):
        with open(d / name, "wb") as f:
            f.truncate(int(mb * 2 ** 20))
        os.utime(d / name, (day(ago, "18:10"),) * 2)
        if d == trash / "files":
            (trash / "info" / (name + ".trashinfo")).write_text("[Trash Info]\nPath=/home/robin/Documents/%s\nDeletionDate=%s\n" % (quote(name), (STAMP + datetime.timedelta(days=ago)).strftime("%Y-%m-%dT%H:%M:%S")))
    # what was opened last, as every GTK or Qt program writes it down: Start shows the newest four
    def iso(t): return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    opened = (("Documents/Trip plan.md", day(0, "09:48")), ("Pictures/Crescent.jpg", day(0, "09:31")), ("Documents/Budget.csv", day(-1, "17:22")), ("Documents/Star chart notes.txt", day(-3, "17:20")))
    (home / ".local/share/recently-used.xbel").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0">\n' + "".join(
        '<bookmark href="file:///home/robin/%s" added="%s" modified="%s" visited="%s"/>\n' % (quote(f), iso(a), iso(a), iso(a)) for f, a in opened) + "</xbel>\n")
    # the Sticky note widget's list, with a day two days from now on its first line
    (state / "sticky.txt").write_text("- [ ] Pack the telescope @%s !pin\n- [ ] Ask about the ferry times\n- [ ] New filter for the coffee machine\n- [x] Book the cabin\n" % (STAMP.date() + datetime.timedelta(days=1)).isoformat())
    for f, (ago, text) in NOTES.items():
        p = cfg / "notes" / f
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
        os.utime(p, (day(ago, "09:20" if not ago else "19:05"),) * 2)
    (cfg / "clock.json").write_text(json.dumps({"zones": ["America/Los_Angeles", "America/Sao_Paulo", "Europe/London", "Europe/Paris", "Africa/Cairo"], "labels": {}}) + "\n")
    (state / "reminders.json").write_text(json.dumps([
        {"id": "a1", "kind": "alarm", "text": "Weekdays", "ts": day(2, "06:45") * 1000, "done": False, "recur": "weekly", "days": [1, 2, 3, 4, 5]},
        {"id": "a2", "kind": "alarm", "text": "Ferry day", "ts": day(1, "08:15") * 1000, "done": False, "recur": "none"},
        {"id": "r1", "kind": "reminder", "text": "Charge the camera", "ts": day(0, "18:30") * 1000, "done": False, "recur": "none"}]) + "\n")
    for off, a, b, title, cat, last, rep in EVENTS:         # through the calendar's own program, so they are what a person would have made
        d = STAMP.date() + datetime.timedelta(days=off)
        e = {"title": title, "date": d.isoformat(), "allDay": not a, "category": cat, "repeat": rep or "none"}
        e.update({"start": a, "end": b} if a else {"endDate": (STAMP.date() + datetime.timedelta(days=last)).isoformat()} if last else {})
        subprocess.run([sys.executable, "-B", str(tree / "quickshell/calendar-io.py"), "save", json.dumps(e)], env=dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"), XDG_STATE_HOME=str(home / ".local/state"), TZ=ZONE), check=True, stdout=subprocess.DEVNULL)
    # the songs with their covers, and what has been played
    for album, artist, _, _, wall, _ in ALBUMS:
        cover(tree, wall, album, artist, tmp / (wall + ".jpg"))
    with ThreadPoolExecutor(4) as pool:
        paths = list(pool.map(lambda x: song(home, tree, tmp, *x), [(a, k) for a in range(len(ALBUMS)) for k in range(3)]))
    for album, artist, _, _, wall, _ in ALBUMS:         # and beside the songs, where a player looks for one
        shutil.copy(tmp / (wall + ".jpg"), home / "Music" / artist / album / "cover.jpg")
    plays = (31, 12, 24, 9, 17, 6, 22, 14, 4, 11, 19, 3, 8, 15, 5, 13, 7, 2)
    (data / "media/stats.json").write_text(json.dumps({p: {"plays": plays[i], "loved": i in (0, 4, 6, 10), "last": day(-(i * 5 % 9), "%02d:%02d" % (19 + i % 4, i * 7 % 60))} for i, p in enumerate(paths)}, indent=1))
    heard = sorted((day(-(k * 3 % 13), "%02d:%02d" % (18 + k % 5, k * 11 % 60)), paths[k * 5 % len(paths)]) for k in range(46))
    (data / "media/history.jsonl").write_text("".join(json.dumps({"t": int(t), "path": p, "secs": 200}) + "\n" for t, p in heard))


# Weather's saved forecast, as its own reader packs one: a place and a day that do not exist. Runs with the demo home and the
# session's own time and zone, so the hours fit the clock in the picture. The page says itself that it is a saved forecast.
FORECAST = r'''
import json, math, os, sys
from datetime import datetime, timedelta
from importlib import util
home, qs = sys.argv[1:3]
sys.dont_write_bytecode = True
sys.path.insert(0, qs)
spec = util.spec_from_file_location("wio", qs + "/weather-io.py"); wio = util.module_from_spec(spec); spec.loader.exec_module(wio)
place = {"lat": 45.0, "lon": -93.0, "name": "Harbor Town", "admin": "Example State"}
conf = dict(place, units="imperial", places=[place])
for d in ("/.config/nyxus", "/.cache/nyxus"):
    os.makedirs(home + d, exist_ok=True)
json.dump(conf, open(home + "/.config/nyxus/weather.json", "w"))
now = datetime.now().replace(minute=0, second=0, microsecond=0)
H, D = range(48), [(now + timedelta(days=i)).strftime("%Y-%m-%d") for i in range(10)]
def wave(i, base, amp, ph=0): return round(base + amp * math.sin((now.hour + i + ph) / 24 * 2 * math.pi), 1)
def rain(i): return 5 <= i < 10
hourly = {"time": [(now + timedelta(hours=i)).strftime("%Y-%m-%dT%H:%M") for i in H],
          "temperature_2m": [wave(i, 41, 7, -9) for i in H], "apparent_temperature": [wave(i, 36, 8, -9) for i in H],
          "weather_code": [61 if rain(i) else (2, 3, 3, 1, 0)[(i // 5) % 5] for i in H],
          "precipitation_probability": [80 - 6 * abs(i - 7) if 1 <= i < 14 else 10 for i in H], "precipitation": [0.03 if rain(i) else 0 for i in H],
          "wind_speed_10m": [wave(i, 11, 5) for i in H], "wind_gusts_10m": [wave(i, 19, 7) for i in H], "wind_direction_10m": [(200 + 4 * i) % 360 for i in H],
          "relative_humidity_2m": [int(wave(i, 66, 14, 3)) for i in H], "uv_index": [max(0, wave(i, 0.4, 1.8, -6)) for i in H],
          "cloud_cover": [int(wave(i, 55, 30, 2)) for i in H], "visibility": [16000 - 200 * (i % 12) for i in H],
          "pressure_msl": [round(1016 - 0.25 * i + 2 * math.sin(i / 5), 1) for i in H], "is_day": [int(8 <= (now.hour + i) % 24 < 17) for i in H]}
daily = {"time": D, "weather_code": [61, 3, 2, 0, 1, 71, 3, 2, 0, 1], "temperature_2m_max": [48, 46, 44, 47, 50, 36, 34, 41, 45, 47],
         "temperature_2m_min": [34, 33, 30, 29, 35, 27, 22, 26, 31, 33], "sunrise": [d + "T07:48" for d in D], "sunset": [d + "T16:36" for d in D],
         "daylight_duration": [31680] * 10, "uv_index_max": [1.9, 1.2, 1.6, 2.1, 2.2, 0.8, 1.4, 1.7, 2.0, 2.1], "precipitation_sum": [0.15, 0.02, 0, 0, 0, 0.3, 0.05, 0, 0, 0],
         "snowfall_sum": [0, 0, 0, 0, 0, 2.4, 0, 0, 0, 0], "precipitation_probability_max": [80, 30, 15, 5, 10, 90, 35, 15, 5, 10],
         "wind_speed_10m_max": [16, 18, 12, 9, 11, 21, 15, 10, 8, 9], "wind_gusts_10m_max": [26, 31, 20, 15, 18, 36, 25, 17, 14, 15]}
now_ = {"temperature_2m": hourly["temperature_2m"][0], "apparent_temperature": hourly["apparent_temperature"][0], "weather_code": 2, "wind_speed_10m": 12, "wind_direction_10m": 215,
        "wind_gusts_10m": 21, "relative_humidity_2m": 62, "dew_point_2m": 31, "precipitation": 0, "cloud_cover": 45, "pressure_msl": 1016.2, "uv_index": 1.4, "is_day": 1}
off = int(datetime.now().astimezone().utcoffset().total_seconds())
wet = [0] * 6 + [0.01, 0.02, 0.03, 0.02, 0.01] + [0] * 5
om = {"utc_offset_seconds": off, "timezone_abbreviation": "", "current_units": {"temperature_2m": "\u00b0F", "wind_speed_10m": "mp/h"}, "current": now_, "hourly": hourly, "daily": daily,
      "minutely_15": {"time": [(now + timedelta(minutes=15 * i)).strftime("%Y-%m-%dT%H:%M") for i in range(16)], "precipitation": wet}}
wio._deep_store(wio._dkey(conf, True), wio._pack_deep(om, [], True, conf, True))
# and the short forecast the widgets, the top sheet and the lock screen read
s2 = util.spec_from_file_location("fio", qs + "/forecast-io.py"); fio = util.module_from_spec(s2); s2.loader.exec_module(fio)
f = fio.pack(om, None, place["name"], True); pl = fio._places(conf)
f["cities"] = [dict(pl[0], active=True, **{k: f[k] for k in ("at", "utc", "units", "now", "hours", "days", "alerts", "alertsOk")})]; f["sig"] = fio._sig(pl, True, True)
fio.write_cache(f)
'''


# The demo computer's drive as Python sees it: its size, what is in use, and where it hangs. (The session's own root is memory, and all but empty.)
DRIVE = '''import os, pathlib
_real, _text = os.statvfs, pathlib.Path.read_text
def _demo(p):
    p = str(p); s = _real("/" if p.startswith(("/usr", "/boot")) else p); there = {"/boot": (BOOT, BOOTUSED), "/run/media/robin/PHOTOS": (32212254720, 9663676416)}
    size, used = there.get(p.rstrip("/"), (PART, USED))
    if p.rstrip("/") not in there and s.f_blocks * s.f_frsize != PART // 4096 * 4096: return s
    v = list(s); v[0] = v[1] = 4096; v[2] = size // 4096; v[3] = v[4] = (size - used) // 4096; v[5] = v[6] = v[7] = 0
    return os.statvfs_result(v)
os.statvfs = _demo
def _mounts(self, *a, **k):
    if str(self) == "/proc/uptime":         # switched on this morning
        import time
        return "%.2f 0.00\\n" % (time.time() - time.mktime(time.localtime()[:3] + (7, 12, 0, 0, 0, -1)))
    return _text(pathlib.Path("/mnt/n/mounts") if str(self) in ("/proc/mounts", "/proc/self/mounts") else self, *a, **k)
pathlib.Path.read_text = _mounts
'''.replace("BOOTUSED", str(DISK["boot_used"])).replace("BOOT,", str(DISK["boot"]) + ",").replace("PART", str(DISK["part"])).replace("USED", str(DISK["used"]))


def block(text, name):
    """Every `name { ... }` of a Hyprland configuration."""
    out = []
    for m in re.finditer(r"^%s\s*\{" % name, text, re.M):
        depth, i = 0, m.start()
        for j in range(m.start(), len(text)):
            depth += text[j] == "{"
            depth -= text[j] == "}"
            if text[j] == "}" and depth == 0:
                out.append(text[i:j + 1])
                break
    return out


def conf(tree):
    """Hyprland's configuration for the session: the tree's own look (its glass, its rules for layers and windows) and
    none of its programs: the desktop is started by the steps, and nothing else may start."""
    main = (tree / "hypr" / "hyprland.conf").read_text(encoding="utf-8", errors="replace")
    look = block(main, "decoration")
    for f in [tree / "hypr" / "hyprland.conf"] + sorted((tree / "hypr" / "conf.d").glob("nyxus-hyprland-*.conf")):
        for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
            if re.match(r"\s*(layerrule|windowrule|windowrulev2)\s*=", line):
                look.append(line.strip())
    return ("monitor = , preferred, auto, 1\n"
            "misc {\n disable_hyprland_logo = true\n disable_splash_rendering = true\n disable_autoreload = true\n focus_on_activate = true\n}\n"
            "debug {\n suppress_errors = true\n}\n"
            "ecosystem {\n no_update_news = true\n no_donation_nag = true\n}\n"
            "general {\n gaps_in = 6\n gaps_out = 14\n border_size = 1\n}\n"
            + "\n".join(look) + "\n"
            "animations {\n enabled = false\n}\n"
            "exec-once = /mnt/n/inside.py\n")


def computer(n):
    """What the kernel would say about the demo computer: files that stand where /proc and /sys have the real ones."""
    def put(path, **files):
        path.mkdir(parents=True, exist_ok=True)
        for f, v in files.items():
            (path / f).write_text(str(v) + "\n")
    for i, (name, label) in enumerate((("k10temp", "Tctl"), ("demo_gpu", "GPU"), ("nvme", "Composite"), ("spd5118", ""), ("mt7921_phy0", ""))):
        put(n / "hwmon" / ("hwmon%d" % i), name=name, temp1_input=40000, **({"temp1_label": label} if label else {}))
    put(n / "hwmon" / "hwmon5", name="demo_fans", fan1_input=1500, fan1_label="Processor Fan", fan1_max=4800, fan2_input=1300, fan2_label="Video Fan", fan2_max=4600)
    put(n / "power" / "BAT0", type="Battery", scope="System", present=1, status="Discharging", capacity=92, capacity_level="Normal", energy_full=79200000, energy_full_design=80000000, energy_now=72900000,
        power_now=18400000, voltage_now=15600000, voltage_min_design=15400000, cycle_count=24, technology="Li-ion", manufacturer="Demo", model_name="Demo Cell 80", charge_control_end_threshold=80)
    put(n / "power" / "AC", type="Mains", online=0)
    put(n / "net" / "wlan0", operstate="up", carrier=1, address="02:00:00:00:00:01", mtu=1500, speed=1201, type=1, flags="0x1003")
    (n / "net" / "wlan0" / "wireless").mkdir()
    (n / "net" / "lo").mkdir()
    put(n / "net" / "lo", operstate="unknown", carrier=1, address="00:00:00:00:00:00", mtu=65536)
    (n / "wifi.json").write_text(json.dumps({"iface": "wlan0", "nets": [{"name": a, "connected": c, "known": c, "signalStrength": s, "security": 1} for a, c, s in (("Harbor Wi-Fi", True, .86), ("Cabin", False, .52), ("Studio guest", False, .37))]}))
    (n / "ram").write_text("%d %d\n" % (RAM_KB, RAM_BASE_KB))
    (n / "loadavg").write_text("0.80 0.70 0.60 1/400 4100\n")
    (n / "offset").write_text(str(demo_clock()))
    (n / "stat").write_text("cpu  1 0 1 100 0 0 0 0 0 0\n")
    (n / "meminfo").write_text("MemTotal: %d kB\nMemAvailable: %d kB\nMemFree: %d kB\n" % (RAM_KB, RAM_KB - RAM_BASE_KB, RAM_KB // 2))


TIDES = '''"""High water at the island harbour, from the station's own table."""
import csv
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path

TABLE = Path.home() / "Documents" / "tides.csv"
CLEARANCE = 1.8                 # metres the ferry needs


@dataclass
class Tide:
    when: datetime
    height: float

    @property
    def ferry_runs(self) -> bool:
        return self.height >= CLEARANCE


def read(path: Path = TABLE) -> list[Tide]:
    with path.open(newline="") as f:
        rows = csv.DictReader(f)
        return [Tide(datetime.fromisoformat(r["time"]), float(r["metres"])) for r in rows]


def next_high(tides: list[Tide], now: datetime) -> Tide | None:
    ahead = [t for t in tides if t.when > now and t.ferry_runs]
    return min(ahead, key=lambda t: t.when, default=None)


if __name__ == "__main__":
    tide = next_high(read(), datetime.now())
    if tide and tide.when - datetime.now() < timedelta(hours=12):
        print(f"Next ferry tide: {tide.when:%H:%M}, {tide.height:.1f} m")
    else:
        print("No ferry tide in the next twelve hours.")
'''


def packages(tree, n):
    """What pacman finds on the demo computer: the packages the installation image comes with, and what they need, in the words of Arch's own
    public lists (this computer's copy of them). Nothing of what is installed on this computer is read."""
    import tarfile
    here = pathlib.Path("/var/lib/pacman/sync")
    (n / "pacman" / "sync").mkdir(parents=True)
    local = n / "pacman" / "local"; local.mkdir()
    (local / "ALPM_DB_VERSION").write_text("9\n")
    (n / "pacman.conf").write_text("[options]\nArchitecture = x86_64\nSigLevel = Never\n" + "".join("[%s]\nServer = https://geo.mirror.pkgbuild.com/$repo/os/$arch\n" % r for r in ("core", "extra")))
    rows, gives = {}, {}
    for repo in ("core", "extra"):
        shutil.copy(here / (repo + ".db"), n / "pacman" / "sync")
        with tarfile.open(here / (repo + ".files"), "r:*") as tar:      # each package: its description, then its files
            for m in tar:
                if m.name.endswith("/desc"):
                    d = tar.extractfile(m).read().decode()
                    f = dict((k, v.split("\n")) for k, v in re.findall(r"%([A-Z0-9]+)%\n(.*?)\n\n", d + "\n", re.S))
                    rows[f["NAME"][0]] = [f, repo, ""]
                    for p in f.get("PROVIDES", []): gives.setdefault(re.split("[<>=]", p)[0], f["NAME"][0])
                    last = f["NAME"][0]
                elif m.name.endswith("/files"):
                    body = tar.extractfile(m).read()
                    if b"usr/share/applications/" in body: rows[last][2] = body.decode()
    asked = [x.split("#")[0].strip() for x in (tree / "iso-builder" / "packages.x86_64").read_text().splitlines()]
    asked = {x for x in asked if x in rows}
    left = ["cmake", "go", "nodejs"]                                # built something once; nothing needs them now
    todo, have = sorted(asked) + left, set()
    while todo:
        p = todo.pop(); p = p if p in rows else gives.get(p)
        if p and p not in have: have.add(p); todo += [re.split("[<>=]", x)[0] for x in rows[p][0].get("DEPENDS", [])]
    for p in have:
        f, _repo, files = rows[p]
        at = local / ("%s-%s" % (p, f["VERSION"][0])); at.mkdir()
        keep = {k: f[k] for k in ("NAME", "VERSION", "BASE", "DESC", "ARCH", "URL", "BUILDDATE", "PACKAGER", "GROUPS", "LICENSE", "DEPENDS", "OPTDEPENDS", "PROVIDES", "CONFLICTS", "REPLACES") if k in f}
        keep.update(INSTALLDATE=[str(int(day(-61, "14:20")))], SIZE=f["ISIZE"], VALIDATION=["pgp"], **({} if p in asked else {"REASON": ["1"]}))
        (at / "desc").write_text("".join("%%%s%%\n%s\n\n" % (k, "\n".join(v)) for k, v in keep.items()))
        (at / "files").write_text(files or "%FILES%\n")


def session(tree, hl, steps, keep=False, secs=240, show=False, parts=False):
    """Run one sealed session that walks `steps`; returns (folder, log). parts: Hardware reads docs/dev/demo-hardware.py,
    an invented computer, and never the one the pictures are taken on."""
    n = pathlib.Path(tempfile.mkdtemp(prefix="nyxus-pictures-"))
    for d in ("h", "bin", "out"):
        (n / d).mkdir()
    (n / "clock.c").write_text(CLOCK)
    subprocess.run(["cc", "-O2", "-shared", "-fPIC", "-o", str(n / "clock.so"), str(n / "clock.c"), "-ldl"], check=True)
    demo_home(n / "h", tree)
    computer(n)
    for name in SILENT:
        (n / "bin" / name).write_text("#!/bin/sh\n# picture stand-in: the real tool is never run from a picture session\nexit 1\n")
    if any("store" in str(s) or "storage" in str(s) or "updates" in str(s) for s in steps): packages(tree, n)      # for the pages that ask pacman
    for name, text in ANSWERS.items():
        (n / "bin" / name).write_text(text)
    for f in (n / "bin").iterdir():
        f.chmod(0o755)
    if parts:                       # what this computer can do is asked with a program of its own
        (n / "bin" / "nyxus-hwcaps").write_text((REPO / "docs" / "dev" / "demo-hardware.py").read_text(encoding="utf-8"))
        (n / "bin" / "nyxus-hwcaps").chmod(0o755)
    (n / "relay.py").write_text(RELAY)
    (n / "room.py").write_text(ROOM)
    # the apps the demo computer has: the tree's own, and the browser and the terminal the image comes with
    (n / "apps").mkdir()
    for f in sorted((tree / "applications").glob("*.desktop")) + [pathlib.Path("/usr/share/applications") / x for x in ("chromium.desktop", "kitty.desktop")]:
        if f.is_file():
            shutil.copyfile(f, n / "apps" / f.name)
    for f in (n / "pacman" / "local").glob("*/files"):          # and, where pacman is asked, the launchers that come with those packages
        for x in re.findall(r"^usr/share/applications/([^/\n]+\.desktop)$", f.read_text(), re.M):
            x = pathlib.Path("/usr/share/applications") / x
            if x.is_file() and not re.search("^(NoDisplay|Hidden)=true", x.read_text(errors="replace"), re.M): shutil.copyfile(x, n / "apps" / x.name)
    # the demo computer itself: its chip, its memory, what hangs on its USB and its drives, all invented
    (n / "cpuinfo").write_text("".join("processor\t: %d\nvendor_id\t: Demo\nmodel name\t: Demo CPU 8-Core\ncpu MHz\t\t: 3200.000\ncpu cores\t: 8\n\n" % i for i in range(16)))
    (n / "psi-io").write_text("some avg10=0.31 avg60=0.22 avg300=0.18 total=1843220\nfull avg10=0.12 avg60=0.09 avg300=0.07 total=903114\n")   # the drives of the computer the pictures are taken on are not in a picture
    usb = n / "sys-usb" / "devices"
    for bus, speed, maker, product, cls, proto in (("2-1", "5000", "Demo", "Demo Stick", "08", "50"), ("1-3", "12", "Demo", "Demo Keyboard", "03", "01"),
                                                   ("1-4", "480", "Demo", "Demo Webcam", "0e", "00")):
        d = usb / bus / (bus + ":1.0")
        d.mkdir(parents=True)
        for f, v in (("speed", speed), ("manufacturer", maker), ("product", product), ("bDeviceClass", "00")):
            (usb / bus / f).write_text(v + "\n")
        (d / "bInterfaceClass").write_text(cls + "\n")
        (d / "bInterfaceProtocol").write_text(proto + "\n")
    (usb / "2-1" / "2-1:1.0" / "host0").mkdir()
    for disk, link in (("sda", "/sys/bus/usb/devices/2-1/2-1:1.0/host0"), ("nvme0n1", "")):
        (n / "sys-block" / disk).mkdir(parents=True)
        if link:
            os.symlink(link, n / "sys-block" / disk / "device")
    (n / "nobus.py").write_text(NOBUS)
    # the drives the demo computer has, as Files reads them (the same invented ones lsblk names)
    (n / "mounts").write_text("/dev/nvme0n1p2 / btrfs rw,relatime 0 0\n/dev/nvme0n1p1 /boot vfat rw,relatime 0 0\n/dev/sda1 /run/media/robin/PHOTOS exfat rw,nosuid,nodev,relatime 0 0\n")
    # /usr in the session is the real computer's: how full its drive is stays out of the pictures, the demo drive answers for it
    (n / "py").mkdir()
    compile(DRIVE, "sitecustomize.py", "exec")       # Python skips a broken one in silence, and the real computer would show
    (n / "py" / "sitecustomize.py").write_text(DRIVE)
    (n / "inside.py").write_text(INSIDE)
    (n / "inside.py").chmod(0o755)
    (n / "plan.json").write_text(json.dumps({"size": [W, H], "steps": steps, "show": show}))
    (n / "hypr.conf").write_text(conf(tree))
    uid, gid = os.getuid(), os.getgid()
    (n / "passwd").write_text("root:x:0:0:root:/root:/bin/sh\nrobin:x:%d:%d:Robin:/home/robin:/bin/sh\n" % (uid, gid))
    (n / "group").write_text("root:x:0:\nrobin:x:%d:\n" % gid)
    (n / "hostname").write_text("nyxus\n")
    lib = "" if hl == "/usr" else "env LD_LIBRARY_PATH=/mnt/hl/lib "
    (n / "start.sh").write_text("#!/bin/sh\npython3 /mnt/n/relay.py \"$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY\" \"$XDG_RUNTIME_DIR/wl-relay\" &\npython3 /mnt/n/nobus.py /run/x/nobus &\nsleep 0.5\n"
                                "export WAYLAND_DISPLAY=wl-relay\nexec %s%s/bin/Hyprland -c /mnt/n/hypr.conf\n" % (lib, "/usr" if hl == "/usr" else "/mnt/hl"))
    (n / "start.sh").chmod(0o755)
    env = dict(HL="/usr" if hl == "/usr" else "/mnt/hl", HOME="/home/robin", USER="robin", LOGNAME="robin", XDG_RUNTIME_DIR="/run/x",
               PATH="/mnt/n/bin:/home/robin/.local/bin:/usr/bin", LANG="C.UTF-8", PYTHONDONTWRITEBYTECODE="1", PYTHONPATH="/mnt/n/py", TZ=ZONE, PICTURE_CLOCK=str(demo_clock()), NYXUS_NET_TEST="/mnt/n/wifi.json", NYXUS_UPD_NVRM="/nonexistent", NYXUS_BEAT_ENGINE="/mnt/n/tree/bin/nyxus-beat-engine",
               DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", DBUS_SYSTEM_BUS_ADDRESS="unix:path=/run/x/nobus", NYXUS_FILES_MOUNTS="/mnt/n/mounts",
               QT_QPA_PLATFORM="wayland", QML_XHR_ALLOW_FILE_READ="1", NYXUS_LOOK="ice", NYXUS_LANG="en", NYXUS_WALLPAPER_SET="/mnt/n/tree/quickshell/wallpaper-set.list",
               WLR_BACKENDS="headless", WLR_LIBINPUT_NO_DEVICES="1", WLR_RENDERER="gles2", WLR_RENDER_DRM_DEVICE="/dev/dri/renderD128")
    # a network of its own with one link on it, and a root of its own: a drive that holds only what is bound in below
    cmd = ["nice", "-n", "19", "unshare", "-U", "-r", "-n", sys.executable, "-B", str(n / "room.py"), str(n),
           "bwrap", "--unshare-user", "--uid", str(uid), "--gid", str(gid), "--cap-drop", "ALL", "--unshare-pid", "--unshare-ipc", "--unshare-uts", "--hostname", "nyxus", "--die-with-parent", "--clearenv",
           "--size", str(DISK["part"] // 4096 * 4096), "--tmpfs", "/", "--ro-bind", "/usr", "/usr", "--tmpfs", "/usr/local", "--tmpfs", "/usr/share/backgrounds",
           "--ro-bind", str(tree / "hypr" / "walls"), "/usr/share/backgrounds/nyxus",        # the tree's wallpapers, where the image has them
           "--tmpfs", "/usr/lib/modules", "--ro-bind", "/dev/null", "/usr/lib/modules/" + os.uname().release + "/modules.dep",      # an update of this computer that waits for a restart is not in a picture (updates-io.py looks for this file)
           "--ro-bind", str(n / "apps"), "/usr/share/applications", "--ro-bind", "/etc", "/etc"]
    for d in ("/bin", "/sbin", "/lib", "/lib64"):
        if os.path.islink(d):
            cmd += ["--symlink", os.readlink(d), d]
        elif os.path.isdir(d):
            cmd += ["--ro-bind", d, d]
    cmd += ["--dev", "/dev", "--dev-bind", "/dev/dri", "/dev/dri", "--dev-bind", "/dev/null", "/dev/video0", "--proc", "/proc", "--ro-bind", str(n / "cpuinfo"), "/proc/cpuinfo", "--ro-bind", str(n / "meminfo"), "/proc/meminfo", "--ro-bind", str(n / "loadavg"), "/proc/loadavg", "--ro-bind", str(n / "stat"), "/proc/stat", "--ro-bind", str(n / "psi-io"), "/proc/pressure/io",
            "--ro-bind", "/sys", "/sys", "--tmpfs", "/sys/devices/virtual/dmi", "--ro-bind", str(n / "sys-usb"), "/sys/bus/usb", "--ro-bind", str(n / "sys-block"), "/sys/block",
            "--ro-bind", str(n / "hwmon"), "/sys/class/hwmon", "--ro-bind", str(n / "power"), "/sys/class/power_supply", "--ro-bind", str(n / "net"), "/sys/class/net",
            "--tmpfs", "/run", "--tmpfs", "/tmp", "--dir", "/var", "--dir", "/mnt", "--ro-bind-try", "/var/cache/fontconfig", "/var/cache/fontconfig",
            *(["--ro-bind", hl, "/mnt/hl"] if hl != "/usr" else []),
            "--bind", str(n), "/mnt/n", "--ro-bind", str(tree), "/mnt/n/tree", "--dir", "/home/robin",
            *(["--tmpfs", "/etc/nyxus"] if os.path.isdir("/etc/nyxus") else []),
            "--ro-bind", str(n / "passwd"), "/etc/passwd", "--ro-bind", str(n / "group"), "/etc/group", "--ro-bind", str(n / "hostname"), "/etc/hostname",
            *(["--ro-bind", str(REPO / "docs" / "dev" / "demo-hardware.py"), "/mnt/n/tree/quickshell/hardware-io.py"] if parts else []),
            "--dir", "/run/x", "--chmod", "0700", "/run/x", "--size", str(32 * 2 ** 30), "--tmpfs", "/run/media/robin/PHOTOS", "--chdir", "/home/robin"]
    for k, v in env.items():
        cmd += ["--setenv", k, v]
    with open(n / "run.log", "a") as f:
        p = subprocess.Popen([*cmd, "cage", "--", "/mnt/n/start.sh"], stdout=f, stderr=f, stdin=subprocess.DEVNULL)
        end = time.monotonic() + secs
        while p.poll() is None and not (n / "log.json").is_file() and time.monotonic() < end:
            time.sleep(0.2)
        p.kill()                    # bwrap takes the whole session with it (--die-with-parent, a process space of its own)
        p.wait()
    part = n / ("log.json" if (n / "log.json").is_file() else "log.part")
    log = json.loads(part.read_text()) if part.is_file() else {"steps": [], "error": (n / "run.log").read_text()[-1500:]}
    return n, log


# ── the rows: one entry per file of docs/PICTURES.md this script takes ──
# name: (kind, steps). "jpg" = a still (the `shot` or `shotwin` of that name), "mp4" = a clip (between `rec` and `stop`),
# "wall" = one of the tree's wallpapers made smaller, "copy" = a file of the tree as it is.
SHARP = ["hypr", "keyword", "monitor", "PIC,3840x2400@60,0x0,2"]        # the same screen at twice the pixels
WORK = ["sh", "cd '/home/robin/Pictures/Nyxus Wallpapers' && setsid sh -c 'ffmpeg -v error -re -f lavfi -i testsrc2=s=1920x1080:r=30 -c:v libx264 -preset medium -threads 4 -f null - & "
              "(while :; do cat *.*; sleep .4; done | zstd -q -12 > /dev/null) & while :; do timeout 4 zstd -q -b12 -i20 -T4 *.*; sleep 7; timeout 3 zstd -q -b9 -i20 -T3 *.*; sleep 10; done' > /dev/null 2>&1 & sleep .1"]     # System Monitor watches a computer that has something to do


def app(name, *steps, start=None, wait=3, size=(1280, 800)):
    """An app's window alone, 1280x800 points at two pixels each."""
    return ("jpg", [["wait", 3], TIDY, SHARP, ["wait", 2], ["ipc", "nyxus", start or name.split("-", 1)[1]], ["wait", 2], *[list(s) for s in steps],
                    ["win", *size], ["wait", wait], ["shotwin", name]])


def settings(name, key, *steps, wait=3):
    """A page of Settings, the window alone, 1280x800."""
    return ("jpg", [["wait", 3], SHARP, ["wait", 2], ["ipc", "nyxus", "settingsAt", key] if key else ["ipc", "nyxus", "settings"], ["wait", 2], *[list(s) for s in steps],
                    ["win", 1280, 800], ["wait", wait], ["shotwin", name]])


# The widgets that read the machine itself (its load and heat, the weather of a place) stay out of every picture: the column
# holds Clock, Sticky note and Calendar, and stays up without a pointer near it.
CALM = {"widgets_auto_fade": False, "widget_vitals": False, "widget_weather": False}


def whole(name, *steps, geom="", wait=2, liveliest=0):
    """The whole screen, or a piece of it. With liveliest=n: the one of n pictures that has the most light in it."""
    return ("jpg", [["prefs", CALM], ["wait", 3], SHARP, ["wait", 2], *[list(s) for s in steps], ["wait", wait], ["liveliest", name, geom, liveliest] if liveliest else ["shot", name, geom]])


STILL = {"shot-desktop": 2560, "shot-desktop-wide": 2560, "shot-first-desktop": 1920, "shot-system-monitor": 2400, "shot-hardware": 2400, "shot-media": 2400, "shot-media-now": 2400, "shot-bar": 1920, "shot-bar-music": 1920, "shot-bar-swirl": 1920}      # how wide a picture is kept (1600 where nothing is said)
PARTS = ("shot-hardware",)              # the rows that show the invented computer of demo-hardware.py


def three(style):
    """Five of the seven widgets in one of their three styles: a piece of the column, 380 x 1040 points at two pixels each, with two invented
    events for the Calendar. Photos has looked at its folder once, so it has a picture of the day: one of the wallpapers that come with the system."""
    return ("jpg", [["prefs", {**CALM, "widget_weather": True, "widget_style": style}], ["wait", 5],
                    ["ipc", "nyxus", "viewer"], ["wait", 9], ["ipc", "viewer", "dismiss"],
                    ["hypr", "keyword", "monitor", "PIC,3840x2400@60,0x0,2"], ["wait", 16], ["shot", "shot-widgets-" + style, "1540,0 380x1040"]])


TUNE = "/home/robin/Music/Halden Row/First Light/01 Night Drive.mp3"
# every song of the invented library, one of each album in turn, so that the queue shows six covers
QUEUE = "|".join("/home/robin/Music/%s/%s/%02d %s.mp3" % (ALBUMS[i][1], ALBUMS[i][0], k + 1, ALBUMS[i][5][k][0]) for k in range(3) for i in (0, 2, 1, 5, 4, 3))
PLAYING = (("sound",), ("ipc", "media", "add", "/home/robin/Music"), ("wait", 6), ("ask", 60, "media", "play", QUEUE), ("wait", 4), ("ipc", "media", "seek", "0.40"))
LOOK = "python3 -c \"import json,os; f=os.path.expanduser('~/.config/nyxus/settings.json'); d=json.load(open(f)); d['app_media_now_look']='vinyl'; open(f,'w').write(json.dumps(d))\""
DOCS = "/home/robin/Documents/"
PICS = "/home/robin/Pictures/"
TIDY = ["sh", "find /home/robin/Pictures -newermt '2026-12-26 10:06' -exec touch -h -d '2026-12-26 09:38' {} +; touch -d '2026-12-26 09:38' /home/robin/Pictures"]      # what the first run copied in belongs to the demo's morning
PLAN = {
    "shot-widgets-classic": three("classic"),
    "shot-widgets-open": three("open"),
    "shot-widgets-board": three("board"),
    # the desktop
    "shot-first-desktop": whole("shot-first-desktop", ("prefs", {"widgets_auto_fade": True})),      # nobody is there yet: the widgets rest, as a new account has them
    "shot-desktop": whole("shot-desktop", ("hypr", "keyword", "monitor", "PIC,3840x2160@60,0x0,1.5"), wait=12),        # a 4K screen, where the three widgets on top have room
    "shot-desktop-wide": whole("shot-desktop-wide", ("prefs", {"widget_sticky": False, "widget_photos": False}), ("hypr", "keyword", "monitor", "PIC,3840x1920@60,0x0,1.5"), wait=12),        # what the share picture is made of: a screen as wide as it
    "shot-start": whole("shot-start", ("ipc", "nyxus", "launcher")),
    "shot-flyout": whole("shot-flyout", ("sound",), ("sh", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.62"), ("ask", 60, "media", "play", TUNE), ("wait", 6), ("ipc", "media", "dismiss"), ("ipc", "nyxus", "launcher"), ("wait", 14), ("ipc", "nyxus", "launcher"), ("wait", 1), ("ipc", "nyxus", "flyout"), wait=4),
    "shot-tour": whole("shot-tour", ("ipc", "tour", "open"), ("wait", 1), ("ipc", "tour", "go", "0")),
    "shot-welcome": whole("shot-welcome", ("ipc", "welcome", "open"), ("wait", 1), ("ipc", "welcome", "go", "0"), geom=MID),
    "shot-welcome-wallpaper": whole("shot-welcome-wallpaper", ("ipc", "welcome", "open"), ("wait", 1), ("ipc", "welcome", "go", "4"), geom=MID, wait=4),
    "shot-welcome-privacy": whole("shot-welcome-privacy", ("ipc", "welcome", "open"), ("wait", 1), ("ipc", "welcome", "go", "5"), geom=MID),
    "shot-bar-swirl": whole("shot-bar-swirl", ("pointer", "on"), ("move", 500, 900), ("glide", 900, 1150, 1), geom=BAR, wait=3),
    # the apps
    "shot-files": app("shot-files", ("ipc", "files", "at", PICS[:-1]), ("ipc", "files", "grid", "1"), wait=5),
    "shot-notes": app("shot-notes"),
    "shot-help": app("shot-help"),
    "shot-clock": app("shot-clock", ("ipc", "clockapp", "page", "world"), start="clockapp"),
    # the calculator is a small window: at its own size, 400x720, with the sky round it
    "shot-calculator": whole("shot-calculator", ("prefs", {"widgets_auto_fade": True}), ("ipc", "nyxus", "calculator"), ("wait", 3), *[("ipc", "calculator", "press", k) for k in "1280×7.5="], ("win", 400, 720), ("wait", 2), geom=MID),
    "shot-weather": app("shot-weather", wait=6),
    "shot-system-monitor": app("shot-system-monitor", ("sound",), ("ipc", "media", "add", "/home/robin/Music"), ("wait", 5), ("ask", 60, "media", "play", TUNE), ("wait", 2), WORK, start="sysmon", wait=66),          # its graphs fill while it is open
    "shot-hardware": app("shot-hardware", wait=190),             # on the invented computer (PARTS below); its lines fill while it is open
    # no Condition: it reads the parts of the computer the pictures are taken on (its screen, its battery)
    "shot-store": app("shot-store", wait=8),
    "shot-mail": app("shot-mail", wait=6),
    "shot-media": app("shot-media", *PLAYING, ("ipc", "media", "at", "home"), wait=12, size=(1440, 900)),
    "shot-media-now": app("shot-media-now", *PLAYING, ("sh", LOOK), ("ipc", "media", "at", "now"), start="media", wait=12, size=(1440, 900)),
    "shot-photos": app("shot-photos", ("ipc", "viewer", "at", PICS + "Two moons.jpg"), start="viewer", wait=4),
    "shot-photo-editor": app("shot-photo-editor", ("ipc", "viewer", "at", PICS + "Giant.jpg"), ("wait", 2), ("ipc", "viewer", "mode", "edit"), ("wait", 1), ("win", 1280, 800), ("wait", 2), ("move", 1338, 288), ("click",), ("wait", .5), ("move", 1400, 900), start="viewer", wait=4),
    "shot-calendar": app("shot-calendar", wait=4, size=(1440, 900)),
    "shot-editor": app("shot-editor", ("ipc", "editor", "at", DOCS + "Trip plan.md"), ("wait", 2), ("ipc", "editor", "at", DOCS + "tides.py")),
    "shot-reader": app("shot-reader", ("ipc", "reader", "at", DOCS + "Nyxus User Guide.pdf"), wait=5),
    "shot-archive": app("shot-archive", ("ipc", "archive", "at", DOCS + "Island.zip")),
    # Settings
    "shot-settings-appearance": settings("shot-settings-appearance", "appearance", ("win", 1280, 800), ("wait", 2), wait=5),
    "shot-settings-wallpaper": settings("shot-settings-wallpaper", "wallpaper", wait=5),
    "shot-settings-widgets": settings("shot-settings-widgets", "widgets"),
    "shot-settings-privacy": settings("shot-settings-privacy", "privacy"),
    "shot-settings-printers": settings("shot-settings-printers", "printers", wait=7),
    "shot-settings-storage": settings("shot-settings-storage", "storage", wait=5),
    "shot-settings-notifications": settings("shot-settings-notifications", "notifications"),
    "shot-settings-usb": settings("shot-settings-usb", "usb", wait=5),
}


def clip(name, *steps, geom="", start=()):
    """A clip of the whole screen or a piece of it: what `steps` do is recorded."""
    return ("mp4", [["prefs", CALM], ["wait", 5], *[list(s) for s in start], ["rec", name, geom], *[list(s) for s in steps], ["stop"]])


def typed(word, each=0.3):
    """Start's search box, a letter at a time."""
    return [x for i in range(1, len(word) + 1) for x in (("ipc", "start", "search", word[:i]), ("wait", each))]


WALK = ("appearance", "wallpaper", "widgets", "printers", "storage", "usb", "notifications", "privacy")   # the pages the Settings clip walks through
WIDE = {"clip-sky": 960, "clip-bar-pointer": 1920, "clip-bar-swirl": 1920, "clip-bar-music": 1920}      # how wide a clip is kept (1280 where nothing is said)
LOW = "0,400 1280x800"                 # the lower left of the screen: Start and the bar
PLAN.update({
    "clip-sky": clip("clip-sky", ("wait", 5.4), geom="240,200 960x600", start=[("prefs", {"widgets_auto_fade": True})]),
    "clip-bar-pointer": clip("clip-bar-pointer", ("wait", 2.5), ("glide", 700, 1150, 0.8), ("glide", 1250, 1150, 2.5), ("wait", 2.5),
                             geom=BAR, start=[("pointer", "on"), ("move", 700, 700), ("wait", 4)]),
    "clip-bar-swirl": clip("clip-bar-swirl", ("wait", 1), ("glide", 1600, 1150, 3.2), ("glide", 700, 1150, 1.8), ("wait", 1.3),
                           geom=BAR, start=[("pointer", "on"), ("move", 300, 1150), ("wait", 4)]),
    "clip-start-search": clip("clip-start-search", ("wait", 1), *typed("calc"), ("wait", 1.6), ("ipc", "start", "search", ""), ("wait", 0.6), *typed("wall"), ("wait", 1.6),
                              ("ipc", "start", "search", ""), ("wait", 0.6), *typed("print"), ("wait", 1.8),
                              geom=LOW, start=[("ipc", "nyxus", "launcher"), ("wait", 2)]),
    # each page is opened once before the recording starts, as on a desktop that has been in use: a first opening reads the machine
    "clip-settings-walk": clip("clip-settings-walk", *[x for k in WALK for x in (("ipc", "qmlsettings", "at", k), ("wait", 3.6), ("keep", 2.15))],
                               geom=MID, start=[("ipc", "nyxus", "settings"), ("wait", 2), ("win", 1280, 800), ("wait", 2),
                                                *[x for k in WALK for x in (("ipc", "qmlsettings", "at", k), ("wait", 2.6))], ("ipc", "qmlsettings", "at", ""), ("win", 1280, 800), ("wait", 4)]),
    # with music: the session's own sound server, and Media playing one of the test tunes
    "shot-bar-music": whole("shot-bar-music", ("sound",), ("ask", 60, "media", "play", TUNE), ("wait", 6), ("ipc", "media", "dismiss"), geom=BAR, liveliest=14, wait=6),
    "shot-bar": whole("shot-bar", ("sound",), ("ask", 60, "media", "play", TUNE), ("wait", 6), ("ipc", "media", "dismiss"), ("pointer", "on"), ("move", 700, 700),
                      ("glide", 700, 1150, 0.8), ("glide", 1250, 1150, 1.5), geom=BAR, liveliest=14, wait=3),
    "clip-bar-music": clip("clip-bar-music", ("wait", 8.6), geom=BAR, start=[("sound",), ("ask", 60, "media", "play", TUNE), ("wait", 6), ("ipc", "media", "dismiss"), ("wait", 5)]),
    "clip-photo-editor": clip("clip-photo-editor", ("wait", .7), ("glide", 1456, 464, .7), ("drag", 1469, 464, .9), ("glide", 1376, 288, .5), ("wait", .05), ("click",), ("wait", .15),
                              ("glide", 1455, 357, .35), ("drag", 1499, 357, 1.1), ("glide", 1455, 432, .35), ("drag", 1473, 432, .8), ("glide", 1500, 560, .6), ("wait", 1.6),
                              *[x for _ in range(3) for x in (("ipc", "viewer", "undo"), ("wait", .5))], ("glide", 1338, 288, .8), ("click",), ("wait", .1), ("glide", 1400, 900, .7), ("wait", .5),
                              geom=MID, start=[("ipc", "nyxus", "viewer"), ("wait", 2), ("ipc", "viewer", "at", PICS + "Giant.jpg"), ("wait", 2), ("ipc", "viewer", "mode", "edit"), ("wait", 1), ("win", 1280, 800), ("wait", 2),
                                               ("move", 1338, 288), ("click",), ("wait", .5), ("move", 1400, 900), ("wait", 1), ("pointer", "on"), ("wait", .5)]),
})
for _f in ("signature", "twin-moons", "velvet-nebula", "horizon-crescent", "pillars", "black-hole", "spiral-galaxy", "supernova-veil", "cosmos-v2", "banded-giant",
           "glass-bridge", "ringed-eclipse"):
    PLAN["craft-wall-" + _f] = ("wall", "hypr/walls/nyxus-%s-4k.png" % _f)
PLAN["shot-boot"] = ("copy", "boot/plymouth/nyxus-earth/grub-splash.jpg")
# made from a file of the same set, the new one in --out if it is there: take that one first
PLAN["social-cover"] = ("made", "shot-desktop-wide.jpg")
PLAN["moving-settings"] = ("made", "clip-settings-walk.mp4")


def made(name, src, tree, out):
    """The share picture (1280x640, the name over a desktop as wide as the picture) and the README's moving picture (1000 px wide)."""
    from PIL import Image, ImageDraw, ImageFont
    if name == "moving-settings":
        dst = out / (name + ".webp")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(src), "-an", "-map_metadata", "-1", "-vf", "fps=8,scale=1000:-2:flags=lanczos", "-c:v", "libwebp_anim",
                        "-lossless", "0", "-quality", "82", "-compression_level", "6", "-loop", "0", str(dst)], check=True)
        return "ok" if dst.stat().st_size < 5 * 1000 * 1000 else "over 5 MB"
    im = Image.open(src).convert("RGB").resize((1280, 640), Image.LANCZOS)
    pen = ImageDraw.Draw(im)
    for text, size, weight, top in (("VERSION 2.0", 28, 400, 146), ("NYXUS SUXYN", 78, 700, 186), ("A GLASS DESKTOP ON ARCH LINUX", 28, 400, 300)):
        face = ImageFont.truetype(str(tree / "fonts" / "nyxus" / "Orbitron.ttf"), size)
        face.set_variation_by_axes([weight])
        pen.text((78, top), text, font=face, fill=(255, 255, 255))
    im.save(out / (name + ".png"), optimize=True)
    return "ok"



def joined(film, kept, dst):
    """Only the parts a row marked with "keep", one fading into the next: this session has no graphics card to itself, and a page
    that is still loading is not how the desktop looks."""
    fade, parts, at = 0.3, [], 0.0
    cut = "".join("[0:v]trim=%.2f:%.2f,setpts=PTS-STARTPTS,fps=30,settb=1/30[p%d];" % (t, t + d, i) for i, (t, d) in enumerate(kept))
    last = "p0"
    for i, (t, d) in enumerate(kept[1:], 1):
        at += kept[i - 1][1] - fade
        parts.append("[%s][p%d]xfade=transition=fade:duration=%.2f:offset=%.2f[x%d]" % (last, i, fade, at, i))
        last = "x%d" % i
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(film), "-filter_complex", cut + ";".join(parts), "-map", "[%s]" % last,
                    "-c:v", "libx264", "-preset", "fast", "-crf", "12", "-pix_fmt", "yuv420p", "-color_range", "tv", str(dst)], check=True)


def finish(n, name, kind, out, log):
    from PIL import Image
    if kind == "jpg":
        src = n / "out" / (name + ".png")
        if not src.is_file():
            return "no picture"
        im = Image.open(src).convert("RGB")
        w = STILL.get(name, 1600)           # taken at twice the pixels and brought down to what a page needs: sharp on a dense screen too
        if name in STILL and im.width < w:
            return "TOO SMALL: %d wide, not %d (the screen did not become sharp)" % (im.width, w)
        im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS) if im.width > w else im
        im.save(out / (name + ".jpg"), quality=88, optimize=True)     # no metadata is written
        return "ok"
    raw = n / "out" / (name + ".raw.mp4")
    if not raw.is_file():
        return "no clip"
    # wf-recorder writes the 16..235 of a film and marks it 0..255, so a player shows black as dark grey (#101010). The mark is
    # put right first, and the finished clip says what it holds: black is 0, as on the desktop.
    film = n / "out" / (name + ".film.mp4")
    # wf-recorder makes its YUV with the BT.601 matrix and says so nowhere: read as BT.709 every wine tone would lean to orange
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(raw), "-c", "copy", "-bsf:v", "h264_metadata=video_full_range_flag=0", str(film)], check=True)
    kept = [tuple(float(x) for x in str(got).split()) for st, got in log.get("steps", []) if st[0] == "keep"]
    if len(kept) > 1:
        joined(film, kept, n / "out" / (name + ".joined.mp4"))
        film = n / "out" / (name + ".joined.mp4")
    for crf in (24, 28, 32, 36, 40):
        dst = out / (name + ".mp4")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(film), "-an", "-map_metadata", "-1", "-vf", "scale='min(%d,iw)':-2:in_color_matrix=bt601:out_color_matrix=bt709,fps=30" % WIDE.get(name, 1280), "-c:v", "libx264",
                        "-preset", "slow", "-crf", str(crf), "-pix_fmt", "yuv420p", "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", str(dst)], check=True)
        if dst.stat().st_size <= 1000 * 1000:
            return "ok crf %d" % crf
    return "over 1 MB"


def main():
    ap = argparse.ArgumentParser(description="Take the pictures and clips of docs/PICTURES.md from a tree, in a sealed demo session.")
    ap.add_argument("--tree", help="the checkout the pictures are of")
    ap.add_argument("--out", help="the folder the files go to")
    ap.add_argument("--hyprland", default="/usr", help="the folder that holds bin/Hyprland (default /usr)")
    ap.add_argument("--only", default="", help="take only these rows (names without ending, comma separated)")
    ap.add_argument("--list", action="store_true", help="print the rows this script takes, and the rows of PICTURES.md it does not")
    ap.add_argument("--keep", action="store_true", help="keep each session's folder (its logs) and print where it is")
    ap.add_argument("--show", action="store_true", help="with --keep: also write down everything the desktop can be asked to do")
    a = ap.parse_args()
    rows = re.findall(r"^\| `([a-z0-9-]+)\.(?:jpg|png|mp4)` \|", (REPO / "docs" / "PICTURES.md").read_text(encoding="utf-8"), re.M)
    if a.list:
        print("takes:    " + " ".join(sorted(PLAN)))
        print("does not: " + " ".join(sorted(n for n in rows if n not in PLAN)))
        print("no row:   " + " ".join(sorted(n for n in PLAN if n not in rows)))
        return 0
    if not a.tree or not a.out:
        ap.error("--tree and --out are needed")
    need("bwrap", "cage", "qs", "grim", "wf-recorder", "ffmpeg")
    tree, out = pathlib.Path(a.tree).resolve(), pathlib.Path(a.out).resolve()
    if not (tree / "quickshell" / "shell.qml").is_file():
        sys.exit("take-pictures: no desktop in " + str(tree))
    if not (pathlib.Path(a.hyprland) / "bin" / "Hyprland").is_file():
        sys.exit("take-pictures: no bin/Hyprland in " + a.hyprland)
    out.mkdir(parents=True, exist_ok=True)
    bad = 0
    for name in (a.only.split(",") if a.only else sorted(PLAN)):
        if name not in PLAN:
            print("%-28s not a row of this script" % name)
            bad += 1
            continue
        kind, steps = PLAN[name]
        if kind == "wall":
            from PIL import Image
            Image.open(tree / steps).convert("RGB").resize((960, 600), Image.LANCZOS).save(out / (name + ".jpg"), quality=86, optimize=True)
            print("%-28s ok" % name, flush=True)
            continue
        if kind == "made":
            src = next((d / steps for d in (out, REPO / "docs" / "assets") if (d / steps).is_file()), None)
            print("%-28s %s" % (name, made(name, src, tree, out) if src else "no " + steps), flush=True)
            continue
        if kind == "copy":
            shutil.copyfile(tree / steps, out / (name + ".jpg"))
            print("%-28s ok" % name, flush=True)
            continue
        n, log = session(tree, a.hyprland, steps, a.keep, show=a.show, parts=name in PARTS)
        res = finish(n, name, kind, out, log) if not log.get("error") else "session failed: " + log["error"][-300:]
        late = [" ".join(str(x) for x in st[1:4]) for st, got in log.get("steps", []) if str(got).strip() == "loading"]
        late += [str(got) for st, got in log.get("steps", []) if st[0] in ("win", "shotwin") and "did not become" in str(got)]
        if late and res.startswith("ok"):       # the picture was taken, but of an app that never did what the row asked
            res = "NOT AS ASKED, not loaded or not sized: " + "; ".join(late)
        print("%-28s %s%s" % (name, res, "   " + str(n) if a.keep else ""), flush=True)
        bad += not res.startswith("ok")
        if not a.keep:
            shutil.rmtree(n, ignore_errors=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
