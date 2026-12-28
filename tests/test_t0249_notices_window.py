#!/usr/bin/env python3
"""T-0249: notices leave by themselves, and nothing lies on top of a card (owner, Dec 25, 4:20 PM).

On the shell before it (930e5987) six of these fail: a mouse put down on a card held it for good, the Rooms map lay on the cards, and
the bar knew nothing of a full disk. The other cases under D already held there; they are here so that they stay that way.

The REAL Toasts, Station (the Rooms map), Bar, Sys and DiskGuardian as real layer surfaces, in the shipped Hyprland 0.56.2 with two
screens, a private notification bus and a virtual mouse. Three things are asked of them:
  B  a disk that is almost full is an urgent notice: the bar holds it while the card waits, and lets go when the card is closed
     or the space is back
  C  the Rooms map opens in the corner the cards use: the pile stands clear of it, a card can be read and clicked, and nothing jumps
     when the map goes again; a pile on the other screen stays where it is
  D  an ordinary card leaves by itself in every case: a mouse that was already lying there, one that left for the other screen, a
     card that closed under the mouse, a map or the side panel opened over it, a replaced notice, two at once, one with buttons.
     A mouse that is really used on a card still holds it.

Sealed: bubblewrap with no network, its own processes, an empty home and an empty /run (no session or system bus of this desktop, no
sound server), stand-ins for the radio, power and sound tools, `cage` on a headless backend, and only a render node shared. Nothing
reaches the session or its screen. When a window cannot be drawn here this test FAILS; it never passes or skips over it.
One heavy run at a time: it waits for NYX_HEAVY_LOCK (default ~/.nyx-test/heavy.lock).

Run: bash scripts/run-tests.sh -k test_t0249_notices_window      (exit 0 = PASS)
 T0249_QS=/path/to/another/quickshell runs that tree (how it was shown red on ship); T0249_KEEP=/a/folder keeps the log and pictures.
"""
import fcntl, glob, json, os, pathlib, shutil, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = pathlib.Path(os.environ.get("T0249_QS") or REPO / "quickshell").resolve()
HYPR = REPO / "opt/hyprland-0.56.2"
KEEP = os.environ.get("T0249_KEEP", "")
STUBS = ("nmcli iwctl bluetoothctl rfkill wpctl pactl pw-cli pw-play paplay playerctl brightnessctl ddcutil powerprofilesctl upower loginctl "
         "systemctl systemd-inhibit udisksctl busctl reboot poweroff shutdown pkexec sudo su firewall-cmd curl wget xdg-open notify-send "
         "nyxus-sound nyxus-brightness nyxus-house tailscale mullvad snapper smartctl").split()

