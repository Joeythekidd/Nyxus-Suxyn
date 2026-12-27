pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../storekit"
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
        // T-0246: no counts are claimed before both lists were read
        sub: win.startupApps.ok === undefined || win.session.ok === undefined
             ? (win.readFail("startup").length || win.readFail("session").length ? qsTr("could not be read") : qsTr("reading…"))
             : qsTr("%1 apps start when you sign in · %2 started by the desktop").arg(win.startupApps.rows.filter(function (r) { return r.enabled && win.startsHere(r); }).length).arg(win.session.rows.length)
               + (win.startupApps.reason || win.session.reason ? " · " + qsTr("some could not be read") : "")
        subColor: win.readFail("startup").length || win.readFail("session").length || win.startupApps.reason || win.session.reason ? win.cWarmGlow : FaceKit.instDim
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        title: qsTr("APPS THAT START WHEN YOU SIGN IN")
        // T-0246: a folder that could not be read is said here, never shown as empty
        note: smRoot.win.startupApps.reason ? String(smRoot.win.startupApps.reason) : qsTr("off writes your own override")
        trailing: [ SmBtn { mark: qsTr("Open folder"); icon: "folder"; onTapped: win.openInFiles(win.startupApps.userDir || (win.homeDir + "/.config/autostart")) } ]
        scroll: appList
        ListView {
            id: appList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 1
            boundsBehavior: Flickable.StopAtBounds
            model: win.startupApps.rows
            // T-0218: a list with nothing in it says so, once it has been read
            // T-0246: one that could NOT be read says that instead
            Text {
                id: appsNone
                readonly property string fail: smRoot.win.readFail("startup").length ? smRoot.win.readFail("startup")
                                               : smRoot.win.startupApps.rows.length === 0 && smRoot.win.startupApps.reason ? String(smRoot.win.startupApps.reason) : ""
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 24)
                wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                visible: appList.count === 0 && (smRoot.win.startupApps.ok === true || appsNone.fail.length > 0)
                textFormat: Text.PlainText
                text: appsNone.fail.length ? qsTr("The startup apps could not be read — %1").arg(appsNone.fail) : qsTr("No app starts when you sign in.")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            delegate: Item {
                id: su
                required property var modelData
                readonly property var host: smRoot.win
                width: ListView.view.width
                height: 40
                SmRowBg { win: su.host; anchors.fill: parent; lit: suHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8; anchors.rightMargin: 8
                    spacing: Theme.s4
                    // T-0145: the app that starts, in its own colour (its entry's name, then its program's)
                    AppStage.Mark {
                        size: 24; reach: 2.8; glyph: "rocket"
                        glow: su.modelData.enabled ? (suHov.hovered ? 0.40 : 0.30) : 0
                        opacity: su.modelData.enabled ? 1 : 0.55
                        icon: su.host.iconForKey(String(su.modelData.file || "").replace(/\.desktop$/, "")) || su.host.procIconOf("", su.modelData.exec)
                        name: su.modelData.name
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        SmCellText { Layout.fillWidth: true; text: su.modelData.name; font.weight: Font.Medium; color: su.modelData.enabled ? Theme.swaText : FaceKit.instMuted }
                        SmCellText { Layout.fillWidth: true; text: (su.modelData.comment ? su.modelData.comment + "  ·  " : "") + su.modelData.exec; dim: true; font.pixelSize: Theme.tMicro }
                    }
                    SmCellText { Layout.preferredWidth: Theme.typePx(110); text: !win.startsHere(su.modelData) ? qsTr("%1 only").arg(String(su.modelData.onlyShowIn || "").replace(/;$/, "").replace(/;/g, ", ") || qsTr("other desktops")) : su.modelData.scope === "user" ? qsTr("yours") : qsTr("system"); dim: true }
                    SmCellText { Layout.preferredWidth: Theme.typePx(96); alignRight: true
                        text: !su.modelData.enabled ? qsTr("Off") : win.startsHere(su.modelData) ? qsTr("On") : qsTr("not on %1").arg(win.desktopName)
                        color: su.modelData.enabled && win.startsHere(su.modelData) ? win.cTeal : FaceKit.instMuted }
                    SetSwitch {
                        checked: su.modelData.enabled
                        // T-0246: the pip says an apply is in flight, or that it failed
                        pending: su.host.togglePending === su.modelData.file
                        failed: su.host.toggleFailed === su.modelData.file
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
            scroll: deskList
            ListView {
                id: deskList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.session.rows
                // T-0218: a list with nothing in it says so, once it has been read
                // T-0246: one that could NOT be read says that instead
                Text {
                    id: deskNone
                    readonly property string fail: smRoot.win.readFail("session").length ? smRoot.win.readFail("session")
                                                   : smRoot.win.session.rows.length === 0 && smRoot.win.session.reason ? String(smRoot.win.session.reason) : ""
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 24)
                    wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                    visible: deskList.count === 0 && (smRoot.win.session.ok === true || deskNone.fail.length > 0)
                    textFormat: Text.PlainText
                    text: deskNone.fail.length ? qsTr("Could not be read — %1").arg(deskNone.fail) : qsTr("The desktop session starts nothing of its own.")
                    color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
                delegate: Item {
                    id: ss
                    required property var modelData
                    width: ListView.view.width
                    // T-0218: the program, then where it is written; its command between them when there is room to read one
                    readonly property int whoW: Math.round(Math.min(Theme.typePx(190), ss.width * 0.4))
                    readonly property int fileW: Theme.typePx(112)
                    height: 24
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: ssHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6; anchors.rightMargin: 6
                        spacing: Theme.s4
                        SmCellText { Layout.fillWidth: !ssCmd.visible; Layout.preferredWidth: ss.whoW; text: ss.modelData.program; font.weight: Font.Medium }
                        SmCellText { id: ssCmd; visible: ss.width - ss.whoW - ss.fileW - 2 * Theme.s4 - 12 >= Theme.typePx(110); Layout.fillWidth: true; text: ss.modelData.cmd; dim: true; mono: true; elide: Text.ElideRight }
                        SmCellText { Layout.preferredWidth: ss.fileW; text: String(ss.modelData.file).split("/").pop() + ":" + ss.modelData.line; dim: true; alignRight: true }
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
            scroll: mineList
            ListView {
                id: mineList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.svc.rows.filter(function (r) { return r.scope === "user" && r.enabled === "enabled"; })
                // T-0218: a list with nothing in it says so, once it has been read
                // T-0246: a dead helper, or a user scope that failed on its own, is never shown as empty
                Text {
                    anchors.centerIn: parent
                    readonly property bool failed: smRoot.win.readFail("services").length > 0
                                                   || !!(smRoot.win.svc.scopeFails && smRoot.win.svc.scopeFails.user)
                                                   || (!!smRoot.win.svc.reason && smRoot.win.svc.rows.length === 0)
                    visible: mineList.count === 0 && (failed || smRoot.win.svc.ok === true)
                    textFormat: Text.PlainText
                    text: failed ? qsTr("The services could not be read.") : qsTr("No service of yours starts at sign-in.")
                    color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
                delegate: Item {
                    id: us
                    required property var modelData
                    width: ListView.view.width
                    height: 24                  // as its neighbour's rows: the two lists stand level
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: usHov.hovered }
                    HoverHandler { id: usHov; cursorShape: Qt.PointingHandCursor }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6; anchors.rightMargin: 6
                        SmCellText { Layout.fillWidth: true; text: us.modelData.name.replace(/\.service$/, "") }
                        // its state is seen before it is read, as on the Services page
                        MbDot { visible: us.modelData.active === "active" || us.modelData.active === "failed"; tone: us.modelData.active === "failed" ? "bad" : "plain" }
                        SmCellText { text: us.modelData.active; color: us.modelData.active === "active" ? win.cTeal : us.modelData.active === "failed" ? win.cHot : FaceKit.instMuted }
                    }
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: { win.tab = "Services"; win.svcQuery = us.modelData.name; } }
                }
            }
        }
    }
}
