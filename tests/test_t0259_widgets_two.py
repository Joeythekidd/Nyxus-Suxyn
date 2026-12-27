#!/usr/bin/env python3
"""T-0259: the two new widget styles, Open and Board, and the picture of the day.

Every check runs the REAL quickshell/WidgetOpen.qml, WidgetBoard.qml and WidgetPhotos.qml in a real window, sealed, in a private headless
compositor (cage). Only the host is a stand-in (`fake`): it carries the readings Widgets.qml has, built by the shell's own WeatherModel.js and
CalendarAgenda.js, and it writes down what the widgets ask of it. The Photos helper is a small program of the test's own that gives the
written-down answers (WidgetPhotos.qml has them) or misbehaves. Everything shown is invented.

  faces     each widget: reading, read, empty, failed, failed after a good read; no battery and no graphics cell without the thing
  sizes     Small, Medium, Large of all seven, in both styles, with ordinary and with very long texts: nothing leaves its piece
  textsize  the smallest and the largest text of Settings: the words follow, and still stand clear of each other
  alone     every widget by itself, and the column closing up when one is off
  screens   1366x768 and 1920x1200: whatever rests in view is whole, and every piece can be reached
  shapes    a picture of any shape leaves no hole and its words are whole
  move      the line at the foot; drag; the menu; the fade; pointer and keyboard in the note
  switch    from one style to the other and back
  ground    white words on a dark wallpaper; dark ones on a bright one, piece by piece; a shade where neither can be read, and where the
            wallpaper cannot be read; decided at rest only; measured in the picture that was drawn
  day       the picture of the day: asked once, again on a change; yesterday's is never today's; a dead, a silent, a lying helper

The parts are shared out over three files, each well inside the runner's time: this one (faces, sizes, shapes, alone),
test_t0259_widgets_use.py (screens, move, switch) and test_t0259_widgets_wall.py (ground, day, textsize).
Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0259_widgets_two.py [name of a part ... | all]     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_t0259"""
import datetime, json, os, pathlib, re, shutil, struct, subprocess, sys, tempfile, threading, zlib

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
SEVEN = ["clock", "weather", "sticky", "photos", "calendar", "vitals", "nowplaying"]


# scripts/run-tests.sh puts stand-ins first on PATH for qs and friends; the sealed run takes the real one by its full path
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None


