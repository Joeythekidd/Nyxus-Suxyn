import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetButton {
    id: ib
    signal tapped()
    small: true
    ghost: !ib.primary
    onClicked: ib.tapped()
}
