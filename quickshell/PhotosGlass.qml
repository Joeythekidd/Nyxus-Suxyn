import QtQuick

// The floating glass capsule Photos puts over pictures and grids: the selection bar, the viewer's
// controls, the filmstrip, the progress card. A dark glass (interface colour: Theme tokens only) so it
// reads over any photograph, a hairline seam, a soft lift beneath, and a faint top sheen (not on the black glass, which is
// matte). `bare` leaves the glass itself out: the content stands open on the window (T-0218, the list beside the map).
Item {
    id: gl
    default property alias content: inner.data
    property real radius: height >= 44 ? height / 2 : Theme.r3
    property real strength: 0.84
    property bool bare: false

    // the lift: two soft rings of shadow under the capsule
    SmoothRect { visible: !gl.bare; property color swaInk: Theme.swaFill(Theme.swaVoid, 0.18); SwaPool {} anchors.fill: parent; anchors.margins: -3; anchors.topMargin: 1; radius: gl.radius + 3; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.18) }
    SmoothRect { visible: !gl.bare; property color swaInk: Theme.swaFill(Theme.swaVoid, 0.30); SwaPool {} anchors.fill: parent; anchors.margins: -1; anchors.topMargin: 2; radius: gl.radius + 1; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.30) }
    SmoothRect { visible: !gl.bare; property color swaInk: Theme.swaFill(Theme.swaVoid, gl.strength); SwaPool {}
        anchors.fill: parent
        radius: gl.radius
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, gl.strength)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.75)
    }
    // top sheen
    Rectangle {
        visible: !Theme.mxBleed
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: 1
        height: Math.min(parent.height / 2, 22)
        radius: gl.radius
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.soften(Theme.swaWashInk, 0.07) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Item { id: inner; anchors.fill: parent }
    // eat clicks so nothing under the capsule reacts
    MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: function (w) { w.accepted = true; } }
}
