import ".."
import QtQuick

// WHAT THE WINDOW KEEPS OF ITS OWN READINGS (T-0246), so a card can show how a reading went and not only what it is.
// Every live answer adds one moment: its time, and the value of everything it held. Nothing is made up between two
// answers: a reading that was missing is a gap, and while no answer arrives time goes on and the line stays behind, so a
// graph that has stopped looks stopped. The last three minutes are kept, in memory, while the window is open.
// The names of its properties are the ones System Monitor's graph reads (sysmon/SmChart.qml), so both apps draw with the
// one graph: it is handed this object as its `win`.
QtObject {
    id: kept
    property int pollMs: 2000                     // how often the window asks
    readonly property int rangeSecs: 180
    property var hist: ({ t: [] })                // key -> values, side by side with `t` (ms); changed in place, histRev tells
    property int histRev: 0
    property double histNow: 0
    readonly property real gapMs: Math.max(8000, kept.pollMs * 3.2)
    readonly property bool paused: false
    readonly property real pvHover: -1
    readonly property double seedUntil: 0
    readonly property color cTeal: Theme.mxBleed ? Theme.swaW : FaceKit.instAcc
    readonly property color cIce: Theme.mxBleed ? Theme.swaT2 : Theme.swaIcePrime
    readonly property color cWarmGlow: Theme.swaWeaveGlow
    readonly property color cHot: Theme.swaDangerMi

    function hasNum(v) { return v !== null && v !== undefined && v !== "" && !isNaN(Number(v)); }
    function clockText(ms) { return Qt.formatTime(new Date(ms), "hh:mm:ss"); }
    function agoText(secs) {
        return secs >= 60 ? qsTr("%1 min").arg((secs / 60).toFixed(secs % 60 ? 1 : 0)) : qsTr("%1 s").arg(secs);
    }
    // one answer: { key: value }. A key seen for the first time begins with gaps, a key that is not in this answer gets one.
    function add(map) {
        var h = kept.hist, now = Date.now(), n = h.t.length, k, a;
        h.t.push(now);
        for (k in map) {
            if (!h[k]) {
                a = [];
                for (var i = 0; i < n; i++)
                    a.push(null);
                h[k] = a;
            }
        }
        for (k in h)
            if (k !== "t")
                h[k].push(kept.hasNum(map[k]) ? Number(map[k]) : null);
        var old = 0;
        while (old < h.t.length - 1 && h.t[old + 1] < now - kept.rangeSecs * 1000)
            old++;
        if (old > 0)
            for (k in h)
                h[k].splice(0, old);
        kept.histNow = now;
        kept.histRev++;
    }
    // no answer this time: time goes on, the lines do not
    function pass() {
        kept.histNow = Date.now();
        kept.histRev++;
    }
    // the top of a graph whose thing has a most of its own: that most, and more where a reading went over it
    function topOf(key, most) {
        var r = kept.histRev, s = most > 0 ? kept.spanOf(key) : null;
        return s && s.hi > most ? s.hi * 1.04 : most;
    }
    // the lowest, highest and mean of a reading over what is kept, or null when it was never read
    function spanOf(key) {
        var a = kept.hist[key], lo = Infinity, hi = -Infinity, sum = 0, n = 0;
        for (var i = 0; a && i < a.length; i++)
            if (a[i] !== null) {
                lo = Math.min(lo, a[i]);
                hi = Math.max(hi, a[i]);
                sum += a[i];
                n++;
            }
        return n ? ({ lo: lo, hi: hi, avg: sum / n, n: n }) : null;
    }
}