ENTRY = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    Bar { screen: Quickshell.screens.find(function (s) { return s.name === "T1"; }) || Quickshell.screens[0] }
    Toasts { id: toasts }
    Station {}
    SidePanel {}
    Component.onCompleted: DiskGuardian.start()
    function pile(st, name) {
        var out = [];
        for (var i = 0; i < st.count; i++) {
            var c = st.goneAt(i) ? null : st.cardAt(i);
            if (!c) continue;
            var p = c.mapToItem(null, 0, 0);
            out.push({ pile: name, title: c.summary, body: c.body, urgency: c.urgency, dwell: c.dwell, held: c.dwellPaused,
                       x: p.x, y: p.y, w: c.width, h: c.height });
        }
        return out;
    }
    property var trace: []
    property bool tracing: false
    // where the first corner card stands, from the bottom of its window (which is anchored there), once a frame
    FrameAnimation {
        running: root.tracing
        onTriggered: {
            var c = root.pile(toasts.cornerPile, "corner")[0];
            if (c) root.trace.push(Math.round(toasts.height - c.y - c.h));
        }
    }
    IpcHandler {
        target: "t249"
        function state(): string {
            return JSON.stringify({ cards: root.pile(toasts.cornerPile, "corner").concat(root.pile(toasts.heroPile, "hero")), on: toasts.screen ? toasts.screen.name : "",
                                    alarm: Prefs.stageAlarm ? Prefs.stageAlarm.title + "|" + Prefs.stageAlarm.app : "", stage: Prefs.stageLive });
        }
        // the longest a mouse that lies still on a card may hold it (30 s): short here
        function rest(ms: int): string {
            if (toasts.cornerPile.restMs === undefined) return "none";
            toasts.cornerPile.restMs = ms; toasts.heroPile.restMs = ms; return "set";
        }
        function stage(on: bool): string { SettingsStore.setValue("bar_live_stage", on); return "ok"; }
        function clear(): string { toasts.cornerPile.closeAllCards(); toasts.heroPile.closeAllCards(); return "ok"; }
        // a place in the corner window is told, as Qt and the compositor do it. -> whether the cards are held
        function told(x: int, y: int): string {
            if (toasts.cornerPile._pointer === undefined) return "none";
            toasts.cornerPile._pointer(Qt.point(x, y)); return String(toasts.cornerPile.held);
        }
        function held(): string { return String(toasts.cornerPile.held); }
        function gone(): string { toasts.cornerPile._pointerGone(); return "ok"; }
        // one card is over, without a hand on it
        function over(title: string): string { toasts.cornerPile.closeBySummary(title); toasts.heroPile.closeBySummary(title); return "ok"; }
        function flyout(on: bool): string { if (on) Bus.openFlyoutAt("notifications"); else Bus.flyoutOpen = false; return String(Bus.flyoutOpen); }
        function trace(on: bool): string { if (on) root.trace = []; root.tracing = on; return JSON.stringify(root.trace); }
    }
}
'''

# Runs INSIDE the box, next to the compositor.
INSIDE = r'''
import glob, json, os, socket, struct, subprocess, sys, time
T = "/tmp/h/"; TREE = "/tmp/h/tree/zz_t0249.qml"
out = open(T + "said", "w", buffering=1)
def ok(cond, msg): print(("PASS " if cond else "FAIL ") + msg, file=out)
def note(msg): print("NOTE " + msg, file=out)
def wait(f, secs=12, step=0.05):
    end = time.time() + secs
    while time.time() < end:
        v = f()
        if v: return v
        time.sleep(step)
    return f()

class Mouse:
    """A Wayland client in a few lines: one virtual mouse."""
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"])); self.s.settimeout(5)
        self.n = 1; self.globals = {}; self.at = (0, 0)
        self.reg = self.new(); self.send(1, 1, struct.pack("=I", self.reg)); self.sync()
        mgr, seat = self.bind("zwlr_virtual_pointer_manager_v1"), self.bind("wl_seat")
        self.p = self.new(); self.send(mgr, 0, struct.pack("=II", seat, self.p)); self.sync()
    def new(self): self.n += 1; return self.n
    def send(self, obj, op, data=b""): self.s.sendall(struct.pack("=IHH", obj, op, 8 + len(data)) + data)
    def exact(self, n):
        b = b""
        while len(b) < n:
            c = self.s.recv(n - len(b))
            if not c: raise EOFError("the compositor closed the connection")
            b += c
        return b
    def sync(self):
        cb = self.new(); self.send(1, 0, struct.pack("=I", cb))
        while True:
            obj, op, size = struct.unpack("=IHH", self.exact(8)); d = self.exact(size - 8)
            if obj == cb: return
            if obj == 1 and op == 0: raise RuntimeError("protocol error %r" % d)
            if obj == self.reg and op == 0:
                name, n = struct.unpack("=II", d[:8]); self.globals[d[8:8 + n - 1].decode()] = name
    def bind(self, iface):
        i = self.new(); b = iface.encode() + b"\0"; b += b"\0" * (-len(b) % 4)
        self.send(self.reg, 0, struct.pack("=II", self.globals[iface], len(iface) + 1) + b + struct.pack("=II", 1, i)); return i
    def now(self): return int(time.time() * 1000) & 0xffffffff
    def to(self, x, y):
        self.at = (x, y); self.send(self.p, 1, struct.pack("=IIIII", self.now(), int(x), int(y), 3840, 1080)); self.send(self.p, 4); self.sync()
    def glide(self, x, y, steps=12):
        x0, y0 = self.at
        for i in range(1, steps + 1): self.to(x0 + (x - x0) * i / steps, y0 + (y - y0) * i / steps); time.sleep(0.016)
    def click(self):
        for state in (1, 0): self.send(self.p, 2, struct.pack("=III", self.now(), 0x110, state)); self.send(self.p, 4); self.sync(); time.sleep(0.05)

