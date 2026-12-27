// SetRead.qml - settings-hub-1211: ONE reading of a Settings hero (the Phone hub's Battery / Storage / Last backup
// tiles, for every page). A deep pool holding a tracked label, a quiet corner note, the value set large, and what the
// value looks like: a bar, an arc, a line of its history, or a few points. Words (not numbers) are set a size down and
// shrink to fit, so nothing is cut. An unknown value is a dash and `note` says why.
//   value / unit      "82" "%"        `words` forces the word size (default: worked out from the value)
//   frac              0..1 draws the bar (or the arc with `dial: true`); -1 = none
//   spark             [numbers]: its recent history as a line, oldest to newest (any unit; scaled to `sparkMax` or its own peak)
//   pips / pipsOn     a row of points, the first `pipsOn` solid
//   hot               it needs attention: the light at full strength and a small white tag (`hotText`)
import QtQuick
import QtQuick.Layouts
import "MbPaint.js" as Paint

Item {
    id: r
    property string label: ""
    property string corner: ""
    property string value: ""
    property string unit: ""
    property string note: ""
    property real frac: -1
    property bool dial: false
    property var spark: []
    property real sparkMax: 0
    property int pips: 0
    property int pipsOn: 0
    property bool hot: false
    property bool usage: false                   // T-0185: the bar says how much is used (a drive, memory, the processor): the one meter fill
    property string hotText: qsTr("CHECK")
    property bool links: false                   // it opens something: the pool answers the pointer and the keyboard
    signal tapped()
    readonly property bool known: r.value !== "" && r.value !== "—"
    readonly property bool longWords: r.words && r.value.length > 12      // "AMD Ryzen 7 260": two small lines, never cut
    property bool words: !/^[<~≈+\-−]?[0-9][0-9.,:×x\/ ]*$/.test(r.value)
    readonly property int pad: 12
    readonly property real inW: r.width - 2 * r.pad
    readonly property bool visual: r.frac >= 0 || (r.spark && r.spark.length > 1) || r.pips > 0
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.fillHeight: true
    implicitHeight: col.implicitHeight + 2 * r.pad
    Accessible.role: r.links ? Accessible.Button : Accessible.StaticText
    Accessible.name: r.label + ": " + (r.known ? r.value + (r.unit !== "" ? " " + r.unit : "") : qsTr("not known")) + (r.note !== "" ? ", " + r.note : "")
    activeFocusOnTab: r.links
    Keys.onReturnPressed: if (r.links) r.tapped()
    Keys.onEnterPressed: if (r.links) r.tapped()
    Keys.onSpacePressed: if (r.links) r.tapped()
    MbPool { anchors.fill: parent; kind: "deep"; plain: true; radius: Theme.r1; feather: Theme.mbRow; wear: false
        hover: r.links && hh.hovered; pressed: r.links && th.pressed; focused: r.links && r.activeFocus }
    HoverHandler { id: hh; enabled: r.links; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: th; enabled: r.links; onTapped: r.tapped() }

    Column {
        id: col
        x: r.pad; y: r.pad; width: r.inW
        spacing: 6
        Item {
            width: parent.width; height: 14
            MbT { id: lb; px: 9; tone: 2; track: 0.2; caps: true; font.weight: Font.Medium; text: r.label
                  width: Math.min(Math.ceil(implicitWidth), r.inW); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
            MbHot { visible: r.hot; text: r.hotText; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
            MbT { visible: !r.hot && text !== "" && lb.width + implicitWidth + 8 <= r.inW; px: 10; tone: 3; text: r.corner
                  anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
        }
        Item {
            width: parent.width; height: Math.round(40 * Theme.typeScale)
            Item {
                id: dialBox
                visible: r.dial && r.frac >= 0
                width: 36; height: 36; y: -1
                Canvas {
                    id: dc
                    anchors.fill: parent
                    antialiasing: true
                    property real v: Math.max(0, Math.min(1, r.frac))
                    onVChanged: requestPaint()
                    onVisibleChanged: requestPaint()
                    onPaint: {
                        var c = getContext("2d"); c.reset();
                        c.lineWidth = 2.4; c.strokeStyle = String(Theme.mbTrk); c.beginPath(); c.arc(18, 18, 15, 0, 2 * Math.PI); c.stroke();
                        var n = 48, a1 = 2 * Math.PI * dc.v;
                        for (var i = 0; i < n; i++) {
                            var t = (i + 1) / n, al = r.hot ? 1 : t < 0.55 ? 0.06 + 0.29 * t / 0.55 : 0.35 + 0.65 * (t - 0.55) / 0.45;
                            c.beginPath(); c.arc(18, 18, 15, -Math.PI / 2 + a1 * i / n, -Math.PI / 2 + a1 * (i + 1.05) / n, false);
                            c.strokeStyle = "rgba(255,255,255," + al + ")"; c.stroke();
                        }
                        c.beginPath(); c.arc(18 + 15 * Math.sin(a1), 18 - 15 * Math.cos(a1), 2.4, 0, 2 * Math.PI); c.fillStyle = "#FFFFFF"; c.fill();
                    }
                }
            }
            readonly property real x0: dialBox.visible ? 46 : 0
            Text {
                id: val
                x: parent.x0
                width: Math.min(Math.ceil(implicitWidth), r.inW - parent.x0 - (un.visible ? un.width + 4 : 0))
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: r.known ? r.value : "—"
                color: r.known ? Theme.mbW : Theme.mbT3
                font.family: Theme.fUiTitle
                font.weight: r.words ? Font.Normal : Font.Light
                font.pixelSize: Theme.typePx(!r.words ? 34 : r.longWords ? 13 : 17)
                wrapMode: r.longWords ? Text.WordWrap : Text.NoWrap; maximumLineCount: r.longWords ? 2 : 1
                font.features: ({ "tnum": 1 })
                fontSizeMode: r.longWords ? Text.FixedSize : Text.HorizontalFit; minimumPixelSize: Theme.typePx(12)
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            MbT { id: un; visible: r.known && r.unit !== ""; text: r.unit; px: 12; tone: 2; x: val.x + val.width + 4
                  y: Math.round(val.y + val.baselineOffset - baselineOffset) }
        }
        MbBar { visible: r.frac >= 0 && !r.dial; width: parent.width; height: 8; value: Math.max(0, Math.min(1, r.frac)); full: r.hot; trackH: 3; meter: r.usage }
        Canvas {
            id: sp
            visible: r.spark && r.spark.length > 1
            width: parent.width; height: 24
            antialiasing: true
            readonly property var data_: r.spark
            onData_Changed: requestPaint()
            onWidthChanged: requestPaint()
            onVisibleChanged: requestPaint()
            onPaint: {
                var c = getContext("2d"); c.reset();
                var d = r.spark || []; if (d.length < 2) return;
                var m = r.sparkMax, i;
                if (!(m > 0)) { m = 0; for (i = 0; i < d.length; i++) m = Math.max(m, Number(d[i]) || 0); }
                if (!(m > 0)) m = 1;
                var X = function (j) { return 1 + j * (sp.width - 6) / (d.length - 1); };
                var Y = function (j) { return sp.height - 3 - Math.max(0, Math.min(1, (Number(d[j]) || 0) / m)) * (sp.height - 7); };
                var g = c.createLinearGradient(0, 0, sp.width, 0);
                g.addColorStop(0, "rgba(255,255,255,0.12)"); g.addColorStop(0.55, "rgba(255,255,255,0.5)"); g.addColorStop(1, "#FFFFFF");
                // T-0218: the wine's light under the line, as every graph of the look has it
                var w = Theme.wineGraph, u = c.createLinearGradient(0, 0, 0, sp.height);
                u.addColorStop(0, Qt.rgba(w.r, w.g, w.b, 0.34)); u.addColorStop(1, Qt.rgba(w.r, w.g, w.b, 0));
                c.beginPath(); c.moveTo(X(0), sp.height); c.lineTo(X(0), Y(0));
                for (i = 0; i < d.length - 1; i++) { var ux = (X(i) + X(i + 1)) / 2; c.bezierCurveTo(ux, Y(i), ux, Y(i + 1), X(i + 1), Y(i + 1)); }
                c.lineTo(X(d.length - 1), sp.height); c.closePath(); c.fillStyle = u; c.fill();
                c.beginPath(); c.moveTo(X(0), Y(0));
                for (i = 0; i < d.length - 1; i++) { var mx = (X(i) + X(i + 1)) / 2; c.bezierCurveTo(mx, Y(i), mx, Y(i + 1), X(i + 1), Y(i + 1)); }
                c.lineWidth = 1.3; c.strokeStyle = g; c.stroke();
                c.beginPath(); c.arc(X(d.length - 1), Y(d.length - 1), 2.5, 0, 2 * Math.PI); c.fillStyle = "#FFFFFF"; c.fill();
            }
        }
        Row {
            visible: r.pips > 0
            height: 8; spacing: 6
            Repeater { model: Math.min(r.pips, 12); delegate: MbDot { required property int index; hollow: index >= r.pipsOn; anchors.verticalCenter: parent ? parent.verticalCenter : undefined } }
        }
        MbT {
            visible: r.note !== ""
            px: 11; tone: r.hot ? 1 : 2
            width: r.inW; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
            lineHeight: 1.12
            text: r.note
        }
    }
}
