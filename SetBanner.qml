import QtQuick
import QtQuick.Layouts

// SetBanner — inline warn / error banner (v2, 2026-11-25): min 40 tall, cut 8
// TL/BR, a tinted wash fading left to right, an icon and one line of text,
// optional action child on the right.
//   kind  "warn" (default) · "error"      icon  NyxIcon name (default "warn")
//   text  message
Item {
    id: bn
    property string kind: "warn"
    property string icon: "warn"
    property string text: ""
    default property alias action: act.data
    readonly property color tone: kind === "error" ? Theme.danger : FaceKit.instWarn

    implicitWidth: 360
    implicitHeight: Theme.up4(Math.max(40, row.implicitHeight + 2 * Theme.s4))

    SetEtch {
        anchors.fill: parent
        cut: 8
        edge: FaceKit.a(bn.tone, 0.50)
        hi: "transparent"; lip: "transparent"
        gradient: false
        fill: "transparent"
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: Theme.hair
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: FaceKit.a(bn.tone, 0.12) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
        spacing: Theme.s4
        NyxIcon { name: bn.icon; size: 16; color: bn.tone }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: bn.text
            wrapMode: Text.WordWrap
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            color: FaceKit.text
        }
        Row { id: act; spacing: Theme.s4 }
    }
}
