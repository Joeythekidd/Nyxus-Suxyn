pragma ComponentBehavior: Bound
import QtQuick

// The histogram of the picture AS IT STANDS NOW in the Photos editor, live while a slider moves: the drawing of it. The
// counts (ed.histo) are made by PhotoEditCount.qml, which the window keeps: this panel comes and goes with the editor.
Item {
    id: scope
    required property var ed
    implicitHeight: 72

    // ── the drawing ──
    readonly property var histo: scope.ed.histo
    onHistoChanged: view.requestPaint()
    readonly property color ink: Theme.swaTextValue
    onInkChanged: view.requestPaint()
    // a colour as the canvas reads it (it does not read Qt's #aarrggbb)
    function css(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + (a === undefined ? c.a : a) + ")"; }
    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaWashInk, 0.06)
        border.width: Theme.hair
        border.color: Theme.swaSeam(Theme.aRule)
    }
    Canvas {
        id: view
        anchors.fill: parent
        anchors.margins: 4
        onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d"), w = width, h = height, hs = scope.histo;
            ctx.clearRect(0, 0, w, h);
            if (!hs) return;
            var top = 1, i, lists = [hs.r, hs.g, hs.b, hs.l];
            for (var k = 0; k < 4; k++) for (i = 1; i < 63; i++) if (lists[k][i] > top) top = lists[k][i];   // the two ends do not set the height
            function shape(a) {
                ctx.beginPath();
                ctx.moveTo(0, h);
                for (var j = 0; j < 64; j++) ctx.lineTo((j + 0.5) / 64 * w, h - Math.min(1, Math.sqrt(a[j] / top)) * (h - 1));
                ctx.lineTo(w, h);
                ctx.closePath();
            }
            ctx.globalCompositeOperation = "lighter";
            var tints = ["rgba(229,72,77,0.42)", "rgba(63,182,90,0.42)", "rgba(63,111,240,0.5)"];
            for (k = 0; k < 3; k++) { shape(lists[k]); ctx.fillStyle = tints[k]; ctx.fill(); }
            ctx.globalCompositeOperation = "source-over";
            shape(hs.l);
            ctx.strokeStyle = scope.css(scope.ink, 0.7);
            ctx.lineWidth = 1;
            ctx.stroke();
        }
    }
    // the two ends: lit when a part of the picture is crushed (left) or burnt out (right)
    Repeater {
        model: 2
        delegate: Rectangle {
            id: end
            required property int index
            readonly property real part: scope.histo ? (end.index === 0 ? scope.histo.low : scope.histo.high) : 0
            visible: end.part > 0.002
            x: end.index === 0 ? 6 : scope.width - end.width - 6
            y: 6
            width: 7; height: 7; radius: 3.5
            color: end.index === 0 ? "#3f6ff0" : "#e5484d"
        }
    }
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Histogram")
    Accessible.description: !scope.histo ? "" : qsTr("%1% burnt out, %2% crushed").arg(Math.round(scope.histo.high * 1000) / 10).arg(Math.round(scope.histo.low * 1000) / 10)
}
