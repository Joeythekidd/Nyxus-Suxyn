import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ STARTUP ═════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Startup"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Startup")
        showRange: false
        sub: qsTr("%1 apps start when you sign in · %2 started by the desktop").arg(win.startupApps.rows.filter(function (r) { return r.enabled && win.startsHere(r); }).length).arg(win.session.rows.length)
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        title: qsTr("APPS THAT START WHEN YOU SIGN IN")
        note: qsTr("off writes your own override")
        trailing: [ SmBtn { mark: qsTr("Open folder"); icon: "folder"; onTapped: win.openInFiles(win.startupApps.userDir || (win.homeDir + "/.config/autostart")) } ]
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 1
            boundsBehavior: Flickable.StopAtBounds
            model: win.startupApps.rows
            delegate: Item {
                id: su
                required property var modelData
                width: ListView.view.width
                height: 40
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: suHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8; anchors.rightMargin: 8
                    spacing: Theme.s4
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        SmCellText { Layout.fillWidth: true; text: su.modelData.name; font.weight: Font.Medium; color: su.modelData.enabled ? Theme.swaText : FaceKit.instMuted }
                        SmCellText { Layout.fillWidth: true; text: (su.modelData.comment ? su.modelData.comment + "  ·  " : "") + su.modelData.exec; dim: true; font.pixelSize: Theme.tMicro }
                    }
                    SmCellText { Layout.preferredWidth: 150; text: !win.startsHere(su.modelData) ? qsTr("%1 only").arg(String(su.modelData.onlyShowIn || "").replace(/;$/, "").replace(/;/g, ", ") || qsTr("other desktops")) : su.modelData.scope === "user" ? qsTr("yours") : qsTr("system"); dim: true }
                    SmCellText { Layout.preferredWidth: 110; alignRight: true
                        text: !su.modelData.enabled ? qsTr("Off") : win.startsHere(su.modelData) ? qsTr("On") : qsTr("not on %1").arg(win.desktopName)
                        color: su.modelData.enabled && win.startsHere(su.modelData) ? win.cTeal : FaceKit.instMuted }
                    SetSwitch {
                        checked: su.modelData.enabled
                        onToggled: function (v) { win.setStartup(su.modelData, v); }
                    }
                }
                HoverHandler { id: suHov }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: Menu.openAtPointer([
                        { label: su.modelData.enabled ? qsTr("Don't start at sign-in") : qsTr("Start at sign-in"), action: function () { win.setStartup(su.modelData, !su.modelData.enabled); } },
                        { separator: true },
                        { label: qsTr("Open file location"), action: function () { win.openInFiles(String(su.modelData.path).replace(/\/[^\/]*$/, "")); } },
                        { label: qsTr("Copy command"), action: function () { win.copy(su.modelData.exec); } }
                    ], null, su.modelData.name, 0, 0)
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("STARTED BY THE DESKTOP SESSION")
            note: win.session.mode === "lua" ? qsTr("Hyprland Lua config · read-only") : win.session.mode === "conf" ? qsTr("hyprland.conf · read-only") : ""
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.session.rows
                delegate: Item {
                    id: ss
                    required property var modelData
                    width: ListView.view.width
                    height: 24
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: ssHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6; anchors.rightMargin: 6
                        spacing: Theme.s4
                        SmCellText { Layout.preferredWidth: 190; text: ss.modelData.program; font.weight: Font.Medium }
                        SmCellText { Layout.fillWidth: true; text: ss.modelData.cmd; dim: true; mono: true; elide: Text.ElideRight }
                        SmCellText { Layout.preferredWidth: 150; text: String(ss.modelData.file).split("/").pop() + ":" + ss.modelData.line; dim: true; alignRight: true }
                    }
                    HoverHandler { id: ssHov }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: Menu.openAtPointer([
                            { label: qsTr("Copy command"), action: function () { win.copy(ss.modelData.cmd); } },
                            { label: qsTr("Show config file in Files"), action: function () { win.openInFiles(String(ss.modelData.file).replace(/\/[^\/]*$/, "")); } }
                        ], null, ss.modelData.program, 0, 0)
                    }
                }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 2
            title: qsTr("USER SERVICES")
            note: qsTr("start at sign-in · read-only")
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.svc.rows.filter(function (r) { return r.scope === "user" && r.enabled === "enabled"; })
                delegate: Item {
                    id: us
                    required property var modelData
                    width: ListView.view.width
                    height: 22
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6; anchors.rightMargin: 6
                        SmCellText { Layout.fillWidth: true; text: us.modelData.name.replace(/\.service$/, "") }
                        SmCellText { text: us.modelData.active; color: us.modelData.active === "active" ? win.cTeal : us.modelData.active === "failed" ? win.cHot : FaceKit.instMuted }
                    }
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: { win.tab = "Services"; win.svcQuery = us.modelData.name; } }
                }
            }
        }
    }
}
