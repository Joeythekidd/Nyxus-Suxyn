#!/usr/bin/env python3
"""T-0248: the top drop-down in its two pages, in a sealed room (t0265_room.py), never on the live desktop.

The REAL sheet (DropGlance.qml + DropBand.qml) in a plain window as large as the screen, once with an invented host
(every reading known, so every word can be asked for) and once with the REAL host (DropHost.qml) over a scratch HOME,
whose helpers go through a stand-in `python3` that can hang, die or answer nonsense. And the real PullGlance.qml for
what it owes the rest of the shell.

 1. glance    it opens, every section is shown with its readings, a reading opens its app, the song's controls work
 2. pages     both pages change cleanly, the choice is the host's (remembered), what is typed is kept across a change
 3. script    a running script is said on the first page and can be stopped there
 4. sizes     1920x1200, 1920x1080, 1366x768, and Large text: the sheet stays inside the screen, no frame lies over
              another, no word stands outside its frame
 5. faces     helpers dead / hung / nonsense: the sheet is there at once, the failure is SAID, an unread figure is a
              dash and never a zero, an old forecast is named as old
 6. real      the real host: files laid in the scratch HOME are found; typed text survives a close; a real script runs
              on while the first page is shown; nothing is asked before the first pull or while the sheet is shut
 7. pull      the real PullGlance: Bus.pullDownSheetH is the open sheet's height and 0 when it is shut
 8. keys      VER-0656, with a REAL keyboard and pointer (a virtual keyboard and pointer in the room, never signals
              alone): after Scripts -> Glance, by a click or by Ctrl+1, nothing typed reaches the hidden editor,
              Ctrl+Enter runs nothing, and no hidden field holds the sheet open; the same the other way round
    (in 6)    VER-0656: an event whose time has passed is gone from "what comes next" and is never told as "now":
              injected, with a dead helper on the next pull, and by really waiting past one with the sheet open

Run: python3 -B tests/test_t0248_top_drop.py [glance|large|real|pull|keys]     T248_QS=<quickshell folder> tests another tree
     T248_SHOTS=dir keeps pictures.   Runs one room after the other (never two at once).
"""
import json, os, pathlib, re, struct, sys, time, zlib

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(os.environ.get("T248_QS", HERE.parent)).resolve()
sys.path.insert(0, str(HERE))
import t0265_room as R  # noqa: E402

want = set(sys.argv[1:]) or {"glance", "large", "real", "pull", "keys"}
SHOTS = os.environ.get("T248_SHOTS", "")
bad = 0

# an invented host: every value the sheet reads, nothing from this machine
MOCK = r"""import QtQuick
// an invented host for the sheet: every value the page reads, nothing from this machine
QtObject {
    id: h
    property string art: ""
    property bool empty: false           // nothing anywhere: the quiet faces
    property bool dead: false            // the helpers failed
    property bool clock12: true
    readonly property string clockTime: h.clock12 ? "9:58 AM" : "09:58"
    readonly property string clockDate: "Sat 26 Dec"
    readonly property string clockLong: "Saturday, 26 December"
    readonly property int clockWeek: 52
    readonly property bool vitRead: !h.empty
    readonly property bool wxHas: !h.empty && !h.dead
    readonly property string wxTemp: wxHas ? "41°" : "—"
    readonly property string wxCond: wxHas ? "Partly cloudy" : ""
    readonly property string wxKind: "partly"
    readonly property bool wxDay: true
    readonly property string wxHiLo: wxHas ? "H 48°  L 34°" : ""
    readonly property string wxPlace: wxHas ? "HARBOR TOWN" : ""
    property string wxOld: ""
    readonly property var wxHours: wxHas ? [
        { h: 9, temp: 41, kind: "partly", pop: 0, day: true }, { h: 10, temp: 43, kind: "partly", pop: 0, day: true },
        { h: 11, temp: 44, kind: "partly", pop: 10, day: true }, { h: 12, temp: 46, kind: "clouds", pop: 20, day: true },
        { h: 13, temp: 47, kind: "clouds", pop: 35, day: true }, { h: 14, temp: 48, kind: "rain", pop: 70, day: true }] : []
    readonly property bool calRead: !h.dead
    readonly property bool calFailed: h.dead
    readonly property var nextToday: h.empty || h.dead ? [] : [
        { ms: 1, time: "11:30 AM", title: "Coffee with Sam", colour: "", away: "in 1 h 32 min" },
        { ms: 2, time: "3:00 PM", title: "Collect the parcel", colour: "", away: "in 5 h 2 min" },
        { ms: 3, time: "6:15 PM", title: "Ask about the ferry times", colour: "", away: "in 8 h 17 min" }]
    function wave(n, base, amp, f) { var o = []; for (var i = 0; i < n; i++) o.push(Math.max(1, Math.min(99, Math.round(base + amp * Math.sin(i * f) + amp * 0.5 * Math.sin(i * f * 2.7 + 1))))); return o; }
    readonly property var vit: [
        { key: "cpu", name: "Processor", val: 18, unit: "%", side: "46 °C", hist: h.empty ? [] : h.wave(36, 20, 9, 0.55), has: true, read: !h.empty },
        { key: "gpu", name: "Graphics", val: 7, unit: "%", side: "41 °C", hist: h.empty ? [] : h.wave(36, 9, 5, 0.8), has: true, read: !h.empty },
        { key: "mem", name: "Memory", val: 40, unit: "%", side: "6.2 of 15.6 GiB", hist: h.empty ? [] : h.wave(36, 40, 2, 0.3), has: true, read: !h.empty },
        { key: "temp", name: "Heat", val: h.empty ? 0 : 46, unit: "°C", side: h.empty ? "" : "hottest part", hist: h.empty ? [] : h.wave(36, 46, 4, 0.4), has: true, read: !h.empty }]
    readonly property string netLine: h.empty ? "" : "NETWORK 1.2 M"
    readonly property bool battHas: true
    readonly property int battPct: 82
    readonly property bool battCharging: false
    readonly property int updCount: h.empty ? 0 : 3
    readonly property string updChecked: "2 h ago"
    readonly property bool updEver: !h.empty
    readonly property bool updRestart: false
    property var downloads: []
    readonly property var jobs: h.empty ? [] : [{ kind: "hold", key: "files-xfer", name: "Files", line: "Copying 3 items · 45 %" }]
    function showJob(j) { h.said("job " + j.kind); }
    readonly property string mpArt: h.art
    readonly property bool mpHas: !h.empty
    readonly property string mpTitle: "Night Drive"
    readonly property string mpSub: "The Demo Band · First Light"
    property bool mpPlaying: true
    readonly property real mpFrac: 0.5
    readonly property string mpTimes: "0:20 / 0:40"
    readonly property bool mpCanPrev: true
    readonly property bool mpCanNext: true
    function mpToggle() { h.mpPlaying = !h.mpPlaying; h.said("toggle"); }
    function mpPrev() { h.said("prev"); }
    function mpNext() { h.said("next"); }
    property var log: []
    function said(w) { var l = h.log.slice(); l.push(w); h.log = l; }
    function openApp(which) { h.said("open " + which); }
    // pages + scratch
    property int page: 0
    function setPage(n) { h.page = n === 1 ? 1 : 0; }
    readonly property string scratchDir: "/home/demo/.local/share/nyxus/scratch"
    readonly property var scratchFiles: h.empty ? [] : [
        { name: "tidy-downloads.sh", path: h.scratchDir + "/tidy-downloads.sh", ago: "just now" },
        { name: "rename-photos.py", path: h.scratchDir + "/rename-photos.py", ago: "2 h ago" },
        { name: "ferry-times.py", path: h.scratchDir + "/ferry-times.py", ago: "yesterday" },
        { name: "disk-report.sh", path: h.scratchDir + "/disk-report.sh", ago: "3 days ago" },
        { name: "notes.txt", path: h.scratchDir + "/notes.txt", ago: "5 days ago" }]
    property string draftText: h.empty ? "" : "#!/usr/bin/env bash\n# move what is older than a month out of Downloads\nset -euo pipefail\n\nsrc=\"$HOME/Downloads\"\ndst=\"$HOME/Documents/Old downloads\"\nmkdir -p \"$dst\"\n\ncount=0\nfor f in \"$src\"/*; do\n    [ -f \"$f\" ] || continue\n    if [ \"$(find \"$f\" -mtime +30 -print)\" ]; then\n        echo \"would move: $(basename \"$f\")\"\n        count=$((count + 1))\n    fi\ndone\n\necho \"$count files are older than a month\"\n"
    property string draftPath: h.empty ? "" : h.scratchDir + "/tidy-downloads.sh"
    property string draftLang: "sh"
    property int loadSeq: 0
    property string loadText: ""
    property string loadPath: ""
    property string loadLang: "sh"
    property string saveStatus: ""
    property bool runBusy: false
    property string runOut: h.empty ? "" : "would move: boarding-pass.pdf\nwould move: ferry-timetable-autumn.pdf\nwould move: telescope-manual.pdf\nwould move: IMG_2041.jpg\n4 files are older than a month\n"
    property string runErr: ""
    property int runExit: h.empty ? -1 : 0
    property string runCmd: h.empty ? "" : "bash " + h.scratchDir + "/tidy-downloads.sh"
    property real runMs: 420
    function setDraft(t, p, l) { h.draftText = t; h.draftPath = p; h.draftLang = l; }
    function saveFile(p, t) { h.saveStatus = "saved 9:58:02 AM"; h.said("save " + p); }
    function runScript(p, t, l) { h.runBusy = true; h.said("run " + p); }
    function stopRun() { h.runBusy = false; h.said("stop"); }
    function openScratch(p) { h.said("openScratch " + p); }
    function newScratchPath(l) { return h.scratchDir + "/scratch-20261226-0958." + l; }
    readonly property var recentFiles: h.empty ? [] : [
        { name: "Ferry timetable autumn.pdf", sub: "Documents · 12 min ago", path: "/home/demo/Documents/Ferry timetable autumn.pdf" },
        { name: "Mirror Lake.jpg", sub: "Pictures · 1 h ago", path: "/home/demo/Pictures/Mirror Lake.jpg" },
        { name: "Packing list.md", sub: "Documents · 2 h ago", path: "/home/demo/Documents/Packing list.md" },
        { name: "Telescope manual.pdf", sub: "Downloads · yesterday", path: "/home/demo/Downloads/Telescope manual.pdf" },
        { name: "Cabin booking.pdf", sub: "Documents · yesterday", path: "/home/demo/Documents/Cabin booking.pdf" },
        { name: "Night Drive.flac", sub: "Music · 2 days ago", path: "/home/demo/Music/Night Drive.flac" },
        { name: "Budget 2027.ods", sub: "Documents · 3 days ago", path: "/home/demo/Documents/Budget 2027.ods" }]
    readonly property var places: [{ name: "Home", path: "/home/demo" }, { name: "Documents", path: "/home/demo/Documents" }, { name: "Downloads", path: "/home/demo/Downloads" }, { name: "Pictures", path: "/home/demo/Pictures" }, { name: "Music", path: "/home/demo/Music" }]
    function openPath(p) { h.said("openPath " + p); }
    property var clipEntries: h.empty ? [] : [
        { id: "p1", text: "Harbor Town ferry: 07:40, 09:10, 11:25", pinned: true, pinKey: "k1", kind: "text" },
        { id: "5", text: "https://example.org/telescope/filters", pinned: false, pinKey: "", kind: "text" },
        { id: "4", text: "New filter for the coffee machine", pinned: false, pinKey: "", kind: "text" },
        { id: "3", text: "[[ binary data 1.2 MiB png 1920x1200 ]]", pinned: false, pinKey: "", kind: "image" },
        { id: "2", text: "find \"$HOME/Downloads\" -mtime +30", pinned: false, pinKey: "", kind: "text" },
        { id: "1", text: "Book the cabin before Friday", pinned: false, pinKey: "", kind: "text" }]
    function clipCopy(e) { h.said("copy " + e.id); }
    function clipPin(e) { h.said("pin " + e.id); }
    function clipWipe() { h.clipEntries = []; }
    function clipDelete(e) { h.said("del " + e.id); }
    readonly property real t0: Date.now()
    property var notifHistory: h.empty ? [] : [
        { app: "Mail", summary: "Sam: See you at half past eleven", body: "The corner table by the window is ours. I will bring the map.", ts: h.t0 - 4 * 60000, urgent: false },
        { app: "Mail", summary: "Harbor Lines: your booking", body: "Two seats on the 09:10 ferry are held until Friday.", ts: h.t0 - 52 * 60000, urgent: false },
        { app: "Calendar", summary: "Coffee with Sam", body: "11:30 AM · in 1 h 32 min", ts: h.t0 - 9 * 60000, urgent: false },
        { app: "Files", summary: "Copied 12 items to Archive", body: "Pictures / Mirror Lake", ts: h.t0 - 34 * 60000, urgent: false },
        { app: "Store", summary: "3 updates are ready", body: "They install when you choose.", ts: h.t0 - 2 * 3600000, urgent: false },
        { app: "Backup", summary: "Last night's backup is complete", body: "412 files · 1.8 GB · no errors", ts: h.t0 - 8 * 3600000, urgent: false },
        { app: "System", summary: "Battery at 15 %", body: "Plug in soon.", ts: h.t0 - 26 * 3600000, urgent: true }]
    function clearHistory() { h.notifHistory = []; }
    function historyRemove(n) { h.said("remove " + n.summary); }
    function muteApp(a) { h.said("mute " + a); }
    function notifySettings() { h.said("settings"); }
    function fileAct(a, p) { h.said("act " + a); }
    function filesSheet(k, p) { h.said("sheet " + k); }
    function copyText(s) { h.said("copyText"); }
}
"""

