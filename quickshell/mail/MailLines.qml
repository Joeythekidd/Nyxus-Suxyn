// MailLines: an open section of messages: its name in the wine line, how many there are, and as many of them as the height
// holds, never half a one (T-0264).
//   app   the Mail window     rows   messages (with acct and folder)     none   what stands there when there is none
pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

Item {
    id: ml
    property var app: null
    property string label: ""
    property string none: ""
    property var rows: []
    property bool names: true               // who wrote it leads (off: the subject does, everything is from one person)
    // with room to spare a row also says how the message begins
    readonly property real room: ml.height - head.height - Theme.s2
    readonly property bool tall: ml.names && ml.rows.length > 0 && ml.rows.length * 64 <= ml.room
    readonly property int rowH: ml.tall ? 64 : 46
    readonly property real most: head.height + Theme.s2 + Math.max(1, ml.rows.length) * (ml.names ? 64 : 46)      // no taller than its rows
    readonly property int fit: Math.max(0, Math.floor(ml.room / ml.rowH))
    readonly property int hiddenRows: Math.max(0, ml.rows.length - ml.fit)
    signal picked(var m)
    implicitHeight: head.height + Theme.s2 + 2 * 46
    Item {
        id: head
        width: parent.width; height: Theme.lhLabel + Theme.s2
        AppCap { anchors.left: parent.left; anchors.right: many.left; anchors.rightMargin: Theme.s3; label: ml.label; ruled: true; ruleFade: false }
        MailText { id: many; anchors.right: parent.right; height: Theme.lhLabel; verticalAlignment: Text.AlignVCenter; text: ml.rows.length ? String(ml.rows.length) : ""; color: Theme.swaTextValue }
    }
    MailText { visible: !ml.rows.length; y: head.height + Theme.s3; width: parent.width; text: ml.none; wrapMode: Text.WordWrap }
    Column {
        y: head.height + Theme.s2
        width: parent.width
        // spread over the height, so the foot of a section is never bare while it has rows to show
        spacing: ml.hiddenRows > 0 && ml.fit > 1 ? Math.min(Theme.s4, Math.floor((ml.height - y - ml.fit * ml.rowH) / (ml.fit - 1))) : 0
        Repeater {
            model: ml.rows.slice(0, ml.fit)
            Item {
                id: ln
                required property var modelData
                width: ml.width; height: ml.rowH
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: ln.lead + ", " + ln.second
                Accessible.onPressAction: ml.picked(ln.modelData)
                Keys.onReturnPressed: ml.picked(ln.modelData)
                Keys.onEnterPressed: ml.picked(ln.modelData)
                readonly property string subject: ln.modelData.subject || qsTr("(no subject)")
                readonly property string lead: ml.names ? ml.app.who(ln.modelData.from) : ln.subject
                readonly property string second: ml.names ? ln.subject : (ln.modelData.snippet || ml.app.folderWord(ln.modelData))
                Rectangle { anchors.fill: parent; radius: Theme.r1; color: lnHov.hovered || ln.activeFocus ? Theme.soften(Theme.calTodayPool, 0.5) : "transparent" }
                FocusRing { anchors.fill: parent; radius: Theme.r1; active: ln.activeFocus }
                Rectangle { visible: !ln.modelData.seen; x: 0; anchors.verticalCenter: lt.verticalCenter; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.swaTextValue }
                MailText { id: lt; x: Theme.s4; y: Theme.s2 + 1; width: parent.width - x - wt.width - Theme.s4; text: ln.lead; color: Theme.swaTextValue; font.pixelSize: Theme.tBody; font.weight: ln.modelData.seen ? Font.Normal : Font.DemiBold }
                MailText { id: wt; anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: lt.verticalCenter; text: ml.app.when(ln.modelData.date); color: Theme.swaTextLabel; font.pixelSize: Theme.tCaption; elide: Text.ElideNone }
                MailText { x: Theme.s4; anchors.top: lt.bottom; anchors.topMargin: 1; width: parent.width - x - Theme.s2 - (mark.visible ? 20 : 0); text: ln.second; color: ml.tall ? Theme.swaTextValue : Theme.swaTextSoft }
                MailText { visible: ml.tall; x: Theme.s4; y: 41; width: parent.width - x - Theme.s2 - (mark.visible ? 20 : 0); text: ln.modelData.snippet || "" }
                NyxIcon { id: mark; visible: !!ln.modelData.attach; anchors.right: parent.right; anchors.rightMargin: Theme.s2; y: 26; name: "clip"; size: 12; color: Theme.swaTextLabel }
                HoverHandler { id: lnHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: ml.picked(ln.modelData) }
            }
        }
    }
}
