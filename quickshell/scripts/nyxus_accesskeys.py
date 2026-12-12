#!/usr/bin/env python3
"""nyxus-accesskeys: sticky keys, slow keys and bounce keys for Hyprland (m-42).

Why this exists: Hyprland 0.56.2 (and 0.57) has no AccessX layer, libinput has none and xkbcommon has none
(checked 2026-12-11: nothing in `hyprctl descriptions`, nothing in the Hyprland binary). The only honest way
to get the three Windows/macOS switches is a keyboard filter below the compositor: this daemon grabs the
physical keyboards (EVIOCGRAB), runs every key event through the filter, and re-emits the result on one
uinput keyboard that Hyprland sees as an ordinary keyboard.

How it runs (r2, verify D6): as the SYSTEM service nyxus-accesskeys.service, under its own dynamic user in the
`input` and `nyxus-uinput` groups. The signed-in user is never given read access to the keyboards (no uaccess
rule), so no program the user runs can log keystrokes through this feature. The session side
(`nyxus-accesskeys session`, started from Hyprland) copies the five settings from ~/.config/nyxus/settings.json
into /run/nyxus-accesskeys/want, which the service reads. `nyxus-accesskeys run` without --want is the same
daemon reading settings.json directly (development and tests only).

Safety (lockout-class):
  * It grabs NOTHING while all three switches are off (the default), and never grabs a security key (YubiKey and
    other tokens), a virtual (uinput) keyboard, or a keyboard on which a key is held down at that moment.
  * If it crashes or is killed the kernel drops every grab at once and the real keyboards come straight back.
    Every exit path (exceptions, SIGTERM/SIGINT/SIGHUP) runs release_all(); job-control stops are ignored.
  * ESCAPE, read from the raw keys before any filtering: Left Shift + Right Shift + Esc held 1 s, or Right Shift
    held alone 8 s (the Windows FilterKeys convention). It ungrabs everything, releases every key and switches
    sticky_keys/slow_keys/bounce_keys off in settings.json.
  * WATCHDOG: 15 or more key presses in 10 s with nothing at all coming out of the filter is treated as a
    lockout and handled exactly like the escape.
  * `nyxus-accesskeys stop` stops it at once (SIGTERM to the session daemon; all-off to the system service).

Settings keys (settings.json, re-read every second, so no restart on change):
  sticky_keys (bool, false)   slow_keys (bool, false)    slow_keys_ms (int, 300, 100..2000)
  bounce_keys (bool, false)   bounce_keys_ms (int, 500, 100..2000)
  accesskeys_skip (list of name parts, optional): keyboards whose name contains one of these are never grabbed.

The filter (class AccessFilter) is pure: events in, events out, the clock is passed in, so every rule is
unit-tested without a device (tests/test-accesskeys.py).
"""
import json, os, re, struct, sys, time, select, fcntl, errno, signal, collections, stat

# ---- linux/input-event-codes.h values we need --------------------------------------------------------------
EV_SYN, EV_KEY, EV_MSC, EV_LED, EV_REP = 0, 1, 4, 17, 20
KEY_ESC, KEY_LEFTCTRL, KEY_LEFTSHIFT, KEY_RIGHTSHIFT, KEY_LEFTALT = 1, 29, 42, 54, 56
SYN_REPORT, SYN_DROPPED = 0, 3
KEY_RIGHTCTRL, KEY_RIGHTALT, KEY_LEFTMETA, KEY_RIGHTMETA = 97, 100, 125, 126
MODIFIERS = frozenset({KEY_LEFTCTRL, KEY_RIGHTCTRL, KEY_LEFTSHIFT, KEY_RIGHTSHIFT, KEY_LEFTALT, KEY_RIGHTALT,
                       KEY_LEFTMETA, KEY_RIGHTMETA})
# keys that must never be delayed or latched by slow/sticky: none (a keyboard-only user needs them all), but
# lock keys are toggles with no held state worth filtering.
RELEASE, PRESS, REPEAT = 0, 1, 2


