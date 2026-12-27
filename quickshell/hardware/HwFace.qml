import ".."
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ONE SMALL FACT of the even row at a page's foot (T-0246): its name, its figure, one more word. It is System Monitor's
// own cell, and as every figure of this app it can be copied with the right button.
SmStatCell {
    id: face
    required property var win
    Layout.minimumWidth: 0
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: face.win.copyMenu(face.label, face.value + (face.sub.length ? " · " + face.sub : "")) }
}
