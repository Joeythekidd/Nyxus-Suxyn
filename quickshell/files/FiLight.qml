pragma ComponentBehavior: Bound
import ".."
import QtQuick

// The light a row, a tile or a place answers the pointer with (T-0082): one hairline along its foot, brightest under the
// pointer and gone a little way off, so the thing under the hand is unmistakable on the lit part of the glass too, where a
// deeper pool cannot be seen. White light only, no plate and no edge. Give it the hover and where the pointer is:
//     FiLight { on: hov.hovered; at: hov.point.position.x }
// Nothing is built until the first hover. Reduce motion: it stands still, in the middle.
Loader {
    id: lt
    property bool on: false
    property real at: 0
    property real inset: 0                  // how far in from both ends the edge is straight (the corner's radius)
    property bool _woke: false
    onOnChanged: if (lt.on) lt._woke = true
    active: lt._woke
    sourceComponent: Item {
        id: edge
        readonly property real reach: Math.max(0, edge.width - 2 * lt.inset)
        readonly property real beam: Math.min(edge.reach * 0.7, 280)     // a spot of light, never the whole edge: that would be a divider
        opacity: 0
        Component.onCompleted: edge.opacity = Qt.binding(function () { return lt.on ? 1 : 0; })
        Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
        Rectangle {
            width: edge.beam
            height: Theme.hair
            y: edge.height - height
            x: lt.inset + (Theme.stillMotion ? (edge.reach - edge.beam) / 2
                                             : Math.max(0, Math.min(edge.reach - edge.beam, lt.at - lt.inset - edge.beam / 2)))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.mbA(0) }
                GradientStop { position: 0.5; color: Theme.mbA(Theme.fieldRimHover) }
                GradientStop { position: 1; color: Theme.mbA(0) }
            }
        }
    }
}
