// Nyxus Suxyn — a keycap / tag pill (TRK-4300): "Ctrl F" in the Settings
// search field, "Setting" / "Page" on a search result.
import QtQuick

FlatInset {
    id: pill
    property string text: ""
    property bool mono: true
    implicitWidth: label.implicitWidth + 12
    implicitHeight: 18
    radius: 4
    shadow: false     // flat material (decision #96): a keycap / tag pill sits inside a row
    rule: false
    Text {
        renderType: Theme.textCrisp
        id: label
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: pill.text
        font.family: pill.mono ? Theme.fNum : Theme.fUi
        font.pixelSize: Theme.tMicro
        color: Theme.textDim
    }
}