class AccessFilter:
    """Pure AccessX filter. feed(now, code, value) -> list of (code, value); tick(now) -> list of (code, value).
    now is seconds (float). Order of the stages: bounce -> slow -> sticky."""

    def __init__(self):
        self.sticky = False
        self.slow = False
        self.slow_s = 0.3
        self.bounce = False
        self.bounce_s = 0.5
        # bounce: code -> time of last release that was ACCEPTED (delivered)
        self._last_up = {}
        self._bounced = set()          # presses swallowed by bounce keys (their release is swallowed too)
        # slow: code -> time the press began, not yet accepted
        self._pending = {}
        self._accepted = set()         # keys whose press has been delivered downstream of slow
        # sticky
        self._down = set()             # modifiers physically held (as seen by the sticky stage)
        self._used = set()             # modifiers that were held while another key was pressed
        self._latched = set()          # latched until the next ordinary key
        self._locked = set()           # locked (double tap) until tapped again
        self._tapped_once = {}         # code -> time of lone tap, for double-tap detect (lock)
        self._suppress_up = set()      # modifier releases we swallow because they became latched/locked

    # -- configuration ------------------------------------------------------------------------------------
    def configure(self, sticky, slow, slow_ms, bounce, bounce_ms):
        """Apply new settings. Returns events needed to leave a clean state (release latched modifiers when
        sticky is turned off)."""
        out = []
        if self.sticky and not sticky:
            for c in sorted(self._latched | self._locked):
                out.append((c, RELEASE))
            self._latched.clear(); self._locked.clear(); self._suppress_up.clear(); self._tapped_once.clear()
        if self.slow and not slow:
            self._pending.clear()
        if self.bounce and not bounce:               # HF2: a stale 'bounced' mark would eat a later release
            self._bounced.clear(); self._last_up.clear()
        self.sticky, self.slow, self.bounce = bool(sticky), bool(slow), bool(bounce)
        self.slow_s = max(0.05, float(slow_ms) / 1000.0)
        self.bounce_s = max(0.05, float(bounce_ms) / 1000.0)
        return out

    @property
    def active(self):
        return self.sticky or self.slow or self.bounce

    def state(self):
        return {"latched": sorted(self._latched), "locked": sorted(self._locked),
                "pending": sorted(self._pending), "held": sorted(self._accepted)}

    # -- stages -------------------------------------------------------------------------------------------
    def feed(self, now, code, value):
        out = []
        for c, v in self._bounce(now, code, value):
            for c2, v2 in self._slow(now, c, v):
                out.extend(self._sticky(now, c2, v2))
        return out

    def tick(self, now):
        """Call at least every ~20 ms while any slow-key press is pending."""
        out = []
        for code, t0 in sorted(self._pending.items(), key=lambda kv: kv[1]):
            if now - t0 >= self.slow_s:
                del self._pending[code]
                self._accepted.add(code)
                out.extend(self._sticky(now, code, PRESS))
        return out

    def next_deadline(self):
        if not self._pending:
            return None
        return min(self._pending.values()) + self.slow_s

    # bounce keys: a press within bounce_s of the SAME key's last delivered release is ignored (with its release).
    def _bounce(self, now, code, value):
        if not self.bounce:
            return [(code, value)]
        if value == PRESS:
            last = self._last_up.get(code)
            if last is not None and now - last < self.bounce_s:
                self._bounced.add(code)
                return []
            return [(code, value)]
        if value == REPEAT:
            return [] if code in self._bounced else [(code, value)]
        # release
        if code in self._bounced:
            self._bounced.discard(code)
            return []
        self._last_up[code] = now
        return [(code, value)]

    # slow keys: a press only counts once held for slow_s; a shorter press never happened.
    def _slow(self, now, code, value):
        if not self.slow:
            return [(code, value)]
        if value == PRESS:
            self._pending[code] = now
            return []
        if value == REPEAT:
            return [(code, value)] if code in self._accepted else []
        if code in self._pending:                # released before it was accepted: forget it, nothing happened
            del self._pending[code]
            return []
        if code in self._accepted:
            self._accepted.discard(code)
            return [(code, value)]
        return [(code, value)]                   # accepted before slow keys was switched on

    # sticky keys
    def _sticky(self, now, code, value):
        if not self.sticky:
            return [(code, value)]
        out = []
        if code in MODIFIERS:
            if value == PRESS:
                if code in self._locked:                         # tap a locked modifier: unlock
                    self._locked.discard(code)
                    self._down.add(code)
                    self._suppress_up.add(code)                  # the release of THIS tap is not delivered twice
                    return [(code, RELEASE)]                     # the lock ends now
                if code in self._latched:                        # second tap: lock it
                    self._latched.discard(code)
                    self._locked.add(code)
                    self._down.add(code)
                    self._suppress_up.add(code)
                    return []                                    # already down downstream
                self._down.add(code)
                self._used.discard(code)
                return [(code, PRESS)]
            if value == REPEAT:
                return []
            # release
            was_down = code in self._down
            self._down.discard(code)
            if code in self._suppress_up:
                self._suppress_up.discard(code)
                return []
            if was_down and code not in self._used and code not in self._locked:
                self._latched.add(code)                          # lone tap: latch (press already delivered)
                return []
            self._used.discard(code)
            return [(code, RELEASE)]
        # ordinary key
        if value == PRESS:
            for m in self._down:
                self._used.add(m)
            return [(code, PRESS)]
        if value == REPEAT:
            return [(code, REPEAT)]
        out.append((code, RELEASE))
        for m in sorted(self._latched):                          # the next key finishes every latched modifier
            out.append((m, RELEASE))
        self._latched.clear()
        return out


