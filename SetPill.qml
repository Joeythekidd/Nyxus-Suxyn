import QtQuick

// SetPill — the status pill of the instrument family (v2, 2026-11-25): 20
// tall, cut 4, with a SQUARE 4 px status pip (was a round 5 px dot).
//   text    caption            level  0 ok · 1 warn · 2 hot · -1 quiet
Item {
    id: pl
    property string text: ""
    property int level: 0
    readonly property color levelColor: level === 2 ? FaceKit.instHot
                                       : level === 1 ? FaceKit.instWarn
                                       : level < 0 ? FaceKit.instDim : Theme.ok
    implicitWidth: Theme.up4(row.implicitWidth + 2 * Theme.s4 + 4)
    implicitHeight: Theme.instPillH

    SetEtch {
        anchors.fill: parent
        cut: 4
        fill: FaceKit.a(pl.levelColor, 0.08)
        edge: FaceKit.a(pl.levelColor, 0.55)
        hi: "transparent"; lip: "transparent"
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s4
        Rectangle { width: Theme.px(4); height: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; color: pl.levelColor }
        Text {
            renderType: Theme.textCrisp
            text: pl.text
            anchors.verticalCenter: parent.verticalCenter
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTCap
            font.weight: Font.DemiBold
            color: pl.levelColor
        }
    }
}
