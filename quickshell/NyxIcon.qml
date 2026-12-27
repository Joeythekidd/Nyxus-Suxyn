import QtQuick
import "NyxIcons.js" as Icons

// NyxIcon — one icon of the 88-glyph instrument set, HINTED per size.
// Painted by a Canvas at DEVICE resolution: stroke = max(1, floor(1.5 * size/24
// * dpr + 0.25)) device px, every point snapped to the pixel grid (odd stroke
// -> .5 centres), so a 16 px icon is crisp at 1x and 1.25x.
//   name    glyph name (Icons.names(); unknown -> "gear")
//   size    16 default (12/16/20/24 are the used sizes)
//   color   stroke / fill colour (follows text roles)
Item {
    id: ic
    property string name: "gear"
    property real size: 16
    property color color: FaceKit.text
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    readonly property real dpx: Theme.dpr
    PxSnap { id: snp }

    Canvas {
        id: cv
        anchors.fill: parent
        canvasSize: Qt.size(ic.size, ic.size)
        renderTarget: Canvas.Image
        antialiasing: false
        smooth: false
        transform: Translate { x: snp.dx; y: snp.dy }
        // T-0257: on a page that is built in pieces while hidden, the canvas is ready before it has a size. Qt's own first paint
        // is then empty, and for the size alone Qt asks again only where the canvas can be seen: the icon stayed blank.
        // (onWidthChanged comes too early for this: the canvas still has its old, empty window then.)
        onCanvasWindowChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var d = ic.dpx;
            ctx.scale(1 / d, 1 / d);          // canvas is scaled by the window dpr: draw in DEVICE px
            var k = Math.round(ic.size * d) / 24;
            ic._draw(ctx, k);
        }
    }
    onNameChanged: cv.requestPaint()
    onColorChanged: cv.requestPaint()
    onSizeChanged: cv.requestPaint()
    onDpxChanged: cv.requestPaint()

    function _draw(ctx, k) {
        var cmds = Icons.ICONS[ic.name] || Icons.ICONS["gear"];
        var w = Math.max(1, Math.floor(1.5 * k + 0.25));
        var odd = (w % 2) === 1;
        function sn(v) { return odd ? Math.round(v * k - 0.5) + 0.5 : Math.round(v * k); }
        ctx.lineWidth = w;
        ctx.strokeStyle = ic.color;
        ctx.fillStyle = ic.color;
        ctx.lineJoin = "miter";
        ctx.miterLimit = 3;
        ctx.lineCap = "square";
        for (var i = 0; i < cmds.length; ++i) {
            var t = cmds[i].split(" "), op = t[0], a = t.slice(1);
            if (op === "P" || op === "Z" || op === "F") {
                var pts = a.join(" ").split(" ").map(function (p) { return p.split(",").map(Number); });
                ctx.beginPath();
                for (var j = 0; j < pts.length; ++j) {
                    var X = op === "F" ? Math.round(pts[j][0] * k) : sn(pts[j][0]);
                    var Y = op === "F" ? Math.round(pts[j][1] * k) : sn(pts[j][1]);
                    if (j) ctx.lineTo(X, Y); else ctx.moveTo(X, Y);
                }
                if (op === "Z") { ctx.closePath(); ctx.stroke(); }
                else if (op === "F") { ctx.closePath(); ctx.fill(); }
                else ctx.stroke();
            } else if (op === "R" || op === "Q") {
                var n = a.map(Number);
                var X0 = sn(n[0]), Y0 = sn(n[1]), X1 = sn(n[0] + n[2]), Y1 = sn(n[1] + n[3]);
                var C = n[4] ? Math.max(1, Math.round(n[4] * k)) : 0;
                ctx.beginPath();
                if (op === "R") {
                    ctx.moveTo(X0 + C, Y0); ctx.lineTo(X1, Y0); ctx.lineTo(X1, Y1 - C);
                    ctx.lineTo(X1 - C, Y1); ctx.lineTo(X0, Y1); ctx.lineTo(X0, Y0 + C);
                } else {
                    ctx.moveTo(X0 + C, Y0); ctx.lineTo(X1 - C, Y0); ctx.lineTo(X1, Y0 + C);
                    ctx.lineTo(X1, Y1 - C); ctx.lineTo(X1 - C, Y1); ctx.lineTo(X0 + C, Y1);
                    ctx.lineTo(X0, Y1 - C); ctx.lineTo(X0, Y0 + C);
                }
                ctx.closePath(); ctx.stroke();
            } else if (op === "C" || op === "A") {
                var m = a.map(Number);
                var R = Math.max(1, Math.round(m[2] * k));
                ctx.beginPath();
                ctx.lineCap = "butt";
                if (op === "C") ctx.arc(sn(m[0]), sn(m[1]), R, 0, Math.PI * 2, false);
                else ctx.arc(sn(m[0]), sn(m[1]), R, m[3] * Math.PI / 180, m[4] * Math.PI / 180, false);
                ctx.stroke();
                ctx.lineCap = "square";
            } else if (op === "D") {
                var dd = a.map(Number);
                var s = w + 1;
                ctx.fillRect(Math.round(dd[0] * k - s / 2), Math.round(dd[1] * k - s / 2), s, s);
            }
        }
    }
}