# ---- settings ---------------------------------------------------------------------------------------------
SWITCH_KEYS = ("sticky_keys", "slow_keys", "bounce_keys")
OFF = {"sticky": False, "slow": False, "slow_ms": 300, "bounce": False, "bounce_ms": 500, "skip": ()}
WANT_DEFAULT = "/run/nyxus-accesskeys/want"        # written by the session (seat user), read by the service
STATE_DEFAULT = "/run/nyxus-accesskeys-d"           # the service's own RuntimeDirectory (pid, escape stamp)
WANT_STALE_S = 30.0                                 # the session touches `want` every 10 s; older = session gone
BAD_READS_BEFORE_OFF = 3                            # HF3: a half-written file is re-read, not acted on at once
BAD_RETRY_S = 0.08


def settings_path():
    return os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "nyxus", "settings.json")


def parse_settings(d):
    def num(k, dflt):
        try:
            return min(2000, max(100, int(float(d.get(k, dflt)))))
        except (TypeError, ValueError, OverflowError):
            return dflt
    skip = d.get("accesskeys_skip")
    skip = tuple(str(x).strip().lower() for x in skip[:32] if isinstance(x, str) and str(x).strip()) \
        if isinstance(skip, list) else ()
    return {"sticky": d.get("sticky_keys") is True, "slow": d.get("slow_keys") is True,
            "slow_ms": num("slow_keys_ms", 300), "bounce": d.get("bounce_keys") is True,
            "bounce_ms": num("bounce_keys_ms", 500), "skip": skip}


SAFE_READ_MAX = 65536


def read_json_safe(path):
    """Read a small JSON file without ever blocking: O_NONBLOCK|O_NOFOLLOW, regular files only, size-capped.
    A FIFO, device, symlink or oversized file raises ValueError (never a hang while keyboards are grabbed)."""
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_size > SAFE_READ_MAX:
            raise ValueError("not a small regular file")
        return json.loads(os.read(fd, SAFE_READ_MAX + 1).decode("utf-8"))
    finally:
        os.close(fd)


def read_settings_ex(path):
    """-> (settings, status). status: ok | missing | bad. Anything but ok gives the all-off settings."""
    try:
        d = read_json_safe(path)
    except FileNotFoundError:
        return dict(OFF), "missing"
    except (OSError, ValueError):
        return dict(OFF), "bad"
    if not isinstance(d, dict):
        return dict(OFF), "bad"
    return parse_settings(d), "ok"


def read_settings(path=None):
    return read_settings_ex(path or settings_path())[0]


def values(s):
    return (s["sticky"], s["slow"], s["slow_ms"], s["bounce"], s["bounce_ms"], tuple(s["skip"]))


def any_on(s):
    return bool(s["sticky"] or s["slow"] or s["bounce"])


def atomic_write(path, text, mode=None):
    tmp = "%s.tmp-%d" % (path, os.getpid())
    with open(tmp, "w") as f:
        f.write(text); f.flush(); os.fsync(f.fileno())
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, path)


def write_switches_off(path):
    """Turn sticky/slow/bounce keys off in settings.json, keeping every other key. Atomic (tmp + rename).
    Returns True when written. A file that does not parse is left alone (it is never replaced by a stub)."""
    try:
        st = os.stat(path)
        with open(path) as f:
            d = json.load(f)
        if not isinstance(d, dict):
            return False
        for k in SWITCH_KEYS:
            d[k] = False
        atomic_write(path, json.dumps(d, indent=2) + "\n", st.st_mode & 0o7777)
        return True
    except (OSError, ValueError):
        return False


class SettingsSource:
    """User mode: settings.json itself."""
    def __init__(self, path):
        self.path = path

    def read(self):
        return read_settings_ex(self.path)


class WantSource:
    """System-service mode: the session's copy in /run/nyxus-accesskeys/want. Stale (session gone) = off."""
    def __init__(self, path, stale_s=WANT_STALE_S):
        self.path, self.stale_s = path, stale_s

    def read(self):
        try:
            age = time.time() - os.lstat(self.path).st_mtime
        except FileNotFoundError:
            return dict(OFF), "missing"
        except OSError:
            return dict(OFF), "bad"
        if age > self.stale_s:
            return dict(OFF), "stale"
        return read_settings_ex(self.path)


# ---- device layer ------------------------------------------------------------------------------------------
EVFMT = "llHHi"                       # struct input_event on 64-bit linux: timeval(2 longs) type code value
EVSIZE = struct.calcsize(EVFMT)
EVIOCGRAB = 0x40044590
UI_SET_EVBIT, UI_SET_KEYBIT, UI_DEV_CREATE, UI_DEV_DESTROY = 0x40045564, 0x40045565, 0x5501, 0x5502
UI_DEV_SETUP = 0x405c5503
VIRT_NAME = b"Nyxus access keys"
BUS_VIRTUAL = 0x06
VENDOR_YUBICO = 0x1050
SKIP_VENDORS = frozenset({VENDOR_YUBICO})
# security keys type their one-time codes through a keyboard interface; they are never typing keyboards
SKIP_NAME_RE = re.compile(r"yubikey|yubico|nitrokey|onlykey|\bsolo\b|token", re.I)
KEY_MAX = 0x2ff


