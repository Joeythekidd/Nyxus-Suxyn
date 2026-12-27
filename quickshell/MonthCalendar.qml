// Nyxus Suxyn — a compact month calendar, Monday-first.
//
// Ice day stone: today is an elevated chip, not a teal sweep fill.
// Weekday headers use the micro style, the same voice every other section
// header in the shell speaks in.
//
// ── 2026-11-27 · THE POLISH PASS (same component, same look) ────────────
// Used by the desktop calendar card, the clock popup and the side panel, so
// all three get this at once. What changed, and why:
//
//   · ONE COLUMN GRID, ON WHOLE PIXELS. The weekday letters were a RowLayout
//     and the days a GridLayout, so each letter sat wherever its own glyph
//     width put it: W, T and F stood 8 to 12 px to the right of their day
//     columns (measured on the live card). Letters and days now share one
//     integer column width; nothing lands on a half pixel.
//   · TODAY IS THE ONLY RING. A federal holiday used to wear the same ring as
//     today (11, 26 and 27 November 2026 were three identical rings). A
//     holiday is now a brighter numeral plus its pip. An embedder may name a
//     selected day (`selYear/selMonth/selDay`); it gets a thinner ring.
//   · THE PIPS HAVE THEIR OWN ROW. They were anchored to the cell foot and
//     drew on top of the stone's lower edge. They sit under it now.
//   · THE ARROWS ARE GEOMETRY with a real hit area (they were the 6 px `‹ ›`
//     glyphs themselves), and they answer hover and press. The month title
//     takes you back to today when another month is on show.
//   · Days answer hover and press. Text is drawn by the shell's crisp text
//     pipeline (Theme.textCrisp).
//
// The contract is unchanged: `now`, `viewYear`, `viewMonth`, and
// `daySelected(y, m, d)` on every tap. New and optional: the selected day, and
// `extraCount(y, m, d)` so a note with a due date can mark its day.
//
// ── 2026-12-21 · CRAFT v2 ───────────────────────────────────────────────
//   · TODAY'S RING IS A CLOCK. Round today's stone runs a 24-hour ring: the
//     part of the day that is over is lit, and a short needle stands where now
//     is (midnight at the top). It moves once a minute, never on a timer of its
//     own, and today is still the only ring on the card.
//   · THE REMINDER PIP TELLS HOW MANY. It widens with the day's load in four
//     steps (CalendarAgenda.loadLevel) instead of being one dot for one or nine.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "CalendarAgenda.js" as CalendarAgenda

