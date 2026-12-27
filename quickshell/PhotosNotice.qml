import QtQuick

// Photos' short message (copied, moved to Recently Deleted …), on the picture and over the library alike.
// With `canUndo` it carries an Undo button; hovering it keeps it up (the window's timer restarts).
Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.8); SwaPool {}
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
    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.8)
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
            // a long one (why some pictures were left alone) goes over two lines in a narrow window
            width: Math.min(label.implicitWidth, Math.max(120, (nt.parent ? nt.parent.width : 4000) - 2 * Theme.s6 - 2 * Theme.s5 - (nt.canUndo ? 32 + Theme.s4 : 0)))
            wrapMode: Text.WordWrap
            color: Theme.swaTextValue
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
