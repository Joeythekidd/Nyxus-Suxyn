// MONOLITH · Calendar (widget themes, 2026-11-20). Today's date as the
// slab, the whole month as a micro grid on the right, NEXT plus a countdown
// as rail cells. Mockup moCal(); mockup coordinates via `m`.
//
// Grows downward like the classic chip: extra agenda entries (up to three)
// and today's holiday names push the barcode footer down.
import QtQuick
import "../.."
import "."

Item {
    id: face
    property var host: null

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property date today: host ? host.today : new Date()
    readonly property var agenda: host && host.agenda ? host.agenda : []
    readonly property var first: agenda.length > 0 ? agenda[0] : null
    readonly property string holidays: host && host.holidayNames ? host.holidayNames : ""
    readonly property int extraRows: Math.max(0, Math.min(3, agenda.length) - 1)
    readonly property real extra: extraRows * 18 + (holidays !== "" ? 18 : 0)
    implicitHeight: 301 + extra

    // the month on view (‹ › move it; today's slab never moves)
    property int viewY: today.getFullYear()
    property int viewM: today.getMonth()
    onTodayChanged: { viewY = today.getFullYear(); viewM = today.getMonth(); }
    function shift(d) {
        var mm = viewM + d, yy = viewY;
        if (mm < 0) { mm = 11; yy--; }
        if (mm > 11) { mm = 0; yy++; }
        viewM = mm; viewY = yy;
    }
    readonly property bool viewingNow: viewY === today.getFullYear() && viewM === today.getMonth()
    readonly property int lead: FaceKit.lead(viewY, viewM)
    readonly property int nDays: FaceKit.daysInMonth(viewY, viewM)
    readonly property int todayKey: today.getFullYear() * 10000 + today.getMonth() * 100 + today.getDate()

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 4 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        RailRuler { y0: 20; y1: 296 + face.extra }

        FaceLabel {
            bx: 26; by: 36
            text: FaceKit.dayNames[face.today.getDay()].toUpperCase()
            fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 3
        }
        SlabText {
            text: String(face.today.getDate())
            bx: 26; by: 140; px: 104; maxW: 150
            t: amb.t; motion: face.motion
        }
        FaceLabel {
            bx: 26; by: 162
            text: FaceKit.monthNames[face.today.getMonth()].toUpperCase() + " " + face.today.getFullYear()
            fam: "tech"; px: 8; w: 700; color: FaceKit.l5; track: 2
        }

        // month navigation (and the month on view when it is not this one)
        FaceLabel {
            visible: !face.viewingNow
            bx: 296; by: 36; align: "right"
            text: Qt.formatDate(new Date(face.viewY, face.viewM, 1), "MMM yyyy").toUpperCase()
            fam: "tech"; px: 6.8; w: 700; color: FaceKit.l0; track: 1.2
        }
        FaceLabel {
            bx: 306; by: 36; align: "center"
            text: "‹"; fam: "num"; px: 10; color: FaceKit.muted
            TapHandler { onTapped: face.shift(-1) }
        }
        FaceLabel {
            bx: 320; by: 36; align: "center"
            text: "›"; fam: "num"; px: 10; color: FaceKit.muted
            TapHandler { onTapped: face.shift(1) }
        }

        readonly property real gx: 190
        readonly property real cw: 19.4
        Repeater {
            model: 7
            FaceLabel {
                required property int index
                bx: m.gx + m.cw * index + m.cw / 2; by: 54; align: "center"
                text: "MTWTFSS"[index]
                fam: "tech"; px: 6.5; w: 700
                color: index > 4 ? FaceKit.l0 : FaceKit.dim
            }
        }
        Repeater {
            model: face.nDays
            Item {
                required property int index
                readonly property int n: index + 1
                readonly property int idx: face.lead + index
                readonly property real cx: m.gx + m.cw * (idx % 7) + m.cw / 2
                readonly property real cy: 70 + Math.floor(idx / 7) * 17
                readonly property int key: face.viewY * 10000 + face.viewM * 100 + n
                readonly property bool isT: key === face.todayKey
                readonly property bool past: key < face.todayKey
                readonly property bool marked: face.host ? face.host.countForDay(face.viewY, face.viewM, n) > 0 : false
                Rectangle {
                    visible: parent.isT
                    x: parent.cx - 9; y: parent.cy - 9; width: 18; height: 13
                    color: FaceKit.l5
                }
                FaceLabel {
                    bx: parent.cx; by: parent.cy; align: "center"
                    text: String(parent.n)
                    fam: "num"; px: 8.5; w: parent.isT ? 700 : 400
                    color: parent.isT ? FaceKit.void_ : parent.past ? FaceKit.dim : FaceKit.text
                }
                Rectangle {
                    visible: parent.marked
                    x: parent.cx - 4; y: parent.cy + 2.5; width: 8; height: 1.2
                    color: parent.isT ? FaceKit.void_ : FaceKit.warn
                }
            }
        }
        // a day hands off to the Calendar app (the grid carries the section, not the day)
        MouseArea {
            x: m.gx; y: 58; width: m.cw * 7; height: 6 * 17 + 6
            onClicked: Bus.openCalendar()
        }

        Rectangle { x: 26; y: 186; width: 300; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
        MonoCell {
            x: 26; y: 194; w: 140; valSize: 14
            tag: qsTr("NEXT")
            val: face.first ? FaceKit.when(new Date(face.first.ts), face.today) : "—"
        }
        FaceLabel {
            bx: 26; by: 240; maxW: 300
            text: face.first ? (face.first.text || face.first.title || "") : qsTr("Nothing scheduled.")
            px: 11; color: face.first ? FaceKit.muted : FaceKit.dim
        }
        MonoCell {
            x: 186; y: 194; w: 140; valSize: 14
            tag: qsTr("COUNTDOWN")
            val: face.first ? FaceKit.tMinus(new Date(face.first.ts), face.today) : "—"
            frac: face.first ? 1 - FaceKit.clamp((face.first.ts - face.today.getTime()) / 86400000) : -1
        }

        // the rest of the agenda, then today's holidays: the card grows down
        Repeater {
            model: face.extraRows
            Item {
                required property int index
                readonly property var ev: face.agenda[index + 1]
                FaceLabel {
                    bx: 26; by: 258 + index * 18
                    text: parent.ev ? FaceKit.when(new Date(parent.ev.ts), face.today) : ""
                    fam: "num"; px: 9.5; w: 600; color: FaceKit.l0
                }
                FaceLabel {
                    bx: 100; by: 258 + index * 18; maxW: 226
                    text: parent.ev ? (parent.ev.text || parent.ev.title || "") : ""
                    px: 10; color: FaceKit.muted
                }
            }
        }
        FaceLabel {
            visible: face.holidays !== ""
            bx: 26; by: 258 + face.extraRows * 18; maxW: 300
            text: face.holidays
            px: 9; color: (Theme.mxBleed ? Theme.mbW : Theme.teal)
        }

        Rectangle { x: 26; y: 262 + face.extra; width: 300; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
        Barcode { x: 26; y: 272 + face.extra; seed: 78; span: 84 }
        FaceLabel {
            bx: 326; by: 282 + face.extra; align: "right"
            text: qsTr("WK %1 · DAY %2 · %3 LEFT").arg(FaceKit.isoWeek(face.today))
                  .arg(FaceKit.dayOfYear(face.today))
                  .arg(FaceKit.daysInMonth(face.today.getFullYear(), face.today.getMonth()) - face.today.getDate())
            fam: "tech"; px: 6.8; w: 500; color: FaceKit.dim; track: 1.2
        }
    }
}
