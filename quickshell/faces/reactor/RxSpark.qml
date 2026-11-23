// REACTOR · the network trace (the mockup's spark() with a fill). A retained
// Canvas that repaints only when its samples change — never per frame.
import QtQuick
import "../.."

Canvas {
    id: sp
    property var samples: []
    property color stroke: FaceKit.l5
    property color fill: FaceKit.l0
    property real lw: 1.2
    renderStrategy: Canvas.Cooperative
    onSamplesChanged: requestPaint()
    onWidthChanged: requestPaint()
    onStrokeChanged: requestPaint()
    onPaint: {
        var ctx = getContext("2d");
        ctx.reset();
        var s = sp.samples || [], n = s.length;
        if (n < 2 || width < 8 || height < 4)
            return;
        var mx = 1;
        for (var i = 0; i < n; i++) mx = Math.max(mx, Number(s[i]));
        var step = (width - 1) / (n - 1);
        ctx.beginPath();
        for (var j = 0; j < n; j++) {
            var X = j * step, Y = height - 1 - (Number(s[j]) / mx) * (height - 2);
            if (j === 0) ctx.moveTo(X, Y); else ctx.lineTo(X, Y);
        }
        ctx.strokeStyle = sp.stroke;
        ctx.lineWidth = sp.lw;
        ctx.lineJoin = "round";
        ctx.stroke();
        ctx.lineTo(width - 1, height);
        ctx.lineTo(0, height);
        ctx.closePath();
        var g = ctx.createLinearGradient(0, 0, 0, height);
        g.addColorStop(0, Qt.rgba(sp.fill.r, sp.fill.g, sp.fill.b, 0.28));
        g.addColorStop(1, Qt.rgba(sp.fill.r, sp.fill.g, sp.fill.b, 0));
        ctx.fillStyle = g;
        ctx.fill();
    }
}
