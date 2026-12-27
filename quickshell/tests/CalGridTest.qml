// CalGridTest - harness only. CalTimeGrid on its own (no helper, no window): drags, resizes and creates by pointer.
import QtQuick
import QtTest
import Quickshell
FloatingWindow {
    id: kit
    visible: true
    implicitWidth: 900; implicitHeight: 600
    color: "#101018"
    Item {
        id: host
        x: 20; y: 20; width: 840; height: 520
        CalTimeGrid {
            id: g
            anchors.fill: parent
            days: [{ y: 2026, m: 10, d: 23, iso: "2026-11-23", dow: 1 }, { y: 2026, m: 10, d: 24, iso: "2026-11-24", dow: 2 },
                   { y: 2026, m: 10, d: 25, iso: "2026-11-25", dow: 3 }]
            todayIso: "2026-11-24"
            hourH: 48
            openHour: 8
            clock: new Date(2026, 10, 24, 10, 15)
            events: [{ id: "a", title: "Alpha", iso: "2026-11-23", start: "09:00", endTime: "10:00", allDay: false, repeat: "none", calColour: "azure" },
                     { id: "b", title: "Beta", iso: "2026-11-23", start: "09:30", endTime: "10:30", allDay: false, repeat: "none" },
                     { id: "r", title: "Series", iso: "2026-11-24", start: "13:00", endTime: "14:00", allDay: false, repeat: "weekly" },
                     { id: "d", title: "Allday", iso: "2026-11-25", start: "", endTime: "", allDay: true, repeat: "none" }]
            canMove: function (ev) { return ev.repeat === "none"; }
            onEventMoved: function (ev, iso, s) { kit.log("moved " + ev.title + " -> " + iso + " " + s); }
            onEventResized: function (ev, e) { kit.log("resized " + ev.title + " end " + e); }
            onCreateRequested: function (iso, s, e) { kit.log("create " + iso + " " + s + "-" + e); }
            onEventTapped: function (ev) { kit.log("tapped " + ev.title); }
            onDayTapped: function (iso) { kit.log("day " + iso); }
        }
    }
    Rectangle { id: dbl; x: 700; y: 540; width: 60; height: 40; color: "#445"
        TapHandler { onTapped: kit.log("dbl-ref tapped"); onDoubleTapped: kit.log("dbl-ref DOUBLE") } }
    Item { TestCase { id: tc; name: "grid"; when: false } }
    property var lines: []
    function log(s) { lines.push(s); console.log("PV-T " + s); }
    function walk(it, pred, out) { if (!it) return out; if (pred(it)) out.push(it); var ch = it.children || []; for (var i = 0; i < ch.length; i++) walk(ch[i], pred, out); return out; }
    function block(t) { return walk(g, function (o) { return o.ev !== undefined && o.ev.title === t && o.bx !== undefined; }, [])[0]; }
    function col(iso) { return walk(g, function (o) { return o.modelData && o.modelData.iso === iso && o.today !== undefined && o.width > 40; }, [])[0]; }
    Timer {
        interval: 3000; running: true
        onTriggered: {
            kit.log("colW=" + g.colW + " hourH=" + g.hourH + " scrollY=" + g.scrollY + " viewH=" + g.viewH);
            var a = block("Alpha"), b = block("Beta");
            kit.log("Alpha box " + JSON.stringify(a.bx) + " Beta box " + JSON.stringify(b.bx) + " (side by side: " + (a.bx.x !== b.bx.x) + ")");
            kit.log("Alpha movable=" + a.movable + " Series movable=" + block("Series").movable);
            // tap
            tc.mouseClick(a, a.width / 2, a.height / 2); tc.wait(300);
            // drag down 1 hour
            var p = a.mapToItem(g, a.width / 2, a.height / 2);
            tc.mouseDrag(g, p.x, p.y, 0, 48, Qt.LeftButton, Qt.NoModifier, 30); tc.wait(400);
            kit.log("second vertical attempt");
            a = block("Alpha"); p = a.mapToItem(g, a.width / 2, a.height / 2);
            tc.mouseDrag(g, p.x, p.y, 0, 48, Qt.LeftButton, Qt.NoModifier, 30); tc.wait(400);
            // across columns
            a = block("Alpha");
            var q = a.mapToItem(g, a.width / 2, a.height / 2);
            tc.mouseDrag(g, q.x, q.y, g.colW, 0, Qt.LeftButton, Qt.NoModifier, 30); tc.wait(400);
            // series
            var s = block("Series"); var sp = s.mapToItem(g, s.width / 2, s.height / 2);
            tc.mouseDrag(g, sp.x, sp.y, 0, 48, Qt.LeftButton, Qt.NoModifier, 30); tc.wait(400);
            // resize Beta: grab its bottom edge
            b = block("Beta"); var bp = b.mapToItem(g, b.width / 2, b.height - 3);
            var strips = []; for (var ci = 0; ci < b.children.length; ci++) { var ch = b.children[ci]; if (ch.height === 8) strips.push(ch); }
            kit.log("Beta h=" + b.height + " strips=" + strips.length + (strips.length ? " strip y=" + strips[0].y + " vis=" + strips[0].visible + " enabled=" + strips[0].enabled + " local=" + JSON.stringify(strips[0].mapFromItem(g, bp.x, bp.y)) : ""));
            tc.mouseDrag(g, bp.x, bp.y, 0, 24, Qt.LeftButton, Qt.NoModifier, 30); tc.wait(400);
            // create by dragging empty slots
            var c2 = col("2026-11-25"); var cp = c2.mapToItem(g, c2.width / 2, 15 * g.hourH - g.scrollY);
            kit.log("create press at " + cp.x + "," + cp.y);
            tc.mouseDrag(g, cp.x, cp.y, 0, 72, Qt.LeftButton, Qt.NoModifier, 30); tc.wait(400);
            // double click an empty slot
            tc.mouseClick(g, cp.x, cp.y - 100, Qt.LeftButton, Qt.NoModifier, 0); tc.mouseClick(g, cp.x, cp.y - 100, Qt.LeftButton, Qt.NoModifier, 0); tc.wait(400);
            tc.mouseDoubleClickSequence(dbl, 10, 10, Qt.LeftButton); tc.wait(300);
            kit.log("--- reference rectangle, mouseDoubleClickSequence:");
            tc.mouseClick(dbl, 10, 10, Qt.LeftButton, Qt.NoModifier, 40); tc.mouseClick(dbl, 10, 10, Qt.LeftButton, Qt.NoModifier, 40); tc.wait(300);
            kit.log("--- reference rectangle, two clicks with 40ms delay:");
            console.log("PV-T DONE");
        }
    }
}
