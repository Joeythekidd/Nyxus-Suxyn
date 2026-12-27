import QtQuick
import QtQuick.Layouts

// One adjustment of the Photos editor: its name (lit when it is in use; a double-click puts it back to 0)
// and a -100..100 slider (0..100 when `from` is 0) bound to ed[k].
RowLayout {
    id: row
    required property var ed
    required property string k
    required property string label
    property real from: -100
    readonly property real cur: row.ed[row.k]

    Layout.fillWidth: true
    spacing: Theme.s3
    Text {
        Layout.preferredWidth: Math.round(84 * Math.max(1, Theme.typeScale))       // (the longest name fits, at large text too)
        textFormat: Text.PlainText
        text: row.label
        elide: Text.ElideRight
        color: row.cur !== 0 ? Theme.swaTextValue : Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        font.weight: row.cur !== 0 ? Font.DemiBold : Font.Normal
        renderType: Theme.textCrisp
        TapHandler { onDoubleTapped: row.ed[row.k] = 0 }
    }
    SetSlider {
        Layout.fillWidth: true
        from: row.from; to: 100; snap: 1
        value: row.cur * 100
        onMoved: function (v) { row.ed[row.k] = v / 100; }
    }
}
