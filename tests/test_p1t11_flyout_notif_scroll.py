#!/usr/bin/env python3
"""P1-T11 (T-0036): the flyout's Notifications list has its own room.

The owner, 12-18: with many notifications the list in the right flyout grew as tall as it liked and pushed Clipboard, Capture and
Power far down. The groups now live in a box that is as tall as they are up to about a third of the flyout, and scroll inside it.

Everything below except part 1 is the REAL quickshell/FlyCard.qml, run sealed in a private headless compositor (cage), with a stand-in
host that holds made-up notifications. What is done to it is real input: a mouse wheel (QtTest's event sender), real clicks, and a
TOUCHPAD: a tiny Wayland client in this file asks the private compositor for a virtual pointer and scrolls two-finger style
(many small steps from a "finger", then the stop), which is what a laptop sends and is handled differently from a wheel.

  1. the source: the list is in a box, the header is not; edges dissolve with the widgets' shader; nothing new runs on a timer
  2. sizes: 24 notifications no longer push the next section away; the box's height on flyouts of four heights; few and none
  3. the wheel: over the list it scrolls the list; at the list's end it goes on to the flyout; back up is the list's; elsewhere is the flyout's
  4. a flyout scroll that began elsewhere is not taken over when the list slides under the pointer
  5. the touchpad: the same four things with two-finger scrolling
  6. the keys walk through the list; clicks still reach the cards; a list that gets shorter while scrolled stays in view
  7. Page Down / Page Up / the arrows, as real key presses until nothing moves: every notification is shown on the way, on five sizes
     (added after Stage 1 found Page Down skipping most of the list; part 6 only ever stepped 48 px by calling scrollBy)

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1t11_flyout_notif_scroll.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_p1t11
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def code(text): return re.sub(r"//[^\n]*", "", text)

# ---------------------------------------------------------------- 1. the source
src = code((repo / "quickshell/FlyCard.qml").read_text(encoding="utf-8"))
a, b = src.index("Column { id: secNotif"), src.index("Column { id: secClip")
sec = src[a:b]
i_label, i_dnd, i_box, i_flick, i_groups = (sec.find(t) for t in ('Label { text: fly.notifCount > 0', 'title: qsTr("Do Not Disturb")', "Item { id: notifView", "Flickable { id: nfl", 'Repeater { model: fly.h("notifGroups", [])'))
ok(0 <= i_label < i_dnd < i_box < i_flick < i_groups and sec.count('fly.h("notifGroups", [])') == 1,
   "the groups are drawn once, inside the list's own Flickable; the header, Do Not Disturb and the focus timer are above it and outside it")
ok('qsTr("Clear all? Again") : qsTr("Clear all")' in sec[i_label:i_dnd] and 'fly.confirmStep("notif-clear-all")' in sec[i_label:i_dnd],
   "the header keeps its Clear all, and Clear all still asks once more (the owner's rule for anything that cannot be undone)")
ok(re.search(r"height: Math\.min\(notifList\.height, fly\.notifCap\)", sec) is not None and "visible: fly.notifCount > 0" in sec[i_box:i_flick]
   and re.search(r"readonly property int notifCap: Math\.round\(Math\.max\(Math\.min\(280, fl\.height \* 0\.5\), Math\.min\(340, fl\.height \* 0\.36\)\)\)", src) is not None,
   "the box is as tall as its notifications up to the cap: 36 % of the flyout, 280 to 340 px, never over half of a short flyout; gone when there are none")
ok('fragmentShader: Qt.resolvedUrl("shaders/edge_fade.frag.qsb")' in sec[i_flick:i_groups] and "Math.min(fly.notifFade, nfl.moreAbove)" in sec and "Math.min(fly.notifFade, nfl.moreBelow)" in sec
   and "layer.enabled: nfl.height > 0 && (nfl.moreAbove > 0.5 || nfl.moreBelow > 0.5)" in sec,
   "an edge that hides something dissolves through the widgets' own edge shader, by no more than what it hides; an edge that hides nothing is untouched")
ok("Timer" not in sec[i_box:] and "running: true" not in sec[i_box:] and "Animation.Infinite" not in sec[i_box:],
   "the box runs nothing on its own: no timer, no endless animation")
ok("Accessible.role: Accessible.List" in sec[i_box:i_flick] and 'Accessible.name: qsTr("Notifications")' in sec[i_box:i_flick],
   "a screen reader is told the box is the Notifications list")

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

ENTRY = r'''
// TEST ENTRY (tests/test_p1t11_flyout_notif_scroll.py). The REAL FlyCard.qml, alone in a plain window, with a stand-in host that holds N made-up notifications.
// Reads what is on screen (by walking the card's own items) and turns a real mouse wheel over it (QtTest's event sender).
import QtQuick
import QtTest
import Quickshell
ShellRoot {
    id: root
    readonly property int n: parseInt(Quickshell.env("FLY_N") || "24")
    readonly property int cardH: parseInt(Quickshell.env("FLY_H") || "700")
    readonly property string out: Quickshell.env("FLY_OUT") || "/tmp"
    readonly property string tag: Quickshell.env("FLY_TAG") || "x"
    readonly property string mode: Quickshell.env("FLY_MODE") || "look"

    QtObject {
        id: fake
        property var list: []
        readonly property int notifCount: list.length
        readonly property var notifGroups: {
            var by = {}, order = [], l = fake.list;
            for (var i = l.length - 1; i >= 0; i--) { var a = l[i].appName; if (by[a] === undefined) { by[a] = []; order.push(a); } by[a].push(l[i]); }
            var o = []; for (var j = 0; j < order.length; j++) o.push({ app: order[j], items: by[order[j]] });
            return o;
        }
        function notifWhen(x) { return x ? x.when : ""; }
        function notifClearGroup(items) { var c = (items || []).slice(); for (var i = 0; i < c.length; i++) c[i].dismiss(); }
        function drop(id) { var l = []; for (var i = 0; i < fake.list.length; i++) if (fake.list[i].id !== id) l.push(fake.list[i]); fake.list = l; }
        function fill(count) {
            var apps = ["Mail", "Messages", "Backups", "Calendar", "Updates"], per = [8, 6, 4, 3, 3], l = [], k = 0;
            var words = ["Quarterly numbers are in", "Lunch on Thursday?", "Backup finished", "Standup in 10 minutes", "3 updates are ready",
                         "Re: the invoice", "Photos from the weekend", "Nightly copy is complete", "Dentist, 3 PM tomorrow", "Restart to finish updating"];
            for (var a = 0; a < apps.length && k < count; a++)
                for (var i = 0; i < per[a] * Math.ceil(count / 24) && k < count; i++, k++)
                    (function (id, app, i) {
                        l.push({ id: id, appName: app, summary: words[(id * 3 + a) % words.length], when: (9 + (id % 3)) + ":" + (10 + id) + " AM",
                                 body: i % 3 === 0 ? "A second line with a little more to read, so some cards are taller than others." : "",
                                 actions: [], dismiss: function () { fake.drop(id); } });
                    })(k + 1, apps[a], i);
            fake.list = l;
        }
    }

    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 460; implicitHeight: 720
        color: "#06040a"
        Item {
            anchors.fill: parent
            HoverHandler { id: hh }            // where the pointer is, in the window (an ANCESTOR of the card: a covering sibling would take the hover from it)
            Item {
                id: stage
                x: 20; y: 10; width: card.width; height: card.height
                SurfaceFloor { cornerRadius: Theme.r3 }
                FlyCard { id: card; host: fake; height: root.cardH }
            }
        }
        Item { TestCase { id: tc; name: "fly"; when: false } }
    }

    // ── reading the card ──
    function isFlick(it) { return it && it.flickDeceleration !== undefined && it.contentY !== undefined; }
    function findAll(it, test, depth, acc) {
        if (!it || depth > 40) return acc;
        if (test(it)) acc.push(it);
        var k = it.children || [];
        for (var i = 0; i < k.length; i++) findAll(k[i], test, depth + 1, acc);
        if (isFlick(it) && it.contentItem) { var c = it.contentItem.children || []; for (var j = 0; j < c.length; j++) findAll(c[j], test, depth + 1, acc); }
        return acc;
    }
    readonly property var flicks: findAll(card, isFlick, 0, [])
    function outer() { var f = findAll(card, isFlick, 0, []); return f.length ? f[0] : null; }
    function inner() { var f = findAll(card, isFlick, 0, []); return f.length > 1 ? f[1] : null; }
    function labels() {
        var o = outer(), out = {};
        var ls = findAll(card, function (it) { return it.action !== undefined && typeof it.actionTapped === "function" && it.text !== undefined; }, 0, []);
        for (var i = 0; i < ls.length; i++) out[String(ls[i].text).split("  ")[0]] = Math.round(ls[i].mapToItem(o.contentItem, 0, 0).y);
        for (var j = 0; j < ls.length; j++) if (String(ls[j].text).indexOf("Notifications") === 0) root.header = String(ls[j].text);
        return out;
    }
    property string header: ""
    function r1(v) { return Math.round(v * 10) / 10; }
    function read(step) {
        var o = outer(), i = inner(), L = labels();
        var d = { step: step, n: fake.notifCount, cardH: card.height,
                  outer: o ? { y: r1(o.contentY), h: r1(o.height), ch: r1(o.contentHeight), moving: o.moving } : null,
                  inner: i ? { y: r1(i.contentY), h: r1(i.height), ch: r1(i.contentHeight), moving: i.moving, interactive: i.interactive, latch: card.flyoutLatch, fade: i.layer.enabled,
                               above: r1(i.moreAbove === undefined ? -1 : i.moreAbove), below: r1(i.moreBelow === undefined ? -1 : i.moreBelow),
                               top: Math.round(i.mapToItem(o.contentItem, 0, 0).y), vis: i.visible } : null,
                  labels: L, header: root.header, cap: card.notifCap === undefined ? null : card.notifCap };
        // how far the flyout must be scrolled before the section AFTER Notifications starts to show
        if (o && L["Clipboard"] !== undefined) d.toReachNext = Math.max(0, L["Clipboard"] - Math.round(o.height));
        if (o && L["Notifications"] !== undefined && L["Clipboard"] !== undefined) d.notifSectionH = L["Clipboard"] - L["Notifications"];
        console.log("T36 " + JSON.stringify(d));
        return d;
    }
    function shot(name) { stage.grabToImage(function (r) { r.saveToFile(root.out + "/" + root.tag + "-" + name + ".png"); console.log("T36SHOT " + name); }); }
    // a real wheel notch at a point of the card (down = towards the end of a list)
    function wheelAt(item, fx, fy, notches) { tc.mouseWheel(item, item.width * fx, item.height * fy, 0, -120 * notches); }
    function wheelInner(notches) { var i = inner(); if (i) wheelAt(i, 0.5, 0.5, notches); }
    function wheelAbove(notches) { var o = outer(); tc.mouseWheel(o, o.width * 0.5, 30, 0, -120 * notches); }   // over the top of the flyout's own column
    // a real click (press and release) on the first item of the list that passes `test`
    function clickFirst(test, what) {
        var i = inner(); if (!i) return false;
        var f = findAll(i.contentItem, test, 0, []);
        for (var k = 0; k < f.length; k++) {
            var p = f[k].mapToItem(i, f[k].width / 2, f[k].height / 2);
            if (p.y > 4 && p.y < i.height - 4) { tc.mouseClick(f[k], f[k].width / 2, f[k].height / 2); console.log("T36CLICK " + what + " at list y " + Math.round(p.y)); return true; }
        }
        console.log("T36CLICK " + what + " NOT FOUND"); return false;
    }
    function isClose(it) { return it.name === "close" && it.size !== undefined; }                     // a card's x glyph
    function isClear(it) { return typeof it.tapped === "function" && it.text === "Clear" || it.text === "Clear? Again"; }   // a group's Clear link
    function atNotif() { card.showSection("notifications", false); }
    // ── the virtual touchpad (ptrdrive.py listens to these lines) ──
    property real offX: 0
    property real offY: 0
    function ptrMove(x, y) { console.log("T36PTR move " + Math.round(x + offX) + " " + Math.round(y + offY)); }      // x, y: in the window
    function ptrScroll(dy) { console.log("T36PTR scroll " + Math.round(dy)); }
    function ptrOver(item, fx, fy) { var p = item.mapToItem(null, item.width * fx, item.height * fy); ptrMove(p.x, p.y); }
    function hover() { return { x: Math.round(hh.point.position.x), y: Math.round(hh.point.position.y), on: hh.hovered }; }

    // ── paging (the probe is verifier-sonnet-2's, from the Stage 1 review of this ticket) ──
    // A notification counts as SHOWN by a press if, after it, at least half of its card is inside the list's box AND inside the flyout.
    property var seen: ({})
    function notifCards() { var i = inner(); return findAll(i ? i.contentItem : outer().contentItem, function (it) { return it.ctlStamp !== undefined; }, 0, []); }
    function mark() {
        var o = outer(), i = inner(), c = notifCards(), n = 0;
        for (var k = 0; k < c.length; k++) {
            var y = c[k].mapToItem(o, 0, 0).y, h = c[k].height, lo = 0, hi = o.height;
            if (i) { var by = i.mapToItem(o, 0, 0).y; lo = Math.max(lo, by); hi = Math.min(hi, by + i.height); }
            if (Math.min(y + h, hi) - Math.max(y, lo) >= h / 2) { root.seen[c[k].modelData.id] = true; n += 1; }
        }
        return n;
    }
    function page(key, max, step) {
        var o = outer(), presses = 0, listMoves = 0;
        root.seen = {}; mark();
        for (var n = 0; n < max; n++) {
            var i = inner(), a = o.contentY, b = i ? i.contentY : 0;
            card.key({ key: key });
            mark();
            if (o.contentY === a && (i ? i.contentY : 0) === b) break;
            presses += 1; if (i && i.contentY !== b) listMoves += 1;
        }
        var all = notifCards(), missed = 0, i2 = inner();
        for (var k = 0; k < all.length; k++) if (!root.seen[all[k].modelData.id]) missed += 1;
        console.log("T36 " + JSON.stringify({ step: step, total: all.length, missed: missed, presses: presses, listMoves: listMoves, flyH: Math.round(o.height), boxH: i2 ? Math.round(i2.height) : -1,
            outerAtEnd: o.contentY >= o.contentHeight - o.height - 1, outerAtTop: o.contentY <= 0.5, listAtEnd: i2 ? i2.contentY >= i2.contentHeight - i2.height - 1 : true, listAtTop: i2 ? i2.contentY <= 0.5 : true }));
    }
    function toTop() { var o = outer(), i = inner(); o.contentY = 0; if (i) i.contentY = 0; }
    function toEnd() { var o = outer(), i = inner(); o.contentY = Math.max(0, o.contentHeight - o.height); if (i) i.contentY = Math.max(0, i.contentHeight - i.height); }

    property var plans: ({
        // pictures and sizes
        "look": [
            [2500, function () { root.read("top"); root.shot("1-top"); }],
            [400,  function () { root.atNotif(); }],
            [900,  function () { root.read("at-notifications"); root.shot("2-at-notifications"); }],
            [400,  function () { root.wheelInner(3); }],
            [900,  function () { root.read("list-scrolled"); root.shot("3-list-scrolled"); }],
            [400,  function () { var i = root.inner(); if (i) i.contentY = Math.max(0, i.contentHeight - i.height); }],
            [600,  function () { root.read("list-at-end"); root.shot("4-list-at-end"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // who gets the wheel
        "wheel": [
            [2500, function () { root.read("start"); root.atNotif(); }],
            [900,  function () { root.read("at-notifications"); root.wheelInner(1); }],
            [900,  function () { root.read("one-notch-over-list"); root.wheelInner(2); }],
            [900,  function () { root.read("three-notches-over-list"); var i = root.inner(); if (i) i.contentY = Math.max(0, i.contentHeight - i.height); }],
            [500,  function () { root.read("list-put-at-end"); root.wheelInner(1); }],
            [900,  function () { root.read("notch-at-end-goes-on"); root.wheelInner(-1); }],
            [900,  function () { root.read("notch-back-up"); var o = root.outer(); o.contentY = 0; var i = root.inner(); if (i) i.contentY = 0; }],
            [500,  function () { root.read("both-at-top"); root.wheelAbove(1); }],
            [900,  function () { root.read("notch-elsewhere"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // a touchpad (two-finger scroll: many small steps from a "finger", then a stop)
        "touch": [
            [2500, function () { root.atNotif(); }],
            [900,  function () { console.log("T36PTR move 640 360"); }],
            [500,  function () { var h = root.hover(); root.offX = 640 - h.x; root.offY = 360 - h.y; console.log("T36CAL " + JSON.stringify(h)); root.ptrOver(root.inner(), 0.5, 0.5); }],
            [500,  function () { console.log("T36HOV " + JSON.stringify(root.hover())); root.read("tp-start"); root.ptrScroll(150); }],
            [1200, function () { root.read("tp-list-scrolled"); var i = root.inner(); i.contentY = i.contentHeight - i.height - 40; }],
            [400,  function () { root.read("tp-near-end"); root.ptrScroll(200); }],
            [1500, function () { root.read("tp-end-goes-on"); root.ptrScroll(-100); }],
            [1500, function () { root.read("tp-back-up"); var o = root.outer(); o.contentY = 100; root.inner().contentY = 0; }],
            [400,  function () { var i = root.inner(), p = i.mapToItem(null, i.width / 2, -40); root.ptrMove(p.x, p.y); }],   // 40 px above the list: on the focus row
            [500,  function () { root.read("tp-above-list"); root.ptrScroll(300); }],                                        // the list slides under the pointer on the way
            [1800, function () { root.read("tp-slid-under"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // the keys
        "keys": [
            [2500, function () { root.atNotif(); }],
            [900,  function () { root.read("k-start"); for (var k = 0; k < 5; k++) card.scrollBy(48); }],
            [400,  function () { root.read("k-5-down"); for (var k = 0; k < 40; k++) card.scrollBy(48); }],
            [400,  function () { root.read("k-45-down"); for (var k = 0; k < 3; k++) card.scrollBy(-48); }],
            [400,  function () { root.read("k-3-up"); for (var k = 0; k < 14; k++) card.scrollBy(-48); }],
            [400,  function () { root.read("k-17-up"); card.scrollBy(-1e9); }],
            [400,  function () { root.read("k-home"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // REAL KEYS, through the card's own key door, pressed until nothing moves: is every notification shown on the way?
        // (Stage 1 found Page Down skipping 19 of 24: a page is 0.8 of the FLYOUT, several times the list's box.)
        "pages": [
            [2500, function () { root.page(Qt.Key_PageDown, 80, "pgdn"); }],
            [400,  function () { root.toEnd(); }],
            [400,  function () { root.page(Qt.Key_PageUp, 80, "pgup"); }],
            [400,  function () { root.toTop(); }],
            [400,  function () { root.page(Qt.Key_Down, 900, "down"); }],
            [400,  function () { root.toEnd(); }],
            [400,  function () { root.page(Qt.Key_Up, 900, "up"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // the flyout is already moving when the wheel lands on the list
        "latch": [
            [2500, function () { var o = root.outer(); o.contentY = 100; }],
            [400,  function () { root.read("l-start"); root.wheelAbove(1); }],
            [60,   function () { root.read("l-flyout-moving"); root.wheelInner(1); }],
            [1000, function () { root.read("l-after"); root.wheelInner(1); }],
            [1000, function () { root.read("l-at-rest-list-takes-it"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // clicks still reach the cards (something now lies over the list to watch the wheel), and a list that gets shorter stays in view
        "taps": [
            [2500, function () { root.atNotif(); }],
            [900,  function () { root.read("t-start"); root.clickFirst(root.isClose, "x"); }],
            [500,  function () { root.read("t-one-dismissed"); root.clickFirst(root.isClear, "Clear"); }],
            [700,  function () { root.read("t-clear-armed"); root.clickFirst(root.isClear, "Clear again"); }],
            [500,  function () { root.read("t-group-cleared"); var i = root.inner(); i.contentY = i.contentHeight - i.height; }],
            [300,  function () { root.read("t-at-end"); fake.list = fake.list.slice(0, 9); }],
            [500,  function () { root.read("t-shorter-while-at-end"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // how tall the list may get, on flyouts of four heights
        "caps": [
            [2500, function () { root.read("h700"); card.height = 330; }],
            [500,  function () { root.read("h330"); card.height = 1000; }],
            [500,  function () { root.read("h1000"); card.height = 1300; }],
            [500,  function () { root.read("h1300"); }],
            [300,  function () { Qt.quit(); }]
        ],
        // fewer and none
        "shrink": [
            [2500, function () { root.atNotif(); }],
            [900,  function () { root.read("full"); fake.list = fake.list.slice(0, 2); }],
            [900,  function () { root.read("two"); root.shot("5-two-notifications"); fake.list = []; }],
            [900,  function () { root.read("none"); root.shot("6-no-notifications"); }],
            [300,  function () { Qt.quit(); }]
        ]
    })
    readonly property var plan: plans[mode]
    property int at: 0
    Component.onCompleted: fake.fill(root.n)
    Timer { id: tick; interval: root.plan[0][0]; running: true
        onTriggered: { var f = root.plan[root.at][1]; root.at++; f(); if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); } } }
}
'''

# The touchpad: a very small Wayland client that IS a pointer (see its own first lines). It only ever talks to the private compositor
# of its own sealed run.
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
whenever CMD prints 'T36PTR move X Y' or 'T36PTR scroll DY' it moves the virtual pointer there / scrolls two-finger style by DY px."""
import os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wlptr
w = wlptr.Wl()
if not w.start(): print("T36PTR-NO-VIRTUAL-POINTER"); sys.exit(3)
p = subprocess.Popen(sys.argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
for line in p.stdout:
    sys.stdout.write(line); sys.stdout.flush()
    m = re.search(r"T36PTR (move|scroll) (-?\d+)(?: (-?\d+))?", line)
    if not m: continue
    if m.group(1) == "move": w.move(int(m.group(2)), int(m.group(3)))
    else: w.finger_scroll(int(m.group(2)))
sys.exit(p.wait())
'''

gate = threading.Semaphore(4)
def run(mode, n=24, h=700):
    at = {tool: real(tool) for tool in ("cage", "qs")}
    for tool in at:
        if not at[tool]: return None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="p1t11-"))
    try:
        tree = work / "tree"
        shutil.copytree(repo / "quickshell", tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700)
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))
        (tree / "zz_p1t11.qml").write_text(ENTRY, encoding="utf-8")
        (work / "wlptr.py").write_text(WLPTR); (work / "ptrdrive.py").write_text(PTRDRIVE)
        # sealed: own HOME and runtime folder, no session or system bus, nothing on PATH. The card under test can start no tool and reach no service.
        env = {"LANG": "C.UTF-8", "PATH": "/nonexistent-p1t11", "HOME": str(home), "XDG_RUNTIME_DIR": str(rt), "PYTHONDONTWRITEBYTECODE": "1",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/p1t11-system-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/p1t11-bus",
               "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "LIBGL_ALWAYS_SOFTWARE": "1",
               "FLY_N": str(n), "FLY_H": str(h), "FLY_OUT": str(work), "FLY_TAG": "t", "FLY_MODE": mode}
        cmd = [at["qs"], "-p", str(tree / "zz_p1t11.qml")]
        if mode == "touch": cmd = [sys.executable, "-I", "-B", str(work / "ptrdrive.py")] + cmd
        with gate:
            r = subprocess.run(["/usr/bin/timeout", "-k", "5", "90", at["cage"], "--"] + cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("P1T11_LOG"): open("%s-%s.log" % (os.environ["P1T11_LOG"], mode), "w").write(log)      # keep a run's full log: P1T11_LOG=/some/prefix
        out = {}
        for m in re.finditer(r"T36 (\{.*\})", log):
            d = json.loads(m.group(1)); out[d["step"]] = d
        out["_clicks"] = re.findall(r"T36CLICK ([^\n]*)", log)
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration|Unable to assign)", l)
                and re.search(r"(FlyCard|zz_p1t11)\.qml", l)]
        if "T36PTR-NO-VIRTUAL-POINTER" in log: errs.append("the compositor gave no virtual pointer")
        return out, "\n".join(errs[:5])
    finally:
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(mode): res[mode] = run(mode)
MODES = ("look", "caps", "shrink", "wheel", "latch", "touch", "keys", "taps")
PAGES = ((24, 330), (24, 700), (24, 1000), (24, 1300), (60, 700))            # notifications, flyout height: the sizes the Stage 1 review measured
def go_pages(n, h): res["pages-%d-%d" % (n, h)] = run("pages", n, h)
th = [threading.Thread(target=go, args=(m,)) for m in MODES] + [threading.Thread(target=go_pages, args=p) for p in PAGES]
for t in th: t.start()
for t in th: t.join()

def R(mode):
    out, err = res[mode]
    if out is None: ok(False, "the '%s' run could not start: %s" % (mode, err)); return None
    return out
def g(d, step, part, key=None):
    v = ((d or {}).get(step) or {}).get(part)
    return v if key is None else (v or {}).get(key)
def near(v, want, tol=2): return v is not None and abs(v - want) <= tol
STEPS = {"look": 4, "caps": 4, "shrink": 3, "wheel": 9, "latch": 4, "touch": 7, "keys": 6, "taps": 6}
for m in MODES:
    out, err = res[m]
    ok(out is not None and err == "" and len(out) - 1 == STEPS[m], "the real card loads clean and every reading came back: '%s' (%s of %d) %s" % (m, len(out) - 1 if out else "-", STEPS[m], err))

# ---------------------------------------------------------------- 2. sizes
d = R("look")
if d:
    ok(g(d, "top", "n") == 24 and near(g(d, "top", "inner", "ch"), 1398, 60) and g(d, "top", "header") == "Notifications  \u00b7  24",
       "24 notifications are all in the list (%s px of them) and the header says how many (%r)" % (g(d, "top", "inner", "ch"), g(d, "top", "header")))
    ok(g(d, "top", "inner", "h") == g(d, "top", "cap") == 280 and g(d, "top", "notifSectionH") <= 280 + 200 and g(d, "top", "outer", "ch") < 1500,
       "the list's box is %s px, so the whole section is %s px (it was 1582 on ship with the same 24) and the flyout is %s px long (was 2462)"
       % (g(d, "top", "inner", "h"), g(d, "top", "notifSectionH"), g(d, "top", "outer", "ch")))
    ok(g(d, "top", "toReachNext") is not None and g(d, "top", "toReachNext") <= 200,
       "Clipboard starts %s px below the fold of a 624 px flyout (it was 1286 px away)" % g(d, "top", "toReachNext"))
    ok(g(d, "top", "inner", "fade") is True and g(d, "top", "inner", "above") == 0 and g(d, "top", "inner", "below") > 1000
       and g(d, "list-scrolled", "inner", "above") > 100 and g(d, "list-at-end", "inner", "below") == 0 and g(d, "list-at-end", "inner", "above") > 1000,
       "at the top only the bottom edge hides something; scrolled, both do; at the end only the top does (hidden above/below: %s/%s, %s/%s, %s/%s)"
       % tuple(g(d, s, "inner", k) for s in ("top", "list-scrolled", "list-at-end") for k in ("above", "below")))
d = R("caps")
if d:
    got = [(g(d, s, "outer", "h"), g(d, s, "inner", "h")) for s in ("h330", "h700", "h1000", "h1300")]
    ok(got == [(254, 127), (624, 280), (924, 333), (1224, 340)],
       "the box on flyouts of four heights (flyout column, box): %s. Half of a very short one, 280 at least, 36 %% in between, 340 at most" % got)
d = R("shrink")
if d:
    ok(g(d, "two", "n") == 2 and g(d, "two", "inner", "h") == g(d, "two", "inner", "ch") < 200 and g(d, "two", "inner", "interactive") is False and g(d, "two", "inner", "fade") is False,
       "two notifications: the box is exactly as tall as they are (%s px), does not scroll and has no faded edge" % g(d, "two", "inner", "h"))
    ok(g(d, "none", "n") == 0 and g(d, "none", "inner", "vis") is False and g(d, "none", "header") == "Notifications" and g(d, "none", "outer", "ch") < g(d, "two", "outer", "ch"),
       "none: no box at all, the header is the plain word, the flyout is shorter again")

# ---------------------------------------------------------------- 3. the wheel
d = R("wheel")
if d:
    o0 = g(d, "at-notifications", "outer", "y")
    ok(g(d, "one-notch-over-list", "inner", "y") > 30 and g(d, "one-notch-over-list", "outer", "y") == o0,
       "one wheel notch over the list scrolls the list (%s px) and not the flyout" % g(d, "one-notch-over-list", "inner", "y"))
    ok(g(d, "three-notches-over-list", "inner", "y") > 2.5 * g(d, "one-notch-over-list", "inner", "y") and g(d, "three-notches-over-list", "outer", "y") == o0,
       "two more notches: the list is at %s, the flyout has not moved" % g(d, "three-notches-over-list", "inner", "y"))
    end = g(d, "list-put-at-end", "inner", "y")
    ok(g(d, "notch-at-end-goes-on", "inner", "y") == end and g(d, "notch-at-end-goes-on", "outer", "y") > o0 + 30,
       "with the list at its end, the next notch goes on to the flyout (%s -> %s): the pointer is not trapped" % (o0, g(d, "notch-at-end-goes-on", "outer", "y")))
    ok(g(d, "notch-back-up", "inner", "y") < end - 30 and g(d, "notch-back-up", "outer", "y") == g(d, "notch-at-end-goes-on", "outer", "y"),
       "a notch back up is the list's again (%s -> %s), the flyout stays" % (end, g(d, "notch-back-up", "inner", "y")))
    ok(g(d, "notch-elsewhere", "outer", "y") > 30 and g(d, "notch-elsewhere", "inner", "y") == 0, "a notch anywhere else scrolls the flyout and leaves the list alone")

# ---------------------------------------------------------------- 4. a flyout scroll that began elsewhere
d = R("latch")
if d:
    ok(g(d, "l-flyout-moving", "outer", "moving") is True and g(d, "l-after", "inner", "y") == 0 and g(d, "l-after", "outer", "y") > g(d, "l-start", "outer", "y") + 100,
       "the flyout is moving when the wheel lands on the list: the flyout keeps the notch (%s -> %s), the list stays at 0"
       % (g(d, "l-start", "outer", "y"), g(d, "l-after", "outer", "y")))
    ok(g(d, "l-at-rest-list-takes-it", "inner", "y") > 30 and g(d, "l-at-rest-list-takes-it", "outer", "y") == g(d, "l-after", "outer", "y") and g(d, "l-at-rest-list-takes-it", "inner", "latch") is False,
       "once the flyout is at rest the list takes the wheel again")

# ---------------------------------------------------------------- 5. the touchpad
d = R("touch")
if d:
    o0 = g(d, "tp-start", "outer", "y")
    ok(g(d, "tp-list-scrolled", "inner", "y") > 80 and g(d, "tp-list-scrolled", "outer", "y") == o0,
       "two fingers over the list (150 px of scroll): the list moves %s px, the flyout none" % g(d, "tp-list-scrolled", "inner", "y"))
    end = g(d, "tp-end-goes-on", "inner", "ch") - g(d, "tp-end-goes-on", "inner", "h")
    ok(near(g(d, "tp-end-goes-on", "inner", "y"), end) and g(d, "tp-end-goes-on", "outer", "y") > o0 + 40,
       "40 px before the list's end, a 200 px scroll: the list ends and the rest goes on into the flyout (%s -> %s)" % (o0, g(d, "tp-end-goes-on", "outer", "y")))
    ok(g(d, "tp-back-up", "inner", "y") < end - 40 and g(d, "tp-back-up", "outer", "y") == g(d, "tp-end-goes-on", "outer", "y"),
       "two fingers back up: the list's again (%s -> %s), the flyout stays" % (end, g(d, "tp-back-up", "inner", "y")))
    ok(g(d, "tp-slid-under", "outer", "y") > g(d, "tp-above-list", "outer", "y") + 150 and g(d, "tp-slid-under", "inner", "y") == 0,
       "a 300 px scroll that starts 40 px above the list: the list slides under the fingers and the flyout still gets all of it (%s -> %s, list at %s)"
       % (g(d, "tp-above-list", "outer", "y"), g(d, "tp-slid-under", "outer", "y"), g(d, "tp-slid-under", "inner", "y")))

# ---------------------------------------------------------------- 6. keys, clicks, a list that gets shorter
d = R("keys")
if d:
    ok(g(d, "k-5-down", "inner", "y") == 240 and g(d, "k-5-down", "outer", "y") == g(d, "k-start", "outer", "y"),
       "Down five times with the list in view: the list scrolls (to %s), the flyout waits" % g(d, "k-5-down", "inner", "y"))
    ok(g(d, "k-45-down", "inner", "below") == 0 and g(d, "k-45-down", "outer", "y") > g(d, "k-start", "outer", "y") + 100,
       "keep going: the list reaches its end and the same key carries on down the flyout (%s -> %s)" % (g(d, "k-start", "outer", "y"), g(d, "k-45-down", "outer", "y")))
    ok(g(d, "k-17-up", "inner", "y") < g(d, "k-45-down", "inner", "y") - 200 and g(d, "k-17-up", "outer", "y") < g(d, "k-45-down", "outer", "y"),
       "Up: back along the flyout, then back up through the list (list %s -> %s)" % (g(d, "k-45-down", "inner", "y"), g(d, "k-17-up", "inner", "y")))
    ok(g(d, "k-home", "outer", "y") == 0, "Home is the flyout's")
for n, h in PAGES:
    d = R("pages-%d-%d" % (n, h))
    if not d: continue
    err = res["pages-%d-%d" % (n, h)][1]
    P = lambda step, key: (d.get(step) or {}).get(key)
    where = "%d notifications, %d px flyout (list box %s px)" % (n, h, P("pgdn", "boxH"))
    ok(err == "" and all(s in d for s in ("pgdn", "pgup", "down", "up")) and P("pgdn", "total") == n, "the paging run loads clean and every reading came back: %s %s" % (where, err))
    ok(P("pgdn", "missed") == 0 and P("pgup", "missed") == 0,
       "Page Down from the top and Page Up from the end each show EVERY notification: %s missed going down (%s presses, %s of them inside the list), %s going up; %s"
       % (P("pgdn", "missed"), P("pgdn", "presses"), P("pgdn", "listMoves"), P("pgup", "missed"), where))
    ok(P("pgdn", "outerAtEnd") is True and P("pgdn", "listAtEnd") is True and P("pgup", "outerAtTop") is True and P("pgup", "listAtTop") is True,
       "and the list does not trap them: Page Down ends at the flyout's end, Page Up back at its top; %s" % where)
    ok(P("down", "missed") == 0 and P("up", "missed") == 0 and P("down", "outerAtEnd") is True and P("up", "outerAtTop") is True,
       "the arrow keys, pressed for real, also show every notification both ways and reach both ends; %s" % where)
d = R("taps")
if d:
    c = d.get("_clicks", [])
    ok(len(c) == 3 and not any("NOT FOUND" in x for x in c), "three real clicks landed on things inside the list (%s)" % c)
    ok(g(d, "t-one-dismissed", "n") == 23, "a click on a card's x dismisses that card (24 -> %s): the list still takes clicks" % g(d, "t-one-dismissed", "n"))
    ok(g(d, "t-clear-armed", "n") == 23 and g(d, "t-group-cleared", "n") < 23,
       "a group's Clear asks once more (still %s after one click) and clears on the second (%s left)" % (g(d, "t-clear-armed", "n"), g(d, "t-group-cleared", "n")))
    ok(g(d, "t-at-end", "inner", "below") == 0 and g(d, "t-shorter-while-at-end", "n") == 9 and g(d, "t-shorter-while-at-end", "inner", "below") == 0
       and near(g(d, "t-shorter-while-at-end", "inner", "y"), g(d, "t-shorter-while-at-end", "inner", "ch") - g(d, "t-shorter-while-at-end", "inner", "h")),
       "the list drops to 9 while scrolled to its end: it is still showing its last cards, not empty space (at %s of %s)"
       % (g(d, "t-shorter-while-at-end", "inner", "y"), g(d, "t-shorter-while-at-end", "inner", "ch")))

print("\ntest_p1t11_flyout_notif_scroll: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
