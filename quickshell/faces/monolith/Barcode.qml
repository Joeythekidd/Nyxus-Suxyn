// MONOLITH · the seeded barcode micro-detail. Painted once per look.
import QtQuick
import "../.."

Canvas {
    id: bc
    property int seed: 77
    property real span: 94
    width: span + 2; height: 12
    readonly property bool magma: FaceKit.magma
    onMagmaChanged: requestPaint()
    onPaint: {
        var ctx = getContext("2d");
        ctx.reset();
        var s = bc.seed >>> 0;
        function r() { s = (Math.imul(s, 1664525) + 1013904223) >>> 0; return s / 4294967296; }
        var c = FaceKit.keepL5;
        ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.35);
        for (var x = 0; x < bc.span; x += 2) {
            if (r() > 0.45)
                ctx.fillRect(x, 0, r() > 0.7 ? 2 : 1, 12);
        }
    }
}
