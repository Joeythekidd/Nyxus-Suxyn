// RoseEmpty.qml - the ROSE empty state (decision #97, PORT.md 3.4): the 24 px chip drawn as a well (no arc, a textDim
// glyph) and one textDim line beside it. Never a bare sentence. Static.
import QtQuick

Item {
    id: e
    property string icon: "bell"
    property string text: ""
    property int pixelSize: Theme.tCaption      // the calendar's day line reads at body size
    property bool mx: false                     // THEME MASTER: the chip is the Mx kit's Raised black, the words soft white (t2)
    implicitWidth: 24 + Theme.s4 + Math.ceil(eT.implicitWidth)
    implicitHeight: 24
    width: parent ? parent.width : implicitWidth
    height: 24
    MxRaised { visible: e.mx; x: 1; y: 1; width: 22; height: 22; radius: 7 }
    Loader { active: !e.mx; visible: active; width: 24; height: 24
        sourceComponent: CutRectFine { radius: 6; gradTop: Theme.wellTop; gradMid: Qt.tint(Theme.wellTop, Theme.soften(Theme.wellFoot, 0.5)); gradFoot: Theme.wellFoot
            borderWidth: 1; borderColor: Theme.soften(Theme.roseLavender, 0.14) } }
    NyxIcon { x: e.mx ? 6 : 5; y: e.mx ? 6 : 5; size: e.mx ? 12 : 14; name: e.icon; color: e.mx ? Theme.mxT2 : Theme.swLabel }
    Text {
        id: eT
        x: 24 + Theme.s4; width: Math.min(Math.ceil(implicitWidth), e.width - x); height: 24
        textFormat: Text.PlainText
        text: e.text; elide: Text.ElideRight
        color: e.mx ? Theme.mxT2 : Theme.swLabel; font.family: Theme.fUi; font.pixelSize: e.pixelSize
        verticalAlignment: Text.AlignVCenter; renderType: Theme.textCrisp
    }
}