# A real hand inside the room: a virtual keyboard and a virtual pointer of the room's own compositor (the two
# protocols a real on-screen keyboard and a remote pointer use). The window gets the keys and the click exactly as
# from a person: through the seat, the focus and the shortcuts. Nothing here can reach a real desktop: it speaks
# only to the room's own socket.      hand.py  click X Y | type letters | key ctrl+enter|ctrl+1|ctrl+2 ...
HAND = r"""import array, os, socket, struct, sys, tempfile, time


class Wire:
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.buf, self.last, self.globals = b"", 1, {}
        self.registry = self.new()
        self.send(1, 1, struct.pack("<I", self.registry))
        self.settle()

    def new(self):
        self.last += 1
        return self.last

    def send(self, obj, op, body=b"", fd=None):
        msg = struct.pack("<IHH", obj, op, 8 + len(body)) + body
        if fd is None:
            self.s.sendall(msg)
        else:
            self.s.sendmsg([msg], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))])

    def settle(self):          # wait until the compositor has answered everything sent so far
        done = self.new()
        self.send(1, 0, struct.pack("<I", done))
        while True:
            while len(self.buf) >= 8:
                obj, op, size = struct.unpack("<IHH", self.buf[:8])
                if len(self.buf) < size:
                    break
                body, self.buf = self.buf[8:size], self.buf[size:]
                if obj == 1 and op == 0:
                    sys.exit("hand: the compositor refused: %r" % body)
                if obj == self.registry and op == 0:
                    name, n = struct.unpack("<II", body[:8])
                    self.globals[body[8:8 + n - 1].decode()] = name
                if obj == done:
                    return
            got = self.s.recv(65536)
            if not got:
                sys.exit("hand: the compositor closed")
            self.buf += got

    def bind(self, what):
        if what not in self.globals:
            print("hand: none (this compositor has no %s)" % what)
            sys.exit(3)
        obj, name = self.new(), what.encode() + b"\0"
        self.send(self.registry, 0, struct.pack("<II", self.globals[what], len(name)) + name + b"\0" * (-len(name) % 4) + struct.pack("<II", 1, obj))
        return obj


w = Wire()
ms = lambda: int(time.monotonic() * 1000) & 0xffffffff
W, H = int(os.environ.get("HAND_W", 1920)), int(os.environ.get("HAND_H", 1200))
CODE = dict(zip("qwertyuiop", range(16, 26))) | dict(zip("asdfghjkl", range(30, 39))) | dict(zip("zxcvbnm", range(44, 51))) | {"enter": 28, "1": 2, "2": 3}
kb = ptr = None


def keyboard():
    global kb
    if kb:
        return
    seat, mgr = w.bind("wl_seat"), w.bind("zwp_virtual_keyboard_manager_v1")
    kb = w.new()
    w.send(mgr, 0, struct.pack("<II", seat, kb))
    keymap = b'xkb_keymap { xkb_keycodes { include "evdev+aliases(qwerty)" }; xkb_types { include "complete" }; xkb_compat { include "complete" }; xkb_symbols { include "pc+us+inet(evdev)" }; };\0'
    f = tempfile.TemporaryFile()
    f.write(keymap)
    f.flush()
    w.send(kb, 0, struct.pack("<II", 1, len(keymap)), f.fileno())
    w.settle()
    time.sleep(0.25)


def key(code, ctrl=False):
    w.send(kb, 2, struct.pack("<IIII", 4 if ctrl else 0, 0, 0, 0))
    w.send(kb, 1, struct.pack("<III", ms(), code, 1))
    w.settle()
    time.sleep(0.03)
    w.send(kb, 1, struct.pack("<III", ms(), code, 0))
    w.send(kb, 2, struct.pack("<IIII", 0, 0, 0, 0))
    w.settle()
    time.sleep(0.03)


todo = sys.argv[1:]
while todo:
    what = todo.pop(0)
    if what == "click":
        x, y = int(float(todo.pop(0))), int(float(todo.pop(0)))
        if not ptr:
            mgr, ptr = w.bind("zwlr_virtual_pointer_manager_v1"), w.new()
            w.send(mgr, 0, struct.pack("<II", 0, ptr))
            w.settle()
        for dx in (-6, -2, 0):          # it arrives, as a hand does
            w.send(ptr, 1, struct.pack("<IIIII", ms(), x + dx, y, W, H))
            w.send(ptr, 4)
            w.settle()
            time.sleep(0.05)
        for down in (1, 0):
            w.send(ptr, 2, struct.pack("<III", ms(), 0x110, down))
            w.send(ptr, 4)
            w.settle()
            time.sleep(0.08)
    elif what == "type":
        keyboard()
        for c in todo.pop(0):
            key(CODE[c])
    elif what == "key":
        keyboard()
        k = todo.pop(0)
        key(CODE[k.split("+")[-1]], ctrl=k.startswith("ctrl+"))
    else:
        sys.exit("hand: what is %r" % what)
time.sleep(0.3)
print("hand: ok")
"""