# ── the desktop ──
parent = os.environ["WAYLAND_DISPLAY"]
henv = {**os.environ, "LD_LIBRARY_PATH": "/opt/h/lib"}
hypr = subprocess.Popen(["/opt/h/bin/Hyprland", "-c", T + "test.conf"], stdout=open(T + "hypr.log", "w"), stderr=subprocess.STDOUT, env=henv)
sig = wait(lambda: glob.glob("/tmp/run/hypr/*/.socket.sock"))
os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = henv["HYPRLAND_INSTANCE_SIGNATURE"] = os.path.basename(os.path.dirname(sig[0])) if sig else ""
disp = wait(lambda: [os.path.basename(p) for p in glob.glob("/tmp/run/wayland-*") if not p.endswith(".lock") and os.path.basename(p) != parent])
def ctl(*a): return subprocess.run(["/opt/h/bin/hyprctl", *a], capture_output=True, text=True, timeout=10, env=henv).stdout
for name in ("T1", "T2"): wait(lambda: "ok" in ctl("output", "create", "headless", name))
for m in json.loads(ctl("monitors", "-j") or "[]"):
    if m["name"] not in ("T1", "T2"): ctl("keyword", "monitor", m["name"] + ",disable")
ctl("keyword", "monitor", "T1,1920x1080@60,0x0,1"); ctl("keyword", "monitor", "T2,1920x1080@60,1920x0,1")
wait(lambda: [(m["name"], m["x"], m["width"]) for m in json.loads(ctl("monitors", "-j"))] == [("T1", 0, 1920), ("T2", 1920, 1920)])
note("screens %s" % [(m["name"], m["x"], m["width"], m["height"]) for m in json.loads(ctl("monitors", "-j"))])
os.environ["WAYLAND_DISPLAY"] = disp[0]
open(T + "bus.conf", "w").write('<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">'
    '<busconfig><type>session</type><listen>unix:path=/tmp/run/bus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/>'
    '<allow eavesdrop="true"/><allow own="*"/></policy></busconfig>')
bus = subprocess.Popen(["dbus-daemon", "--config-file=" + T + "bus.conf", "--nofork"], stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
os.environ["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/tmp/run/bus"
wait(lambda: os.path.exists("/tmp/run/bus"))
qs = subprocess.Popen(["/usr/bin/qs", "-p", TREE], stdout=open(T + "qs.log", "w"), stderr=subprocess.STDOUT)
def ipc(*a):
    r = subprocess.run(["/usr/bin/qs", "-p", TREE, "ipc", "call", *map(str, a)], capture_output=True, text=True, timeout=10)
    return r.stdout.strip()
def state():
    try: return json.loads(ipc("t249", "state"))
    except ValueError: return {"cards": [], "on": "", "alarm": "?", "stage": None}
def send(title, body="", buttons=(), urgent=False, replaces=0, app="Tester"):
    acts = "[" + ", ".join("'%s', '%s'" % (b.lower(), b) for b in buttons) + "]" if buttons else "@as []"
    r = subprocess.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications", "--method",
                        "org.freedesktop.Notifications.Notify", app, str(replaces), "", title, body, acts, "{'urgency': <byte %d>}" % (2 if urgent else 1), "60000"],
                       capture_output=True, text=True, timeout=10)
    if r.returncode: note("could not send %s: %s" % (title, r.stderr.strip()[:200]))
    return int("".join(c for c in r.stdout.split(" ")[-1] if c.isdigit()) or 0)
def layers(ns):
    """[(screen, x, y, w, h)] of the shell's windows of that name"""
    found = []
    for mon, d in json.loads(ctl("layers", "-j") or "{}").items():
        for ls in d["levels"].values(): found += [(mon, l["x"], l["y"], l["w"], l["h"]) for l in ls if l["namespace"] == ns]
    return found
def cards(): return state()["cards"]
def has(title): return next((c for c in cards() if c["title"] == title), None)
def place(title):
    """(screen, x, y, w, h) of a card on the desktop, once it stands still"""
    was = "?"
    for _ in range(25):
        now = _place(title)
        if now and now == was: return now
        was = now; time.sleep(0.08)
    return was
def _place(title):
    """its place in its window and the window's place"""
    c = has(title)
    if not c: return None
    for mon, x, y, w, h in layers("nyxus-toasts"):
        if w > 1 and (c["pile"] == "hero") == (y == 0): return (mon, round(x + c["x"]), round(y + c["y"]), round(c["w"]), round(c["h"]))
