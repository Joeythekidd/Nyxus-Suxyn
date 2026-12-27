import QtQuick

// WinBtn — ONE BUTTON OF THE WINDOW'S OWN SET, top right: help · minimise · maximise · close.
//
// The numbers are AppWindow's four: 32 x 32, the etched plate cut TL/BR Theme.instChamferSm, a 16 px line glyph that
// lifts from FaceKit.instMuted to FaceKit.text under the pointer, the shared FocusRing at Theme.r1 for the keyboard,
// the tip below and right-aligned. A window that is not an AppWindow (Settings) builds the same row from this part:
// a Row with `spacing: Theme.s3`, Theme.s3 from the window's edge, in the order help, minimise, maximise, close.
// tests/test_t0187_polish_layout.py holds this part and AppWindow in step.
//
//   kind        help | min | max | close
//   maximised   for `max`: one square = maximise, two offset squares = restore
//   label       the tip and the name a screen reader says;  kbd: the key-cap in the tip;  describe: the longer line
//   act()       tapped, or Space / Return / Enter with the keyboard on it
Item {
    id: btn

    property string kind: "close"
    property bool maximised: false
    property string label: ""
    property string kbd: ""
    property string describe: ""
    readonly property bool hovered: hov.hovered
    readonly property bool closes: btn.kind === "close"
    readonly property color ink: hov.hovered ? FaceKit.text : FaceKit.instMuted
    signal act()

    width: 32; height: 32
    implicitWidth: 32; implicitHeight: 32

    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        anchors.fill: parent
        cut: Theme.instChamferSm
        edge: !hov.hovered ? FaceKit.instLineSoft : btn.closes ? Theme.soften(Theme.swaDangerMi, 0.56) : FaceKit.instLine
        fill: btn.closes ? (hov.hovered ? Theme.soften(Theme.swaDangerMi, 0.18) : "transparent")
                         : tap.pressed ? FaceKit.instWashHot : hov.hovered ? FaceKit.instWash : "transparent"
    }
    NyxIcon {
        visible: btn.kind !== "max"
        anchors.centerIn: parent
        name: btn.kind === "help" ? "help" : btn.kind === "min" ? "minus" : "x"; size: 16
        color: btn.ink
    }
    // square = maximise; two offset squares = restore
    Item {
        visible: btn.kind === "max"
        anchors.centerIn: parent
        width: 12; height: 12
        Rectangle {
            visible: !btn.maximised
            anchors.fill: parent
            color: "transparent"
            border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(btn.ink) : btn.ink
        }
        Rectangle {
            visible: btn.maximised
            x: 3; y: 0; width: 9; height: 9
            color: "transparent"
            border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(btn.ink) : btn.ink
        }
        Rectangle {
            visible: btn.maximised
            x: 0; y: 3; width: 9; height: 9
            color: Theme.swaSurface
            border.width: 1; border.color: Theme.mxBleed ? "transparent" : btn.ink
        }
    }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    KitTip { mx: Theme.mx; hovered: hov.hovered || btn.activeFocus; text: btn.label; kbd: btn.kbd; alignEnd: true }
    TapHandler { id: tap; onTapped: btn.act() }
    FocusRing { anchors.fill: parent; radius: Theme.r1; active: btn.activeFocus }
    activeFocusOnTab: btn.visible
    Accessible.role: Accessible.Button
    Accessible.name: btn.label
    Accessible.description: btn.describe
    Accessible.focusable: true
    Accessible.onPressAction: btn.act()
    Keys.onPressed: function (ev) {
        if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { btn.act(); ev.accepted = true; }
    }
}
