import QtQuick

// The floating glass capsule Photos puts over pictures and grids: the selection bar, the viewer's
// controls, the filmstrip, the progress card. A dark glass (interface colour: Theme tokens only) so it
// reads over any photograph, a hairline seam, a soft lift beneath, and a faint top sheen.
Item {
    id: gl
    default property alias content: inner.data
    property real radius: height >= 44 ? height / 2 : Theme.r3
    property real strength: 0.84

    // the lift: two soft rings of shadow under the capsule
    SmoothRect { anchors.fill: parent; anchors.margins: -3; anchors.topMargin: 1; radius: gl.radius + 3; color: Theme.soften(Theme.void_, 0.18) }
    SmoothRect { anchors.fill: parent; anchors.margins: -1; anchors.topMargin: 2; radius: gl.radius + 1; color: Theme.soften(Theme.void_, 0.30) }
    SmoothRect {
        anchors.fill: parent
        radius: gl.radius
        color: Theme.soften(Theme.void_, gl.strength)
        border.width: Theme.hair
        border.color: Theme.soften(Theme.lookSeam, 0.75)
    }
    // top sheen
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: 1
        height: Theme.px(Math.min(parent.height / 2, 22))
        radius: gl.radius
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.soften(Theme.text, 0.07) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Item { id: inner; anchors.fill: parent }
    // eat clicks so nothing under the capsule reacts
    MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: function (w) { w.accepted = true; } }
}
