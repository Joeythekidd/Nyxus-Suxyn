#!/usr/bin/env python3
"""P1-T10 (T-0032): the desktop widgets fade away when idle; the bar stops repeating the keyboard layout; Caps Lock / Num Lock are heard.

Three things the owner caught on his own screen, 12-18:
  A. "widgets should fade into the background when not in use and come back when I hover them"  (WidgetColumn.qml, a Settings switch)
  B. the bar said "KEYBOARD · English (US)" again and again: Hyprland repeats the layout event whenever a device wakes  (Osd.qml)
  C. pressing Caps Lock showed nothing  (the key bind's modifier, hypr/hyprland.conf; and Osd read only the first keyboard's light)

Part 1 reads the source. Parts 2-4 run the REAL quickshell/WidgetColumn.qml and quickshell/Osd.qml, sealed, in a private headless
compositor (cage). Part 5 (cycle 2) runs the REAL quickshell/Widgets.qml, the column's host, for its "one of my menus is open" flag. The pointer in part 2 is a real one: a tiny Wayland client in this file asks that compositor for a virtual
pointer and moves it, so "the pointer arrives over the faded column" is the compositor's own pointer entering the window.

NOT covered here (said in the submission too): a real key press. No test can press Caps Lock on a real keyboard, so C is proven only
as far as "the compositor accepts the bind" and "Osd reads every light".

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1t10_widgets_autofade_osd.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_p1t10
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def code(text): return re.sub(r"//[^\n]*", "", text)
def read(rel): return (repo / rel).read_text(encoding="utf-8")

# scripts/run-tests.sh puts stand-ins first on PATH for qs and friends (each prints TRIPWIRE and exits 97). A test that needs the real
# tool takes it by full path, past a stand-in, and only for its own sealed run (as tests/test_p1t8_bar_live_stage.py does).
def reals(tool):
    out = []
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256) and p not in out: out.append(p)
        except OSError: pass
    return out
def real(tool): return (reals(tool) or [None])[0]

# ---------------------------------------------------------------- 1. the source
col, host, page, osd = code(read("quickshell/WidgetColumn.qml")), code(read("quickshell/Widgets.qml")), code(read("quickshell/SetPageWidgets.qml")), code(read("quickshell/Osd.qml"))
ok('readonly property bool autoFade: SettingsStore.boolValue("widgets_auto_fade", true)' in col
   and 'SetSwitch { key: "widgets_auto_fade"; defaultValue: true; tone: page.tone }' in page,
   "A. one key, widgets_auto_fade, on to start with: the column reads it and Settings > Desktop widgets has its switch")
ok("opacity: !col.awake ? 0 : col.dimmed ? 0.22 : 1" in col and "duration: col.awake ? Theme.durBase : Theme.durSettle" in col,
   "A. asleep = fully clear; awake = as before (1, or 0.22 behind the flyout); both fades use the Theme's duration tokens (Reduce motion: instant)")
m = re.search(r"readonly property bool inUse: ([^\n]*\n[^\n]*)", col)
ok(m is not None and all(t in m.group(1) for t in ("colHov.hovered", "col.moving", 'col.dragSlug !== ""', "col.editing", "col.stickyHover", 'col.h("menuUp", false) === true', 'col.h("clockRinging", []).length > 0')),
   "A. in use = pointer on it, scrolling, dragging a card, writing the note, one of its menus open, or an alarm / timer ringing")
ok(re.search(r"id: stream\s+width: col\.wWidget\s+height: 0\s+enabled: col\.ready", col) is not None,
   "A. while faded away the cards take no click (the stream is disabled until it is back in view)")
ok("function openMenu(entries, title) { root.menuAsked = true; menuAskT.restart(); Menu.openAtPointer(" in host
   and "readonly property bool menuUp: root.menuAsked || root.menuOurs" in host
   and "Timer { id: menuAskT; interval: 1500; onTriggered: root.menuAsked = false }" in host
   and "function onNonceChanged() { root.menuOurs = root.menuAsked; root.menuAsked = false; menuAskT.stop(); }" in host
   and "function onOpenChanged() { if (!Menu.open) root.menuOurs = false; }" in host and "root.menuUp = " not in host,
   "A. the host says when one of the column's menus is open: asked for (1.5 s at most), then for as long as that menu itself is open")
m = re.search(r"SetResetRow \{\s*what: qsTr\(\"Desktop widgets\"\)\s*keys: \[([^\]]*)\]", page)
ok(m is not None and '"widgets_auto_fade"' in m.group(1),
   "A. \"Reset Desktop widgets\" puts the new switch back too (Stage 1, cycle 1: it was left out of the page's Reset row)")
win = host[host.index("id: win"):]
ok("y: column ? Math.floor(column.inputTop) : 0" in win and "WlrLayershell.layer: WlrLayer.Bottom" in win and "opacity" not in win[:win.index("Loader {")],
   "A. the window is untouched: same input region (the cards' extent), still on the Bottom layer under every app window")
idx, es, fr = read("quickshell/SettingsIndex.qml"), read("quickshell/i18n/es.tsv"), read("quickshell/i18n/fr.tsv")
ok('qsTranslate("SetPageWidgets", "Fade away when idle")' in idx and "Fade away when idle\t" in es and "Fade away when idle\t" in fr,
   "A. the new switch is in Settings search, and its words are translated (es, fr)")

ev = osd[osd.index("property var layouts: ({})"):osd.index("property bool armed: false")]
ok("if (prev === undefined || prev === nm || !root.armed) return false;" in ev and ev.count("osdIpc.layoutshow(") == 1
   and "root.layoutHeard(String(ev.data).substring(0, i), String(ev.data).substring(i + 1))" in ev,
   "B. Hyprland's layout event goes through layoutHeard: a note only when THAT keyboard's layout is not the one it had")
seed = ev[ev.index("id: laySeed"):]
ok('running: (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "") !== ""' in seed and 'command: ["hyprctl", "devices", "-j"]' in seed
   and 'if (root.layouts[String(kb[i].name || "")] === undefined)' in seed and 'root.layoutHeard(String(kb[i].name || ""), String(kb[i].active_keymap || ""))' in seed,
   "B. the layouts are learned once at the start (only keyboards not heard yet, so nothing is said), and only where there is a Hyprland to ask")
ok("head -n1" not in osd and osd.count("root.ledOn(this.text)") == 2 and '"cat /sys/class/leds/*::capslock/brightness 2>/dev/null"' in osd and '"cat /sys/class/leds/*::numlock/brightness"' in osd,
   "C. Caps Lock and Num Lock read EVERY keyboard's light (it was the first line only)")
conf = read("hypr/hyprland.conf")
binds = [l for l in conf.split("\n") if re.match(r"\s*bind\w*\s*=.*qs ipc call osd (capslock|numlock)\s*$", l)]
ok([re.sub(r"\s+", " ", l).strip() for l in binds] == ["bindrn = CAPS, Caps_Lock, exec, qs ipc call osd capslock", "bindrn = MOD2, Num_Lock, exec, qs ipc call osd numlock", "bindrn = , Num_Lock, exec, qs ipc call osd numlock"]
   and "function capslock(): void" in osd and "function numlock(): void" in osd,
   "C. the lock keys are bound on RELEASE with their own modifier held (CAPS / MOD2), and Osd has the two doors they call")
# Ask the compositor itself. Hyprland 0.57 no longer reads hyprland.conf at all (this OS pins 0.56 for that reason), so a Hyprland counts
# here only if it parses a plain, known-good bind line; with none like that on PATH the check is SKIPPED, out loud, not passed.
# (The plain line runs a command of several words on purpose: 0.57 reads the file as Lua, where `bind = SUPER, Q, exec, true` happens to be
# a legal line, and "a b c" is not.)
d = pathlib.Path(tempfile.mkdtemp(prefix="p1t10-hy-"))
try:
    (d / "rt").mkdir(mode=0o700); (d / "plain.conf").write_text("bind = SUPER, Q, exec, echo one two three\n")
    (d / "ok.conf").write_text("\n".join(binds) + "\n"); (d / "bad.conf").write_text("bindrn = NOSUCHMOD, Caps_Lock, exec, true\n")
    henv = {"PATH": "/nonexistent-p1t10", "HOME": str(d), "XDG_RUNTIME_DIR": str(d / "rt"), "LANG": "C.UTF-8"}
    def parse(h, name):
        r = subprocess.run(["/usr/bin/timeout", "20", h, "--verify-config", "-c", str(d / name)], env=henv, capture_output=True, text=True)
        return r.stdout + r.stderr
    hy = next((h for h in reals("Hyprland") if "config ok" in parse(h, "plain.conf")), None)
    if hy is None: print("SKIP C. no Hyprland on PATH that reads hyprland.conf (found: %s): the three binds were NOT parsed by a compositor in this run" % (", ".join(reals("Hyprland")) or "none"))
    else: ok("config ok" in parse(hy, "ok.conf") and "Invalid mod" in parse(hy, "bad.conf"),
             "C. Hyprland itself parses the three binds as good (and refuses a made-up modifier name, so the check can fail)")
finally: shutil.rmtree(d, ignore_errors=True)
ok(re.search(r"\n    visible: root\.anyOn\n", code(read("quickshell/PrivacyPill.qml"))) is not None,
   "the privacy pill is up only while the microphone, the camera or the screen is in use (unchanged: it is the only sign of that)")

# ---------------------------------------------------------------- the sealed runs
ENTRY = r"""
// TEST ENTRY (tests/test_p1t10_widgets_autofade_osd.py): the REAL WidgetColumn.qml and Osd.qml in a plain window, with a stand-in host.
import QtQuick
import QtTest
import Quickshell
ShellRoot {
    id: root
    readonly property string mode: Quickshell.env("T32_MODE") || "fade"
    QtObject {
        id: fake
        property bool menuUp: false
        property var clockRinging: []
        property var opened: []
        function openApp(slug) { var o = fake.opened.slice(); o.push(slug); fake.opened = o; }
    }
    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 1000; implicitHeight: 700
        color: "#06040a"
        Item {
            anchors.fill: parent
            HoverHandler { id: hh }            // where the pointer is in the window (an ancestor of the column, so it takes nothing from it)
            Loader { id: wcLd; active: root.mode !== "osd" && root.mode !== "host"; x: parent.width - 420; y: 20
                     sourceComponent: WidgetColumn { host: fake; slugs: ["clock", "calendar"]; height: 640 } }
        }
        Item { TestCase { id: tc; name: "t32"; when: false } }
    }
    Loader { id: osdLd; active: root.mode === "osd"; sourceComponent: Osd { } }
    // the REAL host of the column (Widgets.qml). Its window is a layer-shell one, which cage cannot map; what is read here is its state.
    Loader { id: hostLd; active: root.mode === "host"; sourceComponent: Widgets { } }
    readonly property var wc: wcLd.item
    readonly property var osd: osdLd.item
    readonly property var hostW: hostLd.item
    function hsnap(step) { console.log("T32 " + JSON.stringify({ step: step, up: hostW.menuUp, asked: hostW.menuAsked, ours: hostW.menuOurs, open: Menu.open, title: Menu.title })); }

    function findAll(it, test, depth, acc) {
        if (!it || depth > 30) return acc;
        if (test(it)) acc.push(it);
        var k = it.children || [];
        for (var i = 0; i < k.length; i++) findAll(k[i], test, depth + 1, acc);
        return acc;
    }
    function card(slug) { var c = findAll(wc.contentItem, function (it) { return it.slug === slug && it.dragging !== undefined; }, 0, []); return c.length ? c[0] : null; }
    function snap(step) {
        var c = card("clock");
        console.log("T32 " + JSON.stringify({ step: step, auto: wc.autoFade, awake: wc.awake, inUse: wc.inUse, op: Math.round(wc.opacity * 100) / 100, ready: wc.ready,
            cardsOn: c ? c.parent.enabled : null, opened: fake.opened, inputH: Math.round(wc.inputBottom - wc.inputTop), hovWin: hh.hovered, cards: c ? 1 : 0 }));
    }
    property real offX: 0
    property real offY: 0
    function ptrMove(x, y) { console.log("T32PTR move " + Math.round(x + offX) + " " + Math.round(y + offY)); }      // x, y: in the window
    function ptrOver(item, fx, fy) { var p = item.mapToItem(null, item.width * fx, item.height * fy); ptrMove(p.x, p.y); }
    function clickCard() { var c = card("clock"); tc.mouseClick(c, c.width / 2, 14); }

    // 50 ms after the column lets go: how clear is it already? (Reduce motion: fully. Otherwise the slow fade has only begun.)
    Connections { target: root.wc; function onAwakeChanged() { if (!root.wc.awake) fellT.restart(); } }
    Timer { id: fellT; interval: 50; onTriggered: console.log("T32 " + JSON.stringify({ step: "fell", op: Math.round(root.wc.opacity * 100) / 100 })) }

    property var steps: []
    property int at: 0
    Timer { id: stepT; onTriggered: { var s = root.steps[root.at]; root.at += 1; s[1](); root.next(); } }
    function next() { if (root.at >= root.steps.length) { console.log("T32 " + JSON.stringify({ step: "end" })); Qt.quit(); return; } stepT.interval = root.steps[root.at][0]; stepT.restart(); }
    Component.onCompleted: {
        if (root.mode === "fade") root.steps = [
            [500,  function () { root.snap("start"); console.log("T32PTR move 200 300"); }],
            [450,  function () { root.offX = 200 - hh.point.position.x; root.offY = 300 - hh.point.position.y; root.wc.dimmed = true; }],
            [450,  function () { root.snap("dimmed"); root.wc.dimmed = false; }],
            [2600, function () { root.snap("asleep"); root.ptrOver(root.card("clock"), 0.5, 0.5); }],
            [900,  function () { root.snap("back"); root.clickCard(); }],
            [250,  function () { root.snap("clicked"); root.ptrMove(200, 300); fake.menuUp = true; }],
            [3300, function () { root.snap("menu"); fake.menuUp = false; }],
            [3300, function () { root.snap("asleep2"); fake.clockRinging = [{ kind: "timer", label: "Tea", id: "t1" }]; }],
            [600,  function () { root.snap("ringing"); fake.clockRinging = []; SettingsStore.setValue("widgets_auto_fade", false); }],
            [3400, function () { root.snap("pinned"); SettingsStore.setValue("widgets_auto_fade", true); }],
            [1000, function () { root.snap("unpinned"); root.clickCard(); }],
            [200,  function () { root.snap("clickAsleep"); }]
        ];
        else if (root.mode === "still") root.steps = [
            [500,  function () { root.snap("start"); console.log("T32PTR move 200 300"); }],
            [450,  function () { root.offX = 200 - hh.point.position.x; root.offY = 300 - hh.point.position.y; }],
            [2600, function () { root.snap("asleep"); root.ptrOver(root.card("clock"), 0.5, 0.5); }],
            [200,  function () { root.snap("back"); }]
        ];
        else if (root.mode === "host") root.steps = [
            // 1. a menu with nothing in it that can act: Menu.qml opens nothing. The flag must not stay up (it did: cycle 1).
            [900,  function () { root.hsnap("h-start"); root.hostW.openMenu([], "Nothing"); root.hsnap("h-asked-empty"); }],
            [1900, function () { root.hsnap("h-empty-later"); root.hostW.openMenu([{ label: "Hide", enabled: true }], "Clock"); root.hsnap("h-asked"); }],
            // 2. a real one: asked, the pointer is looked up (hyprctl, a stand-in here), THEN it opens. Held all the way through.
            [900,  function () { root.hsnap("h-open"); }],
            [1900, function () { root.hsnap("h-open-later"); Menu.close(); root.hsnap("h-closed"); }],
            // 3. somebody else's menu (the taskbar's, an app's): not the column's business
            [300,  function () { Menu.openAt(10, 10, [{ label: "Other", enabled: true }], null, "Elsewhere"); root.hsnap("h-other"); Menu.close(); }],
            // 4. the column's menu open, and another surface's menu takes its place without a close in between
            [200,  function () { root.hostW.openMenu([{ label: "Hide", enabled: true }], "Clock"); }],
            [900,  function () { root.hsnap("h-open-2"); Menu.openAt(10, 10, [{ label: "Other", enabled: true }], null, "Elsewhere"); root.hsnap("h-replaced"); Menu.close(); }],
            [200,  function () { root.hsnap("h-end"); }]
        ];
        else root.steps = [
            [60,   function () { var o = root.osd; console.log("T32 " + JSON.stringify({ step: "early", armed: o.armed,
                        a: o.layoutHeard("kbd-early", "English (US)"), b: o.layoutHeard("kbd-early", "Polish"), said: o.layoutsSaid })); }],
            [1100, function () {
                var o = root.osd, r = { step: "osd", armed: o.armed };
                r.first = o.layoutHeard("kbd-a", "English (US)");                    // a keyboard heard for the first time
                r.repeats = 0; for (var i = 0; i < 6; i++) if (o.layoutHeard("kbd-a", "English (US)")) r.repeats += 1;      // a device waking, six times
                r.other = o.layoutHeard("kbd-b", "English (US)");                    // a second keyboard arriving with the same layout
                r.saidBefore = o.layoutsSaid;
                r.change = o.layoutHeard("kbd-a", "Polish"); r.textAfterChange = o.msgText;
                r.same = o.layoutHeard("kbd-a", "Polish");
                r.back = o.layoutHeard("kbd-a", "English (US)"); r.textAfterBack = o.msgText;
                r.seed = o.layoutHeard("kbd-c", "German");                           // as learned at the start: first heard, not said
                r.afterSeed = o.layoutHeard("kbd-c", "English (US)");                // so its FIRST real switch is said
                r.empty = o.layoutHeard("kbd-a", "");
                r.said = o.layoutsSaid;
                r.led = [o.ledOn("0\n1\n"), o.ledOn("1\n0\n"), o.ledOn("0\n0\n"), o.ledOn("0\n"), o.ledOn("1\n"), o.ledOn(""), o.ledOn("\n"), o.ledOn("no such file\n")];
                o.showCaps(true); r.capsOn = o.msgText; o.showCaps(false); r.capsOff = o.msgText;
                console.log("T32 " + JSON.stringify(r));
            }]
        ];
        root.next();
    }
}
"""

WLPTR = r'''
#!/usr/bin/env python3
"""wlptr.py — a very small Wayland client that is a POINTER: it asks the compositor (cage, in a sealed test) for a virtual pointer
(zwlr_virtual_pointer_v1) and then moves it and scrolls it, the way a touchpad does (axis source 'finger': many small steps, then a
stop). Pure standard library; speaks the wire protocol directly. HARNESS/TEST ONLY: it only ever talks to $WAYLAND_DISPLAY of the
private compositor it is started in."""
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
    def finger_scroll(self, total, steps=12, gap=0.016):
        """a two-finger scroll down by `total` pixels: `steps` small axis events from a 'finger' source, then the stop"""
        for _ in range(steps):
            self.send(self.ptr, 5, struct.pack("<I", 1))                                              # axis_source = finger
            self.send(self.ptr, 3, struct.pack("<IIi", self.ms(), 0, int(total / steps * 256)))       # axis vertical, wl_fixed
            self.send(self.ptr, 4); self.roundtrip(); time.sleep(gap)
        self.send(self.ptr, 5, struct.pack("<I", 1)); self.send(self.ptr, 6, struct.pack("<II", self.ms(), 0)); self.send(self.ptr, 4); self.roundtrip()

if __name__ == "__main__":
    w = Wl(); ok = w.start()
    print("globals:", ", ".join(sorted(w.globals))); print("virtual pointer:", "yes" if ok else "NO")
'''

PTRDRIVE = r'''
#!/usr/bin/env python3
"""ptrdrive.py CMD... — HARNESS ONLY. Runs CMD (the shell under test) inside the private compositor and is that compositor's touchpad:
whenever CMD prints 'T32PTR move X Y' or 'T32PTR scroll DY' it moves the virtual pointer there / scrolls two-finger style by DY px."""
import os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wlptr
w = wlptr.Wl()
if not w.start(): print("T32PTR-NO-VIRTUAL-POINTER"); sys.exit(3)
p = subprocess.Popen(sys.argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
for line in p.stdout:
    sys.stdout.write(line); sys.stdout.flush()
    m = re.search(r"T32PTR (move|scroll) (-?\d+)(?: (-?\d+))?", line)
    if not m: continue
    if m.group(1) == "move": w.move(int(m.group(2)), int(m.group(3)))
    else: w.finger_scroll(int(m.group(2)))
sys.exit(p.wait())
'''


gate = threading.Semaphore(3)
def run(mode):
    at = {tool: real(tool) for tool in ("cage", "qs")}
    for tool in at:
        if not at[tool]: return None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="p1t10-"))
    try:
        tree = work / "tree"
        shutil.copytree(repo / "quickshell", tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700)
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "reduced_motion": mode == "still"}))
        (tree / "zz_p1t10.qml").write_text(ENTRY, encoding="utf-8")
        (work / "wlptr.py").write_text(WLPTR); (work / "ptrdrive.py").write_text(PTRDRIVE)
        # sealed: own HOME and runtime folder, no session or system bus, nothing on PATH. What is under test can start no tool and reach no service.
        # the host run only: one stand-in on PATH, `hyprctl`, answering the menu's "where is the pointer?" (Menu.openAtPointer asks it,
        # then opens). It prints a pointer position and one monitor and does nothing else, whatever it is asked.
        (work / "bin").mkdir()
        (work / "bin" / "hyprctl").write_text('#!/bin/sh\necho \'{"x": 300, "y": 200}\'\necho \'[{"x": 0, "y": 0, "width": 1280, "height": 720, "scale": 1}]\'\n')
        (work / "bin" / "hyprctl").chmod(0o755)
        env = {"LANG": "C.UTF-8", "PATH": str(work / "bin") if mode == "host" else "/nonexistent-p1t10", "HOME": str(home), "XDG_RUNTIME_DIR": str(rt), "PYTHONDONTWRITEBYTECODE": "1",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/p1t10-system-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/p1t10-bus",
               "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "LIBGL_ALWAYS_SOFTWARE": "1",
               "T32_MODE": mode}
        cmd = [at["qs"], "-p", str(tree / "zz_p1t10.qml")]
        if mode not in ("osd", "host"): cmd = [sys.executable, "-I", "-B", str(work / "ptrdrive.py")] + cmd
        with gate:
            r = subprocess.run(["/usr/bin/timeout", "-k", "5", "90", at["cage"], "--"] + cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("P1T10_LOG"): open("%s-%s.log" % (os.environ["P1T10_LOG"], mode), "w").write(log)      # keep a run's full log: P1T10_LOG=/some/prefix
        out = {}
        for m in re.finditer(r"T32 (\{.*\})", log):
            d = json.loads(m.group(1)); out[d["step"]] = d
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration|Unable to assign)", l)
                and re.search(r"(WidgetColumn|Widgets|Osd|Menu|zz_p1t10)\.qml", l)]
        if "T32PTR-NO-VIRTUAL-POINTER" in log: errs.append("the compositor gave no virtual pointer")
        return out, "\n".join(errs[:5])
    finally:
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(mode): res[mode] = run(mode)
MODES = ("fade", "still", "osd", "host")
th = [threading.Thread(target=go, args=(m,)) for m in MODES]
for t in th: t.start()
for t in th: t.join()
def R(mode, last):
    out, err = res[mode]
    if out is None: ok(False, "%s run: %s" % (mode, err)); return None
    ok(err == "" and last in out and "end" in out, "the %s run loaded the real files with no QML error and ran to its end%s" % (mode, "" if err == "" else ": " + err))
    return out if last in out else None
def g(o, step, key): return (o.get(step) or {}).get(key)

# ---------------------------------------------------------------- 2. the widgets fade away, and come back
f = R("fade", "clickAsleep")
if f:
    ok(g(f, "start", "cards") == 1 and g(f, "start", "auto") is True and g(f, "start", "awake") is True and g(f, "start", "op") == 1 and g(f, "start", "cardsOn") is True,
       "A. when the shell starts the widgets are in view (so a new session sees where they are)")
    ok(g(f, "dimmed", "op") == 0.22, "A. behind the open flyout they still step back to 0.22, as before (got %s)" % g(f, "dimmed", "op"))
    ok(g(f, "asleep", "awake") is False and g(f, "asleep", "op") == 0 and g(f, "asleep", "cardsOn") is False and g(f, "asleep", "hovWin") is True,
       "A. left alone (the pointer elsewhere on the desktop) they have faded right out: opacity %s, cards take clicks: %s" % (g(f, "asleep", "op"), g(f, "asleep", "cardsOn")))
    ok((g(f, "asleep", "inputH") or 0) > 100 and g(f, "asleep", "inputH") == g(f, "start", "inputH"),
       "A. the part of the window that feels the pointer is the same while faded (%s px of cards), so arriving there is noticed" % g(f, "asleep", "inputH"))
    ok(g(f, "back", "inUse") is True and g(f, "back", "awake") is True and g(f, "back", "op") == 1 and g(f, "back", "cardsOn") is True,
       "A. the compositor's pointer arrives over the faded column: it is back in full (opacity %s) and its cards are live" % g(f, "back", "op"))
    ok(g(f, "clicked", "opened") == ["clock"], "A. in view, a click on the Clock card opens Clock (the host was asked for %s)" % g(f, "clicked", "opened"))
    ok(g(f, "menu", "awake") is True and g(f, "menu", "op") == 1 and g(f, "menu", "inUse") is True,
       "A. the pointer left 3.3 s ago but one of its menus is open: it stays")
    ok(g(f, "asleep2", "awake") is False and g(f, "asleep2", "op") == 0, "A. the menu closed, nothing else going on: 3.3 s later it has faded again")
    ok(g(f, "ringing", "awake") is True and g(f, "ringing", "op") == 1, "A. a timer starts ringing while it is faded: it comes back by itself")
    ok(g(f, "pinned", "auto") is False and g(f, "pinned", "awake") is True and g(f, "pinned", "op") == 1 and g(f, "pinned", "inUse") is False,
       "A. the Settings switch off: 3.4 s with nobody near it and it is still in full view")
    ok(g(f, "unpinned", "awake") is False and g(f, "unpinned", "op") == 0, "A. the switch back on: it fades again")
    ok(g(f, "clickAsleep", "opened") == ["clock"],
       "A. a click where the faded Clock card is opens nothing (still only the one from before: %s)" % g(f, "clickAsleep", "opened"))

# ---------------------------------------------------------------- 3. Reduce motion
s = R("still", "back")
if s:
    ok(g(s, "start", "awake") is True and g(s, "fell", "op") == 0 and g(s, "asleep", "awake") is False and g(s, "asleep", "op") == 0,
       "A. Reduce motion: in view at the start, and 50 ms after it lets go it is already fully clear (no slow fade; opacity %s)" % g(s, "fell", "op"))
    ok(g(s, "back", "awake") is True and g(s, "back", "op") == 1 and g(s, "back", "cardsOn") is True,
       "A. Reduce motion: 0.2 s after the pointer arrives it is fully back and live")

# ---------------------------------------------------------------- 4. the keyboard notes
o = R("osd", "osd")
if o:
    e, r = o.get("early") or {}, o["osd"]
    ok(e.get("armed") is False and e.get("b") is False and e.get("said") == 0, "B. while the shell is still starting nothing is said, even for a change")
    ok(r["armed"] is True and r["first"] is False and r["repeats"] == 0 and r["other"] is False and r["saidBefore"] == 0,
       "B. a keyboard heard for the first time, the same layout six times more, a second keyboard with that layout: 0 notes (it was 8)")
    ok(r["change"] is True and r["textAfterChange"] == "Polish" and r["same"] is False and r["back"] is True and r["textAfterBack"] == "English (US)",
       "B. a real switch is said once (Polish), not again when repeated, and the switch back is said (English (US))")
    ok(r["seed"] is False and r["afterSeed"] is True and r["empty"] is False and r["said"] == 3,
       "B. a keyboard's layout once learned, its FIRST switch counts; an empty name is ignored; 3 notes in all for 3 real switches")
    ok(r["led"] == [1, 1, 0, 0, 1, -1, -1, -1],
       "C. the lights: on if ANY keyboard's is on (0 then 1 was read as off before), off only if all are off, silent if there is none (%s)" % r["led"])
    ok(r["capsOn"] == "Caps Lock on" and r["capsOff"] == "Caps Lock off", "C. the note itself: 'Caps Lock on' / 'Caps Lock off'")

# ---------------------------------------------------------------- 5. the real host: "one of my menus is open" (cycle 2)
h = R("host", "h-end")
if h:
    ok(g(h, "h-start", "up") is False and g(h, "h-asked-empty", "up") is True and g(h, "h-asked-empty", "open") is False,
       "A. the real Widgets.qml: at rest the flag is down; a menu is asked for and it goes up at once (the menu itself opens a moment later)")
    ok(g(h, "h-empty-later", "up") is False and g(h, "h-empty-later", "open") is False,
       "A. a menu with nothing in it that can act never opens, and 1.9 s later the flag is DOWN again (it stayed up for good before: the widgets never faded)")
    ok(g(h, "h-asked", "up") is True and g(h, "h-open", "open") is True and g(h, "h-open", "title") == "Clock" and g(h, "h-open", "ours") is True
       and g(h, "h-open", "asked") is False and g(h, "h-open", "up") is True,
       "A. a real menu: asked, the pointer looked up, then it opens (Menu.open, title %r), and the flag is held all the way through" % g(h, "h-open", "title"))
    ok(g(h, "h-open-later", "up") is True and g(h, "h-open-later", "open") is True and g(h, "h-closed", "up") is False,
       "A. it stays up as long as that menu is open (1.9 s more, past the 1.5 s bridge) and drops the moment it closes")
    ok(g(h, "h-other", "open") is True and g(h, "h-other", "title") == "Elsewhere" and g(h, "h-other", "up") is False,
       "A. somebody else's menu opening does not hold the widgets in view")
    ok(g(h, "h-open-2", "up") is True and g(h, "h-replaced", "open") is True and g(h, "h-replaced", "title") == "Elsewhere" and g(h, "h-replaced", "up") is False
       and g(h, "h-end", "up") is False,
       "A. when another surface's menu takes the place of the column's without a close in between, the flag drops then")

print("\n%s" % ("FAILED: %d check(s)" % bad if bad else "ALL PASS"))
sys.exit(1 if bad else 0)
