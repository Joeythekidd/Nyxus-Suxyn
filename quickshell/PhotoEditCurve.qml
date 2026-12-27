import QtQuick
import "PhotoEditMath.js" as M

// The tone curve of the Photos editor: a square where dark is left and light is right, what goes in along the bottom
// and what comes out up the side. Press on the line to put a point there and drag it; a double-click on a point, or
// dragging it well off the square, takes it away. The picture's own counts lie behind it (ed.histo). One channel at
// a time (ed.curveChan: all three, red, green, blue); the others show faintly where they are bent.
Item {
    id: cv
    required property var ed
    implicitHeight: Math.min(width, 240)
    readonly property string chan: cv.ed.curveChan
    readonly property var pts: cv.ed.curve[cv.chan]
    property int sel: -1                     // the point the keys move
    property int drag: -1
    readonly property real pad: 9
    readonly property real side: Math.max(10, Math.min(width, height) - 2 * cv.pad)
    readonly property real ox: (width - cv.side) / 2
    function px(x) { return cv.ox + x * cv.side; }
    function py(y) { return cv.pad + (1 - y) * cv.side; }
    function ux(x) { return (x - cv.ox) / cv.side; }
    function uy(y) { return 1 - (y - cv.pad) / cv.side; }
    function nearest(x, y) {
        var best = -1, d = 14 * 14;
        for (var i = 0; i < cv.pts.length; i++) {
            var dx = cv.px(cv.pts[i][0]) - x, dy = cv.py(cv.pts[i][1]) - y, q = dx * dx + dy * dy;
            if (q < d) { d = q; best = i; }
        }
        return best;
    }
    function take(i) { cv.ed.curve = M.removePoint(cv.ed.curve, cv.chan, i); cv.sel = -1; }
    onChanChanged: { cv.sel = -1; paper.requestPaint(); }
    onPtsChanged: paper.requestPaint()
    onSelChanged: paper.requestPaint()
    readonly property var histo: cv.ed.histo
    onHistoChanged: paper.requestPaint()
    readonly property color ink: Theme.swaTextValue
    readonly property color rule: Theme.swaSeam(Theme.aRule)
    onInkChanged: paper.requestPaint()
    // a colour as the canvas reads it (it does not read Qt's #aarrggbb)
    function css(c) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + c.a + ")"; }
    readonly property var tints: ({ m: cv.css(cv.ink), r: "#e5484d", g: "#3fb65a", b: "#3f6ff0" })

    activeFocusOnTab: true
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Tone curve")
    Accessible.description: qsTr("%1 points. Arrow keys move the chosen point, comma and full stop choose another, Delete takes it away.").arg(cv.pts.length)
    Keys.onPressed: function (e) {
        var n = cv.pts.length, step = (e.modifiers & Qt.ShiftModifier) ? 0.05 : 0.01, p;
        if (e.key === Qt.Key_Comma || e.key === Qt.Key_Period) { cv.sel = cv.sel < 0 ? 0 : (cv.sel + (e.key === Qt.Key_Period ? 1 : n - 1)) % n; e.accepted = true; return; }
        if (cv.sel < 0 || cv.sel >= n) return;
        p = cv.pts[cv.sel];
        if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { cv.take(cv.sel); e.accepted = true; }
        else if (e.key === Qt.Key_Up) { cv.ed.curve = M.movePoint(cv.ed.curve, cv.chan, cv.sel, p[0], p[1] + step); e.accepted = true; }
        else if (e.key === Qt.Key_Down) { cv.ed.curve = M.movePoint(cv.ed.curve, cv.chan, cv.sel, p[0], p[1] - step); e.accepted = true; }
        else if (e.key === Qt.Key_Left) { cv.ed.curve = M.movePoint(cv.ed.curve, cv.chan, cv.sel, p[0] - step, p[1]); e.accepted = true; }
        else if (e.key === Qt.Key_Right) { cv.ed.curve = M.movePoint(cv.ed.curve, cv.chan, cv.sel, p[0] + step, p[1]); e.accepted = true; }
    }

    Rectangle {
        x: cv.ox; y: cv.pad; width: cv.side; height: cv.side
        radius: Theme.r1
        color: Theme.soften(Theme.swaWashInk, 0.06)
        border.width: cv.activeFocus ? 2 : Theme.hair
        border.color: cv.activeFocus ? Theme.swaAccInk : cv.rule
    }
    Canvas {
        id: paper
        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d"), s = cv.side, i, x;
            ctx.clearRect(0, 0, width, height);
            // the picture's counts for this channel, faint
            var hs = cv.histo ? (cv.chan === "m" ? cv.histo.l : cv.histo[cv.chan]) : null;
            if (hs) {
                var top = 1;
                for (i = 1; i < 63; i++) if (hs[i] > top) top = hs[i];
                ctx.beginPath();
                ctx.moveTo(cv.px(0), cv.py(0));
                for (i = 0; i < 64; i++) ctx.lineTo(cv.px((i + 0.5) / 64), cv.py(Math.min(1, Math.sqrt(hs[i] / top)) * 0.98));
                ctx.lineTo(cv.px(1), cv.py(0));
                ctx.closePath();
                ctx.globalAlpha = 0.16;
                ctx.fillStyle = cv.tints[cv.chan];
                ctx.fill();
                ctx.globalAlpha = 1;
            }
            // quarters, and the straight line a flat curve is
            ctx.strokeStyle = cv.css(cv.rule);
            ctx.lineWidth = 1;
            ctx.beginPath();
            for (i = 1; i < 4; i++) {
                ctx.moveTo(Math.round(cv.px(i / 4)) + 0.5, cv.py(1)); ctx.lineTo(Math.round(cv.px(i / 4)) + 0.5, cv.py(0));
                ctx.moveTo(cv.px(0), Math.round(cv.py(i / 4)) + 0.5); ctx.lineTo(cv.px(1), Math.round(cv.py(i / 4)) + 0.5);
            }
            ctx.moveTo(cv.px(0), cv.py(0)); ctx.lineTo(cv.px(1), cv.py(1));
            ctx.stroke();
            function line(pts, colour, wide, alpha) {
                ctx.beginPath();
                for (var j = 0; j <= 96; j++) {
                    var u = j / 96, v = M.evalCurve(pts, u);
                    if (j === 0) ctx.moveTo(cv.px(u), cv.py(v)); else ctx.lineTo(cv.px(u), cv.py(v));
                }
                ctx.globalAlpha = alpha; ctx.strokeStyle = colour; ctx.lineWidth = wide; ctx.lineJoin = "round"; ctx.stroke(); ctx.globalAlpha = 1;
            }
            for (i = 0; i < 4; i++) {
                var c = M.CHANNELS[i];
                if (c !== cv.chan && !M.straight(cv.ed.curve[c])) line(cv.ed.curve[c], cv.tints[c], 1.5, 0.45);
            }
            line(cv.pts, cv.tints[cv.chan], 2.2, 1);
            for (i = 0; i < cv.pts.length; i++) {
                x = cv.px(cv.pts[i][0]);
                var y = cv.py(cv.pts[i][1]), on = i === cv.sel || i === cv.drag;
                ctx.beginPath(); ctx.arc(x, y, on ? 6 : 4.5, 0, 2 * Math.PI);
                ctx.fillStyle = on ? cv.css(Theme.swaAccInk) : cv.tints[cv.chan]; ctx.fill();
                ctx.lineWidth = 1.5; ctx.strokeStyle = "rgba(0,0,0,0.55)"; ctx.stroke();
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.CrossCursor
        preventStealing: true
        onPressed: function (m) {
            cv.forceActiveFocus();
            var i = cv.nearest(m.x, m.y);
            if (i < 0) {
                var x = cv.ux(m.x), y = cv.uy(m.y);
                if (x < 0 || x > 1 || y < -0.05 || y > 1.05) return;
                var r = M.addPoint(cv.ed.curve, cv.chan, x, y);
                if (!r) return;
                cv.ed.curve = r.curve;
                i = r.index;
            }
            cv.sel = i; cv.drag = i;
        }
        onPositionChanged: function (m) {
            if (cv.drag < 0) return;
            cv.ed.curve = M.movePoint(cv.ed.curve, cv.chan, cv.drag, cv.ux(m.x), cv.uy(m.y));
        }
        onReleased: function (m) {
            var i = cv.drag;
            cv.drag = -1;
            // let go well off the square: the point is taken away (the two ends only go back to their corners on a double-click)
            if (i > 0 && i < cv.pts.length - 1 && (m.y < cv.pad - 28 || m.y > cv.pad + cv.side + 28)) cv.take(i);
            paper.requestPaint();
        }
        onDoubleClicked: function (m) { var i = cv.nearest(m.x, m.y); if (i >= 0) cv.take(i); }
    }
}
