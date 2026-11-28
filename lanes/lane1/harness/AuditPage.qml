// AuditPage - HARNESS ONLY (lane 1). Loads a page scene (PV_PAGE, default SetHomeLive; PV_VIEW passes
// through to it) and runs the NEW drawn-geometry check over the whole page (LayoutAudit.page), so false
// alarms on good pages show up before anyone trusts it. Prints PV-PAGE-AUDIT and every fault.
import QtQuick
import Quickshell
import "LayoutAudit.js" as LayoutAudit
Item {
    id: host
    width: ld.item ? ld.item.width : 1600; height: ld.item ? ld.item.height : 1034
    Loader { id: ld; source: Qt.resolvedUrl((Quickshell.env("PV_PAGE") || "SetHomeLive") + ".qml") }
    Timer { interval: 5000; running: true; onTriggered: {
        var r = LayoutAudit.page(ld.item);
        console.log("PV-PAGE-AUDIT rows " + r.rows + " leaves " + r.leaves + " faults " + r.faults.length + " pending " + r.pending.length);
        for (var i = 0; i < r.faults.length; i++) console.log("PV-FAULT " + r.faults[i]);
        for (var j = 0; j < r.pending.length; j++) console.log("PV-PENDING " + r.pending[j]);
    } }
}
