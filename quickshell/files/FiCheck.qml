pragma ComponentBehavior: Bound
import ".."
import QtQuick

// a small check box row (sheets)
// T-0218: on the black glass the box is there when it is off too (only a ticked one was drawn, so "Write" beside an empty
// place read as a word, not as a choice): a ring in the label's ink, white under the pointer, solid with the tick cut out
// when it is on, as the desktop's own lists have it. It is a stop for the keyboard: Space or Enter turns it.
Item {
    id: ck
    property bool checked: false
    property string label: ""
    signal toggled()
    implicitHeight: 28
    implicitWidth: ckBox.width + Theme.s3 + Math.ceil(ckText.implicitWidth)
    activeFocusOnTab: true
    Keys.onSpacePressed: ck.toggled()
    Keys.onReturnPressed: ck.toggled()
    Keys.onEnterPressed: ck.toggled()
    Accessible.role: Accessible.CheckBox
    Accessible.name: ck.label
    Accessible.focusable: true
    Accessible.checkable: true
    Accessible.checked: ck.checked
    Accessible.onToggleAction: ck.toggled()
    Accessible.onPressAction: ck.toggled()
    Item {
        id: ckBox
        anchors.verticalCenter: parent.verticalCenter
        width: 18; height: 18
        Rectangle {
            visible: Theme.mxBleed
            anchors.centerIn: parent
            width: 16; height: 16
            radius: Theme.rTick
            antialiasing: true
            color: ck.checked ? Theme.mbW : "transparent"
            border.width: 1
            border.color: ck.checked || ckHov.hovered ? Theme.mbW : Theme.mbT2
        }
        SmoothRect {
            visible: !Theme.mxBleed
            anchors.fill: parent
            radius: Theme.r1
            color: ck.checked ? Theme.soften(Theme.swaAccFill, 0.85) : "transparent"
            border.width: 1
            border.color: Theme.soften(ck.checked ? Theme.swaAccInk : Theme.swaSeamInk, 0.9)
        }
        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; visible: ck.checked; name: "check"; size: 12; color: Theme.swaVoid }
    }
    Text {
        id: ckText
        elide: Text.ElideMiddle
        maximumLineCount: 1
        anchors.left: ckBox.right
        anchors.leftMargin: Theme.s3
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: ck.label
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }
    FocusRing { anchors.fill: parent; radius: Theme.r1; active: ck.activeFocus }
    HoverHandler { id: ckHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: ck.toggled() }
}
