// BypassTest - HARNESS ONLY (popups-safety item 3). The destructive paths OUTSIDE a menu that the rule
// calls dangerous, each through the REAL component:
//   * Clipboard.qml  - the Delete key (cliphist delete): onListKey(key, isAutoRepeat), as its Keys handler
//                      calls it (the window is a separate toplevel, so keys are delivered by call);
//   * ReminderFace   - the x (real pointer clicks) and the Delete key (real key events);
//   * WidgetColumn   - the Sticky's "Clear %1 done" link and a line's x (real pointer), on MockWidgetHost.
// Nothing real runs: Clipboard's command goes to the fence's log-only `nyxus-clipboard` stand-in,
// the widget host is the mock (PV-ACT lines), the reminder's `removed` sets kit.got.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "popups-safety: bypass paths (Clipboard Delete key, reminder x / Delete, Sticky clear + line x)"
    sceneW: 900; sceneH: 1000
    property string got: ""
    property int fails: 0
    readonly property int dbl: Math.max(400, Qt.styleHints.mouseDoubleClickInterval)
    function say(ok, what) { if (!ok) kit.fails++; console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function info(what) { console.log("PV-TEST INFO " + what); }
    function pause() { tc.wait(kit.dbl + 120); }
    function find(root, test) { var hit = []; (function w(o) { if (!o) return; if (test(o)) hit.push(o); var c = o.children || []; for (var i = 0; i < c.length; i++) w(c[i]); })(root); return hit; }
    function center(it) { return it.mapToItem(kit, it.width / 2, it.height / 2); }

    ReminderFace {
        id: face; x: 20; y: 20; width: 360
        when: "09:30"; caption: "Dentist"
        onRemoved: kit.got = "REMOVED"
        onToggled: kit.got = "TOGGLED"
    }
    MockWidgetHost {
        id: mock
        noteItems: [ { idx: 0, text: "buy milk", done: true, task: true, pin: false, due: "", dueHot: false },
                     { idx: 1, text: "call the garage", done: false, task: true, pin: false, due: "", dueHot: false } ]
        noteDoneCount: 1; noteOpenCount: 1
        order: ["sticky", "clock", "vitals", "calendar", "weather", "nowplaying"]
    }
    WidgetColumn { id: wcol; x: 450; y: 0; height: 1000; host: mock; slugs: mock.shownSlugs; order: mock.order }
    Loader { id: clip; active: true; source: Qt.resolvedUrl("Clipboard.qml") }
    TestCase { id: tc; name: "b"; when: false }
    property int actsAt: 0
    function actsSince() { return mock.acts - kit.actsAt; }

    Timer { interval: 2500; running: true; onTriggered: {
        try {
        // ── ReminderFace ────────────────────────────────────────────────
        var x = kit.find(face, function (o) { return o.text === "×"; })[0];
        var P = kit.center(x);
        kit.got = ""; tc.mouseMove(kit, P.x, P.y); tc.wait(40); tc.mouseClick(kit, P.x, P.y); tc.wait(40);
        kit.say(kit.got === "" && face.armed, "reminder x: click 1 only arms");
        var cap = kit.find(face, function (o) { return o.text !== undefined && String(o.text).indexOf("Delete this reminder") === 0; });
        kit.say(cap.length === 1, "reminder x: the caption asks 'Delete this reminder? Press again'");
        tc.mouseClick(kit, P.x, P.y); tc.wait(40);
        kit.say(kit.got === "", "reminder x: click 2 inside the double-click interval refused");
        kit.pause(); tc.mouseClick(kit, P.x, P.y); tc.wait(40);
        kit.say(kit.got === "REMOVED", "reminder x: a separate later click deletes (got '" + kit.got + "')");
        kit.got = ""; face.disarm(); tc.mouseDoubleClickSequence(kit, P.x, P.y); tc.wait(60);
        kit.say(kit.got === "" && face.armed, "reminder x: ONE double-click only arms");
        face.disarm(); tc.mouseClick(kit, P.x, P.y); tc.mouseMove(kit, 860, 980); tc.wait(80);
        kit.say(!face.armed, "reminder x: the pointer leaving the reminder disarms");
        tc.mouseMove(kit, P.x, P.y); tc.wait(40); kit.pause(); tc.mouseClick(kit, P.x, P.y); tc.wait(40);
        kit.say(kit.got === "" && face.armed, "reminder x: after leaving, the next click only re-arms");
        face.disarm(); tc.mouseMove(kit, 860, 980); tc.wait(40);
        // the Delete key: real key events to the focused face
        face.forceActiveFocus(); tc.wait(40); kit.got = "";
        tc.keyClick(Qt.Key_Delete); tc.wait(30);
        kit.say(kit.got === "" && face.armed, "reminder Delete key: first press only arms");
        tc.keyClick(Qt.Key_Delete); tc.wait(30);
        kit.say(kit.got === "", "reminder Delete key: Delete Delete at once refused");
        face.removePress(true); kit.say(kit.got === "", "reminder Delete key: an auto-repeated Delete refused");
        kit.pause(); tc.keyClick(Qt.Key_Delete); tc.wait(30);
        kit.say(kit.got === "REMOVED", "reminder Delete key: a separate later Delete deletes (got '" + kit.got + "')");
        face.disarm(); kit.got = ""; tc.keyClick(Qt.Key_Delete); tc.wait(4300);
        kit.say(!face.armed, "reminder: 4 s timeout disarms"); tc.keyClick(Qt.Key_Delete); tc.wait(30);
        kit.say(kit.got === "" && face.armed, "reminder: Delete after the timeout only re-arms");
        face.disarm();

        // ── WidgetColumn Sticky ─────────────────────────────────────────
        var link = kit.find(wcol, function (o) { return o.text !== undefined && String(o.text).indexOf("Clear 1 done") === 0 && o.visible; })[0];
        kit.say(!!link, "sticky: the 'Clear 1 done' link is on screen");
        var LP = kit.center(link);
        kit.actsAt = mock.acts; tc.mouseMove(kit, LP.x, LP.y); tc.wait(40); tc.mouseClick(kit, LP.x, LP.y); tc.wait(40);
        kit.say(kit.actsSince() === 0 && wcol.stickyArmed === "clear", "sticky clear: click 1 only arms");
        kit.say(String(link.text) === "Clear 1 done? Press again", "sticky clear: the link asks (" + link.text + ")");
        tc.mouseClick(kit, LP.x, LP.y); tc.wait(40);
        kit.say(kit.actsSince() === 0, "sticky clear: click 2 inside the interval refused");
        kit.pause(); tc.mouseClick(kit, LP.x, LP.y); tc.wait(40);
        kit.say(kit.actsSince() === 1 && wcol.stickyArmed === "", "sticky clear: a separate later click clears (acts " + kit.actsSince() + ")");
        kit.actsAt = mock.acts; tc.mouseDoubleClickSequence(kit, LP.x, LP.y); tc.wait(60);
        kit.say(kit.actsSince() === 0, "sticky clear: ONE double-click never clears");
        tc.mouseMove(kit, LP.x, LP.y + 300); tc.wait(60);
        kit.say(wcol.stickyArmed === "", "sticky clear: the pointer leaving the link disarms");
        // a line's x (appears while the pointer is on the line)
        var line = kit.find(wcol, function (o) { return o.text === "call the garage"; })[0];
        var LN = kit.center(line); tc.mouseMove(kit, LN.x, LN.y); tc.wait(80);
        var xs = kit.find(wcol, function (o) { return o.name === "x" && o.glyph !== undefined && o.visible && o.width === 24; });
        kit.info("visible line x keys: " + xs.length);
        var X = null;
        for (var q = 0; q < xs.length; q++) { var c = kit.center(xs[q]); if (Math.abs(c.y - LN.y) < 24) X = c; }
        kit.say(X !== null, "sticky line: the x shows on the hovered line");
        kit.actsAt = mock.acts; tc.mouseMove(kit, X.x, X.y); tc.wait(40); tc.mouseClick(kit, X.x, X.y); tc.wait(40);
        kit.say(kit.actsSince() === 0 && wcol.stickyArmed.indexOf("rm:1:") === 0, "sticky line x: click 1 only arms (" + wcol.stickyArmed + ")");
        var ask = kit.find(wcol, function (o) { return o.text === "Delete this line? Press x again"; });
        kit.say(ask.length === 1, "sticky line x: the line asks 'Delete this line? Press x again'");
        tc.mouseClick(kit, X.x, X.y); tc.wait(40);
        kit.say(kit.actsSince() === 0, "sticky line x: click 2 inside the interval refused");
        kit.pause(); tc.mouseClick(kit, X.x, X.y); tc.wait(40);
        kit.say(kit.actsSince() === 1, "sticky line x: a separate later click removes (acts " + kit.actsSince() + ")");
        kit.actsAt = mock.acts; tc.mouseClick(kit, X.x, X.y); tc.wait(40); tc.mouseMove(kit, X.x, X.y + 200); tc.wait(80);
        kit.say(wcol.stickyArmed === "" && kit.actsSince() === 0, "sticky line x: the pointer leaving the line disarms");
        var LN2 = kit.center(kit.find(wcol, function (o) { return o.text === "buy milk"; })[0]);
        tc.mouseMove(kit, LN2.x, LN2.y); tc.wait(60);
        wcol.stickyArmed = "rm:1:call the garage"; wcol.stickyAt = Date.now() - 2000;  // armed on the OTHER line
        var X2 = null; xs = kit.find(wcol, function (o) { return o.name === "x" && o.glyph !== undefined && o.visible && o.width === 24; });
        for (q = 0; q < xs.length; q++) { var c2 = kit.center(xs[q]); if (Math.abs(c2.y - LN2.y) < 24) X2 = c2; }
        kit.actsAt = mock.acts; tc.mouseMove(kit, X2.x, X2.y); tc.wait(40); tc.mouseClick(kit, X2.x, X2.y); tc.wait(40);
        kit.say(kit.actsSince() === 0 && wcol.stickyArmed.indexOf("rm:0:") === 0, "sticky line x: a line armed elsewhere is not inherited (this click only arms its own line)");
        wcol.stickyDisarm();

        // ── Clipboard Delete key ────────────────────────────────────────
        var cw = clip.item;
        kit.say(!!cw, "clipboard window loaded");
        cw.entries = [ { id: "11", text: "hello", kind: "text", pinned: false }, { id: "12", text: "world", kind: "text", pinned: false } ];
        cw.cur = 0; tc.wait(30);
        var st0 = cw.status;
        cw.onListKey(Qt.Key_Delete, false);
        kit.say(cw.delArmed === "11" && cw.status.indexOf("Delete this entry for good?") === 0, "clipboard Delete: first press only arms; status asks (" + cw.status + ")");
        cw.onListKey(Qt.Key_Delete, false);
        kit.say(cw.delArmed === "11" && cw.status.indexOf("Entry deleted") < 0, "clipboard Delete: Delete Delete at once refused");
        cw.onListKey(Qt.Key_Delete, true);
        kit.say(cw.status.indexOf("Entry deleted") < 0, "clipboard Delete: a held (auto-repeat) Delete refused");
        kit.pause(); cw.onListKey(Qt.Key_Delete, false);
        kit.say(cw.delArmed === "" && cw.status === "Entry deleted.", "clipboard Delete: a separate later Delete deletes (status '" + cw.status + "')");
        // the delete refreshes the list (the stand-in returns nothing): put the two entries back
        tc.wait(400); cw.entries = [ { id: "11", text: "hello", kind: "text", pinned: false }, { id: "12", text: "world", kind: "text", pinned: false } ];
        cw.cur = 0; tc.wait(30);
        cw.status = st0; cw.onListKey(Qt.Key_Delete, false); cw.onListKey(Qt.Key_Down, false);
        kit.say(cw.delArmed === "" && cw.status === st0, "clipboard Delete: moving to another entry disarms and puts the status back");
        kit.pause(); cw.onListKey(Qt.Key_Delete, false);
        kit.say(cw.delArmed === "12" && cw.status.indexOf("Entry deleted") < 0, "clipboard Delete: on the new entry it only arms (no inherited arm)");
        tc.wait(4300); kit.say(cw.delArmed === "", "clipboard Delete: 4 s timeout disarms");
        } catch (ex) { kit.say(false, "exception " + ex + " @" + ex.lineNumber); }
        console.log("PV-TEST SUMMARY fails=" + kit.fails);
        console.log("PV-TEST END");
    } }
}
