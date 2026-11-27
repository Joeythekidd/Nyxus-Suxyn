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
    PxSnap { id: snp }

    Canvas {
        id: cv
        anchors.fill: parent
        canvasSize: Qt.size(rg.size, rg.size)
        renderTarget: Canvas.Image
        antialiasing: false
        transform: Translate { x: snp.dx; y: snp.dy }
        onPaint: {
            var ctx = getContext("2d"); ctx.reset();
            var d = Theme.dpr, S = Math.round(rg.size * d), cxy = S / 2;
            ctx.scale(1 / d, 1 / d);
            var t = Math.max(2, Math.round(rg.stroke * d));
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
