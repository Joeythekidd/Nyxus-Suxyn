import QtQuick

// SetPips — the read-only PIP BAR of the instrument language (v2,
// 2026-11-25), painted at DEVICE pixels. Pip width/gap are whole device px
// (3 / 2 at 1x, 4 / 3 at 1.25x); the bar is an EXACT whole number of pips
// (no partial pip, no stretched gaps); the last lit pip is the peak colour.
//   frac    lit share        hot    warning colour
//   count   fixed number of pips (0 = as many as fit); pitch is then stretched
//           to fill the width, e.g. 60 = minutes of the hour
//   pipH    8 regular · 16 tall (Theme.instPipHTall) · 4 mini
//   ticks   scale tick every 10 pips (tall variant)
//   thumb   slider needle (2 device px, 1-hair void gaps, 1-hair caps)
Item {
    id: pb
    // polish-1207 H: a read-only reading travels to its new value (Monitor's meters, the Hardware gauges, the
    // flyout readouts all come through here). `thumb` means this pip bar IS a slider needle following the
    // pointer, so it is excluded — easing a control under your own finger reads as lag, not as polish.
    property real frac: 0
    Behavior on frac {
        enabled: !pb.thumb
        NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove }
    }
    property bool hot: false
    property bool usage: false                   // T-0185: how much is used or done: the one meter fill (MbBar { meter: true })
    property color on: FaceKit.instAcc
    property int pipH: Theme.instPipH
    property int count: 0
    property bool ticks: false
    property bool thumb: false
    implicitHeight: pipH + (ticks ? 4 : 0) + (thumb ? 8 : 0)
    implicitWidth: 120
    // actual painted width (a whole number of pips), in logical px
    readonly property real barWidth: cv.width

    readonly property string _key: [frac, hot, on, width, pipH, count, ticks, thumb, Theme.dpr,
                                    FaceKit.instPipOff, FaceKit.instLit, FaceKit.instWarn, FaceKit.instLine].join("|")
    on_KeyChanged: cv.requestPaint()
    PxSnap { id: snp }
    // ROSE (PORT.md 3.3 meter): a reading is one carved groove with the ramp across its fill, not a run of pips. A counted
    // bar (signal strength, steps) keeps its cells and takes the ramp across the lit ones. A caller's copper (fans,
    // temperatures) and `hot` stay the heat ramp.
    readonly property bool ramp: !pb.hot && Qt.colorEqual(pb.on, FaceKit.instAcc)
    readonly property bool warm: pb.hot || Qt.colorEqual(pb.on, Theme.swaWeave) || Qt.colorEqual(pb.on, Theme.swaWeaveGlow)
    readonly property bool groove: Theme.rose && pb.count <= 0 && (pb.ramp || pb.warm)
    Loader { active: pb.groove && !Theme.mxBleed; visible: active; y: pb.thumb ? 4 : 0; width: pb.width; height: pb.pipH
        sourceComponent: RoseGroove { mx: Theme.mx; warm: pb.warm; slider: pb.thumb
            fillW: Math.round(width * Math.max(0, Math.min(1, pb.frac))) } }
    // 12-11 black from the glass: a white fade up to solid at the reading; hot = the whole fill at full strength
    MbBar { visible: pb.groove && Theme.mxBleed; y: pb.thumb ? 4 : 0; width: pb.width; height: pb.pipH; trackH: Math.min(4, pb.pipH); value: pb.frac; full: pb.hot; knob: pb.thumb; meter: pb.usage && !pb.thumb }
    Loader { active: pb.groove && pb.thumb && !Theme.mxBleed; visible: active; y: 4 + pb.pipH / 2 - 8; x: Math.round(Math.max(0, Math.min(pb.width - 16, pb.width * pb.frac - 8)))
        sourceComponent: RosePearl { } }

    Canvas {
        id: cv
        visible: !pb.groove
        property real d: Theme.dpr
        property int g: Math.max(1, Math.round(2 * d))
        property int pw0: Math.max(2, Math.round(3 * d))
        property int wdev: Math.round(pb.width * d)
        property int n: pb.count > 0 ? pb.count : Math.max(1, Math.floor((wdev + g) / (pw0 + g)))
        property int pw: pb.count > 0 ? Math.max(1, Math.max(2, Math.floor((wdev + g) / n)) - g) : pw0
        property int span: n * (pw + g) - g
        width: span / d
        height: pb.height
        canvasSize: Qt.size(Math.max(1, width), Math.max(1, pb.height))
        renderTarget: Canvas.Image
        antialiasing: false
        transform: Translate { x: snp.dx; y: snp.dy }
        onSpanChanged: requestPaint()
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d"); ctx.reset();
            ctx.scale(1 / d, 1 / d);
            var H = Math.round(pb.height * d), hw = Math.max(1, Math.round(d));
            var th = pb.thumb ? Math.round(4 * d) : 0, tk = pb.ticks ? Math.round(4 * d) : 0;
            var py = th, ph = H - th * 2 - tk;
            var L = Math.round(n * Math.max(0, Math.min(1, pb.frac)));
            var acc = pb.hot ? FaceKit.instWarn : pb.on, lit = pb.hot ? FaceKit.instWarn : FaceKit.instLit;
            for (var i = 0; i < n; ++i) {
                ctx.fillStyle = i < L ? (Theme.rose && pb.ramp ? Theme.swaRoseAt(L > 1 ? i / (L - 1) : 1) : i === L - 1 ? lit : acc) : FaceKit.instPipOff;
                ctx.fillRect(i * (pw + g), py, pw, ph);
            }
            if (pb.ticks) {
                ctx.fillStyle = FaceKit.instLine;
                for (var j = 0; j < n; j += 10)
                    ctx.fillRect(j * (pw + g), H - tk + hw, hw, tk - hw);
                ctx.fillRect(span - hw, H - tk + hw, hw, tk - hw);
            }
            if (pb.thumb) {
                var x = Math.max(0, Math.min(span - 1, Math.round(L * (pw + g) - g / 2 - hw)));
                var tw = Math.max(2, Math.round(2 * d));
                ctx.fillStyle = Theme.swaVoid; ctx.fillRect(x - hw, 0, tw + 2 * hw, H - tk);
                ctx.fillStyle = FaceKit.instLit; ctx.fillRect(x, 0, tw, H - tk);
                ctx.fillRect(x - hw, 0, tw + 2 * hw, Math.round(2 * d));
                ctx.fillRect(x - hw, H - tk - Math.round(2 * d), tw + 2 * hw, Math.round(2 * d));
            }
        }
    }
}
