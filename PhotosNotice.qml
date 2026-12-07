import QtQuick

// Photos' short message (copied, moved to Recently Deleted …), on the picture and over the library alike.
// With `canUndo` it carries an Undo button; hovering it keeps it up (the window's timer restarts).
Rectangle {
    id: nt
    property string text: ""
    property bool canUndo: false
    signal undo()
    signal held()

    visible: nt.text.length > 0
    z: 30
    width: row.implicitWidth + 2 * Theme.s5
    height: Math.max(label.implicitHeight + 2 * Theme.s3, nt.canUndo ? 44 : 0)
    radius: Theme.r1
    color: Theme.soften(Theme.void_, 0.8)
    HoverHandler { onHoveredChanged: if (hovered) nt.held() }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s4
        Text {
            id: label
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: nt.text
            color: Theme.textValue
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
        }
        PhotosBtn {
            visible: nt.canUndo
            anchors.verticalCenter: parent.verticalCenter
            size: 32
            icon: "undo"
            mark: qsTr("Undo")
            tip: qsTr("Put it back (Ctrl+Z)")
            onTapped: nt.undo()
        }
    }
}
