#!/usr/bin/env python3
"""Regression tests for the round-2 verify defects of nyxus-accesskeys (m-42). python3 -I this file [TREE].

Never opens /dev/input or /dev/uinput: devices are pipes or empty files, every ioctl is faked, the virtual
keyboard is a recording sink, Uinput itself is replaced, and the only real daemons started (D1 stop, D5 signals)
run with every switch off, so they never scan a device or open uinput. Each test names the defect it covers."""
import os, sys, json, struct, tempfile, threading, time, errno, signal, subprocess, inspect
TREE = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SCRIPT = os.path.join(TREE, "scripts", "nyxus_accesskeys.py")
sys.path.insert(0, os.path.join(TREE, "scripts"))
WORK = tempfile.mkdtemp(prefix="ak-r2-", dir=os.environ.get("TMPDIR") or None)
os.environ["XDG_RUNTIME_DIR"] = WORK            # never the real session's pidfile
os.environ["XDG_CONFIG_HOME"] = os.path.join(WORK, "cfg")
os.environ.pop("WAYLAND_DISPLAY", None)
import nyxus_accesskeys as A

GRABS = []                                       # (fd, 1|0)
HELD = {}                                        # fd -> set of held key codes (EVIOCGKEY answer)
IDS = {}                                         # fd -> (bus, vendor, product, version)
NAMES = {}
EVIOCGKEY = A._ioc_read(0x18, 96); EVIOCGID = A._ioc_read(0x02, 8)
def fake_ioctl(fd, req, arg=0, *a):
    if req == A.EVIOCGRAB:
        GRABS.append((fd, arg)); return 0
    if req == A._ioc_read(0x06, 256):
        n = NAMES.get(fd, b"AT Translated Set 2 keyboard"); arg[:len(n)] = n; return 0
    if req == A._ioc_read(0x20 + A.EV_KEY, 96):
        for k in range(1, 256): arg[k // 8] |= 1 << (k % 8)
        return 0
    if req == EVIOCGKEY:
        for k in HELD.get(fd, ()): arg[k // 8] |= 1 << (k % 8)
        return 0
    if req == EVIOCGID:
        arg[:8] = struct.pack("HHHH", *IDS.get(fd, (0x11, 0x0001, 0x0001, 0xab83))); return 0
    raise OSError(errno.ENOTTY, "fake")
A.fcntl.ioctl = fake_ioctl
class NoUinput:
    def __init__(self): raise OSError(errno.EACCES, "tests never open /dev/uinput")
A.Uinput = NoUinput

res = []
def check(name, cond):
    res.append(bool(cond)); print(("PASS " if cond else "FAIL ") + name, flush=True)
def guarded(name, fn):
    try:
        fn()
    except Exception as e:                       # an old tree without the feature fails, it does not crash the run
        check("%s (raised %r)" % (name, e), False)

class Sink:
    def __init__(s): s.ev = []; s.closed = False
    def emit(s, c, v): s.ev.append((c, v))
    def close(s): s.closed = True
def send(w, code, val):
    os.write(w, struct.pack(A.EVFMT, 0, 0, A.EV_KEY, code, val) + struct.pack(A.EVFMT, 0, 0, A.EV_SYN, 0, 0))
def start(settings):
    d = tempfile.mkdtemp(dir=WORK); sp = os.path.join(d, "settings.json"); evd = os.path.join(d, "input"); os.mkdir(evd)
    with open(sp, "w") as f: json.dump(settings, f)
    r, w = os.pipe(); os.set_blocking(r, False)
    dm = A.Daemon(settings_file=sp, event_dir=evd); dm.devs["fake"] = r; sink = Sink(); dm.ui = sink
    th = threading.Thread(target=dm.loop, daemon=True); th.start(); time.sleep(1.2)
    return dm, th, r, w, sink, sp
def settings_of(sp):
    with open(sp) as f: return json.load(f)
def ungrabbed(r): return (r, 0) in GRABS
def down_after(ev):
    down = set()
    for c, v in ev:
        if v == 1: down.add(c)
        elif v == 0: down.discard(c)
    return down

# ---- D1: escape chord, Right Shift 8 s, watchdog, stop ----------------------------------------------------
def d1_chord():
    GRABS.clear()
    dm, th, r, w, sink, sp = start({"slow_keys": True, "slow_keys_ms": 2000, "bounce_keys": True, "bounce_keys_ms": 2000,
                                    "sticky_keys": True, "theme_name": "keep-me"})
    send(w, 42, 1); send(w, 54, 1); send(w, 1, 1); time.sleep(0.5)
    check("D1 chord held 0.5 s: nothing yet (needs 1 s)", not ungrabbed(r))
    time.sleep(0.9)
    s = settings_of(sp)
    check("D1 LShift+RShift+Esc held 1 s (slow 2000 + bounce 2000 on): keyboard ungrabbed", ungrabbed(r) and not dm.devs)
    check("D1 ...the three switches are written false, other settings kept",
          s.get("sticky_keys") is False and s.get("slow_keys") is False and s.get("bounce_keys") is False and s.get("theme_name") == "keep-me")
    check("D1 ...the virtual keyboard released every key it held, then went away", sink.closed and not down_after(sink.ev))
    check("D1 ...the settings file was replaced atomically (no temp file left)", os.listdir(os.path.dirname(sp)) == ["settings.json", "input"]
          or sorted(os.listdir(os.path.dirname(sp))) == ["input", "settings.json"])
    dm.stop = True; th.join(3)
guarded("D1 chord", d1_chord)

def d1_rshift():
    GRABS.clear()
    dm, th, r, w, sink, sp = start({"slow_keys": True, "slow_keys_ms": 2000})
    send(w, 54, 1); time.sleep(7.0)
    check("D1 Right Shift alone held 7 s: still filtering", not ungrabbed(r))
    time.sleep(1.5)
    check("D1 Right Shift alone held 8 s: ungrabbed + switches off", ungrabbed(r) and settings_of(sp).get("slow_keys") is False)
    dm.stop = True; th.join(3)
guarded("D1 rshift", d1_rshift)

def d1_watchdog():
    GRABS.clear()
    dm, th, r, w, sink, sp = start({"slow_keys": True, "slow_keys_ms": 2000})
    for i in range(16):
        try:
            send(w, 30 + (i % 5), 1); time.sleep(0.03); send(w, 30 + (i % 5), 0); time.sleep(0.1)
        except BrokenPipeError:              # the daemon already let go of this "keyboard"
            break
    time.sleep(0.4)
    check("D1 watchdog: 16 taps eaten by slow keys (0 out) -> ungrabbed + switches off",
          ungrabbed(r) and settings_of(sp).get("slow_keys") is False)
    dm.stop = True; th.join(3)
guarded("D1 watchdog", d1_watchdog)

def d1_no_false_watchdog():
    GRABS.clear()
    dm, th, r, w, sink, sp = start({"sticky_keys": True, "bounce_keys": True, "bounce_keys_ms": 100})
    for i in range(30):
        send(w, 30 + (i % 8), 1); time.sleep(0.02); send(w, 30 + (i % 8), 0); time.sleep(0.05)
    send(w, 42, 1); send(w, 54, 1); time.sleep(0.3); send(w, 42, 0); send(w, 54, 0)     # both Shifts, no Esc
    send(w, 54, 1); send(w, 30, 1); send(w, 30, 0); time.sleep(0.2); send(w, 54, 0)      # Shift+A, short
    time.sleep(0.5)
    check("D1 no false trip: 30 typed keys, both Shifts without Esc, Shift+A -> still filtering", not ungrabbed(r) and dm.devs)
    dm.stop = True; th.join(3)
guarded("D1 no false trip", d1_no_false_watchdog)

def env_for_child():
    d = tempfile.mkdtemp(dir=WORK); os.makedirs(os.path.join(d, "cfg", "nyxus"))
    with open(os.path.join(d, "cfg", "nyxus", "settings.json"), "w") as f: json.dump({}, f)   # every switch off
    e = dict(os.environ, XDG_RUNTIME_DIR=d, XDG_CONFIG_HOME=os.path.join(d, "cfg")); e.pop("WAYLAND_DISPLAY", None)
    return d, e
def child(e):
    p = subprocess.Popen([sys.executable, "-I", SCRIPT, "run"], env=e, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    time.sleep(0.8); return p
def state(pid):
    try:
        with open("/proc/%d/stat" % pid) as f: return f.read().rsplit(")", 1)[1].split()[0]
    except OSError: return "gone"

def d1_stop():
    d, e = env_for_child(); p = child(e)
    rc = subprocess.run([sys.executable, "-I", SCRIPT, "stop"], env=e, capture_output=True, text=True, timeout=10)
    try: p.wait(3)
    except subprocess.TimeoutExpired: pass
    check("D1 'nyxus-accesskeys stop' exits 0 and the daemon is gone, pidfile removed (rc=%d, daemon %s)" % (rc.returncode, state(p.pid)),
          rc.returncode == 0 and p.poll() is not None and not os.path.exists(os.path.join(d, "nyxus-accesskeys.pid")))
    if p.poll() is None: p.kill(); p.wait()
guarded("D1 stop", d1_stop)

# ---- D3: security keys and virtual keyboards are never grabbed ---------------------------------------------
def d3():
    sig = inspect.signature(A.is_keyboard).parameters
    cases = [("AT Translated Set 2 keyboard", (0x11, 0x0001, 0x0001, 0xab83), (), True),
             ("USB Keyboard", (0x03, 0x046d, 0xc31c, 0x0110), (), True),
             ("HID 1050:0407", (0x03, 0x1050, 0x0407, 0x0110), (), False),            # YubiKey, generic name
             ("Yubico YubiKey OTP+FIDO+CCID", (0x03, 0x1050, 0x0407, 0x0110), (), False),
             ("ydotoold virtual device", (0x06, 0x2333, 0x6666, 0x0001), (), False),    # BUS_VIRTUAL (any uinput)
             ("Nitrokey Nitrokey 3", (0x03, 0x20a0, 0x42b2, 0x0100), (), False),
             ("Logitech K380", (0x05, 0x046d, 0xb342, 0x0001), ("k380",), False)]          # accesskeys_skip
    for name, ident, skip, want in cases:
        fd = os.open(WORK, os.O_RDONLY); IDS[fd] = ident
        try:
            got = A.is_keyboard(fd, name, skip) if "skip" in sig else (A.is_keyboard(fd, name) if not skip else None)
        finally:
            os.close(fd); IDS.pop(fd, None)
        check("D3 is_keyboard(%s, bus 0x%02x vendor 0x%04x%s) == %s" % (name, ident[0], ident[1], ", skip k380" if skip else "", want), got is want)
guarded("D3", d3)

# ---- D4: never grab a keyboard while a key on it is held ---------------------------------------------------
def d4():
    d = tempfile.mkdtemp(dir=WORK); evd = os.path.join(d, "input"); os.mkdir(evd)
    open(os.path.join(evd, "event0"), "w").close()
    dm = A.Daemon(settings_file=os.path.join(d, "s.json"), event_dir=evd)
    real_open = A.os.open; fds = []
    def op(p, fl, *a):
        fd = real_open(p, fl, *a)
        if p.endswith("event0"): fds.append(fd); HELD[fd] = HELD_NOW
        return fd
    global HELD_NOW
    HELD_NOW = {30}; GRABS.clear(); A.os.open = op
    try:
        dm.scan()
        check("D4 'a' held at grab time: the keyboard is NOT grabbed yet", not [g for g in GRABS if g[1] == 1] and not dm.devs)
        check("D4 ...and a re-check is scheduled within 0.1 s", getattr(dm, "rescan_at", None) is not None
              and dm.rescan_at - time.monotonic() <= 0.1)
        HELD_NOW = set(); dm.scan()
        check("D4 all keys up: grabbed on the next pass", [g for g in GRABS if g[1] == 1] and dm.devs)
    finally:
        A.os.open = real_open
        for fd in dm.devs.values(): os.close(fd)
HELD_NOW = set()
guarded("D4", d4)

# ---- D5: job-control stops are ignored, SIGHUP cleans up ---------------------------------------------------
def d5():
    d, e = env_for_child(); p = child(e)
    try:
        os.kill(p.pid, signal.SIGTSTP); time.sleep(0.4)
        st = state(p.pid)
        check("D5 SIGTSTP (Ctrl+Z) does not stop the daemon (state %s)" % st, st not in ("T", "t", "gone"))
        os.kill(p.pid, signal.SIGCONT); os.kill(p.pid, signal.SIGHUP)
        try: p.wait(3)
        except subprocess.TimeoutExpired: pass
        check("D5 SIGHUP: clean exit (rc %s) and the pidfile is removed" % p.returncode,
              p.returncode == 0 and not os.path.exists(os.path.join(d, "nyxus-accesskeys.pid")))
    finally:
        if p.poll() is None:
            os.kill(p.pid, signal.SIGCONT); p.kill(); p.wait()
guarded("D5", d5)

# ---- hold-fixes -------------------------------------------------------------------------------------------
def hf1():
    ks = A.virtual_key_codes()
    check("HF1 virtual keyboard declares 530, 659, 660 and no mouse/joystick buttons",
          all(k in ks for k in (530, 659, 660)) and not any(0x110 <= k <= 0x12f for k in ks))
guarded("HF1", hf1)

def hf2():
    f = A.AccessFilter(); f.configure(False, False, 300, True, 500)
    f.feed(0, 30, 1); f.feed(0.05, 30, 0); f.feed(0.10, 30, 1)
    f.configure(False, False, 300, False, 500); f.feed(0.15, 30, 0)
    f.configure(False, False, 300, True, 500)
    check("HF2 bounce off/on with a bounced key held: a later tap is press+release", f.feed(5, 30, 1) + f.feed(5.1, 30, 0) == [(30, 1), (30, 0)])
guarded("HF2", hf2)

def hf3():
    d = tempfile.mkdtemp(dir=WORK); sp = os.path.join(d, "s.json"); evd = os.path.join(d, "input"); os.mkdir(evd)
    with open(sp, "w") as f: json.dump({"sticky_keys": True}, f)
    r, w = os.pipe(); dm = A.Daemon(settings_file=sp, event_dir=evd); dm.devs["fake"] = r; dm.ui = Sink()
    GRABS.clear(); dm.poll_settings(0.0)
    with open(sp, "w") as f: f.write('{"sticky_ke')            # caught mid-write ...
    dm.poll_settings(1.0)
    with open(sp, "w") as f: json.dump({"sticky_keys": True}, f)   # ... finished a moment later
    dm.poll_settings(1.1)
    check("HF3 a settings.json read half-written once does not drop the grab (no flap)", not ungrabbed(r) and dm.devs)
    with open(sp, "w") as f: f.write('{"broken')
    for t in (2.0, 2.1, 2.2): dm.poll_settings(t)
    check("HF3 ...but a file that stays broken still fails open (3 reads, ~0.2 s)", ungrabbed(r) and not dm.devs)
    os.close(w)
guarded("HF3", hf3)

def hf10_unplug():
    GRABS.clear()
    dm, th, r, w, sink, sp = start({"bounce_keys": True})
    send(w, 30, 1); time.sleep(0.2)
    real_read = A.os.read
    def bad(fd, n):
        if fd == r: raise OSError(errno.ENODEV, "gone")
        return real_read(fd, n)
    A.os.read = bad; send(w, 31, 1); time.sleep(0.4); A.os.read = real_read
    check("unplug with 'a' held: the virtual keyboard gets 'a' released (no stuck key)", (30, 0) in sink.ev and "fake" not in dm.devs)
    dm.stop = True; th.join(3)
guarded("unplug", hf10_unplug)

def hf10_dropped():
    dm = A.Daemon(settings_file=os.path.join(WORK, "none.json"), event_dir=WORK)
    sink = Sink(); dm.ui = sink; dm.apply(A.read_settings(os.path.join(WORK, "none.json")))
    fd = os.open(WORK, os.O_RDONLY)
    try:
        dm.handle(fd, [(A.EV_KEY, 30, 1), (A.EV_SYN, 0, 0)], 0.0)
        HELD[fd] = set()                                       # the release itself was lost in the overflow
        dm.handle(fd, [(A.EV_SYN, 3, 0), (A.EV_KEY, 31, 1), (A.EV_SYN, 0, 0)], 0.1)
    finally:
        os.close(fd); HELD.pop(fd, None)
    check("HF10 SYN_DROPPED: resync releases the key whose release was lost, drops the partial packet",
          sink.ev == [(30, 1), (30, 0)])
guarded("HF10", hf10_dropped)

# ---- D6: service mode (want file) and the session mirror ---------------------------------------------------
def d6():
    d = tempfile.mkdtemp(dir=WORK); want = os.path.join(d, "want"); stdir = os.path.join(d, "state"); os.mkdir(stdir)
    sp = os.path.join(d, "settings.json")
    with open(sp, "w") as f: json.dump({"sticky_keys": True, "slow_keys": True, "other": 1}, f)
    m = A.Mirror(settings_file=sp, want_file=want, state_dir=stdir); m.step()
    s, st = A.WantSource(want).read()
    check("D6 session mirror copies the switches into the want file", st == "ok" and s["sticky"] and s["slow"])
    old = time.time() - 60; os.utime(want, (old, old))
    s, st = A.WantSource(want).read()
    check("D6 a want file not touched for 30 s (session gone) reads as all off", st == "stale" and not A.any_on(s))
    m.step(); os.utime(want, (old, old)); m.step()
    check("D6 the mirror touches the want file every 10 s while the session lives", A.WantSource(want).read()[1] == "ok")
    # escape reported by the service -> the mirror switches settings.json off
    dm = A.Daemon(want_file=want, state_dir=stdir, event_dir=d); dm.cur = A.read_settings(sp); dm.trip("test escape")
    m.step()
    s2 = settings_of(sp)
    check("D6 escape in service mode: the service stamps it, the session switches the three settings off (others kept)",
          s2["sticky_keys"] is False and s2["slow_keys"] is False and s2["bounce_keys"] is False and s2["other"] == 1)
    m.step(); s3, _ = A.WantSource(want).read()
    check("D6 ...and the want file follows (all off), the stamp is acknowledged once", not A.any_on(s3) and m.ack)
    m2 = A.Mirror(settings_file=sp, want_file=want, state_dir=stdir)
    with open(sp, "w") as f: json.dump({"sticky_keys": True}, f)
    m2.step()
    check("D6 a restarted session does not re-apply an old escape", settings_of(sp)["sticky_keys"] is True)
guarded("D6", d6)

print("SUMMARY: %d/%d" % (sum(res), len(res)))
sys.exit(0 if all(res) else 1)
