import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// A health notice: a glyph tinted by level, the sentence, a chevron if it leads somewhere.
Item {
    required property var win
    id: nr
    property var nt: ({})
    Layout.fillWidth: true
    implicitHeight: Math.max(24, nrText.implicitHeight + 8)
    HoverHandler { id: nrHov; cursorShape: (nr.nt.go || "").length ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { id: rfTap1; onTapped: win.goNotice(nr.nt) }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Menu.openAtPointer([{ label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(nr.nt.text); } }], null, qsTr("Health"), 0, 0) }
    RoseFace {
        plain: true; asRow: true; pressed: rfTap1.pressed; hot: nrHov.hovered && (nr.nt.go || "").length > 0
        anchors.fill: parent
        anchors.leftMargin: -Theme.s2
        anchors.rightMargin: -Theme.s2
        radius: 4
        color: nrHov.hovered && (nr.nt.go || "").length ? FaceKit.instWash : "transparent"
    }
    GlyphIcon {
        id: nrIcon
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.topMargin: 5
        size: 14
        name: nr.nt.icon || "info"
        color: nr.nt.level === 2 ? Theme.swaDangerMi : (nr.nt.level === 1 ? win.heat : (nr.nt.level === 0 ? Theme.swaOkMi : FaceKit.instDim))
    }
    Text {
        renderType: Theme.textCrisp
        id: nrText
        anchors.left: nrIcon.right
        anchors.leftMargin: Theme.s3
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 4
        textFormat: Text.PlainText
        text: nr.nt.text || ""
        color: nr.nt.level >= 1 ? Theme.swaText : FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.Wrap
    }
}
