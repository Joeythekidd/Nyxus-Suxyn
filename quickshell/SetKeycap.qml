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
    color: Theme.mxBleed ? Theme.mbK1 : Theme.rose ? Theme.roseBadgeInk : Theme.soften(Theme.textValue, 0.05)
    border.width: Theme.mxBleed ? Theme.hair : 1
    border.color: Theme.mxBleed ? Theme.soften(Theme.wineLine, Theme.boardLineA)          // T-0218: a key is told by the wine line
                : Theme.rose ? Theme.soften(Theme.roseLavender, 0.24) : Theme.soften(Theme.uiSeam, 0.4)
    Text {
        renderType: Theme.textCrisp
        id: label
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: pill.text
        font.family: pill.mono ? Theme.fNum : Theme.fUi
        font.pixelSize: Theme.tMicro
        color: Theme.mxBleed ? Theme.mbT2 : Theme.textLabel
    }
}
