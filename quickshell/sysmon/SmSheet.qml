import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A modal sheet inside the window (affinity, alert rules).
Item {
    id: shx
    required property var win
    property bool shown: false
    property string title: ""
    property string body: ""
    property int sheetW: 460
    default property alias content: shBody.data
    property alias buttons: shBtns.data
    anchors.fill: parent
    visible: shx.shown
    z: 80
    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.swaVoid, 0.62)
        TapHandler { onTapped: shx.shown = false }
    }
    FocusScope {
        id: shFocus
        anchors.centerIn: parent
        width: shx.sheetW
        height: shCol.implicitHeight + 2 * Theme.s7
        focus: shx.shown
        Keys.onEscapePressed: function (ev) { shx.shown = false; ev.accepted = true; }
        SmoothRect { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
            anchors.fill: parent
            radius: Theme.r3
            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
            border.width: 1
            border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(win.accentFocus, 0.5)) : Theme.soften(win.accentFocus, 0.5)
        }
        TapHandler { }
        ColumnLayout {
            id: shCol
            x: Theme.s7; y: Theme.s7
            width: parent.width - 2 * Theme.s7
            spacing: Theme.s4
            Text {
                textFormat: Text.PlainText
                text: shx.title
                color: Theme.swaText
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tHead + 3
                font.weight: Theme.wTitle
                renderType: Theme.textCrisp
            }
            Text {
                Layout.fillWidth: true
                visible: shx.body.length > 0
                textFormat: Text.PlainText
                text: shx.body
                wrapMode: Text.WordWrap
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            ColumnLayout { id: shBody; Layout.fillWidth: true; spacing: Theme.s3 }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s3
                Item { Layout.fillWidth: true }
                RowLayout { id: shBtns; spacing: Theme.s3 }
            }
        }
    }
    onShownChanged: if (shx.shown) shFocus.forceActiveFocus()
}
