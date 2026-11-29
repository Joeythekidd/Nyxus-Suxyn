// UnflaggedTest - HARNESS ONLY (popups-safety item 4). The widget column's OWN menu entries
// (WidgetColumn.menuFor, on MockWidgetHost) in the REAL MenuCard: "Clear %1 done" and "Reset order"
// now carry danger:true and ask; the safe rows of the same menu still act on one press.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "popups-safety: widget menu rows 'Clear %1 done' / 'Reset order' ask (real MenuCard)"
    sceneW: 900; sceneH: 1000
    property int fails: 0
    readonly property int dbl: Math.max(400, Qt.styleHints.mouseDoubleClickInterval)
    function say(ok, what) { if (!ok) kit.fails++; console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    MockWidgetHost {
        id: mock
        noteItems: [ { idx: 0, text: "buy milk", done: true, task: true, pin: false, due: "", dueHot: false } ]
        noteDoneCount: 1; noteOpenCount: 0
        orderCustom: true
        order: ["clock", "sticky", "vitals", "calendar", "weather", "nowplaying"]
    }
    WidgetColumn { id: wcol; x: 560; y: 0; height: 1000; host: mock; slugs: mock.shownSlugs; order: mock.order }
    MenuCard { id: card; x: 40; y: 40; hostX: 40; hostY: 40; boundsW: 900; boundsFloor: 1000
        title: "Sticky"
        onPicked: function (e) { if (e.action) e.action(); } }
    TestCase { id: tc; name: "u"; when: false }
    function idx(label) { for (var i = 0; i < card.rows.length; i++) if (card.rows[i].label === label) return i; return -1; }
    function rowPt(i) { var r = card.rowItem(i); return r.mapToItem(kit, r.width * 0.4, r.height / 2); }
    Timer { interval: 1500; running: true; onTriggered: {
        try {
        card.entries = wcol.menuFor("sticky"); tc.wait(100);
        console.log("PV-TEST INFO rows: " + card.rows.map(function (r) { return r.separator ? "|" : r.label + (r.danger ? "(danger)" : ""); }).join(" / "));
        var pairs = [["Clear 1 done", "noteClearDone"], ["Reset order", "resetOrder"]];
        for (var k = 0; k < pairs.length; k++) {
            var L = pairs[k][0], i = kit.idx(L);
            kit.say(i >= 0 && card.rows[i].danger === true, L + ": the entry carries danger: true");
            var P = kit.rowPt(i), before = mock.acts;
            tc.mouseClick(kit, P.x, P.y); tc.wait(30);
            kit.say(mock.acts === before && card.armedIndex === i, L + ": click 1 only arms");
            tc.mouseClick(kit, P.x, P.y); tc.wait(30);
            kit.say(mock.acts === before, L + ": click 2 inside the double-click interval refused");
            tc.wait(kit.dbl + 120); tc.mouseClick(kit, P.x, P.y); tc.wait(30);
            kit.say(mock.acts === before + 1, L + ": a separate later click acts (PV-ACT " + pairs[k][1] + ")");
            card.entries = wcol.menuFor("sticky"); tc.wait(60);
        }
        var H = kit.idx("Hide this widget"), PH = kit.rowPt(H), b2 = mock.acts;
        tc.mouseClick(kit, PH.x, PH.y); tc.wait(30);
        kit.say(mock.acts === b2 + 1, "Hide this widget (not dangerous) acts on one click");
        } catch (ex) { kit.say(false, "exception " + ex + " @" + ex.lineNumber); }
        console.log("PV-TEST SUMMARY fails=" + kit.fails);
        console.log("PV-TEST END");
    } }
}
