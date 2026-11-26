import QtQuick
import QtQuick.Layouts

// AppNav — one entry of an app sidebar (v2, 2026-11-25): NyxIcon 16, label,
// optional mono count. The current entry is an etched plate (cut TL/BR 4)
// with a lit icon; hover washes. 40 tall.
//   AppNav { icon: "home"; label: qsTr("Home"); count: "48"; current: true; onTapped: ... }
// A section cap is `AppNav { cap: qsTr("Places") }` (no icon, no tap).
Item {
    id: n
    property string icon: ""
    property string label: ""
    property string count: ""
    property bool current: false
    property string cap: ""
    property bool focusRing: false       // keyboard focus on the rail: a 2-hair ring outside the plate
    signal tapped()

    Layout.fillWidth: true
    implicitWidth: 200
    implicitHeight: cap.length > 0 ? 32 : 40

    Text {
        visible: n.cap.length > 0
        anchors.left: parent.left; anchors.leftMargin: Theme.s5
        anchors.right: parent.right
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
        text: n.cap.toUpperCase()
        color: FaceKit.instDim
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.16 * Theme.instTLabel
        renderType: Theme.textRender
        elide: Text.ElideRight
    }
    Item {
        visible: n.cap.length === 0
        anchors.fill: parent
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamferSm
            visible: n.current || hh.hovered
            edge: n.current ? FaceKit.instLine : FaceKit.instLineSoft
            fill: n.current ? FaceKit.instWashHot : FaceKit.instWash
        }
        // the current entry's lit tick on the left edge (mockup .rm[aria-current]::before)
        Rectangle {
            visible: n.current
            x: 0; y: Theme.px(12)
            width: Theme.hair * 2; height: 16
            color: FaceKit.instLit
        }
        SetEtch {
            anchors.fill: parent
            anchors.margins: -(Theme.hair * 2)
            cut: Theme.instChamferSm
            visible: n.focusRing
            edge: FaceKit.instFocus
            edgeWidth: Theme.hair * 2
            fill: "transparent"
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s5
            spacing: Theme.s5
            NyxIcon {
                name: n.icon; size: 16
                color: n.current ? FaceKit.instLit : FaceKit.instMuted
            }
            Text {
                Layout.fillWidth: true
                text: n.label
                color: n.current ? FaceKit.text : FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.instTBody
                font.weight: n.current ? Font.DemiBold : Font.Normal
                font.hintingPreference: Theme.textHint
                renderType: Theme.textRender
                elide: Text.ElideRight
            }
            Text {
                visible: n.count.length > 0
                text: n.count
                color: FaceKit.instDim
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                renderType: Theme.textRender
            }
        }
        HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: n.tapped() }
    }
}