def _ioc_read(nr, size):
    return (2 << 30) | (size << 16) | (ord("E") << 8) | nr


EVIOCGID = _ioc_read(0x02, 8)         # struct input_id {u16 bustype, vendor, product, version}
EVIOCGKEY = _ioc_read(0x18, 96)       # the keys held down right now (KEY_MAX/8 + 1 bytes)
EVIOCGBIT_KEY = _ioc_read(0x20 + EV_KEY, 96)


def virtual_key_codes():
    """Every keyboard key code the virtual keyboard declares: 1..KEY_MAX (HF1: the internal keyboard sends 530,
    659, 660), minus the BTN_* ranges, which would make udev/libinput class it as a mouse or a joystick."""
    return [k for k in range(1, KEY_MAX + 1) if not (0x100 <= k <= 0x15f or 0x2c0 <= k <= 0x2e7)]


def device_id(fd):
    """(bustype, vendor, product, version) or None."""
    buf = bytearray(8)
    try:
        fcntl.ioctl(fd, EVIOCGID, buf)
    except OSError:
        return None
    return struct.unpack("HHHH", bytes(buf))


def keys_held(fd):
    """Set of key codes held down on this device right now, or None if it cannot be read."""
    buf = bytearray(96)
    try:
        fcntl.ioctl(fd, EVIOCGKEY, buf)
    except OSError:
        return None
    return {i * 8 + b for i, byte in enumerate(buf) if byte for b in range(8) if byte >> b & 1}


def is_keyboard(fd, name, skip=()):
    """True only for a real typing keyboard: has the letter keys, is not our own or any virtual (uinput) device,
    and is not a security key (YubiKey OTP and friends report a full keyboard key set). D3."""
    if name.startswith(VIRT_NAME.decode()):
        return False
    if SKIP_NAME_RE.search(name):
        return False
    low = name.lower()
    if any(s and s in low for s in skip):
        return False
    ident = device_id(fd)
    if ident is None:                 # cannot tell what it is: leave it alone
        return False
    bus, vendor = ident[0], ident[1]
    if bus == BUS_VIRTUAL or vendor in SKIP_VENDORS:
        return False
    buf = bytearray(96)               # KEY_MAX/8 + 1
    try:
        fcntl.ioctl(fd, EVIOCGBIT_KEY, buf)
    except OSError:
        return False
    def has(k): return buf[k // 8] >> (k % 8) & 1
    return all(has(k) for k in (16, 17, 18, 30, 31, 32, 44, 45, 46, 28, 57))  # q w e a s d z x c enter space


class Uinput:
    def __init__(self):
        self.fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        try:
            fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_KEY)
            fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_SYN)
            for k in virtual_key_codes():
                fcntl.ioctl(self.fd, UI_SET_KEYBIT, k)
            # struct uinput_setup: input_id{bustype,vendor,product,version} char name[80] u32 ff_effects_max
            setup = struct.pack("HHHH80sI", BUS_VIRTUAL, 0x1d6b, 0x0104, 1, VIRT_NAME, 0)
            fcntl.ioctl(self.fd, UI_DEV_SETUP, setup)
            fcntl.ioctl(self.fd, UI_DEV_CREATE)
        except BaseException:
            os.close(self.fd)
            raise

    def emit(self, code, value):
        os.write(self.fd, struct.pack(EVFMT, 0, 0, EV_KEY, code, value))
        os.write(self.fd, struct.pack(EVFMT, 0, 0, EV_SYN, 0, 0))

    def close(self):
        try:
            fcntl.ioctl(self.fd, UI_DEV_DESTROY)
        finally:
            os.close(self.fd)


def parse_events(buf):
    """bytes -> list of (type, code, value) (whole structs only)."""
    out = []
    for off in range(0, len(buf) - EVSIZE + 1, EVSIZE):
        _s, _u, t, c, v = struct.unpack_from(EVFMT, buf, off)
        out.append((t, c, v))
    return out


def run_pipeline(filt, now, events, emit):
    """Feed parsed device events through the filter; non-key events are dropped (SYN is re-made by emit)."""
    for t, c, v in events:
        if t == EV_KEY:
            for oc, ov in filt.feed(now, c, v):
                emit(oc, ov)


def log(msg):
    print("nyxus-accesskeys: " + msg, file=sys.stderr, flush=True)


# ---- the escape and the watchdog (raw keys, before any filtering) -------------------------------------------
ESCAPE_CHORD = frozenset({KEY_LEFTSHIFT, KEY_RIGHTSHIFT, KEY_ESC})
ESCAPE_CHORD_S = 1.0
ESCAPE_RSHIFT_S = 8.0
WATCHDOG_WINDOW_S = 10.0
WATCHDOG_PRESSES = 15


