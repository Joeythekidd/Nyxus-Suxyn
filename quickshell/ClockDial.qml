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
//
// THE SECOND HAND (t0080). `second` (0..60, -1 = none) stands a white hand in the band of ticks, and the ticks it has just
// passed stay lit for a few seconds: the light builds toward it, like every reading. A clock or a countdown STEPS: the
// hand moves once a second and settles, and the point at the reading beats once with it. A stopwatch (`sweep`) GLIDES:
// the hand and the point follow every reading they are given, while the arc behind them is repainted ten times a
// second; a reset flies it back to twelve. All of it is turned by the scene graph: a tick of the hand paints nothing.
// Under Reduce motion the hand stands on the whole second and nothing glides, settles, flies back or beats.
import QtQuick
import QtQuick.Shapes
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
    property real second: -1            // where the second hand stands, 0..60 clockwise from twelve; -1 = there is none
    property bool sweep: false          // it glides with `second` (a stopwatch); otherwise it steps once a second
    property bool byPointer: false      // taken hold of with the pointer: the second ring is the keyboard's alone
    property bool deep: false           // T-0145: a face that is its page's centre-piece stands in a pool of the white light, and its rim catches it
    onActiveFocusChanged: if (!dial.activeFocus) dial.byPointer = false
    signal turned(real f)
    signal tapped()
    default property alias content: centre.data

    readonly property real size: Math.floor(Math.min(dial.width, dial.height))
    readonly property real _q: Math.round(Math.max(0, Math.min(1, dial._still ? dial._sec / 60 : dial.frac)) * dial.steps) / dial.steps
    readonly property int _lit: Math.floor(dial._q * dial.ticks + 1e-6)
    readonly property var _k: ({ trk: Theme.mbTrk, hot: Theme.lmHot, bad: Theme.lmBad, blend: Theme.lmTwoTone ? [Theme.lmBlendFrom, Theme.lmBlendTo] : null,
                                 arc: Theme.mbArcFade, at: Theme.mbFadeAt })
    // the second hand: the whole second it is in, whether it glides, and the painter's own measures (MbPaint.dialR)
    readonly property int _sec: dial.second < 0 ? -1 : Math.floor(dial.second + 1e-6) % 60
    readonly property bool _glides: dial.sweep && dial.second >= 0 && !Theme.stillMotion
    readonly property bool _still: dial.sweep && dial.second >= 0 && Theme.stillMotion      // Reduce motion: a stopwatch's light moves by whole seconds too
    readonly property real _u: dial.size / 240
    readonly property real _r: dial.size / 2 - 13 * dial._u - 2
    readonly property color _light: dial.dim ? Theme.mbA(0.6) : Theme.mbW
    property real _glide: 0             // degrees. Written only here: it follows `second`, but a reset (a jump to nothing) swings back
    readonly property real _angle: dial._glides ? dial._glide : dial._sec * 6
    function _follow() {
        if (!dial._glides) return;
        if (dial.second < 0.001 && dial._glide > 6 && dial._glide < 354 && dial.visible) { flyBack.restart(); return; }
        flyBack.stop();
        dial._glide = dial.second * 6;
    }
    onSecondChanged: dial._follow()
    on_GlidesChanged: dial._follow()
    Component.onCompleted: dial._follow()
    NumberAnimation { id: flyBack; target: dial; property: "_glide"; to: 0; duration: Theme.durRise; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove }
    // how many ticks this hand has really passed, up to the length of its trail: a watch just started, reset or looked at again has none behind it
    property int _was: -1
    property int _ran: 0
    on_SecChanged: {
        dial._ran = dial._was >= 0 && dial._sec === (dial._was + 1) % 60 ? Math.min(9, dial._ran + 1) : 0;
        dial._was = dial._sec;
        if (dial._sec >= 0 && !dial.dim && !Theme.stillMotion && dial.visible && (dial.tip || dial._q > 0.0005)) beat.restart();
    }

    // DEPTH (T-0145, `deep`): the glass under the face is lit from its middle, and the rim of the case catches the light
    // along its top: one soft shape and three hair lines, drawn once. Paused, the pool sinks with the reading.
    MxGlow {
        visible: dial.deep
        anchors.centerIn: bezel
        width: Math.round(dial.size * 1.30); height: width
        tone: Theme.mbW
        peak: Theme.mxGlowA > 0 ? (dial.dim ? 0.05 : 0.09) : 0
    }
    Shape {
        visible: dial.deep
        anchors.fill: bezel
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.mbA(0.07); strokeWidth: 1; fillColor: "transparent"
            PathAngleArc { centerX: bezel.width / 2; centerY: bezel.height / 2; radiusX: bezel.width / 2 - 1; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeColor: Theme.mbA(dial.dim ? 0.12 : 0.18); strokeWidth: 1; fillColor: "transparent"
            PathAngleArc { centerX: bezel.width / 2; centerY: bezel.height / 2; radiusX: bezel.width / 2 - 1; radiusY: radiusX; startAngle: 200; sweepAngle: 140 }
        }
        ShapePath {
            strokeColor: Theme.mbA(dial.dim ? 0.22 : 0.40); strokeWidth: 1; fillColor: "transparent"
            PathAngleArc { centerX: bezel.width / 2; centerY: bezel.height / 2; radiusX: bezel.width / 2 - 1; radiusY: radiusX; startAngle: 238; sweepAngle: 64 }
        }
    }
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

    // the ticks the hand has just passed: they stay on the bezel's own marks, brightest under the hand, gone nine back
    Item {
        id: wake
        anchors.fill: bezel
        visible: dial._sec >= 0
        rotation: dial._sec * 6
        Repeater {
            model: Theme.stillMotion ? 1 : 9
            delegate: Item {
                id: wk
                required property int index
                readonly property bool major: (((dial._sec - wk.index) % 5) + 5) % 5 === 0
                visible: wk.index <= dial._ran
                anchors.fill: parent
                rotation: -6 * wk.index
                opacity: Math.pow(1 - wk.index / 9, 1.5) * (dial.dim ? 0.6 : 1)
                Rectangle {
                    width: Math.max(1, (wk.major ? 1.6 : 1.2) * dial._u); height: (wk.major ? 9 : 5) * dial._u
                    x: (parent.width - width) / 2; y: parent.height / 2 - dial._r + 6 * dial._u
                    color: Theme.mbW; antialiasing: true
                }
            }
        }
    }
    // the hand itself, across the ticks
    Item {
        id: hand
        anchors.fill: bezel
        visible: dial.second >= 0
        rotation: dial._angle
        Behavior on rotation {
            enabled: !dial._glides && !Theme.stillMotion && dial.visible
            RotationAnimation { direction: RotationAnimation.Shortest; duration: Theme.durQuick; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove }
        }
        Rectangle {
            width: Math.max(1.5, 2 * dial._u); height: Math.max(6, 14 * dial._u); radius: width / 2
            x: (parent.width - width) / 2; y: parent.height / 2 - dial._r + 4.5 * dial._u
            color: dial._light; antialiasing: true
        }
        // gliding, it carries the point of the reading itself: the painted one under it moves ten times a second only
        Rectangle {
            visible: dial._glides
            width: 12.4 * dial._u; height: width; radius: width / 2
            x: (parent.width - width) / 2; y: parent.height / 2 - dial._r - height / 2
            color: Qt.rgba(0, 0, 0, 1); antialiasing: true      // the painter's own black round a point
            Rectangle { anchors.centerIn: parent; width: 8 * dial._u; height: width; radius: width / 2; color: dial._light; antialiasing: true }
        }
    }
    // the beat: a ring of the reading's own light leaves the point once a second
    Item {
        id: pulse
        anchors.fill: bezel
        visible: beat.running
        rotation: dial._glides ? dial._angle : dial._q * 360
        Rectangle {
            id: ripple
            width: Math.max(6, 8 * dial._u); height: width; radius: width / 2
            x: (parent.width - width) / 2; y: parent.height / 2 - dial._r - height / 2
            color: "transparent"; antialiasing: true
            border.width: Math.max(1, 1.2 * dial._u)
            border.color: dial.tone === "bad" ? Theme.lmBad : dial.tone === "hot" ? Theme.lmHot : Theme.mbW
        }
        ParallelAnimation {
            id: beat
            NumberAnimation { target: ripple; property: "scale"; from: 1; to: 2.6; duration: Theme.durRise; easing.type: Easing.OutCubic }
            NumberAnimation { target: ripple; property: "opacity"; from: 0.6; to: 0; duration: Theme.durRise; easing.type: Easing.OutQuad }
        }
    }

    // the middle: the caller's digits and words
    Item {
        id: centre
        anchors.centerIn: bezel
        width: Math.round(dial.size * 0.60); height: width
    }

    // keyboard focus: a ring just outside the face
    FocusRing { anchors.centerIn: bezel; width: dial.size + 6; height: width; radius: width / 2; active: dial.activeFocus && dial.settable && !dial.byPointer }      // T-0187: the one outline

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