# the sheet in a plain window as large as the screen: the invented host, or the real one (DropHost.qml)
NEW = r"""import QtQuick
import Quickshell
FloatingWindow {
    id: w
    readonly property bool mock: Quickshell.env("DROP_MOCK") === "1"
    property bool hostOpen: Quickshell.env("DROP_OPEN") !== "0"
    property var kept: null          // a step can keep a value for a later one
    property alias sheet: sheet
    readonly property var host: w.mock ? mockLoader.item : liveHost.item
    color: Theme.void_
    implicitWidth: 1920; implicitHeight: 1200
    Loader { id: mockLoader; active: w.mock; sourceComponent: VDropMock { art: Quickshell.env("DROP_ART") || "" } }
    Loader { id: liveHost; active: !w.mock; sourceComponent: DropHost { open: w.hostOpen } }
    DropGlance {
        id: sheet
        host: w.host
        x: Math.round((w.width - sheet.sheetW) / 2); y: 0
        maxW: w.width - Theme.s8 * 2
        maxH: w.height - 120
    }
}
"""

# the real PullGlance beside an empty window (a room has no layer surfaces: its sheet is built but not shown)
PULL = r"""import QtQuick
import Quickshell
FloatingWindow {
    id: w
    color: Theme.void_
    implicitWidth: 1920; implicitHeight: 1200
    PullGlance { id: pull }
}
"""

R.PROBE = R.PROBE.replace("    function named(n)", r"""    function rect(it) { var p = it.mapToItem(win.contentItem, 0, 0); return { x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height }; }
    function frames() { var o = []; root.walk(function (it) { if (it.inset !== undefined && it.lead !== undefined && it.capH !== undefined && it.title !== undefined) o.push(it); }); return o; }
    // frames that lie over one another
    function onTop() {
        var o = [], f = root.frames().map(function (x) { return { n: x.title, r: root.rect(x) }; });
        for (var a = 0; a < f.length; a++) for (var b = a + 1; b < f.length; b++) {
            var p = f[a].r, q = f[b].r;
            if (Math.min(p.r, q.r) - Math.max(p.x, q.x) > 1 && Math.min(p.b, q.b) - Math.max(p.y, q.y) > 1) o.push(f[a].n + " | " + f[b].n);
        }
        return o;
    }
    // frames and words that leave the sheet, and words that leave the frame they stand in (what a list has scrolled away is not on show)
    function astray() {
        var o = [], s = root.rect(win.sheet);
        root.frames().forEach(function (f) { var r = root.rect(f); if (r.x < s.x - 1 || r.r > s.r + 1 || r.y < s.y - 1 || r.b > s.b + 1) o.push("frame " + f.title); });
        root.walk(function (t) {
            if (typeof t.text !== "string" || t.text.trim() === "" || t.contentWidth === undefined) return;
            var a = root.rect(t), w = Math.min(t.width, t.contentWidth);
            for (var p = t.parent; p; p = p.parent) {
                if (p.clip === true) { var c = root.rect(p); if (a.y >= c.b - 1 || a.b <= c.y + 1 || a.b > c.b + 1 || a.y < c.y - 1) return; }
                if (p.inset !== undefined && p.lead !== undefined && p.capH !== undefined && p !== t.parent) {
                    var f = root.rect(p);
                    if (a.x < f.x - 1 || a.x + w > f.r + 1 || a.y < f.y - 1 || a.b > f.b + 1) o.push(t.text.slice(0, 40) + " (" + p.title + ")");
                    return;
                }
            }
        });
        return o;
    }
    // a press on the thing of this name, through its own tap handler
    function tap(n) {
        var it = root.named(n);
        if (!it) return false;
        for (var k = 0; k < it.data.length; k++) {
            var d = it.data[k];
            if (d && typeof d.tapped === "function" && d.gesturePolicy !== undefined) { d.tapped(null, Qt.LeftButton); return true; }
        }
        return false;
    }
    // the thing of this name whether it is shown or not (named() sees only what is on show): a hidden page's fields
    function hid(n) {
        var r = null;
        (function w(it) { if (!it || r) return; if (it.objectName === n) { r = it; return; } for (var k = 0; k < it.children.length; ++k) w(it.children[k]); })(win.contentItem);
        return r;
    }
    // where the keyboard is and what holds the sheet open
    function kb() {
        var s = win.sheet, e = root.hid("dropEditor"), o = { page: s.page, keep: s.keepOpen, typing: s.typing, sheet: s.activeFocus, ed: e.activeFocus, text: e.text,
                  path: root.hid("dropPath").editing, note: root.hid("dropNoteFilter").editing, noteText: root.hid("dropNoteFilter").text,
                  files: root.hid("dropFileFilter").editing, busy: win.host.runBusy === true, log: (win.host.log || []).join("|") };
        return o;
    }
    function wordsIn(n) { var o = [], it = root.named(n); if (it) root.walk(function (t) { if (typeof t.text === "string" && t.text.trim() !== "" && t.font !== undefined) o.push(t.text); }, it); return o; }
    function look() {
        var s = win.sheet;
        return { w: s.sheetW, h: s.sheetH, page: s.page, keep: s.keepOpen, top: root.onTop(), astray: root.astray(),
                 frames: root.frames().map(function (f) { return f.title; }), screen: [win.contentItem.width, win.contentItem.height] };
    }
    function named(n)""", 1)


def ok(good, what, more=""):
    global bad
    bad += not good
    print("%-5s %s%s" % ("ok" if good else "FAIL", what, "" if good or more == "" else "   " + str(more)[:700]), flush=True)


def png(p, w, h):
    def part(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    p.write_bytes(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress((b"\0" + bytes((120, 40, 90)) * w) * h)) + part(b"IEND", b""))


