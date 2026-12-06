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
    SmoothRect {
        id: ckBox
        anchors.verticalCenter: parent.verticalCenter
        width: 18; height: 18
        radius: Theme.r1
        color: ck.checked ? Theme.soften(Theme.accent, 0.85) : "transparent"
        border.width: 1
        border.color: Theme.soften(ck.checked ? Theme.accent : Theme.lookSeam, 0.9)
        SetGlyph { anchors.centerIn: parent; visible: ck.checked; name: "check"; size: 12; color: Theme.void_ }
    }
    Text {
        textFormat: Text.PlainText
        id: ckText
        anchors.left: ckBox.right
        anchors.leftMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        text: ck.label
        color: Theme.textMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: ck.toggled() }
}
