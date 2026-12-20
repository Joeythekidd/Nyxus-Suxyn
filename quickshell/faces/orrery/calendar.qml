// ORRERY · Calendar (widget themes, 2026-11-20). Mockup orCal(). A lunar
// calendar: tonight's moon with its phase name and percentage lit, and a
// moon-phase disc on every day of the grid. Today is ringed, reminder days
// get a star. Moon phases are pure date math, recomputed when the day (or
// the viewed month) changes — no network.
//
// Host: the calendar chip — today, agenda, countForDay(), holidayNames.
// ‹ › page a local view month; a tap on a day opens the Calendar app.
// Holiday names and extra agenda rows grow the card downward.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null

    readonly property date today: host ? host.today : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property var agenda: host && host.agenda ? host.agenda : []
    readonly property string holidays: host && host.holidayNames ? host.holidayNames : ""
    FaceAmbient { id: amb; active: face.motion }

    property int viewOffset: 0
    readonly property int vy: new Date(today.getFullYear(), today.getMonth() + viewOffset, 1).getFullYear()
    readonly property int vm: new Date(today.getFullYear(), today.getMonth() + viewOffset, 1).getMonth()
    readonly property bool isThisMonth: viewOffset === 0
    readonly property int lead: FaceKit.lead(vy, vm)
    readonly property int nDays: FaceKit.daysInMonth(vy, vm)
    readonly property real ph: FaceKit.moonPhase(today)
    readonly property real litFrac: (1 - Math.cos(ph * 2 * Math.PI)) / 2

    readonly property int holH: holidays.length > 0 ? 16 : 0
    readonly property int extraRows: Math.max(0, agenda.length - 1)
    implicitHeight: 301 + holH + extraRows * 18

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceStars {
            x: 8; y: 8; width: 332; height: face.height - 4
            seed: 33; count: 45; hardN: 2
            t: amb.t; twinkle: face.motion
        }

        FaceLabel {
            bx: 22; by: 30
            text: (FaceKit.monthNames[face.vm] + " " + face.vy).toUpperCase()
            fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            id: nextArrow
            bx: 326; by: 30; align: "right"
            text: "›"; fam: "num"; px: 12; color: FaceKit.muted
            TapHandler { onTapped: face.viewOffset += 1 }
        }
        FaceLabel {
            bx: 326 - nextArrow.width - 12; by: 30; align: "right"
            text: "‹"; fam: "num"; px: 12; color: FaceKit.muted
            TapHandler { onTapped: face.viewOffset -= 1 }
        }
        FaceLabel {
            visible: face.viewOffset !== 0
            bx: 326 - nextArrow.width - 34; by: 30; align: "right"
            text: qsTr("TODAY"); fam: "tech"; px: 7; w: 700; color: FaceKit.l0; track: 1.2
            TapHandler { onTapped: face.viewOffset = 0 }
        }

        // tonight's moon
        FaceDisc {
            cx: 46; cy: 68; radius: 34; mid: 10 / 34
            c0: FaceKit.a(FaceKit.l6, 0.25); c1: FaceKit.a(FaceKit.l6, 0.25); c2: FaceKit.a(FaceKit.l6, 0)
        }
        FaceMoon { cx: 46; cy: 68; r: 20; phase: face.ph; lit: FaceKit.l6; dark: FaceKit.a(FaceKit.l4, 0.35) }
        FaceLabel {
            bx: 80; by: 62
            text: FaceKit.moonName(face.ph).toUpperCase()
            fam: "tech"; px: 9; w: 700; color: FaceKit.l5; track: 1.8
        }
        FaceLabel {
            bx: 80; by: 78
            text: qsTr("%1% lit · day %2 of 29.5").arg(Math.round(face.litFrac * 100)).arg(Math.floor(face.ph * 29.53))
            fam: "num"; px: 9; color: FaceKit.dim
        }
        FaceLabel {
            bx: 80; by: 93
            text: qsTr("Today · %1 %2").arg(FaceKit.dayNames[face.today.getDay()]).arg(face.today.getDate())
            px: 9.5; color: FaceKit.muted
        }

        // weekday letters, Monday first
        Repeater {
            model: [qsTr("M"), qsTr("T"), qsTr("W"), qsTr("T"), qsTr("F"), qsTr("S"), qsTr("S")]
            FaceLabel {
                required property string modelData
                required property int index
                bx: 22 + 43.4 * index + 21.7; by: 116; align: "center"
                text: modelData; fam: "tech"; px: 7; w: 700; color: FaceKit.dim
            }
        }
        Repeater {
            model: face.nDays
            Item {
                id: day
                required property int index
                readonly property int n: index + 1
                readonly property int idx: face.lead + index
                readonly property real dcx: 22 + 43.4 * (idx % 7) + 21.7
                readonly property real dcy: 134 + Math.floor(idx / 7) * 25
                readonly property bool isT: face.isThisMonth && n === face.today.getDate()
                readonly property bool past: face.viewOffset < 0 || (face.isThisMonth && n < face.today.getDate())
                readonly property int marks: face.host && face.host.countForDay ? face.host.countForDay(face.vy, face.vm, n) : 0
                Shape {
                    visible: day.isT
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: FaceKit.l0; strokeWidth: 1; fillColor: "transparent"
                        PathAngleArc { centerX: day.dcx; centerY: day.dcy; radiusX: 20; radiusY: 11; startAngle: 0; sweepAngle: 360 }
                    }
                }
                FaceMoon {
                    cx: day.dcx - 8; cy: day.dcy; r: 5.5
                    phase: FaceKit.moonPhase(new Date(face.vy, face.vm, day.n, 21))
                    lit: day.isT ? FaceKit.l6 : FaceKit.a(FaceKit.l5, day.past ? 0.5 : 0.85)
                    dark: FaceKit.a(FaceKit.l4, 0.3)
                }
                FaceLabel {
                    bx: day.dcx + 1; by: day.dcy + 3.5
                    text: String(day.n)
                    fam: "num"; px: 9; w: day.isT ? 700 : 400
                    color: day.isT ? FaceKit.l6 : day.past ? FaceKit.dim : FaceKit.muted
                }
                Rectangle { visible: day.marks > 0; x: day.dcx + 15; y: day.dcy - 7; width: 1; height: 5; color: FaceKit.warn }
                Rectangle { visible: day.marks > 0; x: day.dcx + 13; y: day.dcy - 5; width: 5; height: 1; color: FaceKit.warn }
                // the tap target for this day
                Item {
                    x: day.dcx - 21; y: day.dcy - 12; width: 43; height: 24
                    TapHandler { onTapped: Bus.openCalendar() }
                }
            }
        }

        // holiday names (grow the card)
        FaceLabel {
            visible: face.holH > 0
            bx: 22; by: 286; maxW: 304
            text: face.holidays
            px: 9; color: (Theme.mxBleed ? Theme.mbW : Theme.teal)
        }

        // NEXT
        Item {
            y: face.holH
            FaceLabel {
                bx: 22; by: 294
                text: qsTr("NEXT")
                fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.6
            }
            FaceLabel {
                visible: face.agenda.length === 0
                bx: 62; by: 294
                text: qsTr("Nothing scheduled.")
                px: 10; color: FaceKit.dim
            }
            Repeater {
                model: face.agenda
                Item {
                    required property var modelData
                    required property int index
                    readonly property real by: 294 + index * 18
                    FaceLabel {
                        id: whenLab
                        bx: 62; by: parent.by
                        text: FaceKit.when(new Date(parent.modelData.ts), new Date())
                        fam: "tech"; px: 10; w: 700; color: FaceKit.l0
                    }
                    FaceLabel {
                        bx: 326; by: parent.by; align: "right"
                        maxW: 326 - 62 - whenLab.width - 12
                        text: parent.modelData.text || parent.modelData.title || ""
                        px: 10; color: FaceKit.muted
                    }
                }
            }
        }
    }
}
