import QtQuick

// SetTooltip — the instrument-family tooltip (v2, 2026-11-25): 28 tall, cut 4,
// 12/16 body text, optional key-cap (`kbd`) and a 4 px pointer. Pure drawing:
// place it where you need it (above / below / right of its anchor).
//   text   body            kbd    optional shortcut shown as a key-cap
//   side   "above" (pointer down, default) · "below" · "right" (pointer left)
Item {
    id: tp
    property string text: ""
    property string kbd: ""
    property string side: "above"
    property bool alignEnd: false          // the tip is right-aligned with its control: the pointer goes with it
    implicitWidth: Theme.up4(row.implicitWidth + 2 * Theme.s5)
    implicitHeight: Theme.instTipH

    SetEtch {
        anchors.fill: parent
        cut: 4
        fill: FaceKit.a(Theme.rose ? Theme.roseInk : Theme.elevated, 0.94)
        edge: Theme.rose ? Theme.soften(Theme.seamInk, 0.85) : undefined
        edgeTop: FaceKit.instEdgeSide
        edgeBottom: FaceKit.instEdgeSide
    }
    // pointer: 8 x 4 triangle in the edge colour
    Canvas {
        id: ptr
        readonly property bool horiz: tp.side === "right"
        width: horiz ? 4 : 8; height: horiz ? 8 : 4
        x: horiz ? -4 : tp.alignEnd && Theme.rose ? tp.width - 20 : 12
        y: horiz ? 10 : tp.side === "below" ? -4 : tp.height
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var c = getContext("2d"); c.reset(); c.fillStyle = Theme.rose ? Theme.soften(Theme.seamInk, 0.85) : FaceKit.instEdgeSide;
            c.beginPath();
            if (horiz) { c.moveTo(width, 0); c.lineTo(width, height); c.lineTo(0, height / 2); }
            else if (tp.side === "below") { c.moveTo(width / 2, 0); c.lineTo(width, height); c.lineTo(0, height); }
            else { c.moveTo(0, 0); c.lineTo(width, 0); c.lineTo(width / 2, height); }
            c.closePath(); c.fill();
        }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: tp.text
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            font.weight: Font.Medium
            color: FaceKit.text
        }
        Item {
            visible: tp.kbd !== ""
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: kb.implicitWidth + 2 * Theme.s2
            implicitHeight: 20
            width: implicitWidth; height: implicitHeight
            Rectangle { anchors.fill: parent; radius: Theme.rose ? 4 : 0; color: "transparent"; border.width: Theme.hair
                border.color: Theme.soften(Theme.copper, 0.55) }     // copper weave: the key-cap hairline
            Text {
                renderType: Theme.textCrisp
                id: kb
                anchors.centerIn: parent
                text: tp.kbd
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.8
                color: FaceKit.instDim
            }
        }
    }
}
