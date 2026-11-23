import QtQuick
import QtQuick.Layouts

// SetStone — pick-a-device "stone" (redesign 2026-11-22): glyph, name, a one
// line sub; the chosen one is lit and carries a DEFAULT tag.
Item {
    id: st
    property string glyph: ""
    property string title: ""
    property string sub: ""
    property bool selected: false
    property string selectedTag: qsTr("DEFAULT")
    signal activated()

    Layout.fillWidth: true
    implicitWidth: 170
    implicitHeight: 58

    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        border.width: 1
        border.color: st.selected ? FaceKit.l5 : FaceKit.a(FaceKit.seam, hov.hovered ? 0.95 : 0.6)
        gradient: Gradient {
            GradientStop { position: 0.0; color: st.selected ? FaceKit.a(FaceKit.l5, 0.24) : FaceKit.a(FaceKit.void_, 0.6) }
            GradientStop { position: 1.0; color: st.selected ? FaceKit.a(FaceKit.l5, 0.06) : FaceKit.a(FaceKit.void_, 0.6) }
        }
        Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }
    }
    RowLayout {
        anchors.fill: parent
        anchors.margins: Theme.s5
        spacing: Theme.s5
        Text {
            text: st.glyph
            font.family: Theme.fIcon
            font.pixelSize: 20
            font.weight: Font.Black
            color: st.selected ? FaceKit.l5 : FaceKit.muted
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Text {
                Layout.fillWidth: true
                text: st.title
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: Font.DemiBold
                color: st.selected ? FaceKit.text : FaceKit.muted
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: (st.selected && st.selectedTag !== "" ? st.selectedTag + " · " : "") + st.sub
                font.family: FaceKit.fNum
                font.pixelSize: Theme.tCaption
                color: st.selected ? FaceKit.l0 : FaceKit.dim
                elide: Text.ElideRight
            }
        }
    }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: st.activated() }
    activeFocusOnTab: true
    Keys.onReturnPressed: st.activated()
    Keys.onSpacePressed: st.activated()
}
