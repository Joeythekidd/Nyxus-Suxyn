import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ONE FAN (T-0246): its speed, large, how much of its top speed that is where the firmware names one, and the last three
// minutes of it, as high as the card. A fan the window has kept with its times draws over time; one that only the sensors'
// own list knows (an embedded controller's percentage) draws that list.
HwPanel {
    id: card
    required property var win
    property var fan: null                          // one of win.mainFans
    readonly property var kept: card.win.kept
    readonly property bool share: !!card.fan && card.fan.pct !== null          // told as a percentage, not in turns
    readonly property var now: !card.fan ? null : card.share ? card.fan.pct : card.fan.rpm
    readonly property string key: card.fan && card.fan.key && !card.share ? card.fan.key : ""
    readonly property bool timed: card.key.length > 0 && card.kept.histRev >= 0 && !!card.kept.hist[card.key]
    readonly property var list: card.fan ? (card.win.sensHist[card.fan.id] || []) : []
    readonly property real ceiling: {
        for (var i = 0; !card.share && i < card.win.fans.length; i++)
            if ("fan:" + card.win.fans[i].name === card.key && Number(card.win.fans[i].max) > 0)
                return Number(card.win.fans[i].max);
        return card.share ? 100 : 0;
    }
    readonly property var span: {
        if (!card.visible || !card.win.visible) return null;
        if (card.timed) return card.kept.spanOf(card.key);
        var a = card.list;
        return a.length ? ({ lo: Math.min.apply(null, a), hi: Math.max.apply(null, a), avg: a.reduce(function (x, y) { return x + y; }, 0) / a.length, n: a.length }) : null;
    }
    function said(v) { return card.share ? Math.round(v) + "%" : Math.round(v).toLocaleString(Qt.locale(), "f", 0); }
    function far(k) { return card.span ? card.said(card.span[k]) : "—"; }
    Layout.fillHeight: true
    kicker: card.fan ? String(card.fan.name).toUpperCase() : ""
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (card.fan) card.win.copyMenu(card.fan.name, card.said(card.now) + (card.share ? "" : " rpm")) }
    SmReading {
        crown: Theme.s2
        px: Math.max(Theme.typePx(36), Math.min(Theme.typePx(76), Math.round(Math.min(card.height * 0.2, card.width * 0.12))))
        text: card.win.hasValue(card.now) ? card.said(card.now) : ""
        unit: card.share ? "%" : qsTr("rpm")
        room: card.share ? "100" : "8,888"
        tone: card.share && Number(card.now) >= 95 ? card.win.heatGlow : Theme.swaText
        facts: card.fan ? (card.share && card.win.hasValue(card.fan.rpm) ? Math.round(card.fan.rpm) + qsTr(" rpm · ") : "") + qsTr("from the %1").arg(card.fan.src) : ""
        SmStats {
            room: "8,888"
            SmStat { label: qsTr("Highest"); value: card.far("hi") }
            SmStat { label: qsTr("Mean"); value: card.far("avg") }
            SmStat { label: qsTr("Lowest"); value: card.far("lo") }
        }
        HwMeterRow {
            win: card.win
            visible: card.ceiling > 0 && !card.share && card.win.hasValue(card.now)
            labelW: 0; valueW: Theme.typePx(96)
            value: qsTr("%1% of %2").arg(Math.round(100 * Number(card.now) / Math.max(1, card.ceiling))).arg(card.said(card.ceiling))
            fill: card.win.frac(card.now, card.ceiling)
        }
    }
    SmChart {
        win: card.kept
        visible: card.timed
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 56
        Layout.topMargin: Theme.s2
        yMax: card.span && card.timed ? card.kept.topOf(card.key, card.ceiling) : card.ceiling
        floorMax: 3000
        fmt: function (v) { return card.said(v); }
        series: card.timed ? [{ key: card.key, color: card.kept.cTeal, label: card.fan.name }] : []
    }
    SetSpark {
        visible: !card.timed && card.list.length > 1
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 56
        values: card.list
        lo: 0
        hi: card.share ? 100 : Math.max(3000, card.span ? card.span.hi * 1.1 : 0)
        on: FaceKit.instAcc
    }
}
