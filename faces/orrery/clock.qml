// ORRERY · Clock (widget themes, 2026-11-20). Hour, minute and second
// bodies orbit a small sun on tilted ellipses; the second body leaves a
// trail. Exact time, date, a day arc, the world clock and the next reminder
// sit on the right. Mockup orClock(); coordinates are the mockup's (layer
// space), held in `m` at -6,-6 so they read verbatim.
//
// Host: the clock chip — now, dayFrac, zoneName, zoneT12/24, zoneAbbr,
// nextUp, motionOn. The 1 Hz `now` moves the hour and minute bodies; with
// motion on, the second body glides between ticks off the ambient clock.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 222

    readonly property date now: host ? host.now : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property real dayFrac: host ? host.dayFrac : 0
    readonly property var nextUp: host ? host.nextUp : null

    FaceAmbient { id: amb; active: face.motion }
    property real tickT: 0
    onNowChanged: face.tickT = amb.t
    readonly property real sec: now.getSeconds() + (motion ? Math.min(0.999, Math.max(0, amb.t - tickT)) : 0)
    readonly property real mi: now.getMinutes() + sec / 60
    readonly property real hr: (now.getHours() % 12) + mi / 60

    readonly property real cx: 96
    readonly property real cy: 118
    readonly property real tl: 0.62

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceStars {
            x: 8; y: 8; width: 332; height: 218
            seed: 21; count: 55; hardN: 3
            t: amb.t; twinkle: face.motion
        }

        // orbits (static ellipses) + the 12 hour marks on the outer ellipse
        Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: FaceKit.a(FaceKit.l4, 0.4); strokeWidth: 1; fillColor: "transparent"
                PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: 34; radiusY: 34 * face.tl; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: FaceKit.a(FaceKit.l4, 0.4); strokeWidth: 1; fillColor: "transparent"
                PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: 56; radiusY: 56 * face.tl; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: FaceKit.a(FaceKit.l4, 0.4); strokeWidth: 1; fillColor: "transparent"
                PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: 76; radiusY: 76 * face.tl; startAngle: 0; sweepAngle: 360 }
            }
        }
        Repeater {
            model: 12
            Rectangle {
                required property int index
                readonly property real a: index / 12 * 2 * Math.PI - Math.PI / 2
                readonly property bool major: index % 3 === 0
                width: Theme.px(major ? 2.4 : 1.6); height: width
                x: Theme.px(face.cx + Math.cos(a) * 82 - 0.8)
                y: Theme.px(face.cy + Math.sin(a) * 82 * face.tl - 0.8)
                color: FaceKit.a(FaceKit.l5, major ? 0.8 : 0.35)
            }
        }
        FaceLabel {
            bx: face.cx; by: face.cy - 82 * face.tl - 6; align: "center"
            text: "XII"; fam: "tech"; px: 6.5; w: 700; color: FaceKit.dim
        }

        // the sun
        FaceDisc {
            cx: face.cx; cy: face.cy; radius: 26; mid: 0.3
            c0: FaceKit.a(FaceKit.l6, 0.95); c1: FaceKit.a(FaceKit.l0, 0.45); c2: FaceKit.a(FaceKit.l0, 0)
        }
        Rectangle { x: face.cx - 16; y: Theme.px(face.cy - 0.5); width: 32; height: 1; color: FaceKit.a(FaceKit.l6, 0.5) }
        Rectangle { x: Theme.px(face.cx - 0.5); y: face.cy - 13; width: 1; height: 26; color: FaceKit.a(FaceKit.l6, 0.5) }

        // the second body's trail: a static arc in the orbit's own (unsquashed)
        // plane, rotated to the body and squashed with it — a transform per
        // tick, never a new path.
        Item {
            width: 348; height: 234
            transform: Scale { origin.x: face.cx; origin.y: face.cy; yScale: face.tl }
            Item {
                x: face.cx; y: face.cy
                rotation: (face.sec / 60) * 360 - 90
                Shape {
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: FaceKit.a(FaceKit.l5, 0.6); strokeWidth: 1.6; fillColor: "transparent"   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                        capStyle: ShapePath.RoundCap
                        PathAngleArc { centerX: 0; centerY: 0; radiusX: 76; radiusY: 76; startAngle: -51.6; sweepAngle: 51.6 }
                    }
                }
            }
        }

        component Body: Item {
            id: bd
            property real orbitR: 34
            property real f: 0           // 0..1 round the dial
            property real br: 4
            property color col: FaceKit.l6
            readonly property real ang: f * 2 * Math.PI - Math.PI / 2
            x: face.cx + Math.cos(ang) * orbitR
            y: face.cy + Math.sin(ang) * orbitR * face.tl
            FaceDisc {
                cx: 0; cy: 0; radius: bd.br * 3; mid: 0.5
                c0: FaceKit.a(bd.col, 0.5); c1: FaceKit.a(bd.col, 0.2); c2: FaceKit.a(bd.col, 0)
            }
            Rectangle {
                x: -bd.br; y: -bd.br; width: 2 * bd.br; height: width; radius: bd.br
                color: bd.col; antialiasing: true
            }
        }
        Body { orbitR: 34; f: face.hr / 12; br: 5; col: FaceKit.l6 }
        Body { orbitR: 56; f: face.mi / 60; br: 4; col: FaceKit.l0 }
        Body { orbitR: 76; f: face.sec / 60; br: 2.6; col: FaceKit.l5 }

        // ── the readout column ──────────────────────────────────────
        readonly property real rx: 192
        FaceLabel {
            id: tm
            bx: m.rx; by: 66
            text: Prefs.timeBare(face.now)
            fam: "tech"; px: 34; w: 900; color: FaceKit.text
        }
        FaceLabel {
            bx: m.rx + tm.width + 5; by: 50
            text: FaceKit.pad2(face.now.getSeconds())
            fam: "num"; px: 9; color: FaceKit.l5
        }
        FaceLabel {
            visible: !Prefs.clock24h
            bx: m.rx + tm.width + 5; by: 64
            text: Qt.formatTime(face.now, "AP")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim
        }
        FaceLabel {
            bx: m.rx; by: 88
            text: FaceKit.dayNames[face.now.getDay()].toUpperCase()
            fam: "tech"; px: 8; w: 700; color: FaceKit.l5; track: 2
        }
        FaceLabel {
            bx: m.rx; by: 104
            text: face.now.getDate() + " " + FaceKit.monthNames[face.now.getMonth()]
            px: 10.5; color: FaceKit.muted
        }
        // the day arc: the sun's path, now on it
        Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: FaceKit.a(FaceKit.l4, 0.5); strokeWidth: 1; fillColor: "transparent"
                PathAngleArc { centerX: m.rx + 64; centerY: 150; radiusX: 62; radiusY: 18; startAngle: 180; sweepAngle: 180 }
            }
        }
        Rectangle { x: m.rx; y: 150; width: 128; height: 1; color: FaceKit.a(FaceKit.l4, 0.5) }
        Rectangle {
            readonly property real sa: Math.PI + face.dayFrac * Math.PI
            x: Theme.px(m.rx + 64 + Math.cos(sa) * 62 - 3.5)
            y: Theme.px(150 + Math.sin(sa) * 18 - 3.5)
            width: 7; height: 7; radius: 3.5
            color: FaceKit.l6; antialiasing: true
        }
        FaceLabel {
            bx: m.rx + 128; by: 164; align: "right"
            text: qsTr("DAY %1%").arg(Math.round(face.dayFrac * 100))
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.2
        }
        FaceLabel {
            bx: m.rx; by: 188; maxW: 136
            text: {
                if (!face.host) return "";
                var hm = Prefs.clock24h ? face.host.zoneT24 : face.host.zoneT12;
                return String(face.host.zoneName).toUpperCase()
                       + (hm ? "  " + hm + (face.host.zoneAbbr ? " " + face.host.zoneAbbr : "") : "");
            }
            fam: "num"; px: 8.5; color: FaceKit.muted
        }
        FaceLabel {
            visible: face.nextUp !== null && face.nextUp !== undefined
            bx: m.rx; by: 208; maxW: 134
            text: face.nextUp ? "✦ " + Qt.formatTime(new Date(face.nextUp.ts), Prefs.timeFmt)
                                + " · " + (face.nextUp.text || face.nextUp.title || "") : ""
            fam: "num"; px: 8.5; color: FaceKit.l0
        }
    }
}
