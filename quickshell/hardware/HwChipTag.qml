import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// A small pill for a capability flag or a role badge. `on` tells present
// from absent; an absent feature is dimmed, never hidden, so the set of
// what this silicon can and cannot do is legible at a glance.
Item {
    property string text: ""
    property bool on: true
    property bool accent: false
    implicitHeight: 20
    implicitWidth: Theme.up4(ctLab.implicitWidth + 2 * Theme.s4)
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        anchors.fill: parent
        cut: 4
        fill: parent.on ? (parent.accent ? FaceKit.instWashHot : FaceKit.instWash) : "transparent"
        edge: parent.on ? FaceKit.instLine : FaceKit.instLineSoft
    }
    Text {
        renderType: Theme.textCrisp
        id: ctLab
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: parent.text
        color: parent.on ? Theme.swaText : FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: parent.on ? Theme.wStrong : Font.Normal
    }
}
