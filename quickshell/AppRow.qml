import QtQuick
import QtQuick.Layouts

// AppRow — one row of an AppPlate (v2, 2026-11-25): a 32 icon tile (cut 4,
// NyxIcon 16), title (14/20), subtitle (12/16 dim), a mono value, and a
// trailing slot (buttons, switches). Hover washes the row; `selected` lights
// the tile. A 1-hair soft separator sits on the foot unless `last`.
//   AppRow { icon: "note"; title: "a.txt"; sub: "89 KB"; value: "HTML"; onTapped: ... }
Item {
    id: r
    property string icon: ""
    property string title: ""
    property string sub: ""
    property string value: ""
    property bool selected: false
    property bool last: false
    property bool tappable: true
    property bool elideMiddle: false
    default property alias trailing: tr.data
    readonly property bool hovered: hh.hovered
    signal tapped()
    signal doubleTapped()
    // Redesign build phase (INTERACTION_GAPS §3): the same tap, with the modifier keys held, so a
    // list can do Ctrl-click and Shift-click; and a right-click, so a list can open its menu.
    // `tapped()` still fires for every caller that does not care.
    signal tappedWith(int modifiers)
    signal contextRequested()

    Layout.fillWidth: true
    implicitWidth: 320
    implicitHeight: sub.length > 0 ? Theme.instRowH - 8 : Theme.up4(Theme.instRowHMono + 8)

    Rectangle {
        anchors.fill: parent
        color: r.selected ? FaceKit.instWashHot : hh.hovered && r.tappable ? FaceKit.instWash : "transparent"
    }
    Rectangle {
        visible: !r.last
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: Theme.hair
        color: FaceKit.instLineSoft
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s4
        spacing: Theme.s3
        Item {
            visible: r.icon.length > 0
            Layout.preferredWidth: 32; Layout.preferredHeight: 32
            Layout.alignment: Qt.AlignVCenter
            SetEtch {
                anchors.fill: parent
                cut: Theme.instChamferSm
                edge: r.selected ? FaceKit.instLine : FaceKit.instLineSoft
                fill: r.selected ? FaceKit.instWashHot : FaceKit.instWash
            }
            NyxIcon {
                anchors.centerIn: parent
                name: r.icon; size: 16
                color: r.selected ? FaceKit.instLit : FaceKit.instMuted
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            Text {
                Layout.fillWidth: true
                text: r.title
                color: FaceKit.text
                font.family: Theme.fUi
                font.pixelSize: Theme.instTBody
                font.weight: Font.Medium
                font.hintingPreference: Theme.textHint
                renderType: Theme.textRender
                elide: r.elideMiddle ? Text.ElideMiddle : Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                visible: r.sub.length > 0
                Layout.fillWidth: true
                text: r.sub
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.instTCap
                font.hintingPreference: Theme.textHint
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
        Text {
            visible: r.value.length > 0
            Layout.alignment: Qt.AlignVCenter
            text: r.value
            color: FaceKit.instDim
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTCap
            font.weight: Font.Medium
            renderType: Theme.textRender
        }
        RowLayout {
            id: tr
            Layout.alignment: Qt.AlignVCenter
            spacing: Theme.s2
        }
    }
    HoverHandler { id: hh; cursorShape: r.tappable ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { enabled: r.tappable
        onTapped: { r.tappedWith(point.modifiers); r.tapped(); }
        onDoubleTapped: r.doubleTapped() }
    TapHandler { enabled: r.tappable; acceptedButtons: Qt.RightButton; onTapped: r.contextRequested() }
}
