import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ SERVICES (read-only) ════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Services"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Services")
        showRange: false
        sub: qsTr("%1 running · %2 failed · read-only overview").arg(win.svc.rows.filter(function (r) { return r.active === "active"; }).length).arg(win.svc.rows.filter(function (r) { return r.active === "failed"; }).length)
        subColor: win.svc.rows.some(function (r) { return r.active === "failed"; }) ? win.cWarmGlow : FaceKit.instDim
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        AppField {
            id: svcField
            Layout.fillWidth: true
            hint: qsTr("Search services")
            text: win.svcQuery
            onEdited: function (t) { win.svcQuery = t; }
        }
        AppSeg {
            small: true
            options: [{ value: "all", label: qsTr("All") }, { value: "active", label: qsTr("Running") }, { value: "failed", label: qsTr("Failed") }, { value: "inactive", label: qsTr("Stopped") }]
            value: win.svcState
            onSelected: function (v) { win.svcState = v; }
        }
        AppSeg {
            small: true
            options: [{ value: "both", label: qsTr("Both") }, { value: "system", label: qsTr("System") }, { value: "user", label: qsTr("Mine") }]
            value: win.svcScope
            onSelected: function (v) { win.svcScope = v; }
        }
    }
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaText, Theme.aFaint * 0.7); SwaPool {}
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaText, Theme.aFaint * 0.7)
            border.width: 1
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s3
            spacing: 2
            RowLayout {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: win.svcCols
                    SmHeadCell { win: smRoot.win;
                        required property var modelData
                        col: modelData
                        resizable: false
                        Layout.preferredWidth: modelData.w || -1
                        Layout.fillWidth: !modelData.w
                        sortKey: win.svcSort
                        desc: win.svcDesc
                        onSortTapped: { if (win.svcSort === modelData.id) win.svcDesc = !win.svcDesc; else { win.svcSort = modelData.id; win.svcDesc = modelData.id === "mem"; } }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.soften(Theme.swaWashInk, 0.08) }
            ListView {
                id: svcList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                model: win.svcRows
                delegate: Item {
                    id: sv
                    required property var modelData
                    width: ListView.view.width
                    height: 26
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: svHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        spacing: 0
                        SmCellText { Layout.preferredWidth: 250; leftPadding: 6; text: sv.modelData.name.replace(/\.service$/, ""); font.weight: Font.Medium }
                        SmCellText { Layout.fillWidth: true; text: sv.modelData.desc; dim: true }
                        SmCellText { Layout.preferredWidth: 110; text: sv.modelData.active + (sv.modelData.sub && sv.modelData.sub !== sv.modelData.active ? " · " + sv.modelData.sub : ""); color: sv.modelData.active === "active" ? win.cTeal : sv.modelData.active === "failed" ? win.cHot : FaceKit.instMuted }
                        SmCellText { Layout.preferredWidth: 80; text: sv.modelData.enabled || "—"; dim: true }
                        SmCellText { Layout.preferredWidth: 60; text: sv.modelData.scope === "user" ? qsTr("mine") : qsTr("system"); dim: true }
                        SmCellText { Layout.preferredWidth: 70; alignRight: true; mono: true; text: sv.modelData.pid ? String(sv.modelData.pid) : "—"; dim: true }
                        SmCellText { Layout.preferredWidth: 84; alignRight: true; mono: true; rightPadding: 6; text: win.hasNum(sv.modelData.memKb) ? win.sizeKb(sv.modelData.memKb) : "—" }
                    }
                    HoverHandler { id: svHov; cursorShape: sv.modelData.pid ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: if (sv.modelData.pid) win.showProcess(sv.modelData.pid) }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: Menu.openAtPointer([
                            { label: qsTr("Go to process"), enabled: !!sv.modelData.pid, action: function () { win.showProcess(sv.modelData.pid); } },
                            { separator: true },
                            { label: qsTr("Copy name"), action: function () { win.copy(sv.modelData.name); } },
                            { label: qsTr("Copy status command"), action: function () { win.copy("systemctl " + (sv.modelData.scope === "user" ? "--user " : "") + "status " + sv.modelData.name); } },
                            { label: qsTr("Copy log command"), action: function () { win.copy("journalctl " + (sv.modelData.scope === "user" ? "--user " : "") + "-u " + sv.modelData.name + " -e"); } }
                        ], null, sv.modelData.name, 0, 0)
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: svcList.count === 0
                    text: win.svc.reason ? win.svc.reason : (win.svc.rows.length ? qsTr("No service matches") : qsTr("reading services…"))
                    color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }
        }
    }
    Text {
        Layout.fillWidth: true
        text: qsTr("Services are shown read-only. Starting and stopping them is an administrator task; right-click a service to copy its status or log command.")
        color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
        renderType: Theme.textCrisp
    }
}
