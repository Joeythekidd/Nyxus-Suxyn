import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// a small check box row (sheets)
Item {
    id: ck
    property bool checked: false
    property string label: ""
    signal toggled()
    implicitHeight: 28
    implicitWidth: ckBox.width + Theme.s3 + ckText.implicitWidth
    SmoothRect { property color swaInk: ck.checked ? Theme.swaFill(Theme.swaAccFill, 0.85) : "transparent"; SwaPool {}
        id: ckBox
        anchors.verticalCenter: parent.verticalCenter
        width: 18; height: 18
        radius: Theme.r1
        color: Theme.mxBleed ? "transparent" : ck.checked ? Theme.soften(Theme.swaAccFill, 0.85) : "transparent"
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(ck.checked ? Theme.swaAccInk : Theme.swaSeamInk, 0.9)
        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; visible: ck.checked; name: "check"; size: 12; color: Theme.swaVoid }
    }
    Text {
        id: ckText
        anchors.left: ckBox.right
        anchors.leftMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: ck.label
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: ck.toggled() }
}
