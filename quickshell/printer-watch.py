#!/usr/bin/env python3
"""printer-watch.py: tells PrinterWatch.qml when a printer needs somebody. Nothing here prints, changes or polls.

    printer-watch.py once      one JSON line about every printer that is set up, then the end
    printer-watch.py stream    the same line at once and again whenever it changes, until stdin closes

A line: {"ok": true, "printers": [{"name", "label", "jobs", "problem", "low": [{"ink", "pct"}], "inks": [{"ink", "pct"}]}]}
     or {"ok": false, "error": "..."}

problem, only while a job waits: "" · jam · cover · paper · tray · ink · full (the output tray) · paused · offline.
low: inks at their own low mark (10 % when the printer gives none). pct None = the printer does not say how much.

How it hears of a change: CUPS sends signals on the system bus to whoever holds a subscription (what every desktop's
print applet does). The subscription is this program's own, is given back at the end, and lapses by itself after two
days if the program was killed. Asleep in between: no timer but a renewal twice a day (and one after the computer slept:
the lease runs by the calendar, a timer stands still in sleep), and one look back while a printer is being reached (it is
"offline" only after a minute of silence).

Test hooks: NYXUS_CUPS_SOCK (the socket to ask), NYXUS_PRINTER_GRACE (that minute, in seconds).
"""
import json
import os
import re
import signal
import socket
import struct
import sys
import time

SOCK = os.environ.get("NYXUS_CUPS_SOCK") or "/run/cups/cups.sock"
GRACE = float(os.environ.get("NYXUS_PRINTER_GRACE") or 60)
LEASE = 2 * 86400
EVENTS = ("printer-state-changed", "printer-stopped", "job-created", "job-state-changed", "job-completed")
WANT = ("printer-name", "printer-info", "printer-state", "printer-state-reasons", "queued-job-count",
        "marker-names", "marker-types", "marker-levels", "marker-low-levels")

# printer-state-reasons (IPP) → what a person sees. The first one that fits is told.
TELL = (("jam", r"media-jam"), ("cover", r"(cover|door|interlock)-open"), ("paper", r"media-(empty|needed)"),
        ("tray", r"(input|output)-tray-missing"), ("ink", r"(marker-supply|toner)-empty|marker-waste-full"),
        ("full", r"output-area-full"), ("paused", r"paused"), ("offline", r"offline|shutdown|timed-out|connecting-to-device"))


# ── IPP, as much of it as is needed ─────────────────────────────────────
def _attr(tag: int, name: str, value) -> bytes:
    v = struct.pack(">i", value) if isinstance(value, int) else value.encode()
    return struct.pack(">BH", tag, len(name)) + name.encode() + struct.pack(">H", len(v)) + v


