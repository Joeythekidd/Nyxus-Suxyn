import QtQuick
import QtQuick.Layouts

// SetStone — the pick-a-device "stone" of the instrument family (v2,
// 2026-11-25; mockup .stone): an etched tile (cut 8 at TL/BR) with a 32 px
// icon plate, a name and a one-line mono sub. The chosen stone is lit (edge,
// wash, a 4 px square pip at the top right); `selectedTag` is prefixed to its
// sub ("DEFAULT · ..."). 64 tall, keyboard focus = a ring outside the cut.
//   SetStone { icon: "display"; title: "eDP-1"; sub: "Built-in · 165 Hz"; selected: true }
// `icon` is a NyxIcon name; `glyph` (a Font Awesome code point) still works
// for old callers when `icon` is empty.
Item {
    id: st
    property string icon: ""
    property string glyph: ""
    property string title: ""
    property string sub: ""
    property bool selected: false
    property string selectedTag: ""
    signal activated()

    Layout.fillWidth: true
    implicitWidth: 184
    implicitHeight: 64
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: st.title + " " + st.sub
    Accessible.checkable: true
    Accessible.checked: st.selected

    // the stone is a flat inset (decision #96); no shadow, it repeats
    FlatInset {
        anchors.fill: parent
        radius: Theme.r1
        shadow: false
        hot: hov.hovered
        checked: st.selected
        focused: st.activeFocus
    }
    Rectangle {
        visible: st.selected
        anchors.right: parent.right; anchors.top: parent.top
        anchors.rightMargin: Theme.s5; anchors.topMargin: Theme.s5
        width: Theme.px(4); height: Theme.px(4)
        color: FaceKit.instLit
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s5
        spacing: Theme.s5

        // the 32 px icon plate
        Item {
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            Layout.alignment: Qt.AlignVCenter
            FlatInset {
                anchors.fill: parent
                radius: Theme.r2
                shadow: false
                rule: false
                checked: st.selected
            }
            NyxIcon {
                visible: st.icon !== ""
                anchors.centerIn: parent
                name: st.icon; size: 16
                color: st.selected ? FaceKit.void_ : FaceKit.instMuted
            }
            Text {
                renderType: Theme.textCrisp
                visible: st.icon === "" && st.glyph !== ""
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: st.glyph
                font.family: Theme.fIcon
                font.pixelSize: Theme.tBody
                color: st.selected ? FaceKit.void_ : FaceKit.instMuted
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Theme.s2
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: st.title
                font.family: Theme.fUi
                font.pixelSize: Theme.instTBody
                font.weight: Font.Medium
                color: FaceKit.text
                renderType: Theme.textRender
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                text: (st.selected && st.selectedTag !== "" ? st.selectedTag + " · " : "") + st.sub
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                color: FaceKit.instDim
                renderType: Theme.textRender
                elide: Text.ElideRight
            }
        }
    }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: { st.forceActiveFocus(); st.activated(); } }
    Keys.onReturnPressed: st.activated()
    Keys.onSpacePressed: st.activated()
}
