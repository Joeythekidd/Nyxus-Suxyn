// PowerLive - HARNESS ONLY (popups-safety item 6): pictures of the power menu, the branch's file (new-) or live
// 72890fa's (old-), each as the mechanical Item copy (tools/pm2item.py), on the owner's starfield backdrop
// (shell/wall.png = suxyn-magma-world.png), full screen above the bar like the real surface.
// PV_VIEW = <new|old>-<rest|armed>-<hib0|hib1>: armed = Shut down pressed once (keyboard highlight on it).
// Hibernate availability comes from the menu's own probe answered by the fence's stand-in. Harness limit:
// Prefs.swirlEnabled is false here, so the living paint in the risen seam is not drawn (both halves alike).
import QtQuick
import Quickshell
PreviewKit {
    id: kit
    readonly property string view: Quickshell.env("PV_VIEW") || "new-rest-hib1"
    readonly property bool old: kit.view.indexOf("old-") === 0
    name: (kit.old ? "LIVE 72890fa" : "BRANCH") + " PowerMenu.qml (Item copy) · " + kit.view
    sceneW: 1600; sceneH: 1000
    Loader { id: ld; source: kit.old ? "PowerMenuOldItem.qml" : "PowerMenuItem.qml" }
    // armed late (the grab is at PV_WAIT, 9 s): the question times out 4 s after the press
    Timer { interval: 7000; running: kit.view.indexOf("-armed") > 0; onTriggered: {
        var pm = ld.item;
        if (kit.old) { pm.kb = 5; pm.pending = 5; }
        else { pm.kbId = "shutdown"; pm.run("shutdown"); }
        console.log("PV: armed " + (kit.old ? pm.pending : pm.pendingId));
    } }
}
