pragma ComponentBehavior: Bound
// ClockDial.qml - clock-dial-1212: the Clock app's centre-piece, one watch face for every page that counts time.
//
// A bezel of sixty ticks, a thin track, and the light running clockwise from twelve: a timer's time left, a
// stopwatch's second hand, a focus block's progress, or the length being set. It is the kit's gauge (MbPaint: white
// builds toward the reading and ends in a white point), turned into a full circle. `tone` "hot" / "bad" lets the
// white turn the colour toward the tip (a timer's last minute, its last ten seconds). `marks` are short strokes
// outside the track (laps). With `settable` the ring is a control: press or drag anywhere on it, or use the arrow
// keys, and `turned(f)` says where (0..1 of the circle); `tapped()` is a click in the middle.
// What stands in the middle (the digits, a label) is the caller's: children land there, centred.
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: dial
    property real frac: 0
    property var marks: []
    property string tone: "plain"       // plain | hot | bad
    property bool dim: false            // paused / stopped
    property bool settable: false
    property bool tip: false            // show the point at twelve even when nothing is lit (a ring to take hold of)
    property int ticks: 60
    property int majors: 12
    property int steps: 600             // how finely the arc follows `frac` (a running clock repaints this often per turn)
    property string label: ""           // what a screen reader calls it
    property bool byPointer: false      // taken hold of with the pointer: the second ring is the keyboard's alone
    onActiveFocusChanged: if (!dial.activeFocus) dial.byPointer = false
    signal turned(real f)
    signal tapped()
    default property alias content: centre.data

    readonly property real size: Math.floor(Math.min(dial.width, dial.height))
    readonly property real _q: Math.round(Math.max(0, Math.min(1, dial.frac)) * dial.steps) / dial.steps
    readonly property int _lit: Math.floor(dial._q * dial.ticks + 1e-6)
    readonly property var _k: ({ trk: Theme.mbTrk, hot: Theme.lmHot, bad: Theme.lmBad, blend: Theme.lmTwoTone ? [Theme.lmBlendFrom, Theme.lmBlendTo] : null,
                                 arc: Theme.mbArcFade, at: Theme.mbFadeAt })

    Canvas {
        id: bezel
        anchors.centerIn: parent
        width: dial.size; height: dial.size
        property int lit: dial._lit; onLitChanged: requestPaint()
        property bool dim: dial.dim; onDimChanged: requestPaint()
        property var marks: dial.marks; onMarksChanged: requestPaint()
        property var k: dial._k; onKChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: { var g = getContext("2d"); g.reset();
            MbPaint.dialBezel(g, width, { frac: dial._q, ticks: dial.ticks, majors: dial.majors, dim: dial.dim, marks: dial.marks }, dial._k); }
    }
    Canvas {
        id: arc
        anchors.fill: bezel
        property real q: dial._q; onQChanged: requestPaint()
        property string tone: dial.tone; onToneChanged: requestPaint()
        property bool dim: dial.dim; onDimChanged: requestPaint()
        property bool tip: dial.tip; onTipChanged: requestPaint()
        property var k: dial._k; onKChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: { var g = getContext("2d"); g.reset();
            MbPaint.dialArc(g, width, { frac: dial._q, tone: dial.tone, dim: dial.dim, tip: dial.tip }, dial._k); }
    }

    // the middle: the caller's digits and words
    Item {
        id: centre
        anchors.centerIn: bezel
        width: Math.round(dial.size * 0.60); height: width
    }

    // keyboard focus: a ring just outside the face
    Rectangle { visible: dial.activeFocus && dial.settable && !dial.byPointer; anchors.centerIn: bezel; width: dial.size + 6; height: width; radius: width / 2
        color: "transparent"; border.width: 1; border.color: Theme.mbA(0.8) }

    activeFocusOnTab: dial.settable
    Accessible.role: dial.settable ? Accessible.Dial : Accessible.Indicator
    Accessible.name: dial.label
    Keys.onPressed: function (ev) {
        if (!dial.settable) return;
        var d = ev.key === Qt.Key_Right || ev.key === Qt.Key_Up ? 1 : ev.key === Qt.Key_Left || ev.key === Qt.Key_Down ? -1 : 0;
        if (d === 0) return;
        dial.byPointer = false;
        var big = (ev.modifiers & Qt.ShiftModifier) ? 5 : 1;
        dial.turned(Math.max(0, Math.min(1, Math.round(dial.frac * dial.ticks) / dial.ticks + d * big / dial.ticks)));
        ev.accepted = true;
    }

    MouseArea {
        id: ma
        anchors.fill: bezel
        hoverEnabled: dial.settable
        preventStealing: true
        property bool onRing: false
        function where(mx, my) {                    // { r: distance from the middle as a share of the radius, f: 0..1 clockwise from twelve }
            var c = bezel.width / 2, dx = mx - c, dy = my - c;
            var f = Math.atan2(dx, -dy) / (2 * Math.PI);
            return { r: Math.sqrt(dx * dx + dy * dy) / c, f: f < 0 ? f + 1 : f };
        }
        cursorShape: dial.settable && ma.containsMouse && ma.where(ma.mouseX, ma.mouseY).r > 0.62 ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: function (m) {
            var w = ma.where(m.x, m.y);
            ma.onRing = dial.settable && w.r > 0.62 && w.r < 1.06;
            if (ma.onRing) { dial.byPointer = true; dial.forceActiveFocus(); dial.turned(w.f); }
            else if (w.r > 1.06) m.accepted = false;
        }
        onPositionChanged: function (m) { if (ma.pressed && ma.onRing) dial.turned(ma.where(m.x, m.y).f); }
        onClicked: function (m) { if (!ma.onRing && ma.where(m.x, m.y).r <= 0.62) dial.tapped(); }
        onReleased: ma.onRing = false
        onCanceled: ma.onRing = false
    }
}
