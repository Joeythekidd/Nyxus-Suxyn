// CRYO BANK · Clock (widget themes, 2026-11-20). Big time, a seconds vial
// that fills and drains every minute, and the day as a capsule of fluid
// lying on its side with bubbles. Mockup cyClock(); coordinates are the
// mockup's (layer space), held in `m` at -6,-6 so they read verbatim.
//
// Host: the clock chip — now, dayFrac, zoneName, zoneT12/24, zoneAbbr,
// nextUp, motionOn. Fluids are FaceFluid (one shader); the ambient clock
// only feeds their `t` and the vial's sub-second level.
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

    FaceAmbient { id: amb; active: face.motion }
    property real tickT: 0
    onNowChanged: face.tickT = amb.t
    readonly property real sec: now.getSeconds() + (motion ? Math.min(0.999, Math.max(0, amb.t - tickT)) : 0)

    FaceGround { r: 12 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel {
            id: tm
            bx: 22; by: 86
            text: Prefs.timeBare(face.now)
            fam: "tech"; px: 58; w: 900; color: FaceKit.l6
        }
        FaceLabel {
            visible: !Prefs.clock24h
            bx: 22 + tm.width + 8; by: 86
            text: Qt.formatTime(face.now, "AP")
            fam: "tech"; px: 10; w: 700; color: FaceKit.dim; track: 1.5
        }

        // the seconds vial
        FaceFluid {
            x: 300; y: 30; width: 24; height: 64
            radius: 10; level: face.sec / 60; t: amb.t; seed: 1; bubbles: 3
        }
        FaceLabel {
            bx: 312; by: 108; align: "center"
            text: FaceKit.pad2(face.now.getSeconds())
            fam: "num"; px: 9; w: 600; color: FaceKit.l5
        }

        FaceLabel {
            bx: 22; by: 112
            text: FaceKit.dayNames[face.now.getDay()].toUpperCase() + " · " + face.now.getDate()
                  + " " + FaceKit.monthNames[face.now.getMonth()].toUpperCase()
            fam: "tech"; px: 8; w: 700; color: FaceKit.muted; track: 1.8
        }

        // the day capsule
        FaceLabel {
            bx: 22; by: 132
            text: qsTr("DAY"); fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.5
        }
        FaceLabel {
            bx: 326; by: 132; align: "right"
            text: Math.round(face.dayFrac * 100) + "%"
            fam: "num"; px: 9.5; w: 600; color: FaceKit.l5
        }
        FaceFluid {
            x: 22; y: 138; width: 304; height: 20
            horizontal: true; radius: 10
            level: face.dayFrac; t: amb.t; seed: 2; bubbles: 4
        }
        Repeater {
            model: [6, 12, 18]
            Item {
                required property var modelData
                readonly property real hx: 22 + modelData / 24 * 304
                Rectangle { x: parent.hx; y: 138; width: 1; height: 5; color: FaceKit.a(FaceKit.l6, 0.35) }
                FaceLabel {
                    bx: parent.hx; by: 170; align: "center"
                    text: String(parent.modelData); fam: "num"; px: 7; color: FaceKit.dim
                }
            }
        }

        // world clock + next reminder
        FaceLabel {
            bx: 22; by: 194; maxW: 140
            text: face.host ? face.host.zoneName : ""
            px: 10.5; color: FaceKit.muted
        }
        FaceLabel {
            bx: 326; by: 194; align: "right"
            text: {
                if (!face.host) return "";
                var hm = Prefs.clock24h ? face.host.zoneT24 : face.host.zoneT12;
                if (!hm) return "";
                return hm + (face.host.zoneAbbr ? " · " + face.host.zoneAbbr : "");
            }
            fam: "num"; px: 10; color: FaceKit.text
        }
        FaceLabel {
            visible: face.nextUp !== null && face.nextUp !== undefined
            bx: 22; by: 214; maxW: 304
            text: face.nextUp ? (face.nextUp.kind === "alarm" ? qsTr("Alarm") : qsTr("Next"))
                                + "  " + Qt.formatTime(new Date(face.nextUp.ts), Prefs.timeFmt)
                                + "  ·  " + (face.nextUp.text || face.nextUp.title || "") : ""
            fam: "tech"; px: 9; color: FaceKit.l0
        }
    }
}
