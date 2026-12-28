// MailProviders: every provider Mail knows by name, each with the addresses it stands for; a press starts there (T-0264).
pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

GridLayout {
    id: pv
    property var app: null
    property string current: ""
    signal picked(string pid)
    columns: 1
    columnSpacing: Theme.s5; rowSpacing: Theme.s1
    Repeater {
        model: pv.app ? pv.app.presets : []
        Item {
            id: pr
            required property var modelData
            Layout.fillWidth: true
            Layout.preferredWidth: 100
            Layout.fillHeight: true
            implicitHeight: 44
            readonly property real top0: Math.round((pr.height - 38) / 2)
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: pr.modelData.name
            Accessible.onPressAction: pv.picked(pr.modelData.id)
            Keys.onReturnPressed: pv.picked(pr.modelData.id)
            Keys.onEnterPressed: pv.picked(pr.modelData.id)
            Rectangle { anchors.fill: parent; radius: Theme.r1; color: prHov.hovered || pr.activeFocus || pv.current === pr.modelData.id ? Theme.soften(Theme.calTodayPool, 0.5) : "transparent" }
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: Theme.hair; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
            FocusRing { anchors.fill: parent; radius: Theme.r1; active: pr.activeFocus }
            MailText { x: Theme.s3; y: pr.top0; width: parent.width - 2 * x - Theme.s6; text: pr.modelData.name; color: Theme.swaTextValue; font.pixelSize: Theme.tBody }
            MailText { x: Theme.s3; y: pr.top0 + 19; width: parent.width - 2 * x - Theme.s6; text: pr.modelData.domains.length ? pr.modelData.domains.slice(0, 3).join(", ") : qsTr("Any IMAP provider — type the servers"); font.pixelSize: Theme.tCaption; color: Theme.swaTextLabel }
            NyxIcon { anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "chev"; size: 12; color: prHov.hovered ? Theme.swaTextValue : Theme.swaTextLabel }
            HoverHandler { id: prHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: pv.picked(pr.modelData.id) }
        }
    }
}