Item {
    id: calRoot
    implicitWidth: 7 * 28
    implicitHeight: inner.implicitHeight

    property var now: new Date()
    property int viewYear: now.getFullYear()
    property int viewMonth: now.getMonth()   // 0-based

    // Optional: the day the embedder calls selected (-1 = none). Drawing only.
    property int selYear: -1
    property int selMonth: -1
    property int selDay: -1
    readonly property bool hasSelection: selDay > 0
    // Optional: function (y, m, d) -> int, one more mark for a day.
    property var extraCount: null

    // the minute of the day, so the ring redraws once a minute however often `now` is written
    readonly property int nowMinute: now.getHours() * 60 + now.getMinutes()
    readonly property bool onThisMonth: viewYear === now.getFullYear() && viewMonth === now.getMonth()

    readonly property var monthNames: ["January", "February", "March", "April",
                                       "May", "June", "July", "August",
                                       "September", "October", "November", "December"]

    // Ice day stone — same rungs as SetIceFace. Today was Theme.sweep0→sweep2
    // (`#0aa2d6` fill, banned). Magma none. Hover glacier[5], focus glacier[0].
    readonly property color iceElevated: Theme.elevated                 // #071318
    readonly property color iceSeam:     Theme.seamInk   // #4f7fa6
    readonly property color icePeak: Theme.litState[6]   // #eefcff
    readonly property color iceHover: Theme.litState[5]   // #b7e6f2
    readonly property color iceFocus: Theme.litState[0]   // #7fe8ff

    // Emitted when a day is tapped. The calendar does not own what happens
    // next — a month grid is the wrong place to host an editor — so it reports
    // the day and whoever embedded it decides. WIP-108: one store, many views.
    signal daySelected(int y, int m, int d)

    function daysInMonth(y, m) { return new Date(y, m + 1, 0).getDate(); }
    // Monday-first offset for the 1st of the month (0 = Monday).
    function firstOffset(y, m) { return (new Date(y, m, 1).getDay() + 6) % 7; }
    function step(delta) {
        var m = calRoot.viewMonth + delta, y = calRoot.viewYear;
        if (m < 0) { m = 11; y--; } else if (m > 11) { m = 0; y++; }
        calRoot.viewMonth = m; calRoot.viewYear = y;
    }
    function goToday() {
        calRoot.viewYear = calRoot.now.getFullYear();
        calRoot.viewMonth = calRoot.now.getMonth();
    }

    // ── TRK-2902 · THE GRID IS AS MANY ROWS AS THE MONTH HAS ────────────
    // Computed from the month, not counted by hand: offset + length, rounded
    // up to whole weeks. A 28-day February that begins on a Monday resolves
    // to FOUR rows.
    readonly property int gridRows:
        Math.ceil((calRoot.firstOffset(calRoot.viewYear, calRoot.viewMonth)
                   + calRoot.daysInMonth(calRoot.viewYear, calRoot.viewMonth)) / 7)

    // The one column grid: whole pixels, shared by the letters and the days.
    readonly property int cellW: Math.max(1, Math.floor(calRoot.width / 7))
    readonly property int gridX: Math.floor((calRoot.width - 7 * calRoot.cellW) / 2)
    readonly property int stone: 20
    readonly property int cellH: calRoot.stone + Theme.s1 + 3      // stone, gap, pip row
    readonly property int rowGap: Theme.s1

    // §11.1: a live control is a chip of the material. Ice day stones stay
    // the face; this is the shared edge, not a second fill (body/glaze/bleed
    // off so it does not veil the elevated chips).
    SeptGlassEdge {
        // one-surface-1212: the month grid is content printed on the panel's glass; a second glass edge around it is a
        // nested surface (the owner 12-12), so it is not drawn under the one-surface rule. Undo: glass_one_surface = false.
        visible: !Theme.oneSurface
        anchors.fill: parent
        radiusTL: Theme.r2
        radiusTR: Theme.r2
        radiusBR: Theme.r2
        radiusBL: Theme.r2
        edging: 0.30
        body: 0
        wash: 0
        glaze: 0
        bleed: 0
    }

    // A month arrow: geometry, a 24 px hit plate, hover and press.
    component Arrow: Item {
        id: arrow
        property string glyphName: "chevronLeft"
        signal tapped()
        width: 24; height: 24
        RoseFace {
            plain: true; asRow: true; hot: arrowHov.hovered; pressed: arrowTap.pressed
            anchors.fill: parent
            radius: Theme.s2
            color: Theme.soften(Theme.litState[5], arrowTap.pressed ? 0.26 : (arrowHov.hovered ? 0.16 : 0))
        }
        ChipGlyph {
            x: 4; y: 4
            name: arrow.glyphName
            color: arrowTap.pressed ? Theme.litState[0]
                 : (arrowHov.hovered ? Theme.swText : Theme.swBody)
        }
        HoverHandler { id: arrowHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: arrowTap; onTapped: arrow.tapped() }
    }

    ColumnLayout {
        id: inner
        anchors.fill: parent
        spacing: Theme.s3

        // ── header ───────────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            implicitHeight: 24

            Arrow {
                x: calRoot.gridX + Math.floor((calRoot.cellW - 24) / 2)
                glyphName: "chevronLeft"
                onTapped: calRoot.step(-1)
            }
            Text {
                id: title
                renderType: Theme.textCrisp
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round((parent.height - height) / 2)
                textFormat: Text.PlainText
                text: calRoot.monthNames[calRoot.viewMonth] + " " + calRoot.viewYear
                color: !calRoot.onThisMonth && titleTap.pressed ? calRoot.iceFocus : Theme.swText
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                font.weight: Font.Medium
                HoverHandler { enabled: !calRoot.onThisMonth; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: titleTap; enabled: !calRoot.onThisMonth; onTapped: calRoot.goToday() }
            }
            // Only when another month is on show: the way back, in the hot voice.
            Text {
                id: todayLink
                renderType: Theme.textCrisp
                visible: !calRoot.onThisMonth
                // On the title's baseline, on whole pixels.
                x: Math.round(title.x + title.width + Theme.s3)
                y: Math.round(title.y + title.baselineOffset - todayLink.baselineOffset)
                text: qsTr("TODAY")
                color: todayTap.pressed ? Theme.swText
                     : (todayHov.hovered ? calRoot.icePeak : Theme.rose ? Theme.weaveGlow : Theme.lookHot)
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                HoverHandler { id: todayHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: todayTap; onTapped: calRoot.goToday() }
            }
            Arrow {
                x: calRoot.gridX + 6 * calRoot.cellW + Math.floor((calRoot.cellW - 24) / 2)
                glyphName: "chevronRight"
                onTapped: calRoot.step(1)
            }
        }

        // ── weekday row: the same columns the days use ───────────────
        Item {
            Layout.fillWidth: true
            implicitHeight: 12
            Repeater {
                model: ["M", "T", "W", "T", "F", "S", "S"]
                delegate: Text {
                    required property var modelData
                    required property int index
                    renderType: Theme.textCrisp
                    // Centred over its column, on a whole pixel.
                    x: calRoot.gridX + index * calRoot.cellW
                       + Math.round((calRoot.cellW - implicitWidth) / 2)
                    textFormat: Text.PlainText
                    text: modelData
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                }
            }
        }

        // ── day grid ─────────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            implicitHeight: calRoot.gridRows * calRoot.cellH + (calRoot.gridRows - 1) * calRoot.rowGap

            Repeater {
                model: calRoot.gridRows * 7
                delegate: Item {
                    id: cell
                    required property int index
                    x: calRoot.gridX + (index % 7) * calRoot.cellW
                    y: Math.floor(index / 7) * (calRoot.cellH + calRoot.rowGap)
                    width: calRoot.cellW
                    height: calRoot.cellH

                    readonly property int dayNum: index - calRoot.firstOffset(calRoot.viewYear, calRoot.viewMonth) + 1
                    readonly property bool inMonth: dayNum >= 1 && dayNum <= calRoot.daysInMonth(calRoot.viewYear, calRoot.viewMonth)
                    readonly property bool isToday: inMonth
                        && dayNum === calRoot.now.getDate()
                        && calRoot.viewMonth === calRoot.now.getMonth()
                        && calRoot.viewYear === calRoot.now.getFullYear()
                    readonly property bool isSelected: inMonth && dayNum === calRoot.selDay
                        && calRoot.viewMonth === calRoot.selMonth && calRoot.viewYear === calRoot.selYear

                    // One read of the day's marks, not one per kind.
                    readonly property var marks: cell.inMonth
                        ? Holidays.forDay(calRoot.viewYear, calRoot.viewMonth, cell.dayNum) : []
                    function has(kind) {
                        for (var i = 0; i < cell.marks.length; i++)
                            if (cell.marks[i].kind === kind) return true;
                        return false;
                    }
                    readonly property bool isHoliday: cell.has("federal")
                    readonly property bool isObserved: cell.has("observed")
                    readonly property bool isObservance: cell.has("observance")
                    readonly property bool isDst: cell.has("dst")
                    readonly property bool isSeason: cell.has("season")
                    // Re-reads whenever the store changes: `Reminders.items` is
                    // reassigned on every write rather than mutated, precisely so
                    // this binding fires.
                    readonly property int reminderCount: (Reminders.items, cell.inMonth)
                        ? Reminders.countForDay(calRoot.viewYear, calRoot.viewMonth, cell.dayNum)
                        : 0
                    readonly property int extra: (cell.inMonth && calRoot.extraCount)
                        ? calRoot.extraCount(calRoot.viewYear, calRoot.viewMonth, cell.dayNum) : 0
                    Accessible.role: Accessible.StaticText
                    Accessible.name: cell.inMonth ? Qt.locale().toString(new Date(calRoot.viewYear, calRoot.viewMonth, cell.dayNum), "dddd d MMMM")
                        + (cell.isToday ? ", " + qsTr("today") : "") + (cell.isHoliday ? ", " + qsTr("holiday") : "")
                        + (cell.reminderCount > 0 ? ", " + qsTr("%n reminder(s)", "", cell.reminderCount) : "") : ""

                    // Today only is a stone. Rest days stay open — 42 elevated
                    // discs read as a waffle, not a month.
                    RoseFace {
                        // ROSE (PORT.md 3.5): today is a lit disc, the chosen day a woken rim
                        plain: true; small: true; roseRadius: calRoot.stone / 2; spillA: cell.isToday ? 0.6 : 0
                        rimRest: 0; inkBody: cell.isToday || cell.isSelected || cellHov.hovered
                        on: cell.isToday; hot: cellHov.hovered || cell.isSelected; pressed: cellTap.pressed
                        x: Math.floor((cell.width - calRoot.stone) / 2)
                        y: 0
                        width: calRoot.stone
                        height: calRoot.stone
                        radius: calRoot.stone / 2
                        visible: cell.inMonth
                        color: cellTap.pressed ? Theme.soften(calRoot.iceHover, 0.30)
                             : (cell.isToday ? calRoot.iceElevated
                             : (cell.isSelected ? Theme.soften(calRoot.iceHover, 0.14)
                             : (cellHov.hovered ? Theme.soften(calRoot.iceHover, 0.18) : "transparent")))
                        border.width: (cell.isToday || cell.isSelected || cellHov.hovered) ? 1 : 0
                        border.color: cell.isToday ? Theme.soften(Theme.weave, 0.85)     // copper weave: today's edge
                                    : (cell.isSelected ? Theme.soften(calRoot.iceHover, 0.70) : calRoot.iceHover)

                        Rectangle {
                            visible: cell.isToday && !Theme.rose
                            x: 6; y: 3
                            width: 8
                            height: 1
                            // TRK-3057 — teal catch, not glacier[6] ice.
                            color: Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.teal), cellHov.hovered ? 0.70 : 0.38)
                        }

                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: cell.dayNum
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: cell.isToday ? Font.DemiBold
                                       : (cell.isHoliday ? Font.Medium : Font.Normal)
                            color: cell.isToday ? (Theme.rose ? Theme.roseWhite : (Theme.mxBleed ? Theme.mbW : Theme.teal))
                                 : (cell.isHoliday ? Theme.tealInk : Theme.textSoft)
                        }
                    }

                    // Today's ring as a 24-hour clock (see the header). Made for one cell of the 42.
                    Loader {
                        active: cell.isToday
                        x: Math.floor((cell.width - calRoot.stone) / 2) - 2
                        y: -2
                        width: calRoot.stone + 4; height: width
                        sourceComponent: Item {
                            id: ring
                            readonly property real c: width / 2
                            readonly property real deg: calRoot.nowMinute / 4          // 1440 minutes round 360 degrees
                            // the light the needle throws: plum, under everything, gone before the next number
                            Rectangle {
                                z: -1
                                anchors.centerIn: parent
                                width: parent.width + 8; height: width; radius: width / 2
                                color: Theme.soften(Theme.calTodayPool, cellHov.hovered ? 0.55 : 0.38)
                                Behavior on color { ColorAnimation { duration: Theme.durHover } }
                            }
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeWidth: 1.5; strokeColor: Theme.soften(Theme.swText, 0.16); fillColor: "transparent"
                                    PathAngleArc { centerX: ring.c; centerY: ring.c; radiusX: ring.c - 0.75; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                                }
                                ShapePath {
                                    strokeWidth: 1.5; strokeColor: Theme.soften(Theme.swText, 0.78); fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                    PathAngleArc { centerX: ring.c; centerY: ring.c; radiusX: ring.c - 0.75; radiusY: radiusX; startAngle: -90; sweepAngle: ring.deg }
                                }
                            }
                            // the needle: across the ring, with a soft halo round its tip
                            Item {
                                anchors.fill: parent
                                rotation: ring.deg
                                Rectangle { x: ring.c - 2.5; y: -2.5; width: 5; height: 7; radius: 2.5; color: Theme.soften(Theme.swLight, 0.28) }
                                Rectangle { x: ring.c - 0.75; y: -2; width: 1.5; height: 5; radius: 0.75; antialiasing: true; color: Theme.swLight }
                            }
                        }
                    }

                    // The pip row, under the stone: reminder (ice), holiday or
                    // season (teal), daylight saving (gold glow), observance
                    // (quiet), and the embedder's extra mark (a note due: the
                    // note's own gold, square so it reads as a pin).
                    Row {
                        visible: cell.inMonth
                        spacing: Theme.s1
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: calRoot.stone + Theme.s1
                        Rectangle {
                            visible: cell.reminderCount > 0
                            width: 3 * CalendarAgenda.loadLevel(cell.reminderCount); height: 3; radius: 1       // 3, 6, 9, 12 px
                            color: calRoot.iceFocus
                        }
                        Rectangle {
                            visible: cell.isHoliday || cell.isSeason
                            width: 3; height: 3; radius: 1
                            color: Theme.rose ? Theme.rosePink : (Theme.mxBleed ? Theme.mbW : Theme.teal)
                        }
                        Rectangle {
                            visible: cell.isDst
                            width: 3; height: 3; radius: 1
                            color: Theme.swGoldGlow
                        }
                        Rectangle {
                            visible: (cell.isObservance || cell.isObserved) && !cell.isHoliday
                            width: 3; height: 3; radius: 1
                            color: Theme.swLabel
                        }
                        Rectangle {
                            visible: cell.extra > 0
                            width: 3; height: 3
                            color: (Theme.mxBleed ? Theme.mbW : Theme.gold)
                        }
                    }

                    HoverHandler { id: cellHov; enabled: cell.inMonth; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: cellTap
                        enabled: cell.inMonth
                        onTapped: calRoot.daySelected(calRoot.viewYear, calRoot.viewMonth, cell.dayNum)
                    }
                }
            }
        }
    }
}
