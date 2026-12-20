import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ NETWORK ═════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Network"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Network")
        sub: qsTr("down %1 · up %2").arg(win.netStr(win.netRx)).arg(win.netStr(win.netTx))
    }
    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(ifGrid.implicitHeight, 440)
        clip: true
        contentWidth: width
        contentHeight: ifGrid.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        GridLayout {
            id: ifGrid
            width: parent.width
            columns: win.ifaceList.length > 1 ? (win.ifaceList.length > 2 ? 3 : 2) : 1
            rowSpacing: Theme.s3
            columnSpacing: Theme.s3
            Repeater {
                model: win.ifaceList
                SmPanel {
                    id: ifc
                    required property var modelData
                    readonly property var a: win.addrs[ifc.modelData.name] || ({})
                    Layout.fillWidth: true
                    Layout.preferredHeight: 214
                    title: ifc.modelData.name.toUpperCase()
                    note: (ifc.modelData.up ? qsTr("up") : qsTr("down")) + " · " + (ifc.a.virtual ? qsTr("virtual") : ifc.modelData.kind === "wifi" ? "Wi-Fi" : qsTr("wired"))
                          + (ifc.modelData.speedMbps > 0 ? " · " + ifc.modelData.speedMbps + " Mb/s" : (ifc.modelData.wifiQual >= 0 ? qsTr(" · signal %1%").arg(Math.round(100 * Math.min(70, ifc.modelData.wifiQual) / 70)) : ""))
                    noteColor: ifc.modelData.up ? win.cTeal : FaceKit.instMuted
                    SmChart { win: smRoot.win;
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        series: [{ key: "rx:" + ifc.modelData.name, color: win.cTeal, label: qsTr("Down") }, { key: "tx:" + ifc.modelData.name, color: win.cPlum, label: qsTr("Up") }]
                        yMax: 0; floorMax: 65536
                        fmt: function (v) { return win.netStr(v); }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        SmLegend { win: smRoot.win; label: qsTr("Down"); value: win.netStr(ifc.modelData.rxBps); swatch: win.cTeal }
                        SmLegend { win: smRoot.win; label: qsTr("Up"); value: win.netStr(ifc.modelData.txBps); swatch: win.cPlum }
                    }
                    SmCellText { Layout.fillWidth: true; mono: true; dim: true; text: (ifc.a.v4 && ifc.a.v4.length ? ifc.a.v4.join(", ") : qsTr("no IPv4")) + (ifc.a.mac ? "  ·  " + ifc.a.mac : "") }
                    SmCellText { Layout.fillWidth: true; mono: true; dim: true; text: qsTr("since boot ↓ %1  ↑ %2").arg(win.sizeB(ifc.modelData.rxTotal)).arg(win.sizeB(ifc.modelData.txTotal)) + (ifc.a.rxErrs || ifc.a.txErrs ? qsTr(" · %1 errors").arg((ifc.a.rxErrs || 0) + (ifc.a.txErrs || 0)) : "") }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: Menu.openAtPointer([
                            { label: qsTr("Copy IP address"), enabled: !!(ifc.a.v4 && ifc.a.v4.length), action: function () { win.copy(String(ifc.a.v4[0]).split("/")[0]); } },
                            { label: qsTr("Copy MAC address"), enabled: !!ifc.a.mac, action: function () { win.copy(ifc.a.mac); } },
                            { label: qsTr("Copy all addresses"), action: function () { win.copy([].concat(ifc.a.v4 || [], ifc.a.v6 || []).join("\n")); } }
                        ], null, ifc.modelData.name, 0, 0)
                    }
                }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        title: qsTr("CONNECTIONS")
        note: win.connData.total !== undefined ? qsTr("%1 sockets · owners shown for your own programs").arg(win.connData.total) : qsTr("reading…")
        trailing: [
            AppSeg {
                small: true
                options: [{ value: "ESTABLISHED", label: qsTr("Connected") }, { value: "LISTEN", label: qsTr("Listening") }, { value: "all", label: qsTr("All") }]
                value: win.connState
                onSelected: function (v) { win.connState = v; }
            }
        ]
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            SmCellText { Layout.preferredWidth: 52; text: qsTr("Proto"); dim: true; leftPadding: 6 }
            SmCellText { Layout.preferredWidth: 220; text: qsTr("Local"); dim: true }
            SmCellText { Layout.fillWidth: true; text: qsTr("Remote"); dim: true }
            SmCellText { Layout.preferredWidth: 96; text: qsTr("State"); dim: true }
            SmCellText { Layout.preferredWidth: 160; text: qsTr("Process"); dim: true }
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: win.connRows
            delegate: Item {
                id: cr
                required property var modelData
                width: ListView.view.width
                height: 24
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: crHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    SmCellText { Layout.preferredWidth: 52; leftPadding: 6; text: cr.modelData.proto; dim: true; mono: true }
                    SmCellText { Layout.preferredWidth: 220; text: cr.modelData.local; mono: true }
                    SmCellText { Layout.fillWidth: true; text: cr.modelData.state === "LISTEN" || cr.modelData.state === "UNCONN" ? "—" : cr.modelData.remote; mono: true }
                    SmCellText { Layout.preferredWidth: 96; text: cr.modelData.state.toLowerCase(); color: cr.modelData.state === "ESTABLISHED" ? win.cTeal : FaceKit.instMuted }
                    SmCellText { Layout.preferredWidth: 160; text: cr.modelData.proc ? cr.modelData.proc + "  " + cr.modelData.pid : qsTr("(other user)"); dim: !cr.modelData.proc }
                }
                HoverHandler { id: crHov; cursorShape: cr.modelData.pid ? Qt.PointingHandCursor : Qt.ArrowCursor }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: if (cr.modelData.pid) win.showProcess(cr.modelData.pid) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: Menu.openAtPointer([
                        { label: qsTr("Go to process"), enabled: !!cr.modelData.pid, action: function () { win.showProcess(cr.modelData.pid); } },
                        { label: qsTr("Copy remote address"), enabled: cr.modelData.state !== "LISTEN", action: function () { win.copy(cr.modelData.remote); } },
                        { label: qsTr("Copy local address"), action: function () { win.copy(cr.modelData.local); } }
                    ], null, cr.modelData.local, 0, 0)
                }
            }
        }
    }
}