ENTRY = r"""
// TEST ENTRY (tests/test_t0259_widgets_two.py): one widget style in a plain window over a wallpaper, with a stand-in host, led by a plan.
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "WeatherModel.js" as WeatherModel
import "CalendarAgenda.js" as CalendarAgenda
ShellRoot {
    id: root
    property var plan: ({ size: [1920, 1200], steps: [] })
    property var calls: []
    property bool go: false
    readonly property var wc: ld.item
    QtObject {
        id: fake
        property date now: new Date()
        property string clockBare: ""; property string clockAp: ""; property var clockYearFacts: []; property var clockZoneRows: []; property var clockRinging: []
        property var wxView: ({ has: false }); property bool wxFailed: false
        property var calAgenda: null; property bool calRead: true; property bool calFailed: false; property double calReadAt: 0; property int calSelDay: -1; property date focusDay: now
        property int calYear: now.getFullYear(); property int calMonth: now.getMonth(); property int calToday: now.getDate(); property string calTitle: Qt.formatDate(now, "MMMM yyyy"); property var calMarks: ({})
        property var vsSys: null; property var vsHist: ({})
        property var noteItems: []; property string noteName: ""; property int noteOpenCount: 0; property int noteDoneCount: 0; property bool noteFailed: false; property bool noteSeen: true
        property int notePage: 0; property var notePages: []; property bool noteCanUndo: false; property string noteUndoWhat: ""
        property string mpTitle: ""; property string mpSub: ""; property string mpAlbum: ""; property string mpArt: ""; property real mpFrac: 0; property real mpPosSec: 0; property real mpLenSec: 0
        property bool mpPlaying: true; property bool mpCanPrev: true; property bool mpCanNext: true; property bool mpCanToggle: true; property bool mpCanSeek: true; property var mpQueue: []
        property int szClock: 1; property int szWeather: 1; property int szSticky: 1; property int szPhotos: 1; property int szCalendar: 1; property int szVitals: 1; property int szNowplaying: 1
        property bool orderCustom: false; property bool menuUp: false
        property var photoDay: root.plan.photos ? day : null
        function did(name, a, b, c) { var l = root.calls.slice(); l.push([name].concat([a, b, c].filter(function (v) { return v !== undefined; }))); root.calls = l; }
        function fmt(s) { return Math.floor(s / 60) + ":" + ("0" + Math.floor(s % 60)).slice(-2); }
        function openApp(s) { did("openApp", s); }
        function openMenu(e, t) { did("openMenu", t, e.map(function (r) { return r.label || "-"; })); }
        function saveOrder(o) { did("saveOrder", o); fake.orderCustom = true; root.order = o; }
        function copyFor(s) { return s === "photos" ? "" : "x"; }
        function canRefresh(s) { return s === "weather"; }
        function setSize(s, n) { did("setSize", s, n); }
        function hide(s) { did("hide", s); }
        function noteEditText(i) { return fake.noteItems[i] ? fake.noteItems[i].text : ""; }
        function noteAdd(t) { did("noteAdd", t); }
        function noteEdit(i, t) { did("noteEdit", i, t); }
        function noteToggle(i) { did("noteToggle", i); }
        function noteSaveNow() { did("noteSaveNow"); }
        function noteTearMove(p, x, y) { did("noteTearMove"); }
        function noteTearDrop(p, x, y) { did("noteTearDrop"); }
        function calDayTapped(y, m, d) { did("calDayTapped", y, m, d); }
        function mpToggle() { did("mpToggle"); }
        function mpNext() { did("mpNext"); }
        function mpSeek(f) { did("mpSeek", Math.round(f * 100) / 100); }
        function clockDismiss() { did("clockDismiss"); }
    }
    property var order: ["clock", "vitals", "sticky", "calendar", "weather", "nowplaying", "photos"]
    property var on: root.plan.first || root.order
    WidgetPhotos { id: day; on: root.go && root.plan.photos === true && root.on.indexOf("photos") >= 0; now: fake.now; command: root.plan.helper || ["false"]; changedFile: root.plan.changed || "/nonexistent/changed"; patience: root.plan.patience || 20000; again1: root.plan.again1 || 30000 }
    FileView { path: Quickshell.env("T59_PLAN"); blockLoading: true; onLoaded: { root.plan = JSON.parse(text()); startT.start(); } }
    Timer { id: startT; interval: 60; onTriggered: { root.go = true; root.next(); } }

    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 1280; implicitHeight: 720
        color: "#000000"
        Item {
            id: stage
            width: root.plan.size[0]; height: root.plan.size[1]
            Rectangle { anchors.fill: parent; color: root.plan.ground || "#000000" }
            Image { anchors.fill: parent; source: root.plan.wall ? "file://" + root.plan.wall : ""; fillMode: Image.PreserveAspectCrop; asynchronous: false; smooth: true; mipmap: true }
            Loader { active: root.plan.stars === true; anchors.fill: parent; sourceComponent: HeadlinerSky { active: true; twinkling: false } }      // for pictures
            Loader { id: ld; anchors.right: parent.right }
        }
        Item { TestCase { id: tc; name: "t59"; when: false } }
    }

    function say(o) { console.log("T59 " + JSON.stringify(o)); }
    function kids(it, test, acc) { var k = it.children || []; for (var i = 0; i < k.length; i++) { if (test(k[i])) acc.push(k[i]); kids(k[i], test, acc); } return acc; }
    function isText(c) { return c.contentWidth !== undefined && c.text !== undefined; }
    function seen(c, top) { for (var p = c; p && p !== top; p = p.parent) if (!p.visible || p.opacity === 0) return false; return true; }
    // every word in a piece: where it stands, whether it is cut short, its ink
    function wordsOf(slug) {
        var pc = wc.cardFor(slug); if (!pc) return [];
        return kids(pc, isText, []).filter(function (t) { return String(t.text) !== "" && t.width > 0 && seen(t, pc); }).map(function (t) {
            var p = t.mapToItem(pc, 0, 0), w = Math.min(t.width, t.contentWidth), s = t.width - w, x = p.x + (t.horizontalAlignment === Text.AlignRight ? s : t.horizontalAlignment === Text.AlignHCenter ? s / 2 : 0);
            return { t: String(t.text), x: Math.round(x * 10) / 10, y: Math.round(p.y * 10) / 10, w: Math.round(w * 10) / 10, h: Math.round(t.height * 10) / 10, cut: t.truncated === true, c: String(t.color), tone: t.tone === undefined ? -1 : t.tone };
        });
    }
    function find(slug, word) { var pc = wc.cardFor(slug), l = kids(pc, isText, []).filter(function (t) { return seen(t, pc) && String(t.text) === word; }); return l.length ? l[0] : null; }
    function snap(name) {
        if (!wc || !wc.cardFor) { say({ step: name, m: {}, pieces: {}, calls: root.calls }); return; }
        var m = wc ? JSON.parse(wc.measure()) : {}, out = { step: name, m: m, y: wc ? Math.round(wc.contentY * 10) / 10 : 0, resting: wc ? wc.resting : null, op: wc ? Math.round(wc.opacity * 100) / 100 : null, calls: root.calls, asked: day.asked, mixes: root.mixes, dayFace: day.face, dayPath: day.path,
            editing: wc ? wc.editing : null, caret: wc ? wc.caretWhere() : null, reads: wc ? wc.ground.reads : 0, judged: wc ? wc.judged : 0, input: wc ? [wc.inputLeft, wc.inputTop, wc.inputWidth, wc.inputBottom].map(Math.round) : null, pieces: {} };
        (wc ? wc.shownNow() : []).forEach(function (s) { var c = wc.cardFor(s); out.pieces[s] = { x: Math.round(c.mapToItem(stage, 0, 0).x), y: Math.round(c.y - wc.contentY), h: Math.round(c.height), op: Math.round(c.opacity * 100) / 100, words: wordsOf(s), dark: c.pk.dark, veil: Math.round(c.pk.veil * 100) / 100, mix: Math.round(c.pk.mix * 100) / 100 }; });
        var foot = wc ? kids(wc, isText, []).filter(function (t) { return / (more|above)$/.test(String(t.text)) && t.parent.parent === wc && t.parent.opacity === 1; })[0] : null, fp = foot ? foot.mapToItem(stage, 0, 0) : null;
        out.foot = foot ? { t: String(foot.text), x: fp.x, y: fp.y, w: foot.width, h: foot.height, c: String(foot.color) } : null;
        say(out);
        root.calls = [];
    }
    function forecast(o) {
        fake.wxView = o === null ? { has: false } : o.has === false ? o : WeatherModel.build(o, { now: fake.now, city: "", day: -1, alerts: true, h24: !!root.plan.h24,
            time: function (d) { return Qt.formatTime(d, root.plan.h24 ? "HH:mm" : "h:mm AP"); }, dow: function (i) { return Qt.locale().dayName(i, Locale.ShortFormat); }, mon: function (i) { return Qt.locale().monthName(i, Locale.ShortFormat); }, tr: function (t) { return t; } });
    }
    readonly property var wdays: ({ today: "Today", tomorrow: "Tomorrow", inn: "in", min: "min", hr: "h", day: "day", days: "days", now: "Now", weekdays: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], months: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"] })
    function agenda(o) {
        fake.calAgenda = o === null ? null : CalendarAgenda.build({ events: o.events, rems: [], notes: [], dues: [], nowMs: fake.now.getTime(), focusIso: o.focus || "", fmt: root.plan.h24 ? "HH:mm" : "h:mm AP", w: root.wdays, dayMax: 3, upLimit: 6 });
    }

    property int calm: 0
    property int polls: 0
    Timer {
        id: restP; interval: 50; repeat: true
        onTriggered: {
            var still = wc.resting && (wc.opacity === 0 || wc.opacity === 1) && wc.shownNow().every(function (s) { var c = wc.cardFor(s); return c && (c.opacity === 0 || c.opacity === 1) && Math.abs(c.y - wc.topY - c.slotY) < 0.5 && (c.pk.mix === 0 || c.pk.mix === 1) && c.pk.veilNow === c.pk.veil; });
            root.calm = still ? root.calm + 1 : 0;
            if (root.calm < 4 && ++root.polls < 160) return;
            restP.stop();
            if (root.calm < 4) say({ step: "restless" });
            root.next();
        }
    }
    FileView { id: dayF; path: root.plan.dayFile || ""; preload: false; blockWrites: true; printErrors: false }
    FileView { id: chF; path: root.plan.changed || ""; preload: false; blockWrites: true; printErrors: false }
    FileView { id: confF; path: Quickshell.env("HOME") + "/.config/nyxus/wallpaper.conf"; preload: false; blockWrites: true; printErrors: false }
    property var mixes: []
    property int i: 0
    Timer { id: stepT; onTriggered: root.next() }
    function next() {
        while (root.i < root.plan.steps.length) {
            var s = root.plan.steps[root.i++], k = s[0], a = s[1];
            if (k === "wait") { stepT.interval = a; stepT.restart(); return; }
            if (k === "rest") { root.calm = 0; root.polls = 0; restP.restart(); return; }        // until nothing moves any more, 8 s at most
            if (k === "set") for (var n in a) fake[n] = n === "now" || n === "focusDay" ? new Date(a[n]) : a[n];
            else if (k === "tick") { var c = JSON.parse(JSON.stringify(fake.vsSys)); fake.vsSys = c; }
            else if (k === "forecast") root.forecast(a);
            else if (k === "agenda") root.agenda(a);
            else if (k === "on") root.on = a;
            else if (k === "prop") for (var q in a) wc[q] = a[q];
            else if (k === "patience") wc.d.vitPatience = a;
            else if (k === "store") for (var u in a) SettingsStore.setValue(u, a[u]);
            else if (k === "style") {
                ld.setSource(a + ".qml", { host: fake, height: root.plan.size[1] - Theme.chromeH });
                if (!ld.item) { say({ step: "nostyle", style: a }); Qt.quit(); return; }
                ld.item.slugs = Qt.binding(function () { return root.order.filter(function (s) { return root.on.indexOf(s) >= 0; }); });
                ld.item.order = Qt.binding(function () { return root.order; });
            }
            else if (k === "track") { var pk = wc.cardFor(a).pk; root.mixes = []; pk.mixChanged.connect(function () { root.mixes.push(Math.round(pk.mix * 100) / 100); }); }
            else if (k === "snap") root.snap(a);
            else if (k === "day") { dayF.setText(JSON.stringify(a)); }                       // what the Photos helper does from now on
            else if (k === "changed") { chF.setText(String(Date.now())); }
            else if (k === "conf") { confF.setText("WALLPAPER_PATH=\"" + a + "\"\nLIVE=\"\"\n"); }
            else if (k === "wheel") { for (var v = 0; v < (s[2] || 1); v++) tc.mouseWheel(wc, wc.bleed + 170, 200, 0, a); }
            else if (k === "at") tc.mouseMove(stage, a, s[2]);
            else if (k === "click") { var p = wc.cardFor(a).mapToItem(stage, s[2], s[3]); tc.mouseClick(stage, p.x, p.y, s[4] === "right" ? Qt.RightButton : Qt.LeftButton); }
            else if (k === "press") { var f = root.find(a, s[2]); if (!f) say({ step: "noword", word: s[2] }); else { var g = f.mapToItem(stage, Math.min(f.width, f.contentWidth) / 2, f.height / 2); tc.mouseClick(stage, g.x, g.y); } }
            else if (k === "more") tc.mouseClick(wc, wc.bleed + 174, wc.height - 11);
            else if (k === "down") { var d0 = wc.cardFor(a).mapToItem(stage, s[2], s[3]); root.hold = d0; tc.mousePress(stage, d0.x, d0.y); }
            else if (k === "drag") { root.hold = Qt.point(root.hold.x + a, root.hold.y + s[2]); tc.mouseMove(stage, root.hold.x, root.hold.y, -1, Qt.LeftButton); }
            else if (k === "up") tc.mouseRelease(stage, root.hold.x, root.hold.y);
            else if (k === "type") { for (var z = 0; z < a.length; z++) tc.keyClick(a.charAt(z)); }
            else if (k === "key") tc.keyClick(Qt["Key_" + a], s[2] === "ctrl" ? Qt.ControlModifier : Qt.NoModifier);
            else if (k === "grab") { stage.grabToImage(function (r) { r.saveToFile(a); root.next(); }); return; }
            else say({ step: "unknown", k: k });
        }
        say({ step: "end" });
        Qt.quit();
    }
    property point hold: Qt.point(0, 0)
}
"""

# the Photos helper of the test: `fakes/day` holds what to do; every question is written down
HELPER = r'''
import datetime, json, os, sys, time
d = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(d, "asked"), "a") as f: f.write("x")
what = json.load(open(os.path.join(d, "day.json")))
if what.get("sleep"): time.sleep(what["sleep"])
if "raw" in what: sys.stdout.write(what["raw"]); sys.exit(what.get("code", 0))
a = dict(what["then"] if "then" in what and what["answer"]["path"] in sys.argv[1:] else what["answer"]); a["day"] = (datetime.date.fromisoformat(what["today"]) + datetime.timedelta(days=what.get("off", 0))).isoformat()
print(json.dumps(a)); sys.exit(what.get("code", 0))
'''


