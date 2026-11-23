pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// SetInstrument — the ONE live instrument every Settings page opens with
// (redesign 2026-11-22). A layered slab (the system's translucent material, on
// SetSlab), the widget-theme corner brackets, a mono caps header with a status
// pill, and a content slot. Children land in the content column.
Item {
    id: inst
    property string label: ""
    property string status: ""
    property int level: 0              // 0 ok (green) · 1 warn · 2 hot · -1 quiet (dim)
    property string live: ""           // small right-hand caption (no pill)
    default property alias content: body.data

    Layout.fillWidth: true
    implicitWidth: 480
    implicitHeight: col.implicitHeight + 2 * Theme.s7

    readonly property color levelColor: inst.level === 2 ? FaceKit.hot
                                       : inst.level === 1 ? FaceKit.warn
                                       : inst.level < 0 ? FaceKit.dim : Theme.ok

    SetSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; lifted: true }

    // accent wash in the top-left, like the mockup's .inst
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Theme.r2
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: FaceKit.a(FaceKit.l5, 0.07) }
            GradientStop { position: 0.7; color: "transparent" }
        }
    }

    // corner brackets (TL + BR)
    Item {
        anchors.fill: parent
        Rectangle { x: 0; y: 0; width: 16; height: 2; color: FaceKit.l5 }
        Rectangle { x: 0; y: 0; width: 2; height: 16; color: FaceKit.l5 }
        Rectangle { x: parent.width - 16; y: parent.height - 2; width: 16; height: 2; color: FaceKit.l5 }
        Rectangle { x: parent.width - 2; y: parent.height - 16; width: 2; height: 16; color: FaceKit.l5 }
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: Theme.s7
        spacing: Theme.s6

        RowLayout {
            Layout.fillWidth: true
            visible: inst.label !== ""
            spacing: Theme.s4
            Text {
                text: inst.label.toUpperCase()
                font.family: FaceKit.fNum
                font.pixelSize: Theme.tCaption
                font.weight: Font.DemiBold
                font.letterSpacing: 2
                color: FaceKit.dim
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: inst.live !== ""
                text: inst.live
                font.family: FaceKit.fNum
                font.pixelSize: Theme.tCaption
                color: FaceKit.muted
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }
            Rectangle {
                visible: inst.status !== ""
                implicitWidth: pillRow.implicitWidth + 16
                implicitHeight: 22
                radius: 11
                color: FaceKit.a(inst.levelColor, 0.08)
                border.width: 1
                border.color: FaceKit.a(inst.levelColor, 0.55)
                Row {
                    id: pillRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle {
                        width: 6; height: 6; radius: 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: inst.levelColor
                    }
                    Text {
                        text: inst.status
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.tCaption
                        font.weight: Font.DemiBold
                        color: inst.levelColor
                    }
                }
            }
        }

        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: Theme.s5
        }
    }
}