class Guard:
    """Watches the RAW key events (what the hands do, not what the filter lets through). Pure: clock passed in.
    escape(now) -> reason or None; watchdog(now) -> True when the filter has eaten every key for 10 s."""
    def __init__(self):
        self.held = {}                      # code -> time first pressed (raw)
        self.rshift_alone = False
        self.presses = collections.deque()  # raw press times
        self.emits = collections.deque()    # filter output times

    def raw(self, now, code, value):
        if value == PRESS:
            if code not in self.held:
                self.held[code] = now
            self.presses.append(now)
            if code == KEY_RIGHTSHIFT:
                self.rshift_alone = len(self.held) == 1
            else:
                self.rshift_alone = False
        elif value == RELEASE:
            self.held.pop(code, None)
            if code == KEY_RIGHTSHIFT:
                self.rshift_alone = False

    def emitted(self, now):
        self.emits.append(now)

    def reset(self):
        self.held.clear(); self.rshift_alone = False; self.presses.clear(); self.emits.clear()

    def escape(self, now):
        h = self.held
        if ESCAPE_CHORD <= h.keys() and now - max(h[k] for k in ESCAPE_CHORD) >= ESCAPE_CHORD_S:
            return "Left Shift + Right Shift + Esc held 1 s"
        if self.rshift_alone and set(h) == {KEY_RIGHTSHIFT} and now - h[KEY_RIGHTSHIFT] >= ESCAPE_RSHIFT_S:
            return "Right Shift held 8 s"
        return None

    def watchdog(self, now):
        lo = now - WATCHDOG_WINDOW_S
        while self.presses and self.presses[0] < lo:
            self.presses.popleft()
        while self.emits and self.emits[0] < lo:
            self.emits.popleft()
        return len(self.presses) >= WATCHDOG_PRESSES and not self.emits


