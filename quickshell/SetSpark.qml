import QtQuick
import "MbPaint.js" as MbPaint

// SetSpark — tiny line chart of the instrument language (2026-11-25): a
// polyline over a faint area wash, a dot on the last sample. Used by
// Notifications, Firewall, Logs, Wi-Fi throughput, Vitals.
//   values   list of numbers (any length >= 2)
//   lo / hi  fixed range; both left at NaN = autoscale to the data
//   hot      warning colour
Item {
    id: sp
    property var values: []
    property real lo: NaN
    property real hi: NaN
    property bool hot: false
    property real lineWidth: 1.5
    property color on: FaceKit.instAcc
    implicitWidth: 120
    implicitHeight: 28

    readonly property int n: values ? values.length : 0
    readonly property real _lo: !isNaN(lo) ? lo : (n ? Math.min.apply(null, values) : 0)
    readonly property real _hi0: !isNaN(hi) ? hi : (n ? Math.max.apply(null, values) : 1)
    readonly property real _hi: _hi0 > _lo ? _hi0 : _lo + 1
    readonly property color _c: hot ? FaceKit.instWarn : on
    readonly property string _key: [values ? values.join(",") : "", lo, hi, _c, width, height, lineWidth, Theme.dpr,
                                    FaceKit.instLineSoft, FaceKit.instLit, Theme.mxBleed].join("|")
    on_KeyChanged: cv.requestPaint()
    PxSnap { id: snp }
    // ROSE (PORT.md 3.3 graph): the line on the ramp, left to right, 2 px, its area 34 % fading to nothing, a white tip
    // with a glow; the floor line cobalt -> violet -> rose. A caller's own colour (a second series, heat) keeps its colour.
    readonly property bool ramp: !sp.hot && Qt.colorEqual(sp.on, FaceKit.instAcc)
    // 12-11 BLACK VALUES (Theme.blackValues): a warm HAIRLINE on a hairline floor rail, a low glow under it and the point
    // of light at the last sample. No filled area. A caller's own colour (a second series, heat) keeps its colour.
    readonly property bool bv: Theme.blackValues && Theme.threeBlacks && Theme.rose
    onBvChanged: cv.requestPaint()
    function _bvPaint(ctx, W, H, d, pad, X, Y) {
        var n = sp.n, tone = sp.ramp ? Theme.bvLight : Qt.color(sp._c), hw = Math.max(1, Math.round(d)), i;
        ctx.fillStyle = Theme.bvRail; ctx.fillRect(0, H - hw, W, hw);
        ctx.beginPath();
        for (i = 0; i < n; ++i) { if (i) ctx.lineTo(X(i), Y(i)); else ctx.moveTo(X(i), Y(i)); }
        ctx.lineJoin = "round"; ctx.lineCap = "round";
        ctx.lineWidth = 5 * d; ctx.strokeStyle = Theme.soften(tone, Theme.bvUnderGlow); ctx.stroke();
        ctx.lineWidth = Math.max(1, 1.25 * d); ctx.strokeStyle = Theme.soften(tone, Theme.bvEdgeTip); ctx.stroke();
        var ex = X(n - 1), ey = Y(n - 1), hg = ctx.createRadialGradient(ex, ey, 0, ex, ey, 7 * d);
        hg.addColorStop(0, Theme.soften(tone, Theme.bvBloom)); hg.addColorStop(1, Theme.soften(tone, 0));
        ctx.fillStyle = hg; ctx.beginPath(); ctx.arc(ex, ey, 7 * d, 0, Math.PI * 2, false); ctx.fill();
        ctx.fillStyle = tone; ctx.beginPath(); ctx.arc(ex, ey, 2 * d, 0, Math.PI * 2, false); ctx.fill();
    }
    function _rosePaint(ctx, W, H, d, pad, X, Y) {
        var n = sp.n, c = Qt.color(sp._c), hw = Math.max(1, Math.round(d)), i, st = Theme.roseRampAt, co = Theme.roseRamp;
        function lg(a) { var g = ctx.createLinearGradient(X(0), 0, X(n - 1), 0);
            for (var k = 0; k < st.length; k++) g.addColorStop(st[k], Theme.soften(sp.ramp ? Qt.color(co[k]) : c, a)); return g; }
        var fl = ctx.createLinearGradient(0, 0, W, 0);
        fl.addColorStop(0, Theme.soften(Theme.roseCobalt, 0.62)); fl.addColorStop(0.5, Theme.soften(Theme.roseViolet, 0.40)); fl.addColorStop(1, Theme.soften(Theme.rosePink, 0.62));
        // the area: the ramp, then faded downward by erasing with the height
        ctx.beginPath(); ctx.moveTo(X(0), H - hw);
        for (i = 0; i < n; ++i) ctx.lineTo(X(i), Y(i));
        ctx.lineTo(X(n - 1), H - hw); ctx.closePath();
        ctx.fillStyle = lg(0.34); ctx.fill();
        var er = ctx.createLinearGradient(0, 0, 0, H);
        er.addColorStop(0, Qt.rgba(0, 0, 0, 0)); er.addColorStop(1, Qt.rgba(0, 0, 0, 0.92));
        ctx.globalCompositeOperation = "destination-out"; ctx.fillStyle = er; ctx.fillRect(0, 0, W, H);
        ctx.globalCompositeOperation = "source-over";
        ctx.fillStyle = fl; ctx.fillRect(0, H - hw, W, hw);
        ctx.beginPath();
        for (i = 0; i < n; ++i) { if (i) ctx.lineTo(X(i), Y(i)); else ctx.moveTo(X(i), Y(i)); }
        ctx.lineWidth = Math.max(1.5, Math.max(2, sp.lineWidth) * d); ctx.lineJoin = "round"; ctx.lineCap = "round"; ctx.strokeStyle = lg(1); ctx.stroke();
        var ex = X(n - 1), ey = Y(n - 1), tip = sp.ramp ? Theme.rosePink : c;
        ctx.fillStyle = Theme.soften(tip, 0.28); ctx.beginPath(); ctx.arc(ex, ey, 4.5 * d, 0, Math.PI * 2, false); ctx.fill();
        ctx.fillStyle = Theme.roseWhite; ctx.beginPath(); ctx.arc(ex, ey, 2 * d, 0, Math.PI * 2, false); ctx.fill();
    }

    // v2: painted at DEVICE pixels. Line 1.5 device px, mitre joins, area fill
    // 25% -> 0, a 1-hair baseline + dotted quarter lines, and a 4 px lit square
    // end marker in a 1-hair void ring.
    Canvas {
        id: cv
        anchors.fill: parent
        visible: sp.n >= 2
        canvasSize: Qt.size(Math.max(1, sp.width), Math.max(1, sp.height))
        renderTarget: Canvas.Image
        antialiasing: Theme.rose
        transform: Translate { x: snp.dx; y: snp.dy }
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()
        property bool lookBleed: Theme.mxBleed; onLookBleedChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d"); ctx.reset();
            if (sp.n < 2) return;
            var d = Theme.dpr, W = Math.round(sp.width * d), H = Math.round(sp.height * d);
            ctx.scale(1 / d, 1 / d);
            var hw = Math.max(1, Math.round(d)), pad = Math.round(4 * d), n = sp.n;
            ctx.fillStyle = FaceKit.instLineSoft;
            if (!Theme.rose) ctx.fillRect(0, H - hw, W, hw);
            for (var q = 1; q < 4 && !Theme.rose; ++q) {
                var yy = Math.round(H * q / 4);
                for (var x = 0; x < W; x += Math.round(4 * d)) ctx.fillRect(x, yy, hw, hw);
            }
            function X(i) { return Math.round(i / (n - 1) * (W - pad * 2)) + pad; }
            function Y(i) {
                var t = Math.max(0, Math.min(1, (sp.values[i] - sp._lo) / (sp._hi - sp._lo)));
                return Math.round(H - hw - pad / 2 - t * (H - pad * 2));
            }
            if (Theme.mxBleed) {      // BLACK FROM THE GLASS: the one small-graph painter (the Vitals widget's rules and tokens)
                var pts = [];
                for (var j = 0; j < n; ++j) pts.push([X(j), Y(j)]);
                MbPaint.spark(ctx, pts, W, H, sp.hot, { core: Theme.mbCore, line: Theme.mbLineFade, at: Theme.mbFadeAt, hot: Theme.lmTwoTone ? Theme.lmHot : null, ink: Theme.wineGraph }, d);
                return;
            }
            if (Theme.rose) { if (sp.bv) sp._bvPaint(ctx, W, H, d, pad, X, Y); else sp._rosePaint(ctx, W, H, d, pad, X, Y); return; }
            var c = sp._c;
            var gr = ctx.createLinearGradient(0, 0, 0, H);
            gr.addColorStop(0, Theme.soften(c, Theme.aSparkFill)); // a named value (6c), the same 0.25 as before
            gr.addColorStop(1, Theme.soften(c, Theme.aNone));
            ctx.beginPath(); ctx.moveTo(X(0), H - hw);
            for (var i = 0; i < n; ++i) ctx.lineTo(X(i), Y(i));
            ctx.lineTo(X(n - 1), H - hw); ctx.closePath();
            ctx.fillStyle = gr; ctx.fill();
            ctx.beginPath();
            for (var k = 0; k < n; ++k) { if (k) ctx.lineTo(X(k), Y(k)); else ctx.moveTo(X(k), Y(k)); }
            ctx.lineWidth = Math.max(1, sp.lineWidth * d); ctx.lineJoin = "miter"; ctx.strokeStyle = c; ctx.stroke();
            var s = Math.round(4 * d), ex = X(n - 1), ey = Y(n - 1);
            ctx.fillStyle = Theme.void_;
            ctx.fillRect(ex - s / 2 - hw, ey - s / 2 - hw, s + 2 * hw, s + 2 * hw);
            ctx.fillStyle = sp.hot ? FaceKit.instWarn : FaceKit.instLit;
            ctx.fillRect(Math.round(ex - s / 2), Math.round(ey - s / 2), s, s);
        }
    }
}
