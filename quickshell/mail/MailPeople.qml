// MailPeople: who the open list's messages are from, the busiest first, each with a thin line as long as their share (T-0264).
pragma ComponentBehavior: Bound
import ".."
import "../MailLogic.js" as ML
import QtQuick

Item {
    id: mp
    property var rows: []
    readonly property var who: ML.senders(mp.rows)
    readonly property int most: mp.who.length ? mp.who[0].n : 1
    readonly property int rowH: 38
    readonly property int fit: Math.max(0, Math.floor((mp.height - 26) / mp.rowH))
    implicitHeight: 26 + 3 * mp.rowH
    AppCap { width: parent.width; ruled: true; label: qsTr("Who writes most") }
    Column {
        y: 26
        width: parent.width
        spacing: mp.who.length > mp.fit && mp.fit > 1 ? Math.min(Theme.s5, Math.floor((mp.height - y - mp.fit * mp.rowH) / (mp.fit - 1))) : 0
        Repeater {
            model: mp.who.slice(0, mp.fit)
            Item {
                id: pp
                required property var modelData
                width: mp.width; height: mp.rowH
                MailText { x: Theme.s4; y: Theme.s3; width: parent.width - x - pn.width - Theme.s4; text: pp.modelData.name; color: Theme.swaTextValue; font.pixelSize: Theme.tBody }
                MailText { id: pn; anchors.right: parent.right; anchors.rightMargin: Theme.s2; y: Theme.s3; text: String(pp.modelData.n); color: Theme.swaTextValue; elide: Text.ElideNone }
                Rectangle { x: Theme.s4; y: 30; width: parent.width - x - Theme.s2; height: 2; radius: 1; color: Theme.mbTrk }
                Rectangle { x: Theme.s4; y: 30; width: Math.max(4, Math.round((parent.width - x - Theme.s2) * pp.modelData.n / mp.most)); height: 2; radius: 1; color: Theme.wineGraph }
                Rectangle { x: Theme.s4 + Math.max(4, Math.round((parent.width - Theme.s4 - Theme.s2) * pp.modelData.n / mp.most)) - 3; y: 29; width: 4; height: 4; radius: 2; antialiasing: true; color: Theme.swaTextValue }
            }
        }
    }
}