def room(app="VDrop", mock=True, scale=None, opened=True):
    r = R.Room(QS, app=app, opened="true")
    (r.tree / "VDropMock.qml").write_text(MOCK)
    (r.tree / "VDrop.qml").write_text(NEW)
    (r.tree / "VPull.qml").write_text(PULL)
    with open(r.tree / "qmldir", "a") as f:
        f.write("\nVDrop 1.0 VDrop.qml\nVDropMock 1.0 VDropMock.qml\nVPull 1.0 VPull.qml\n")
    png(r.home / "cover.png", 64, 64)
    r.env.update({"DROP_MOCK": "1" if mock else "0", "DROP_OPEN": "1" if opened else "0", "DROP_ART": "file://" + str(r.home / "cover.png")})
    s = {"schema_version": 5, "look_set": "ice"}
    if scale:
        s["font_scale"] = scale
    (r.home / ".config/nyxus/settings.json").write_text(json.dumps(s))
    if os.path.exists("/usr/bin/timeout"):
        (r.bin / "timeout").symlink_to("/usr/bin/timeout")      # the host runs a script under `timeout 60`
    if not mock and os.path.exists("/usr/bin/setpriv"):
        (r.bin / "setpriv").symlink_to("/usr/bin/setpriv")      # Sys starts its machine reader under setpriv
    (r.st / "hand.py").write_text(HAND)
    return r


def hand(*what):
    """a step's shell line: the real hand does this in the room, and writes down how it went"""
    return "/usr/bin/python3 -I -B $ST/hand.py %s >> $ST/hand.log 2>&1" % " ".join(str(x) for x in what)


def shot(name):
    return {"shot": "%s/%s.png" % (SHOTS, name)} if SHOTS else {}


SECTIONS = ["Today", "The sky", "The machine", "Running now", "Notifications", "Clipboard", "Recent files"]
SEL = "named('dropPages').selected(%d)"


def fits(tag, g, w, h):
    """the sheet inside the screen it hangs in, nothing over another thing, nothing outside its frame"""
    ok(bool(g) and g["w"] <= w - 48 and g["h"] <= h - 120 and g["h"] >= 420, "%s: the sheet stands inside the screen (%s x %s of %d x %d)" % (tag, g.get("w"), g.get("h"), w, h), g)
    ok(g.get("top") == [], "%s: no frame lies over another" % tag, g.get("top"))
    ok(g.get("astray") == [], "%s: no frame leaves the sheet and no word its frame" % tag, g.get("astray"))


def sized(said, name, w):
    got = said.get(name) or {}
    if not got or abs(got["size"][0] - w) > 12:
        if R.REAL["wlr-randr"]:
            ok(False, "%s: the window took the size" % name, got.get("size"))
        else:
            print("--    %s: left out, wlr-randr is not installed" % name)
        return None
    return got


