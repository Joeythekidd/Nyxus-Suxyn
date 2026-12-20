import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Page header used by the deep pages: title, a live line, trailing controls.
RowLayout {
    id: ph
    property string title: ""
    property string line: ""
    default property alias trailing: phTail.data
    Layout.fillWidth: true
    spacing: Theme.s4
    ColumnLayout {
        spacing: 0
        Layout.fillWidth: true
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: ph.title
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            visible: ph.line.length > 0
            textFormat: Text.PlainText
            text: ph.line
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
    }
    RowLayout {
        id: phTail
        spacing: Theme.s3
    }
}
