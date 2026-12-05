pragma Singleton
// Nyxus Suxyn — global pointer sample for the optional trail.
//
// One long-lived `hyprctl` loop, parsed in-process. Not a Process per
// frame (hyprlock lesson). Runs only while Prefs.pointerTrailEnabled — or,
// Phase 10, while "Find the pointer by shaking it" is on (Settings › Mouse
// pointer): then it also watches for a shake and says so (`shaken`), and
// HyprApply makes the pointer big for a moment. It only READS where the
// pointer is; nothing intercepts input.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: cur

    property real cx: 0
    property real cy: 0
    property var pts: []
    readonly property bool shakeOn: SettingsStore.boolValue("cursor_shake_find", false)
    signal shaken()
    // the last ~0.8 s of horizontal travel, for the shake test
    property var _sx: []
    property double _lastShake: 0

    Process {
        running: Prefs.pointerTrailEnabled || cur.shakeOn
        // Plain `cursorpos` is one line (`789, 904`). `-j` pretty-prints
        // across several lines, and SplitParser never reconstructs the
        // object — the Overlay mapped, pts stayed empty, the owner saw
        // nothing. Measured 2026-08-20 on wayland-1.
        command: ["setpriv", "--pdeathsig", "TERM", "sh", "-c",
                  "while :; do hyprctl cursorpos 2>/dev/null; sleep " + (Prefs.pointerTrailEnabled ? "0.016" : "0.033") + "; done"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => cur._eat(line)
        }
        onRunningChanged: if (!running) cur.pts = []
    }

    // A shake = the pointer going left-right-left-right fast: at least 4 reversals of direction, each leg
    // 30 px or more, 700 px of travel, all inside 0.8 s. A normal flick across the screen has no reversals;
    // a scribble in a drawing app that is slow does not reach the travel. Re-arms 0.4 s after a hit.
    function _shake(x, now) {
        var a = cur._sx.filter(function (s) { return now - s.t < 800; });
        a.push({ x: x, t: now });
        cur._sx = a.slice(-48);
        var legs = [], dir = 0, start = a[0].x, travel = 0;
        for (var i = 1; i < a.length; i++) {
            var dx = a[i].x - a[i - 1].x;
            travel += Math.abs(dx);
            if (Math.abs(dx) < 2) continue;
            var d = dx > 0 ? 1 : -1;
            if (dir !== 0 && d !== dir) { legs.push(Math.abs(a[i - 1].x - start)); start = a[i - 1].x; }
            dir = d;
        }
        var big = legs.filter(function (l) { return l >= 30; }).length;
        if (big >= 4 && travel >= 700 && now - cur._lastShake > 400) {
            cur._lastShake = now;
            cur._sx = [];
            cur.shaken();
        }
    }
    function _eat(line) {
        var s = String(line).trim();
        if (s.length < 1)
            return;
        var x, y;
        if (s.charAt(0) === "{") {
            try {
                var o = JSON.parse(s);
                x = o.x;
                y = o.y;
            } catch (e) {
                return;
            }
        } else {
            var p = s.split(",");
            if (p.length < 2)
                return;
            x = parseFloat(p[0]);
            y = parseFloat(p[1]);
        }
        if (isNaN(x) || isNaN(y))
            return;
        cur.cx = x;
        cur.cy = y;
        var now = Date.now();
        if (cur.shakeOn) cur._shake(x, now);
        var next = [];
        for (var i = 0; i < cur.pts.length; i++)
            if (now - cur.pts[i].t < 1400)
                next.push(cur.pts[i]);
        var last = next.length ? next[next.length - 1] : null;
        if (!last || Math.abs(last.x - x) + Math.abs(last.y - y) > 0.6)
            next.push({ x: x, y: y, t: now });
        if (next.length > 80)
            next.shift();
        cur.pts = next;
    }
}
