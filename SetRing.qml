import QtQuick

// SetRing — the instrument RING (v2, 2026-11-25), painted at DEVICE pixels.
// N segments (60 for size >= 88, 40 below) whose pitch divides the
// circumference EXACTLY, a gap of 2 device px at the mid radius, the last lit
// segment in the peak colour; a 1-hair bezel circle 3 px inside the ring with
// 4 cardinal ticks. The numeral is a SetNum (tabular).
// Sizes: Theme.instRingSizes (64 72 96 112 128). Stroke 6 from 88 up, else 4.
//   frac        0..1 lit share            hot   warning colour for the arc
//   value/unit  centre numeral + caption  size  outer diameter
//   stroke      ring thickness            dashed  segmented track (false = solid)
Item {
    id: rg
    property real frac: 0
    property bool hot: false
    property string value: ""
    property string unit: ""
    property real size: 72
    property real stroke: size >= 88 ? Theme.instRingStroke : Theme.instRingStrokeSm
    property bool dashed: true
    property color on: FaceKit.instAcc
    property int segments: size >= 88 ? 60 : 40

    implicitWidth: size
    implicitHeight: size

    readonly property real _f: Math.max(0, Math.min(1, frac))
    readonly property color _acc: hot ? FaceKit.instWarn : on
    readonly property color _peak: hot ? FaceKit.instWarn : FaceKit.instLit
    readonly property string _key: [_f, _acc, _peak, size, stroke, dashed, segments, Theme.dpr,
                                    FaceKit.instPipOff, FaceKit.instLine].join("|")
    on_KeyChanged: cv.requestPaint()
    // ROSE (PORT.md 3.3 gauge): one unbroken 270-degree arc on the ramp, a white tip with a 15 % halo, the reading in a
    // shallow round well. `hot` (a reading over its limit) and a caller's own colour keep that colour.
    readonly property bool ramp: !rg.hot && Qt.colorEqual(rg.on, FaceKit.instAcc)
    function _rosePaint(ctx, S, d, t) {
        var c = S / 2, R = S / 2 - Math.round(2 * d) - t / 2, a0 = Math.PI * 0.75, sweep = Math.PI * 1.5;
        ctx.lineCap = "round"; ctx.lineWidth = t;
        ctx.strokeStyle = Theme.roseTrack; ctx.beginPath(); ctx.arc(c, c, R, a0, a0 + sweep, false); ctx.stroke();
        var ri = R - t / 2 - Math.round(4 * d);
        var g = ctx.createRadialGradient(c, c + ri, 0, c, c + ri, ri * 1.6);
        g.addColorStop(0, Theme.rosePool); g.addColorStop(1, Theme.soften(Theme.rosePool, 0));
        ctx.beginPath(); ctx.arc(c, c, ri, 0, Math.PI * 2, false); ctx.fillStyle = Theme.wellTop; ctx.fill(); ctx.fillStyle = g; ctx.fill();
        if (rg._f <= 0) return;
        var N = Math.max(2, Math.round(60 * rg._f)), end = a0 + sweep * rg._f;
        ctx.lineCap = "butt";
        for (var i = 0; i < N; ++i) {
            var b0 = a0 + (end - a0) * i / N, b1 = a0 + (end - a0) * (i + 1) / N + (i < N - 1 ? 0.01 : 0);
            ctx.strokeStyle = rg.ramp ? Theme.roseAt(i / (N - 1)) : rg._acc;
            ctx.beginPath(); ctx.arc(c, c, R, b0, b1, false); ctx.stroke();
        }
        function dot(a, r, col) { ctx.fillStyle = col; ctx.beginPath(); ctx.arc(c + Math.cos(a) * R, c + Math.sin(a) * R, r, 0, Math.PI * 2, false); ctx.fill(); }
        dot(a0, t / 2, rg.ramp ? Theme.roseCobalt : rg._acc);
        dot(end, t / 2, rg.ramp ? Theme.rosePink : rg._acc);
        dot(end, t, Theme.soften(rg.ramp ? Theme.rosePink : rg._acc, 0.15));
        dot(end, Math.max(1.5 * d, t * 0.28), Theme.roseWhite);
    }
    PxSnap { id: snp }

    Canvas {
        id: cv
        anchors.fill: parent
        canvasSize: Qt.size(rg.size, rg.size)
        renderTarget: Canvas.Image
        antialiasing: Theme.rose
        transform: Translate { x: snp.dx; y: snp.dy }
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d"); ctx.reset();
            var d = Theme.dpr, S = Math.round(rg.size * d), cxy = S / 2;
            ctx.scale(1 / d, 1 / d);
            var t = Math.max(2, Math.round(rg.stroke * d));
            if (Theme.rose) { rg._rosePaint(ctx, S, d, t); return; }
            var N = rg.segments;
            var Ro = S / 2 - Math.round(1 * d), Rm = Ro - t / 2;
            var gap = rg.dashed ? Math.max(1, Math.round(2 * d)) / Rm : 0;
            var L = Math.round(N * rg._f);
            ctx.lineWidth = t; ctx.lineCap = "butt";
            for (var i = 0; i < N; ++i) {
                var a0 = -Math.PI / 2 + i * 2 * Math.PI / N + gap / 2;
                var a1 = -Math.PI / 2 + (i + 1) * 2 * Math.PI / N - gap / 2;
                ctx.strokeStyle = i < L ? (i === L - 1 ? rg._peak : rg._acc) : FaceKit.instPipOff;
                ctx.beginPath(); ctx.arc(cxy, cxy, Rm, a0, a1, false); ctx.stroke();
            }
            var hw = Math.max(1, Math.round(d));
            var Ri = Math.round(Ro - t - Math.round(3 * d)) + (hw % 2 ? 0.5 : 0);
            ctx.lineWidth = hw; ctx.strokeStyle = FaceKit.instLine;
            ctx.beginPath(); ctx.arc(cxy, cxy, Ri, 0, Math.PI * 2, false); ctx.stroke();
            ctx.fillStyle = FaceKit.instLine;
            var tl = Math.round(4 * d), C = Math.round(cxy), ri = Math.floor(Ri), h2 = Math.floor(hw / 2);
            ctx.fillRect(C - h2, C - ri, hw, tl); ctx.fillRect(C - h2, C + ri - tl, hw, tl);
            ctx.fillRect(C - ri, C - h2, tl, hw); ctx.fillRect(C + ri - tl, C - h2, tl, hw);
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 0
        SetNum {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: rg.value !== "" && /^[0-9.,:\-+−]+$/.test(rg.value)
            text: rg.value
            size: rg.size >= 112 ? Theme.instTNum : Theme.instTRead
            lineHeight: rg.size >= 112 ? 32 : 24
            weight: Font.Bold
            color: rg.hot ? FaceKit.instWarn : FaceKit.text
        }
        Text { renderType: Theme.textCrisp;                                  // words ("Off", "Glacier") are not numerals
            anchors.horizontalCenter: parent.horizontalCenter
            visible: rg.value !== "" && !/^[0-9.,:\-+−]+$/.test(rg.value)
            text: rg.value
            font.family: Theme.fUi
            font.pixelSize: Theme.instTTitle
            font.weight: Font.DemiBold
            color: rg.hot ? FaceKit.instWarn : FaceKit.text
        }
        Text {
            renderType: Theme.textCrisp
            anchors.horizontalCenter: parent.horizontalCenter
            visible: rg.unit !== "" && rg.size >= 56
            text: rg.unit.toUpperCase()
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTLabel
            font.weight: Font.DemiBold
            font.letterSpacing: 1.6
            color: FaceKit.instDim
        }
    }
}