NOWHERE = ("", 700, 900, 460, 100)
def middle(r):
    r = r or NOWHERE
    return r[1] + r[3] // 2, r[2] + r[4] // 2
def apart(a, b): return a[1] + a[3] <= b[1] or b[1] + b[3] <= a[1] or a[2] + a[4] <= b[2] or b[2] + b[4] <= a[2]
def came(title, secs=4): return wait(lambda: has(title), secs)
def left(title, secs=6):
    """seconds until the card is gone by itself, or None"""
    t = time.time()
    return round(time.time() - t, 1) if wait(lambda: not has(title), secs, 0.1) or not has(title) else None
def onto(title):
    """the mouse comes to a card as a hand brings it, slowing down on it, and then lies there"""
    x, y = middle(place(title) or spot); mouse.glide(x - 40, y); mouse.glide(x, y, 8); time.sleep(0.2)
def picture(name, screen="T1"): subprocess.run(["grim", "-o", screen, T + "shots/" + name + ".png"], capture_output=True)
AWAY = (300, 300)
def fresh(screen="T1"):
    ipc("t249", "clear"); mouse.glide(AWAY[0] + (1920 if screen == "T2" else 0), AWAY[1], 4); wait(lambda: not cards(), 3); time.sleep(0.5)
os.makedirs(T + "shots", exist_ok=True)

up = wait(lambda: ipc("t249", "state").startswith("{"), 40, 0.3)
ok(bool(up), "the shell is up in the sealed desktop")
if not up: sys.exit(1)
wait(lambda: state()["stage"], 10)
mouse = Mouse(); mouse.to(*AWAY); time.sleep(1.5)
# one part at a time: what breaks one does not hide the others
for part in open(T + "cases.py").read().split("\n# ── ")[1:]:
    head, _, code = part.partition("\n")
    try: exec(code)
    except Exception as e: ok(False, "%s: %s: %s" % (head, type(e).__name__, e))
for p in (qs, bus, hypr): p.terminate()
print("END", file=out)
'''

CASES = r'''
# ── first
ipc("t249", "rest", 1500)
MAP = "nyxus-rooms-map"
def rooms():
    r = [x for x in layers(MAP) if x[3] > 1]
    return r[0] if r else None

# ── D: an ordinary card leaves by itself. Without the bar's stage every one of them is a card in the corner ──
ipc("t249", "stage", "false"); wait(lambda: state()["stage"] is False, 4); fresh()
send("plain", "nothing near it"); c = came("plain"); spot = place("plain")
ok(c is not None and c["pile"] == "corner" and c["urgency"] == "normal", "D an ordinary notice is a card in the corner (%s)" % c)
t = left("plain"); ok(t is not None, "D it leaves by itself (%s s)" % t)


# ── D: a mouse lying there
mouse.glide(*middle(spot)); time.sleep(0.6)
send("resting", "the mouse was here first"); came("resting"); t = left("resting")
ok(t is not None, "D a mouse that was already lying where the card comes up does not hold it (%s s)" % t)

# ── D: a mouse in use
fresh(); send("used", "being read"); came("used"); mouse.glide(*middle(place("used") or spot)); end = time.time() + 4
while time.time() < end:
    mouse.to(middle(spot)[0] + int(time.time() * 20) % 40, middle(spot)[1]); time.sleep(0.05)
c = has("used"); ok(c is not None and c["held"], "D a mouse that is really used on a card holds it, as before (%s)" % c)
mouse.glide(3000, 400); t = left("used")
ok(t is not None, "D the mouse has gone to the other screen: the card leaves (%s s)" % t)

fresh(); send("still", "somebody walked away"); came("still"); onto("still"); c = has("still"); t = left("still", 8)
ok(c is not None and c["held"] and t is not None, "D a mouse that was put down on a card holds it for a while only (%s, %s s)" % (c and c["held"], t))

# ── D: a still mouse and a busy desktop. The compositor and Qt tell the place of a mouse again though nobody touched it (VER-0653)
def map_up():
    """the Rooms map is there first: a pile that is lifted out of the way later would take the card off the mouse"""
    ipc("house", "bump", "left"); wait(rooms, 3); time.sleep(0.5)
def bumps(title, secs):
    """a step between rooms every 1.5 s, by keyboard: the map stays up. -> seconds until the card is gone, or None"""
    t = time.time(); nxt = t
    while time.time() - t < secs:
        if time.time() >= nxt: ipc("house", "bump", "left"); nxt += 1.5
        if not has(title): return round(time.time() - t, 1)
        time.sleep(0.1)
