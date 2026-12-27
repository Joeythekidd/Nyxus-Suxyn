// FACE PACE (settings-freeze-1212, 2026-12-12). Makes the faces of many controls that come into sight together a few ms per frame.
// WHY: RoseFace makes its face the first time it can be seen. When a window's content goes in, that is every control at once: the
// calendar's 89 faces were 30 ms in one go, and the bar stood still for them.
// WHAT: the first 5 ms of a burst are made on the spot, so a handful of controls (a menu, a sheet, a row) is never late. What is
// left goes on the next frames, in order, at most 5 ms each. Nothing runs while the queue is empty.
// USE: FacePace.make(face)      // sets face._made
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: fp
    readonly property int share: 5            // ms per frame
    property var _q: []
    property double _start: 0                 // when this burst began
    property double _last: 0                  // when the last face of it was done
    property bool _on: false
    function make(f) {
        const now = Date.now();
        if (now - fp._last > 3) fp._start = now;
        if (!fp._on && now - fp._start < fp.share) { f._made = true; fp._last = Date.now(); return; }
        fp._q.push(f);
        if (!fp._on) fp._on = true;
    }
    function _some() {
        const t0 = Date.now(), q = fp._q;
        let n = 0;
        while (n < q.length && Date.now() - t0 < fp.share) { const f = q[n++]; if (f && f._onScreen && !f._made) f._made = true; }     // gone meanwhile: null. Out of sight again: it asks anew when it comes back
        fp._q = q.slice(n);
        if (fp._q.length === 0) fp._on = false;
    }
    FrameAnimation { running: fp._on; onTriggered: fp._some() }
}
