// MxClockFace.qml - THEME MASTER: the Clock card's face on the three blacks (the head's pixel target, 12-11).
//   the plate    a DEEP well under clear crystal (MxCrystal: a top bevel hairline, a corner glint, a slow light sweep):
//                the date in spaced caps, the time in lit numerals (MxDigits), the seconds in the ONE light, NYXUS
//   the day      the day so far as a bar of light with a bright tip, sunrise and sunset ticked on its groove
//   world clock  BODY tiles (top-lit, rimmed, shadowed)
//   next         a DEEP row with a RAISED chip; alarms / timers / what is ringing as rows of the same kind
// Everything it shows comes from the column's host (`cf.wc.h(...)`), exactly the data the old face read; it starts no
// process. The analog watch (WatchFace) takes its place when the owner picks Analog.
// Motion: the sweep and the tip's one breath are stepped from here (Theme.mxSweepFps) and only while the card is on
// screen, the session unlocked, the stream not dimmed; never under Reduce motion / Reduce transparency.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: cf
    required property var wc                      // the WidgetColumn
    readonly property int minH: cf.sz === 0 ? 0 : 235
    readonly property int sz: cf.wc.sz("clock")
    readonly property var zones: cf.wc.h("clockZones", [])
    readonly property var agenda: cf.wc.h("clockAgenda", [])
    readonly property var ringing: cf.wc.h("clockRinging", [])
    readonly property bool hasNew: cf.wc.h("clockDateLong", "") !== ""
    readonly property bool bare: cf.hasNew && cf.wc.h("clockBare", "") !== ""
    readonly property bool onScreen: {
        var c = cf.parent ? cf.parent.parent : null;
        return !c || (c.y + c.height > cf.wc.contentY && c.y < cf.wc.contentY + cf.wc.height);
    }
    readonly property bool analog: Theme.analogClock && cf.bare && cf.wc.h("clockFace", "digital") === "analog"
    readonly property var dl: { var v = cf.wc.h("wxView", null); return v && v.daylight && v.daylight.riseMin !== undefined ? v.daylight : null; }
    readonly property real dayF: Math.floor(cf.wc.h("clockDayFrac", 0) * 1440) / 1440
    readonly property int pad: cf.wc.padCard
    implicitHeight: clockCol.implicitHeight + 2 * cf.pad

    // the sweep's clock (see the header): sweepT runs 0..1 across the crystal, -1 = parked
    readonly property real sweepHold: cf.wc.h("mxSweepAt", -1)          // a check holds it at a point (ipc widgets sweepAt)
    property real sweepT: -1
    onSweepHoldChanged: cf.sweepT = cf.sweepHold >= 0 ? cf.sweepHold : -1
    Component.onCompleted: if (cf.sweepHold >= 0) cf.sweepT = cf.sweepHold
    property int _n: 0
    property int sweepSteps: 0                    // every frame the sweep has stepped (read by `ipc widgets state`)
    readonly property bool sweepOn: Theme.mxSweep && cf.wc.h("live", true) && cf.onScreen && !cf.wc.dimmed && !cf.wc.h("clockIdle", false)
                                    && cf.bare && !cf.analog && cf.sweepHold < 0
    onSweepOnChanged: if (!cf.sweepOn) { sweepStep.stop(); cf.sweepT = cf.sweepHold >= 0 ? cf.sweepHold : -1; }
    Timer { interval: Math.max(500, Theme.mxSweepEvery - Theme.mxSweepMs); repeat: false; running: cf.sweepOn && !sweepStep.running
        onTriggered: { cf._n = 0; sweepStep.start(); } }
    Timer { id: sweepStep; interval: Math.max(16, Math.round(1000 / Theme.mxSweepFps)); repeat: true
        onTriggered: {
            cf._n++; cf.sweepSteps++;
            var t = cf._n * interval / Theme.mxSweepMs;
            if (t >= 1 || !cf.sweepOn) { cf.sweepT = -1; sweepStep.stop(); } else cf.sweepT = t;
        } }

    component Sub: Item {
        id: sb
        property string text: ""
        property string note: ""
        width: parent ? parent.width : 0; height: 16
        MxLabel { x: 2; text: sb.text }
        MxT { visible: sb.note !== ""; anchors.right: parent.right; anchors.rightMargin: 2; text: sb.note; px: 10; tone: 3; font.letterSpacing: 0.4; lineHeight: 16 }
    }
    component Gap: Item { property int h: 8; width: 1; height: h }
    // one "next" row: a Deep well, a Raised chip with its glyph, the words, and whatever stands at the right
    component NextRow: MxWell {
        id: nx
        property string icon: "bell"
        property string title: ""
        property string sub: ""
        property string side: ""
        property bool sideMono: false
        property bool alert: false
        default property alias extra: nxExtra.data
        width: parent ? parent.width : 0; height: nx.sub !== "" ? 40 : 36
        radius: 8
        MxRaised { id: nxChip; x: 8; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; radius: 7; on: nx.alert
            // T-0171: at rest the mark is the thing itself in colour (the theme's bell, the Clock's and the Calendar's own
            // icon); a ringing alarm keeps its one alert ink
            LookIcons.Sign { id: nxBell; visible: !nx.alert && nx.icon === "bell" && nxBell.drawn; anchors.centerIn: parent; name: "notifications"; box: 14; ink: Theme.mxT2 }
            LookIcons.Art { id: nxArt; anchors.centerIn: parent; size: 20
                name: nx.alert || nx.icon === "bell" ? "" : nx.icon === "clock" ? "nyxus-clock" : nx.icon === "cal" ? "nyxus-calendar" : "" }
            NyxIcon { visible: nx.alert || (nx.icon === "bell" ? !nxBell.drawn : !nxArt.drawn); anchors.centerIn: parent; size: 12; name: nx.icon; color: nx.alert ? Theme.mxHot : Theme.mxT2 } }
        Column {
            x: 8 + 22 + 9; anchors.verticalCenter: parent.verticalCenter
            width: nx.width - x - 8 - (nxRight.visible ? nxRight.width + 8 : 0) - nxExtra.width
            MxT { width: parent.width; text: nx.title; px: 11; tone: nx.sub !== "" || nx.alert ? 1 : 2; color: nx.alert ? Theme.mxHot : (nx.sub !== "" ? Theme.mxT1 : Theme.mxT2)
                elide: Text.ElideRight; lineHeight: 15 }
            MxT { visible: nx.sub !== ""; width: parent.width; text: nx.sub; px: 10; tone: 3; elide: Text.ElideRight; lineHeight: 13 }
        }
        MxT { id: nxRight; visible: nx.side !== ""; anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
            text: nx.side; mono: nx.sideMono; px: nx.sideMono ? 13 : 10; tone: nx.sideMono ? 1 : 3 }
        Row { id: nxExtra; anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter } spacing: Theme.s5 }
    }

    Column {
        id: clockCol
        x: cf.pad; y: cf.pad
        width: parent.width - 2 * cf.pad
        spacing: 0
        Item {
            width: parent.width; height: 16
            MxLabel { x: 2; head: true; text: qsTr("Clock") }
            MxT { anchors.right: parent.right; anchors.rightMargin: 2; visible: cf.hasNew; text: cf.wc.h("clockZoneName", ""); px: 11; tone: 3
                font.letterSpacing: 0.6; lineHeight: 16 }
        }
        Gap { h: 8 }
        // a host that predates the fuller card: the time alone
        MxT { visible: !cf.bare; anchors.horizontalCenter: parent.horizontalCenter
            text: cf.wc.h("clockTime", ""); px: 44; font.weight: Font.Light; lineHeight: 50 }
        MxT { visible: !cf.bare; anchors.horizontalCenter: parent.horizontalCenter; tone: 2
            text: cf.hasNew ? cf.wc.h("clockDateLong", "") : cf.wc.h("clockDate", ""); px: 13 }
        // the analog watch, when picked
        Loader {
            active: cf.analog; visible: active
            width: parent.width; height: item ? item.implicitHeight : 0
            sourceComponent: Component {
                WatchFace {
                    mx: true
                    sz: cf.sz
                    dateLong: cf.wc.h("clockDateLong", ""); timeText: cf.wc.h("clockTime", ""); place: cf.wc.h("clockPlace", "")
                    yearFacts: cf.wc.h("clockYearFacts", []); dayFrac: cf.wc.h("clockDayFrac", 0)
                    daylight: cf.dl
                    running: cf.wc.h("live", true) && cf.onScreen; idle: cf.wc.h("clockIdle", false) || cf.wc.dimmed
                    seconds: cf.wc.h("clockSecondsHand", "beat"); freezeMs: cf.wc.h("clockFreezeMs", -1)
                }
            }
        }
        // the digital plate
        MxWell {
            id: plate
            visible: cf.bare && !cf.analog
            readonly property int big: cf.sz === 2 ? 76 : 64
            width: parent.width; height: 16 + 12 + 2 + plate.big + 6 + 10 + 12
            radius: 8
            MxT { id: stDate; x: cf.wc.mid(plate.width, width - 3); y: 16
                text: String(cf.wc.h("clockDateLong", "")).toUpperCase().replace(/ (\d+) /, "  ·  $1 ")
                px: 10; tone: 2; font.weight: Font.DemiBold; font.letterSpacing: 3.0; lineHeight: 12 }
            Item {
                id: stRow
                readonly property int secW: Math.max(Math.ceil(stSec.implicitWidth), Math.ceil(stAp.implicitWidth))
                width: stT.width + 8 + stRow.secW; height: plate.big
                x: cf.wc.mid(plate.width, width); y: 16 + 12 + 2
                MxDigits { id: stT; text: cf.wc.h("clockBare", ""); pixelSize: plate.big; lineHeight: plate.big; letterSpacing: -0.6 }
                Item {
                    x: stT.width + 8; y: 10
                    MxGlow { x: -9; y: -8; width: Math.ceil(stSec.implicitWidth) + 18; height: 14 + 16; peak: Theme.mxGlowA * 0.30 }
                    MxT { id: stSec; y: 0; text: cf.wc.h("clockSeconds", ""); mono: true; px: 11; lit: true; font.weight: Font.Medium; lineHeight: 14
                        font.features: { "tnum": 1 } }
                    MxT { id: stAp; y: 14 + 3; visible: text !== ""; text: cf.wc.h("clockAp", ""); px: 10; tone: 2; font.weight: Font.DemiBold
                        font.letterSpacing: 1.4; lineHeight: 12 }
                }
            }
            // the maker's name, in the system's own wordmark face, quiet
            Text { x: cf.wc.mid(plate.width, width - 3.4); y: plate.height - 12 - 10; text: "NYXUS"; textFormat: Text.PlainText; renderType: Theme.textCrisp
                color: Theme.mxT3; font.family: "Michroma"; font.pixelSize: 8; font.letterSpacing: 3.4
                lineHeightMode: Text.FixedHeight; lineHeight: 10; verticalAlignment: Text.AlignVCenter }
            MxCrystal { anchors.fill: parent; radius: plate.radius; sweepT: cf.sweepT }
        }
        // the day so far
        Gap { visible: plate.visible; h: 12 }
        Item {
            visible: plate.visible
            width: parent.width; height: 4
            MxGroove {
                x: 2; width: parent.width - 4; height: 4
                value: cf.dayF; tip: true
                ticks: cf.dl ? [cf.dl.riseMin / 1440, cf.dl.setMin / 1440] : []
                breath: cf.sweepT >= 0 ? Math.sin(Math.PI * cf.sweepT) : 0
            }
        }
        Gap { visible: plate.visible; h: 7 }
        Item {
            visible: plate.visible
            width: parent.width; height: 15
            MxT { x: 2; text: cf.dl ? cf.dl.rise : ""; px: 11; tone: 2; lineHeight: 15 }
            Row { x: cf.wc.mid(parent.width, width); spacing: 0
                MxT { text: Math.round(cf.wc.h("clockDayFrac", 0) * 100) + "%"; px: 11; tone: 1; font.weight: Font.Medium; lineHeight: 15 }
                MxT { text: " " + qsTr("of today"); px: 11; tone: 2; lineHeight: 15 } }
            MxT { x: parent.width - width - 2; text: cf.dl ? cf.dl.set : ""; px: 11; tone: 2; lineHeight: 15 }
        }
        Gap { visible: placeLine.visible; h: 4 }
        MxT { id: placeLine
            visible: cf.sz > 0 && text !== "" && !cf.analog && cf.hasNew
            x: cf.wc.mid(parent.width, width); width: Math.min(Math.ceil(implicitWidth), parent.width); elide: Text.ElideRight
            text: cf.bare ? [cf.wc.h("clockPlace", ""), cf.wc.h("clockYearLine", "")].filter(function (s) { return s !== ""; }).join("  ·  ") : cf.wc.h("clockPlaceLine", "")
            px: 11; tone: 3; lineHeight: 15 }

        // the world clock: ClockApp's own zone list
        Gap { visible: zHead.visible; h: 12 }
        Sub { id: zHead; visible: cf.sz > 0 && cf.hasNew && cf.zones.length > 0; text: qsTr("World clock")
            note: cf.wc.h("clockZonesMore", 0) > 0 ? qsTr("+%1 more in Clock").arg(cf.wc.h("clockZonesMore", 0)) : "" }
        Gap { visible: zHead.visible; h: 7 }
        Grid {
            id: zGrid
            visible: zHead.visible
            width: parent.width
            columns: Math.max(1, Math.min(3, cf.zones.length))
            spacing: 7
            readonly property real cw: Math.floor((width - (columns - 1) * spacing) / columns)
            Repeater {
                model: zHead.visible ? cf.zones : []
                delegate: MxTile {
                    id: zc
                    required property var modelData
                    readonly property var tp: String(zc.modelData.time || "").split(" ")
                    width: zGrid.cw; height: 66
                    MxT { x: 9; y: 8; width: parent.width - 18 - 14; text: zc.modelData.city; elide: Text.ElideRight
                        px: 10; tone: 2; font.weight: Font.DemiBold; font.letterSpacing: 1.5; font.capitalization: Font.AllUppercase; lineHeight: 12 }
                    Item { x: parent.width - 9 - 12; y: 8; width: 12; height: 12
                        LookIcons.Sign { id: zcSky; visible: zcSky.drawn; anchors.centerIn: parent; box: 12 + 2; ink: Theme.mxT2
                            name: zc.modelData.band === "night" ? "weather-clear-night" : "weather-clear" }
                        NyxIcon { visible: !zcSky.drawn; anchors.centerIn: parent; size: 12; name: zc.modelData.band === "night" ? "moon" : "sun"; color: Theme.mxT2 } }
                    Row { x: 9; y: 23; spacing: 3
                        MxT { id: zT; text: zc.tp[0] || ""; px: 22; font.family: Theme.fUiTitle; font.weight: Font.Light; lineHeight: 26 }
                        MxT { id: zAp; y: cf.wc.onBase(zT, zAp); text: zc.tp.slice(1).join(" "); px: 10; tone: 2; font.weight: Font.Medium; font.letterSpacing: 0.8; lineHeight: 12 } }
                    MxT { x: 9; y: 49; width: parent.width - 18; elide: Text.ElideRight
                        text: zc.modelData.dayShift === 0 ? zc.modelData.off : zc.modelData.day + "  ·  " + zc.modelData.off
                        px: 10; tone: zc.modelData.dayShift === 0 ? 3 : 2; lineHeight: 12 }
                }
            }
        }

        // alarms, timers and what is ringing
        Gap { visible: nHead.visible; h: 12 }
        Sub { id: nHead; visible: cf.hasNew && (cf.sz > 0 || cf.ringing.length > 0); text: qsTr("Next")
            note: cf.wc.h("clockAgendaMore", 0) > 0 ? qsTr("+%1 more in Clock").arg(cf.wc.h("clockAgendaMore", 0)) : "" }
        Gap { visible: nHead.visible; h: 7 }
        Column {
            visible: nHead.visible
            width: parent.width
            spacing: 6
            Repeater {
                model: cf.hasNew ? cf.ringing : []
                delegate: NextRow {
                    id: rgRow
                    required property var modelData
                    icon: "bell"; alert: true; title: rgRow.modelData.text
                    MxLink { text: qsTr("Snooze"); onTapped: cf.wc.call("clockSnooze") }
                    MxLink { text: qsTr("Dismiss"); onTapped: cf.wc.call("clockDismiss") }
                }
            }
            Repeater {
                model: cf.hasNew && cf.sz > 0 ? cf.agenda : []
                delegate: NextRow {
                    id: agRow
                    required property var modelData
                    readonly property bool timer: agRow.modelData.kind === "timer"
                    icon: agRow.modelData.kind === "alarm" ? "bell" : (agRow.timer ? "clock" : "cal")
                    title: agRow.modelData.title
                    sub: agRow.timer ? agRow.modelData.rel : agRow.modelData.when
                    side: agRow.timer ? agRow.modelData.left : agRow.modelData.rel
                    sideMono: agRow.timer
                }
            }
            NextRow { visible: cf.sz > 0 && cf.hasNew && cf.agenda.length === 0 && cf.ringing.length === 0
                icon: "bell"; title: qsTr("No alarm, timer or reminder set") }
        }
        // a host that predates the fuller card still gets its one "next" line
        MxT { visible: !cf.hasNew && text !== ""; text: cf.wc.h("clockNext", ""); px: 11; tone: 2 }
    }
}
