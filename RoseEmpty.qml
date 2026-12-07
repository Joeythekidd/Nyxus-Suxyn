// RoseEmpty.qml - the ROSE empty state (decision #97, PORT.md 3.4): the 24 px chip drawn as a well (no arc, a textDim
// glyph) and one textDim line beside it. Never a bare sentence. Static.
import QtQuick

Item {
    id: e
    property string icon: "bell"
    property string text: ""
    property int pixelSize: Theme.tCaption      // the calendar's day line reads at body size
    implicitWidth: 24 + Theme.s4 + Math.ceil(eT.implicitWidth)
    implicitHeight: 24
    width: parent ? parent.width : implicitWidth
    height: 24
    CutRectFine { width: 24; height: 24; radius: 6; gradTop: Theme.wellTop; gradMid: Qt.tint(Theme.wellTop, Theme.soften(Theme.wellFoot, 0.5)); gradFoot: Theme.wellFoot
        borderWidth: 1; borderColor: Theme.soften(Theme.roseLavender, 0.14) }
    NyxIcon { x: 5; y: 5; size: 14; name: e.icon; color: Theme.textLabel }
    Text {
        id: eT
        x: 24 + Theme.s4; width: Math.min(Math.ceil(implicitWidth), e.width - x); height: 24
        textFormat: Text.PlainText
        text: e.text; elide: Text.ElideRight
        color: Theme.textLabel; font.family: Theme.fUi; font.pixelSize: e.pixelSize
        verticalAlignment: Text.AlignVCenter; renderType: Theme.textCrisp
    }
}