if "glance" in want:
    print("== the two pages, with every reading known")
    r = room()
    try:
        steps = [
            {"n": "open", "size": "1920x1200", "hold": 900, "until": "win.sheet.sheetH > 0 && has('Today')", "most": 12000, "get": "look()"},
            {"n": "glance", "size": "1920x1200", "hold": 700, "get": "look()", **shot("t0248-glance-1920x1200")},
            {"n": "taps", "js": "tap('dropToday'); tap('dropSky'); tap('dropMachine'); tap('dropSong'); tap('dropUpdates'); named('dropPlay').pressed(); named('dropNext').pressed(); named('dropPrev').pressed()",
             "hold": 300, "get": "win.host.log.join('|')"},
            {"n": "scripts", "js": SEL % 1, "hold": 600, "get": "({ l: look(), host: win.host.page, ed: named('dropEditor').text.length })", **shot("t0248-scripts-1920x1200")},
            {"n": "type", "js": "named('dropEditor').text = 'echo kept-T0248\\n'; " + SEL % 0, "hold": 500,
             "get": "({ page: win.sheet.page, host: win.host.page, draft: win.host.draftText, says: named('dropPageSays').text })"},
            {"n": "back", "js": SEL % 1, "hold": 500, "get": "({ page: win.sheet.page, ed: named('dropEditor').text })"},
            {"n": "run", "js": "win.sheet.run(); " + SEL % 0, "hold": 500, "get": "({ busy: win.host.runBusy, keep: win.sheet.keepOpen, says: named('dropPageSays').text, jobs: wordsIn('dropJobs'), log: win.host.log.join('|') })"},
            {"n": "stop", "hold": 400, "get": "(function () { var p = press('Stop'); return { pressed: p, busy: win.host.runBusy, log: win.host.log.join('|') }; })()"},
            {"n": "asked", "js": "named('dropBand').scriptAsked()", "hold": 400, "get": "win.sheet.page"},
            {"n": "1080-glance", "size": "1920x1080", "js": SEL % 0, "hold": 900, "get": "look()"},
            {"n": "768-glance", "size": "1366x768", "hold": 1000, "get": "look()", **shot("t0248-glance-1366x768")},
            {"n": "768-scripts", "size": "1366x768", "js": SEL % 1, "hold": 700, "get": "look()", **shot("t0248-scripts-1366x768")},
            {"n": "dead", "size": "1920x1200", "js": "win.host.dead = true; " + SEL % 0, "hold": 900, "get": "({ l: look(), next: wordsIn('dropNextNone') })"},
            {"n": "empty", "js": "win.host.dead = false; win.host.empty = true", "hold": 900,
             "get": "({ l: look(), cpu: wordsIn('dropVit-cpu'), gpu: wordsIn('dropVit-gpu'), mem: wordsIn('dropVit-mem'), heat: wordsIn('dropVit-temp'), clock: wordsIn('dropToday') })", **shot("t0248-quiet-1920x1200")},
        ]
        said = r.run(steps, secs=150)
        ok(r.done() and not r.errors(), "every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-700:])
        g = said.get("glance") or {}
        t = g.get("texts", [])
        look = g.get("got") or {}
        ok((said.get("open") or {}).get("met") is True and (said.get("open") or {}).get("ms", 9e9) < 3000, "the sheet is there at once", (said.get("open") or {}).get("ms"))
        ok(look.get("page") == 0 and all(s in t for s in SECTIONS) and sorted(look.get("frames", [])) == sorted(SECTIONS), "page 1: every section is shown, each in its frame", look.get("frames"))
        for word in ("9:58", "AM", "Saturday, 26 December", "Coffee with Sam", "in 1 h 32 min", "41°", "Partly cloudy", "HARBOR TOWN", "NOW", "PROCESSOR", "GRAPHICS", "MEMORY", "HEAT", "18", "46 °C",
                     "Night Drive", "0:20 / 0:40", "Files", "Copying 3 items · 45 %", "3 ready to install", "checked 2 h ago", "82%", "On battery",
                     "Sam: See you at half past eleven", "Harbor Town ferry: 07:40, 09:10, 11:25", "Ferry timetable autumn.pdf", "PIN OPEN", "Glance", "Scripts"):
            if word not in t:
                ok(False, "page 1 shows: " + word, t)
        ok(not any(x in t for x in ("Run  ▶", "OUTPUT", "EDITOR")), "page 1: the editor is not on it", [x for x in t if x in ("Run  ▶", "OUTPUT", "EDITOR")])
        if sized(said, "glance", 1920):
            fits("1920x1200 page 1", look, 1920, 1200)
        log = (said.get("taps") or {}).get("got") or ""
        ok(all(w in log.split("|") for w in ("open calendar", "open weather", "open sysmon", "open media", "open store", "toggle", "next", "prev")), "a reading opens its app; previous, play and next reach the player", log)
        sc = (said.get("scripts") or {}).get("got") or {}
        t2 = (said.get("scripts") or {}).get("texts", [])
        ok(sc.get("l", {}).get("page") == 1 and sc.get("host") == 1, "one click turns to the editor's page, and the host keeps the choice", sc)
        ok(all(w in t2 for w in ("Scratch & scripts", "RECENT", "EDITOR", "OUTPUT", "New", "Save", "Run  ▶", "tidy-downloads.sh", "EXIT 0  ·  0.42s")) and "The machine" not in t2 and sc.get("ed", 0) > 100,
           "page 2: the editor with its text, Save and Run, the scratch files and the output; the glance is not on it", t2)
        ok("9:58 AM" in " ".join(t2), "page 2 still tells the time", [x for x in t2 if "9:58" in x])
        if sized(said, "scripts", 1920):
            fits("1920x1200 page 2", sc.get("l") or {}, 1920, 1200)
        ty = (said.get("type") or {}).get("got") or {}
        ok(ty.get("page") == 0 and ty.get("draft") == "echo kept-T0248\n" and "kept" in str(ty.get("says")), "typed text goes to the host's draft, and page 1 says it is kept", ty)
        ok(((said.get("back") or {}).get("got") or {}).get("ed") == "echo kept-T0248\n", "what was typed is still in the editor after a change of page", (said.get("back") or {}).get("got"))
        ru = (said.get("run") or {}).get("got") or {}
        ok(ru.get("busy") is True and ru.get("keep") is True and "running" in str(ru.get("says")) and "running…" in ru.get("jobs", []) and any(str(x).startswith("Script ·") for x in ru.get("jobs", [])) and "Stop" in ru.get("jobs", []),
           "a running script is said on page 1, with Stop, and holds the sheet open", ru)
        st = (said.get("stop") or {}).get("got") or {}
        ok(st.get("pressed") is True and st.get("busy") is False and "stop" in str(st.get("log")).split("|"), "Stop on page 1 stops it", st)
        ok((said.get("asked") or {}).get("got") == 1, "a click on the script's line turns to the editor", (said.get("asked") or {}).get("got"))
        for name, w, h in (("1080-glance", 1920, 1080), ("768-glance", 1366, 768), ("768-scripts", 1366, 768)):
            got = sized(said, name, w)
            if got:
                fits(name, got["got"] or {}, w, h)
                if name == "768-glance":
                    ok(all(s in got["texts"] for s in SECTIONS), "1366x768: every section is still shown", got["texts"])
        de = (said.get("dead") or {})
        td = de.get("texts", [])
        ok("The calendar could not be read." in td and "CALENDAR UNREAD" in td and "No forecast" in td and "NO FORECAST YET" in td and all(s in td for s in SECTIONS),
           "dead helpers: the calendar and the forecast SAY so, every section still stands", td)
        em = (said.get("empty") or {})
        te, ge = em.get("texts", []), em.get("got") or {}
        ok(all(w in te for w in ("Nothing playing", "Nothing is working in the background", "Not checked yet", "No notifications yet", "Nothing copied yet", "No recent files", "Your day is clear from here.")),
           "nothing anywhere: every part says what is missing", te)
        ok(all("—" in ge.get(k, []) and "not read yet" in ge.get(k, []) and "0" not in ge.get(k, []) for k in ("cpu", "gpu", "mem", "heat")),
           "an unread figure is a dash and says so, never a zero", {k: ge.get(k) for k in ("cpu", "gpu", "mem", "heat")})
        ok("9:58" in ge.get("clock", []) and all(s in te for s in SECTIONS), "the time still stands, and every section", ge.get("clock"))
        fits("nothing anywhere", ge.get("l") or {}, 1920, 1200)
    finally:
        r.close()

if "large" in want:
    print("== Large text")
    r = room(scale=1.25)
    try:
        steps = [{"n": "open", "size": "1920x1200", "hold": 900, "until": "win.sheet.sheetH > 0 && has('Today')", "most": 12000, "quiet": True},
                 {"n": "L1200-glance", "size": "1920x1200", "hold": 900, "get": "look()", **shot("t0248-glance-large-1920x1200")},
                 {"n": "L768-glance", "size": "1366x768", "hold": 1000, "get": "look()", **shot("t0248-glance-large-1366x768")},
                 {"n": "L768-scripts", "size": "1366x768", "js": SEL % 1, "hold": 800, "get": "look()", **shot("t0248-scripts-large-1366x768")},
                 {"n": "L1200-scripts", "size": "1920x1200", "hold": 900, "get": "look()"}]
        said = r.run(steps, secs=120)
        ok(r.done() and not r.errors(), "Large text: every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-700:])
        for name, w, h in (("L1200-glance", 1920, 1200), ("L768-glance", 1366, 768), ("L768-scripts", 1366, 768), ("L1200-scripts", 1920, 1200)):
            got = sized(said, name, w)
            if got:
                fits("Large text " + name[1:], got["got"] or {}, w, h)
                if name.endswith("glance"):
                    ok(all(s in got["texts"] for s in SECTIONS) and "Coffee with Sam" in got["texts"] and "Night Drive" in got["texts"], "Large text %s: every section and its readings are shown" % name[1:], got["texts"])
    finally:
        r.close()

# the shell's own singletons (reminders, the clock) ask their helpers at start; the drop's host has
# exactly these: the calendar's range and its two `python3 -c` listings (scratch folder, recent files)
def mine(lines):
    return [x for x in lines if "calendar-io.py range" in x or x.startswith("-c ")]


if "real" in want:
    print("== the real host over a scratch HOME")
    r = room(mock=False, opened=False)
    try:
        now = int(time.time())
        fx = {"v": 1, "ok": True, "at": now, "place": {"name": "Harbor Town"}, "units": "imperial",
              "now": {"temp": 41, "text": "Partly cloudy", "kind": "partly", "day": True},
              "hours": [{"h": (9 + k) % 24, "temp": 41 + k, "kind": "partly", "pop": 10 * k, "day": True} for k in range(8)],
              "days": [{"hi": 48, "lo": 34}]}
        cache = r.home / ".cache/nyxus"
        cache.mkdir(parents=True)
        (cache / "forecast.json").write_text(json.dumps(fx))
        (cache / "fx-old.json").write_text(json.dumps({**fx, "at": now - 5 * 3600}))
        (cache / "fx-none.json").write_text(json.dumps({"v": 1, "ok": False, "empty": True, "at": now}))
        scratch = r.home / ".local/share/nyxus/scratch"
        scratch.mkdir(parents=True)
        (scratch / "hello.sh").write_text("#!/usr/bin/env bash\necho hello\n")
        (r.home / "Documents/Plan for the ferry.md").write_text("plan\n")
        (r.home / "Downloads").mkdir()
        (r.home / "Downloads/telescope-manual.pdf.part").write_bytes(b"x" * 300000)
        (r.home / ".local/share/recently-used.xbel").write_text(
            '<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0"><bookmark href="file://%s" visited="2026-12-27T10:00:00Z" modified="2026-12-27T10:00:00Z"/></xbel>\n'
            % str(r.home / "Documents/Plan for the ferry.md").replace(" ", "%20"))
        reopen = "win.hostOpen = false; win.hostOpen = true"
        body = "#!/usr/bin/env bash\\nsleep 3\\necho done-T0248\\n"
        steps = [
            {"n": "shut", "size": "1920x1200", "sh": "echo hang > $ST/mode", "hold": 2500, "get": "({ calls: 0, vit: Sys.vitalsActive, read: win.host.calRead, files: win.host.recentFiles.length })", "quiet": True},
            {"n": "hung", "sh": "cp $ST/calls $ST/calls.shut", "js": "win.hostOpen = true", "hold": 1300, "get": "({ l: look(), next: wordsIn('dropNextNone'), read: win.host.calRead, failed: win.host.calFailed, vit: Sys.vitalsActive })"},
            {"n": "dead", "sh": "echo dead > $ST/mode", "js": reopen, "hold": 600, "until": "win.host.calFailed", "most": 9000, "get": "({ next: wordsIn('dropNextNone'), files: win.host.recentFiles.length })"},
            {"n": "garbage", "sh": "echo garbage > $ST/mode", "js": reopen, "hold": 1500, "until": "win.host.calFailed", "most": 9000, "get": "wordsIn('dropNextNone')"},
            {"n": "ok", "sh": "echo ok > $ST/mode", "js": reopen, "hold": 600, "until": "win.host.calRead && win.host.recentFiles.length > 0 && win.host.scratchFiles.length > 0", "most": 12000,
             "get": "({ next: wordsIn('dropNextNone'), jobs: wordsIn('dropJobs'), scratch: win.host.scratchFiles.map(function (f) { return f.name; }), sky: wordsIn('dropSky'), l: look() })", **shot("t0248-real-host-1920x1200")},
            {"n": "old", "sh": "cp $HOME/.cache/nyxus/fx-old.json $HOME/.cache/nyxus/forecast.json", "js": reopen, "hold": 500, "until": "win.host.wxOld !== ''", "most": 8000, "get": "wordsIn('dropSky')"},
            {"n": "none", "sh": "cp $HOME/.cache/nyxus/fx-none.json $HOME/.cache/nyxus/forecast.json", "js": reopen, "hold": 500, "until": "!win.host.wxHas", "most": 8000, "get": "wordsIn('dropSky')"},
            {"n": "type", "js": SEL % 1 + "; win.sheet.newScratch(); named('dropEditor').text = '" + body + "'", "hold": 2200, "get": "({ page: win.host.page, path: win.host.draftPath })"},
            {"n": "closed", "sh": "cp $HOME/.local/share/nyxus/scratch/.draft.json $ST/draft.json", "js": "win.hostOpen = false", "hold": 700, "get": "named('dropEditor').text", "quiet": True},
            {"n": "again", "js": "win.hostOpen = true", "hold": 900, "get": "({ ed: named('dropEditor').text, page: win.sheet.page })"},
            {"n": "run", "js": "win.sheet.run(); " + SEL % 0, "hold": 300, "until": "win.host.runBusy", "most": 5000, "get": "({ busy: win.host.runBusy, page: win.sheet.page, jobs: wordsIn('dropJobs'), says: named('dropPageSays').text, keep: win.sheet.keepOpen })"},
            {"n": "ran", "hold": 1500, "until": "!win.host.runBusy && win.host.runExit >= 0", "most": 15000, "get": "({ exit: win.host.runExit, out: win.host.runOut, jobs: wordsIn('dropJobs'), page: win.sheet.page })"},
            {"n": "rest", "sh": "sleep 1.6; cp $ST/calls $ST/calls.rest", "js": "win.hostOpen = false", "hold": 5000, "get": "({ vit: Sys.vitalsActive })", "quiet": True},
        ]
        said = r.run(steps, secs=200)
        ok(r.done() and not r.errors(), "every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-900:])

        def got(n):
            return (said.get(n) or {}).get("got") or {}
        calls = (r.st / "calls").read_text().splitlines()
        shut = (r.st / "calls.shut").read_text().splitlines() if (r.st / "calls.shut").exists() else ["?"]
        ok(shut != ["?"] and mine(shut) == [] and got("shut").get("vit") is False and got("shut").get("read") is False, "before the first pull the host asks no helper and the machine is not read for it", [mine(shut)[:4], got("shut")])
        h = said.get("hung") or {}
        hg = h.get("got") or {}
        ok(all(s in h.get("texts", []) for s in SECTIONS) and hg.get("read") is False and hg.get("failed") is False and hg.get("next") == ["—"] and hg.get("vit") is True,
           "every helper hangs: the sheet is whole at once, the unread calendar is a dash, and nothing is invented", [hg, h.get("texts")])
        ok("41°" in h.get("texts", []) and "HARBOR TOWN" in h.get("texts", []), "what is already at hand (the forecast) stands while the slow readings are awaited", [x for x in h.get("texts", []) if "°" in x][:6])
        fits("the real host", hg.get("l") or {}, 1920, 1200)
        ok(got("dead").get("next") == ["The calendar could not be read."] and got("dead").get("files") == 0, "the helpers die: the calendar says it could not be read; the lists are empty, not broken", got("dead"))
        ok(got("garbage") == ["The calendar could not be read."], "the helpers answer nonsense: said the same way", got("garbage"))
        g = got("ok")
        ok(g.get("next") == ["Your day is clear from here."], "the helpers answer: an empty day is told as one", g.get("next"))
        ok("hello.sh" in g.get("scratch", []), "the scratch folder's file is found", g.get("scratch"))
        t = (said.get("ok") or {}).get("texts", [])
        ok("Plan for the ferry.md" in t, "the recent file is in the list", [x for x in t if "Plan" in x])
        ok("Download" in g.get("jobs", []) and any("telescope-manual.pdf" in x and "KB" in x for x in g.get("jobs", [])), "a download still being written is told under Running now", g.get("jobs"))
        ok("41°" in g.get("sky", []) and "Partly cloudy" in g.get("sky", []) and "NOW" in g.get("sky", []) and "HARBOR TOWN" in g.get("sky", []), "the forecast cache gives the sky and its next hours", g.get("sky"))
        ok(any(str(x).startswith("FROM ") for x in got("old")) and "41°" in got("old"), "a forecast five hours old is named as old", got("old"))
        ok("No forecast" in got("none") and "NO FORECAST YET" in got("none") and "—" in got("none"), "no forecast: a dash and the words, no invented sky", got("none"))
        ty = got("type")
        ok(ty.get("page") == 1 and str(ty.get("path", "")).startswith(str(r.home / ".local/share/nyxus/scratch/scratch-")), "New gives the editor a path in the scratch folder", ty)
        try:
            d = json.loads((r.st / "draft.json").read_text())
        except (OSError, ValueError) as e:
            d = {"error": str(e)}
        ok(d.get("text", "").endswith("echo done-T0248\n") and d.get("page") == 1, "the draft and the chosen page are written down (they survive a restart)", d)
        ok((said.get("closed") or {}).get("got", "").endswith("echo done-T0248\n") and got("again").get("ed", "").endswith("echo done-T0248\n") and got("again").get("page") == 1,
           "the sheet closes and opens again: the typed text and the page are as they were", [(said.get("closed") or {}).get("got"), got("again")])
        ru = got("run")
        ok(ru.get("busy") is True and ru.get("page") == 0 and "running…" in ru.get("jobs", []) and "Stop" in ru.get("jobs", []) and ru.get("keep") is True, "a real script runs on while page 1 is shown, and is told there", ru)
        ra = got("ran")
        ok(ra.get("exit") == 0 and "done-T0248" in str(ra.get("out")) and any("finished · exit 0" in x for x in ra.get("jobs", [])) and ra.get("page") == 0, "it finishes by itself: exit 0 and its output, told on page 1", ra)
        rest = (r.st / "calls.rest").read_text().splitlines() if (r.st / "calls.rest").exists() else ["?"]
        ok(len(mine(calls)) > 3 and mine(calls) == mine(rest) and got("rest").get("vit") is False, "shut again: the host asks no helper for five seconds, and the machine's faster reading is let go", [len(mine(calls)), len(mine(rest)), calls[len(rest):][:4], got("rest")])

        # ---- VER-0656: what has passed is not "what comes next" (the real host and the real clock)
        rows = "win.host.nextToday.map(function (e) { return [e.title, e.away]; })"
        past = "{ ms: Date.now() - 2 * 3600000, time: 'two hours back', title: 'Past meeting', colour: '', kind: 'event' }"
        soon = "{ ms: Date.now() + 50 * 60000, time: 'soon', title: 'Soon meeting', colour: '', kind: 'event' }"
        steps = [
            {"n": "read", "size": "1920x1200", "sh": "echo ok > $ST/mode", "js": "win.sheet.showPage(0); win.hostOpen = true", "hold": 500,
             "until": "win.host.calRead", "most": 12000, "get": "win.sheet.page", "quiet": True},
            {"n": "both", "js": "win.host.calEventsToday = [%s, %s]" % (past, soon), "hold": 400, "get": "({ rows: %s, words: wordsIn('dropToday') })" % rows},
            {"n": "only-past", "js": "win.host.calEventsToday = [%s]" % past, "hold": 400, "get": "({ rows: %s, none: wordsIn('dropNextNone'), words: wordsIn('dropToday') })" % rows},
            {"n": "dead-later", "sh": "echo dead > $ST/mode", "js": reopen, "hold": 600, "until": "win.host.calFailed", "most": 9000,
             "get": "({ kept: win.host.calEventsToday.length, rows: %s, words: wordsIn('dropToday') })" % rows},
            {"n": "away", "get": "[-7200000, -1, 0, 20000, 600000, 3900000].map(function (t) { return win.host._away(t); })", "quiet": True},
            # held open past an event: one that begins this very minute is still told; when the clock leaves its minute it goes, by itself
            {"n": "read-again", "sh": "echo ok > $ST/mode", "js": reopen, "hold": 500, "until": "win.host.calRead", "most": 12000, "quiet": True},
            {"n": "held", "js": "win.host.calEventsToday = [{ ms: Date.now(), time: 'this minute', title: 'Begins this minute', colour: '', kind: 'event' }]; win.kept = %s" % rows,
             "hold": 300, "until": "win.host.nextToday.length === 0", "most": 70000, "get": "({ first: win.kept, rows: %s, none: wordsIn('dropNextNone'), words: wordsIn('dropToday') })" % rows},
            {"n": "shut-again", "js": "win.host.calEventsToday = []; win.hostOpen = false", "hold": 300, "quiet": True},
        ]
        said = r.run(steps, secs=140)
        ok(r.done() and not r.errors(), "the passed event: every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-900:])
        b = got("both")
        ok(len(b.get("rows", [])) == 1 and b["rows"][0][0] == "Soon meeting" and re.fullmatch(r"in (49|50|51) min", str(b["rows"][0][1])) is not None,
           "an event two hours back is not in what comes next; the one in 50 minutes is, with its distance", b.get("rows"))
        ok("Soon meeting" in b.get("words", []) and "Past meeting" not in b.get("words", []) and "now" not in b.get("words", []), "and the sheet shows it so: no row for the passed one, no 'now'", b.get("words"))
        op = got("only-past")
        ok(op.get("rows") == [] and op.get("none") == ["Your day is clear from here."] and "now" not in op.get("words", ["now"]), "nothing but a passed event: the day is clear from here", op)
        dl = got("dead-later")
        ok(dl.get("kept") == 1 and dl.get("rows") == [] and "The calendar could not be read." in dl.get("words", []) and "CALENDAR UNREAD" in dl.get("words", [])
           and "Past meeting" not in dl.get("words", []) and "now" not in dl.get("words", []),
           "a later pull whose helper is dead: the passed event it still holds is not shown beside CALENDAR UNREAD", dl)
        ok(got("away") == ["", "", "now", "now", "in 10 min", "in 1 h 5 min"], "a time that has passed is never 'now': it has no words", got("away"))
        he = said.get("held") or {}
        hg = he.get("got") or {}
        ok(len(hg.get("first") or []) == 1 and hg["first"][0][0] == "Begins this minute" and hg["first"][0][1] in ("now", "in 1 min"), "an event that begins this very minute is still told", hg.get("first"))
        ok(he.get("met") is True and hg.get("rows") == [] and hg.get("none") == ["Your day is clear from here."] and "now" not in hg.get("words", ["now"]),
           "the sheet held open past it: when the clock leaves that minute the row goes by itself (waited %.0f s)" % (he.get("ms", 0) / 1000), [he.get("met"), hg])

        # ---- the machine, read for real (Sys's own reader, this computer's /proc and /sys)
        if (r.bin / "setpriv").exists():
            cells = "win.host.vit.map(function (c) { return [c.key, c.has, c.read, c.val, c.hist.length]; })"
            steps = [{"n": "live", "size": "1920x1200", "sh": "echo ok > $ST/mode", "js": "win.hostOpen = true", "hold": 600, "until": "Sys.histCpu.length >= 3", "most": 20000,
                      "get": "({ n: Sys.histCpu.length, cells: %s, words: wordsIn('dropMachine'), l: look() })" % cells, **shot("t0248-real-machine-1920x1200")},
                     {"n": "let", "js": "win.hostOpen = false", "hold": 5200, "get": "({ n: Sys.histCpu.length, g: win.host.histGpu.length, vit: Sys.vitalsActive })", "quiet": True},
                     {"n": "still", "hold": 5200, "get": "({ n: Sys.histCpu.length, g: win.host.histGpu.length })", "quiet": True}]
            said = r.run(steps, secs=70)
            ok(r.done() and not r.errors(), "the machine: every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-900:])
            lv = got("live")
            cell = {c[0]: c for c in lv.get("cells", [])}
            ok(lv.get("n", 0) >= 3 and cell.get("cpu", [0, 0, 0])[2] is True and cell.get("mem", [0, 0, 0])[2] is True and cell["cpu"][4] >= 3 and 0 < cell["mem"][3] <= 100,
               "pulled down, the machine is read within seconds: the processor and the memory show this computer's own figures and a line of real samples", lv.get("cells"))
            w = lv.get("words", [])
            ok(len(w) > 4 and w[w.index("PROCESSOR") + 1:][:3].count("—") == 0 and "not read yet" not in w[w.index("PROCESSOR"):w.index("GRAPHICS")],
               "the processor's cell shows its figure, not the dash of an unread one", w)
            ok(all((not c[1]) or c[2] or c[0] in ("gpu", "temp") for c in lv.get("cells", [])) and all(c[4] == 0 for c in lv.get("cells", []) if not c[2]),
               "a part this computer cannot read draws no line (never an invented one)", lv.get("cells"))
            fits("the real machine", lv.get("l"), 1920, 1200)
            le, st = got("let"), got("still")
            ok(le.get("vit") is False and st.get("n", 99) - le.get("n", 0) <= 1 and st.get("g") == le.get("g"),
               "shut: the two-second reading is let go (at most the shell's own slow one goes on) and the host gathers nothing", [le, st])
        else:
            print("skip  the machine's real reading: setpriv is not on this computer")
    finally:
        r.close()

if "pull" in want:
    print("== the real PullGlance")
    r = room(app="VPull", mock=False)
    try:
        steps = [{"n": "shut", "size": "1920x1200", "hold": 2200, "get": "({ h: Bus.pullDownSheetH, open: Bus.pullDownOpen, vit: Sys.vitalsActive })", "quiet": True},
                 {"n": "down", "sh": "cp $ST/calls $ST/calls.shut", "js": "Bus.pullDownOpen = true", "hold": 500, "until": "Bus.pullDownSheetH > 0", "most": 8000, "get": "({ h: Bus.pullDownSheetH, screen: Bus.pullDownScreen, vit: Sys.vitalsActive })", "quiet": True},
                 {"n": "up", "js": "Bus.pullDownOpen = false", "hold": 900, "get": "({ h: Bus.pullDownSheetH, vit: Sys.vitalsActive })", "quiet": True},
                 {"n": "small", "size": "1366x768", "js": "Bus.pullDownOpen = true", "hold": 1200, "until": "Bus.pullDownSheetH > 0", "most": 8000, "get": "({ h: Bus.pullDownSheetH })", "quiet": True}]
        said = r.run(steps, secs=90)
        ok(r.done() and not r.errors(), "PullGlance loads and every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-900:])

        def got(n):
            return (said.get(n) or {}).get("got") or {}
        shut = (r.st / "calls.shut").read_text().splitlines() if (r.st / "calls.shut").exists() else ["?"]
        ok(got("shut").get("h") == 0 and got("shut").get("vit") is False and shut != ["?"] and mine(shut) == [], "at rest: no sheet height, no helper asked by the host, nothing built", [got("shut"), mine(shut)[:3]])
        ok(520 <= got("down").get("h", 0) <= 1200 - 120 and got("down").get("vit") is True and len(mine((r.st / "calls").read_text().splitlines())) > 0,
           "pulled down: Bus.pullDownSheetH is the sheet's height (a card lands below it), and the readers start", got("down"))
        ok(got("up").get("h") == 0 and got("up").get("vit") is False, "shut: Bus.pullDownSheetH is 0 again", got("up"))
        if R.REAL["wlr-randr"]:
            ok(420 <= got("small").get("h", 0) <= 768 - 120, "on a 1366x768 screen the sheet's height stays above the taskbar", got("small"))
    finally:
        r.close()

if "keys" in want:
    print("== VER-0656: a real keyboard and a real click; the hidden page never has the keyboard")
    r = room()
    try:
        # where the two page tabs stand on the screen (the window carries a title bar and a thin frame of its own)
        where = """(function () { var o = { size: [win.contentItem.width, win.contentItem.height] };
            walk(function (it) { if (it.text === 'Glance' || it.text === 'Scripts') { var p = it.mapToItem(win.contentItem, it.width / 2, it.height / 2); o[it.text] = [p.x, p.y]; } }); return o; })()"""
        a = r.run([{"n": "where", "size": "1920x1200", "hold": 900, "until": "win.sheet.sheetH > 0 && has('Today')", "most": 12000, "get": where, "quiet": True}], secs=50)
        p = (a.get("where") or {}).get("got") or {}
        ok(r.done() and "Glance" in p and "Scripts" in p and abs(p.get("size", [0])[0] - 1920) <= 12, "the two page tabs are found on the screen", [p, r.errors()[:3] or r.log[-400:]])
        side = (1920 - p.get("size", [1920, 1200])[0]) / 2
        top = 1200 - p.get("size", [1920, 1200])[1] - side

        def tab(name):
            return "click %d %d" % (p.get(name, [0, 0])[0] + side, p.get(name, [0, 0])[1] + top)
        K = "kb()"
        focus_ed = "hid('dropEditor').forceActiveFocus()"
        steps = [
            {"n": "open", "size": "1920x1200", "hold": 900, "until": "win.sheet.sheetH > 0 && has('Today')", "most": 12000, "get": K},
            {"n": "fresh-type", "sh": hand("type qq", "key ctrl+enter"), "hold": 300, "get": K},
            # by the pointer: Scripts, type; Glance, type and Ctrl+Enter
            {"n": "click-scripts", "sh": hand(tab("Scripts")), "hold": 400, "get": K},
            {"n": "typed-abc", "sh": hand("type abc"), "hold": 300, "get": K},
            {"n": "click-glance", "sh": hand(tab("Glance")), "hold": 400, "get": K},
            {"n": "glance-type", "sh": hand("type xyz", "key ctrl+enter"), "hold": 400, "get": K},
            # by the keyboard: Ctrl+2, type; Ctrl+1, type and Ctrl+Enter
            {"n": "ctrl2", "sh": hand("key ctrl+2", "type k"), "hold": 400, "get": K},
            {"n": "ctrl1", "sh": hand("key ctrl+1", "type zz", "key ctrl+enter"), "hold": 400, "get": K},
            # a hidden field cannot be handed the keyboard either, whoever asks
            {"n": "forced", "js": focus_ed, "hold": 300, "get": K},
            {"n": "forced-type", "sh": hand("type hh", "key ctrl+enter"), "hold": 300, "get": K},
            # the path field of the Scripts page holds the sheet only while that page is shown
            {"n": "path", "js": SEL % 1 + "; hid('dropPath').focusField()", "hold": 300, "get": K},
            {"n": "path-left", "js": SEL % 0, "hold": 300, "get": K},
            # the other way round: a search field of the Glance page, then Scripts
            {"n": "note", "js": "hid('dropNoteFilter').focusField()", "hold": 300, "get": K},
            {"n": "note-type", "sh": hand("type fer"), "hold": 300, "get": K},
            {"n": "note-left", "sh": hand("key ctrl+2", "type m"), "hold": 400, "get": K},
            {"n": "back", "sh": hand("key ctrl+1"), "hold": 400, "get": K},
            {"n": "files", "js": "hid('dropFileFilter').focusField()", "hold": 300, "get": K},
            {"n": "files-left", "js": SEL % 1, "hold": 300, "get": K},
            {"n": "end", "js": SEL % 0, "hold": 300, "get": K},
        ]
        for st in steps:
            st["quiet"] = True
        said = r.run(steps, secs=150)
        ok(r.done() and not r.errors(), "every step is walked, no complaint from the engine", r.errors()[:4] or r.log[-700:])

        def at(n):
            return (said.get(n) or {}).get("got") or {}

        def quiet(n):          # on the Glance page with the keyboard on no field: nothing holds the sheet open
            g = at(n)
            return g.get("page") == 0 and g.get("ed") is False and g.get("path") is False and g.get("note") is False and g.get("files") is False and g.get("typing") is False and g.get("keep") is False
        log = (r.st / "hand.log").read_text() if (r.st / "hand.log").exists() else ""
        calls = sum(1 for st in steps if "hand.py" in st.get("sh", ""))
        real = log.count("hand: ok") == calls
        t0 = at("open").get("text", "")
        ok(len(t0) > 100 and quiet("open"), "opened on the Glance page: the keyboard is on no field, nothing holds the sheet open", at("open"))
        if "hand: none" in log:
            print("--    the real keyboard and the real click: left out, " + log[log.index("hand: none") + 12:].splitlines()[0])
        else:
            ok(real, "the real hand did every one of its %d turns in the room" % calls, log[-600:])
        if real:
            ok(at("fresh-type").get("text") == t0 and quiet("fresh-type") and at("fresh-type").get("log") == "", "never on Scripts: typing and Ctrl+Enter on the Glance page do nothing to the script", at("fresh-type"))
            cs, ab = at("click-scripts"), at("typed-abc")
            ok(cs.get("page") == 1 and cs.get("ed") is True and cs.get("keep") is True, "a real click on Scripts: the editor's page, the caret in the editor, the sheet held open", cs)
            ok(ab.get("text") == "abc" + t0, "typing there goes into the script", ab.get("text", "")[:40])
            cg, gt = at("click-glance"), at("glance-type")
            ok(quiet("click-glance") and cg.get("sheet") is True, "a real click on Glance: the keyboard leaves the hidden editor, and nothing holds the sheet open any more", cg)
            ok(gt.get("text") == ab.get("text") and gt.get("busy") is False and "run" not in gt.get("log", "run") and quiet("glance-type"),
               "typing on the Glance page does not reach the hidden script, and Ctrl+Enter there runs nothing", {**gt, "text": gt.get("text", "")[:40]})
            c2, c1 = at("ctrl2"), at("ctrl1")
            ok(c2.get("page") == 1 and c2.get("ed") is True and len(c2.get("text", "")) == len(ab.get("text", "")) + 1 and "k" in c2.get("text", "")[:5], "Ctrl+2: the editor has the keyboard again, and a letter goes into the script", {**c2, "text": c2.get("text", "")[:40]})
            ok(c1.get("text") == c2.get("text") and c1.get("busy") is False and "run" not in c1.get("log", "run") and quiet("ctrl1"),
               "Ctrl+1, then typing and Ctrl+Enter: the hidden script is untouched and is not run", {**c1, "text": c1.get("text", "")[:40]})
            ft = at("forced-type")
            ok(ft.get("text") == c2.get("text") and ft.get("busy") is False and "run" not in ft.get("log", "run") and quiet("forced-type"), "keys after someone tried to hand the keyboard to the hidden editor: still nothing", {**ft, "text": ft.get("text", "")[:40]})
            nt, nl, bk = at("note-type"), at("note-left"), at("back")
            ok(nt.get("noteText") == "fer" and nt.get("text") == c2.get("text") and nt.get("keep") is True, "keys do reach the field that is SHOWN: the notification search takes what is typed", nt.get("noteText"))
            ok(nl.get("page") == 1 and nl.get("noteText") == "fer" and nl.get("note") is False and nl.get("ed") is True and len(nl.get("text", "")) == len(c2.get("text", "")) + 1,
               "Ctrl+2 from that field: what is typed now goes into the editor, not into the hidden search", {**nl, "text": nl.get("text", "")[:40]})
            ok(quiet("back") and bk.get("noteText") == "fer", "and back on the Glance page nothing holds the sheet open", {**bk, "text": ""})
        ok(quiet("forced") and at("forced").get("sheet") is True, "the keyboard handed to the hidden editor from outside is taken off it at once", {**at("forced"), "text": ""})
        pa, pl = at("path"), at("path-left")
        ok(pa.get("page") == 1 and pa.get("path") is True and pa.get("keep") is True, "the path field has the caret on the Scripts page: the sheet is held open", {**pa, "text": ""})
        ok(quiet("path-left"), "Glance again: the hidden path field has let go, nothing holds the sheet open", {**pl, "text": ""})
        no = at("note")
        ok(no.get("page") == 0 and no.get("note") is True and no.get("keep") is True, "a search field of the Glance page with the caret holds the sheet open (as before)", {**no, "text": ""})
        fi, fl = at("files"), at("files-left")
        ok(fi.get("files") is True and fi.get("keep") is True and fl.get("page") == 1 and fl.get("files") is False and fl.get("note") is False and fl.get("ed") is True,
           "Scripts from the recent-files field: the hidden field lets go and the editor has the caret", [{**fi, "text": ""}, {**fl, "text": ""}])
        ok(quiet("end"), "and Glance once more: quiet", {**at("end"), "text": ""})
    finally:
        r.close()

# what only the source can say: the cost at rest, and the ways out
pg = (QS / "PullGlance.qml").read_text()
ok("active: pd._built" in pg and "if (pd.open) pd._built = true" in pg, "the sheet is not built before the first pull, and is kept after it (so the editor keeps its text)")
ok("height: 2" in pg and 'Shortcut { sequence: "Escape"' in pg and "HyprlandFocusGrab" in pg and "onFullscreenChanged: if (pd.fullscreen) Bus.pullDownOpen = false" in pg and "!pd.onTv" in pg,
   "the 2 px strip, Escape, the click outside, the full-screen rule and the TV rule are as they were")
ok('property: "pullDownSheetH"; value: pd.open ? (pd._sheet ? pd._sheet.sheetH : 320) : 0' in pg, "Bus.pullDownSheetH follows the sheet")
host = (QS / "DropHost.qml").read_text()
ok("Timer {" in host and all("running: glanceHost.open" in blk or "interval:" in blk and "repeat: true" not in blk for blk in host.split("Timer {")[1:]),
   "no timer of the host repeats while the sheet is shut", [blk[:90] for blk in host.split("Timer {")[1:]])

print("\nT-0248: %s" % ("PASS" if not bad else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
