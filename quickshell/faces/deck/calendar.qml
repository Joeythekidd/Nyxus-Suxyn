// ENGINEERING DECK · Calendar (widget themes, 2026-11-20). Mockup dkCal():
// the month as a MISSION LOG — chamfered cells, finished days struck
// through, today inverted with a blinking cursor, reminder days carrying a
// warm corner, and the next reminder logged with a T-minus countdown.
// ‹ › page the viewed month; a day opens the Calendar (the editor lives
// there). Holiday names and a longer agenda grow the card downward.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null

    readonly property date today: host ? host.today : new Date()
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property var agenda: host && host.agenda ? host.agenda : []
    readonly property string holidays: host && host.holidayNames ? host.holidayNames : ""

    property int viewY: today.getFullYear()
    property int viewM: today.getMonth()
    onTodayChanged: { viewY = today.getFullYear(); viewM = today.getMonth(); }
    function page(d) {
        var mm = viewM + d, yy = viewY;
        if (mm < 0) { mm = 11; yy--; }
        if (mm > 11) { mm = 0; yy++; }
        viewM = mm; viewY = yy;
    }
    // Same-day entries read as a time, later ones as "Fri 21" (no store read).
    function when(ts, now) {
        return ts.toDateString() === now.toDateString() ? Qt.formatTime(ts, Prefs.timeFmt)
                                                        : Qt.formatDate(ts, "ddd d");
    }
    readonly property bool isNow: viewY === today.getFullYear() && viewM === today.getMonth()
    readonly property int lead: FaceKit.lead(viewY, viewM)
    readonly property int nDays: FaceKit.daysInMonth(viewY, viewM)
    readonly property int rows: FaceKit.rows(viewY, viewM)
    readonly property real todayKey: new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime()

    readonly property int holH: holidays.length > 0 ? 16 : 0
    readonly property int extra: Math.max(0, Math.min(3, agenda.length) - 1)
    implicitHeight: 301 + holH + extra * 18

    FaceAmbient { id: amb; active: face.motion }
    readonly property bool cursorOn: !motion || Math.sin(amb.t * 5) > 0

    DeckCard { cut: 14 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceLabel { bx: 22; by: 30; text: qsTr("MISSION LOG"); fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 2.4 }
        FaceLabel {
            bx: 296; by: 30; align: "right"
            text: Qt.formatDate(new Date(face.viewY, face.viewM, 1), "MMM yyyy").toUpperCase()
            fam: "num"; px: 9; w: 600; color: face.isNow ? FaceKit.muted : FaceKit.l5
        }
        Repeater {
            model: ["‹", "›"]
            Item {
                required property int index
                required property string modelData
                x: 302 + index * 14; y: 18; width: 12; height: 16
                FaceLabel { bx: 6; by: 12; align: "center"; text: parent.modelData; fam: "num"; px: 11; w: 600; color: FaceKit.muted }
                TapHandler { onTapped: face.page(parent.index === 0 ? -1 : 1) }
            }
        }

        Repeater {
            model: [qsTr("MO"), qsTr("TU"), qsTr("WE"), qsTr("TH"), qsTr("FR"), qsTr("SA"), qsTr("SU")]
            FaceLabel {
                required property int index
                required property string modelData
                bx: 22 + index * 43.4 + 3; by: 48
                text: modelData; fam: "tech"; px: 6.5; w: 700; track: 1
                color: index > 4 ? FaceKit.l0 : FaceKit.dim
            }
        }

        Repeater {
            model: face.rows * 7
            Item {
                id: cell
                required property int index
                readonly property int c: index % 7
                readonly property int r: Math.floor(index / 7)
                readonly property int n: index - face.lead + 1
                readonly property bool inMonth: n >= 1 && n <= face.nDays
                readonly property real dayKey: new Date(face.viewY, face.viewM, n).getTime()
                readonly property bool isT: inMonth && dayKey === face.todayKey
                readonly property bool past: inMonth && dayKey < face.todayKey
                readonly property bool hasEv: inMonth && face.host && face.host.countForDay
                                              && face.host.countForDay(face.viewY, face.viewM, n) > 0
                x: Theme.px(22 + c * 43.4); y: 54 + r * 27
                width: Theme.px(43.4 - 3); height: 25

                Chamfer {
                    visible: !cell.inMonth
                    width: Theme.px(43.4 - 3); height: 25; c1: 4; c2: 0
                    fill: FaceKit.a(FaceKit.l4, 0.08)
                }
                Chamfer {
                    visible: cell.inMonth
                    x: Theme.px(0.5); y: Theme.px(0.5); width: Theme.px(43.4 - 4); height: 24; c1: 4; c2: 0
                    fill: cell.isT ? FaceKit.l5 : FaceKit.a(FaceKit.void_, 0.4)
                    stroke: cell.isT ? "transparent" : FaceKit.a(FaceKit.l4, cell.past ? 0.2 : 0.4)
                }
                FaceLabel {
                    visible: cell.inMonth
                    bx: 5; by: 11
                    text: FaceKit.pad2(cell.n); fam: "num"; px: 9; w: cell.isT ? 700 : 400
                    color: cell.isT ? FaceKit.void_ : cell.past ? FaceKit.a(FaceKit.dim, 0.8) : FaceKit.text
                }
                // struck through: a finished day
                Rectangle {
                    visible: cell.past
                    x: Theme.px(22 + 6 - 7.2); y: Theme.px(25 / 2 - 0.5)
                    width: Theme.px(14.4); height: 1
                    rotation: -56
                    antialiasing: true
                    color: FaceKit.a(FaceKit.l4, 0.45)
                }
                // a reminder: the warm corner
                Rectangle {
                    visible: cell.hasEv
                    x: Theme.px(43.4 - 12); y: 25 - 8; width: 7; height: 7
                    color: "transparent"
                    clip: true
                    Rectangle {
                        width: 10; height: 10
                        x: Theme.px(2.1); y: Theme.px(2.1)
                        rotation: 45
                        transformOrigin: Item.Center
                        color: cell.isT ? FaceKit.void_ : FaceKit.warn
                        antialiasing: true
                    }
                }
                Rectangle {
                    visible: cell.isT && face.cursorOn
                    x: 5; y: 16; width: 8; height: 2
                    color: FaceKit.void_
                }
                TapHandler { enabled: cell.inMonth; onTapped: Bus.openCalendar() }
            }
        }

        // holiday names, when today has one
        FaceLabel {
            visible: face.holH > 0
            bx: 22; by: 232; maxW: 304
            text: face.holidays.toUpperCase(); fam: "num"; px: 8.5; w: 600; color: FaceKit.l0
        }

        Item {
            id: log
            y: face.holH
            readonly property var e0: face.agenda.length > 0 ? face.agenda[0] : null
            SectionLabel {
                ly: 232
                text: face.agenda.length === 1 ? qsTr("NEXT · 1 ENTRY")
                      : qsTr("NEXT · %1 ENTRIES").arg(face.agenda.length)
            }
            FaceLabel {
                visible: log.e0 !== null
                bx: 22; by: 252
                text: log.e0 ? "[" + face.when(new Date(log.e0.ts), face.today) + "]" : ""
                fam: "num"; px: 10; w: 700; color: FaceKit.l0
            }
            FaceLabel {
                visible: log.e0 !== null
                bx: 326; by: 252; align: "right"
                text: log.e0 ? FaceKit.tMinus(new Date(log.e0.ts), face.today) : ""
                fam: "num"; px: 9.5; color: FaceKit.dim
            }
            FaceLabel {
                bx: 22; by: 270; maxW: 304
                text: log.e0 ? String(log.e0.text || log.e0.title || "").toUpperCase() : qsTr("NO ENTRIES")
                fam: "num"; px: 10; w: 600; color: log.e0 ? FaceKit.text : FaceKit.dim
            }
            Repeater {
                model: face.extra
                Item {
                    id: er
                    required property int index
                    readonly property var e: face.agenda[index + 1]
                    readonly property real ry: 288 + index * 18
                    FaceLabel {
                        id: ew
                        bx: 22; by: er.ry
                        text: er.e ? "[" + face.when(new Date(er.e.ts), face.today) + "]" : ""
                        fam: "num"; px: 9; w: 700; color: FaceKit.l0
                    }
                    FaceLabel {
                        bx: 22 + ew.width + 8; by: er.ry; maxW: 296 - ew.width
                        text: er.e ? String(er.e.text || er.e.title || "").toUpperCase() : ""
                        fam: "num"; px: 9; w: 600; color: FaceKit.muted
                    }
                }
            }
            FaceLabel {
                bx: 22; by: 288 + face.extra * 18
                text: qsTr("END OF LOG"); fam: "tech"; px: 7; w: 500
                color: FaceKit.a(FaceKit.dim, 0.7); track: 2
            }
        }
    }
}
