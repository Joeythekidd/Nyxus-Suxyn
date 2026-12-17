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

    SetEtch { mx: Theme.mx
        anchors.fill: parent
        anchors.margins: -(Theme.hair * 4)
        cut: 8 + Theme.hair * 4
        visible: st.activeFocus
        edge: FaceKit.instFocus
        edgeWidth: Theme.hair * 2
        fill: "transparent"
        hi: "transparent"; lip: "transparent"
    }
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): a stone is a tile pool, the chosen one the deepest (+ the white point
    // below); hover deepens + spreads; its icon plate is a small deep chip and the icon stays white.
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: st.selected ? "deep" : (Theme.glassRich ? "soft" : "tile"); plain: false; radius: 12; wear: false
        feather: st.selected ? [14, 6, 1] : Theme.mbRow; hover: hov.hovered && !st.selected; focused: st.activeFocus }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SetEtch { mx: Theme.mx
            cut: 8
            fill: st.selected ? FaceKit.instWashHot : (hov.hovered ? FaceKit.instWash : Qt.rgba(0, 0, 0, 0.20))
            edge: st.selected ? FaceKit.instLit : hov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
            hi: st.selected ? FaceKit.instHi : "transparent"
        } }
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
            MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "chip"; radius: width / 2; wear: false }
            Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: SetEtch { mx: Theme.mx
                    cut: Theme.instChamferSm
                    edge: st.selected ? FaceKit.instLit : FaceKit.instLineSoft
                    fill: st.selected ? FaceKit.instAcc : "transparent"
                    hi: "transparent"; lip: "transparent"
                } }
            NyxIcon {
                visible: st.icon !== ""
                anchors.centerIn: parent
                name: st.icon; size: 16
                color: Theme.mxBleed ? Theme.mbW : st.selected ? FaceKit.void_ : FaceKit.instMuted
            }
            Text {
                renderType: Theme.textCrisp
                visible: st.icon === "" && st.glyph !== ""
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: st.glyph
                font.family: Theme.fIcon
                font.pixelSize: Theme.tBody
                color: Theme.mxBleed ? Theme.mbW : st.selected ? FaceKit.void_ : FaceKit.instMuted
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
