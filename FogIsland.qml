// Nyxus Suxyn — one glass island for one control on the fog bar.   bar lane · 2026-11-28
//
// Owner direction: "NO tray capsule. Every icon (Start, each tray icon,
// clock) sits on its OWN small five-layer glass island, spaced apart, crisp,
// with the fog softened behind each one."
//
// The five layers are the house recipe (BarSeam § THE FIVE LAYERS, SetSlab,
// WidgetGlass), at the size of one control and in the same order:
//     1  the floor        Theme.elevated
//     2  the pane         Pane, fill Theme.panelMid
//     3  the swell        the swellGround ramp
//     4  the edge         GlassEdge, body 0
//     5  the seam         1 px of the look's seam colour
// One thing differs from a widget's glass and it is the brief: the floor is
// NOT opaque. A widget stands on the desktop and wants a ground of its own;
// an island stands IN fog, and the fog — quiet behind it, because the Swirl
// is told where the islands are (`calmSource`) — is the ground. `floor` is
// how much of the house floor is laid over it.
//
// Drawn by BarSeam, in the seam's own window, under the Top-layer bar that
// draws the control itself. It takes no input.
import QtQuick

Item {
    id: isle
    property int radius: Math.min(Theme.r2, Math.round(Math.min(width, height) * 0.32))
    property real floor: 0.16
    // 0…1: a control under the pointer or held open
    property real lit: 0

    CutRect {                                   // 1 · the floor
        anchors.fill: parent
        radius: isle.radius
        color: Theme.soften(Theme.elevated, isle.floor)
    }
    Pane {                                      // 2 · the pane
        anchors.fill: parent
        elevation: 1
        bloomAtRest: false
        fill: Theme.panelMid
        radius: isle.radius
        focusLevel: 0.45 * isle.lit
        opacity: 0.40
    }
    CutRect {                                   // 3 · the swell
        anchors.fill: parent
        radius: isle.radius
        opacity: 0.70
        gradTop:  Theme.swellGroundTop
        gradMid:  Theme.swellGroundMid
        gradFoot: Theme.swellGroundFoot
    }
    GlassEdge {                                 // 4 · the edge
        anchors.fill: parent
        radiusTL: isle.radius; radiusTR: isle.radius
        radiusBR: isle.radius; radiusBL: isle.radius
        body: 0
        wash: 0
        edging: Theme.edgeG(0.70 + 0.15 * isle.lit)
    }
    CutRect {                                   // 5 · the seam
        anchors.fill: parent
        radius: isle.radius
        color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(Theme.lookSeam, Theme.seamA((Theme.lookMagma ? 0.62 : 0.45) + 0.40 * isle.lit))
    }
}
