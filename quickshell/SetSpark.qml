import QtQuick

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
                                    FaceKit.instLineSoft, FaceKit.instLit].join("|")
    on_KeyChanged: cv.requestPaint()
    PxSnap { id: snp }

    // v2: painted at DEVICE pixels. Line 1.5 device px, mitre joins, area fill
    // 25% -> 0, a 1-hair baseline + dotted quarter lines, and a 4 px lit square
    // end marker in a 1-hair void ring.
    Canvas {
        id: cv
        anchors.fill: parent
        visible: sp.n >= 2
        canvasSize: Qt.size(Math.max(1, sp.width), Math.max(1, sp.height))
        renderTarget: Canvas.Image
        antialiasing: false
        transform: Translate { x: snp.dx; y: snp.dy }
        onPaint: {
            var ctx = getContext("2d"); ctx.reset();
            if (sp.n < 2) return;
            var d = Theme.dpr, W = Math.round(sp.width * d), H = Math.round(sp.height * d);
            ctx.scale(1 / d, 1 / d);
            var hw = Math.max(1, Math.round(d)), pad = Math.round(4 * d), n = sp.n;
            ctx.fillStyle = FaceKit.instLineSoft;
            ctx.fillRect(0, H - hw, W, hw);
            for (var q = 1; q < 4; ++q) {
                var yy = Math.round(H * q / 4);
                for (var x = 0; x < W; x += Math.round(4 * d)) ctx.fillRect(x, yy, hw, hw);
            }
            function X(i) { return Math.round(i / (n - 1) * (W - pad * 2)) + pad; }
            function Y(i) {
                var t = Math.max(0, Math.min(1, (sp.values[i] - sp._lo) / (sp._hi - sp._lo)));
                return Math.round(H - hw - pad / 2 - t * (H - pad * 2));
            }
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
