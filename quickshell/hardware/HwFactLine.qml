import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// One fact of the summary: label, value, a chevron when it leads somewhere.
Item {
    required property var win
    id: fl
    property string label: ""
    property string value: ""
    property string go: ""
    property string cat: ""
    // T-0246: a line given more height than its words need keeps them in its middle
    readonly property real air: Math.max(2, Math.round((fl.height - flVal.implicitHeight) / 2))
    Layout.fillWidth: true
    implicitHeight: Math.max(22, flVal.implicitHeight + 4)
    HoverHandler { id: flHov; cursorShape: fl.go.length ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { id: rfTap1; onTapped: { if (fl.cat.length) win.showDevices(fl.cat); else if (fl.go.length) { win.query = ""; win.tab = fl.go; } } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(fl.label, fl.value) }
    RoseFace {
        plain: true; asRow: true; pressed: rfTap1.pressed; hot: flHov.hovered
        anchors.fill: parent
        anchors.leftMargin: -Theme.s2
        anchors.rightMargin: -Theme.s2
        radius: 4
        color: flHov.hovered ? FaceKit.instWash : "transparent"
    }
    Text {
        renderType: Theme.textCrisp
        id: flLab
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.topMargin: fl.air
        width: 92
        textFormat: Text.PlainText
        text: fl.label
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
    }
    Text {
        renderType: Theme.textCrisp
        id: flVal
        anchors.left: flLab.right
        anchors.leftMargin: Theme.s3
        anchors.right: flChev.left
        anchors.rightMargin: Theme.s2
        anchors.top: parent.top
        anchors.topMargin: fl.air
        text: win.n(fl.value)
        color: Theme.swaText
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
    GlyphIcon {
        id: flChev
        anchors.right: parent.right
        anchors.verticalCenter: flLab.verticalCenter
        size: 12
        name: "chev"
        color: FaceKit.instDim
        opacity: flHov.hovered && fl.go.length ? 1 : 0
    }
}
