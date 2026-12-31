pragma ComponentBehavior: Bound
import QtQuick

// ── CALENDAR · THE MINI MONTH ───────────────────────────────────────────────
// One small month: the navigator at the top of the rail, the date picker in the
// event editor and the twelve tiles of the year view are all this control.
//
//   viewYear / viewMonth   the month shown (it pages itself with ‹ ›; `paged(y, m)`
//                          tells the owner, who may follow)
//   selIso, todayIso       the chosen day (ring) and today (filled stone)
//   rangeA / rangeB        a band behind a span of days (the week on screen)
//   weekStart              1 = Monday, 0 = Sunday
//   marks(iso) -> int      how many events a day has: a dot (1), two dots (2+)
//   heat(iso) -> int       YEAR VIEW: a wash whose strength follows the count
//   showNav / showWeeks    the ‹ › arrows / ISO week numbers in a left column
//
//   picked(y, m, d)        a day was tapped     titleTapped()   the month name was
//   doublePicked(y, m, d)  ...double-tapped                     tapped (year view)
//
// Theme tokens only; every position is a whole pixel.
Item {
    id: mm

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    property string selIso: ""
    property string todayIso: ""
    property string rangeA: ""
    property string rangeB: ""
    property int weekStart: 1
    property var marks: null
    property var heat: null
    property int heatMax: 4
    property bool showNav: true
    property bool showWeeks: false
    property var host: null               // T-0304: the window this month is born with; its days come in after that window (AppPolicy.fill). null: with the month
    property int hostRank: 2              // which of the window's parts comes first
    property bool titleBig: false
    property bool fill: false             // T-0265: the rows grow to the height given (the year's months fill their part of the window)
    property string note: ""             // a word at the end of the month's name (the year: how many events)

    signal picked(int y, int m, int d)
    signal doublePicked(int y, int m, int d)
    signal titleTapped()
    signal paged(int y, int m)

    readonly property var names: ["January", "February", "March", "April", "May", "June", "July",
                                  "August", "September", "October", "November", "December"]
    readonly property int headH: 26
    // BREATHING ROOM (T-0187). The month's name and the arrows shared the row with nothing between them: in the
    // rail of a window at its usual size "December  2026" ran into the ‹ arrow. The name now keeps `navGap`
    // clear of the arrows. Where the longest month of the year would not fit that way, EVERY month is written
    // short ("Dec  2026"), so the title does not change its form while you page; and it is cut with an ellipsis
    // before it could ever reach the arrows.
    readonly property int navBtn: 22
    readonly property int navW: mm.showNav ? 2 * mm.navBtn + 2 : 0
    readonly property int navGap: Theme.s5
    readonly property int titleX: mm.weekW + 4
    // T-0276: the word before the arrows takes its room from the month's name, which is written short then; where even the
    // short name would not stand beside it, the word gives way to a dash
    readonly property real noteRoom: mm.showNav && noteT.visible ? noteT.implicitWidth + Theme.s4 : 0
    readonly property bool noteTight: {
        var w = 0;
        for (var i = 0; i < mm.names.length; i++) w = Math.max(w, ttlFm.advanceWidth(mm.names[i].slice(0, 3) + mm.titleTail));
        return mm.showNav && w + noteM.advanceWidth(mm.note) + Theme.s4 > mm.titleRoom;
    }
    FontMetrics { id: noteM; font: noteT.font }
    readonly property real titleRoom: Math.max(0, mm.width - mm.titleX - (mm.showNav ? mm.navW + mm.navGap : 0))
    readonly property string titleTail: mm.titleBig ? "" : "  " + mm.viewYear
    readonly property real titleWidest: {
        var w = 0;
        for (var i = 0; i < mm.names.length; i++) w = Math.max(w, ttlFm.advanceWidth(mm.names[i] + mm.titleTail));
        return w + mm.noteRoom;
    }
    readonly property bool titleShort: mm.titleWidest > mm.titleRoom
    FontMetrics { id: ttlFm; font: ttl.font }
    readonly property int dowH: 16
    readonly property int weekW: mm.showWeeks ? 18 : 0
    readonly property int cellW: Math.max(14, Math.floor((mm.width - mm.weekW) / 7))
    readonly property int cellH: Math.max(14, Math.min(mm.cellW, mm.fill ? Math.min(44, Math.floor((mm.height - mm.headH - mm.dowH - 2) / 6)) : 26))
    readonly property int off: (new Date(mm.viewYear, mm.viewMonth, 1).getDay() - mm.weekStart + 7) % 7
    implicitHeight: mm.headH + mm.dowH + 6 * mm.cellH + 2

    function pad(n) { return (n < 10 ? "0" : "") + n; }
    function isoOf(dt) { return dt.getFullYear() + "-" + mm.pad(dt.getMonth() + 1) + "-" + mm.pad(dt.getDate()); }
    function step(n) {
        var t = mm.viewYear * 12 + mm.viewMonth + n;
        mm.viewYear = Math.floor(t / 12);
        mm.viewMonth = t - mm.viewYear * 12;
        mm.paged(mm.viewYear, mm.viewMonth);
    }
    function isoWeek(dt) {
        var t = new Date(Date.UTC(dt.getFullYear(), dt.getMonth(), dt.getDate()));
        var day = (t.getUTCDay() + 6) % 7;
        t.setUTCDate(t.getUTCDate() - day + 3);
        var first = new Date(Date.UTC(t.getUTCFullYear(), 0, 4));
        first.setUTCDate(first.getUTCDate() - (first.getUTCDay() + 6) % 7 + 3);
        return 1 + Math.round((t - first) / 604800000);
    }

    // ── header: month (year) and the arrows ──
    Item {
        id: head
        width: mm.width; height: mm.headH
        Text {
            id: ttl
            x: mm.titleX
            width: Math.min(implicitWidth, mm.titleRoom)
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: (mm.titleShort ? mm.names[mm.viewMonth].slice(0, 3) : mm.names[mm.viewMonth]) + mm.titleTail
            color: ttlHov.hovered ? Theme.swaAccInk : Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: mm.titleBig ? Theme.tBody + 1 : Theme.tLabel + 1
            font.weight: Font.DemiBold
            HoverHandler { id: ttlHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: mm.titleTapped() }
        }
        Row {
            visible: mm.showNav
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Repeater {
                model: [-1, 1]
                Item {
                    id: arr
                    required property var modelData
                    width: mm.navBtn; height: mm.navBtn
                    Accessible.role: Accessible.Button
                    Accessible.name: arr.modelData < 0 ? qsTr("Previous month") : qsTr("Next month")
                    Accessible.onPressAction: mm.step(arr.modelData)
                    RoseFace {
                        plain: true; asRow: true; pressed: rfTap1.pressed; hot: arrHov.hovered
                        anchors.fill: parent; radius: 6
                        color: arrHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash) : "transparent"
                    }
                    SetGlyph { mx: Theme.mx
                        anchors.centerIn: parent
                        name: arr.modelData < 0 ? "prev" : "next"
                        size: 12
                        color: arrHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                    }
                    HoverHandler { id: arrHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: mm.step(arr.modelData) }
                }
            }
        }
    }

    // T-0265: the year's months stand on a hairline each, with their events at its end
    Text {
        id: noteT
        visible: mm.note.length > 0
        anchors.right: parent.right; anchors.rightMargin: mm.showNav ? mm.navW + Theme.s2 : Theme.s2          // T-0276: before the arrows, where there are any
        y: Math.round((mm.headH - height) / 2)
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: mm.noteTight ? "–" : mm.note
        Accessible.role: Accessible.StaticText; Accessible.name: mm.note
        color: Theme.swaTextSoft
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
    }
    Rectangle { visible: mm.fill; y: mm.headH - 1; width: mm.width; height: 1; color: Theme.soften(Theme.wineLine, 0.6) }

    // ── weekday initials ──
    Row {
        x: mm.weekW; y: mm.headH
        Repeater {
            model: 7
            Text {
                required property int index
                width: mm.cellW; height: mm.dowH
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: ["S", "M", "T", "W", "T", "F", "S"][(index + mm.weekStart) % 7]
                color: Theme.swaTextLabel
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tCaption
            }
        }
    }

    // ── the days ──
    Item {
        id: days
        x: 0; y: mm.headH + mm.dowH
        width: mm.width; height: 6 * mm.cellH
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property real acc: 0
            onWheel: function (ev) {
                acc += ev.angleDelta.y;
                if (acc >= 120) { acc = 0; mm.step(-1); }
                else if (acc <= -120) { acc = 0; mm.step(1); }
                ev.accepted = true;
            }
        }
        Repeater {
            model: mm.showWeeks ? 6 : 0
            Text {
                required property int index
                x: 0; y: index * mm.cellH; width: mm.weekW; height: mm.cellH
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: mm.isoWeek(new Date(mm.viewYear, mm.viewMonth, 1 - mm.off + index * 7 + (mm.weekStart === 0 ? 1 : 0)))
                color: Theme.swaTextLabel
                opacity: 0.7
                font.family: Theme.swaNum
                font.pixelSize: Theme.tCaption - 1
                font.features: ({ "tnum": 1 })
            }
        }
        QtObject {
            id: dayPace
            property int up: 0
            property bool all: false
            readonly property var host: mm.host
            readonly property int to: 42
            readonly property int rank: mm.hostRank
            Component.onCompleted: if (mm.host !== null) AppPolicy.fill(dayPace)
        }
        // (a day per place, and not a model that grows: a number as the model builds every day again at each step)
        Repeater {
            model: 42
            Loader {
                id: spot
                required property int index
                readonly property int seedPass: 1               // MbPool: the day stands where this Loader stands
                active: mm.host === null || dayPace.all || dayPace.up > spot.index
                x: mm.weekW + (spot.index % 7) * mm.cellW
                y: Math.floor(spot.index / 7) * mm.cellH
                width: mm.cellW; height: mm.cellH
                sourceComponent: Item {
                id: c
                readonly property int index: spot.index
                readonly property var dt: new Date(mm.viewYear, mm.viewMonth, 1 - mm.off + c.index)
                readonly property string iso: mm.isoOf(c.dt)
                readonly property bool inMonth: c.dt.getMonth() === mm.viewMonth
                readonly property bool today: c.iso === mm.todayIso
                readonly property bool sel: c.iso === mm.selIso
                readonly property bool inRange: mm.rangeA.length > 0 && c.iso >= mm.rangeA && c.iso <= mm.rangeB
                readonly property int n: mm.marks && c.inMonth ? mm.marks(c.iso) : 0
                readonly property int h: mm.heat && c.inMonth ? mm.heat(c.iso) : 0
                visible: c.inMonth || !mm.heat
                // the week on screen: one band behind its days
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.12); SwaPool {}
                    visible: c.inRange
                    anchors.fill: parent
                    anchors.topMargin: 2; anchors.bottomMargin: 2
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.12)
                    radius: (c.iso === mm.rangeA || c.iso === mm.rangeB) ? 7 : 0
                }
                // the year view's heat
                Rectangle { property color swaInk: Theme.swaFill(Qt.tint(Theme.swaWeaveDeep, Theme.swaFill(Theme.swaWeaveGlow, t)), 0.30 + 0.45 * t); SwaPool {}
                    visible: c.h > 0 && !mm.fill          // T-0265: on the glass the line under the number says it, without a box
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height) - 2; height: width; radius: 6
                    // how busy a day is = heat: the copper ramp (deep -> lit), never a cool tone
                    readonly property real t: Math.min(1, c.h / Math.max(1, mm.heatMax))
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Qt.tint(Theme.swaWeaveDeep, Theme.soften(Theme.swaWeaveGlow, t)), 0.30 + 0.45 * t)
                }
                // T-0265: today in the year is the white disc it is in the month and on the desktop
                Rectangle { visible: mm.fill && c.today; anchors.centerIn: parent; width: Math.min(mm.cellH - 2, 28); height: width; radius: width / 2; antialiasing: true; color: Theme.swaIcePrime }
                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    visible: !(mm.fill && c.today)
                    plain: true; small: true; roseRadius: width / 2; spillA: c.today ? 0.6 : 0; rimRest: 0
                    inkBody: c.today || c.sel || cHov.hovered; on: c.today; pressed: rfTap2.pressed; hot: cHov.hovered || c.sel
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height) - 4; height: width; radius: width / 2
                    color: c.today ? Theme.swaAccInk : (cHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash) : "transparent")
                    border.width: c.sel && !c.today ? Theme.hair * 2 : 0
                    border.color: Theme.soften(Theme.swaAccFill, Theme.aFocus)
                }
                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: c.n > 0 && !mm.heat ? -2 : 0
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: c.dt.getDate()
                    color: c.today ? (Theme.rose && !mm.fill ? Theme.swaRoseWhite : Theme.swaVoid) : (c.inMonth ? (c.sel ? Theme.swaTextValue : Theme.swaTextSoft) : Theme.swaTextLabel)
                    opacity: c.inMonth ? 1 : Theme.rose ? 0.74 : 0.45
                    font.family: Theme.swaNum
                    font.pixelSize: mm.fill && mm.cellH >= 32 ? Theme.tBody : Theme.tCaption + (mm.cellH >= 22 ? 1 : 0)
                    font.weight: c.today || c.sel ? Font.DemiBold : Font.Normal
                    font.features: ({ "tnum": 1 })
                }
                Row {
                    visible: c.n > 0 && !mm.heat
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 3
                    spacing: 2
                    Repeater {
                        model: Math.min(2, c.n)
                        Rectangle { width: 3; height: 3; radius: 1.5; color: c.today ? (Theme.rose ? Theme.swaRoseWhite : Theme.swaVoid) : Theme.swaIcePrime }
                    }
                }
                // T-0265: on the glass a busy day of the year carries a line under its number, as long as the day is full
                Rectangle {
                    visible: Theme.mxBleed && c.h > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.round(parent.height / 2 + (c.today ? Math.min(mm.cellH - 2, 28) / 2 + 2 : mm.cellH >= 32 ? 12 : 9))
                    width: Math.round(6 + 14 * Math.min(1, c.h / Math.max(1, mm.heatMax))); height: 2; radius: 1
                    color: Theme.meterCopper
                }
                HoverHandler { id: cHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    id: rfTap2
                    onTapped: mm.picked(c.dt.getFullYear(), c.dt.getMonth(), c.dt.getDate())
                    onDoubleTapped: mm.doublePicked(c.dt.getFullYear(), c.dt.getMonth(), c.dt.getDate())
                }
                }
            }
        }
    }
}