# ---- the daemon --------------------------------------------------------------------------------------------
class Daemon:
    def __init__(self, settings_file=None, event_dir="/dev/input", want_file=None, state_dir=None):
        self.filt = AccessFilter()
        self.guard = Guard()
        self.settings_file = settings_file or (None if want_file else settings_path())
        self.want_file = want_file
        self.source = WantSource(want_file) if want_file else SettingsSource(self.settings_file)
        self.state_dir = state_dir
        self.event_dir = event_dir
        self.devs = {}                 # path -> fd
        self.raw = {}                  # fd -> {code} held on that device (raw), for unplug / SYN_DROPPED
        self.dropping = set()          # fds between SYN_DROPPED and the next SYN_REPORT
        self.out_down = set()          # keys held down on the virtual keyboard
        self.rejected = {}             # path -> (st_rdev, st_ino) of nodes that are not keyboards (HF4)
        self.rescan_at = None          # D4: a keyboard had a key held; look again shortly
        self.ui = None
        self.stop = False
        self.last_good = None          # HF3
        self.bad_reads = 0
        self.cur = dict(OFF)
        self.suspended = None          # values() at the moment of an escape/watchdog trip; None = not suspended
        self.skip = ()
        self.wayland_sock = None       # HF9 (user mode only)
        self.trips = []                # (reason) log, for tests and `status`

    # -- output --
    def _emit(self, code, value):
        if self.ui:
            self.ui.emit(code, value)
            if value == PRESS:
                self.out_down.add(code)
            elif value == RELEASE:
                self.out_down.discard(code)

    def _emit_filtered(self, code, value):
        self.guard.emitted(time.monotonic())
        self._emit(code, value)

    def apply(self, s):
        for c, v in self.filt.configure(s["sticky"], s["slow"], s["slow_ms"], s["bounce"], s["bounce_ms"]):
            self._emit(c, v)

    # -- devices --
    def scan(self):
        self.rescan_at = None
        try:
            names = sorted(n for n in os.listdir(self.event_dir) if n.startswith("event"))
        except OSError:
            return
        for n in names:
            p = os.path.join(self.event_dir, n)
            if p in self.devs:
                continue
            try:
                st = os.stat(p); key = (st.st_rdev, st.st_ino)
            except OSError:
                continue
            if self.rejected.get(p) == key:
                continue
            try:
                fd = os.open(p, os.O_RDONLY | os.O_NONBLOCK)
            except OSError:
                continue
            nm = bytearray(256)
            try:
                fcntl.ioctl(fd, _ioc_read(0x06, 256), nm)
                name = bytes(nm).split(b"\0")[0].decode("utf-8", "replace")
            except OSError:
                name = ""
            if not is_keyboard(fd, name, self.skip):
                self.rejected[p] = key
                os.close(fd); continue
            held = keys_held(fd)
            if held is None or held:
                # D4: grabbing now would hide the release of a key that is down from the compositor, which then
                # autorepeats it. Wait until every key on this keyboard is up (keyd does the same).
                os.close(fd)
                if held:
                    self.rescan_at = time.monotonic() + 0.05
                continue
            try:
                fcntl.ioctl(fd, EVIOCGRAB, 1)
            except OSError:
                os.close(fd); continue
            self.devs[p] = fd
            self.raw[fd] = set()

    def _drop(self, fd):
        """A keyboard went away: forget it, and finish every key it had down so nothing stays stuck."""
        for p, f in list(self.devs.items()):
            if f == fd:
                del self.devs[p]
        now = time.monotonic()
        for code in sorted(self.raw.pop(fd, ())):
            self.guard.raw(now, code, RELEASE)
            for oc, ov in self.filt.feed(now, code, RELEASE):
                self._emit_filtered(oc, ov)
        self.dropping.discard(fd)
        try:
            os.close(fd)
        except OSError:
            pass

    def handle(self, fd, events, now):
        held = self.raw.setdefault(fd, set())
        for t, c, v in events:
            if t == EV_SYN:
                if c == SYN_DROPPED:
                    # HF10: the kernel buffer overflowed. Drop to the next SYN_REPORT and resync from the
                    # device's real key state, releasing any key we think is down but is not.
                    self.dropping.add(fd)
                    real = keys_held(fd)
                    for code in sorted(held - (real if real is not None else set())):
                        held.discard(code)
                        self.guard.raw(now, code, RELEASE)
                        for oc, ov in self.filt.feed(now, code, RELEASE):
                            self._emit_filtered(oc, ov)
                elif c == SYN_REPORT:
                    self.dropping.discard(fd)
                continue
            if fd in self.dropping or t != EV_KEY:
                continue
            if v == PRESS:
                held.add(c)
            elif v == RELEASE:
                held.discard(c)
            self.guard.raw(now, c, v)
            for oc, ov in self.filt.feed(now, c, v):
                self._emit_filtered(oc, ov)

    def release_all(self):
        # 1. the grabs go first, always: whatever fails after this, the real keyboards already type again
        for p, fd in list(self.devs.items()):
            try:
                fcntl.ioctl(fd, EVIOCGRAB, 0)
            except OSError:
                pass
            try:
                os.close(fd)
            except OSError:
                pass
        self.devs.clear(); self.raw.clear(); self.dropping.clear(); self.rescan_at = None
        self.guard.reset()
        # 2. every key still down on the virtual keyboard comes up, then it goes away
        if self.ui:
            try:
                for c, v in self.filt.configure(False, False, 300, False, 500):
                    self._emit(c, v)
                for c in sorted(self.out_down):
                    self._emit(c, RELEASE)
            except OSError:
                pass
            finally:
                self.out_down.clear()
                ui, self.ui = self.ui, None
                ui.close()
        self.filt = AccessFilter()     # fresh state on the next switch-on (no stale bounce/slow/sticky marks)

    # -- escape / watchdog --
    def trip(self, reason):
        """Escape chord or watchdog: release everything and switch the three settings off. Stays off until the
        settings change (so a failed write still cannot re-grab)."""
        log("%s: releasing every keyboard and switching sticky/slow/bounce keys off" % reason)
        self.trips.append(reason)
        self.suspended = values(self.cur)
        self.release_all()
        if self.want_file:
            # service mode: settings.json is the user's; the session side does the write when it sees this stamp
            if self.state_dir:
                try:
                    atomic_write(os.path.join(self.state_dir, "escape"), "%d %s\n" % (time.time_ns(), reason), 0o644)
                except OSError as e:
                    log("could not write the escape stamp: %s" % e)
        elif not write_switches_off(self.settings_file):
            log("could not write %s; staying off until it changes" % self.settings_file)

    # -- settings poll --
    def poll_settings(self, now):
        """-> seconds until the next poll."""
        s, status = self.source.read()
        nxt = 1.0
        if status == "bad":
            self.bad_reads += 1
            if self.last_good is not None and self.bad_reads < BAD_READS_BEFORE_OFF:
                s, nxt = self.last_good, BAD_RETRY_S     # HF3: likely mid-write; re-read soon, change nothing
            else:
                s = dict(OFF)                              # still bad: fail open
        else:
            self.bad_reads = 0
            self.last_good = s if status == "ok" else None
        self.cur = s
        if self.suspended is not None and values(s) != self.suspended:
            self.suspended = None
        if tuple(s["skip"]) != self.skip:
            self.skip = tuple(s["skip"]); self.rejected.clear()
        want = any_on(s) and self.suspended is None
        if want:
            if self.ui is None:
                try:
                    self.ui = Uinput()
                except OSError as e:               # no virtual keyboard = nothing may be grabbed
                    log("cannot open /dev/uinput (%s); not filtering" % e)
                    self.release_all()
                    return 5.0
            self.apply(s)
            self.scan()
        elif self.devs or self.ui:
            self.release_all()
        return nxt

    def _pidfile(self):
        if self.state_dir:
            return os.path.join(self.state_dir, "pid")
        rt = os.environ.get("XDG_RUNTIME_DIR")
        return os.path.join(rt, "nyxus-accesskeys.pid") if rt else None

    def loop(self, handle_signals=False):
        if handle_signals:
            for sg in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):          # D5: SIGHUP runs cleanup too
                signal.signal(sg, lambda *_: setattr(self, "stop", True))
            for sg in (signal.SIGTSTP, signal.SIGTTIN, signal.SIGTTOU):        # D5: never stop while grabbing
                signal.signal(sg, signal.SIG_IGN)
            if not self.want_file:
                wd = os.environ.get("WAYLAND_DISPLAY"); rt = os.environ.get("XDG_RUNTIME_DIR")
                if wd and rt:
                    sock = wd if os.path.isabs(wd) else os.path.join(rt, wd)
                    self.wayland_sock = sock if os.path.exists(sock) else None
        next_cfg = 0.0
        pidf = self._pidfile()
        if pidf:
            try:
                atomic_write(pidf, str(os.getpid()), 0o644)
            except OSError:
                pidf = None
        try:
            while not self.stop:
                now = time.monotonic()
                if now >= next_cfg:
                    if self.wayland_sock and not os.path.exists(self.wayland_sock):
                        log("the Wayland session ended; exiting")                # HF9
                        break
                    next_cfg = now + self.poll_settings(now)
                if self.rescan_at is not None and now >= self.rescan_at and self.ui is not None:
                    self.scan()
                dl = self.filt.next_deadline()
                timeout = min(0.25, max(0.0, next_cfg - now))
                if dl is not None:
                    timeout = min(timeout, max(0.0, dl - now))
                if self.rescan_at is not None:
                    timeout = min(timeout, max(0.0, self.rescan_at - now))
                if self.guard.held:
                    timeout = min(timeout, 0.1)        # time-based escape needs a look even with no events
                fds = list(self.devs.values())
                r = select.select(fds, [], [], timeout)[0] if fds else (time.sleep(timeout) or [])
                for fd in r:
                    if fd not in self.devs.values():     # dropped or released earlier in this pass
                        continue
                    try:
                        buf = os.read(fd, EVSIZE * 64)
                    except BlockingIOError:
                        continue
                    except OSError as e:
                        if e.errno in (errno.ENODEV, errno.EBADF, errno.EIO):
                            self._drop(fd)
                        continue
                    self.handle(fd, parse_events(buf), time.monotonic())
                now = time.monotonic()
                for c, v in self.filt.tick(now):
                    self._emit_filtered(c, v)
                if self.devs:
                    reason = self.guard.escape(now)
                    if reason is None and self.guard.watchdog(now):
                        reason = "watchdog: %d key presses in 10 s and nothing came out" % len(self.guard.presses)
                    if reason:
                        self.trip(reason)
        finally:
            self.release_all()
            if pidf:
                try:
                    with open(pidf) as f:
                        mine = f.read().strip() == str(os.getpid())
                    if mine:
                        os.unlink(pidf)
                except OSError:
                    pass