def png(path, w, h, at):
    """a PNG, drawn by at(x, y) -> (r, g, b); standard library only"""
    raw = b"".join(b"\0" + bytes(v for x in range(w) for v in at(x, y)) for y in range(h))
    def chunk(k, b): return struct.pack(">I", len(b)) + k + b + struct.pack(">I", zlib.crc32(k + b))
    pathlib.Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def pixels(path):
    """(w, h, rows of bytes, 3 or 4 a pixel, n) of an 8-bit PNG"""
    b = pathlib.Path(path).read_bytes(); i = 8; dat = b""
    while i < len(b):
        n = struct.unpack(">I", b[i:i + 4])[0]; k = b[i + 4:i + 8]
        if k == b"IHDR": w, h, _, ct = struct.unpack(">IIBB", b[i + 8:i + 18])
        if k == b"IDAT": dat += b[i + 8:i + 8 + n]
        i += 12 + n
    c = {2: 3, 6: 4}[ct]; raw = zlib.decompress(dat); out = []; prev = bytearray(w * c); s = w * c
    for y in range(h):
        f = raw[y * (s + 1)]; r = bytearray(raw[y * (s + 1) + 1:(y + 1) * (s + 1)])
        if f == 1:
            for x in range(c, s): r[x] = (r[x] + r[x - c]) & 255
        elif f == 2:
            for x in range(s): r[x] = (r[x] + prev[x]) & 255
        elif f == 3:
            for x in range(s): r[x] = (r[x] + (((r[x - c] if x >= c else 0) + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(s):
                a = r[x - c] if x >= c else 0; u = prev[x]; q = prev[x - c] if x >= c else 0; p = a + u - q; pa, pb, pc = abs(p - a), abs(p - u), abs(p - q)
                r[x] = (r[x] + (a if pa <= pb and pa <= pc else u if pb <= pc else q)) & 255
        out.append(bytes(r)); prev = r
    return w, h, out, c


def lum(p):
    f = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in (c / 255 for c in p[:3])]
    return 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2]


NOW = datetime.datetime.now().replace(hour=10, minute=24, second=0, microsecond=0)
def iso(d): return (NOW + datetime.timedelta(days=d)).strftime("%Y-%m-%d")
def ms(t): return int(t.timestamp() * 1000)


def forecast(unit="F", text="Partly cloudy", age=0, alert=None):
    c = (lambda f: f) if unit == "F" else (lambda f: round((f - 32) / 1.8))
    kinds = ["clouds", "clear", "rain", "snow", "clouds", "storm", "fog", "rain"]; at = int(NOW.timestamp()) - age; off = int(NOW.astimezone().utcoffset().total_seconds()); h0 = ((at + off) // 3600) % 24
    out = {"ok": True, "v": 1, "at": at, "utc": off, "place": "Testville", "units": {"temp": unit, "wind": "mph" if unit == "F" else "km/h"}, "alerts": [alert] if alert else [],
           "now": {"temp": c(41), "feels": c(36), "text": text, "kind": "clouds", "day": True, "humidity": 60, "wind": 7},
           "hours": [{"h": (h0 + i) % 24, "temp": c(41 + (i * 3) % 11), "kind": kinds[i % 8], "day": 7 <= (h0 + i) % 24 < 18, "pop": 10} for i in range(24)],
           "days": [{"date": iso(i), "kind": kinds[i % 8], "text": "x", "hi": c(46 + i), "lo": c(30 - i), "pop": 20, "sunrise": 430, "sunset": 990} for i in range(10)]}
    return out


def machine(**kw):
    w = [30 + (i * 7) % 25 for i in range(36)]
    s = {"cpuHist": w, "memHist": [40] * 36, "cpuPercent": 18, "cpuTempC": 46, "hasGpu": True, "gpuPercent": 7, "gpuTempC": 41, "memPercent": 40, "memText": "6.2 / 15.6 GiB", "diskPercent": 18, "diskText": "85 / 476 GiB", "hasBattery": False, "batteryPercent": 0, "batteryCharging": False}
    s.update(kw); return s


def line(i, text, **kw):
    r = {"idx": i, "text": text, "head": False, "done": False, "task": True, "pin": False, "due": "", "dueHot": False, "canUp": i > 0, "canDown": True, "secDone": 0, "secTotal": 0}
    r.update(kw); return r


NOTE = [line(0, "Pack the telescope", due="Tomorrow"), line(1, "Ask about the ferry times"), line(2, "New filter for the coffee machine"), line(3, "Book the cabin", done=True)]
EVENTS = [{"iso": iso(0), "title": "Coffee", "start": "11:30", "end": "12:00", "category": "Personal"}, {"iso": iso(0), "title": "Collect the parcel", "start": "15:00", "end": "15:30"}, {"iso": iso(1), "title": "Lunch with the team", "start": "12:30", "end": "13:30"},
          {"iso": iso(3), "title": "Dentist", "start": "09:00", "end": "09:30"}, {"iso": iso(5), "title": "Train to the coast", "start": "08:12", "end": "10:40"}, {"iso": iso(-1), "title": "Yesterday", "start": "10:00", "end": "11:00"}]


def host(h24=False, unit="F"):
    """all seven widgets with an ordinary reading"""
    return [["set", {"now": ms(NOW), "focusDay": ms(NOW), "clockBare": "10:24", "clockAp": "" if h24 else "AM", "clockYearFacts": [{"label": "Week", "value": "52"}, {"label": "Day", "value": "359"}, {"label": "Days left", "value": "6"}],
                     "clockZoneRows": [{"city": "Lisbon", "time": "15:24" if h24 else "3:24 PM", "off": "+5 h"}, {"city": "Tokyo", "time": "00:24" if h24 else "12:24 AM", "off": "+14 h"}, {"city": "Auckland", "time": "04:24" if h24 else "4:24 AM", "off": "+18 h"}],
                     "vsSys": machine(), "vsHist": {"gpu": [5, 9, 7, 12, 6, 7]}, "noteItems": NOTE, "noteName": "Weekend", "noteOpenCount": 3, "noteDoneCount": 1, "notePages": [{"name": "Weekend"}, {"name": "Work"}],
                     "mpTitle": "Night Drive", "mpSub": "The Test Tones", "mpAlbum": "First Light", "mpFrac": 0.4, "mpPosSec": 96, "mpLenSec": 240, "mpQueue": [{"title": "Morning Fog"}]}],
            ["forecast", forecast(unit)], ["agenda", {"events": EVENTS}]]


LONG = "Donaudampfschifffahrtsgesellschaftskapitaen and everybody who has ever worked with him on the river"
def long_host():
    f = forecast(text="Thunderstorm with heavy hail and freezing drizzle", alert={"event": "Extreme Heat and Severe Thunderstorm Warning for the coast", "ends": 0, "level": "warning"})
    ev = [dict(e, title=LONG) for e in EVENTS]
    return [["set", {"clockBare": "12:58", "clockZoneRows": [{"city": LONG, "time": "12:24 AM", "off": "+14 h"}] * 3, "noteItems": [line(i, LONG, due="In 12 days", done=i == 2) for i in range(12)], "noteName": LONG, "noteOpenCount": 11,
                     "mpTitle": LONG, "mpSub": LONG, "mpAlbum": LONG, "mpLenSec": 36000, "mpPosSec": 35000, "mpQueue": [{"title": LONG}], "vsSys": machine(memText="123.4 / 1023.5 GiB", diskText="1862.9 / 3725.8 GiB", hasBattery=True, batteryPercent=100, batteryCharging=True)}],
            ["forecast", f], ["agenda", {"events": ev}]]


gate = threading.Semaphore(int(os.environ.get("T59_LANES", "3")))
KEEP = os.environ.get("T59_KEEP", "")                     # a folder: the full log and the pictures of every run stay there


class Run:
    """one sealed run of a plan"""
    def __init__(self, name, steps, size=(1920, 1200), wall=None, sky=None, photos=None, settings=None, h24=False, tree=None, secs=120, **plan):
        self.name, self.out, self.err, self.log = name, {}, "", ""
        at = {t: real(t) for t in ("cage", "qs", "wlr-randr")}
        for t in ("cage", "qs", "wlr-randr"):
            if not at[t]: self.err = t + " is not installed"; return
        home0 = pathlib.Path.home() / ".cache" if pathlib.Path.home().exists() else None
        self.work = work = pathlib.Path(tempfile.mkdtemp(prefix="t0259-", dir=os.environ.get("T59_DIR") or (str(home0) if home0 and home0.is_dir() and os.access(home0, os.W_OK) else None)))
        try:
            t = work / "tree"
            shutil.copytree(tree or QS, t, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "faces"))
            home, rt, fk = work / "h", work / "r", work / "fakes"
            (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700); fk.mkdir()
            conf = {"schema_version": 5, "clock_24h": h24, "sky_mode": sky or ("wallpaper" if wall else "headliner"), "widgets_auto_fade": False}
            conf.update(settings or {})
            (home / ".config/nyxus/settings.json").write_text(json.dumps(conf))
            if wall:
                w = fk / "wall.png"
                if callable(wall): wall(w)
                elif wall != "none": shutil.copyfile(wall, w)
                (home / ".config/nyxus/wallpaper.conf").write_text('WALLPAPER_PATH="%s"\nLIVE=""\n' % w)
                if w.exists(): plan["wall"] = str(w)
            if photos is not None:
                (fk / "helper.py").write_text(HELPER); png(fk / "a picture #1.png", 48, 30, lambda x, y: (40 + 3 * x, 90, 60 + 4 * y)); png(fk / "tall.png", 30, 48, lambda x, y: (90, 40 + 3 * x, 60 + 2 * y))
                self.day(fk, photos)
                plan = dict(dict(photos=True, helper=[sys.executable, "-I", "-B", str(fk / "helper.py")], changed=str(fk / "changed"), dayFile=str(fk / "day.json")), **plan); (fk / "changed").write_text("0")
            plan = dict({k: v for k, v in plan.items() if v is not None}, size=list(size), h24=h24, steps=json.loads(json.dumps(steps).replace("@", str(work) + "/")))
            (work / "plan.json").write_text(json.dumps(plan))
            (t / "zz_t0259.qml").write_text(ENTRY, encoding="utf-8")
            (work / "go.sh").write_text('#!/bin/sh\n"%s" --output HEADLESS-1 --custom-mode %dx%d\nexec "%s" -p "%s"\n' % (at["wlr-randr"], size[0], size[1], at["qs"], t / "zz_t0259.qml")); (work / "go.sh").chmod(0o755)
            env = {"LANG": "C.UTF-8", "PATH": "/nonexistent-t0259", "HOME": str(home), "XDG_RUNTIME_DIR": str(rt), "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0259-system-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0259-bus",
                   "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "LIBGL_ALWAYS_SOFTWARE": "1", "T59_PLAN": str(work / "plan.json")}
            env.update(json.loads(os.environ.get("T59_ENV", "{}")))
            with gate: r = subprocess.run(["/usr/bin/timeout", "-k", "5", str(secs), at["cage"], "--", str(work / "go.sh")], env=env, capture_output=True, text=True, errors="replace")
            self.log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
            for m in re.finditer(r"T59 (\{.*\})", self.log):
                d = json.loads(m.group(1)); self.out[d["step"]] = d
            bad = [l for l in self.log.split("\n") if re.search(r"(Widget\w+|zz_t0259)\.qml", l) and not re.search(r"\[Widgets\]|DEBUG|INFO", l)]
            if "restless" in self.out: bad.append("it did not come to rest")
            if "end" not in self.out: bad.append("the run did not reach its end: " + self.log[-600:])
            self.err = "\n".join(bad[:6])
            self.png = {p.stem: p.read_bytes() for p in work.glob("*.png")}
            self.asked = (fk / "asked").read_text().count("x") if (fk / "asked").exists() else 0
            if KEEP:
                pathlib.Path(KEEP).mkdir(parents=True, exist_ok=True); (pathlib.Path(KEEP) / (name + ".log")).write_text(self.log)
                for p in work.glob("*.png"): shutil.copyfile(p, pathlib.Path(KEEP) / (name + "-" + p.name))
        finally:
            shutil.rmtree(work, ignore_errors=True)

    @staticmethod
    def day(fk, what):
        what = json.loads(json.dumps(what).replace("%", str(fk) + "/")); what.setdefault("today", iso(0)); (fk / "day.json").write_text(json.dumps(what))
    def __getitem__(self, k): return self.out.get(k) or {"pieces": {}, "m": {}, "calls": []}


def picture(name="a picture #1.png", w=48, h=30, date="2025-11-14", place="Mirror Lake", **kw):
    """what the helper is to answer; a mid-run answer (kw: today) names the picture in full"""
    return dict({"answer": {"ok": True, "state": "picture", "path": ("@fakes/" if kw.get("today") else "%") + name, "title": name.split(".")[0], "date": date, "place": place, "w": w, "h": h}}, **kw)
GOOD = picture()
EMPTY = {"answer": {"ok": True, "state": "empty"}}
STYLES = ["WidgetOpen", "WidgetBoard"]
results = []


def check(what, ok, why=""):
    results.append(bool(ok))
    if not ok or os.environ.get("T59_SAY"): print(("ok   " if ok else "FAIL ") + what + ("" if ok or why == "" else "\n       " + str(why)[:700]), flush=True)
def ran(r): check(r.name + ": it ran, and no widget file complained", r.err == "", r.err)
def texts(o, slug=None): return [w["t"] for s, p in o["pieces"].items() if slug in (None, s) for w in p["words"]]


def tidy(o, cut=False):
    """what is wrong with the words of a snap: outside their piece, on top of each other, or (unless `cut`) shortened"""
    bad = []
    for slug, p in o["pieces"].items():
        ws = p["words"]
        for w in ws:
            if w["x"] < -5 or w["x"] + w["w"] > 348.6 or w["y"] + w["h"] * .22 < -2 or w["y"] + w["h"] * .82 > p["h"] + 2: bad.append("%s: outside: %s" % (slug, w))
            if w["cut"] and not cut: bad.append("%s: shortened: %s" % (slug, w["t"]))
            if slug == "sticky" and w["x"] + w["w"] > 348 - 34 and w["y"] + w["h"] * .8 > p["h"] - 36: bad.append("sticky: under the turned-up corner: %s" % w["t"])
        for i, a in enumerate(ws):
            for b in ws[i + 1:]:
                ta, tb, ka, kb = a["y"] + a["h"] * .22, b["y"] + b["h"] * .22, a["h"] * .5, b["h"] * .5
                if min(a["x"] + a["w"], b["x"] + b["w"]) - max(a["x"], b["x"]) > 1 and min(ta + ka, tb + kb) - max(ta, tb) > 1: bad.append("%s: on top of each other: %s / %s" % (slug, a["t"][:40], b["t"][:40]))
    return bad


# ── faces ──
def part_faces():
    def one(st):
        now = ms(NOW)
        r = Run("faces-" + st, [["set", {"now": now, "focusDay": now, "clockBare": "10:24", "clockAp": "AM", "noteSeen": False, "mpTitle": "x"}], ["style", st], ["wait", 900], ["snap", "reading"], ["grab", "@reading.png"],
            ["patience", 700], ["set", {"wxFailed": True, "calFailed": True, "noteFailed": True, "noteSeen": True}], ["wait", 6000], ["snap", "failed"], ["grab", "@failed.png"],
            ["patience", 60000], ["day", dict(EMPTY, today=iso(0))], ["changed"], ["set", {"wxView": {"has": False, "empty": True}, "wxFailed": False, "calFailed": False, "noteFailed": False, "vsSys": machine(hasGpu=False)}], ["agenda", {"events": []}], ["wait", 2600], ["snap", "empty"], ["grab", "@empty.png"],
            ["day", picture(today=iso(0))], ["changed"], *host(), ["wait", 2600], ["snap", "read"],
            ["day", {"raw": "", "code": 1}], ["changed"], ["patience", 700], ["tick"], ["forecast", forecast(age=8 * 3600)], ["set", {"calFailed": True, "calReadAt": now - 3600000, "noteFailed": True}], ["wait", 2800], ["snap", "old"], ["grab", "@old.png"],
            ["tick"], ["set", {"vsSys": machine(hasBattery=True, batteryPercent=64, batteryCharging=True, cpuTempC=0)}], ["wait", 300], ["snap", "back"]], photos={"sleep": 5, "raw": "", "code": 1})
        ran(r)
        say = {"weather": ["Reading the weather", "The weather could not be read", "No place for the weather yet"], "calendar": ["Reading the calendar", "The calendar could not be read", "Nothing planned"], "sticky": ["Reading the note", "This note could not be read", "Click to write a note"],
               "vitals": ["Reading this computer", "The readings could not be read", None], "photos": ["Choosing the picture of the day", "The pictures could not be read", "A picture a day, from your own"]}
        for i, k in enumerate(("reading", "failed", "empty")):
            o = r[k]
            for slug, w in say.items():
                if w[i]: check("%s, %s, %s: it says '%s'" % (st, slug, k, w[i]), w[i] in texts(o, slug), texts(o, slug))
            zero = [t for s in ("weather", "vitals", "photos") for t in texts(o, s) if re.search(r"\d", t)] if k != "empty" else [t for t in texts(o, "weather") + texts(o, "photos") if re.search(r"\d", t)]
            check("%s, %s: no figure stands where none was read" % (st, k), zero == [], zero)
            check("%s, %s: the words lie well" % (st, k), tidy(o) == [], tidy(o))
        check(st + ", empty: no graphics cell without a graphics card, no battery cell without a battery", "Processor" in texts(r["empty"], "vitals") and not {"Graphics", "Battery"} & set(texts(r["empty"], "vitals")), texts(r["empty"], "vitals"))
        check(st + ", read: the graphics cell is there, the battery's is not", "Graphics" in texts(r["read"], "vitals") and "Battery" not in texts(r["read"], "vitals"), texts(r["read"], "vitals"))
        check(st + ", with a battery: it is there and charging; a processor without a sensor shows no degrees", {"Battery", "64%", "Charging"} <= set(texts(r["back"], "vitals")) and "0 °C" not in texts(r["back"], "vitals") and "Last read" not in " ".join(texts(r["back"], "vitals")), texts(r["back"], "vitals"))
        check(st + ", read: the picture's two words", {"Mirror Lake", "14 November 2025"} <= set(texts(r["read"], "photos")), texts(r["read"], "photos"))
        o = r["old"]
        check(st + ", old: the weather says from when it is", any(t.startswith("As of ") for t in texts(o, "weather")), texts(o, "weather"))
        check(st + ", old: the calendar says when it was read", any(t.startswith("Last read at ") for t in texts(o, "calendar")) and "Coffee" in texts(o, "calendar"), texts(o, "calendar"))
        check(st + ", old: the readings stopped, and it says when they were last read", any(t.startswith("Last read at ") for t in texts(o, "vitals")) and "18%" in texts(o, "vitals"), texts(o, "vitals"))
        check(st + ", old: a note that cannot be read any more is not shown as if it could", "This note could not be read" in texts(o, "sticky") and "Pack the telescope" not in texts(o, "sticky"), texts(o, "sticky"))
        check(st + ", old: a picture is not kept after a question that failed", "The pictures could not be read" in texts(o, "photos") and "Mirror Lake" not in texts(o, "photos") and o.get("dayPath") == "", texts(o, "photos"))
        for k in ("read", "old", "back"): check("%s, %s: the words lie well" % (st, k), tidy(r[k]) == [], tidy(r[k]))
    each(one, STYLES)


# ── sizes ──
HEIGHTS = {"WidgetOpen": [138, 142, 252, 230, 100, 145, 80], "WidgetBoard": [194, 242, 246, 248, None, 200, 118]}       # Medium, as the owner saw and approved it (a month has 4 to 6 weeks)
SIZES = ["szClock", "szWeather", "szSticky", "szPhotos", "szCalendar", "szVitals", "szNowplaying"]
def part_sizes():
    def one(a):
        st, kind = a; h24 = kind == "24"; r3 = []
        for n in range(3): r3 += [["set", {k: n for k in SIZES}], ["wait", 900], ["snap", "s%d" % n], ["grab", "@s%d.png" % n]]
        say = long_host() if kind == "long" else host(h24, "C") if h24 else host()
        r = Run("sizes-%s-%s" % (st, kind), [*host(h24, "C" if h24 else "F"), *say, ["style", st], ["wait", 1800], *r3], h24=h24, photos=picture("tall.png", 30, 48, place=LONG) if kind == "long" else picture(place="") if kind == "24" else GOOD)
        ran(r)
        for n in range(3):
            o = r["s%d" % n]
            check("%s, size %d, %s: all seven are there" % (st, n, kind), sorted(o["pieces"]) == sorted(SEVEN), list(o["pieces"]))
            check("%s, size %d, %s: nothing outside, on top of each other or shortened" % (st, n, kind), tidy(o, kind == "long") == [], tidy(o, kind == "long"))
        if kind == "long": check(st + ": a warning is named in every size", all(any(t.startswith("Extreme Heat") for t in texts(r["s%d" % n], "weather")) for n in range(3)), texts(r["s1"], "weather"))
        h = [[r["s%d" % n]["pieces"].get(s, {"h": 0})["h"] for s in SEVEN] for n in range(3)]
        check("%s, %s: a larger size is never lower than a smaller one" % (st, kind), all(a <= b <= c for a, b, c in zip(*h)) and sum(h[0]) < sum(h[1]) < sum(h[2]), h)
        if kind == "plain":
            check(st + ": the lines for a warning are left alone when there is none", "High 46°   Low 30°" in texts(r["s1"], "weather"), texts(r["s1"], "weather"))
            check(st + ": Medium has the heights that were approved", [a for a, b in zip(h[1], HEIGHTS[st]) if b and a != b] == [], h[1])
            check(st + ": Large brings more to read but for the picture and the readings, which are drawn larger", all(len(texts(r["s2"], s)) > len(texts(r["s0"], s)) for s in SEVEN if s not in ("photos", "vitals")), {s: (len(texts(r["s0"], s)), len(texts(r["s2"], s))) for s in SEVEN})
            check(st + ": the temperature in °F, the time with its half of the day", "41°" in texts(r["s1"], "weather") and "AM" in texts(r["s1"], "clock"), texts(r["s1"], "weather"))
        if h24:
            t = [x for n in range(3) for x in texts(r["s%d" % n])]
            check(st + ", 24 hours and °C: no AM or PM, 5° and not 41°, 15:00", not [x for x in t if re.search(r"\\b[AP]M\\b", x)] and "5°" in t and "41°" not in t and "15:00" in t, t)
            check(st + ": a picture without a place shows its day once", texts(r["s1"], "photos") == ["14 November 2025"], texts(r["s1"], "photos"))
    each(one, [(st, k) for st in STYLES for k in ("plain", "24", "long")])


def part_textsize():
    """the text size of Settings, at its two ends"""
    seen = {}
    def one(a):
        st, scale, long = a; r3 = []
        for n in range(3): r3 += [["set", {k: n for k in SIZES}], ["wait", 900], ["snap", "s%d" % n], ["grab", "@s%d.png" % n]]
        what = "%s, text size %.2f%s" % (st, scale, ", long texts" if long else "")
        r = Run("textsize-%s-%d%s" % (st, scale * 100, "-long" if long else ""), [*host(), *(long_host() if long else []), ["style", st], ["wait", 1800], *r3], settings={"font_scale": scale}, photos=GOOD)
        ran(r)
        for n in range(3):
            o = r["s%d" % n]
            check("%s, size %d: all seven, nothing outside or on top of each other%s" % (what, n, "" if long else " or shortened"), sorted(o["pieces"]) == sorted(SEVEN) and tidy(o, long) == [], tidy(o, long))
        if not long: seen[(st, scale)] = [w["h"] for p in r["s1"]["pieces"].values() for w in p["words"] if w["t"] == "Weekend"]
    each(one, [(st, 1.4, long) for st in STYLES for long in (False, True)] + [(st, .85, False) for st in STYLES])
    for st in STYLES:
        a, b = seen.get((st, .85)), seen.get((st, 1.4))
        check(st + ": the words do follow the setting", bool(a and b) and b[0] > a[0], seen)


def part_shapes():
    """a picture of any shape leaves no hole: its two words stand right under it, or beside a tall one"""
    def one(st):
        shapes = [(48, 30), (30, 48), (96, 20), (40, 42)]; steps = []
        for i, (w, h) in enumerate(shapes): steps += [["day", picture("tall.png" if w < h else "a picture #1.png", w, h, today=iso(0))], ["changed"], ["wait", 2600], *[x for n in range(3) for x in (["set", {"szPhotos": n}], ["rest"], ["snap", "%d-%d" % (i, n)])]]
        r = Run("shapes-" + st, [*host(), ["on", ["photos"]], ["style", st], ["rest"], *steps], photos=GOOD); ran(r)
        for n in range(3):
            hs = {r["%d-%d" % (i, n)]["pieces"]["photos"]["h"] for i in range(4)}
            check("%s, size %d: the piece keeps its height whatever the picture's shape" % (st, n), len(hs) == 1, hs)
            for i in range(4):
                p = r["%d-%d" % (i, n)]["pieces"]["photos"]; low = max(w["y"] + w["h"] for w in p["words"])
                check("%s, size %d, %dx%d: the words end where the piece ends" % (st, n, *shapes[i]), len(p["words"]) == 2 and p["h"] - low < 24 and tidy(r["%d-%d" % (i, n)]) == [], (p["h"], p["words"]))
    each(one, STYLES)


# ── alone ── every widget by itself, and the column closing up round one that is off
def part_alone():
    def one(st):
        steps = [*host(), ["style", st], ["wait", 1800]]
        for s in SEVEN: steps += [["on", [s]], ["wait", 700], ["snap", "only-" + s], ["on", [x for x in SEVEN if x != s]], ["wait", 700], ["snap", "off-" + s]]
        r = Run("alone-" + st, [*steps, ["on", []], ["wait", 500], ["snap", "none"], ["on", SEVEN], ["wait", 900], ["snap", "all"]], photos=GOOD)
        ran(r); top, gap = (32, 38) if st == "WidgetOpen" else (24, 16)
        for s in SEVEN:
            o = r["only-" + s]; p = o["pieces"].get(s)
            check("%s: %s alone stands at the top, whole and in view" % (st, s), list(o["pieces"]) == [s] and p["y"] == top and p["op"] == 1 and p["h"] > 40 and tidy(o) == [], [o["pieces"].get(s, {}).get("y"), tidy(o)])
            q = [x for x in r["off-" + s]["pieces"].items()]; at = [v["y"] for _, v in q]; want = [top + sum(v["h"] + gap for _, v in q[:i]) for i in range(len(q))]
            check("%s: without %s the others close up" % (st, s), s not in dict(q) and len(q) == 6 and at == want, (at, want))
        check(st + ": with nothing on there is nothing", r["none"]["pieces"] == {} and r["none"]["input"][3] <= 40, r["none"]["input"] if r["none"].get("input") else "")
        check(st + ": all on again, and the helper was asked once each time Photos came on", list(r["all"]["pieces"]) == SEVEN and r["all"]["asked"] == 8, (list(r["all"]["pieces"]), r["all"].get("asked")))
    each(one, STYLES)


# ── screens ── at every rest each piece is whole or not there, and one can get to all of them
def part_screens():
    def one(a):
        st, size, n = a; steps = [*host(), ["set", {k: n for k in SIZES}], ["style", st], ["wait", 1800], ["snap", "r0"], ["grab", "@r0.png"]]
        many = 12 if n == 2 else 7
        for i in range(1, many): steps += [["wheel", -120], ["wait", 120], ["rest"], ["snap", "r%d" % i]]
        for i in range(4): steps += [["wheel", 1200], ["wheel", 1200], ["wait", 120], ["rest"]]
        r = Run("screens-%s-%dx%d-%d" % (st, *size, n), [*steps, ["wait", 500], ["snap", "back"]], size=size, photos=GOOD); ran(r)
        room = size[1] - 84; seen = set(); bad = []; ys = []
        for i in range(many):
            o = r["r%d" % i]; ys.append(o.get("y", 0))
            for s, p in o["pieces"].items():
                inside = p["y"] >= 0 and p["y"] + p["h"] <= room
                if p["op"] == 1: seen.add(s)
                if p["op"] == 1 and not inside and p["h"] <= room - 60: bad.append((i, s, p["y"], p["h"]))
                if p["op"] not in (0, 1): bad.append((i, s, "half there", p["op"]))
        name = "%s at %dx%d, size %d" % (st, *size, n)
        check(name + ": what is in view at rest is whole", bad == [], bad)
        check(name + ": every widget can be reached", seen == set(SEVEN), (seen, r["r0"]["m"]))
        check(name + ": the wheel goes one way, and all the way back", ys == sorted(ys) and r["back"].get("y") == 0, (ys, r["back"].get("y")))
        if ys[-1] > 0: check(name + ": the first notch moves it", ys[1] > 0, ys)
    each(one, [(st, z, n) for st in STYLES for z in ((1366, 768), (1920, 1200)) for n in (1, 2)])


# ── move ── pointer, keyboard, order, fade
def part_move():
    def one(st):
        lx, ly = (28, 64) if st == "WidgetOpen" else (31, 52)                      # the first row of the note: its box, its top
        line = lambda n: ["click", "sticky", 150, ly + 34 * n + 17]
        r = Run("move-" + st, [*host(), ["set", {"noteItems": NOTE}], ["style", st], ["rest"],
            ["click", "clock", 174, 60], ["snap", "clock"], ["click", "vitals", 174, 60], ["snap", "hidden"], ["click", "clock", 174, 60, "right"], ["snap", "menu"],
            ["click", "sticky", lx, ly + 17], ["snap", "tick"], line(1), ["wait", 150], ["snap", "line"], ["key", "End"], ["type", "s"], ["set", {"noteItems": NOTE[:]}], ["wait", 100], ["snap", "tock"], ["key", "Return"], ["wait", 100], ["snap", "enter"],
            ["type", "milk"], ["key", "Return"], ["snap", "add"], ["type", "eggs"], ["key", "S", "ctrl"], ["snap", "save"], ["key", "Escape"], ["wait", 100], ["snap", "done"], line(2), ["wait", 100], ["type", "x"], ["key", "Escape"], ["wait", 100], ["snap", "escape"],
            ["click", "sticky", 150, ly + 17, "right"], ["snap", "linemenu"],
            ["on", ["clock", "vitals", "photos"]], ["rest"], ["click", "vitals", 100, 40], ["snap", "vitals"], ["click", "photos", 100, 40], ["snap", "photos"], ["on", SEVEN], ["rest"],
            ["more"], ["wait", 100], ["rest"], ["snap", "more"], ["more"], ["wait", 100], ["rest"], ["snap", "more2"], ["more"], ["wait", 100], ["rest"], ["snap", "more3"], ["prop", {"contentY": 0}],
            ["press", "clock", "10:24"], ["snap", "word"]], photos=GOOD); ran(r)
        call = lambda k: r[k]["calls"]
        check(st + ": a click on the clock opens the Clock", call("clock") == [["openApp", "clock"]], call("clock"))
        check(st + ": what is not in view takes no click", call("hidden") == [], call("hidden"))
        m = call("menu"); lab = m[0][2] if m else []
        check(st + ": a right click brings the menu", len(m) == 1 and m[0][1] == "Clock" and {"Open Clock", "Copy time", "Size: Medium", "Hide this widget", "Widget settings", "Add widgets...", "Move down"} <= set(lab) and "Move up" not in lab, m)
        check(st + ": the box of a line ticks it", call("tick") == [["noteToggle", 0]], call("tick"))
        check(st + ": a click on a line puts the caret into it", r["line"].get("caret") == "line:Ask about the ferry times" and r["line"]["editing"] is True, r["line"].get("caret"))
        check(st + ": fresh readings do not take the caret away", r["tock"].get("caret") == "line:Ask about the ferry times", r["tock"].get("caret"))
        check(st + ": Enter keeps the line and goes on to the free one", call("enter") == [["noteEdit", 1, "Ask about the ferry timess"]] and r["enter"]["caret"] == "add", (call("enter"), r["enter"].get("caret")))
        check(st + ": a new line is added", call("add") == [["noteAdd", "milk"]], call("add"))
        check(st + ": Ctrl+S saves, with the words that are still in the line", ["noteAdd", "eggs"] in call("save") and ["noteSaveNow"] in call("save"), call("save"))
        check(st + ": Escape leaves the note", r["done"].get("editing") is False and r["done"]["caret"] == "", r["done"].get("caret"))
        check(st + ": Escape in a line keeps it as it was", call("escape") == [] and r["escape"]["editing"] is False, call("escape"))
        m = call("linemenu"); check(st + ": a right click on a line brings the line's menu", m and m[0][1] == "Pack the telescope" and "Remove" in m[0][2], m)
        check(st + ": the readings open the System Monitor, the picture opens Photos", call("vitals") == [["openApp", "monitor"]] and call("photos") == [["openApp", "photos"]], (call("vitals"), call("photos")))
        check(st + ": the line at the foot goes on to what waits, and back to the top", r["more"].get("y", 0) > 0 and r["more"]["pieces"][SEVEN[r["more"]["m"]["last"]]]["op"] == 1 and 0 in (r["more2"].get("y"), r["more3"].get("y")), [r[k].get("y") for k in ("more", "more2", "more3")])
        d = Run("drag-" + st, [*host(), ["style", st], ["rest"], ["snap", "a"], ["down", "clock", 174, 60], *[["drag", 0, 10] for _ in range(26)], ["wait", 60], ["snap", "held"], ["grab", "@held.png"], ["up"], ["wait", 100], ["rest"], ["snap", "b"], ["click", "weather", 100, 20], ["snap", "c"]], photos=GOOD); ran(d)
        b = d["b"]; so = [c for c in d["held"]["calls"] + b["calls"] if c[0] == "saveOrder"]
        check(st + ": a piece that is carried down goes below the next", list(b["pieces"])[:2] == ["weather", "clock"] and len(so) == 1 and so[0][1] == ["weather", "clock"] + SEVEN[2:], (list(b["pieces"]), so))
        check(st + ": carrying opens nothing, and a click works again after it", not [c for c in d["held"]["calls"] + b["calls"] if c[0] == "openApp"] and d["c"]["calls"] == [["openApp", "weather"]], (b["calls"], d["c"]["calls"]))
        f = Run("fade-" + st, [*host(), ["style", st], ["wait", 1200], ["snap", "at first"], ["wait", 2800], ["snap", "gone"], ["at", 1720, 80], ["rest"], ["snap", "there"], ["at", 200, 600], ["wait", 1200], ["snap", "still"], ["wait", 2400], ["snap", "gone again"],
            ["set", {"clockRinging": [{"text": "Tea"}]}], ["rest"], ["snap", "rings"], ["press", "clock", "Dismiss"], ["set", {"clockRinging": []}], ["at", 200, 600], ["wait", 3600], ["snap", "quiet"],
            ["store", {"widgets_auto_fade": False}], ["rest"], ["snap", "off"], ["wait", 3500], ["snap", "off later"], ["store", {"widgets_auto_fade": True}], ["wait", 3500], ["snap", "on"]], photos=GOOD, settings={"widgets_auto_fade": True}); ran(f)
        got = {k: f[k].get("op") for k in ("at first", "gone", "there", "still", "gone again", "rings", "quiet", "off", "off later", "on")}
        check(st + ": the column fades when nobody uses it and is back under the pointer; an alarm brings it; the switch counts at once", got == {"at first": 1, "gone": 0, "there": 1, "still": 1, "gone again": 0, "rings": 1, "quiet": 0, "off": 1, "off later": 1, "on": 0}, got)
        check(st + ": the alarm is named and can be dismissed", {"Tea", "Dismiss", "Snooze"} <= set(texts(f["rings"], "clock")) and ["clockDismiss"] in f["quiet"]["calls"] and tidy(f["rings"]) == [], (texts(f["rings"], "clock"), f["quiet"]["calls"]))
    each(one, STYLES)


# ── switch ── from one style to the other and back, before anything was touched and after it
def part_switch():
    six = [s for s in SEVEN if s != "calendar"]
    r = Run("switch", [*host(), ["style", "WidgetOpen"], ["rest"], ["snap", "open"], ["style", "WidgetBoard"], ["rest"], ["snap", "board"], ["on", six], ["set", {"szClock": 2}], ["rest"], ["snap", "board6"], ["style", "WidgetOpen"], ["rest"], ["snap", "open6"],
        ["down", "clock", 174, 60], *[["drag", 0, 10] for _ in range(34)], ["wait", 60], ["up"], ["wait", 100], ["rest"], ["snap", "dragged"], ["style", "WidgetBoard"], ["rest"], ["snap", "after"],
        ["click", "sticky", 150, 52 + 4 * 34 + 17], ["wait", 100], ["type", "half a wor"], ["snap", "writing"], ["style", "WidgetOpen"], ["wait", 200], ["rest"], ["snap", "last"]], photos=GOOD); ran(r)
    ls = lambda k: list(r[k]["pieces"])
    check("untouched, both styles show the same seven in the same order", ls("open") == ls("board") == SEVEN, (ls("open"), ls("board")))
    check("one switch and one size count in both", ls("board6") == ls("open6") == six and len(texts(r["open6"], "clock")) > len(texts(r["open"], "clock")), (ls("board6"), ls("open6")))
    check("an order that was dragged is the order of both", ls("dragged")[:2] == ["weather", "clock"] and ls("after") == ls("dragged"), (ls("dragged"), ls("after")))
    check("a switch of the style asks for no new picture", r["last"].get("asked") == 1 and r["last"]["dayFace"] == "read", r["last"].get("asked"))
    check("words that were being written are kept when the style changes", ["noteAdd", "half a wor"] in r["last"]["calls"], (r["writing"].get("caret"), r["last"]["calls"]))


# ── ground ── the words of Open on the wallpaper, measured in the picture that was drawn
def con(a, b): return (max(a, b) + .05) / (min(a, b) + .05)
def ring(img, x, y, w, h):
    """the darkest and the brightest of what is drawn round a word, 2 to 3 px off its letters, one place in ten left out at each end"""
    W, H, rows, c = img; v = []
    for yy in range(int(y) - 3, int(y + h) + 4):
        for xx in range(int(x) - 3, int(x + w) + 4):
            if 0 <= xx < W and 0 <= yy < H and (yy < y - 1 or yy > y + h or xx < x - 1 or xx > x + w): v.append(lum(rows[yy][xx * c:xx * c + 3]))
    v.sort(); return v[len(v) // 10], v[-1 - len(v) // 10]
def measured(o, img):
    """the lowest contrast of any word in view against what was drawn round it: (contrast, word)"""
    out = []
    for slug, p in o["pieces"].items():
        if p["op"] != 1: continue
        for w in p["words"]:
            ink = lum(bytes.fromhex(w["c"][-6:])); lo, hi = ring(img, p["x"] + w["x"], p["y"] + w["y"] + w["h"] * .2, w["w"], w["h"] * .6)
            out.append((round(min(con(ink, lo), con(ink, hi)), 2), slug, w["t"]))
    f = o.get("foot")
    if f: lo, hi = ring(img, f["x"], f["y"] + f["h"] * .2, f["w"], f["h"] * .6); ink = lum(bytes.fromhex(f["c"][-6:])); out.append((round(min(con(ink, lo), con(ink, hi)), 2), "foot", f["t"]))
    return sorted(out)
def sky(p):                                                                    # a bright sky with white clouds
    import math
    def at(x, y): c = max(0, min(1, .5 + .5 * math.sin(x / 9 + 2 * math.sin(y / 13)) * math.cos(y / 11))); return (int(150 + 95 * c), int(190 + 58 * c), int(232 + 20 * c))
    png(p, 192, 120, at)
def flat(v): return lambda p: png(p, 64, 40, lambda x, y: (v, v, v))
def halves(p): png(p, 192, 120, lambda x, y: (208, 226, 240) if y < 52 else (14, 16, 26))
def inks(o): return {s: ("dark" if p["dark"] else "white") + ("+" if p["veil"] else "") for s, p in o["pieces"].items()}

def part_ground():
    def still(a):
        name, wall, ground = a; r = Run("ground-" + name, [*host(), ["style", "WidgetOpen"], ["rest"], ["snap", "a"], ["grab", "@a.png"], ["wait", 50]], wall=wall, ground=ground, photos=GOOD); ran(r)
        if "a" not in r.png: check(name + ": there is a picture", False); return
        t = pathlib.Path(tempfile.mkdtemp(prefix="t0259-px-")) / "a.png"; t.write_bytes(r.png["a"]); img = pixels(t); shutil.rmtree(t.parent, ignore_errors=True)
        o = r["a"]; low = measured(o, img); ink = inks(o); kind = o["m"].get("ground")
        check(name + ": every word in view reaches 4.5 to 1 in the picture itself", len(low) > 30 and low[0][0] >= 4.5, low[:6])
        if os.environ.get("T59_SAY"): print("     lowest:", low[:3], ink)
        if name == "sky": check("on a bright sky all words are dark, with no shade", set(ink.values()) == {"dark"}, ink)
        if name == "halves": check("bright above, dark below: decided piece by piece, with a shade where one lies across both", [ink[s] for s in ("clock", "weather", "sticky", "calendar")] == ["dark", "dark", "white+", "white"], ink)
        if name == "grey": check("where neither reaches it: white, with a shade", set(ink.values()) == {"white+"}, ink)
        if name.startswith("unread"): check("a wallpaper that cannot be read: white words with a shade, never alone", kind == "unknown" and set(ink.values()) == {"white+"}, (kind, ink))
        if name == "night": check("on a dark wallpaper: white, no shade", kind == "read" and set(ink.values()) == {"white"}, (kind, ink))
        if name == "sky":                                                      # the small weather pictures keep their edge
            p = o["pieces"]["weather"]; W, H, rows, c = img; x0 = p["x"] + 24 + 324 - 48; y0 = p["y"] + 4
            box = [lum(rows[y][x * c:x * c + 3]) for y in range(y0, y0 + 48) for x in range(x0, x0 + 48)]; out = [lum(rows[y][x * c:x * c + 3]) for y in range(y0, y0 + 48) for x in (x0 - 4, x0 - 3)]
            cloud, edge, around = max(box), min(box), sorted(out)[len(out) // 2]
            check("the white cloud on a bright sky has an edge of 3 to 1 against the sky and against itself", con(edge, around) >= 3 and con(edge, cloud) >= 3, (con(edge, around), con(edge, cloud), con(cloud, around)))
    def stars(_):
        r = Run("ground-stars", [*host(), ["style", "WidgetOpen"], ["rest"], ["snap", "a"]], sky="headliner", photos=GOOD); ran(r)
        check("the shell's own star sky is dark: white, no shade, and no picture is read", r["a"]["m"].get("ground") == "dark" and set(inks(r["a"]).values()) == {"white"} and r["a"]["reads"] == 0, (r["a"]["m"].get("ground"), inks(r["a"])))
        b = Run("ground-board", [*host(), ["style", "WidgetBoard"], ["rest"], ["snap", "a"]], wall=flat(250), photos=GOOD); ran(b)
        check("Board has its own ground: white words on every wallpaper", set(inks(b["a"]).values()) == {"white"}, inks(b["a"]))
    def moving(_):
        quick = lambda n: [["wheel", -120], ["wait", 60], ["snap", n + "1"], ["wait", 90], ["snap", n + "2"], ["wait", 90], ["snap", n + "3"], ["rest"], ["snap", n + "4"]]
        r = Run("ground-moving", [*host(), ["style", "WidgetOpen"], ["rest"], ["snap", "a"], *quick("m"), *quick("n"), ["wheel", 1200], ["wheel", 1200], ["wait", 100], ["rest"], ["snap", "b"], ["wait", 600], ["snap", "c"], ["down", "clock", 174, 60], *[["drag", 0, 12] for _ in range(12)], ["wait", 500], ["snap", "held"], ["up"], ["wait", 50], ["rest"]], wall=halves, photos=GOOD, size=(1366, 768)); ran(r)
        for n, was in (("m", "a"), ("n", "m4")):
            for i in "123":
                if r[n + i].get("resting") is False: check("while the column moves no word changes its colour (%s%s)" % (n, i), inks(r[n + i]) == inks(r[was]) and all(p["mix"] in (0, 1) for p in r[n + i]["pieces"].values()), (inks(r[was]), inks(r[n + i])))
        check("it was looked at while it moved", r["held"].get("resting") is False and inks(r["held"]) == inks(r["c"]), (inks(r["held"]), inks(r["c"])))
        check("at rest the pieces are decided anew where they stand now", inks(r["m4"]) != inks(r["a"]) or inks(r["n4"]) != inks(r["a"]), (inks(r["a"]), inks(r["m4"]), inks(r["n4"])))
        check("back at the top it is as before, and nothing is decided while nothing changes", inks(r["b"]) == inks(r["a"]) and r["c"]["judged"] == r["b"]["judged"], (inks(r["a"]), inks(r["b"]), r["b"].get("judged"), r["c"].get("judged")))
        check("the picture was read once", r["c"].get("reads") == 1, r["c"].get("reads"))
    def other(a):
        name, settings = a; mk = lambda p: (flat(12)(p), flat(245)(p.parent / "bright.png"))
        r = Run("ground-" + name, [*host(), ["style", "WidgetOpen"], ["rest"], ["snap", "a"], ["down", "clock", 174, 60], ["drag", 0, 12], ["drag", 0, 12], ["drag", 0, 12], ["conf", "@fakes/bright.png"], ["wait", 900], ["snap", "mid"], ["up"], ["wait", 50], ["rest"], ["snap", "b"], ["track", "clock"], ["conf", "@fakes/wall.png"], ["wait", 200], ["rest"], ["snap", "c"], ["conf", "@fakes/none.png"], ["wait", 200], ["rest"], ["snap", "d"]], wall=mk, photos=GOOD, settings=settings, size=(1366, 768)); ran(r)
        check(name + ": a new wallpaper that comes while a piece is carried waits until it is put down", r["mid"].get("resting") is False and set(inks(r["mid"]).values()) == {"white"} and set(inks(r["b"]).values()) == {"dark"}, (r["mid"].get("resting"), inks(r["mid"]), inks(r["b"])))
        mixes = r["c"].get("mixes") or [-1]; part = [m for m in mixes if 0 < m < 1]
        if settings: check("with Reduce motion the colour changes at once", part == [] and mixes[-1] == 0, mixes)
        else: check("otherwise it is one fade, one way", len(part) >= 2 and mixes == sorted(mixes, reverse=True) and mixes[-1] == 0, mixes)
        check(name + ": back to white, and with a shade when the next one cannot be read", set(inks(r["c"]).values()) == {"white"} and set(inks(r["d"]).values()) == {"white+"}, (inks(r["c"]), inks(r["d"])))
    jobs = [(still, ("sky", sky, None)), (still, ("halves", halves, None)), (still, ("grey", flat(118), None)), (still, ("night", flat(20), None)), (still, ("unread-white", "none", "#FFFFFF")), (still, ("unread-black", "none", "#000000")), (stars, 0), (moving, 0), (other, ("change", None)), (other, ("change-reduced", {"reduced_motion": True}))]
    each(lambda j: j[0](j[1]), jobs)


# ── day ── the picture of the day and its helper
def part_day():
    def one(a):
        name, photos, steps, opts, judge = a; r = Run("day-" + name, [*host(), *([["on", ["photos"]]] if name != "off" else []), ["style", "WidgetOpen"], *steps], photos=photos, **opts)
        if name in ("gone", "passed"): r.err = "\n".join(l for l in r.err.split("\n") if "Cannot open" not in l)      # Qt says that much itself
        ran(r); judge(r)
    def face(k, f, asked=None, why=""): return lambda r: check("the helper %s: %s" % (why, f), r[k].get("dayFace") == f and (f == "read" or r[k]["dayPath"] == "") and (asked is None or r[k]["asked"] == asked), (r[k].get("dayFace"), r[k].get("dayPath"), r[k].get("asked"), asked))
    def calm(r):
        face("a", "read", 1, "answers")(r)
        check("the minutes of a day bring no new question", r["b"].get("asked") == 1, r["b"].get("asked"))
        check("a change in the library brings one question, however many files it was", r["c"].get("asked") == 2 and r["c"]["dayPath"].endswith("/tall.png"), (r["c"].get("asked"), r["c"].get("dayPath")))
        check("a path with a blank and a # is drawn", "a picture #1" in r["a"]["dayPath"] and "a" in r.png)
    def morrow(r):
        check("the next day it is asked for that day's picture", r["b"].get("asked") == 2 and r["b"]["dayPath"].endswith("/tall.png"), (r["b"].get("asked"), r["b"].get("dayPath")))
        check("the picture of yesterday is never today's: an answer of another day is a failed one", r["c"].get("dayFace") == "failed" and r["c"]["dayPath"] == "" and "Mirror Lake" not in texts(r["c"], "photos"), (r["c"].get("dayFace"), texts(r["c"], "photos")))
    def off(r):
        check("switched off, nothing is asked and no picture is kept", r["a"].get("asked") == 0 and r["c"]["dayPath"] == "" and r["c"]["asked"] == 1, (r["a"].get("asked"), r["c"].get("dayPath"), r["c"].get("asked")))
        check("back on, it is asked anew", r["d"].get("asked") == 2 and r["d"]["dayFace"] == "read", (r["d"].get("asked"), r["d"].get("dayFace")))
    w = lambda n: [["wait", n], ["snap", "a"]]; day1 = {"now": ms(NOW + datetime.timedelta(days=1))}
    jobs = [("calm", GOOD, [["wait", 1500], ["snap", "a"], ["grab", "@a.png"], *[["set", {"now": ms(NOW + datetime.timedelta(minutes=i))}] for i in range(1, 9)], ["wait", 500], ["snap", "b"], ["day", picture("tall.png", 30, 48, today=iso(0))], ["changed"], ["wait", 200], ["changed"], ["wait", 200], ["changed"], ["wait", 2600], ["snap", "c"]], {}, calm),
            ("morrow", GOOD, [["wait", 1500], ["day", picture("tall.png", 30, 48, today=iso(1))], ["set", day1], ["wait", 1200], ["snap", "b"], ["set", {"now": ms(NOW + datetime.timedelta(days=2))}], ["wait", 1800], ["snap", "c"]], {}, morrow),
            ("off", GOOD, [["on", ["clock"]], ["wait", 900], ["snap", "a"], ["on", ["clock", "photos"]], ["wait", 1200], ["on", ["clock"]], ["wait", 300], ["snap", "c"], ["on", ["clock", "photos"]], ["wait", 1200], ["snap", "d"]], {"first": ["clock"]}, off),
            ("empty", EMPTY, w(1200), {}, face("a", "empty", 1, "finds no picture")),
            ("missing", GOOD, w(1200), {"helper": ["/nonexistent/photos-io"]}, face("a", "failed", 1, "is not there")),
            ("silent", dict(GOOD, sleep=20), w(2600), {"patience": 900}, face("a", "failed", 1, "says nothing")),
            ("garbage", {"raw": "<html>"}, w(1200), {}, face("a", "failed", 1, "answers with something else")),
            ("nothing", {"raw": ""}, w(1200), {}, face("a", "failed", 1, "answers with nothing")),
            ("error", {"raw": '{"ok": false, "error": "the index is locked"}'}, w(1200), {}, face("a", "failed", 1, "says that it failed")),
            ("code", dict(GOOD, code=3), w(1200), {}, face("a", "failed", 1, "ends badly after a good word")),
            ("relative", {"answer": {"ok": True, "state": "picture", "path": "a.png"}}, w(1200), {}, face("a", "failed", 1, "names no full path")),
            ("again", {"raw": ""}, [["wait", 3500], ["snap", "a"], ["day", picture(today=iso(0))], ["changed"], ["wait", 2800], ["snap", "b"]], {"again1": 500}, lambda r: (face("a", "failed", 2, "fails, and is asked again only now and then")(r), face("b", "read", 3, "is well again after a change")(r))),
            ("gone", {"answer": {"ok": True, "state": "picture", "path": "%was here.png", "date": "", "place": "", "w": 4, "h": 3}}, w(2500), {}, face("a", "failed", 2, "names a file that is gone: it is asked once more, then")),
            ("passed", {"answer": {"ok": True, "state": "picture", "path": "%cut short.png", "date": "", "place": "", "w": 4, "h": 3}, "then": GOOD["answer"]}, [["wait", 2500], ["snap", "a"], ["wait", 1500], ["snap", "b"]], {"again1": 500}, lambda r: (face("a", "read", 2, "is told which picture could not be drawn and names another")(r), face("b", "read", 2, "is then left alone")(r)))]
    each(one, jobs)


def each(fn, args):
    """the runs of a part side by side; `gate` lets only a few windows be open at once"""
    err = []
    def go(a):
        try: fn(a)
        except Exception as e: err.append("%s: %r" % (a, e))
    t = [threading.Thread(target=go, args=(a,)) for a in args]
    [x.start() for x in t]; [x.join() for x in t]
    if err: check("a part broke off", False, err)


PARTS = {k[5:]: v for k, v in list(globals().items()) if k.startswith("part_")}
def main(parts=("faces", "sizes", "shapes", "alone")):
    names = list(PARTS) if "all" in sys.argv[1:] else [a for a in sys.argv[1:] if a in PARTS] or parts
    if not (QS / "WidgetOpen.qml").exists(): print("FAIL there is no WidgetOpen.qml, WidgetBoard.qml, WidgetPhotos.qml"); return 1
    for n in names: PARTS[n]()
    print("%s %s (%s): %d of %d checks" % ("PASS" if all(results) and results else "FAIL", pathlib.Path(sys.argv[0]).stem, ", ".join(names), sum(results), len(results)))
    return 0 if results and all(results) else 1


if __name__ == "__main__": sys.exit(main())
