// Nyxus Suxyn — a keycap / tag pill (TRK-4300): "Ctrl F" in the Settings
// search field, "Setting" / "Page" on a search result.
import QtQuick

Rectangle {
    id: pill
    property string text: ""
    property bool mono: true
    implicitWidth: label.implicitWidth + 12
    implicitHeight: 18
    radius: 4
    color: Theme.rose ? Theme.roseBadgeInk : Theme.soften(Theme.textValue, 0.05)
    border.width: 1
    border.color: Theme.rose ? Theme.soften(Theme.roseLavender, 0.24) : Theme.soften(Theme.lookSeam, 0.4)
    Text {
        renderType: Theme.textCrisp
        id: label
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: pill.text
        font.family: pill.mono ? Theme.fNum : Theme.fUi
        font.pixelSize: Theme.tMicro
        color: Theme.textLabel
    }
}
