// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2AuditSweep - VERIFIER L1 ROUND 2 HARNESS ONLY. SetHomeLive (PV_VIEW = home|display|network): moves the page's
// content column through EVERY offset 0..(column height) in 1 px steps (what scrolling does to the audit: rows cut
// by the clipping viewport at every position) and runs LayoutAudit.page() at each. Prints a summary and every
// offset that has a fault.
import QtQuick
import Quickshell
import "LayoutAudit.js" as LayoutAudit
Item {
    id: host
    width: 1600; height: 1034
    Loader { id: ld; source: Qt.resolvedUrl("SetHomeLive.qml") }
    function findCol(it, d) {
        if (!it || d > 40) return null;
        if (it.clip === true && it.children.length > 0) {
            for (var j = 0; j < it.children.length; j++) { var c = it.children[j]; if (c.spacing !== undefined && c.children.length > 0 && c.width === 680) return c; }
        }
        var k = it.children; for (var i = 0; i < k.length; i++) { var r = findCol(k[i], d + 1); if (r) return r; }
        return null;
    }
    Timer { interval: 4000; running: true; onTriggered: {
        var col = host.findCol(ld.item, 0);
        if (!col) { console.log("V2SWEEP no column found"); return; }
        var y0 = col.y, H = Math.ceil(col.height), nf = 0, bad = 0, first = "", maxRows = 0, minRows = 999, t0 = Date.now();
        console.log("V2SWEEP column y " + y0 + " height " + H + " viewport " + col.parent.height);
        for (var off = 0; off <= H; off++) {
            col.y = y0 - off;
            var r = LayoutAudit.page(ld.item);
            maxRows = Math.max(maxRows, r.rows); minRows = Math.min(minRows, r.rows);
            if (r.faults.length) { bad++; nf += r.faults.length;
                if (bad <= 40) for (var i = 0; i < r.faults.length; i++) console.log("V2SWEEP-F off" + off + " " + r.faults[i]); }
        }
        col.y = y0;
        console.log("V2SWEEP done offsets 0.." + H + " (" + (H + 1) + " positions) offsets-with-faults " + bad + " faults " + nf + " rows " + minRows + ".." + maxRows + " ms " + (Date.now() - t0));
    } }
}
