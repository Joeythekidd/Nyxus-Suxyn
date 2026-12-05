// ENGINEERING DECK · Clock (widget themes, 2026-11-20). Mockup dkClock():
// segmented LCD time with ghost segments, AM/PM lamps, a 24-segment day bar
// (one segment per hour), and dot-leader rows for the world clock and the
// next reminder with a T-minus countdown. The colon blinks off the 1 Hz
// clock; the only ambient motion is the current hour's segment breathing.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 222

    readonly property date now: host ? host.now : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property real dayFrac: host ? host.dayFrac : 0
    readonly property var nextUp: host ? host.nextUp : null
    readonly property bool h24: Prefs.clock24h
    readonly property int hr: now.getHours()
    readonly property string hourStr: h24 ? FaceKit.pad2(hr)
                                          : ((hr % 12) || 12) < 10 ? " " + ((hr % 12) || 12) : String((hr % 12) || 12)
    readonly property bool colonOn: !motion || now.getSeconds() % 2 === 0

    FaceAmbient { id: amb; active: face.motion }

    DeckCard { cut: 14 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel { bx: 22; by: 30; text: qsTr("CHRONO"); fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 2.4 }
        FaceLabel { bx: 326; by: 30; align: "right"; text: face.h24 ? qsTr("LOCAL · 24H") : qsTr("LOCAL · 12H"); fam: "num"; px: 8; color: FaceKit.dim }

        Seg7Str {
            id: big
            x: 22; y: 42
            str: face.hourStr + ":" + FaceKit.pad2(face.now.getMinutes())
            dw: 40; dh: 72; th: 7; gap: 9
            colonOn: face.colonOn
        }
        readonly property real endX: 22 + big.advance
        Seg7Str {
            x: m.endX + 6; y: 78
            str: FaceKit.pad2(face.now.getSeconds())
            dw: 18; dh: 36; th: 4; gap: 5
            on: FaceKit.l5
        }
        Repeater {
            model: face.h24 ? ["24H"] : ["AM", "PM"]
            Item {
                id: lamp
                required property int index
                required property string modelData
                readonly property bool lit: face.h24 || Qt.formatTime(face.now, "AP").toUpperCase() === modelData
                readonly property real lw: face.h24 ? 27 : 21
                x: m.endX + 6 + index * 25; y: 42
                Rectangle {
                    x: Theme.px(0.5); y: Theme.px(0.5); width: lamp.lw; height: 13
                    color: "transparent"; border.width: 1
                    border.color: lamp.lit ? FaceKit.l5 : FaceKit.a(FaceKit.l4, 0.3)
                }
                Rectangle {
                    visible: lamp.lit
                    x: 2; y: 2; width: lamp.lw - 3; height: 10
                    color: FaceKit.a(FaceKit.l5, 0.85)
                }
                FaceLabel {
                    bx: lamp.lw / 2 + 0.5; by: 10.5; align: "center"
                    text: lamp.modelData; fam: "tech"; px: 7; w: 700
                    color: lamp.lit ? FaceKit.void_ : FaceKit.dim
                }
            }
        }

        FaceLabel {
            bx: 22; by: 136
            text: Qt.formatDate(face.now, "ddd d MMM yyyy").toUpperCase()
            fam: "tech"; px: 9; w: 700; color: FaceKit.l5; track: 1.5
        }
        FaceLabel {
            bx: 326; by: 136; align: "right"
            text: qsTr("DAY %1 · WK %2").arg(FaceKit.dayOfYear(face.now)).arg(FaceKit.isoWeek(face.now))
            fam: "num"; px: 9; color: FaceKit.dim
        }

        // the day bar: one segment per hour
        FaceLabel { bx: 22; by: 156; text: qsTr("DAY"); fam: "num"; px: 9; w: 600; color: FaceKit.muted }
        Repeater {
            model: 24
            Rectangle {
                required property int index
                readonly property real f: FaceKit.clamp(face.dayFrac * 24 - index)
                x: Theme.px(52 + index * 10.4); y: 147
                width: Theme.px(8.4); height: 11
                color: f >= 1 ? FaceKit.l5 : f > 0 ? FaceKit.l6 : FaceKit.a(FaceKit.l4, 0.16)
                opacity: f > 0 && f < 1 && face.motion ? 0.5 + 0.4 * Math.sin(amb.t * 4) : 1
            }
        }
        FaceLabel {
            bx: 326; by: 156; align: "right"
            text: Math.round(face.dayFrac * 100) + "%"
            fam: "num"; px: 9.5; w: 600; color: FaceKit.text
        }
        Repeater {
            model: ["00", "06", "12", "18"]
            FaceLabel {
                required property int index
                required property string modelData
                bx: 52 + index * 62.4; by: 168
                text: modelData; fam: "num"; px: 6.5; color: FaceKit.dim
            }
        }

        // world clock row
        FaceLabel {
            id: zn
            bx: 22; by: 190
            text: face.host ? String(face.host.zoneName).toUpperCase() : ""
            fam: "num"; px: 9; w: 600; color: FaceKit.muted
        }
        FaceLabel {
            id: zab
            bx: 326; by: 190; align: "right"
            text: face.host ? face.host.zoneAbbr : ""
            fam: "num"; px: 9; color: FaceKit.dim
        }
        FaceLabel {
            id: zhm
            bx: 326 - (zab.text ? zab.width + 7 : 0); by: 190; align: "right"
            text: face.host ? (face.h24 ? face.host.zoneT24 : face.host.zoneT12) : ""
            fam: "num"; px: 10; w: 600; color: FaceKit.text
        }
        Leaders { x0: 22 + zn.width + 6; x1: zhm.x - 2; ly: 190 }

        // next reminder row
        FaceLabel { bx: 22; by: 210; text: qsTr("NEXT"); fam: "num"; px: 9; w: 600; color: FaceKit.l0 }
        FaceLabel {
            visible: face.nextUp !== null && face.nextUp !== undefined
            bx: 52; by: 210
            text: face.nextUp ? FaceKit.tMinus(new Date(face.nextUp.ts), face.now) : ""
            fam: "num"; px: 9; color: FaceKit.dim
        }
        FaceLabel {
            id: ntx
            bx: 326; by: 210; align: "right"; maxW: 130
            text: face.nextUp ? String(face.nextUp.text || face.nextUp.title || "").toUpperCase() : qsTr("NO ENTRIES")
            fam: "num"; px: 9; color: FaceKit.muted
        }
        FaceLabel {
            id: ntm
            visible: face.nextUp !== null && face.nextUp !== undefined
            bx: 326 - ntx.width - 7; by: 210; align: "right"
            text: face.nextUp ? Qt.formatTime(new Date(face.nextUp.ts), Prefs.timeFmt) : ""
            fam: "num"; px: 10; w: 600; color: FaceKit.l0
        }
        Leaders { x0: 104; x1: (ntm.visible ? ntm.x : ntx.x) - 2; ly: 210 }
    }
}
