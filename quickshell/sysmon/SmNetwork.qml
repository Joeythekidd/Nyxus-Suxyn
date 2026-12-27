pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../storekit"
import QtQuick
import QtQuick.Layouts

// ═══ NETWORK ═════════════════════════════════════════════
// T-0218: the page opens on its one large reading: what comes in now, with what goes out, the highest of the range on
// show and what has gone through since the machine started beside it, and the range drawn under it. It tells all the
// interfaces together, or the one chosen in the list beside it (a click, or the arrow keys): then its addresses and its
// errors stand under its graph, where every interface used to have a card of its own. The list shows each one with its
// state, its own small graph and its two readings, so nothing has to be chosen to see which one is at work.
ColumnLayout {
    id: smRoot
    required property var win
    property string pick: ""                 // the interface the large card tells; "" = all of them together
    readonly property var all: smRoot.win.ifaceList
    // the chosen one as it is now; one that has gone (a dock unplugged) leaves all of them together
    readonly property var one: { for (var i = 0; i < smRoot.all.length; i++) if (smRoot.all[i].name === smRoot.pick) return smRoot.all[i]; return null; }
    readonly property var addr: smRoot.one ? smRoot.win.addrs[smRoot.one.name] || ({}) : ({})
    readonly property var rx: smRoot.one ? smRoot.win.numOrNull(smRoot.one.rxBps) : smRoot.win.netRx
    readonly property var tx: smRoot.one ? smRoot.win.numOrNull(smRoot.one.txBps) : smRoot.win.netTx
    readonly property string rxKey: smRoot.one ? "rx:" + smRoot.one.name : "rx"
    readonly property string txKey: smRoot.one ? "tx:" + smRoot.one.name : "tx"
    readonly property var spanRx: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf(smRoot.rxKey); }
    readonly property var spanTx: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf(smRoot.txKey); }
    readonly property var rxWords: String(smRoot.win.netStr(smRoot.rx)).split(" ")        // "2.4 MB/s": the figure, then its unit
    readonly property int upCount: smRoot.all.filter(function (i) { return i.up; }).length
    function sumOf(field) {
        var t = 0, any = false;
        for (var i = 0; i < smRoot.all.length; i++) if (smRoot.win.hasNum(smRoot.all[i][field])) { t += Number(smRoot.all[i][field]); any = true; }
        return any ? smRoot.win.sizeB(t) : "—";
    }
    function total(field) {
        return smRoot.one ? smRoot.win.sizeB(smRoot.one[field]) : smRoot.sumOf(field);
    }
    // T-0246 look pass: what a row with room tells on its third line — the interface's address and what has
    // passed through it since the machine started. The addresses are read while this page shows; before they
    // are, or where the reader said why it could not, the line claims only what is known (as the card's own
    // address line does).
    function rowMore(a) {
        // the fourth line, where the row is deeper still: whether anything went wrong
        // (the packet counts themselves stand on the right, under the speeds)
        if (a.rxPackets === undefined) return "";
        var errs = (Number(a.rxErrs) || 0) + (Number(a.txErrs) || 0);
        var drops = (Number(a.rxDrop) || 0) + (Number(a.txDrop) || 0);
        var parts = [errs > 0 ? qsTr("%1 errors").arg(errs) : qsTr("no errors")];
        if (drops > 0) parts.push(qsTr("%1 dropped").arg(drops));
        return parts.join(" · ");
    }
    function rowDetail(i, a) {
        var parts = [];
        if (a.reason) parts.push(String(a.reason));
        else if (a.v4 !== undefined) {
            parts.push(a.v4.length ? String(a.v4[0]) : qsTr("no IPv4"));
            if (a.mac) parts.push(String(a.mac));
        }
        if (smRoot.win.hasNum(i.rxTotal) || smRoot.win.hasNum(i.txTotal))
            parts.push(qsTr("since boot ↓ %1 · ↑ %2").arg(smRoot.win.sizeB(i.rxTotal)).arg(smRoot.win.sizeB(i.txTotal)));
        return parts.join(" · ");
    }
    function markOf(i, a) { return a.virtual ? "network-workgroup" : i.kind === "wifi" ? "network-wireless" : "network-wired"; }
    function stateOf(i, a) {
        return (i.up ? qsTr("up") : qsTr("down")) + " · " + (a.virtual ? qsTr("virtual") : i.kind === "wifi" ? "Wi-Fi" : qsTr("wired"))
             + (i.speedMbps > 0 ? " · " + i.speedMbps + " Mb/s" : (i.wifiQual >= 0 ? qsTr(" · signal %1%").arg(Math.round(100 * Math.min(70, i.wifiQual) / 70)) : ""));
    }
    function copyMenu(i, a) {
        Menu.openAtPointer([
            { label: qsTr("Copy IP address"), enabled: !!(a.v4 && a.v4.length), action: function () { smRoot.win.copy(String(a.v4[0]).split("/")[0]); } },
            { label: qsTr("Copy MAC address"), enabled: !!a.mac, action: function () { smRoot.win.copy(a.mac); } },
            { label: qsTr("Copy all addresses"), action: function () { smRoot.win.copy([].concat(a.v4 || [], a.v6 || []).join("\n")); } }
        ], null, i.name, 0, 0);
    }
    // how wide each column of the connections' table is now; short of room the least telling ones step aside
    readonly property var cols: smRoot.win.colWidths([{ id: "proto", w: 52 }, { id: "local", w: 0, min: 150 }, { id: "remote", w: 0, min: 150 }, { id: "state", w: 84 }, { id: "proc", w: 160 }],
                                                     conns.bodyW, ["proto", "state", "local"])
    anchors.fill: parent
    visible: win.tab === "Network"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Network")
        sub: qsTr("down %1 · up %2").arg(smRoot.win.netStr(smRoot.win.netRx)).arg(smRoot.win.netStr(smRoot.win.netTx))
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4          // T-0246 look pass: the rows fill at less height; Connections takes what they saved
        spacing: Theme.s3
        SmPanel {
            id: flow
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            title: smRoot.one ? smRoot.one.name : qsTr("Every interface")
            note: qsTr("last %1").arg(smRoot.win.agoText(smRoot.win.rangeSecs))
            SmReading {
                crown: Theme.s3          // T-0246: the figure's ink stands off the frame's line, as Condition's heads do
                px: Math.max(Theme.typePx(36), Math.min(Theme.typePx(80), Math.round(Math.min(flow.height * 0.22, flow.width * 0.12))))          // the widest reading of all pages: a rate, with its way
                besideAt: 0.44
                mark: "↓"
                text: smRoot.win.hasNum(smRoot.rx) ? smRoot.rxWords[0] : ""
                unit: smRoot.rxWords.length > 1 ? smRoot.rxWords[1] : ""
                room: "88.8"
                roomUnit: smRoot.win.netBits ? "Mbit/s" : "MB/s"
                facts: smRoot.one ? smRoot.stateOf(smRoot.one, smRoot.addr) : smRoot.all.length ? qsTr("%1 of %2 up").arg(smRoot.upCount).arg(smRoot.all.length) : ""
                SmStats {
                    SmStat {
                        label: "↑ " + qsTr("Up")
                        value: smRoot.win.netStr(smRoot.tx)
                        sub: smRoot.spanTx && smRoot.spanTx.n > 1 ? qsTr("peak %1").arg(smRoot.win.netStr(smRoot.spanTx.peak)) : ""
                    }
                    SmStat {
                        label: "↓ " + qsTr("Peak")
                        value: smRoot.spanRx ? smRoot.win.netStr(smRoot.spanRx.peak) : "—"
                        sub: smRoot.spanRx && smRoot.spanRx.n > 1 ? qsTr("avg %1").arg(smRoot.win.netStr(smRoot.spanRx.avg)) : ""
                    }
                    SmStat {
                        label: "↓ " + qsTr("Since boot")
                        value: smRoot.total("rxTotal")
                        sub: "↑ " + smRoot.total("txTotal")
                    }
                }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: smRoot.rxKey, color: smRoot.win.cTeal, label: qsTr("Down") }, { key: smRoot.txKey, color: smRoot.win.cPlum, label: qsTr("Up") }]
                yMax: 0; floorMax: 65536
                fmt: function (v) { return smRoot.win.netStr(v); }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                SmLegend { win: smRoot.win; label: qsTr("Down"); swatch: smRoot.win.cTeal; line: 0 }
                SmLegend { win: smRoot.win; label: qsTr("Up"); swatch: smRoot.win.cPlum; line: 1 }
                SmParts {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    color: FaceKit.instMuted; font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tCaption
                    // T-0246: "no IPv4" is only said once the addresses were read; a helper that
                    // could not read them says its own reason ("addresses need `ip`"), and one
                    // that did not answer says so.
                    all: smRoot.one ? (smRoot.win.readFail("ifaddrs").length ? qsTr("The addresses could not be read.")
                                       : smRoot.addr.reason ? String(smRoot.addr.reason)
                                       : smRoot.addr.v4 === undefined ? ""
                                       : (smRoot.addr.v4.length ? smRoot.addr.v4.join(", ") : qsTr("no IPv4")) + (smRoot.addr.mac ? " · " + smRoot.addr.mac : "")
                                         + (smRoot.addr.rxErrs || smRoot.addr.txErrs ? qsTr(" · %1 errors").arg((smRoot.addr.rxErrs || 0) + (smRoot.addr.txErrs || 0)) : ""))
                                     : smRoot.win.hasNum(smRoot.win.conns.established) ? qsTr("%1 connected · %2 listening").arg(smRoot.win.conns.established).arg(smRoot.win.conns.listen) : ""
                }
            }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (smRoot.one) smRoot.copyMenu(smRoot.one, smRoot.addr) }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: smRoot.width < Theme.typePx(640) ? 4 : 3          // short of room the names need more of it
            title: qsTr("Interfaces")
            scroll: ifList
            ListView {
                id: ifList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                activeFocusOnTab: true
                // the first row is all of them together; it is only there when there is more than one to put together
                readonly property int extra: smRoot.all.length > 1 ? 1 : 0
                readonly property int at: { for (var i = 0; i < smRoot.all.length; i++) if (smRoot.all[i].name === smRoot.pick) return i + ifList.extra; return 0; }
                function choose(row) {
                    if (row < 0 || row >= ifList.count) return;
                    smRoot.pick = row < ifList.extra ? "" : smRoot.all[row - ifList.extra].name;
                    ifList.positionViewAtIndex(row, ListView.Contain);
                }
                Accessible.role: Accessible.List
                Accessible.name: qsTr("Interfaces")
                Keys.onPressed: function (ev) {
                    if (ev.key === Qt.Key_Down) { ifList.choose(ifList.at + 1); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Up) { ifList.choose(ifList.at - 1); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Home) { ifList.choose(0); ev.accepted = true; }
                    else if (ev.key === Qt.Key_End) { ifList.choose(ifList.count - 1); ev.accepted = true; }
                    else if (ev.key === Qt.Key_Menu && smRoot.one) { smRoot.copyMenu(smRoot.one, smRoot.addr); ev.accepted = true; }
                }
                model: smRoot.all.length + ifList.extra         // built once for each interface; what a row tells is read, not rebuilt
                delegate: Item {
                    id: lk
                    required property int index
                    readonly property var i: lk.index < ifList.extra ? null : smRoot.all[lk.index - ifList.extra] || null
                    readonly property var a: lk.i ? smRoot.win.addrs[lk.i.name] || ({}) : ({})
                    readonly property bool on: ifList.at === lk.index
                    readonly property bool up: lk.i === null || lk.i.up === true
                    width: ListView.view.width
                    // T-0246 look pass: the rows share the card's height, as the CPU page's thread cells do, so a
                    // tall window deepens each interface instead of leaving the card's lower corner bare. A row
                    // with room earns it: the address and the totals on a third line, and a taller graph.
                    height: Math.max(44, Math.floor((ifList.height - Math.max(0, ifList.count - 1) * ifList.spacing) / Math.max(1, ifList.count)))
                    readonly property bool deep: lk.height >= 62
                    readonly property bool deeper: lk.height >= 84          // room for a fourth line: the packets
                    Accessible.role: Accessible.ListItem
                    Accessible.name: (lk.i ? lk.i.name + ", " + smRoot.stateOf(lk.i, lk.a) : qsTr("Every interface")) + ", " + qsTr("down %1 · up %2").arg(lkRx.text).arg(lkTx.text)
                    SmRowBg { win: smRoot.win; anchors.fill: parent; on: lk.on; lit: lkHov.hovered }
                    SwaMark { on: lk.on; hover: lkHov.hovered; side: "left"; inset: 2; z: 2 }
                    HoverHandler { id: lkHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { ifList.choose(lk.index); ifList.forceActiveFocus(); } }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (lk.i) smRoot.copyMenu(lk.i, lk.a) }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s3
                        spacing: Theme.s4
                        AppStage.Mark { size: 20; reach: 3; glow: lk.on || lkHov.hovered ? 0.36 : 0.26; opacity: lk.up ? 1 : 0.55; glyph: "net"; icon: lk.i ? smRoot.markOf(lk.i, lk.a) : ""; name: lk.i ? lk.i.name : qsTr("Every interface") }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 72
                            spacing: 0
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: lk.i ? lk.i.name : qsTr("Every interface")
                                color: lk.up ? Theme.swaText : FaceKit.instMuted
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: lk.on ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }
                            SmParts {
                                Layout.fillWidth: true
                                all: lk.i ? smRoot.stateOf(lk.i, lk.a) : qsTr("%1 of %2 up").arg(smRoot.upCount).arg(smRoot.all.length)
                                color: FaceKit.instDim
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tMicro
                            }
                            SmParts {
                                visible: lk.deep
                                Layout.fillWidth: true
                                all: lk.i ? smRoot.rowDetail(lk.i, lk.a) : qsTr("since boot ↓ %1 · ↑ %2").arg(smRoot.sumOf("rxTotal")).arg(smRoot.sumOf("txTotal"))
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tMicro
                            }
                            SmParts {
                                visible: lk.deeper && lk.i !== null
                                Layout.fillWidth: true
                                all: lk.i ? smRoot.rowMore(lk.a) : ""
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tMicro
                            }
                        }
                        SmChart { win: smRoot.win;
                            visible: lk.up && lk.width >= Theme.typePx(300)
                            Layout.preferredWidth: Math.round(lk.width * 0.24)
                            Layout.preferredHeight: lk.deep ? Math.min(lk.deeper ? 96 : 48, lk.height - 28) : 24          // a deep row's graph takes the room its row was given
                            axis: false
                            series: [{ key: lk.i ? "rx:" + lk.i.name : "rx", color: smRoot.win.cTeal, label: qsTr("Down") }]
                            yMax: 0; floorMax: 65536
                            fmt: function (v) { return smRoot.win.netStr(v); }
                            emptyText: ""
                        }
                        ColumnLayout {
                            visible: lk.up
                            // a layout in a layout fills unless told not to, and would give up its figures' room;
                            // a deeper interface row's column is wider: it carries the packet counts under the
                            // speeds. The "every interface" row has no packet line and keeps its name the room
                            // (the speeds stay level: the column is right-aligned at the same edge in every row).
                            Layout.fillWidth: false; Layout.preferredWidth: Theme.typePx(lk.deeper && lk.i !== null ? 104 : 74)
                            spacing: 0
                            Text {
                                id: lkRx
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: "↓ " + smRoot.win.netStr(lk.i ? lk.i.rxBps : smRoot.win.netRx)
                                color: Theme.swaText
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tCaption
                                horizontalAlignment: Text.AlignRight
                            }
                            Text {
                                id: lkTx
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: "↑ " + smRoot.win.netStr(lk.i ? lk.i.txBps : smRoot.win.netTx)
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tCaption
                                horizontalAlignment: Text.AlignRight
                            }
                            // T-0246: a deeper row's packet counts, under the speeds, named in a word for
                            // people; only once the addresses' read brought them
                            Text {
                                visible: lk.deeper && lk.i !== null && lk.a.rxPackets !== undefined
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s1
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: qsTr("Packets")
                                color: FaceKit.instDim
                                font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                                horizontalAlignment: Text.AlignRight
                            }
                            Text {
                                visible: lk.deeper && lk.i !== null && lk.a.rxPackets !== undefined
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: lk.a.rxPackets !== undefined ? "↓ " + smRoot.win.kilo(lk.a.rxPackets) + " · ↑ " + smRoot.win.kilo(lk.a.txPackets) : ""
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tMicro
                                horizontalAlignment: Text.AlignRight
                            }
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    // T-0246: "no interface found" is a reading; before the first sample nothing is claimed
                    visible: smRoot.all.length === 0 && smRoot.win.everLoaded
                    text: qsTr("No network interface found.")
                    color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
            }
            FocusRing { parent: ifList; anchors.fill: parent; active: ifList.activeFocus; radius: Theme.r1 }
        }
    }
    SmPanel {
        id: conns
        scroll: connList
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        title: qsTr("CONNECTIONS")
        note: smRoot.win.readFail("conns").length ? qsTr("could not be read")
              : smRoot.win.connData.total !== undefined ? qsTr("%1 sockets · owners shown for your own programs").arg(smRoot.win.connData.total) : qsTr("reading…")
        trailing: [
            AppSeg {
                small: true
                options: [{ value: "ESTABLISHED", label: qsTr("Connected") }, { value: "LISTEN", label: qsTr("Listening") }, { value: "all", label: qsTr("All") }]
                value: smRoot.win.connState
                onSelected: function (v) { smRoot.win.connState = v; }
            }
        ]
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            SmCellText { visible: smRoot.cols.proto > 0; Layout.preferredWidth: smRoot.cols.proto || 0; text: qsTr("Proto"); dim: true; leftPadding: 6 }
            SmCellText { visible: smRoot.cols.local > 0; Layout.preferredWidth: smRoot.cols.local || 0; text: qsTr("Local"); dim: true }
            SmCellText { Layout.preferredWidth: smRoot.cols.remote; text: qsTr("Remote"); dim: true }
            SmCellText { visible: smRoot.cols.state > 0; Layout.preferredWidth: smRoot.cols.state || 0; text: qsTr("State"); dim: true }
            SmCellText { Layout.preferredWidth: smRoot.cols.proc; text: qsTr("Process"); dim: true }
        }
        ListView {
            id: connList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: smRoot.win.connRows
            Text {
                anchors.centerIn: parent
                visible: smRoot.win.connRows.length === 0 && (smRoot.win.connData.total !== undefined || smRoot.win.readFail("conns").length > 0)
                textFormat: Text.PlainText
                text: smRoot.win.readFail("conns").length ? qsTr("The connections could not be read.") : qsTr("No connection of this kind right now.")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            delegate: Item {
                id: cr
                required property var modelData
                width: ListView.view.width
                height: 24
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: crHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    SmCellText { visible: smRoot.cols.proto > 0; Layout.preferredWidth: smRoot.cols.proto || 0; leftPadding: 6; text: cr.modelData.proto; dim: true; mono: true }
                    SmCellText { visible: smRoot.cols.local > 0; Layout.preferredWidth: smRoot.cols.local || 0; text: cr.modelData.local; mono: true }
                    SmCellText { Layout.preferredWidth: smRoot.cols.remote; text: cr.modelData.state === "LISTEN" || cr.modelData.state === "UNCONN" ? "—" : cr.modelData.remote; mono: true }
                    SmCellText { visible: smRoot.cols.state > 0; Layout.preferredWidth: smRoot.cols.state || 0; text: cr.modelData.state.toLowerCase(); color: cr.modelData.state === "ESTABLISHED" ? smRoot.win.cTeal : FaceKit.instMuted }
                    SmCellText { Layout.preferredWidth: smRoot.cols.proc; text: cr.modelData.proc ? cr.modelData.proc + "  " + cr.modelData.pid : qsTr("(other user)"); dim: !cr.modelData.proc }
                }
                HoverHandler { id: crHov; cursorShape: cr.modelData.pid ? Qt.PointingHandCursor : Qt.ArrowCursor }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: if (cr.modelData.pid) smRoot.win.showProcess(cr.modelData.pid) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: Menu.openAtPointer([
                        { label: qsTr("Go to process"), enabled: !!cr.modelData.pid, action: function () { smRoot.win.showProcess(cr.modelData.pid); } },
                        { label: qsTr("Copy remote address"), enabled: cr.modelData.state !== "LISTEN", action: function () { smRoot.win.copy(cr.modelData.remote); } },
                        { label: qsTr("Copy local address"), action: function () { smRoot.win.copy(cr.modelData.local); } }
                    ], null, cr.modelData.local, 0, 0)
                }
            }
        }
    }
}
