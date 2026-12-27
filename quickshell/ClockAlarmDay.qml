pragma ComponentBehavior: Bound
// ClockAlarmDay.qml - clock-world-1212: the Alarms page's centre-piece. The day as a ring, the week as seven lines.
//
// THE RING is one whole day, midnight at the top, noon at the bottom, a tick an hour. Every alarm is a point where
// it rings (off = a faint hollow one). A short hand marks now, and the light builds from now round to the next
// alarm: the length of that arc is how long you have. The middle says when it rings.
// THE WEEK is the next seven days, today first: each day a short line with a point per alarm that rings on it, so
// "weekdays only" and "nothing on Saturday" are seen at a glance.
// It draws what it is given; the Clock app works out the times (Reminders), nothing is computed twice.
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: ad
    property var alarms: []         // [{ f: time of day 0..1, on: bool }]
    property real now: 0            // now, as a fraction of the day
    property real nextF: -1         // the next ring, as a fraction of the day; -1 = nothing set
    property string nextTime: ""    // "6:30 AM"
    property string inText: ""      // "6 h 12 min"
    property string nextLabel: ""   // "Wake up"
    property string nextWhen: ""    // "Mon 6:30 AM"
    property var week: []           // seven days from today: [{ name: "Mon", today: bool, fs: [fractions of that day] }]
    property var hours: ["12", "6", "12", "6"]      // what stands at the top, right, bottom and left of the ring
    implicitHeight: 148

    readonly property real ringD: Math.min(ad.height, 148)
    readonly property real ringR: ad.ringD / 2 - 16

    Canvas {
        id: ring
        width: ad.ringD; height: ad.ringD
        anchors.verticalCenter: parent.verticalCenter
        property color light: Theme.mbW; onLightChanged: requestPaint()
        property color trk: Theme.mbTrk; onTrkChanged: requestPaint()
        property var alarms: ad.alarms; onAlarmsChanged: requestPaint()
        property real now: Math.round(ad.now * 1440) / 1440; onNowChanged: requestPaint()
        property real nextF: ad.nextF; onNextFChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset();
            var S = width, c = S / 2, R = ad.ringR, TAU = 2 * Math.PI;
            if (R < 20) return;
            var W = function (a) { return MbPaint.css(ring.light, a); };
            var ang = function (f) { return -Math.PI / 2 + f * TAU; };
            var at = function (f, r) { return [c + Math.cos(ang(f)) * r, c + Math.sin(ang(f)) * r]; };
            // a tick an hour, the quarters longer
            g.lineCap = "round";
            for (var h = 0; h < 24; h++) {
                var q = h % 6 === 0, p0 = at(h / 24, R + 6), p1 = at(h / 24, R + (q ? 12 : 9));
                g.beginPath(); g.moveTo(p0[0], p0[1]); g.lineTo(p1[0], p1[1]); g.lineWidth = q ? 1.4 : 1; g.strokeStyle = W(q ? 0.55 : 0.2); g.stroke();
            }
            g.beginPath(); g.arc(c, c, R, 0, TAU); g.lineWidth = 2; g.strokeStyle = ring.trk; g.stroke();
            // from now round to the next ring: the light builds toward it
            if (ring.nextF >= 0) {
                var span = ((ring.nextF - ring.now) % 1 + 1) % 1;
                if (span < 0.0007) span = 1;
                var n = Math.max(10, Math.ceil(span * 160));
                g.lineCap = "butt"; g.lineWidth = 3;
                for (var i = 0; i < n; i++) {
                    var f0 = ring.now + span * i / n, f1 = ring.now + span * (i + 1) / n;
                    g.beginPath(); g.arc(c, c, R, ang(f0), ang(f1) + 0.012); g.strokeStyle = W(0.1 + 0.9 * Math.pow((i + 1) / n, 1.6)); g.stroke();
                }
                g.lineCap = "round";
            }
            // the alarms
            for (var k = 0; k < ring.alarms.length; k++) {
                var a = ring.alarms[k], p = at(a.f, R);
                if (!a.on) {
                    g.globalCompositeOperation = "destination-out";
                    g.beginPath(); g.arc(p[0], p[1], 3.6, 0, TAU); g.fillStyle = W(1); g.fill();
                    g.globalCompositeOperation = "source-over";
                    g.beginPath(); g.arc(p[0], p[1], 2.8, 0, TAU); g.lineWidth = 1.2; g.strokeStyle = W(0.4); g.stroke();
                } else {
                    var nx = ring.nextF >= 0 && Math.abs(a.f - ring.nextF) < 0.0004;
                    g.beginPath(); g.arc(p[0], p[1], nx ? 5 : 3.2, 0, TAU); g.fillStyle = W(nx ? 1 : 0.85); g.fill();
                }
            }
            // now: a short hand across the ring
            var n0 = at(ring.now, R - 7), n1 = at(ring.now, R + 7);
            g.beginPath(); g.moveTo(n0[0], n0[1]); g.lineTo(n1[0], n1[1]); g.lineWidth = 2; g.strokeStyle = W(0.95); g.stroke();
        }
    }
    // the four hours, inside the ring
    Repeater {
        model: 4
        delegate: MbT {
            id: hr
            required property int index
            readonly property real a: -Math.PI / 2 + hr.index * Math.PI / 2
            x: Math.round(ring.x + ad.ringD / 2 + Math.cos(hr.a) * (ad.ringR - 12) - width / 2)
            y: Math.round(ring.y + ad.ringD / 2 + Math.sin(hr.a) * (ad.ringR - 12) - height / 2)
            px: 9; tone: 3; text: ad.hours[hr.index] || ""
        }
    }
    // the middle: when it rings
    Column {
        x: Math.round(ring.x + ad.ringD / 2 - width / 2)
        y: Math.round(ring.y + ad.ringD / 2 - height / 2)
        spacing: Theme.s1
        MbT { anchors.horizontalCenter: parent.horizontalCenter; px: 8.5; tone: 3; caps: true; track: 0.12; text: ad.nextF >= 0 ? qsTr("Next") : qsTr("None set") }
        MbT { anchors.horizontalCenter: parent.horizontalCenter; visible: ad.nextF >= 0; px: 15; tone: 0; text: ad.nextTime }
    }

    // beside the ring: how long until it rings, what it is, then the week
    Column {
        id: side
        anchors.left: ring.right; anchors.leftMargin: Theme.s8
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s3
        Column {
            spacing: Theme.s1
            MbT { px: 10; tone: 3; caps: true; track: 0.12; text: ad.nextF >= 0 ? qsTr("Rings in") : qsTr("Alarms") }
            MbT { px: 28; tone: ad.nextF >= 0 ? 0 : 2; text: ad.nextF >= 0 ? ad.inText : qsTr("All off") }
            MbT { width: side.width; elide: Text.ElideRight; px: 11; tone: 2
                  text: ad.nextF >= 0 ? (ad.nextLabel !== "" ? ad.nextLabel + " · " : "") + ad.nextWhen : qsTr("Switch one on, or make a new one, and it shows on the ring.") }
        }
        Row {
            id: wk
            width: side.width
            spacing: Theme.s4
            readonly property real cellW: Math.max(24, Math.floor((wk.width - 6 * wk.spacing) / 7))
            Repeater {
                model: ad.week
                delegate: Column {
                    id: dayCell
                    required property var modelData
                    width: wk.cellW
                    spacing: Theme.s2
                    Row {
                        spacing: Theme.s2
                        MbT { px: 9; tone: dayCell.modelData.today ? 0 : 3; caps: true; track: 0.12; text: dayCell.modelData.name }
                        MbT { px: 9; tone: 3; text: dayCell.modelData.fs.length > 0 ? dayCell.modelData.fs.length : "" }
                    }
                    Canvas {
                        id: dv
                        width: dayCell.width; height: 9
                        property color light: Theme.mbW; onLightChanged: requestPaint()
                        property color trk: Theme.mbTrk; onTrkChanged: requestPaint()
                        property var fs: dayCell.modelData.fs; onFsChanged: requestPaint()
                        property real now: dayCell.modelData.today ? Math.round(ad.now * 288) / 288 : -1; onNowChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onPaint: {
                            var g = getContext("2d"); g.reset();
                            var w = width, y = 4.5, x0 = 3, x1 = w - 3;
                            if (x1 - x0 < 6) return;
                            g.lineCap = "round";
                            g.beginPath(); g.moveTo(x0, y); g.lineTo(x1, y); g.lineWidth = 2; g.strokeStyle = dv.trk; g.stroke();
                            if (dv.now >= 0) {
                                var nx = Math.round(x0 + dv.now * (x1 - x0)) + 0.5;
                                g.lineCap = "butt"; g.beginPath(); g.moveTo(nx, 0.5); g.lineTo(nx, 8.5); g.lineWidth = 1; g.strokeStyle = MbPaint.css(dv.light, 0.6); g.stroke(); g.lineCap = "round";
                            }
                            for (var i = 0; i < dv.fs.length; i++) {
                                g.beginPath(); g.arc(x0 + dv.fs[i] * (x1 - x0), y, 2.6, 0, 2 * Math.PI); g.fillStyle = MbPaint.css(dv.light, 0.95); g.fill();
                            }
                        }
                    }
                }
            }
        }
    }
}