# ---- the session side (service mode): settings.json -> /run/nyxus-accesskeys/want ---------------------------
class Mirror:
    """Runs in the user's session. Copies the switches into `want` (atomic), touches it every 10 s so the
    service can tell the session is alive, and when the service reports an escape, switches the three settings
    off in settings.json. On exit (logout, Hyprland gone, SIGTERM) it writes all-off."""
    def __init__(self, settings_file=None, want_file=WANT_DEFAULT, state_dir=STATE_DEFAULT):
        self.settings_file = settings_file or settings_path()
        self.want_file, self.state_dir = want_file, state_dir
        self.stop = False
        self.gen = 0
        self.ack = ""
        self.written = None
        self.last_good = None
        self.bad_reads = 0
        try:
            old = read_json_safe(want_file)
            self.ack = str(old.get("escape_ack", "")); self.gen = int(old.get("gen", 0))
        except (OSError, ValueError, TypeError, AttributeError):
            pass

    def _escape_stamp(self):
        try:
            with open(os.path.join(self.state_dir, "escape")) as f:
                return f.read().strip()
        except OSError:
            return ""

    def step(self):
        stamp = self._escape_stamp()
        if stamp and stamp != self.ack:
            ok = write_switches_off(self.settings_file)
            log("the key filter reported an escape (%s); settings switched off: %s" % (stamp, ok))
            self.ack = stamp
        s, status = read_settings_ex(self.settings_file)
        if status == "bad":
            self.bad_reads += 1
            if self.last_good is not None and self.bad_reads < BAD_READS_BEFORE_OFF:
                s = self.last_good
        else:
            self.bad_reads = 0
            self.last_good = s if status == "ok" else None
        d_before = self.written
        self.write_want_if_changed(s)
        if self.written is d_before:
            # heartbeat by wall-clock file age (the monotonic clock stops in suspend, the service's check does not)
            try:
                if time.time() - os.stat(self.want_file).st_mtime >= 10.0:
                    os.utime(self.want_file)
            except FileNotFoundError:
                self.written = None                 # someone removed it: write it again next step
            except OSError:
                pass

    def write_want_if_changed(self, s):
        d = {"sticky_keys": s["sticky"], "slow_keys": s["slow"], "slow_keys_ms": s["slow_ms"],
             "bounce_keys": s["bounce"], "bounce_keys_ms": s["bounce_ms"], "accesskeys_skip": list(s["skip"]),
             "escape_ack": self.ack}
        if self.written is not None and {k: v for k, v in self.written.items() if k != "gen"} == d:
            return
        self.gen += 1
        out = dict(d, gen=self.gen)
        atomic_write(self.want_file, json.dumps(out) + "\n", 0o644)
        self.written = out

    def loop(self, handle_signals=False, period=0.5):
        sock = None
        if handle_signals:
            for sg in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
                signal.signal(sg, lambda *_: setattr(self, "stop", True))
            wd = os.environ.get("WAYLAND_DISPLAY"); rt = os.environ.get("XDG_RUNTIME_DIR")
            if wd and rt:
                p = wd if os.path.isabs(wd) else os.path.join(rt, wd)
                sock = p if os.path.exists(p) else None
        last_err = None
        try:
            while not self.stop:
                if sock and not os.path.exists(sock):
                    break
                try:
                    self.step(); last_err = None
                except OSError as e:
                    if str(e) != last_err:          # say it once, not twice a second
                        log("session mirror: %s" % e); last_err = str(e)
                time.sleep(period)
        finally:
            try:
                self.write_want_if_changed(dict(OFF))       # leaving the session: the filter goes off
            except OSError:
                pass


