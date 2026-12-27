pragma ComponentBehavior: Bound
// ClockDayLine.qml - clock-world-1212: one city's day, drawn on YOUR clock.
//
// The line runs from midnight to midnight of your own day. Its colour is that city's day: dark while the city sleeps,
// rising through its morning, full through its working day, falling through its evening. Every city's line shares
// the one axis, so a column of them is a meeting planner: read down any hour and see who is up. The point is the
// moment in question (now, or the Compare time): full when the city is up at that moment, a hollow ring when it is
// asleep. A short notch marks the city's own midnight (where its date changes).
// `axis: true` is the header above the column: no daylight, just `spans` (the hours everyone is up) lit, and a tick
// every six hours.
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: dl
    property real offsetMin: 0      // the city's clock minus yours, in minutes
    property real at: 0             // the moment in question, as a fraction of YOUR day (0..1)
    property bool axis: false
    property var spans: []          // axis only: [[from, to], ...] as fractions of your day
    property bool dim: false
    readonly property real pad: 5
    implicitHeight: 14

    function xOf(f) { return dl.pad + Math.max(0, Math.min(1, f)) * (dl.width - 2 * dl.pad); }
    // how awake a place is at its local hour h: 0 asleep .. 1 the working day
    function wake(h) {
        h = ((h % 24) + 24) % 24;
        if (h < 5.5 || h >= 23) return 0;
        if (h < 7) return (h - 5.5) / 1.5 * 0.4;
        if (h < 9) return 0.4 + (h - 7) / 2 * 0.6;
        if (h < 17.5) return 1;
        if (h < 19) return 1 - (h - 17.5) / 1.5 * 0.45;
        if (h < 22) return 0.55;
        return 0.55 * (23 - h);
    }
    readonly property bool up: dl.wake(dl.at * 24 + dl.offsetMin / 60) >= 0.4

    Canvas {
        id: cv
        anchors.fill: parent
        property color light: Theme.mbW; onLightChanged: requestPaint()
        property color trk: Theme.mbTrk; onTrkChanged: requestPaint()
        property color low: Theme.meterWine; onLowChanged: requestPaint()          // T-0218: a day rises from wine into copper
        property color high: Theme.meterCopper; onHighChanged: requestPaint()
        property real off: dl.offsetMin; onOffChanged: requestPaint()
        property real at: dl.at; onAtChanged: requestPaint()
        property var spans: dl.spans; onSpansChanged: requestPaint()
        property bool dim: dl.dim; onDimChanged: requestPaint()
        property bool axis: dl.axis; onAxisChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset();
            var w = width, h = height, y = Math.round(h / 2) + 0.5, x0 = dl.pad, x1 = w - dl.pad;
            if (x1 - x0 < 8) return;
            var W = function (a) { return MbPaint.css(cv.light, a * (cv.dim ? 0.5 : 1)); };
            // k = how awake: nothing asleep, wine in the first hour, copper through the working day
            var D = function (k) {
                var a = cv.low, b = cv.high;
                return MbPaint.css(Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1), Math.min(1, k * 2.4) * (cv.dim ? 0.5 : 1));
            };
            g.lineCap = "round";
            g.beginPath(); g.moveTo(x0, y); g.lineTo(x1, y); g.lineWidth = 2; g.strokeStyle = cv.trk; g.stroke();
            if (cv.axis) {
                for (var t = 0; t <= 4; t++) {
                    var tx = Math.round(x0 + t / 4 * (x1 - x0)) + 0.5;
                    g.beginPath(); g.moveTo(tx, y - 5); g.lineTo(tx, y - 2); g.lineWidth = 1; g.strokeStyle = W(0.4); g.stroke();
                }
                for (var i = 0; i < cv.spans.length; i++) {
                    var a = x0 + cv.spans[i][0] * (x1 - x0), b = x0 + cv.spans[i][1] * (x1 - x0);
                    g.beginPath(); g.moveTo(a, y); g.lineTo(b, y); g.lineWidth = 3; g.strokeStyle = D(1); g.stroke();
                }
            } else {
                var gr = g.createLinearGradient(x0, 0, x1, 0), n = 96;
                for (var s = 0; s <= n; s++) gr.addColorStop(s / n, D(dl.wake(s / n * 24 + cv.off / 60)));
                g.beginPath(); g.moveTo(x0, y); g.lineTo(x1, y); g.lineWidth = 3; g.strokeStyle = gr; g.stroke();
                var mf = ((-cv.off / 1440) % 1 + 1) % 1;
                if (mf > 0.004 && mf < 0.996) {
                    var mx = Math.round(x0 + mf * (x1 - x0)) + 0.5;
                    g.lineCap = "butt";
                    g.beginPath(); g.moveTo(mx, y - 5); g.lineTo(mx, y + 5); g.lineWidth = 1; g.strokeStyle = W(0.45); g.stroke();
                    g.lineCap = "round";
                }
            }
            var px = x0 + Math.max(0, Math.min(1, cv.at)) * (x1 - x0);
            if (cv.axis || dl.up) {
                g.beginPath(); g.arc(px, y, 4, 0, 2 * Math.PI); g.fillStyle = W(1); g.fill();
            } else {
                // asleep at that moment: a hollow ring (the line is cut out under it, nothing dark is painted)
                g.globalCompositeOperation = "destination-out";
                g.beginPath(); g.arc(px, y, 4.4, 0, 2 * Math.PI); g.fillStyle = W(1); g.fill();
                g.globalCompositeOperation = "source-over";
                g.beginPath(); g.arc(px, y, 3.4, 0, 2 * Math.PI); g.lineWidth = 1.4; g.strokeStyle = W(0.8); g.stroke();
            }
        }
    }
}
