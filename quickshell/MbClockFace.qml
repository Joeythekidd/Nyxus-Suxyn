// MbClockFace.qml - BLACK FROM THE GLASS: the Clock card's face (the owner's locked look, 12-11; the spec is the page
// scratch/lux-theme-1211/page/index.html, lane "Polished": every size, gap and tone below is that page's CSS).
//   the face     the DEEP pool (#000, feathered into the glass): the date in spaced caps, the time in hairline white
//                digits, the seconds in white, NYXUS
//   the day      a 2 px track with quarter marks; the day so far as white building from faint to solid, a white knob
//   world clock  TILE pools (#030203); under the pointer a tile goes to pure black and spreads
//   next         a tile pool per row, its glyph in a small deep chip; alarms / timers / what is ringing the same
// No edges, no rim, no crystal, no sweep, no glow, no colour: white is the only light.
// Everything it shows comes from the column's host (`cf.wc.h(...)`), exactly the data MxClockFace reads; it starts no
// process and owns no timer. The analog watch (MbWatchFace) takes the face's place when the owner picks Analog.
pragma ComponentBehavior: Bound
import QtQuick
import "ClockWorld.js" as ClockWorld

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
    // the spec's card inset: 15 px at the sides and the top, 17 at the foot
    readonly property int padX: 15
    readonly property int padT: 5                  // T-0218: the head row stands on the card's wine line (WidgetColumn's `framed`)
    readonly property string headName: qsTr("Clock")
    readonly property real headR: zoneT.visible && zoneT.text !== "" ? zoneT.width : 0
    readonly property int padB: 17
    implicitHeight: clockCol.implicitHeight + cf.padT + cf.padB
    // read by `ipc widgets state` (the Theme Master face stepped a light sweep here; this face has no motion at all)
    readonly property int sweepSteps: 0

    // a section label: tracked caps (9 px, .3em, hint) with a quiet note at its right
    component Sub: Item {
        id: sb
        property string text: ""
        property string note: ""
        width: parent ? parent.width : 0; height: 12
        MbT { x: 4; y: 1 + dy; text: sb.text; px: 9; tone: 3; track: 0.3; caps: true; font.weight: Font.Medium }
        MbT { visible: sb.note !== ""; x: parent.width - 4 - width; y: dy; text: sb.note; px: 10; tone: 3; track: 0.02 }
    }
    component Gap: Item { property int h: 8; width: 1; height: h }
    // one "next" row: a tile pool, its glyph in a small deep chip, the words, and whatever stands at the right
    component NextRow: MbPool {
        id: nx
        property string icon: "bell"
        property string title: ""
        property string sub: ""
        property string side: ""
        property bool sideNum: false
        property bool alert: false
        default property alias extra: nxExtra.data
        width: parent ? parent.width : 0; height: 42
        kind: "tile"; radius: 14; hover: nx.alert
        MbPool { x: 10; y: 9; width: 24; height: 24; radius: 12; kind: "chip"
            // T-0171: at rest the mark is the thing itself in colour (the theme's bell, the Clock's and the Calendar's own
            // icon); a ringing alarm keeps its one alert ink
            LookIcons.Sign { id: nxBell; visible: !nx.alert && nx.icon === "bell" && nxBell.drawn; anchors.centerIn: parent; name: "notifications"; box: 14; ink: Theme.mbT1 }
            LookIcons.Art { id: nxArt; anchors.centerIn: parent; size: 20
                name: nx.alert || nx.icon === "bell" ? "" : nx.icon === "clock" ? "nyxus-clock" : nx.icon === "cal" ? "nyxus-calendar" : "" }
            NyxIcon { visible: nx.alert || (nx.icon === "bell" ? !nxBell.drawn : !nxArt.drawn); anchors.centerIn: parent; size: 12; name: nx.icon; color: nx.alert ? Theme.mbW : Theme.mbT1 } }
        Item {
            x: 10 + 24 + 11; width: nx.width - x - 10 - (nxRight.visible ? nxRight.width + 8 : 0) - (nxExtra.width > 0 ? nxExtra.width + 8 : 0); height: nx.height
            MbT { id: nxT; y: (nx.sub !== "" ? 7 : 14) + dy; width: Math.min(parent.width, Math.ceil(implicitWidth)); text: nx.title; px: 11
                tone: nx.alert ? 0 : (nx.sub !== "" ? 1 : 2); font.weight: nx.alert ? Font.Medium : Font.Normal; elide: Text.ElideRight }
            MbT { visible: nx.sub !== ""; y: 23 + dy; width: Math.min(parent.width, Math.ceil(implicitWidth)); text: nx.sub; px: 9.5; tone: 3; elide: Text.ElideRight }
        }
        MbT { id: nxRight; visible: nx.side !== ""; x: nx.width - 11 - width - (nxExtra.width > 0 ? nxExtra.width + 8 : 0); y: Math.round((nx.height - boxH) / 2) + dy
            text: nx.side; px: nx.sideNum ? 13 : 10; tone: nx.sideNum ? 0 : 3; font.weight: nx.sideNum ? Font.Light : Font.Normal }
        Row { id: nxExtra; x: nx.width - 11 - width; height: nx.height; spacing: 12 }
    }

    Column {
        id: clockCol
        x: cf.padX; y: cf.padT
        width: parent.width - 2 * cf.padX
        spacing: 0
        Item {
            width: parent.width; height: 13
            MbT { id: zoneT; x: parent.width - (cf.wc.headIn - cf.padX) - width; y: dy; visible: cf.hasNew; text: cf.wc.h("clockZoneName", ""); px: 10.5; tone: 3; track: 0.04 }
        }
        Gap { h: 14 }
        // a host that predates the fuller card: the time alone
        Item { visible: !cf.bare; width: parent.width; height: 50
            MbT { x: cf.wc.mid(parent.width, width); y: 0; text: cf.wc.h("clockTime", ""); px: 44; tone: 0; font.weight: Font.Thin } }
        Item { visible: !cf.bare; width: parent.width; height: 18
            MbT { x: cf.wc.mid(parent.width, width); y: dy; tone: 2; text: cf.hasNew ? cf.wc.h("clockDateLong", "") : cf.wc.h("clockDate", ""); px: 13 } }
        // the analog watch, when picked
        Loader {
            active: cf.analog; visible: active
            width: parent.width; height: item ? item.implicitHeight : 0
            sourceComponent: Component {
                MbWatchFace {
                    sz: cf.sz
                    dateLong: cf.wc.h("clockDateLong", ""); timeText: cf.wc.h("clockTime", ""); place: cf.wc.h("clockPlace", "")
                    yearFacts: cf.wc.h("clockYearFacts", []); dayFrac: cf.wc.h("clockDayFrac", 0)
                    daylight: cf.dl
                    running: cf.wc.h("live", true) && cf.onScreen; idle: cf.wc.h("clockIdle", false) || cf.wc.dimmed
                    seconds: cf.wc.h("clockSecondsHand", "beat"); freezeMs: cf.wc.h("clockFreezeMs", -1)
                }
            }
        }
        // the digital face: the deep pool
        MbPool {
            id: plate
            visible: cf.bare && !cf.analog
            kind: "deep"; plain: true; radius: 14
            width: parent.width; height: 142
            MbT { id: stDate; x: cf.wc.mid(plate.width, width); y: 18 + dy
                text: String(cf.wc.h("clockDateLong", "")).toUpperCase().replace(/ (\d+) /, " · $1 ")
                px: 9.5; tone: 2; track: 0.38; font.weight: Font.Medium }
            Item {
                id: stRow
                readonly property int secW: Math.max(Math.ceil(stSec.implicitWidth), Math.ceil(stAp.implicitWidth))
                width: stT.width + 10 + stRow.secW; height: 74
                x: cf.wc.mid(plate.width, width); y: 33
                // 100 weight, 74 px, -.03em; its CSS content box starts 8 px above the 74 px line box
                MbT { id: stT; y: -8 + dy; text: cf.wc.h("clockBare", ""); px: 74; tone: 0; track: -0.03; font.weight: Font.Thin }
                MbT { id: stSec; x: stT.width + 10; y: 13 + dy; text: cf.wc.h("clockSeconds", ""); px: 12; tone: 0 }
                MbT { id: stAp; x: stT.width + 10; y: 13 + 15 + 5 + dy; visible: text !== ""; text: cf.wc.h("clockAp", ""); px: 9.5; tone: 2; track: 0.2; font.weight: Font.Medium }
            }
            // the maker's name: 8 px, .62em, a hint (padded by its own tracking so it centres on its letters)
            MbT { x: cf.wc.mid(plate.width, width) + Math.round(0.62 * 8 / 2); y: 116 + dy; text: "NYXUS"; px: 8; tone: 3; track: 0.62 }
        }
        // the day so far
        Gap { visible: plate.visible; h: 20 }
        Item {
            visible: plate.visible
            width: parent.width; height: 2
            MbBar { x: 4; width: parent.width - 8; value: cf.dayF; knob: true; marks: [0.25, 0.5, 0.75] }
        }
        Gap { visible: plate.visible; h: 11 }
        Item {
            visible: plate.visible
            width: parent.width; height: 13
            MbT { x: 4; y: dy; text: cf.dl ? cf.dl.rise : ""; px: 10.5; tone: 2 }
            Row { x: cf.wc.mid(parent.width, width); spacing: 0
                MbT { y: dy; text: Math.round(cf.wc.h("clockDayFrac", 0) * 100) + "%"; px: 10.5; tone: 0; font.weight: Font.Medium }
                MbT { y: dy; text: " " + qsTr("of today"); px: 10.5; tone: 2 } }
            MbT { x: parent.width - width - 4; y: dy; text: cf.dl ? cf.dl.set : ""; px: 10.5; tone: 2 }
        }
        Gap { visible: placeLine.visible; h: 6 }
        Item {
            id: placeLine
            visible: cf.sz > 0 && placeT.text !== "" && !cf.analog && cf.hasNew
            width: parent.width; height: 12
            MbT { id: placeT
                x: cf.wc.mid(parent.width, width); y: dy; width: Math.min(Math.ceil(implicitWidth), parent.width - 8); elide: Text.ElideRight
                text: cf.bare ? [cf.wc.h("clockPlace", ""), String(cf.wc.h("clockYearLine", "")).replace(/\s+·\s+/g, " · ")].filter(function (s) { return s !== ""; }).join(" · ") : cf.wc.h("clockPlaceLine", "")
                px: 10; tone: 3; track: 0.02 }
        }

        // the world clock: ClockApp's own zone list
        Gap { visible: zHead.visible; h: 18 }
        Sub { id: zHead; visible: cf.sz > 0 && cf.hasNew && cf.zones.length > 0; text: qsTr("World clock")
            note: cf.wc.h("clockZonesMore", 0) > 0 ? qsTr("+%1 more in Clock").arg(cf.wc.h("clockZonesMore", 0)) : "" }
        Gap { visible: zHead.visible; h: 9 }
        Grid {
            id: zGrid
            visible: zHead.visible
            width: parent.width
            columns: Math.max(1, Math.min(3, cf.zones.length))
            spacing: 12
            readonly property real cw: Math.floor((width - (columns - 1) * spacing) / columns)
            Repeater {
                model: zHead.visible ? cf.zones : []
                delegate: MbPool {
                    id: zc
                    required property var modelData
                    readonly property var tp: String(zc.modelData.time || "").split(" ")
                    width: zGrid.cw; height: 76
                    kind: "tile"; radius: 14; hover: zcHov.hovered
                    HoverHandler { id: zcHov }
                    // the city never loses a letter: a name too long for the tile beside its glyph closes its tracking,
                    // then steps its size down until it fits (the spec's 8.5 px / .24em whenever there is room)
                    MbT { id: zCity; x: 11; y: 10 + asc - Math.round(baselineOffset); text: zc.modelData.city
                        readonly property real room: zc.width - 22 - 11 - 2
                        readonly property real need: zCm.advanceWidth + 0.24 * 8.5 * Theme.typeScale * String(zc.modelData.city || "").length
                        readonly property real needTight: zCm.advanceWidth + 0.06 * 8.5 * Theme.typeScale * String(zc.modelData.city || "").length
                        px: zCity.needTight > zCity.room ? Math.max(5.5, Math.floor(8.5 * zCity.room / zCity.needTight * 4) / 4) : 8.5
                        track: zCity.need <= zCity.room ? 0.24 : 0.06
                        tone: 2; caps: true; font.weight: Font.Medium
                        TextMetrics { id: zCm; text: String(zc.modelData.city || "").toUpperCase(); font.family: Theme.fUi; font.weight: Font.Medium
                            font.pointSize: 8.5 * Theme.typeScale * 72 / zCity._dpi; font.features: ({ "tnum": 1 }) } }
                    Item { x: parent.width - 11 - 11; y: 10; width: 11; height: 11
                        LookIcons.Sign { id: zcSky; visible: zcSky.drawn; anchors.centerIn: parent; box: 11 + 2; ink: Theme.mbT2
                            name: ClockWorld.dark(zc.modelData.band) ? "weather-clear-night" : "weather-clear" }   // T-0229: dusk reads dark
                        NyxIcon { visible: !zcSky.drawn; anchors.centerIn: parent; size: 11; name: ClockWorld.dark(zc.modelData.band) ? "moon" : "sun"; color: Theme.mbT2 } }
                    // 200 weight, 24 px, -.01em on a 26.4 px line; the AM / PM small caps on its baseline
                    MbT { id: zT; x: 11; y: 25 + dy; text: zc.tp[0] || ""; px: 24; tone: 0; track: -0.01; font.weight: Font.ExtraLight }
                    MbT { id: zAp; x: 11 + zT.width + 3; y: 40 + dy; text: zc.tp.slice(1).join(" "); px: 8.5; tone: 2; track: 0.14; font.weight: Font.Medium }
                    MbT { x: 11; y: 55 + dy; width: Math.min(Math.ceil(implicitWidth), parent.width - 22); elide: Text.ElideRight
                        text: zc.modelData.dayShift === 0 ? zc.modelData.off : zc.modelData.day + " · " + zc.modelData.off
                        px: 9.5; tone: zc.modelData.dayShift === 0 ? 3 : 2 }
                }
            }
        }

        // alarms, timers and what is ringing
        Gap { visible: nHead.visible; h: 18 }
        Sub { id: nHead; visible: cf.hasNew && (cf.sz > 0 || cf.ringing.length > 0); text: qsTr("Next"); height: 11
            note: cf.wc.h("clockAgendaMore", 0) > 0 ? qsTr("+%1 more in Clock").arg(cf.wc.h("clockAgendaMore", 0)) : "" }
        Gap { visible: nHead.visible; h: 9 }
        Column {
            visible: nHead.visible
            width: parent.width
            spacing: 12
            Repeater {
                model: cf.hasNew ? cf.ringing : []
                delegate: NextRow {
                    id: rgRow
                    required property var modelData
                    icon: "bell"; alert: true; title: rgRow.modelData.text
                    MbLink { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Snooze"); onTapped: cf.wc.call("clockSnooze") }
                    MbLink { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Dismiss"); onTapped: cf.wc.call("clockDismiss") }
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
                    sideNum: agRow.timer
                }
            }
            NextRow { visible: cf.sz > 0 && cf.hasNew && cf.agenda.length === 0 && cf.ringing.length === 0
                icon: "bell"; title: qsTr("No alarm, timer or reminder set") }
        }
        // a host that predates the fuller card still gets its one "next" line
        MbT { visible: !cf.hasNew && text !== ""; text: cf.wc.h("clockNext", ""); px: 11; tone: 2 }
    }
}
