// FIRST FRAME (settings-freeze-1212, 2026-12-12). Puts a window's content in over its first few frames instead of all in its first.
// WHY: the GUI thread waits for the whole first frame of a window (Qt: an expose is drawn before anything else goes on). An app's
// content is thousands of items, all uploaded and drawn in that one frame, and the bar stood still for 100 ms and more each time
// an app was opened for the first time.
// WHAT: until a window opens for the first time its content is not in any window anyway. Here it waits on a shelf of the same size;
// the window's first frame is its glass and title bar; then one piece of content goes in per frame, in its own order. From then on
// it stays: this runs once per window, and nothing is different afterwards.
// USE, anywhere in the same window but not inside `slot`:  FirstFrame { slot: contentSlot; open: win.open }
// A big piece can be split: one more FirstFrame, last in the content, for a plain Item inside it (CalendarApp, FiPane). It starts when it is
// in the window itself, so after everything before it.
import QtQuick

Item {
    id: ff
    required property Item slot
    property bool open: false
    property bool done: false
    property var kept: []
    visible: false

    property Item shelf: FocusScope {
        width: ff.slot ? ff.slot.width : 0; height: ff.slot ? ff.slot.height : 0
        // what AppWindow's content slot publishes for the parts inside it (they find it by walking `parent`)
        readonly property string appIconName: ff.slot && ff.slot.appIconName !== undefined ? ff.slot.appIconName : ""
        readonly property var markOf: ff.slot && ff.slot.markOf !== undefined ? ff.slot.markOf : ({})
        property int seedSlot: 0
        readonly property string appTitleText: ff.slot && ff.slot.appTitleText !== undefined ? ff.slot.appTitleText : ""
    }

    Component.onCompleted: {
        if (ff.open) { ff.done = true; return; }           // opened straight away: leave it as it is
        var k = [];
        for (var i = 0; i < ff.slot.children.length; i++)
            if (ff.slot.children[i] !== ff) k.push(ff.slot.children[i]);
        for (var j = 0; j < k.length; j++) k[j].parent = ff.shelf;
        ff.kept = k;
        // the shelf stands where the slot stands, as far as MbPool's seeds can tell (place among the siblings, level by level)
        var me = ff.shelf, at = ff.slot;
        while (at && at.parent) {
            var ch = at.parent.children, ix = 0;
            for (var n = 0; n < ch.length; n++) if (ch[n] === at) { ix = n; break; }
            if (at.seedSlot !== undefined) ix = at.seedSlot;         // `at` waits on a shelf itself (a FirstFrame inside a FirstFrame)
            me.seedSlot = ix;
            var up = ghost.createObject(null);
            ff.ghosts.push(up);
            me.parent = up;
            me = up; at = at.parent;
        }
    }
    property var ghosts: []
    Component { id: ghost; Item { property int seedSlot: 0 } }
    function next() {
        if (ff.done) return;
        var k = ff.kept, it, t0 = Date.now();
        do {                                 // one piece that shows per frame; hidden ones (closed sheets) go in with it, 4 ms of them
            it = k.shift();
            if (it) it.parent = ff.slot;
        } while (k.length > 0 && k[0] && !k[0].visible && Date.now() - t0 < 4);
        if (k.length === 0) { ff.done = true; ff.kept = []; }
    }
    Connections {
        target: ff.done ? null : ff.Window.window
        function onFrameSwapped() { if (ff.open) Qt.callLater(ff.next); }
    }
    // no frame arrives (the window is on a workspace out of sight): put everything in anyway
    Timer { interval: 400; running: ff.open && !ff.done && ff.Window.window !== null; onTriggered: { while (!ff.done) ff.next(); } }
}