# ---- commands ----------------------------------------------------------------------------------------------
def _is_ours(pid):
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            cmd = f.read().replace(b"\0", b" ")
    except OSError:
        return False
    return b"accesskeys" in cmd


def _alive(pid):
    """Running (not gone, not a zombie waiting for its parent to reap it)."""
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] not in ("Z", "X")
    except (OSError, IndexError):
        return False


def cmd_stop(timeout=3.0):
    """D1: stop the filter now. SIGTERM to the session daemon (pidfile), and all-off to the system service."""
    did = []
    rt = os.environ.get("XDG_RUNTIME_DIR")
    pidf = os.path.join(rt, "nyxus-accesskeys.pid") if rt else None
    if pidf and os.path.exists(pidf):
        try:
            with open(pidf) as f:
                pid = int(f.read().strip())
        except (OSError, ValueError):
            pid = 0
        if pid > 1 and pid != os.getpid() and _is_ours(pid):
            try:
                os.kill(pid, signal.SIGTERM)
                t0 = time.monotonic()
                while _alive(pid) and time.monotonic() - t0 < timeout:
                    time.sleep(0.05)
                gone = not _alive(pid)
                did.append("stopped the key filter (pid %d)%s" % (pid, "" if gone else ", still exiting"))
                if not gone:
                    return 1
            except ProcessLookupError:
                pass
            except PermissionError as e:
                print("nyxus-accesskeys stop: %s" % e, file=sys.stderr)
                return 1
    wdir = os.path.dirname(WANT_DEFAULT)
    if os.path.isdir(wdir) and os.access(wdir, os.W_OK):
        try:
            prev = {}
            try:
                prev = read_json_safe(WANT_DEFAULT)
            except (OSError, ValueError):
                pass
            gen = int(prev.get("gen", 0)) + 1 if isinstance(prev, dict) else 1
            ack = str(prev.get("escape_ack", "")) if isinstance(prev, dict) else ""
            atomic_write(WANT_DEFAULT, json.dumps({"sticky_keys": False, "slow_keys": False, "bounce_keys": False,
                                                   "gen": gen, "escape_ack": ack}) + "\n", 0o644)
            did.append("told the key filter service to let go")
        except (OSError, ValueError, TypeError):
            pass
    print("; ".join(did) if did else "the key filter is not running", flush=True)
    return 0


def _opt(argv, name, default):
    if name in argv:
        i = argv.index(name)
        if i + 1 < len(argv):
            return argv[i + 1]
    return default


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "run"
    rest = argv[2:]
    if cmd == "run":
        want = _opt(rest, "--want", None)
        state = _opt(rest, "--state-dir", os.environ.get("RUNTIME_DIRECTORY") if want else None)
        Daemon(want_file=want, state_dir=state).loop(handle_signals=True)
        return 0
    if cmd == "session":
        Mirror(want_file=_opt(rest, "--want", WANT_DEFAULT),
               state_dir=_opt(rest, "--state-dir", STATE_DEFAULT)).loop(handle_signals=True)
        return 0
    if cmd == "stop":
        return cmd_stop()
    if cmd == "status":
        s = read_settings()
        s["skip"] = list(s["skip"])
        print(json.dumps(s))
        return 0
    print("usage: nyxus-accesskeys run [--want FILE] [--state-dir DIR] | session | stop | status", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
