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
    property bool titleBig: false

    signal picked(int y, int m, int d)
    signal doublePicked(int y, int m, int d)
    signal titleTapped()
    signal paged(int y, int m)

    readonly property var names: ["January", "February", "March", "April", "May", "June", "July",
                                  "August", "September", "October", "November", "December"]
    readonly property int headH: 26
    readonly property int dowH: 16
    readonly property int weekW: mm.showWeeks ? 18 : 0
    readonly property int cellW: Math.max(14, Math.floor((mm.width - mm.weekW) / 7))
    readonly property int cellH: Math.max(14, Math.min(mm.cellW, 26))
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
            x: mm.weekW + 4
            anchors.verticalCenter: parent.verticalCenter
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: mm.names[mm.viewMonth] + (mm.titleBig ? "" : "  " + mm.viewYear)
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
                    width: 22; height: 22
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
        Repeater {
            model: 42
            Item {
                id: c
                required property int index
                readonly property var dt: new Date(mm.viewYear, mm.viewMonth, 1 - mm.off + c.index)
                readonly property string iso: mm.isoOf(c.dt)
                readonly property bool inMonth: c.dt.getMonth() === mm.viewMonth
                readonly property bool today: c.iso === mm.todayIso
                readonly property bool sel: c.iso === mm.selIso
                readonly property bool inRange: mm.rangeA.length > 0 && c.iso >= mm.rangeA && c.iso <= mm.rangeB
                readonly property int n: mm.marks && c.inMonth ? mm.marks(c.iso) : 0
                readonly property int h: mm.heat && c.inMonth ? mm.heat(c.iso) : 0
                x: mm.weekW + (c.index % 7) * mm.cellW
                y: Math.floor(c.index / 7) * mm.cellH
                width: mm.cellW; height: mm.cellH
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
                    visible: c.h > 0
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height) - 2; height: width; radius: 6
                    // how busy a day is = heat: the copper ramp (deep -> lit), never a cool tone
                    readonly property real t: Math.min(1, c.h / Math.max(1, mm.heatMax))
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Qt.tint(Theme.swaWeaveDeep, Theme.soften(Theme.swaWeaveGlow, t)), 0.30 + 0.45 * t)
                }
                RoseFace { bare: Theme.mxBleed; SwaPlate {}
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
                    color: c.today ? (Theme.rose ? Theme.swaRoseWhite : Theme.swaVoid) : (c.inMonth ? (c.sel ? Theme.swaTextValue : Theme.swaTextSoft) : Theme.swaTextLabel)
                    opacity: c.inMonth ? 1 : Theme.rose ? 0.74 : 0.45
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tCaption + (mm.cellH >= 22 ? 1 : 0)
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
