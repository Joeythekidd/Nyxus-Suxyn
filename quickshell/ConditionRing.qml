pragma ComponentBehavior: Bound
// ConditionRing.qml - cond-ring-1212: Condition's centre-piece. One ring, one segment for each board (Protection,
// Updates, Backup, Health, Stability, Security): a real count, never a score. A board that is fine is a segment of
// plain white light; a board that needs you is white turning the hot colour along its own length (two-tone-1212);
// a board still being read is only its track. Point at a segment and the middle names the board and its reading;
// click it and that board opens. With nothing pointed at, the middle is the count: "4" over "of 6 fine".
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: cr
    property var boards: []             // [{ head, ok, reading }]
    property bool checked: false        // false while the first check is still running
    property int hot: -1                // the segment pointed at
    property int point: -1              // a segment lit from outside (its board's card is pointed at)
    readonly property int shown: cr.hot >= 0 ? cr.hot : cr.point
    signal opened(int index)

    readonly property int n: cr.boards.length
    readonly property int fine: { var c = 0; for (var i = 0; i < cr.n; i++) if (cr.boards[i].ok) c++; return c; }
    readonly property real size: Math.floor(Math.min(cr.width, cr.height))
    implicitWidth: 176; implicitHeight: 176

    Accessible.role: Accessible.Indicator
    Accessible.name: cr.checked ? qsTr("%1 of %2 boards are fine").arg(cr.fine).arg(cr.n) : qsTr("Checking")

    Canvas {
        id: cv
        anchors.centerIn: parent
        width: cr.size; height: cr.size
        property var boards: cr.boards; onBoardsChanged: requestPaint()
        property bool checked: cr.checked; onCheckedChanged: requestPaint()
        property int hot: cr.shown; onHotChanged: requestPaint()
        property color hotInk: Theme.lmHot; onHotInkChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset();
            if (cr.n < 1) return;
            var S = width, c = S / 2, u = S / 176, R = c - 10 * u, T = 2 * Math.PI, gap = 0.11, hc = Theme.lmHot;
            var two = Theme.lmTwoTone, f0 = Theme.lmBlendFrom, f1 = Theme.lmBlendTo;
            for (var i = 0; i < cr.n; i++) {
                var a0 = -Math.PI / 2 + i * T / cr.n + gap / 2, a1 = a0 + T / cr.n - gap, b = cr.boards[i], lit = cr.shown === i;
                g.lineCap = "round"; g.lineWidth = (lit ? 7 : 5) * u;
                g.strokeStyle = MbPaint.css(Theme.mbTrk, 1); g.beginPath(); g.arc(c, c, R, a0, a1); g.stroke();
                if (!cr.checked || String(b.reading) === "…") continue;
                if (b.ok) {
                    g.strokeStyle = MbPaint.white(lit ? 1 : 0.90); g.beginPath(); g.arc(c, c, R, a0, a1); g.stroke();
                } else if (two) {
                    var m = 14; g.lineCap = "butt";
                    for (var j = 0; j < m; j++) {
                        var tj = (j + 0.5) / m, s = Math.max(0, Math.min(1, (tj - f0) / (f1 - f0))); s = s * s * (3 - 2 * s);
                        g.strokeStyle = "rgba(" + Math.round(255 + (hc.r * 255 - 255) * s) + "," + Math.round(255 + (hc.g * 255 - 255) * s) + "," + Math.round(255 + (hc.b * 255 - 255) * s) + ",1)";
                        g.beginPath(); g.arc(c, c, R, a0 + (a1 - a0) * j / m, a0 + (a1 - a0) * Math.min(1, (j + 1.08) / m)); g.stroke();
                    }
                    g.lineCap = "round";
                    g.strokeStyle = MbPaint.white(1); g.beginPath(); g.arc(c, c, R, a0, a0 + 0.001); g.stroke();
                    g.strokeStyle = MbPaint.css(hc, 1); g.beginPath(); g.arc(c, c, R, a1 - 0.001, a1); g.stroke();
                } else {
                    g.strokeStyle = MbPaint.css(hc, 1); g.beginPath(); g.arc(c, c, R, a0, a1); g.stroke();
                }
            }
        }
    }

    // the middle: the count, or the board pointed at
    Column {
        anchors.centerIn: cv
        width: Math.round(cr.size * 0.62)
        spacing: Theme.s1
        MbT { visible: cr.shown >= 0; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
              px: 10.5; tone: 2; track: 0.14; caps: true; text: cr.shown >= 0 && cr.shown < cr.n ? String(cr.boards[cr.shown].head) : "" }
        MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; tone: 0; font.weight: Font.Light
              px: cr.shown >= 0 ? Math.round(cr.size * 0.105) : Math.round(cr.size * 0.27)
              text: cr.shown >= 0 && cr.shown < cr.n ? String(cr.boards[cr.shown].reading) : (cr.checked ? String(cr.fine) : "…") }
        MbT { visible: cr.shown < 0; width: parent.width; horizontalAlignment: Text.AlignHCenter; px: 11.5; tone: 2
              text: cr.checked ? qsTr("of %1 fine").arg(cr.n) : qsTr("checking") }
        MbT { visible: cr.shown >= 0; width: parent.width; horizontalAlignment: Text.AlignHCenter; px: 11; tone: 3
              text: cr.shown >= 0 && cr.shown < cr.n ? (cr.boards[cr.shown].ok ? qsTr("fine · open") : qsTr("needs you · open")) : "" }
    }

    MouseArea {
        anchors.fill: cv
        hoverEnabled: true
        cursorShape: cr.hot >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        function seg(mx, my) {
            var c = cv.width / 2, dx = mx - c, dy = my - c, r = Math.sqrt(dx * dx + dy * dy) / c;
            if (r < 0.66 || r > 1.04 || cr.n < 1) return -1;
            var f = Math.atan2(dx, -dy) / (2 * Math.PI); if (f < 0) f += 1;
            return Math.min(cr.n - 1, Math.floor(f * cr.n));
        }
        onPositionChanged: function (m) { cr.hot = seg(m.x, m.y); }
        onExited: cr.hot = -1
        onClicked: function (m) { var i = seg(m.x, m.y); if (i >= 0) cr.opened(i); }
    }
}
