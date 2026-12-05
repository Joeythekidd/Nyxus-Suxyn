// REACTOR CORE · Calendar (widget themes, 2026-11-20). The month as a ring
// of days: past days are lit segments, today burns with a beam from the
// core, weekday letters ride the inner ring, reminder days carry a warm
// tick. NEXT sits underneath and grows downward with holidays / a longer
// agenda, as the classic chip does. Mockup rxCal().
import QtQuick
import "../.."

Item {
    id: face
    property var host: null

    readonly property date today: host ? host.today : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property var agenda: host && host.agenda ? host.agenda : []
    readonly property string holiday: host && host.holidayNames ? host.holidayNames : ""

    // The month on show. ‹ › move it; a new day brings it home.
    property int viewY: today.getFullYear()
    property int viewM: today.getMonth()
    onTodayChanged: { viewY = today.getFullYear(); viewM = today.getMonth(); }
    function shift(d) {
        var mm = viewM + d, yy = viewY;
        if (mm < 0) { mm = 11; yy--; } else if (mm > 11) { mm = 0; yy++; }
        viewY = yy; viewM = mm;
    }
    readonly property bool isThisMonth: viewY === today.getFullYear() && viewM === today.getMonth()
    readonly property int nDays: FaceKit.daysInMonth(viewY, viewM)
    readonly property int lead: FaceKit.lead(viewY, viewM)
    readonly property int todayN: isThisMonth ? today.getDate() : -1
    // Days before this one are "past": all of an earlier month, none of a later one.
    readonly property int pastBefore: isThisMonth ? today.getDate()
        : ((viewY < today.getFullYear() || (viewY === today.getFullYear() && viewM < today.getMonth())) ? 99 : 0)

    readonly property int rowsShown: Math.max(1, Math.min(3, agenda.length))
    implicitHeight: 301 + (holiday !== "" ? 18 : 0) + (rowsShown - 1) * 18

    FaceAmbient { id: amb; active: face.motion }

    readonly property real cx: 174
    readonly property real cy: 158
    readonly property real step: 360 / nDays

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel {
            bx: 22; by: 30
            text: FaceKit.monthNames[face.viewM].toUpperCase() + " " + face.viewY
            fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            id: prevL
            bx: 306; by: 30; align: "right"
            text: "‹"; fam: "num"; px: 12; color: FaceKit.muted
            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: face.shift(-1) }
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: "›"; fam: "num"; px: 12; color: FaceKit.muted
            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: face.shift(1) }
        }

        // The ring of days: cached as one texture (re-rendered when a value
        // changes), so the containment ring's 30 fps turn composites a quad.
        Item {
            width: 348; height: m.height
            layer.enabled: true
            layer.textureSize: Theme.texSize(width, height)
            layer.smooth: true
            FaceDisc {
                cx: face.cx; cy: face.cy; radius: 110; mid: 0.6
                c0: FaceKit.a(FaceKit.l0, 0.12); c1: FaceKit.a(FaceKit.l0, 0.036); c2: FaceKit.a(FaceKit.l0, 0)
            }

            Repeater {
                model: face.nDays
                Item {
                    id: day
                    required property int index
                    readonly property int n: index + 1
                    readonly property real a0: -90 + index * face.step
                    readonly property real am: (a0 + face.step / 2) * Math.PI / 180
                    readonly property bool isT: n === face.todayN
                    readonly property bool past: n < face.pastBefore
                    readonly property bool ev: face.host ? face.host.countForDay(face.viewY, face.viewM, n) > 0 : false
                    readonly property int wd: (face.lead + index) % 7
                    FaceArc {
                        cx: face.cx; cy: face.cy; r: 88; lw: day.isT ? 11 : 8
                        a0: day.a0 + 0.8; sweep: face.step - 1.6; n: 0; frac: 1
                        on: day.isT ? FaceKit.l6 : day.past ? FaceKit.a(FaceKit.l5, 0.7) : FaceKit.a(FaceKit.l4, 0.22)
                        off: "transparent"
                        glow: day.isT ? 0.35 : 0
                    }
                    FaceArc {
                        visible: day.ev
                        cx: face.cx; cy: face.cy; r: 97; lw: 2
                        a0: day.a0 + 2; sweep: Math.max(0.5, face.step - 4); n: 0; frac: 1
                        on: FaceKit.warn; off: "transparent"
                    }
                    FaceLabel {
                        bx: face.cx + Math.cos(day.am) * 109; by: face.cy + Math.sin(day.am) * 109 + 3; align: "center"
                        text: String(day.n)
                        fam: "num"; px: day.isT ? 10 : 8.5; w: day.isT ? 700 : 400
                        color: day.isT ? FaceKit.l6 : day.past ? FaceKit.muted : FaceKit.dim
                    }
                    FaceLabel {
                        bx: face.cx + Math.cos(day.am) * 75; by: face.cy + Math.sin(day.am) * 75 + 2.5; align: "center"
                        text: "MTWTFSS"[day.wd]
                        fam: "tech"; px: 6; w: 700
                        color: day.wd > 4 ? FaceKit.a(FaceKit.l0, 0.8) : FaceKit.a(FaceKit.dim, 0.7)
                    }
                }
            }

            // the beam from the core to today
            RxSpin {
                visible: face.todayN > 0
                cx: face.cx; cy: face.cy
                rotation: -90 + (face.todayN - 0.5) * face.step
                Rectangle {
                    x: 48; y: -1; width: 34; height: 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: FaceKit.a(FaceKit.l0, 0) }
                        GradientStop { position: 1.0; color: FaceKit.a(FaceKit.l6, 0.7) }
                    }
                }
            }
        }
        // a slow dashed containment ring (rotated, never re-dashed)
        RxSpin {
            cx: face.cx; cy: face.cy
            rotation: amb.t * 6 / 62 * 180 / Math.PI
            Item {
                x: -66; y: -66; width: 132; height: 132
                layer.enabled: true
                layer.textureSize: Theme.texSize(width, height)
                layer.smooth: true
                FaceArc { cx: 66; cy: 66; r: 62; lw: 1; a0: 0; sweep: 360; n: 56; gapDeg: 4.6; frac: 1; on: FaceKit.a(FaceKit.l5, 0.3); off: "transparent" }
            }
        }
        FaceDisc {
            cx: face.cx; cy: face.cy; radius: 46; mid: 0.5
            c0: FaceKit.a(FaceKit.l0, 0.25); c1: FaceKit.mix(FaceKit.a(FaceKit.l0, 0.25), FaceKit.a(FaceKit.void_, 0.9), 0.5); c2: FaceKit.a(FaceKit.void_, 0.9)
            stroke: FaceKit.a(FaceKit.l5, 0.35)
        }
        FaceLabel {
            bx: face.cx; by: face.cy - 20; align: "center"
            text: FaceKit.dayNames[face.today.getDay()].toUpperCase()
            fam: "tech"; px: 6.5; w: 700; color: FaceKit.dim; track: 1.6
        }
        FaceLabel {
            bx: face.cx; by: face.cy + 13; align: "center"
            text: String(face.today.getDate())
            fam: "tech"; px: 30; w: 900; color: FaceKit.l6
        }
        FaceLabel {
            bx: face.cx; by: face.cy + 28; align: "center"
            text: face.today.getDate() + " / " + FaceKit.daysInMonth(face.today.getFullYear(), face.today.getMonth())
            fam: "num"; px: 7.5; color: FaceKit.dim
        }
        // a day tap hands off to the Calendar, as the classic grid does
        Item {
            x: face.cx - 122; y: face.cy - 122; width: 244; height: 244
            TapHandler { onTapped: Bus.openCalendar() }
        }

        Rectangle { x: 22; y: 276; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
        FaceLabel {
            visible: face.holiday !== ""
            bx: 22; by: 292; maxW: 304
            text: face.holiday
            px: 9; color: FaceKit.l0
        }
        readonly property real y0: face.holiday !== "" ? 310 : 292
        FaceLabel {
            bx: 22; by: m.y0
            text: qsTr("NEXT"); fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.6
        }
        FaceLabel {
            visible: face.agenda.length === 0
            bx: 64; by: m.y0
            text: qsTr("Nothing scheduled."); px: 10; color: FaceKit.dim
        }
        Repeater {
            model: face.agenda.slice(0, 3)
            Item {
                id: ag
                required property var modelData
                required property int index
                readonly property real by: m.y0 + index * 18
                FaceLabel {
                    id: whenL
                    bx: 64; by: ag.by
                    text: FaceKit.when(new Date(ag.modelData.ts), new Date())
                    fam: "tech"; px: 10; w: 700; color: FaceKit.l0
                }
                FaceLabel {
                    bx: 326; by: ag.by; align: "right"
                    maxW: Math.max(40, 326 - (64 + whenL.width + 10))
                    text: ag.modelData.text || ag.modelData.title || ""
                    px: 10; color: FaceKit.muted
                }
            }
        }
    }
}
