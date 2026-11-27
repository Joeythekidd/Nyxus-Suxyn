import QtQuick
import QtQuick.Layouts

// SetInstLook — Appearance's opening instrument: the LIVE look, drawn from the
// 7-stop layer ladder the shell itself paints with, plus the active look name.
SetInstrument {
    id: inst
    label: qsTr("Live preview")
    live: qsTr("changes as you choose")
    status: Theme.lookMagma ? qsTr("Magma") : qsTr("Glacier")

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s6
        // mini bar + card sample
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            Rectangle {
                anchors.fill: parent
                radius: 10
                color: FaceKit.void_
                border.width: 1
                border.color: FaceKit.a(FaceKit.seam, 0.7)
                clip: true
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: FaceKit.a(FaceKit.l3, 0.55) }
                    GradientStop { position: 0.6; color: FaceKit.a(FaceKit.l2, 0.35) }
                    GradientStop { position: 1.0; color: FaceKit.a(FaceKit.l1, 0.45) }
                }
                Rectangle {   // sample bar
                    x: 8; y: 8; width: parent.width - 16; height: 16; radius: 8
                    color: FaceKit.a(FaceKit.elev, 0.85)
                    border.width: 1; border.color: FaceKit.a(FaceKit.l4, 0.8)
                    Rectangle { x: 6; y: 5; width: 28; height: 6; radius: 3; color: FaceKit.l5 }
                }
                Rectangle {   // sample card
                    x: 8; y: 32; width: parent.width * 0.5; height: parent.height - 40; radius: 8
                    color: FaceKit.a(FaceKit.surface, 0.88)
                    border.width: 1; border.color: FaceKit.a(FaceKit.l4, 0.7)
                    Column {
                        x: 10; y: 10; spacing: 6
                        Rectangle { width: 54; height: 5; radius: 2; color: FaceKit.text }
                        Rectangle { width: 82; height: 4; radius: 2; color: FaceKit.dim }
                        SetPips { width: 82; frac: 0.62; pipH: 6 }
                    }
                }
            }
        }
        ColumnLayout {
            Layout.preferredWidth: 190
            spacing: Theme.s4
            Text {
                renderType: Theme.textCrisp
                text: qsTr("LAYER LADDER")
                font.family: FaceKit.fNum; font.pixelSize: Theme.tMicro; font.letterSpacing: 1.6; color: FaceKit.dim
            }
            Row {
                spacing: 3
                Repeater {
                    model: [FaceKit.l0, FaceKit.l1, FaceKit.l2, FaceKit.l3, FaceKit.l4, FaceKit.l5, FaceKit.l6]
                    delegate: Rectangle {
                        required property var modelData
                        width: 22; height: 30; radius: 5
                        color: modelData
                        border.width: 1; border.color: FaceKit.a(FaceKit.text, 0.15)
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                text: Theme.lookMagma ? qsTr("Ember, magma, gold") : qsTr("Ice, teal, blue")
                font.family: FaceKit.fNum; font.pixelSize: Theme.tCaption; color: FaceKit.muted
            }
        }
    }
}
