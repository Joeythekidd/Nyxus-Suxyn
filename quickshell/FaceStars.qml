// Nyxus Suxyn — a seeded hard-point star field (widget themes, 2026-11-20).
//
// Painted ONCE per size / look into two retained Canvas layers (even and odd
// stars). The twinkle is the two layers' opacity breathing in counter-phase
// off the face's ambient clock — an opacity change per tick, never a
// repaint. A few "hard" stars carry the Headliner's cross flare.
import QtQuick

Item {
    id: field
    property int seed: 21
    property int count: 55
    property int hardN: 3
    property real t: 0
    property bool twinkle: true
    readonly property bool magma: FaceKit.magma

    function rng(seed) {
        var s = seed >>> 0;
        return function () {
            s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
            return s / 4294967296;
        };
    }
    function paintLayer(ctx, parity) {
        ctx.reset();
        var r = field.rng(field.seed);
        var txt = FaceKit.text, pk = FaceKit.l6;
        for (var i = 0; i < field.count; i++) {
            var sx = r() * width, sy = r() * height, z = 0.5 + r() * 0.9;
            var a0 = 0.2 + r() * 0.5;
            r(); r();
            if (i % 2 !== parity)
                continue;
            var hard = i < field.hardN;
            ctx.fillStyle = Qt.rgba((hard ? pk : txt).r, (hard ? pk : txt).g, (hard ? pk : txt).b, a0);
            ctx.fillRect(sx, sy, z, z);
            if (hard) {
                ctx.fillStyle = Qt.rgba(pk.r, pk.g, pk.b, a0 * 0.5);
                ctx.fillRect(sx - 4, sy + z / 2 - 0.4, 8 + z, 0.8);
                ctx.fillRect(sx + z / 2 - 0.4, sy - 4, 0.8, 8 + z);
            }
        }
    }
    Canvas {
        id: even
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        opacity: field.twinkle ? 0.82 + 0.18 * Math.sin(field.t * 1.3) : 1
        onPaint: field.paintLayer(getContext("2d"), 0)
    }
    Canvas {
        id: odd
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        opacity: field.twinkle ? 0.82 + 0.18 * Math.sin(field.t * 1.3 + 2.4) : 1
        onPaint: field.paintLayer(getContext("2d"), 1)
    }
    onMagmaChanged: { even.requestPaint(); odd.requestPaint(); }
    onSeedChanged: { even.requestPaint(); odd.requestPaint(); }
    onCountChanged: { even.requestPaint(); odd.requestPaint(); }
}
