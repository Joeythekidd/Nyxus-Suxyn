import QtQuick
import QtQuick.Layouts

// SetTab — one room tab of the Settings page strip (v2): 24 tall, cut 4 at
// TL/BR, caps label (fNum 600 10, +0.14 em). The current tab is lit with a
// 2-hair foot. Width rounds up to a multiple of 4.
//   SetTab { text: qsTr("Display"); current: true; onTapped: ... }
Item {
    id: tab
    property string text: ""
    property bool current: false
    signal tapped()

    implicitHeight: 24
    implicitWidth: Math.ceil((lab.implicitWidth + 2 * Theme.s5) / 4) * 4
    width: implicitWidth
    height: 24
    activeFocusOnTab: true
    Accessible.role: Accessible.PageTab
    Accessible.name: tab.text

    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): the current tab is the deepest pool, hover deepens one; no etched edge
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: tab.current ? "deep" : "none"; radius: 10; wear: false
        feather: tab.current ? Theme.mbRow : Theme.mbHover; hover: hh.hovered && !tab.current; focused: tab.activeFocus }
    MbMark { visible: Theme.mxBleed; on: tab.current && Theme.chosenBar; under: true }     // a tab had no point: the bar only
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SetEtch { mx: Theme.mx
            cut: Theme.instChamferSm
            edge: tab.current ? FaceKit.instLit : hh.hovered ? FaceKit.instLine : FaceKit.instLineSoft
            fill: tab.current ? FaceKit.instWashHot : "transparent"
        } }
    Rectangle {
        visible: tab.current && !Theme.rose && !Theme.mxBleed
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.s2; anchors.rightMargin: Theme.s2
        height: Theme.hair * 2
        color: FaceKit.instLit
    }
    Text {
        id: lab
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: tab.text.toUpperCase()
        color: tab.current ? FaceKit.text : hh.hovered ? FaceKit.text : FaceKit.instDim
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.14 * Theme.instTLabel
        renderType: Theme.textRender
    }
    Keys.onReturnPressed: tab.tapped()
    Keys.onSpacePressed: tab.tapped()
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: tab.tapped() }
}
