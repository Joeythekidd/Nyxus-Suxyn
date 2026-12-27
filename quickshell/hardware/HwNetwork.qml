pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ── NETWORK ────────────────────────────────────────────────
// T-0246: the connection the machine is on leads the page, with its traffic large and drawn over three minutes beside what
// it is; every other interface stands below it with the same lines. The page used to be three low cards over a bare half.
HwSheet {
    id: hw
    page: "Network"
    readonly property var kept: hw.win.kept
    readonly property var all: hw.win.net || []
    readonly property var main: hw.win.netMain
    readonly property var rest: hw.all.filter(function (n) { return !hw.main || n.name !== hw.main.name; })
    // "2.5 MB/s" -> its figure and its unit; a rate that is not one ("not reported") stays a word
    function split(t) { var m = /^([\d.,]+) (.+)$/.exec(t); return m ? { n: m[1], u: m[2], w: "" } : { n: "", u: "", w: t }; }
    function facts(n, whole) {
        var w = hw.win, r = [], wi = n.wifi && n.wifi.connected ? n.wifi : null;
        if (!whole) {
            r.push([qsTr("Down"), w.rate(n.rx_rate, n.rate_reason)]);
            r.push([qsTr("Up"), w.rate(n.tx_rate, n.rate_reason)]);
        }
        if (wi) {
            r.push([qsTr("SSID"), w.n(wi.ssid)]);
            r.push([qsTr("Band"), w.wifiBand(wi.freq_mhz) || qsTr("not reported")]);
            r.push([qsTr("Rx rate"), w.wifiLinkText(wi, "rx_mbit")]);
            r.push([qsTr("Tx rate"), w.wifiLinkText(wi, "tx_mbit")]);
        }
        r.push([qsTr("Link speed"), w.linkSpeed(n.speed_mbps)]);
        r.push([qsTr("MTU"), w.n(n.mtu)]);
        r.push([qsTr("MAC"), n.mac ? n.mac : "—"]);
        r.push([qsTr("Addresses"), n.addrs && n.addrs.length ? n.addrs.join("  ") : qsTr("none")]);
        return r;
    }
    function stateOf(n) { return hw.win.hasValue(n.state) ? String(n.state).toUpperCase() : qsTr("STATE NOT REPORTED"); }

    HwPageHead {
        title: qsTr("Network")
        line: !hw.win.snapLoaded ? (hw.win.snapFailed ? qsTr("The network could not be read.") : qsTr("Reading the network…"))
              : hw.win.pl(hw.all.length, qsTr("interface"), qsTr("interfaces")) + " · " + (hw.main ? qsTr("connected over %1").arg(hw.win.netKindLabel(hw.main.kind)) : qsTr("not connected"))
    }
    HwPanel {
        id: lead
        readonly property var n: hw.main || ({})
        readonly property var down: hw.split(hw.win.rate(lead.n.rx_rate, lead.n.rate_reason))
        readonly property var span: { if (!hw.visible || !hw.main) return null; var r = hw.kept.histRev; return { rx: hw.kept.spanOf("rx:" + lead.n.name), tx: hw.kept.spanOf("tx:" + lead.n.name) }; }
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 6
        Layout.minimumHeight: Math.max(250, Math.ceil(factCol.implicitHeight) + 2 * Theme.s5 + Theme.s4)
        visible: !!hw.main
        kicker: hw.main ? hw.win.n(lead.n.name) + " · " + hw.win.netKindLabel(lead.n.kind) : ""
        trailing: hw.main ? hw.stateOf(lead.n) : ""
        pipKind: "ice"
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s7
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 5
                spacing: Theme.s2
                SmReading {
                    crown: Theme.s2
                    px: Math.max(Theme.typePx(36), Math.min(Theme.typePx(76), Math.round(Math.min(lead.height * 0.2, lead.width * 0.08))))
                    mark: "↓"
                    text: lead.down.n
                    unit: lead.down.u
                    word: lead.down.w
                    room: "888.8"
                    roomUnit: "MB/s"
                    besideAt: 0.38
                    SmStats {
                        SmStat { label: qsTr("Up"); value: hw.win.rate(lead.n.tx_rate, lead.n.rate_reason) }
                        SmStat { label: qsTr("Most down"); value: lead.span && lead.span.rx ? hw.win.rate(lead.span.rx.hi) : "—" }
                        SmStat { label: qsTr("Most up"); value: lead.span && lead.span.tx ? hw.win.rate(lead.span.tx.hi) : "—" }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        SmLegend { win: hw.kept; line: 0; label: qsTr("Down"); swatch: hw.kept.cTeal }
                        SmLegend { win: hw.kept; line: 1; label: qsTr("Up"); swatch: hw.kept.cWarmGlow }
                        Item { Layout.fillWidth: true }
                    }
                }
                SmChart {
                    win: hw.kept
                    emptyText: hw.win.snapFailed && !hw.win.snapLoaded ? qsTr("could not be read") : qsTr("gathering…")
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 64
                    Layout.topMargin: Theme.s2
                    yMax: 0
                    floorMax: 10240
                    fmt: function (v) { return hw.win.rate(v); }
                    series: hw.main ? [{ key: "rx:" + lead.n.name, color: hw.kept.cTeal, label: qsTr("Down") }, { key: "tx:" + lead.n.name, color: hw.kept.cWarmGlow, label: qsTr("Up") }] : []
                }
            }
            ColumnLayout {
                id: factCol
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 3
                spacing: Theme.s3
                HwRows {
                    Repeater {
                        model: hw.main ? hw.facts(hw.main, true) : []
                        HwStatLine { required property var modelData; win: hw.win; label: modelData[0]; value: String(modelData[1]) }
                    }
                }
                SmTrend {
                    win: hw.kept
                    visible: !!(lead.n.wifi && lead.n.wifi.connected)
                    Layout.fillHeight: true
                    Layout.minimumHeight: 48
                    Layout.maximumHeight: 120
                    label: qsTr("Signal")
                    value: hw.win.wifiSignalText(lead.n.wifi)
                    series: [{ key: "dbm:" + lead.n.name, color: hw.kept.cTeal, label: qsTr("Signal") }]
                    yMax: 90                     // from -100 dBm, where nothing is heard, to -10, stronger than beside the router
                    fmt: function (v) { return Math.round(Number(v) - 100) + " dBm"; }
                }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: hw.rest.length === 0          // nothing else to show: the page is this one sentence
        Layout.minimumHeight: 70
        Layout.preferredHeight: 70
        visible: !hw.main
        kicker: qsTr("CONNECTION")
        pipKind: hw.win.snapFailed ? "amber" : "off"
        HwWait { text: !hw.win.snapLoaded ? (hw.win.snapFailed ? qsTr("The network could not be read.") : qsTr("Reading the network…")) : qsTr("No adapter is connected.") }
    }
    GridLayout {
        id: restGrid
        readonly property int cols: Math.max(1, Math.min(hw.rest.length, Math.floor((restGrid.width + Theme.s4) / 300)))
        readonly property int most: { var m = 0; for (var i = 0; i < hw.rest.length; i++) m = Math.max(m, hw.facts(hw.rest[i], false).length); return m; }
        // the quiet interfaces take the height of their lines, and the one in use has the rest; a wide card stands its
        // lines in two columns
        readonly property bool twice: restGrid.width / restGrid.cols >= 620
        readonly property int lines: restGrid.twice ? Math.ceil(restGrid.most / 2) : restGrid.most
        readonly property int rowsN: Math.ceil(hw.rest.length / restGrid.cols)
        readonly property int tall: restGrid.rowsN * (restGrid.lines * (restGrid.twice ? 32 : 22) + 40) + (restGrid.rowsN - 1) * Theme.s4
        Layout.fillWidth: true
        Layout.fillHeight: !hw.main
        Layout.preferredHeight: restGrid.tall
        Layout.minimumHeight: restGrid.tall
        visible: hw.rest.length > 0
        columns: restGrid.cols
        columnSpacing: Theme.s4
        rowSpacing: Theme.s4
        Repeater {
            model: hw.rest.length
            HwPanel {
                id: other
                required property int index
                readonly property var n: hw.rest[other.index] || ({})
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                kicker: hw.win.n(other.n.name) + " · " + hw.win.netKindLabel(other.n.kind)
                trailing: hw.stateOf(other.n)
                pipKind: other.n.state === "up" ? "ice" : "off"
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: restGrid.twice ? 2 : 1
                    columnSpacing: Theme.s6
                    rowSpacing: 0
                    Repeater {
                        model: hw.facts(other.n, false)
                        HwStatLine { required property var modelData; win: hw.win; shares: true; nameW: Theme.typePx(92); Layout.fillHeight: true; Layout.preferredWidth: 1; label: modelData[0]; value: String(modelData[1]) }
                    }
                }
            }
        }
    }
}
