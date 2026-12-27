#!/usr/bin/env python3
"""T-0156: the quiet bar keeps its icons up while the pointer is on one.

The fault (practice image, 12-23): with bar_quiet at "quiet", the shipped default until T-0211, the icons came up when the pointer entered the bar and went
again 0.6 s after it came to rest on an icon; a pointer that came straight down onto an icon never brought them up at all.

Why: the bar asked one HoverHandler, on an item that lies UNDER the icons and beside them in the tree, whether the pointer is in its
84 px. Qt Quick stops handing a hover on to items that lie beside the one it found (it goes up to that item's parents only), so every
icon that has a hover of its own took the answer away from the zone.

  1. the source: the zone's answer now also comes from a handler on the bar's root, the one item every icon has above it;
     the Wake's own handler, the 0.6 s grace and the 260 ms rise are what they were; nothing new runs on a timer
  2. quiet (set in the settings file), the REAL Bar.qml run sealed in a private headless compositor, with a REAL pointer (a tiny Wayland
     client asks that compositor for a virtual pointer): it glides onto each kind of icon (Start, an app, a desk, Task View, the drive
     chip, a tray icon, the clock, the status icons) and rests there 3 s. The icons are up after the 3 s and never went down; they go
     once, 0.6 s after the pointer leaves the bar. The same for a pointer that lands on an icon in one step, and for the empty bar.
  3. the 22 px of air above the bar is not the bar: a pointer resting there does not bring the icons up (as before)
  4. always: the icons are up whatever the pointer does, and what the Wake and the dividers read (zoneLive) is what it was:
     true in the empty bar, false on an icon
  5. music: with nothing playing it is the "always" bar
  6. no setting saved: it is the "always" bar, the shipped default since T-0211

cage has no layer shell, so in the run's COPY of the tree the bar's PanelWindow is a plain window (its layer-shell-only lines dropped);
the copy also gets three made-up desks (the first is the one you are on), two tray icons and a shown drive chip, because the sealed run has no Hyprland, no tray host
and no drive. Nothing else in the copy is changed. The run has its own HOME and runtime folder and no session or system bus.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0156_quiet_bar_hover.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_t0156
 T0156_QS=/path/to/another/quickshell runs that tree instead (how this test was shown red on the base); T0156_LOG=/some/prefix keeps the logs.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
qs = pathlib.Path(os.environ["T0156_QS"]).resolve() if os.environ.get("T0156_QS") else repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def code(text): return re.sub(r"//[^\n]*", "", text)

# ---------------------------------------------------------------- 1. the source
raw = (qs / "Bar.qml").read_text(encoding="utf-8")
bar = code(raw)
m = re.search(r"\n    HoverHandler \{\s*id: zoneOver\b(.*?)\n    \}\n", bar, re.S)
ok(m is not None and "cursorShape" not in m.group(1) and "blocking" not in m.group(1) and "margin" not in m.group(1),
   "a HoverHandler `zoneOver` sits on the bar's root (4 spaces in: above every icon in the tree), with no cursor, margin or blocking of its own")
ok(re.search(r"readonly property bool pointerIn: zoneOver\.hovered && zoneOver\.point\.position\.y >= zone\.y\n", bar) is not None,
   "the pointer is 'in the bar' while it is over the window and at or below the top of the 84 px zone")
ok(re.search(r"readonly property bool wantOpen: !bar\.quietOn \|\| bar\.zoneLive \|\| bar\.pointerIn \|\| quietDrop\.containsDrag\n", bar) is not None,
   "wantOpen reads it beside the zone's own answer; every other reason to show the icons is where it was")
ok(re.search(r"    HoverHandler \{\s*id: wake\s*onHoveredChanged: \{\s*bar\.zoneLive = hovered;\s*if \(!hovered\) \{ bar\._wakeX = -1; bar\._wakeY = -1; \}\s*\}", bar) is not None
   and bar.count("bar.zoneLive = ") == 1 and bar.count("strength: bar.zoneLive ? 0.30 : 0.16") == 3,
   "the Wake's handler still sets zoneLive, nothing else does, and the three dividers still read it")
ok(re.search(r"readonly property int quietInMs: Theme\.durBase\b", bar) is not None and "readonly property int quietOutMs: 600\n" in bar
   and re.search(r"Timer \{\s*id: quietGrace\s*interval: bar\.quietOutMs\s*onTriggered: bar\._quietLinger = false\s*\}", bar) is not None,
   "the rise is still Theme.durBase and the grace is still one 600 ms one-shot")
ok('readonly property string quietMode: SettingsStore.stringValue("bar_quiet", "always")' in bar, "bar_quiet ships as always (T-0211)")

# ---------------------------------------------------------------- the sealed runs
# scripts/run-tests.sh puts stand-ins first on PATH for qs and friends (each prints TRIPWIRE and exits 97). A test that needs the real
# shell takes it by full path, past a stand-in, and only for its own sealed run (as tests/test_p1t8_bar_live_stage.py does).
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

# The window swap and the stand-ins (the same ones tests/test_p0_bar_visual_fix.py uses, plus the desks). In the COPY only.
DROP0 = re.compile(r"^    (anchors|margins|mask|exclusiveZone|exclusionMode|WlrLayershell)\b[.\w]*\s*[:{]")
TRAY = ('model: [{ id: "t156-kbd", icon: "file:///usr/share/icons/Adwaita/symbolic/devices/input-keyboard-symbolic.svg" }, '
        '{ id: "t156-phone", icon: "file:///usr/share/icons/Adwaita/symbolic/devices/phone-symbolic.svg" }]')
def floatify(tree):
    p = tree / "Bar.qml"; res = []; depth = 0; skipping = False
    for line in p.read_text(encoding="utf-8").split("\n"):
        if skipping:
            depth += line.count("{") - line.count("}")
            if depth <= 0: skipping = False
            continue
        if line.startswith("PanelWindow {"): res.append("FloatingWindow {"); continue
        if DROP0.match(line) and not line.lstrip().startswith("//"):
            depth = line.count("{") - line.count("}"); skipping = depth > 0
            continue
        res.append(line)
    text = "\n".join(res)
    text, n1 = re.subn(r"visible: UsbWatch\.devices\.length > 0", "visible: true", text)
    text, n2 = re.subn(r"model: SystemTray\.items \? SystemTray\.items\.values : \[\]", TRAY, text)
    text, n3 = re.subn(r"readonly property var list: Hyprland\.workspaces \? Hyprland\.workspaces\.values : \[\]", "readonly property var list: [{ id: 1 }, { id: 2 }, { id: 3 }]", text)
    text, n4 = re.subn(r"readonly property int focusedId: Hyprland\.focusedWorkspace\s*\? Hyprland\.focusedWorkspace\.id : -1", "readonly property int focusedId: 1", text)
    p.write_text(text, encoding="utf-8")
    return n1 == 1 and n2 == 1 and n3 == 1 and n4 == 1

ENTRY = r'''
// TEST ENTRY (tests/test_t0156_quiet_bar_hover.py). The real Bar, and a plan that asks the harness's pointer to move and reads the bar back.
import Quickshell
import QtQuick
ShellRoot {
    id: root
    readonly property string mode: Quickshell.env("T156_MODE") || "quiet"
    Bar { id: bar0; screen: Quickshell.screens[0] }

    // every HoverHandler in the bar's window, with the item it sits on
    function handlers(it, depth, acc) {
        if (!it || depth > 40) return acc;
        var d = it.data || [];
        for (var i = 0; i < d.length; i++) {
            var o = d[i];
            if (o && o.hovered !== undefined && o.blocking !== undefined && o.point !== undefined)
                acc.push(o);
        }
        var k = it.children || [];
        for (var j = 0; j < k.length; j++) root.handlers(k[j], depth + 1, acc);
        return acc;
    }
    function under(it, top) { for (var p = it; p; p = p.parent) if (p === top) return true; return false; }
    function shown(it) { for (var p = it; p; p = p.parent) if (!p.visible) return false; return it.width > 0 && it.height > 0; }
    // the kinds of icon: name -> the handler that must say "hovered" while the pointer rests on it
    property var kinds: ({})
    property var order: []
    function find() {
        var z = bar0.chromeZones, all = root.handlers(bar0.contentItem, 0, []), k = {}, names = [];
        function put(n, h) { if (h && k[n] === undefined && root.shown(h.parent)) { k[n] = h; names.push(n); } }
        for (var i = 0; i < all.length; i++) {
            var h = all[i], it = h.parent;
            if (it === z[0]) put("start", h);
            else if (it.parent === z[1] && it.index === 1) put("app", h);
            else if (root.under(it, z[2])) put(it.here !== undefined ? (it.here ? "desk-here" : "desk") : "taskview", h);
            else if (root.under(it, z[3])) put(it.iconSrc !== undefined ? "tray" : "drive", h);
            else if (it === z[4]) put("status", h);
            else if (it === z[5]) put("clock", h);
        }
        root.kinds = k; root.order = names;
        return all.length;
    }
    function centre(n) { var it = root.kinds[n].parent, p = it.mapToItem(null, it.width / 2, it.height / 2); return { x: Math.round(p.x), y: Math.round(p.y) }; }
    function zoneTop() { return Math.round(bar0.height - Theme.chromeH); }

    // what happened, with the time it happened
    property var log: []
    property real t0: 0
    function now() { return Date.now() - root.t0; }
    Connections {
        target: bar0
        function onWantOpenChanged() { root.log.push([bar0.wantOpen ? "want" : "unwant", root.now()]); }
        function onBarShownChanged() { root.log.push([bar0.barShown ? "shown" : "hidden", root.now()]); }
    }
    function say(step, n) {
        var h = n && root.kinds[n] ? root.kinds[n] : null;
        console.log("T156 " + JSON.stringify({ step: step, on: h ? h.hovered : null, shown: bar0.barShown, want: bar0.wantOpen, reveal: Math.round(bar0.reveal * 1000) / 1000,
            zoneLive: bar0.zoneLive, quiet: bar0.quietOn, t: root.now(), log: root.log }));
        root.log = [];
    }
    function ptr(x, y) { console.log("T156PTR move " + Math.round(x) + " " + Math.round(y)); }
    function glide(x0, y0, x1, y1, ms) { console.log("T156PTR glide " + Math.round(x0) + " " + Math.round(y0) + " " + Math.round(x1) + " " + Math.round(y1) + " " + ms); }

    // [wait before it in ms, what to do]. Built once the bar is laid out.
    property var plan: []
    property int at: 0
    readonly property int awayY: 240                 // far above the bar, still on the screen
    function visit(n, how) {                         // how: "glide" (0.4 s, straight down onto it) or "land" (one step)
        var p = root.plan;
        p.push([1500, function () { var c = root.centre(n); root.say(n + ":" + how + ":away", n);
                                    if (how === "glide") root.glide(c.x, root.awayY, c.x, c.y, 400); else root.ptr(c.x, c.y); }]);
        p.push([1000, function () { root.say(n + ":" + how + ":1s", n); }]);
        p.push([2400, function () { root.say(n + ":" + how + ":rest", n); var c = root.centre(n); root.glide(c.x, c.y, c.x, root.awayY, 250); }]);
        p.push([450,  function () { root.say(n + ":" + how + ":left+0.45s", n); }]);
    }
    function build() {
        var p = root.plan, n = root.find(), zt = root.zoneTop();
        console.log("T156INFO " + JSON.stringify({ handlers: n, kinds: root.order, w: bar0.width, h: bar0.height, zoneTop: zt, apps: Tasks.entries.length, mode: root.mode,
            at: root.order.map(function (k) { return root.centre(k); }) }));
        root.ptr(640, root.awayY);
        // Once up and down first, by the bar's own key door (Bus.barHeld). The very first rise loads every icon and holds this software-drawn
        // run up for a second or two; the visits below are timed, so that has to be over before they start.
        p.push([300,  function () { Bus.barHeld = true; }]);
        p.push([3500, function () { Bus.barHeld = false; }]);
        p.push([2000, function () { root.log = []; }]);
        if (root.mode === "quiet") {
            for (var i = 0; i < root.order.length; i++) root.visit(root.order[i], "glide");
            if (root.kinds["app"]) root.visit("app", "land");
            if (root.kinds["status"]) root.visit("status", "land");
            // the empty bar, between the clock and the desks
            var gx = 0;
            p.push([1500, function () { var c = root.centre("clock"), d = root.centre("taskview"); gx = Math.round((c.x + d.x) / 2 - 60); root.say("gap:away"); root.glide(gx, root.awayY, gx, zt + 40, 400); }]);
            p.push([3400, function () { root.say("gap:rest"); root.glide(gx, zt + 40, gx, root.awayY, 250); }]);
            p.push([450,  function () { root.say("gap:left+0.45s"); }]);
            // the air above the bar, over an app: on the app's own hover, not in the zone
            p.push([1500, function () { var c = root.centre("app"); root.say("air:away", "app"); root.glide(c.x, root.awayY, c.x, zt - 8, 400); }]);
            p.push([2000, function () { root.say("air:rest", "app"); root.ptr(640, root.awayY); }]);
        } else {
            p.push([1500, function () { root.say("far"); var c = root.centre("app"); root.glide(c.x, root.awayY, c.x, c.y, 400); }]);
            p.push([2000, function () { root.say("on-app", "app"); var c = root.centre("clock"), d = root.centre("taskview"); root.ptr(Math.round((c.x + d.x) / 2 - 60), zt + 40); }]);
            p.push([1500, function () { root.say("in-gap"); root.ptr(640, root.awayY); }]);
            p.push([1500, function () { root.say("left"); }]);
        }
        p.push([300, function () { Qt.quit(); }]);
        root.t0 = Date.now(); root.log = [];
        tick.interval = p[0][0]; tick.start();
    }
    Timer { interval: 2500; running: true; onTriggered: root.build() }
    Timer {
        id: tick
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            f();
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
'''

# The pointer: a very small Wayland client that IS a pointer. It only ever talks to the private compositor of its own sealed run.
WLPTR = r'''
#!/usr/bin/env python3
"""wlptr.py: a very small Wayland client that is a POINTER. It asks the compositor (cage, in a sealed test) for a virtual pointer
(zwlr_virtual_pointer_v1) and moves it. Pure standard library; speaks the wire protocol directly. HARNESS/TEST ONLY: it only ever
talks to $WAYLAND_DISPLAY of the private compositor it is started in."""
import os, socket, struct, sys, time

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
    def move(self, x, y, w=1280, h=720):
        self.send(self.ptr, 1, struct.pack("<IIIII", self.ms(), int(x), int(y), w, h)); self.send(self.ptr, 4); self.roundtrip()
    def glide(self, x0, y0, x1, y1, ms):
        """a hand moving the mouse: a step every 10 ms, slow at both ends"""
        n = max(2, int(ms / 10))
        for i in range(1, n + 1):
            k = i / n; k = k * k * (3 - 2 * k)
            self.move(x0 + (x1 - x0) * k, y0 + (y1 - y0) * k); time.sleep(0.01)
'''

PTRDRIVE = r'''
#!/usr/bin/env python3
"""ptrdrive.py CMD...: HARNESS ONLY. Runs CMD (the shell under test) inside the private compositor and is that compositor's mouse:
whenever CMD prints 'T156PTR move X Y' or 'T156PTR glide X0 Y0 X1 Y1 MS' it moves the virtual pointer."""
import os, re, subprocess, sys, threading, queue
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wlptr
w = wlptr.Wl()
if not w.start(): print("T156PTR-NO-VIRTUAL-POINTER"); sys.exit(3)
p = subprocess.Popen(sys.argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
q = queue.Queue()
def hand():                               # the moves are made beside the reading, so a long glide never holds the shell's output up
    while True:
        a = q.get()
        if a is None: return
        if a[0] == "move": w.move(a[1], a[2])
        else: w.glide(*a[1:])
t = threading.Thread(target=hand, daemon=True); t.start()
for line in p.stdout:
    sys.stdout.write(line); sys.stdout.flush()
    m = re.search(r"T156PTR (move|glide) ([-\d ]+)", line)
    if not m: continue
    n = [int(v) for v in m.group(2).split()]
    q.put(("move", n[0], n[1]) if m.group(1) == "move" else ("glide", n[0], n[1], n[2], n[3], n[4]))
q.put(None)
sys.exit(p.wait())
'''

gate = threading.Semaphore(2)              # two sealed shells at a time (about 320 MB each)
def run(mode, settings):
    at = {tool: real(tool) for tool in ("cage", "qs")}
    for tool in at:
        if not at[tool]: return None, None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="t0156-"))
    try:
        tree = work / "tree"
        shutil.copytree(qs, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        if not floatify(tree): return None, None, "the Bar's drive chip, tray model or desk list was not found for the stand-ins"
        (tree / "zz_t0156.qml").write_text(ENTRY, encoding="utf-8")
        (work / "wlptr.py").write_text(WLPTR); (work / "ptrdrive.py").write_text(PTRDRIVE)
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700)
        (home / ".config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5}, **settings)))
        # silent stand-ins, first on this run's PATH only: the run must not hear this machine's backlight, and nothing may reach a compositor
        (work / "bin").mkdir()
        for tool in ("nyxus-brightness", "udevadm", "hyprctl", "nyxus-publish-look", "nyxus-qt-look"):
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"LANG": "C.UTF-8", "PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "HOME": str(home), "XDG_RUNTIME_DIR": str(rt),
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0156-system-bus",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0156-bus", "NYXUS_LOOK_SOCK": str(work / "no-look.sock"),
               "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"), "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
               "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "T156_MODE": mode}
        cmd = ["timeout", "-k", "5", "150", at["cage"], "--", sys.executable, "-I", "-B", str(work / "ptrdrive.py"), at["qs"], "-p", str(tree / "zz_t0156.qml")]
        with gate:
            r = subprocess.run(cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("T0156_LOG"): open("%s-%s.log" % (os.environ["T0156_LOG"], mode), "w").write(log)
        out = {}
        for mm in re.finditer(r"T156 (\{.*\})", log):
            d = json.loads(mm.group(1)); out[d["step"]] = d
        info = re.search(r"T156INFO (\{.*\})", log)
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration|Unable to assign)", l)
                and re.search(r"(Bar|zz_t0156)\.qml", l)]
        if "T156PTR-NO-VIRTUAL-POINTER" in log: errs.append("the compositor gave no virtual pointer")
        return out, (json.loads(info.group(1)) if info else None), "\n".join(errs[:5])
    finally:
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(name, mode, settings): res[name] = run(mode, settings)
RUNS = (("quiet", "quiet", {"bar_quiet": "quiet"}), ("default", "always", {}), ("always", "always", {"bar_quiet": "always"}), ("music", "always", {"bar_quiet": "music"}))
th = [threading.Thread(target=go, args=r) for r in RUNS]
for t in th: t.start()
for t in th: t.join()

def R(name):
    out, info, err = res[name]
    if out is None: ok(False, "the '%s' run could not start: %s" % (name, err)); return None, None
    ok(err == "", "the '%s' run loads the real Bar without an error %s" % (name, err))
    return out, info
def g(d, step, key):
    return (d.get(step) or {}).get(key)
def events(d, steps):
    ev = []
    for s in steps: ev += (d.get(s) or {}).get("log") or []
    return ev
def names(ev): return sorted(x[0] for x in ev)          # "want" and "shown" are told in the same instant, in either order
UP = ["shown", "want"]

# ---------------------------------------------------------------- 2 + 3. quiet
KINDS = ("start", "app", "desk-here", "desk", "taskview", "drive", "tray", "status", "clock")
NAMES = {"start": "Start", "app": "an app's icon", "desk-here": "the desk you are on", "desk": "another desk", "taskview": "Task View", "drive": "the drive chip",
         "tray": "a tray icon", "status": "the status icons", "clock": "the clock"}
out, info = R("quiet")
if out is not None:
    ok(info is not None and set(KINDS) <= set(info["kinds"]) and info["apps"] >= 2,
       "the run found every kind of icon in the bar: %s" % (info and ", ".join(info["kinds"])))
    ok(g(out, "start:glide:away", "quiet") is True and g(out, "start:glide:away", "shown") is False and g(out, "start:glide:away", "reveal") == 0,
       "quiet is what the settings file asks for, and with the pointer away the icons are down (after one rise and fall by key, to warm the run up)")
    def visit(n, how, what):
        a, b, c, e = ("%s:%s:%s" % (n, how, s) for s in ("away", "1s", "rest", "left+0.45s"))
        if not all(s in out for s in (a, b, c, e)): ok(False, "%s: %s: the run did not get that far" % (what, NAMES[n])); return
        # Read from what the bar itself reported, with its times, not from where a sample happened to fall: a slow machine moves the samples.
        ev = events(out, (b, c))                                                  # from the first move to the end of the rest
        up = [x[1] for x in ev if x[0] == "shown"]
        ok(g(out, a, "shown") is False and g(out, c, "on") is True and g(out, c, "shown") is True and g(out, c, "reveal") == 1
           and names(ev) == UP and up[0] - out[a]["t"] <= 1500,
           "%s: %s: the icons came up (%s ms after the pointer set off), are up after 3 s of rest (reveal %s, its own hover %s), and never went down on the way %s"
           % (what, NAMES[n], (up[0] - out[a]["t"]) if up else "never", g(out, c, "reveal"), g(out, c, "on"), names(ev)))
        nxt = [s for s in out if out[s]["t"] > out[e]["t"]][:1]
        ev = events(out, [e] + nxt)                                               # from the pointer setting off again to the next visit
        gone = [x[1] for x in ev if x[0] == "hidden"]; left = [x[1] for x in ev if x[0] == "unwant"]
        # QML's Timer counts from the last drawn frame, so a few ms under 600 is its normal answer (the base gives 586 to 640 here too)
        ok(names(ev) == ["hidden", "unwant"] and 540 <= gone[0] - left[0] <= 900 and g(out, nxt[0], "reveal") == 0,
           "%s: %s: when the pointer leaves the bar they stay for the grace and go once, %s ms later (600 ms), and are down %s"
           % (what, NAMES[n], (gone[0] - left[0]) if gone and left else "never", names(ev)))
    for n in KINDS: visit(n, "glide", "glided onto")
    for n in ("app", "status"): visit(n, "land", "landed in one step on")
    ev = events(out, ("gap:rest",)); ev2 = events(out, ("gap:left+0.45s", "air:away"))
    ok(g(out, "gap:rest", "shown") is True and g(out, "gap:rest", "zoneLive") is True and names(ev) == UP and names(ev2) == ["hidden", "unwant"],
       "the empty bar: the icons are up while the pointer rests there, and go once after it leaves (as before)")
    ok(g(out, "air:rest", "on") is True and g(out, "air:rest", "shown") is False and g(out, "air:rest", "reveal") == 0 and g(out, "air:rest", "want") is False,
       "the air above the bar: 8 px above the zone, over an app's own hover, the icons stay down: the zone is the bar's 84 px, as before")
    ok(g(out, "app:glide:rest", "zoneLive") is False and g(out, "clock:glide:rest", "zoneLive") is False,
       "zoneLive (the Wake, the dividers) is what it was on an icon: false. Only the reason to show the icons changed")

# ---------------------------------------------------------------- 4 + 5 + 6. always, music with nothing playing, and no setting saved
for name, what in (("default", "no setting saved"), ("always", "always"), ("music", "music, nothing playing")):
    out, info = R(name)
    if out is None: continue
    steps = ("far", "on-app", "in-gap", "left")
    ok(all(s in out for s in steps) and all(g(out, s, "shown") is True and g(out, s, "reveal") == 1 and g(out, s, "quiet") is False for s in steps)
       and events(out, steps) == [],
       "%s: the icons are up with the pointer far away, on an app, in the empty bar and gone again; nothing rose or fell" % what)
    ok(g(out, "on-app", "on") is True and g(out, "on-app", "zoneLive") is False and g(out, "in-gap", "zoneLive") is True and g(out, "left", "zoneLive") is False,
       "%s: zoneLive is what it was: true in the empty bar, false on an icon and away" % what)

if os.environ.get("T0156_LOG"):
    import resource
    print("largest child of the four runs: %d MB" % (resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss // 1024))
print("\n%s: %d check(s) failed" % ("FAIL" if bad else "PASS", bad) if bad else "\nPASS")
sys.exit(1 if bad else 0)