PILES = (("corner", ()), ("top centre", ("Open", "Later")))
ipc("t249", "rest", 2500)
for name, btn in PILES:
    fresh(); map_up(); send("busy", "rooms go by", btn); came("busy"); onto("busy"); c = has("busy"); t = bumps("busy", 6.5)
    ok(c is not None and c["held"] and t is not None, "D %s: a mouse that lies still lets go though the map is told to come up again and again (%s, %s s)" % (name, c and c["held"], t))

# ── D: a second card while the mouse lies still: the window grows under it
for name, btn in PILES:
    fresh(); map_up(); send("first", "", btn); came("first"); onto("first"); c = has("first"); time.sleep(0.8)
    send("second", "", btn, urgent=True); b = came("second"); t = bumps("first", 6.5)
    ok(c is not None and c["held"] and b is not None and t is not None, "D %s: a second card comes and the mouse lies still: the first one leaves (%s, %s s)" % (name, c and c["held"], t))

# ── D: the places as they were told in this rig, one by one: the old place once more after the window has changed, then the new one.
# Places where the mouse of the other parts never was: one that was told last is not heard again
def told(x, y): return ipc("t249", "told", x, y)
def high(): return next((l[4] for l in layers("nyxus-toasts") if l[2] > 0 and l[3] > 1), 0)
fresh(); wait(lambda: not rooms(), 6); ipc("t249", "rest", 2500)
send("top", "", urgent=True); send("low", "", urgent=True); came("low"); time.sleep(0.8); h = high()
a = [told(101, 365), told(111, 365)]; time.sleep(1.5); send("third", "", urgent=True); came("third"); time.sleep(0.6); d = high() - h
b = [told(111, 365), told(111, 365 + d)]; time.sleep(0.9); c = ipc("t249", "held")
ok(a == ["false", "true"] and d > 100 and b == ["true", "true"] and c == "false", "D the window grows by %d: the same mouse at its new place does not begin the rest again (%s, %s, %s)" % (d, a, b, c))
e = told(117, 365 + d); f = told(125, 365 + d); ok(f == "true", "D and a hand on it after that holds the cards (%s, %s)" % (e, f))
ipc("t249", "gone"); ipc("t249", "over", "third"); wait(lambda: not has("third"), 3); time.sleep(0.6)
g = [told(125, 365 + d), told(125, 365), told(125, 365)]
ok(high() == h and g == ["false"] * 3, "D the window shrinks again: the old place and then the new one are not a mouse that moved (%s)" % g)

# ── D: a hand on the mouse through all of that
ipc("t249", "rest", 1500)
for name, btn in PILES:
    fresh(); map_up(); send("in hand", "", btn); came("in hand"); onto("in hand"); at = mouse.at; t0 = time.time(); two = False; nxt = t0
    while time.time() - t0 < 5:
        mouse.to(at[0] + int(time.time() * 20) % 40, at[1]); time.sleep(0.05)
        if time.time() >= nxt: ipc("house", "bump", "left"); nxt += 1.5
        if not two and time.time() - t0 > 2: send("beside it", "", btn, urgent=True); two = True
    c = has("in hand"); ok(has("beside it") is not None and c is not None and c["held"], "D %s: a mouse in use holds the card, with the map and a second card too (%s)" % (name, c and c["held"]))
    mouse.glide(*AWAY); t = left("in hand"); ok(t is not None, "D %s: and it leaves when the mouse has gone (%s s)" % (name, t))
wait(lambda: not rooms(), 6)

# ── D: closed under the mouse
fresh(); send("clicked", "", urgent=True); came("clicked"); mouse.glide(*middle(spot)); time.sleep(0.2); mouse.click()
t = left("clicked", 3); ok(t is not None, "D a click closes an urgent card (%s s)" % t)
time.sleep(0.8); mouse.glide(*AWAY); send("next", "after a card closed under the mouse"); came("next"); t = left("next")
ok(t is not None, "D the next card leaves too, though the last one closed under the mouse (%s s)" % t)

