import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ── the chart: time on x (the chosen range), up to four series ────
// Built from Shapes (retained, GPU-drawn) and rebuilt only while
// visible. Dense history is merged to one point per ~1.5 px keeping the
// PEAK, so a 1 h view still shows a short spike. A gap in time (window
// minimised, paused) breaks the line instead of joining across it.
// Hover shows a crosshair and every series' value at that moment.
Item {
    id: ch
    required property var win
    // [{ key, color, label, fill }]. T-0218: `keys` in place of a history of its own: the line is those readings added
    // together ("Net" is what comes in and what goes out), so a key that tells a sum stands for a line that is one
    property var series: []
    property real yMax: 100           // 0 = scale to the visible peak
    property real floorMax: 1         // auto scale never goes below this
    property real most: 0             // T-0218: ... nor above this (0 = no bound): a share ends at 100 however near it the peak comes
    property var fmt: null            // function (v) → string
    property bool axis: true
    property bool legend: false
    property string emptyText: qsTr("gathering…")
    implicitHeight: 120
    clip: false
    readonly property int axisW: ch.axis ? Math.ceil(5.2 * Theme.tMicro) + 6 : 0          // the widest label there is ("25.0 MB/s"), at the text size chosen
    readonly property int axisH: ch.axis ? Theme.tMicro + 4 : 0
    readonly property real spanMs: win.rangeSecs * 1000
    readonly property var g: (ch.visible && plot.width > 4 && plot.height > 4 && win.histRev >= 0) ? ch.build() : null
    function f(v) {
        if (!win.hasNum(v)) return "—";
        if (ch.fmt) return ch.fmt(v);
        return Math.round(v) + "%";
    }
    function niceCeil(v) {
        if (v <= 0) return 1;
        var e = Math.pow(10, Math.floor(Math.log(v) / Math.LN10)), m = v / e;
        var s = m <= 1 ? 1 : m <= 2 ? 2 : m <= 2.5 ? 2.5 : m <= 5 ? 5 : 10;
        return s * e;
    }
    // T-0218: how two readings are joined. Dense history has a point every pixel or two and is joined straight. Readings
    // that stand further apart (the short ranges) are joined by a monotone curve (Fritsch-Carlson): it goes through every
    // reading and never passes above or below the two it joins, so no peak is drawn that was not read.
    function joined(p) {
        var n = p.length, d = [], m = [], out = [p[0]], i, j;
        if (n < 3 || (p[n - 1].x - p[0].x) / (n - 1) < 3) return p;
        for (i = 0; i < n - 1; i++) d.push((p[i + 1].y - p[i].y) / Math.max(0.01, p[i + 1].x - p[i].x));
        m.push(d[0]);
        for (i = 1; i < n - 1; i++) m.push(d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
        m.push(d[n - 2]);
        for (i = 0; i < n - 1; i++) {
            if (d[i] === 0) { m[i] = 0; m[i + 1] = 0; continue; }
            var a = m[i] / d[i], b = m[i + 1] / d[i], q = a * a + b * b;
            if (q > 9) { m[i] = 3 / Math.sqrt(q) * a * d[i]; m[i + 1] = 3 / Math.sqrt(q) * b * d[i]; }
        }
        for (i = 0; i < n - 1; i++) {
            var run = p[i + 1].x - p[i].x, steps = Math.max(1, Math.min(10, Math.round(run / 1.5)));
            for (j = 1; j <= steps; j++) {
                var t = j / steps, t2 = t * t, t3 = t2 * t;
                out.push(Qt.point(p[i].x + t * run, (2 * t3 - 3 * t2 + 1) * p[i].y + (t3 - 2 * t2 + t) * run * m[i]
                                                    + (3 * t2 - 2 * t3) * p[i + 1].y + (t3 - t2) * run * m[i + 1]));
            }
        }
        return out;
    }
    // what a line shows: the history of its one reading, or the sum of several from sample `from` on; a sample in which
    // none of them was read stays a gap
    function valuesOf(s, from) {
        if (!s.keys) return win.hist[s.key] || [];
        var out = [], n = win.hist.t.length, i;
        for (i = from; i < n; i++) out[i] = ch.valueAt(s, i);
        return out;
    }
    function valueAt(s, i) {
        var ks = s.keys || [s.key], v = null, k, a;
        for (k = 0; k < ks.length; k++) {
            a = win.hist[ks[k]];
            if (a && a[i] !== null && a[i] !== undefined) v = (v === null ? 0 : v) + a[i];
        }
        return v;
    }
    function build() {
        var T = win.hist.t, n = T.length, w = plot.width, h = plot.height;
        var out = { lines: [[], [], [], []], fills: [[], [], [], []], max: ch.yMax > 0 ? ch.yMax : ch.floorMax, any: false, t0: 0, end: null };
        if (n === 0) return out;
        var now = win.histNow, t0 = now - ch.spanMs;
        out.t0 = t0;
        var lo = 0, hi = n;
        while (lo < hi) { var mid = (lo + hi) >> 1; if (T[mid] < t0) lo = mid + 1; else hi = mid; }
        var i0 = Math.max(0, lo - 1), s, i;
        var told = ch.series.slice(0, 4).map(function (one) { return ch.valuesOf(one, i0); });
        var ymax = ch.yMax;
        if (ymax <= 0) {
            var pk = 0;
            for (s = 0; s < told.length; s++) {
                var a0 = told[s];
                for (i = i0; i < n; i++) if (a0[i] !== null && a0[i] !== undefined && a0[i] > pk) pk = a0[i];
            }
            ymax = ch.niceCeil(Math.max(ch.floorMax, pk * 1.08));
            if (ch.most > 0) ymax = Math.min(ch.most, ymax);
        }
        out.max = ymax;
        for (s = 0; s < told.length; s++) {
            var arr = told[s], segs = [], seg = null, lastT = -1, lastX = -99;
            for (i = i0; i < n; i++) {
                var v = arr[i], t = T[i];
                if (v === null || v === undefined || isNaN(v)) { seg = null; continue; }
                if (lastT >= 0 && t - lastT > win.gapMs) seg = null;
                var x = (t - t0) / ch.spanMs * w;
                var y = h - Math.max(0, Math.min(1, v / ymax)) * (h - 1) - 0.5;
                if (!seg) { seg = []; segs.push(seg); lastX = -99; }
                if (x - lastX < 1.5 && seg.length) {
                    var p = seg[seg.length - 1];
                    if (y < p.y) seg[seg.length - 1] = Qt.point(p.x, y);
                } else {
                    seg.push(Qt.point(x, y));
                    lastX = x;
                }
                lastT = t;
                out.any = true;
                if (s === 0 && i === n - 1) out.end = Qt.point(x, y);
            }
            var lines = [], fills = [];
            for (var k = 0; k < segs.length; k++) {
                var sg = segs[k];
                if (sg.length === 1) sg = [Qt.point(sg[0].x - 1, sg[0].y), Qt.point(sg[0].x + 1, sg[0].y)];
                else sg = ch.joined(sg);
                lines.push(sg);
                if (ch.series[s].fill !== false)
                    fills.push(sg.concat([Qt.point(sg[sg.length - 1].x, h), Qt.point(sg[0].x, h)]));
            }
            out.lines[s] = lines;
            out.fills[s] = fills;
        }
        return out;
    }
    function col(i) { return i < ch.series.length ? ch.series[i].color : "transparent"; }
    // hover
    readonly property real hoverX: hov.hovered ? hov.point.position.x : (win.pvHover >= 0 && ch.axis ? win.pvHover * plot.width : -1)
    readonly property int hoverIdx: {
        if (ch.hoverX < 0 || !ch.g || !win.hist.t.length) return -1;
        var T = win.hist.t, t = ch.g.t0 + ch.hoverX / Math.max(1, plot.width) * ch.spanMs;
        var lo = 0, hi = T.length - 1;
        while (lo < hi) { var mid = (lo + hi) >> 1; if (T[mid] < t) lo = mid + 1; else hi = mid; }
        if (lo > 0 && Math.abs(T[lo - 1] - t) < Math.abs(T[lo] - t)) lo--;
        if (Math.abs(T[lo] - t) > Math.max(win.pollMs * 1.5, ch.spanMs / Math.max(1, plot.width) * 4)) return -1;
        return lo;
    }
    Item {
        id: plot
        x: 0; y: 0
        width: ch.width - ch.axisW
        height: ch.height - ch.axisH
        clip: true
        // grid
        Repeater {
            model: 4
            Rectangle {
                required property int index
                width: plot.width; height: 1
                y: Math.round(plot.height * (ch.axis ? index / 4 : (index + 1) / 4))
                visible: ch.axis || index > 0
                color: Theme.soften(Theme.swaText, index === 0 ? 0.06 : 0.045)
            }
        }
        Rectangle { width: plot.width; height: 1; y: plot.height - 1; color: Theme.soften(Theme.swaWashInk, 0.10) }
        // one-graph-style-1212: under the one look this chart follows the Vitals widget's live graph: NO area fill; the first
        // series is the reading (1.3 px, white), every further series 1 px of the label white, dotted (sparser from the third).
        // (fg0..fg3, the area fades of the first pass, are kept below but no longer used.)
        LinearGradient { id: fg0; x1: 0; y1: 0; x2: 0; y2: plot.height; GradientStop { position: 0; color: Theme.soften(ch.col(0), 0.30) } GradientStop { position: 1; color: Theme.soften(ch.col(0), 0) } }
        LinearGradient { id: fg1; x1: 0; y1: 0; x2: 0; y2: plot.height; GradientStop { position: 0; color: Theme.soften(ch.col(1), 0.16) } GradientStop { position: 1; color: Theme.soften(ch.col(1), 0) } }
        LinearGradient { id: fg2; x1: 0; y1: 0; x2: 0; y2: plot.height; GradientStop { position: 0; color: Theme.soften(ch.col(2), 0.16) } GradientStop { position: 1; color: Theme.soften(ch.col(2), 0) } }
        LinearGradient { id: fg3; x1: 0; y1: 0; x2: 0; y2: plot.height; GradientStop { position: 0; color: Theme.soften(ch.col(3), 0.16) } GradientStop { position: 1; color: Theme.soften(ch.col(3), 0) } }
        // T-0215 (the owner, 2026-12-24, of the wine graphs: "love this look man"): under the black glass the READING
        // stands on a wine light, strongest under its line and gone at the floor, as the Board's graphs do. Only the
        // first series (the one drawn solid): the dotted ones stay lines, so the picture is still one reading.
        LinearGradient { id: fgWine; x1: 0; y1: 0; x2: 0; y2: plot.height
            GradientStop { position: 0; color: Theme.soften(Theme.wineGraph, 0.30) }
            GradientStop { position: 0.55; color: Theme.soften(Theme.wineLine, 0.16) }
            GradientStop { position: 1; color: Theme.soften(Theme.wineLine, 0) } }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: "transparent"; fillColor: Theme.mxBleed ? "transparent" : Theme.soften(ch.col(0), 0.16); fillGradient: Theme.mxBleed ? fgWine : null; PathMultiline { paths: ch.g ? ch.g.fills[0] : [] } }
            ShapePath { strokeColor: "transparent"; fillColor: Theme.mxBleed ? "transparent" : Theme.soften(ch.col(1), 0.12); PathMultiline { paths: ch.g ? ch.g.fills[1] : [] } }
            ShapePath { strokeColor: "transparent"; fillColor: Theme.mxBleed ? "transparent" : Theme.soften(ch.col(2), 0.10); PathMultiline { paths: ch.g ? ch.g.fills[2] : [] } }
            ShapePath { strokeColor: "transparent"; fillColor: Theme.mxBleed ? "transparent" : Theme.soften(ch.col(3), 0.10); PathMultiline { paths: ch.g ? ch.g.fills[3] : [] } }
            ShapePath { strokeColor: Theme.mxBleed ? Theme.mbT2 : ch.col(3); strokeWidth: Theme.mxBleed ? 1 : 1.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        strokeStyle: Theme.mxBleed ? ShapePath.DashLine : ShapePath.SolidLine; dashPattern: [1, 6]; PathMultiline { paths: ch.g ? ch.g.lines[3] : [] } }
            ShapePath { strokeColor: Theme.mxBleed ? Theme.mbT2 : ch.col(2); strokeWidth: Theme.mxBleed ? 1 : 1.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        strokeStyle: Theme.mxBleed ? ShapePath.DashLine : ShapePath.SolidLine; dashPattern: [1, 6]; PathMultiline { paths: ch.g ? ch.g.lines[2] : [] } }
            ShapePath { strokeColor: Theme.mxBleed ? Theme.mbT2 : ch.col(1); strokeWidth: Theme.mxBleed ? 1 : 1.6; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        strokeStyle: Theme.mxBleed ? ShapePath.DashLine : ShapePath.SolidLine; dashPattern: [1, 3]; PathMultiline { paths: ch.g ? ch.g.lines[1] : [] } }
            ShapePath { strokeColor: Theme.mxBleed ? Theme.mbW : ch.col(0); strokeWidth: Theme.mxBleed ? 1.3 : 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathMultiline { paths: ch.g ? ch.g.lines[0] : [] } }
        }
        Text {
            anchors.centerIn: parent
            visible: !ch.g || !ch.g.any
            textFormat: Text.PlainText
            text: ch.emptyText
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
            width: Math.min(implicitWidth, plot.width - 24)
            wrapMode: Text.WordWrap
            maximumLineCount: 4
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }
        // crosshair
        Rectangle {
            visible: ch.hoverIdx >= 0
            x: ch.hoverIdx >= 0 && ch.g ? Math.round((win.hist.t[ch.hoverIdx] - ch.g.t0) / ch.spanMs * plot.width) : 0
            width: 1; height: plot.height
            color: Theme.soften(Theme.swaText, 0.35)
        }
        Repeater {
            model: ch.series
            Rectangle {
                id: dot
                required property var modelData
                readonly property var v: ch.hoverIdx >= 0 ? ch.valueAt(dot.modelData, ch.hoverIdx) : null
                visible: ch.hoverIdx >= 0 && win.hasNum(dot.v) && !!ch.g
                width: 7; height: 7; radius: 3.5
                color: dot.modelData.color
                border.width: 1
                border.color: Theme.mxBleed ? "transparent" : Theme.swaVoid
                x: ch.g && ch.hoverIdx >= 0 ? (win.hist.t[ch.hoverIdx] - ch.g.t0) / ch.spanMs * plot.width - 3.5 : 0
                y: ch.g && win.hasNum(dot.v) ? plot.height - Math.max(0, Math.min(1, dot.v / ch.g.max)) * (plot.height - 1) - 4 : 0
            }
        }
        HoverHandler { id: hov }
    }
    // T-0218: the reading's line ends in a plain white point, the newest reading: "now" is a place on the line and not
    // only a word under it. It stands outside `plot`, which would cut it in half at its edge. The crosshair has its own.
    Rectangle {
        id: nowDot
        readonly property var at: ch.g && !ch.win.paused ? ch.g.end : null
        visible: Theme.mxBleed && nowDot.at !== null && ch.hoverIdx < 0
        width: 5; height: 5; radius: 2.5
        antialiasing: true
        x: nowDot.at ? nowDot.at.x - 2.5 : 0
        y: nowDot.at ? nowDot.at.y - 2.5 : 0
        color: Theme.mbW
    }
    // y labels
    Repeater {
        model: ch.axis ? 3 : 0
        Text {
            required property int index
            // T-0218: a graph too low for all three says its top and its foot, or its top alone
            visible: index === 0 || plot.height >= (index === 1 ? 3.6 : 2.1) * height
            x: plot.width + 6
            y: Math.round(plot.height * index / 2) - (index === 0 ? 0 : (index === 2 ? height : height / 2))
            textFormat: Text.PlainText
            text: ch.g ? ch.f(ch.g.max * (1 - index / 2)) : ""
            color: FaceKit.instDim
            font.family: Theme.swaNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
            width: ch.axisW - 6
            elide: Text.ElideRight
        }
    }
    // x labels
    Text {
        visible: ch.axis
        x: 0; y: plot.height + 2
        textFormat: Text.PlainText
        text: "−" + win.agoText(win.rangeSecs)
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
        renderType: Theme.textCrisp
    }
    Text {
        visible: ch.axis
        x: plot.width / 2 - width / 2; y: plot.height + 2
        textFormat: Text.PlainText
        text: "−" + win.agoText(win.rangeSecs / 2)
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
        renderType: Theme.textCrisp
    }
    Text {
        visible: ch.axis
        x: plot.width - width; y: plot.height + 2
        textFormat: Text.PlainText
        text: win.paused ? qsTr("paused") : qsTr("now")
        color: win.paused ? win.cWarmGlow : FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
        renderType: Theme.textCrisp
    }
    // hover readout
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.92); SwaPool {}
        id: tip
        visible: ch.hoverIdx >= 0
        z: 5
        readonly property real px: ch.g && ch.hoverIdx >= 0 ? (win.hist.t[ch.hoverIdx] - ch.g.t0) / ch.spanMs * plot.width : 0
        x: Math.max(0, Math.min(plot.width - width, px + (px > plot.width / 2 ? -width - 10 : 10)))
        y: 4
        width: tipCol.implicitWidth + 16
        height: tipCol.implicitHeight + 10
        radius: Theme.r1
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.92)
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.16)
        Column {
            id: tipCol
            x: 8; y: 5
            spacing: 2
            Text {
                textFormat: Text.PlainText
                text: ch.hoverIdx >= 0 ? (win.clockText(win.hist.t[ch.hoverIdx]) + (win.hist.t[ch.hoverIdx] <= win.seedUntil ? qsTr(" · desktop vitals") : "")) : ""
                color: FaceKit.instDim
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
                renderType: Theme.textCrisp
            }
            Repeater {
                model: ch.series
                Row {
                    id: tr
                    required property var modelData
                    required property int index
                    spacing: 6
                    SmSign { line: tr.index; swatch: tr.modelData.color; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        textFormat: Text.PlainText
                        text: (tr.modelData.label || "") + "  " + ch.f(ch.hoverIdx >= 0 ? ch.valueAt(tr.modelData, ch.hoverIdx) : null)
                        color: Theme.swaText
                        font.family: Theme.swaNum; font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                        renderType: Theme.textCrisp
                    }
                }
            }
        }
    }
}
