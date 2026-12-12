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
    property var series: []          // [{ key, color, label, fill }]
    property real yMax: 100           // 0 = scale to the visible peak
    property real floorMax: 1         // auto scale never goes below this
    property var fmt: null            // function (v) → string
    property bool axis: true
    property bool legend: false
    property string emptyText: qsTr("gathering…")
    implicitHeight: 120
    clip: false
    readonly property int axisW: ch.axis ? 58 : 0
    readonly property int axisH: ch.axis ? 14 : 0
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
    function build() {
        var T = win.hist.t, n = T.length, w = plot.width, h = plot.height;
        var out = { lines: [[], [], [], []], fills: [[], [], [], []], max: ch.yMax > 0 ? ch.yMax : ch.floorMax, any: false, t0: 0 };
        if (n === 0) return out;
        var now = win.histNow, t0 = now - ch.spanMs;
        out.t0 = t0;
        var lo = 0, hi = n;
        while (lo < hi) { var mid = (lo + hi) >> 1; if (T[mid] < t0) lo = mid + 1; else hi = mid; }
        var i0 = Math.max(0, lo - 1), s, i;
        var ymax = ch.yMax;
        if (ymax <= 0) {
            var pk = 0;
            for (s = 0; s < ch.series.length; s++) {
                var a0 = win.hist[ch.series[s].key] || [];
                for (i = i0; i < n; i++) if (a0[i] !== null && a0[i] !== undefined && a0[i] > pk) pk = a0[i];
            }
            ymax = ch.niceCeil(Math.max(ch.floorMax, pk * 1.08));
        }
        out.max = ymax;
        for (s = 0; s < Math.min(4, ch.series.length); s++) {
            var arr = win.hist[ch.series[s].key] || [], segs = [], seg = null, lastT = -1, lastX = -99;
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
            }
            var lines = [], fills = [];
            for (var k = 0; k < segs.length; k++) {
                var sg = segs[k];
                if (sg.length === 1) sg = [Qt.point(sg[0].x - 1, sg[0].y), Qt.point(sg[0].x + 1, sg[0].y)];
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
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: "transparent"; fillColor: Theme.mxBleed ? "transparent" : Theme.soften(ch.col(0), 0.16); PathMultiline { paths: ch.g ? ch.g.fills[0] : [] } }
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
                readonly property var v: ch.hoverIdx >= 0 && win.hist[dot.modelData.key] ? win.hist[dot.modelData.key][ch.hoverIdx] : null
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
    // y labels
    Repeater {
        model: ch.axis ? 3 : 0
        Text {
            required property int index
            x: plot.width + 6
            y: Math.round(plot.height * index / 2) - (index === 0 ? 0 : (index === 2 ? height : height / 2))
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
        text: "−" + win.agoText(win.rangeSecs)
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
        renderType: Theme.textCrisp
    }
    Text {
        visible: ch.axis
        x: plot.width / 2 - width / 2; y: plot.height + 2
        text: "−" + win.agoText(win.rangeSecs / 2)
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
        renderType: Theme.textCrisp
    }
    Text {
        visible: ch.axis
        x: plot.width - width; y: plot.height + 2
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
                    spacing: 6
                    Rectangle { width: 7; height: 7; radius: 2; color: tr.modelData.color; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        textFormat: Text.PlainText
                        text: (tr.modelData.label || "") + "  " + ch.f(ch.hoverIdx >= 0 && win.hist[tr.modelData.key] ? win.hist[tr.modelData.key][ch.hoverIdx] : null)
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
