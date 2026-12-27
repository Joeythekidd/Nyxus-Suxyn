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
        // T-0246: no counts are claimed before the services were read; a scope that
        // could not be read is said beside the counts of the one that could.
        sub: win.svc.ok === undefined
             ? (win.readFail("services").length ? qsTr("could not be read") : qsTr("reading services…"))
             : qsTr("%1 running · %2 failed · read-only overview").arg(win.svc.rows.filter(function (r) { return r.active === "active"; }).length).arg(win.svc.rows.filter(function (r) { return r.active === "failed"; }).length)
               + (win.svc.reason ? " · " + qsTr("some could not be read") : "")
        subColor: win.svc.rows.some(function (r) { return r.active === "failed"; }) || win.svc.reason || win.readFail("services").length ? win.cWarmGlow : FaceKit.instDim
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
        BoardFrame { anchors.fill: parent }          // T-0218: the table stands in the Board's frame, as the process table does
        ScrollRail { flick: svcList; x: parent.width - width; y: svcBody.y + svcList.y; height: svcList.height - Theme.s3 }
        ColumnLayout {
            id: svcBody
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
                        readonly property real wide: svcList.wide[modelData.id] || 0
                        visible: wide > 0
                        Layout.preferredWidth: wide; Layout.minimumWidth: wide; Layout.maximumWidth: wide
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
                Layout.bottomMargin: 2 - Theme.s3; bottomMargin: Theme.s3 - 2          // T-0218: the rows run on to the frame's line (SmPanel, `runOn`)
                clip: true
                spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                model: win.svcRows
                // T-0218: how wide each column is now; in a small window, or with larger text, the least telling ones step aside
                readonly property var wide: smRoot.win.colWidths(smRoot.win.svcCols, svcBody.width, ["scope", "enabled", "pid", "desc"], smRoot.win.svcSort)
                delegate: Item {
                    id: sv
                    required property var modelData
                    readonly property var list: ListView.view
                    readonly property var wide: sv.list ? sv.list.wide : ({})
                    width: ListView.view.width
                    height: 26
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: svHov.hovered }
                    Row {
                        anchors.fill: parent
                        SmCellText { width: sv.wide.name || 0; height: parent.height; leftPadding: 6; rightPadding: 8; text: sv.modelData.name.replace(/\.service$/, ""); font.weight: Font.Medium }
                        SmCellText { visible: width > 0; width: sv.wide.desc || 0; height: parent.height; leftPadding: 6; rightPadding: 8; text: sv.modelData.desc; dim: true }
                        // the state is seen before it is read: a white point while the service runs, the failing
                        // tone when it failed; one that is stopped has none
                        RowLayout {
                            width: sv.wide.state || 0; height: parent.height
                            spacing: Theme.s2
                            Item {
                                Layout.leftMargin: 6
                                Layout.preferredWidth: 6; Layout.preferredHeight: 6
                                MbDot { anchors.centerIn: parent; visible: sv.modelData.active === "active" || sv.modelData.active === "failed"; tone: sv.modelData.active === "failed" ? "bad" : "plain" }
                            }
                            SmCellText { Layout.fillWidth: true; text: sv.modelData.active + (sv.modelData.sub && sv.modelData.sub !== sv.modelData.active ? " · " + sv.modelData.sub : ""); color: sv.modelData.active === "active" ? win.cTeal : sv.modelData.active === "failed" ? win.cHot : FaceKit.instMuted }
                        }
                        SmCellText { visible: width > 0; width: sv.wide.enabled || 0; height: parent.height; leftPadding: 6; text: sv.modelData.enabled || "—"; dim: true }
                        SmCellText { visible: width > 0; width: sv.wide.scope || 0; height: parent.height; leftPadding: 6; text: sv.modelData.scope === "user" ? qsTr("mine") : qsTr("system"); dim: true }
                        SmCellText { visible: width > 0; width: sv.wide.pid || 0; height: parent.height; alignRight: true; mono: true; rightPadding: 8; text: sv.modelData.pid ? String(sv.modelData.pid) : "—"; dim: true }
                        SmCellText { width: sv.wide.mem || 0; height: parent.height; alignRight: true; mono: true; rightPadding: 8; text: win.hasNum(sv.modelData.memKb) ? win.sizeKb(sv.modelData.memKb) : "—" }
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
                // nothing to list: why, in plain words, with the system's own words under them when it could not be asked
                ColumnLayout {
                    id: none
                    // T-0246: a dead helper is a failure too, and a scope that could not be
                    // read (svc.scopeFails, per scope from the backend) is never shown as empty.
                    readonly property bool failed: smRoot.win.svc.rows.length === 0 && (!!smRoot.win.svc.reason || smRoot.win.readFail("services").length > 0)
                    readonly property string scopeFail: {
                        var f = smRoot.win.svc.scopeFails || ({});
                        if (smRoot.win.svcScope !== "system" && f.user) return String(f.user);
                        if (smRoot.win.svcScope !== "user" && f.system) return String(f.system);
                        return "";
                    }
                    readonly property string why: none.failed ? (smRoot.win.svc.reason ? String(smRoot.win.svc.reason) : smRoot.win.readFail("services")) : none.scopeFail
                    anchors.centerIn: parent
                    width: Math.min(420, svcList.width - 2 * Theme.s7)
                    visible: svcList.count === 0
                    spacing: Theme.s3
                    EmptyArt { visible: Theme.mxBleed && (none.failed || smRoot.win.svc.rows.length > 0); Layout.alignment: Qt.AlignHCenter; name: none.failed || none.scopeFail.length ? "warn" : "search"; bad: none.failed || none.scopeFail.length > 0 }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: none.failed ? qsTr("The services could not be read.")
                              : none.scopeFail.length ? qsTr("These services could not be read.")
                              : smRoot.win.svc.rows.length ? qsTr("No service matches") : qsTr("reading services…")
                        color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }
                    Text {
                        visible: none.why.length > 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        text: none.why
                        color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                }
            }
        }
    }
    Text {
        Layout.fillWidth: true
        text: qsTr("Services are shown read-only. Starting and stopping them is an administrator task; right-click a service to copy its status or log command.")
        color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight          // T-0218: on two lines in a small window, never cut
        renderType: Theme.textCrisp
    }
}
