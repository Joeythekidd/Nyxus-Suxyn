pragma ComponentBehavior: Bound
// CalTrend.qml - T-0265: how full the days are, as one thin line that ends its lived part in a bright dot.
//
// One point per value, joined by straight lines: nothing is smoothed, rounded up or filled in. What is over is the line's
// light, what is still ahead is the same line fainter; the dot stands on today, or there is no dot (`now` < 0: today is
// not in it). A line of nothing but zeros is a flat hairline.
// A value of null is a day nobody has read: the line, its dot and the hairline under it are left out there (T-0276), so that
// it never looks like a 0.
import QtQuick
import QtQuick.Shapes

Item {
    id: tr
    property var values: []
    property int now: -1
    property int sel: -1                                      // the chosen day: a short mark under the line
    readonly property int n: tr.values.length
    readonly property real most: { var m = 0; for (var i = 0; i < tr.n; i++) m = Math.max(m, Number(tr.values[i]) || 0); return m; }
    readonly property int pad: 5
    function xAt(i) { return tr.n < 2 ? tr.width / 2 : tr.pad + i * (tr.width - 2 * tr.pad) / (tr.n - 1); }
    function yAt(i) { return tr.height - tr.pad - (tr.most > 0 ? (Number(tr.values[i]) || 0) / tr.most * (tr.height - 2 * tr.pad) : 0); }
    function has(i) { return i >= 0 && i < tr.n && tr.values[i] !== null && tr.values[i] !== undefined; }
    // the first unbroken stretch of read days (they are read as one stretch)
    readonly property int from: { for (var i = 0; i < tr.n; i++) if (tr.has(i)) return i; return tr.n; }
    readonly property int upto: { var i = tr.from; while (tr.has(i + 1)) i++; return i; }
    function path(a, b) { var out = []; for (var i = Math.max(tr.from, a); i <= Math.min(tr.upto, tr.n - 1, b); i++) out.push(Qt.point(tr.xAt(i), tr.yAt(i))); return out; }
    readonly property int cut: tr.now < 0 ? tr.n - 1 : Math.min(tr.now, tr.n - 1)
    Rectangle { visible: tr.from < tr.n; x: tr.xAt(tr.from); y: tr.height - tr.pad + 2; width: tr.xAt(tr.upto) - x; height: 1; color: Theme.soften(Theme.wineLine, 0.6) }
    Shape {
        anchors.fill: parent
        visible: tr.upto > tr.from && tr.from < tr.n && tr.width > 20
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 1.25; strokeColor: Theme.soften(Theme.wineGraph, 0.55); fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline { path: tr.path(tr.cut, tr.n - 1) }
        }
        ShapePath {
            strokeWidth: 1.5; strokeColor: tr.now < 0 ? Theme.wineGraph : Theme.swaTextSoft; fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline { path: tr.path(0, tr.cut) }
        }
    }
    Rectangle {
        visible: tr.sel >= 0 && tr.sel < tr.n
        x: Math.round(tr.xAt(tr.sel)) - 3; y: tr.height - tr.pad + 1; width: 7; height: 3; radius: 1.5; antialiasing: true; color: Theme.swaTextValue
    }
    Rectangle {
        visible: tr.has(tr.now)
        x: Math.round(tr.xAt(tr.now)) - 2.5; y: Math.round(tr.yAt(tr.now)) - 2.5; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.swaIcePrime
        Rectangle { anchors.centerIn: parent; width: 11; height: 11; radius: 5.5; antialiasing: true; color: Theme.soften(Theme.swaIcePrime, 0.18) }
    }
}