def ask(op: int, *groups) -> tuple[int, list]:
    """(status, [{name: [values]} per printer/subscription group]). A group is (its tag, [(tag, name, value or tuple)])."""
    body = struct.pack(">BBHI", 2, 0, op, 1) + b"\x01"
    body += _attr(0x47, "attributes-charset", "utf-8") + _attr(0x48, "attributes-natural-language", "en")
    for n, (gtag, attrs) in enumerate(groups):
        if n:
            body += bytes([gtag])
        for tag, name, value in attrs:
            for i, v in enumerate(value if isinstance(value, tuple) else (value,)):
                body += _attr(tag, "" if i else name, v)
    body += b"\x03"
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(10)
        s.connect(SOCK)
        s.sendall(b"POST / HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/ipp\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % len(body) + body)
        with s.makefile("rb") as f:
            line = f.readline()
            while line.split()[1:2] == [b"100"]:                 # "go on": the real answer follows
                while f.readline().strip():
                    pass
                line = f.readline()
            if line.split()[1:2] != [b"200"]:
                raise OSError("the print service refused: " + line.decode("latin-1").strip())
            head = {}
            for h in iter(f.readline, b""):
                if not h.strip():
                    break
                k, _, v = h.decode("latin-1").partition(":")
                head[k.strip().lower()] = v.strip()
            if head.get("transfer-encoding", "").lower() == "chunked":
                data = b""
                while size := int(f.readline().split(b";")[0] or b"0", 16):
                    data += f.read(size)
                    f.readline()
            else:
                data = f.read(int(head["content-length"])) if "content-length" in head else f.read()
    return parse(data)


def parse(data: bytes) -> tuple[int, list]:
    status, at, out, name = struct.unpack(">H", data[2:4])[0], 8, [], ""
    while at < len(data):
        tag = data[at]
        at += 1
        if tag == 3:
            break
        if tag < 0x10:
            if tag not in (1, 2):
                out.append({})
            group = out[-1] if tag not in (1, 2) else {}
            continue
        n = struct.unpack(">H", data[at:at + 2])[0]
        name = data[at + 2:at + 2 + n].decode("utf-8", "replace") if n else name
        at += 2 + n
        n = struct.unpack(">H", data[at:at + 2])[0]
        raw = data[at + 2:at + 2 + n]
        at += 2 + n
        group.setdefault(name, []).append(struct.unpack(">i", raw)[0] if tag in (0x21, 0x23) and n == 4 else raw.decode("utf-8", "replace"))
    return status, out


def me() -> list:
    return [(0x45, "printer-uri", "ipp://localhost/"), (0x42, "requesting-user-name", os.environ.get("USER") or "nyxus")]


# ── what it means ───────────────────────────────────────────────────────
def judge(p: dict, since: dict, now: float) -> tuple[dict, float]:
    """(the line about one printer, seconds until it has to be looked at again or 0)."""
    def one(k, d=""):
        return (p.get(k) or [d])[0]
    name, jobs = one("printer-name"), one("queued-job-count", 0)
    reasons = [r for r in p.get("printer-state-reasons") or [] if r != "none"]
    if one("printer-state", 3) == 5:
        reasons.append("paused")
    problem, wait = "", 0.0
    if jobs > 0:
        # What does not stop the printer is not told (the end of the word says how bad it is): "-report" is a remark, a photo tray that is
        # empty while the page comes out of the other one, and with "-warning" it goes on too, with the other cartridge. A jam and an open
        # cover always stop it. That it cannot be reached is always only a remark of CUPS: it counts when it is still so after a minute.
        stopped = one("printer-state", 3) == 5
        keys = [key for key, rx in TELL for r in reasons if re.match(rx, r)
                and (key == "offline" or not r.endswith("-report") and (stopped or key in ("jam", "cover") or not r.endswith("-warning")))]
        problem = next((key for key in keys if key != "offline"), "")
        if "offline" not in keys:
            since.pop((name, "offline"), None)
        elif not problem:
            wait = max(0.0, GRACE - (now - since.setdefault((name, "offline"), now)))
            problem = "" if wait else "offline"
    else:
        for known in [k for k in since if k[0] == name]:
            del since[known]

    low, inks = [], []
    names, types, marks = p.get("marker-names") or [], p.get("marker-types") or [], p.get("marker-low-levels") or []
    for i, level in enumerate(p.get("marker-levels") or []):
        if not isinstance(level, int) or level < 0 or "waste" in (types[i] if i < len(types) else "").lower():
            continue                                            # -1, -2, -3: it does not say. Waste fills up instead
        ink = {"ink": names[i] if i < len(names) else "", "pct": min(level, 100)}
        inks.append(ink)
        mark = marks[i] if i < len(marks) and isinstance(marks[i], int) and marks[i] > 0 else 10
        if level <= mark:
            low.append(ink)
    if not low and any(re.match(r"(marker-supply|toner)-(low|empty)", r) for r in reasons):
        low.append({"ink": "", "pct": None})
    return {"name": name, "label": one("printer-info") or name.replace("_", " "), "jobs": jobs, "problem": problem,
            "low": low, "inks": inks}, wait


def look(since: dict) -> tuple[dict, float]:
    try:
        status, groups = ask(0x4002, (1, me()[1:] + [(0x44, "requested-attributes", WANT)]))
    except (OSError, ValueError, struct.error, IndexError) as e:
        return {"ok": False, "error": str(e) or type(e).__name__}, 0
    if status == 0x0406:                                        # not found: no printer is set up
        return {"ok": True, "printers": []}, 0
    if status >= 0x0100:
        return {"ok": False, "error": "the print service answered 0x%04x" % status}, 0
    now, out, wait = time.monotonic(), [], 0.0
    for g in groups:
        if g.get("printer-name"):
            line, w = judge(g, since, now)
            out.append(line)
            wait = min(wait or w, w) if w else wait
    return {"ok": True, "printers": out}, wait


def say(o: dict) -> None:
    sys.stdout.write(json.dumps(o, ensure_ascii=False, sort_keys=True) + "\n")
    sys.stdout.flush()


# ── staying up ──────────────────────────────────────────────────────────
class Stream:
    def __init__(self, glib):
        self.GLib, self.loop = glib, glib.MainLoop()
        self.sub, self.last, self.since, self.timer, self.again = 0, None, {}, 0, 0

    def subscribe(self) -> str:
        """"" or why it did not work."""
        try:
            status, groups = ask(0x0016, (1, me()), (6, [(0x45, "notify-recipient-uri", "dbus://"),
                                                       (0x44, "notify-events", EVENTS), (0x21, "notify-lease-duration", LEASE)]))
        except (OSError, ValueError, struct.error, IndexError) as e:
            return str(e) or type(e).__name__
        self.sub = next((g["notify-subscription-id"][0] for g in groups if g.get("notify-subscription-id")), 0)
        return "" if self.sub else "the print service gave no subscription (0x%04x)" % status

    def tend(self, op: int) -> bool:
        try:
            extra = [(0x21, "notify-subscription-id", self.sub)]
            groups = [(1, me() + extra)] + ([(6, [(0x21, "notify-lease-duration", LEASE)])] if op == 0x001A else [])
            return ask(op, *groups)[0] < 0x0100
        except (OSError, ValueError, struct.error, IndexError):
            return False

    def renew(self) -> bool:
        if not self.tend(0x001A):
            why = self.subscribe()
            if why:
                say({"ok": False, "error": why})
                self.loop.quit()
        return True

    def slept(self, _c, _s, _p, _i, _n, args) -> None:
        if not args.unpack()[0]:                                # logind: false is "awake again"
            self.GLib.timeout_add_seconds(3, self.awake)

    def awake(self) -> bool:
        self.renew()
        self.heard()
        return False

    def read(self) -> bool:
        self.timer = 0
        line, wait = look(self.since)
        if line != self.last:
            self.last = line
            say(line)
        if self.again:
            self.GLib.source_remove(self.again)
            self.again = 0
        if wait:
            self.again = self.GLib.timeout_add_seconds(int(wait) + 1, self.later)
        return False

    def later(self) -> bool:
        self.again = 0
        return self.read()

    def heard(self, *_a) -> None:
        if not self.timer:                                      # one print is a burst of signals: one look
            self.timer = self.GLib.timeout_add(1500, self.read)

    def run(self, bus, gio) -> int:
        bus.signal_subscribe(None, "org.cups.cupsd.Notifier", None, None, None, gio.DBusSignalFlags.NONE, self.heard)
        bus.signal_subscribe("org.freedesktop.login1", "org.freedesktop.login1.Manager", "PrepareForSleep", "/org/freedesktop/login1", None,
                             gio.DBusSignalFlags.NONE, self.slept)
        why = self.subscribe()
        if why:
            say({"ok": False, "error": why})
            return 1
        try:
            self.read()
            self.GLib.timeout_add_seconds(LEASE // 4, self.renew)
            try:
                from gi.repository import GLibUnix
                on_signal = GLibUnix.signal_add
            except (ImportError, AttributeError):                # an older pygobject
                on_signal = self.GLib.unix_signal_add
            for s in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
                on_signal(self.GLib.PRIORITY_HIGH, s, self.loop.quit)
            self.GLib.io_add_watch(0, self.GLib.PRIORITY_DEFAULT, self.GLib.IOCondition.IN | self.GLib.IOCondition.HUP, self.stdin)
            self.loop.run()
        finally:
            self.tend(0x001B)                                    # give the subscription back
        return 0

    def stdin(self, *_a) -> bool:
        if os.read(0, 4096):
            return True
        self.loop.quit()
        return False


def main(argv: list) -> int:
    if argv == ["once"]:
        line = look({})[0]
        say(line)
        return 0 if line["ok"] else 1
    if argv != ["stream"]:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        from gi.repository import Gio, GLib
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    except Exception as e:                                       # noqa: BLE001 - no gobject, or no system bus
        say({"ok": False, "error": "no messages from the print service: %s" % e})
        return 1
    return Stream(GLib).run(bus, Gio)


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except BrokenPipeError:
        sys.exit(0)