# ── D: one of two closed with the mouse
fresh(); ipc("t249", "rest", 20000); send("stays", "still being read"); send("goes", "clicked away", urgent=True); came("goes")
onto("goes"); at = mouse.at; mouse.click(); end = time.time() + 3
while time.time() < end: mouse.to(at[0] + int(time.time() * 20) % 2, at[1]); time.sleep(0.05)     # a hand on it is never quite still
c = has("stays")
ok(has("goes") is None and c is not None and c["held"], "D one card is clicked away: the hand on the mouse still holds the other one, though the window got smaller under it (%s)" % c)
mouse.glide(*AWAY); t = left("stays"); ipc("t249", "rest", 1500)
ok(t is not None, "D and lets go of it when it leaves (%s s)" % t)

# ── D: something opened over it
fresh(); send("under a map", ""); came("under a map"); ipc("house", "map", "open"); t = left("under a map")
ok(t is not None, "D it leaves with the Rooms map opened over the corner (%s s)" % t); ipc("house", "map", "close")
fresh(); send("under the panel", ""); came("under the panel"); on = ipc("t249", "flyout", "true"); t = left("under the panel")
ok(on == "true" and t is not None, "D it leaves with the side panel open (%s, %s s)" % (on, t)); ipc("t249", "flyout", "false")

# ── D: replaced, and two
fresh(); n = send("told again", "one"); came("told again"); time.sleep(0.7); send("told again", "two", replaces=n)
c = wait(lambda: (has("told again") or {}).get("body") == "two", 2); t = left("told again")
ok(bool(c) and t is not None, "D a replaced notice says the new words and leaves (%s s)" % t)
fresh(); send("one", ""); send("two", ""); both = wait(lambda: has("one") and has("two"), 3); a, b = left("one"), left("two")
ok(bool(both) and a is not None and b is not None, "D two at once both leave (%s s, %s s)" % (a, b))

# ── D: with buttons
fresh(); send("buttons", "asks", ["Open", "Later"]); c = came("buttons"); top = place("buttons"); t = left("buttons")
ok(c is not None and c["pile"] == "hero" and t is not None, "D a notice with buttons (top centre) leaves by itself (%s s)" % t)
mouse.glide(*middle(top or ("", 730, 40, 460, 100))); time.sleep(0.6); send("buttons 2", "asks", ["Open", "Later"]); came("buttons 2"); t = left("buttons 2")
ok(t is not None, "D and with the mouse lying there before it came (%s s)" % t)

# ── C: the Rooms map and the corner cards ──
fresh(); send("urgent one", "It waits for a tap, and it has to stay readable while the map is open.", urgent=True); came("urgent one"); time.sleep(0.7)
home = place("urgent one"); ipc("house", "map", "open"); wait(rooms, 3); time.sleep(0.9)
m, r = rooms(), place("urgent one")
ok(bool(m and r and home and home[0] == m[0] == "T1"), "C the card and the map are in the same corner of the same screen (card %s, map %s)" % (home, m))
ok(bool(m and r) and apart(m, r), "C the card stands clear of the map (card %s, map %s)" % (r, m))
ok(bool(r) and r[2] >= 0 and r[2] + r[4] <= 1080 and r[1] >= 0, "C and it is whole on the screen (%s)" % (r,))
picture("rooms-map")
send("came later", "The second one, with the map already open.", urgent=True); came("came later"); time.sleep(0.8)
two = [place("urgent one"), place("came later")]
ok(bool(m) and all(p and apart(m, p) for p in two), "C one that comes while the map is open stands clear of it at once (%s)" % two); picture("rooms-map-two")
mouse.glide(*middle(two[1] or home)); time.sleep(0.2); mouse.click(); t = left("came later", 3)
ok(t is not None and has("urgent one") is not None, "C a click reaches the card (%s s)" % t)
ipc("t249", "rest", 20000); mouse.glide(*middle(place("urgent one") or home)); time.sleep(0.2); r = place("urgent one"); ipc("house", "map", "close"); wait(lambda: not rooms(), 6); time.sleep(0.3)
ok(bool(r) and place("urgent one") == r, "C the map goes while the mouse is on the card: it does not slip away from under it (%s, %s)" % (r, place("urgent one")))
ipc("t249", "trace", "true"); mouse.glide(*AWAY); time.sleep(1.2); ipc("t249", "rest", 1500); steps = json.loads(ipc("t249", "trace", "false") or "[]")
between = sorted(set(steps), reverse=True)
ok(place("urgent one") == home, "C then it goes back to its place (%s, %s)" % (place("urgent one"), home))
ok(len(between) >= 5 and steps == sorted(steps, reverse=True), "C on a smooth way down, without a jump (%d places on the way: %s)" % (len(between), between[:12]))

