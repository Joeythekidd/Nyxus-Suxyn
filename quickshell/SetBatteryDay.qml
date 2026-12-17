pragma ComponentBehavior: Bound
// SetBatteryDay.qml - power-day-1212: the Power page's centre-piece. The battery's charge over the last hours as ONE
// line of light, read from the power service's own history (UPower GetHistory: real readings, never a guess).
//   charging / full   the line at full white           on battery   the line dimmer (it is running down)
//   15 % or less on battery: the line takes the hot colour (light-meaning-1212)
//   a stretch with no reading (the computer was off or asleep) is left EMPTY: no line is invented across it
//   the charge limit, when one is set, is a dashed mark across the plot; "now" is the one point of light
// Point at the plot: a hairline and the reading under it ("3:15 PM · 64% · on battery").
// It does not animate and does not poll by itself: the page hands it `points` and `now`.
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: bd
    property var points: []            // oldest first: [{ t: seconds since 1970, v: percent, s: UPower state }]
    property int span: 86400           // seconds shown, ending at `now`
    property real now: 0               // seconds since 1970
    property int limit: 0              // charge limit in percent; 0 or 100 = none
    property string timeFmt: "h:mm AP"

    // what the day says (the page prints these beside the plot)
    readonly property var facts: {
        var p = bd.points, n = p.length, low = -1, lowT = 0, onBatt = 0, lastFull = -1, plugs = 0, prev = null, real = 0;
        for (var i = 0; i < n; i++) {
            var q = p[i];
            if (!bd._real(q)) { prev = null; continue; }
            real++;
            if (low < 0 || q.v < low) { low = q.v; lowT = q.t; }
            if (q.s === 4) lastFull = q.t;
            if (prev) {
                if (q.s === 2 && q.t - prev.t <= bd._gap) onBatt += q.t - prev.t;
                if (prev.s === 2 && q.s !== 2) plugs++;
            }
            prev = q;
        }
        return { real: real, low: low, lowT: lowT, onBatt: onBatt, lastFull: lastFull, plugs: plugs };
    }
    readonly property bool has: bd.facts.real >= 2

    readonly property real _gap: Math.max(900, bd.span / 12)       // longer than this between two readings = it was off
    function _real(q) { return q && q.s !== 0 && q.v > 0; }
    function stateWord(s) {
        return s === 1 ? qsTr("charging") : s === 2 ? qsTr("on battery") : s === 4 ? qsTr("full")
             : s === 5 ? qsTr("plugged in, not charging") : s === 6 ? qsTr("plugged in") : qsTr("no reading");
    }
    function clock(t) { return Qt.formatDateTime(new Date(t * 1000), bd.timeFmt); }

    // the plot's box, in item units
    readonly property real px0: 30
    readonly property real px1: bd.width - Theme.s4
    readonly property real py0: 26
    readonly property real py1: bd.height - 22
    function xOf(t) { return bd.px0 + (t - (bd.now - bd.span)) / Math.max(1, bd.span) * (bd.px1 - bd.px0); }
    function yOf(v) { return bd.py1 - Math.max(0, Math.min(100, v)) / 100 * (bd.py1 - bd.py0); }

    // the marks along the bottom: whole hours (or whole days), on the clock, not on the data
    readonly property var ticks: {
        var out = [], step = bd.span <= 6 * 3600 ? 3600 : bd.span <= 86400 ? 6 * 3600 : 86400;
        if (bd.now <= 0) return out;
        var d = new Date((bd.now - bd.span) * 1000);
        d.setMinutes(0, 0, 0);
        if (step === 86400) d.setHours(0);
        else if (step > 3600) d.setHours(Math.floor(d.getHours() / 6) * 6);
        var h12 = /ap/i.test(bd.timeFmt);
        for (var k = 0; k < 40; k++) {
            var t = d.getTime() / 1000;
            if (t > bd.now) break;
            if (t >= bd.now - bd.span)
                out.push({ t: t, label: step === 86400 ? Qt.formatDateTime(d, "ddd") : Qt.formatDateTime(d, h12 ? "h AP" : "HH:mm") });
            if (step === 86400) d.setDate(d.getDate() + 1); else d.setTime(d.getTime() + step * 1000);
        }
        return out;
    }

    // the reading under the pointer: the nearest real reading in time
    property real hoverX: -1
    readonly property var hot: {
        if (bd.hoverX < 0 || !bd.has) return null;
        var t = bd.now - bd.span + (bd.hoverX - bd.px0) / Math.max(1, bd.px1 - bd.px0) * bd.span, best = null, bdist = 0;
        for (var i = 0; i < bd.points.length; i++) {
            var q = bd.points[i];
            if (!bd._real(q)) continue;
            var dd = Math.abs(q.t - t);
            if (best === null || dd < bdist) { best = q; bdist = dd; }
        }
        return best !== null && bdist <= bd._gap ? best : null;
    }

    implicitHeight: 188
    Accessible.role: Accessible.Chart
    Accessible.name: qsTr("Battery charge over time")
    Accessible.description: bd.has && bd.facts.low >= 0 ? qsTr("Lowest %1% at %2").arg(Math.round(bd.facts.low)).arg(bd.clock(bd.facts.lowT)) : qsTr("No readings yet")

    Canvas {
        id: cv
        anchors.fill: parent
        property var pts: bd.points; onPtsChanged: requestPaint()
        property real now_: bd.now; onNow_Changed: requestPaint()
        property int span_: bd.span; onSpan_Changed: requestPaint()
        property int limit_: bd.limit; onLimit_Changed: requestPaint()
        property var hot_: bd.hot; onHot_Changed: requestPaint()
        property color light: Theme.mbW; onLightChanged: requestPaint()
        property color hotInk: Theme.lmHot; onHotInkChanged: requestPaint()
        property color trk: Theme.mbTrk; onTrkChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset();
            if (width < 80 || height < 60) return;
            var x0 = bd.px0, x1 = bd.px1, y0 = bd.py0, y1 = bd.py1, W = function (a) { return MbPaint.css(cv.light, a); };
            // the three levels: full, half, empty (the track's own black, as on every bar)
            g.fillStyle = MbPaint.css(cv.trk, 1);
            [100, 50, 0].forEach(function (v) { g.fillRect(x0, Math.round(bd.yOf(v)), x1 - x0, 1); });
            // the hour marks, standing on the floor
            for (var k = 0; k < bd.ticks.length; k++) g.fillRect(Math.round(bd.xOf(bd.ticks[k].t)), y1, 1, 4);
            // the charge limit: dashes
            if (bd.limit > 0 && bd.limit < 100) {
                g.fillStyle = W(0.28);
                for (var dx = x0; dx < x1; dx += 7) g.fillRect(dx, Math.round(bd.yOf(bd.limit)), 3, 1);
            }
            // the line
            var p = bd.points, prev = null, tMin = bd.now - bd.span;
            g.lineWidth = 1.6; g.lineCap = "round"; g.lineJoin = "round";
            for (var i = 0; i < p.length; i++) {
                var q = p[i];
                if (!bd._real(q) || q.t < tMin - bd._gap) { prev = null; continue; }
                if (prev && q.t - prev.t <= bd._gap) {
                    var low = q.s === 2 && q.v <= 15;
                    g.strokeStyle = low ? MbPaint.css(cv.hotInk, 1) : W(q.s === 2 ? 0.62 : 1);
                    g.beginPath();
                    g.moveTo(Math.max(x0, bd.xOf(prev.t)), bd.yOf(prev.v));
                    g.lineTo(Math.max(x0, bd.xOf(q.t)), bd.yOf(q.v));
                    g.stroke();
                }
                prev = q;
            }
            // now: the one point of light
            if (prev && bd.now - prev.t <= bd._gap) {
                var nx = Math.min(x1, bd.xOf(prev.t)), ny = bd.yOf(prev.v);
                g.fillStyle = prev.s === 2 && prev.v <= 15 ? MbPaint.css(cv.hotInk, 1) : W(1); g.beginPath(); g.arc(nx, ny, 3.5, 0, 2 * Math.PI); g.fill();
            }
            // the reading under the pointer
            if (bd.hot) {
                var hx = Math.round(bd.xOf(bd.hot.t)), hy = bd.yOf(bd.hot.v);
                g.fillStyle = W(0.28); g.fillRect(hx, y0, 1, y1 - y0);
                g.fillStyle = W(1); g.beginPath(); g.arc(hx + 0.5, hy, 2.5, 0, 2 * Math.PI); g.fill();
            }
        }
    }

    // the levels, named on the left
    Repeater {
        model: [100, 50, 0]
        delegate: MbT {
            required property int modelData
            x: 0; width: bd.px0 - 8; y: Math.round(bd.yOf(modelData) - height / 2)
            horizontalAlignment: Text.AlignRight
            px: 10; tone: 3; text: String(modelData)
        }
    }
    // the hours, named under their marks
    Repeater {
        model: bd.ticks
        delegate: MbT {
            required property var modelData
            readonly property real cx: bd.xOf(modelData.t)
            visible: cx - width / 2 >= bd.px0 - 14 && cx + width / 2 <= bd.width
            x: Math.round(cx - width / 2); y: bd.py1 + 7
            px: 10; tone: 3; text: modelData.label
        }
    }
    // the limit, named at its line
    MbT {
        visible: bd.limit > 0 && bd.limit < 100
        anchors.right: parent.right; anchors.rightMargin: Theme.s4
        y: Math.round(bd.yOf(bd.limit) - height - 3)
        px: 10; tone: 3; text: qsTr("limit %1%").arg(bd.limit)
    }
    // the top line: what the pointer is on, or what the plot is
    MbT {
        x: bd.px0; y: 0
        width: bd.px1 - bd.px0; elide: Text.ElideRight
        px: 11; tone: bd.hot ? 0 : 2
        text: bd.hot ? qsTr("%1 · %2% · %3").arg(bd.clock(bd.hot.t)).arg(Math.round(bd.hot.v)).arg(bd.stateWord(bd.hot.s))
            : !bd.has ? qsTr("No readings in this stretch yet")
            : qsTr("Point at the line for a reading")
    }

    HoverHandler {
        id: hov
        onPointChanged: bd.hoverX = hov.hovered ? Math.max(bd.px0, Math.min(bd.px1, point.position.x)) : -1
        onHoveredChanged: if (!hov.hovered) bd.hoverX = -1
    }
}
