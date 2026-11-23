// CRYO BANK · Calendar (widget themes, 2026-11-20). Each day is a glass
// bubble: past days are full, today fills as the day goes on (with a
// ripple), and reminder days carry a warm droplet. Mockup cyCal();
// coordinates are the mockup's (layer space) in `m` at -6,-6.
//
// Host: the calendar chip — today, agenda (≤ 3 of {ts, text}),
// countForDay(y, m, d), holidayNames, motionOn. ‹ › page a local view
// month; a day tap hands off to the Calendar app (Bus.openCalendar()).
//
// Cost: only TODAY's bubble takes the ambient clock; the past days are
// still glass (their uniforms never change per frame).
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
    readonly property real dayFrac: (today.getHours() * 3600 + today.getMinutes() * 60 + today.getSeconds()) / 86400

    // growth: a holiday line, and each agenda entry past the first
    readonly property real holidayH: holidays.length > 0 ? 14 : 0
    readonly property real agendaH: Math.max(0, agenda.length - 1) * 18
    implicitHeight: 301 + holidayH + agendaH

    property int viewOffset: 0
    readonly property int viewY: { var d = new Date(today.getFullYear(), today.getMonth() + viewOffset, 1); return d.getFullYear(); }
    readonly property int viewM: { var d = new Date(today.getFullYear(), today.getMonth() + viewOffset, 1); return d.getMonth(); }
    readonly property int lead: FaceKit.lead(viewY, viewM)
    readonly property int nDays: FaceKit.daysInMonth(viewY, viewM)
    readonly property real todayKey: new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime()

    FaceAmbient { id: amb; active: face.motion }

    FaceGround { r: 12 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12
        readonly property real cw: 43.4

        FaceLabel {
            bx: 22; by: 30
            text: FaceKit.monthNames[face.viewM].toUpperCase() + " " + face.viewY
            fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            id: nextM
            bx: 326; by: 30; align: "right"
            text: "›"; fam: "num"; px: 12; color: FaceKit.muted
            TapHandler { onTapped: face.viewOffset++ }
        }
        FaceLabel {
            bx: nextM.x - 12; by: 30; align: "right"
            text: "‹"; fam: "num"; px: 12; color: FaceKit.muted
            TapHandler { onTapped: face.viewOffset-- }
        }
        Repeater {
            model: ["M", "T", "W", "T", "F", "S", "S"]
            FaceLabel {
                required property var modelData
                required property int index
                bx: 22 + m.cw * index + m.cw / 2; by: 50; align: "center"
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
                readonly property real cx: 22 + m.cw * (idx % 7) + m.cw / 2
                readonly property real cy: 70 + Math.floor(idx / 7) * 29
                readonly property real key: new Date(face.viewY, face.viewM, n).getTime()
                readonly property bool isT: key === face.todayKey
                readonly property bool past: key < face.todayKey
                readonly property bool hasRem: face.host ? face.host.countForDay(face.viewY, face.viewM, n) > 0 : false
                readonly property real rr: 12

                FaceFluid {
                    visible: day.past || day.isT
                    x: day.cx - day.rr; y: day.cy - day.rr; width: 2 * day.rr; height: 2 * day.rr
                    radius: day.rr
                    level: day.isT ? face.dayFrac : 1
                    t: day.isT ? amb.t : 0
                    seed: day.n
                    amp: day.isT ? 1.6 : 0.8
                    fluidTop: FaceKit.a(day.isT ? FaceKit.l6 : FaceKit.l5, day.isT ? 0.95 : 0.4)
                    fluidMid: FaceKit.a(FaceKit.mix(day.isT ? FaceKit.l6 : FaceKit.l5, FaceKit.deep, 0.25), day.isT ? 0.95 : 0.47)
                    fluidDeep: FaceKit.a(FaceKit.deep, day.isT ? 0.95 : 0.55)
                    swirlA: FaceKit.a(FaceKit.l6, day.isT ? 0.2 : 0)
                    swirlB: FaceKit.a(FaceKit.l0, day.isT ? 0.2 : 0)
                    bg: "transparent"
                    glass: FaceKit.a(FaceKit.l5, day.isT ? 0.9 : 0.35)
                    highlight: 0
                }
                Rectangle {
                    visible: !day.past && !day.isT
                    x: day.cx - day.rr; y: day.cy - day.rr; width: 2 * day.rr; height: width; radius: day.rr
                    color: "transparent"; border.width: 1; border.color: FaceKit.a(FaceKit.l5, 0.35)
                    antialiasing: true
                }
                Rectangle {
                    x: day.cx - 7; y: day.cy - 8; width: 4; height: 4; radius: 2
                    color: FaceKit.a(FaceKit.white, 0.2); antialiasing: true
                }
                // today's ripple
                Rectangle {
                    visible: day.isT && face.motion
                    readonly property real rp: (amb.t * 0.8) % 1
                    readonly property real rad: day.rr + rp * 7
                    x: day.cx - rad; y: day.cy - rad; width: 2 * rad; height: width; radius: rad
                    color: "transparent"; border.width: 1
                    border.color: FaceKit.a(FaceKit.l0, 0.6 * (1 - rp))
                    antialiasing: true
                }
                FaceLabel {
                    bx: day.cx; by: day.cy + 3.5; align: "center"
                    text: String(day.n); fam: "num"
                    px: day.isT ? 10 : 9; w: day.isT ? 700 : 500
                    // today reads void on the fluid once it is past half full, peak before
                    color: day.isT ? (face.dayFrac > 0.45 ? FaceKit.void_ : FaceKit.l6) : day.past ? FaceKit.text : FaceKit.muted
                }
                Shape {
                    visible: day.hasRem
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "transparent"; fillColor: FaceKit.warn
                        PathSvg {
                            path: "M " + (day.cx + 10) + " " + (day.cy - 13)
                                  + " Q " + (day.cx + 14) + " " + (day.cy - 7) + " " + (day.cx + 10) + " " + (day.cy - 5)
                                  + " Q " + (day.cx + 6) + " " + (day.cy - 7) + " " + (day.cx + 10) + " " + (day.cy - 13) + " Z"
                        }
                    }
                }
                // hit box for the tap
                Item { x: day.cx - day.rr; y: day.cy - day.rr; width: 2 * day.rr; height: width
                    TapHandler { onTapped: Bus.openCalendar() } }
            }
        }

        FaceLabel {
            visible: face.holidays.length > 0
            bx: 22; by: 244; maxW: 304
            text: face.holidays; px: 9; color: FaceKit.l0
        }

        Item {
            y: face.holidayH
            width: 348
            Rectangle { x: 22; y: 250; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
            FaceLabel {
                bx: 22; by: 268
                text: qsTr("NEXT"); fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.6
            }
            FaceLabel {
                visible: face.agenda.length > 0
                bx: 326; by: 268; align: "right"
                text: String(face.agenda.length); fam: "num"; px: 9; color: FaceKit.muted
            }
            FaceLabel {
                visible: face.agenda.length === 0
                bx: 22; by: 288
                text: qsTr("Nothing scheduled."); px: 10; color: FaceKit.dim
            }
            Repeater {
                model: face.agenda
                Item {
                    id: ag
                    required property var modelData
                    required property int index
                    readonly property real ry: 288 + index * 18
                    FaceLabel {
                        id: wh
                        bx: 22; by: ag.ry
                        text: FaceKit.when(new Date(ag.modelData.ts), new Date())
                        fam: "tech"; px: 10; w: 700; color: FaceKit.l0
                    }
                    FaceLabel {
                        bx: wh.x + wh.width + 10; by: ag.ry; maxW: 326 - (wh.x + wh.width + 10)
                        text: ag.modelData.text || ag.modelData.title || ""
                        px: 10.5; color: FaceKit.muted
                    }
                }
            }
        }
    }
}
