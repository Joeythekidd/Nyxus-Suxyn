import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes


Text {
    id: ct
    property bool alignRight: false
    property bool mono: false
    property bool dim: false
    color: ct.dim ? FaceKit.instMuted : Theme.text
    font.family: ct.mono ? Theme.fNum : Theme.fUi
    font.pixelSize: Theme.tCaption
    font.features: ({ "tnum": 1 })
    horizontalAlignment: ct.alignRight ? Text.AlignRight : Text.AlignLeft
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
    renderType: Theme.textCrisp
}