# ── C: the other screen
fresh("T2"); ctl("dispatch", "focusmonitor", "T2"); send("over there", "The other screen", urgent=True); came("over there"); time.sleep(0.7); home = place("over there")
ipc("house", "map", "open"); wait(rooms, 3); time.sleep(0.9); m = rooms()
ok(bool(home and m) and home[0] == "T2" and m[0] == "T1" and place("over there") == home, "C a card on the other screen stays where it is (%s, map %s)" % (place("over there"), m))
ipc("house", "map", "close"); wait(lambda: not rooms(), 6); ctl("dispatch", "focusmonitor", "T1"); fresh()

# ── B: the disk that is almost full, and the bar ──
ipc("t249", "stage", "true"); wait(lambda: state()["stage"], 4)
ipc("diskguard", "inject", "4"); came("Disk space is low"); time.sleep(0.4)
ok(has("Disk space is low") is not None and state()["alarm"] == "", "B a low disk is an ordinary card and not the bar's business (%s)" % state()["alarm"]); fresh()
# ── B: almost full
ipc("diskguard", "inject", "1.5"); c = came("Disk is almost full"); time.sleep(0.5); a = state()["alarm"]
ok(c is not None and c["urgency"] == "critical" and a == "Disk is almost full|Disk space", "B an almost full disk is urgent, and the bar holds it (%s)" % a)
time.sleep(1); picture("disk", (place("Disk is almost full") or NOWHERE)[0] or "T1"); picture("disk-bar"); ok(has("Disk is almost full") is not None and state()["alarm"] == a, "B it waits")
ipc("diskguard", "inject", "20"); t = left("Disk is almost full", 3); wait(lambda: state()["alarm"] == "", 3)
ok(t is not None and state()["alarm"] == "", "B the space is back: the card and the bar let go (%s s, '%s')" % (t, state()["alarm"]))
ipc("diskguard", "inject", "1.5"); came("Disk is almost full"); time.sleep(0.5); a = state()["alarm"]; r = place("Disk is almost full")
mouse.glide((r or NOWHERE)[1] + 200, (r or NOWHERE)[2] + 30); time.sleep(0.2); mouse.click(); t = left("Disk is almost full", 3); wait(lambda: state()["alarm"] == "", 3)
ok(a != "" and t is not None and state()["alarm"] == "", "B the card is closed: the bar lets go (%s s, '%s')" % (t, state()["alarm"]))
'''

SHIM = r"""#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
void *wlr_xdg_shell_create(void *d, uint32_t v) { void *(*f)(void *, uint32_t) = (void *(*)(void *, uint32_t))dlsym(RTLD_NEXT, "wlr_xdg_shell_create"); return f(d, v < 6 ? 6 : v); }
"""


def render_node():
    nodes = sorted(glob.glob("/dev/dri/renderD*"))
    vendor = lambda n: pathlib.Path("/sys/class/drm", os.path.basename(n), "device/vendor")      # noqa: E731
    nodes.sort(key=lambda n: vendor(n).exists() and vendor(n).read_text().strip() == "0x10de")     # NVIDIA needs more than its node
    return next((n for n in nodes if os.access(n, os.R_OK | os.W_OK)), "")


def box(t):
    """The sealed run. → what it said, line by line"""
    home, run = t / "h", t / "r"
    (home / ".config/nyxus").mkdir(parents=True)
    (home / "bin").mkdir()
    run.mkdir(mode=0o700)
    shutil.copytree(QS, home / "tree", ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    (home / "tree/zz_t0249.qml").write_text(ENTRY)
    (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "look_set": "ice", "toast_seconds": 2, "notify_auto_dnd": False}))
    (home / ".config/nyxus/station.json").write_text(json.dumps(
        {"version": 1, "home": "HOME", "wrap": False, "grid": [["WEB", "NOTES", "MAIL"], ["FILES", "HOME", "DESK"], ["MUSIC", "CINEMA", "GAMES"]]}))
    (home / "inside.py").write_text(INSIDE)
    (home / "cases.py").write_text(CASES)
    (home / "test.conf").write_text("misc {\n disable_hyprland_logo = true\n force_default_wallpaper = 0\n background_color = rgb(101014)\n}\n"
                                    "ecosystem {\n no_update_news = true\n no_donation_nag = true\n}\nanimations {\n enabled = false\n}\n")
    for name in STUBS:
        (home / "bin" / name).write_text("#!/bin/sh\nexit 1\n")
        (home / "bin" / name).chmod(0o755)
    (t / "shim.c").write_text(SHIM)
    subprocess.run(["gcc", "-shared", "-fPIC", "-o", home / "shim.so", t / "shim.c"], check=True, timeout=60)
    node = render_node()
    env = {"HOME": "/tmp/h", "XDG_RUNTIME_DIR": "/tmp/run", "LANG": "C.UTF-8", "PATH": "/tmp/h/bin:/usr/bin", "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_LOOK": "ice",
           "NYXUS_LOOK_SOCK": "/tmp/h/no-look.sock", "NYXUS_LOOK_FILE": "/tmp/h/no-look/look", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "gles2", "WLR_RENDER_DRM_DEVICE": node, "LD_PRELOAD": "/tmp/h/shim.so",
           "QT_QPA_PLATFORM": "wayland"}
    cmd = ["prlimit", "--core=1:1", "timeout", "-k", "3", "165", "bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib",
           "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin", "--ro-bind", "/etc", "/etc", "--proc", "/proc", "--dev", "/dev", "--dev-bind", node, node,
           "--ro-bind", "/sys", "/sys", "--tmpfs", "/run", "--tmpfs", "/home", "--tmpfs", "/tmp", "--ro-bind", str(HYPR), "/opt/h", "--bind", str(home), "/tmp/h",
           "--bind", str(run), "/tmp/run", "--clearenv", *[x for k, v in env.items() for x in ("--setenv", k, v)],
           "/usr/bin/cage", "--", "/usr/bin/env", "-u", "LD_PRELOAD", "/usr/bin/python3", "/tmp/h/inside.py"]
    r = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    said = (home / "said").read_text().split("\n") if (home / "said").exists() else []
    if KEEP:
        pathlib.Path(KEEP).mkdir(parents=True, exist_ok=True)
        (pathlib.Path(KEEP) / "box.log").write_text(r.stdout + r.stderr)
        for f in [home / "said", home / "qs.log", home / "hypr.log", *home.glob("shots/*.png")]:
            if f.exists():
                shutil.copy(f, KEEP)
    log = (home / "qs.log").read_text(errors="replace") if (home / "qs.log").exists() else ""
    return said, log, r.stdout + r.stderr


def main():
    missing = [p for p in ("bwrap", "cage", "gcc", "gdbus", "dbus-daemon", "grim", "qs") if not os.path.exists("/usr/bin/" + p)]
    if missing or not (HYPR / "bin/Hyprland").exists() or not render_node():
        print("FAIL no window can be drawn here: missing %s, Hyprland %s, render node '%s'" % (missing, (HYPR / "bin/Hyprland").exists(), render_node()))
        return 1
    lock = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK") or pathlib.Path.home() / ".nyx-test/heavy.lock")
    lock.parent.mkdir(parents=True, exist_ok=True)
    t = pathlib.Path(tempfile.mkdtemp(prefix="t249-"))
    try:
        with open(lock, "a") as held:
            fcntl.flock(held, fcntl.LOCK_EX)
            said, log, rest = box(t)
    finally:
        shutil.rmtree(t, ignore_errors=True)
    wrong = [line for line in log.split("\n") if any(e in line for e in ("ReferenceError", "TypeError", "is not a type", "is not defined", "Cannot assign", "Binding loop"))
             and any(f in line for f in ("Toast", "Station.qml", "DiskGuardian.qml", "Bus.qml", "zz_t0249"))]
    print("\n".join(line for line in said if line))
    print(("FAIL " if wrong else "PASS ") + "the notices run with no QML error %s" % wrong[:5])
    whole = "END" in said
    if not whole:
        print("FAIL the run did not come to its end\n" + rest[-1500:] + log[-1500:])
    bad = [line for line in said if line.startswith("FAIL")] + wrong
    print("\ntest_t0249_notices_window: %s" % ("PASS" if whole and not bad else "FAIL (%d)" % (len(bad) or 1)))
    return 0 if whole and not bad else 1


if __name__ == "__main__":
    sys.exit(main())
