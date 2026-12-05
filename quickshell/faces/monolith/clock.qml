// MONOLITH · Clock (widget themes, 2026-11-20). Giant sculpted time with a
// light scan, a 60-tick seconds ruler, and rail cells for the date, the day
// percentage and the world clock, plus the next reminder. Mockup moClock();
// coordinates are the mockup's (layer space) via `m` at -6,-6.
import QtQuick
import "../.."
import "."

Item {
    id: face
    property var host: null
    implicitHeight: 222

    readonly property date now: host ? host.now : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property real dayFrac: host ? host.dayFrac : 0
    readonly property var nextUp: host ? host.nextUp : null
    readonly property int sec: now.getSeconds()

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 4 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel {
            bx: 174; by: 28; align: "center"
            text: qsTr("LOCAL TIME")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 3
        }

        SlabText {
            id: slab
            text: Prefs.timeBare(face.now)
            px: 96; maxW: 236
            bx: (348 - slab.textW - 30) / 2; by: 118
            t: amb.t; motion: face.motion
        }
        FaceLabel {
            bx: slab.bx + slab.textW + 10; by: 74
            text: FaceKit.pad2(face.sec)
            fam: "num"; px: 12; w: 700; color: FaceKit.l5
        }
        FaceLabel {
            visible: !Prefs.clock24h
            bx: slab.bx + slab.textW + 10; by: 90
            text: Qt.formatTime(face.now, "AP")
            fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 1.5
        }

        // the seconds ruler
        Repeater {
            model: 60
            Rectangle {
                required property int index
                readonly property bool major: index % 5 === 0
                x: Theme.px(22 + index * 5.07)
                y: 134 + (major ? 0 : 3)
                width: index === face.sec ? 2 : 1
                height: major ? 9 : 6
                color: index === face.sec ? FaceKit.l6
                     : index < face.sec ? FaceKit.a(FaceKit.l5, 0.65) : FaceKit.a(FaceKit.l4, 0.3)
            }
        }
        Rectangle { x: 22; y: 152; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.35) }

        MonoCell {
            x: 22; y: 158; w: 92
            tag: qsTr("DATE")
            val: Qt.formatDate(face.now, "ddd d MMM")
        }
        MonoCell {
            x: 126; y: 158; w: 84
            tag: qsTr("DAY")
            val: Math.round(face.dayFrac * 100) + "%"
            frac: face.dayFrac
        }
        MonoCell {
            x: 222; y: 158; w: 104
            tag: face.host ? String(face.host.zoneName).toUpperCase() : ""
            val: face.host ? (Prefs.clock24h ? face.host.zoneT24 : face.host.zoneT12) || "—" : "—"
        }
        FaceLabel {
            bx: 326; by: 167; align: "right"
            text: face.host ? face.host.zoneAbbr || "" : ""
            fam: "tech"; px: 6.8; w: 700; color: FaceKit.dim
        }
        Rectangle { x: 118; y: 160; width: 1; height: 28; color: FaceKit.a(FaceKit.seam, 0.3) }
        Rectangle { x: 214; y: 160; width: 1; height: 28; color: FaceKit.a(FaceKit.seam, 0.3) }

        FaceLabel {
            visible: face.nextUp !== null && face.nextUp !== undefined
            bx: 22; by: 212; maxW: 304
            text: face.nextUp
                  ? (face.nextUp.kind === "alarm" ? qsTr("ALARM") : qsTr("NEXT")) + "  "
                    + Qt.formatTime(new Date(face.nextUp.ts), Prefs.timeFmt)
                    + "  ·  " + (face.nextUp.text || face.nextUp.title || "")
                  : ""
            fam: "num"; px: 9; w: 600; color: FaceKit.l0
        }
    }
}
