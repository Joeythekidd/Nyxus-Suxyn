pragma ComponentBehavior: Bound
import ".."
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// THE RAIL'S FOOT (T-0246). In a tall window the pages' names end and nothing stood under them. There the window now
// draws what the four instruments over the pages do not tell: the hottest sensor, what the battery gives or takes, the
// traffic and the load, each with its own three minutes. As many as have room, each as high as the room allows; a click
// opens its page. Nothing stands here before the first answer.
ColumnLayout {
    id: rail
    required property var win
    readonly property var kept: rail.win.kept
    readonly property var all: {
        var o = [], w = rail.win, b = w.batt || {}, c = w.cpu || {}, m = w.netMain;
        if (!w.snapLoaded)
            return o;
        if (w.hot)
            o.push({ label: qsTr("Hottest"), value: w.tempText(w.hot.c), keys: ["hot"], top: 110, tab: "Thermal", kind: "temp", c: w.hot.c });
        if (m)
            o.push({ label: qsTr("Down"), value: w.rate(m.rx_rate), keys: ["rx:" + m.name], top: 0, tab: "Network", kind: "rate" });
        if (b.present && w.hasValue(b.power_w))
            o.push({ label: qsTr("Battery power"), value: Number(b.power_w).toFixed(1) + " W", keys: ["draw"], top: 0, tab: "Power", kind: "watt" });
        if (c.load)
            o.push({ label: qsTr("Load"), value: Number(c.load[0]).toFixed(2), keys: ["load"], top: 0, tab: "CPU", kind: "load" });
        return o;
    }
    readonly property int fit: Math.max(0, Math.min(rail.all.length, Math.floor((rail.height + rail.spacing) / (58 + rail.spacing))))
    function said(kind, v) {
        return kind === "temp" ? rail.win.tempText(v) : kind === "rate" ? rail.win.rate(v) : kind === "watt" ? Number(v).toFixed(1) + " W" : Number(v).toFixed(2);
    }
    spacing: Theme.s4
    Repeater {
        model: rail.fit
        SmTrend {
            id: one
            required property int index
            readonly property var it: rail.all[one.index] || ({ keys: ["none"], label: "", value: "", top: 0, tab: "" })
            win: rail.kept
            Layout.fillHeight: true
            Layout.maximumHeight: 120
            label: one.it.label
            value: one.it.value
            valueColor: rail.win.toneOf("heat", one.it.kind === "temp" ? one.it.c : null)
            series: [{ key: one.it.keys[0], color: rail.kept.cTeal, label: one.it.label }]
            yMax: one.it.top
            floorMax: one.it.kind === "rate" ? 10240 : 1
            fmt: function (v) { return rail.said(one.it.kind, v); }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { rail.win.query = ""; rail.win.tab = one.it.tab; } }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: rail.win.copyMenu(one.it.label, one.it.value) }
        }
    }
}
