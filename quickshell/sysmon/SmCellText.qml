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
    color: ct.dim ? FaceKit.instMuted : Theme.swaText
    font.family: ct.mono ? Theme.swaNum : Theme.fUi
    font.pixelSize: Theme.tCaption
    font.features: ({ "tnum": 1 })
    horizontalAlignment: ct.alignRight ? Text.AlignRight : Text.AlignLeft
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
    renderType: Theme.textCrisp
    textFormat: Text.PlainText   // process, service, device and mount names come from outside
}
