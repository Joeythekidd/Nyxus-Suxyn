// copied unchanged from the round-1 verifier (verify1-work/scenes) to re-run its scrolled-page case
// V1AuditPage - VERIFIER L1 HARNESS ONLY. Loads SetHomeLive (PV_VIEW = home|display|network) and runs
// LayoutAudit.page() on it unscrolled and then with its content column moved up by several offsets (what a
// scrolled page looks like to the audit: rows cut by the clipping viewport). PV_KBSEC = the offset the
// picture is left at (default 0).
import QtQuick
import QtQuick.Layouts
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
    function run(tag) {
        var r = LayoutAudit.page(ld.item);
        console.log("V1PAGE " + tag + " rows " + r.rows + " leaves " + r.leaves + " faults " + r.faults.length + " pending " + r.pending.length);
        for (var i = 0; i < r.faults.length; i++) console.log("V1PAGE-F " + tag + " " + r.faults[i]);
        if (r.faults.length) {
            var vp = host.col.parent, vq = vp.mapToItem(ld.item, 0, 0);
            console.log("V1PAGE-D " + tag + " viewport " + Math.round(vq.x) + "," + Math.round(vq.y) + " " + Math.round(vp.width) + "x" + Math.round(vp.height));
            var D = LayoutAudit.collect(ld.item);
            for (var j = 0; j < D.rows.length; j++) {
                var R = D.rows[j];
                for (var f = 0; f < r.faults.length; f++) if (r.faults[f].indexOf(R.title + ":") === 0)
                    console.log("V1PAGE-D " + tag + " row '" + R.title + "' card " + Math.round(R.card.x) + "," + Math.round(R.card.y) + " " + Math.round(R.card.w) + "x" + Math.round(R.card.h)
                                + " vis " + (R.vis ? Math.round(R.vis.y) + "+" + Math.round(R.vis.h) : "none"));
            }
        }
        for (var j = 0; j < r.pending.length; j++) console.log("V1PAGE-P " + tag + " " + r.pending[j]);
    }
    property var col: null
    property real y0: 0
    property int step: 0
    readonly property var offsets: [0, 37, 90, 151, 222, 300, 377, 460]
    Timer { id: t; interval: 700; running: false; repeat: true; onTriggered: {
        if (host.step >= host.offsets.length) {
            t.stop();
            var fin = parseInt(Quickshell.env("PV_KBSEC") || "0");
            host.col.y = host.y0 - fin;
            console.log("V1PAGE picture left at offset " + fin + " (column y " + host.col.y + ", height " + host.col.height + ")");
            return;
        }
        var off = host.offsets[host.step];
        host.col.y = host.y0 - off;
        host.step++;
        Qt.callLater(function () { host.run("off" + off); });
    } }
    Timer { interval: 4000; running: true; onTriggered: {
        host.col = host.findCol(ld.item, 0);
        if (!host.col) { console.log("V1PAGE no column found"); return; }
        host.y0 = host.col.y;
        console.log("V1PAGE column y " + host.y0 + " height " + host.col.height + " viewport " + host.col.parent.height);
        t.start();
    } }
}
