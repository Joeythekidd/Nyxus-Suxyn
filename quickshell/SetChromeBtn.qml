import QtQuick
import QtQuick.Layouts

// SetChromeBtn — a 32 x 32 icon button of the Settings window chrome (v2):
// an etched plate cut 4 at TL/BR, a NyxIcon 16 and, optionally, a 4 px lit
// pip (bell with something waiting). Same shape as the AppWindow header
// buttons. `danger` washes it in the danger colour on hover (close).
//   SetChromeBtn { icon: "x"; danger: true; onTapped: ... }
Item {
    id: cb
    property string icon: "gear"
    property bool danger: false
    property bool active: false
    property bool pip: false
    property string tip: ""
    property string keys: ""
    property bool alignEnd: false
    signal tapped()

    Layout.preferredWidth: 32
    Layout.preferredHeight: 32
    implicitWidth: 32
    implicitHeight: 32
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: cb.tip !== "" ? cb.tip : cb.icon

    SetEtch { mx: Theme.mx
        anchors.fill: parent
        cut: Theme.instChamferSm
        edge: cb.danger && hh.hovered ? Theme.soften(Theme.dangerMi, 0.56)
              : cb.active || hh.hovered ? FaceKit.instLine : FaceKit.instLineSoft
        fill: cb.danger && hh.hovered ? Theme.soften(Theme.dangerMi, 0.18)
              : tp.pressed || cb.active ? FaceKit.instWashHot
              : hh.hovered ? FaceKit.instWash : "transparent"
    }
    NyxIcon {
        anchors.centerIn: parent
        name: cb.icon; size: 16
        color: hh.hovered || cb.active ? FaceKit.text : FaceKit.instMuted
    }
    Rectangle {
        visible: cb.pip
        anchors.right: parent.right; anchors.top: parent.top
        anchors.rightMargin: Theme.s2; anchors.topMargin: Theme.s2
        width: 4; height: 4
        color: FaceKit.instLit
    }
    KitTip { mx: Theme.mx; hovered: hh.hovered; text: cb.tip; kbd: cb.keys; alignEnd: cb.alignEnd }
    Keys.onReturnPressed: cb.tapped()
    Keys.onSpacePressed: cb.tapped()
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tp; onTapped: cb.tapped() }
}
