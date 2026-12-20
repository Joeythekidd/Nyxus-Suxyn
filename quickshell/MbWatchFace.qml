// MbWatchFace.qml - BLACK FROM THE GLASS: the Clock card's analog stage. The same host data and the same layout as
// WatchFace (the dial, the year in the top corners, sunrise / sunset in the foot corners, the long date and the
// caption under it), drawn in the look: the dial is a black dish that bleeds out of the glass (no case, no bezel,
// no crystal, no metal), and white is the only light.
//   the minute track   60 marks. From 12 round to the minute hand the marks are white, faint at 12 building to solid
//                      at the minute (the gauge's own fade); the rest stand in the track black. The hour batons are
//                      the label white, so the dial reads at any minute.
//   the hands          hour 2.4 px and minute 1.3 px, white, round ends; the seconds hand 1 px of the label white
//   on the dial        the date at 3, AM / PM at 9, the moon at 6 (a white disc, its dark side black)
// It MOVES ONCE A SECOND and never per frame: no sweep, no beat (the look has no running animation). With the seconds
// hand off it moves once a minute. Nothing runs while `running` is false.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: wf
    property int sz: 1                         // 0 small, 1 medium, 2 large
    property string dateLong: ""
    property string timeText: ""
    property string place: ""
    property var yearFacts: []
    property real dayFrac: 0
    property var daylight: null
    property bool running: true
    property bool idle: false                  // accepted (the host hands it in): the hands only ever tick here
    property string seconds: "beat"            // "off" = no seconds hand; anything else ticks once a second
    property real freezeMs: -1                 // checks only: a fixed moment (ms since the epoch)

    readonly property int dia: wf.sz === 2 ? 276 : (wf.sz === 0 ? 196 : 236)
    readonly property string caption: {
        var bits = [];
        if (wf.place !== "") bits.push(wf.place);
        bits.push(qsTr("%1% of today").arg(Math.round(wf.dayFrac * 100)));
        if (wf.yearFacts.length > 2) bits.push(wf.yearFacts[2].value + " " + String(wf.yearFacts[2].label).toLowerCase());
        return bits.join("  ·  ");
    }
    implicitHeight: wf.dia + 10 + 14 + 4 + 16
    Accessible.role: Accessible.Clock
    Accessible.name: [wf.timeText, wf.dateLong].filter(function (s) { return s !== ""; }).join(", ")

    // ── the time: read once a second (once a minute without a seconds hand) ──
    readonly property bool showSec: wf.seconds !== "off"
    property real nowMs: Date.now()
    function sync() { wf.nowMs = wf.freezeMs >= 0 ? wf.freezeMs : Date.now(); }
    onFreezeMsChanged: wf.sync()
    onRunningChanged: if (wf.running) wf.sync()
    Component.onCompleted: wf.sync()
    Timer {
        id: tickT
        running: wf.running && wf.freezeMs < 0
        repeat: true; triggeredOnStart: true; interval: 1000
        onTriggered: { wf.sync(); var per = wf.showSec ? 1000 : 60000; tickT.interval = per - (Date.now() % per) + 4; }
    }
    readonly property var at: new Date(Math.floor(wf.nowMs / 1000) * 1000)
    readonly property int hh: wf.at.getHours()
    readonly property int mm: wf.at.getMinutes()
    readonly property int ss: wf.at.getSeconds()
    readonly property real moonTurn: {                      // 0 new, .5 full (new moon 2000-01-06 18:14 UTC)
        var syn = 29.530588853, age = ((Math.floor(wf.nowMs / 3600000) * 3600000 - Date.UTC(2000, 0, 6, 18, 14)) / 86400000) % syn;
        if (age < 0) age += syn;
        return Math.round(age / syn * 240) / 240;
    }

    // a hand: a plain line turning about the centre it is laid at
    component Hand: Item {
        id: hd
        property real deg: 0
        property real len: 60
        property real tail: 0
        property real thick: 1.3
        property color ink: Theme.mbW
        width: 0; height: 0
        rotation: hd.deg
        Rectangle { x: -hd.thick / 2; y: -hd.len; width: hd.thick; height: hd.len + hd.tail; radius: hd.thick / 2; antialiasing: true; color: hd.ink }
    }

    MbT { x: 0; y: 0; visible: wf.yearFacts.length > 0; px: 10; tone: 2; text: wf.yearFacts.length > 0 ? wf.yearFacts[0].label + " " + wf.yearFacts[0].value : "" }
    MbT { x: wf.width - width; y: 0; visible: wf.yearFacts.length > 1; px: 10; tone: 2; text: wf.yearFacts.length > 1 ? wf.yearFacts[1].label + " " + wf.yearFacts[1].value : "" }
    MbT { x: 0; y: wf.dia - 14; visible: wf.daylight !== null; px: 10; tone: 2; text: wf.daylight ? wf.daylight.rise : "" }
    MbT { x: wf.width - width; y: wf.dia - 14; visible: wf.daylight !== null; px: 10; tone: 2; text: wf.daylight ? wf.daylight.set : "" }

    Item {
        id: dial
        x: Math.round((wf.width - wf.dia) / 2); y: 0
        width: wf.dia; height: wf.dia
        readonly property real c: width / 2
        readonly property real rr: dial.c - 24             // the minute track's outer radius
        readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
        readonly property real hDeg: ((wf.hh % 12) + wf.mm / 60) * 30
        readonly property real mDeg: wf.mm * 6
        function near(a, at) { var d = Math.abs(((a - at) % 360 + 540) % 360 - 180); return d < 18; }
        // where the date stands: 3, else 12, else 0 = at 3 and dimmed
        readonly property int dateAt: !(dial.near(dial.hDeg, 90) || dial.near(dial.mDeg, 90)) ? 3 : !(dial.near(dial.hDeg, 0) || dial.near(dial.mDeg, 0)) ? 12 : 0
        // the dish: solid black and its own feather
        MbPool { x: 12; y: 12; width: parent.width - 24; height: parent.height - 24; kind: "deep"; plain: true; radius: width / 2 }
        Canvas {
            id: marks
            anchors.fill: parent
            renderTarget: Canvas.Image
            canvasSize: Qt.size(Math.round(width), Math.round(height))
            readonly property string key: wf.mm + "|" + width + "|" + dial.dpr + "|" + Theme.mbTrk + "|" + Theme.mbT2
            onKeyChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onPaint: {
                var g = getContext("2d"); g.reset();
                var c = dial.c, R = dial.rr, f = Theme.mbArcFade, at = Theme.mbFadeAt;
                g.lineCap = "round";
                for (var i = 0; i < 60; i++) {
                    var hour = i % 5 === 0, a = i * 6 * Math.PI / 180, r0 = R - (hour ? 9 : 4);
                    if (hour) { g.strokeStyle = String(Theme.mbT2); g.lineWidth = 1.3; }
                    else if (i <= wf.mm) {
                        var u = wf.mm > 0 ? i / wf.mm : 1, al = u < at ? f[0] + (f[1] - f[0]) * u / at : f[1] + (1 - f[1]) * (u - at) / (1 - at);
                        g.strokeStyle = "rgba(255,255,255," + al + ")"; g.lineWidth = 1;
                    } else { g.strokeStyle = String(Theme.mbTrk); g.lineWidth = 1; }
                    g.beginPath(); g.moveTo(c + r0 * Math.sin(a), c - r0 * Math.cos(a)); g.lineTo(c + R * Math.sin(a), c - R * Math.cos(a)); g.stroke();
                }
            }
        }
        // on the dial: the date at 3, AM / PM at 9, the moon at 6
        // the date stands at 3; while the hour or the minute hand lies across it there, it stands under 12 instead
        // (and if a hand is across that too, it stays at 3 and dims)
        MbT { x: Math.round(dial.c + (dial.dateAt === 12 ? 0 : dial.rr * 0.56) - width / 2); y: Math.round(dial.c - (dial.dateAt === 12 ? dial.rr * 0.56 : 0) - height / 2)
            px: 11; tone: 0; opacity: dial.dateAt === 0 ? 0.3 : 1; text: wf.at.getDate() }
        MbT { x: Math.round(dial.c - dial.rr * 0.56 - width / 2); y: Math.round(dial.c - height / 2); px: 8.5; tone: 2; track: 0.2; font.weight: Font.Medium
            text: wf.hh < 12 ? "AM" : "PM" }
        Canvas {
            id: moon
            x: Math.round(dial.c - 7); y: Math.round(dial.c + dial.rr * 0.52 - 7); width: 14; height: 14
            renderTarget: Canvas.Image
            canvasSize: Qt.size(Math.round(width), Math.round(height))
            readonly property string key: wf.moonTurn + "|" + dial.dpr      // no ring round it: a new moon is simply not there
            onKeyChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onPaint: {
                var g = getContext("2d"); g.reset();
                var t = wf.moonTurn, r = 5, lit = (1 - Math.cos(2 * Math.PI * t)) / 2;      // the lit share of the disc
                g.fillStyle = "#FFFFFF"; g.beginPath(); g.arc(7, 7, r, 0, 2 * Math.PI); g.fill();
                // the dark side: a black disc slid across (waxing: the dark leaves to the left; waning: it comes in from the right)
                g.save(); g.beginPath(); g.arc(7, 7, r + 0.6, 0, 2 * Math.PI); g.clip();
                g.fillStyle = "#000000"; g.beginPath(); g.arc(7 + (t < 0.5 ? -1 : 1) * lit * 2 * (r + 0.6), 7, r + 0.6, 0, 2 * Math.PI); g.fill(); g.restore();
            }
        }
        Hand { x: dial.c; y: dial.c; deg: ((wf.hh % 12) + wf.mm / 60) * 30; len: dial.rr * 0.52; thick: 2.4 }
        Hand { x: dial.c; y: dial.c; deg: (wf.mm + (wf.showSec ? wf.ss / 60 : 0)) * 6; len: dial.rr * 0.86; thick: 1.3 }
        Hand { x: dial.c; y: dial.c; visible: wf.showSec; deg: wf.ss * 6; len: dial.rr * 0.92; tail: 14; thick: 1; ink: Theme.mbT2 }
        Rectangle { x: dial.c - 4.5; y: dial.c - 4.5; width: 9; height: 9; radius: 4.5; antialiasing: true; color: Theme.mbK0 }
        Rectangle { x: dial.c - 2.5; y: dial.c - 2.5; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.mbW }
    }

    MbT {
        id: dateLine
        x: Math.round((wf.width - width) / 2); y: wf.dia + 10 + dy
        px: 9.5; tone: 2; track: 0.38; caps: true; font.weight: Font.Medium
        text: wf.dateLong.toUpperCase().replace(/ (\d+) /, "  ·  $1 ")
    }
    MbT {
        x: Math.round((wf.width - width) / 2); y: wf.dia + 10 + 14 + 4 + dy
        width: Math.min(Math.ceil(implicitWidth), wf.width); elide: Text.ElideRight
        px: 10; tone: 3
        text: wf.caption
    }
}
