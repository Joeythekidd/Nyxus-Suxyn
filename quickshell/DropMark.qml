// Nyxus Suxyn - the plain weather mark of the top sheet (T-0248). Its own file: the band and
// the sheet both draw it, and a bound inline component cannot be lent across files.
import QtQuick
Item {
        id: wm
        property string kind: "clouds"
        property bool day: true
        property real sz: 26
        property color ink: Theme.swText
        property color sub: Theme.swBody
        width: sz; height: sz
        Canvas {
            id: wmCanvas
            anchors.fill: parent
            Connections {
                target: wm
                function onKindChanged() { wmCanvas.requestPaint(); }
                function onDayChanged() { wmCanvas.requestPaint(); }
            }
            property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var w = width, h = height, cx = w * 0.5, cy = h * 0.5, r = w * 0.26;
                ctx.lineWidth = Math.max(1.4, w * 0.065);
                ctx.lineCap = "round"; ctx.lineJoin = "round";
                var sunC = wm.day ? wm.ink : wm.sub;
                function sun(ox, oy, rr) {
                    ctx.strokeStyle = sunC; ctx.fillStyle = sunC;
                    ctx.beginPath(); ctx.arc(ox, oy, rr, 0, Math.PI * 2); ctx.stroke();
                    for (var i = 0; i < 8; i++) {
                        var a = i * Math.PI / 4;
                        ctx.beginPath();
                        ctx.moveTo(ox + Math.cos(a) * rr * 1.5, oy + Math.sin(a) * rr * 1.5);
                        ctx.lineTo(ox + Math.cos(a) * rr * 2.1, oy + Math.sin(a) * rr * 2.1);
                        ctx.stroke();
                    }
                }
                function moon(ox, oy, rr) {
                    ctx.fillStyle = sunC;
                    ctx.beginPath(); ctx.arc(ox, oy, rr, 0, Math.PI * 2); ctx.fill();
                    ctx.fillStyle = Qt.rgba(0, 0, 0, 1);
                    ctx.globalCompositeOperation = "destination-out";
                    ctx.beginPath(); ctx.arc(ox + rr * 0.6, oy - rr * 0.35, rr, 0, Math.PI * 2); ctx.fill();
                    ctx.globalCompositeOperation = "source-over";
                }
                function cloud(ox, oy, s) {
                    ctx.fillStyle = wm.ink;
                    ctx.beginPath();
                    ctx.arc(ox - s * 0.6, oy, s * 0.55, 0, Math.PI * 2);
                    ctx.arc(ox + s * 0.1, oy - s * 0.25, s * 0.7, 0, Math.PI * 2);
                    ctx.arc(ox + s * 0.8, oy, s * 0.55, 0, Math.PI * 2);
                    ctx.rect(ox - s * 1.1, oy, s * 2.0, s * 0.7);
                    ctx.fill();
                }
                function drops(ox, oy, n, col) {
                    ctx.strokeStyle = col;
                    for (var i = 0; i < n; i++) {
                        var x = ox - w * 0.18 + i * (w * 0.36 / Math.max(1, n - 1));
                        ctx.beginPath(); ctx.moveTo(x, oy); ctx.lineTo(x - w * 0.04, oy + h * 0.16); ctx.stroke();
                    }
                }
                var k = wm.kind;
                if (k === "clear") { wm.day ? sun(cx, cy, r) : moon(cx, cy, r * 1.25); }
                else if (k === "partly") { (wm.day ? sun : moon)(cx - w * 0.16, cy - h * 0.14, r * 0.8); cloud(cx + w * 0.06, cy + h * 0.08, w * 0.17); }
                else if (k === "fog") {
                    cloud(cx, cy - h * 0.08, w * 0.19); ctx.strokeStyle = wm.sub;
                    for (var i = 0; i < 3; i++) { var yy = cy + h * 0.18 + i * h * 0.12; ctx.beginPath(); ctx.moveTo(cx - w * 0.22, yy); ctx.lineTo(cx + w * 0.22, yy); ctx.stroke(); }
                }
                else if (k === "rain" || k === "heavyrain" || k === "drizzle" || k === "sleet") { cloud(cx, cy - h * 0.1, w * 0.18); drops(cx, cy + h * 0.24, k === "drizzle" ? 2 : 4, Theme.soften(Theme.swPrime, 0.9)); }
                else if (k === "snow") {
                    cloud(cx, cy - h * 0.1, w * 0.18); ctx.fillStyle = wm.sub;
                    for (var i = 0; i < 3; i++) { var x = cx - w * 0.16 + i * w * 0.16; ctx.beginPath(); ctx.arc(x, cy + h * 0.26, w * 0.03, 0, Math.PI * 2); ctx.fill(); }
                }
                else if (k === "storm") { cloud(cx, cy - h * 0.1, w * 0.18); ctx.fillStyle = Theme.swGoldGlow; ctx.beginPath(); ctx.moveTo(cx, cy + h * 0.08); ctx.lineTo(cx - w * 0.08, cy + h * 0.28); ctx.lineTo(cx + w * 0.01, cy + h * 0.28); ctx.lineTo(cx - w * 0.06, cy + h * 0.46); ctx.lineTo(cx + w * 0.12, cy + h * 0.2); ctx.lineTo(cx + w * 0.02, cy + h * 0.2); ctx.closePath(); ctx.fill(); }
                else if (k === "wind") { ctx.strokeStyle = wm.ink; for (var i = 0; i < 3; i++) { var yy = cy - h * 0.14 + i * h * 0.16; ctx.beginPath(); ctx.moveTo(cx - w * 0.24, yy); ctx.lineTo(cx + w * 0.12, yy); ctx.arc(cx + w * 0.12, yy + w * 0.06, w * 0.06, -Math.PI / 2, Math.PI / 2, false); ctx.lineTo(cx - w * 0.06, yy + w * 0.12); ctx.stroke(); } }
                else { cloud(cx, cy, w * 0.2); }           // clouds / overcast
            }
            Component.onCompleted: requestPaint()
        }
    }