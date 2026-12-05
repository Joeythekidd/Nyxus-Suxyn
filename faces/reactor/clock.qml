// REACTOR CORE · Clock (widget themes, 2026-11-20). A core dial: hour,
// minute and second segment rings with the time in the core; beside it the
// date, a 24-segment day band, the world clock and the next reminder. The
// bloom behind warms toward noon. Mockup rxClock(); `m` holds the mockup's
// layer coordinates verbatim.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 222

    readonly property date now: host ? host.now : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property real df: host ? host.dayFrac : 0
    readonly property var nextUp: host ? host.nextUp : null

    FaceAmbient { id: amb; active: face.motion }

    readonly property real cx: 98
    readonly property real cy: 117
    readonly property color sun: FaceKit.heat(40 + 38 * Math.sin(Math.PI * FaceKit.clamp((df * 24 - 6) / 12)))
    readonly property real sec: now.getSeconds()
    readonly property string monthFull: FaceKit.monthNames[now.getMonth()].toUpperCase()

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // bloom, breathing on opacity
        FaceDisc {
            cx: face.cx; cy: face.cy; radius: 104; mid: 0.6
            c0: FaceKit.a(face.sun, 0.22); c1: FaceKit.a(face.sun, 0.066); c2: FaceKit.a(face.sun, 0)
            opacity: face.motion ? 0.9 + 0.1 * Math.sin(amb.t * 1.2) : 1
        }
        // The time rings + core: one cached texture, re-rendered when the
        // second ticks, so the bloom's 30 fps breath composites a quad.
        Item {
            width: 200; height: 234
            layer.enabled: true
            layer.textureSize: Theme.texSize(width, height)
            layer.smooth: true
            FaceArc {
                cx: face.cx; cy: face.cy; r: 82; lw: 6; a0: -90; sweep: 360; n: 60
                frac: face.sec / 60; on: FaceKit.l5; glow: 0.25
            }
            FaceArc {
                cx: face.cx; cy: face.cy; r: 70; lw: 5; a0: -90; sweep: 360; n: 60
                frac: (face.now.getMinutes() + face.sec / 60) / 60; on: FaceKit.l0
            }
            FaceArc {
                cx: face.cx; cy: face.cy; r: 59; lw: 5; a0: -90; sweep: 360; n: 12
                frac: ((face.now.getHours() % 12) + face.now.getMinutes() / 60) / 12; on: FaceKit.l6
            }
            // the core
            FaceDisc {
                cx: face.cx; cy: face.cy; fy: face.cy - 6; radius: 48; mid: 0.7
                c0: FaceKit.a(face.sun, 0.3); c1: FaceKit.a(FaceKit.void_, 0.75); c2: FaceKit.a(FaceKit.void_, 0.95)
                stroke: FaceKit.a(FaceKit.l5, 0.35)
            }
        }
        RxSpin {
            cx: face.cx; cy: face.cy
            rotation: amb.t * 0.6 * 180 / Math.PI
            FaceArc { cx: 0; cy: 0; r: 44; lw: 1.3; a0: 0; sweep: 68.75; n: 0; frac: 1; on: FaceKit.a(FaceKit.l0, 0.45); off: "transparent" }
        }
        FaceLabel {
            bx: face.cx; by: face.cy - 17; align: "center"
            text: FaceKit.pad2(face.now.getSeconds())
            fam: "num"; px: 9; color: FaceKit.dim
        }
        TextMetrics {
            id: tmx
            font.family: FaceKit.fTech
            font.pixelSize: 26
            font.weight: 900
            text: Prefs.timeBare(face.now)
        }
        FaceLabel {
            bx: face.cx; by: face.cy + 10; align: "center"
            text: tmx.text
            fam: "tech"; w: 900; color: FaceKit.l6
            px: tmx.advanceWidth > 80 ? Math.max(12, Math.floor(26 * 80 / tmx.advanceWidth)) : 26
        }
        FaceLabel {
            visible: !Prefs.clock24h
            bx: face.cx; by: face.cy + 25; align: "center"
            text: Qt.formatTime(face.now, "AP")
            fam: "tech"; px: 7; w: 700; color: FaceKit.dim; track: 2
        }

        // ── the readout column ──────────────────────────────────────
        FaceLabel {
            bx: 200; by: 44
            text: FaceKit.dayNames[face.now.getDay()].toUpperCase()
            fam: "tech"; px: 9; w: 700; color: FaceKit.l5; track: 2
        }
        FaceLabel {
            id: dnum
            bx: 200; by: 86
            text: String(face.now.getDate())
            fam: "tech"; px: 38; w: 900; color: FaceKit.text
        }
        TextMetrics {
            id: monx
            font.family: FaceKit.fTech
            font.pixelSize: 8
            font.weight: 700
            font.letterSpacing: 1.5
            text: face.monthFull
        }
        FaceLabel {
            bx: 200 + dnum.width + 8; by: 86
            // the full month when it fits the card, else its three letters
            text: 200 + dnum.width + 8 + monx.advanceWidth <= 328 ? face.monthFull : face.monthFull.slice(0, 3)
            fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 1.5
        }
        FaceLabel { bx: 200; by: 112; text: qsTr("DAY"); fam: "tech"; px: 7; w: 700; color: FaceKit.dim; track: 1.5 }
        FaceLabel {
            bx: 326; by: 112; align: "right"
            text: Math.round(face.df * 100) + "%"
            fam: "num"; px: 9; w: 600; color: FaceKit.l5
        }
        RxSegBar {
            x: 200; y: 118; width: Theme.px(24 * 5.25); height: 7
            n: 24; frac: face.df; gapPx: 1.05
            on: FaceKit.l5; off: FaceKit.a(FaceKit.l4, 0.2)
        }
        Rectangle { x: 200; y: 140; width: 126; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
        FaceLabel {
            bx: 200; by: 158
            text: face.host ? String(face.host.zoneName).toUpperCase() : ""
            fam: "tech"; px: 7; w: 700; color: FaceKit.dim; track: 1.5
        }
        FaceLabel {
            bx: 200; by: 174; maxW: 126
            text: {
                if (!face.host) return "";
                var hm = Prefs.clock24h ? face.host.zoneT24 : face.host.zoneT12;
                return hm ? hm + (face.host.zoneAbbr ? " " + face.host.zoneAbbr : "") : "—";
            }
            fam: "num"; px: 10; w: 600; color: FaceKit.text
        }
        FaceLabel {
            visible: !!face.nextUp
            bx: 200; by: 198; maxW: 126
            text: face.nextUp ? qsTr("NEXT · %1").arg(Qt.formatTime(new Date(face.nextUp.ts), Prefs.timeFmt)) : ""
            fam: "tech"; px: 7; w: 700; color: FaceKit.l0; track: 1.2
        }
        FaceLabel {
            visible: !!face.nextUp
            bx: 200; by: 213; maxW: 126
            text: face.nextUp ? (face.nextUp.text || face.nextUp.title || "") : ""
            px: 10; color: FaceKit.muted
        }
    }
}
