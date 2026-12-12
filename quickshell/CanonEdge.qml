// CanonEdge — THE canonical edge: the live widgets' `classic` face (Widgets.qml 733-888), in one place.
// Drop it over a surface's fill (anchors.fill the surface) and set `radius`; every number comes from the
// Theme.edge* tokens, so surfaces stop inventing their own (glaze 0.42 / bleed 0.55 read dull).
// Paint under it: Theme.panelMid at Theme.edgePaintMid. Seam is a SmoothRect rule (one device pixel AA).
import QtQuick

Item {
    id: ce
    property int radius: Theme.r2
    property bool hovered: false
    property bool quiet: false
    // Optional per-corner override (e.g. a flyout square on one side).
    property int radiusTL: radius
    property int radiusTR: radius
    property int radiusBR: radius
    property int radiusBL: radius

    SeptGlassEdge {
        anchors.fill: parent
        radiusTL: ce.radiusTL; radiusTR: ce.radiusTR
        radiusBR: ce.radiusBR; radiusBL: ce.radiusBL
        glaze: Theme.edgeGlaze
        bleed: Theme.edgeBleed
        edging: ce.quiet ? 0.70 : Theme.edgeEdging
        body: 0
        wash: 0
    }
    SeptMirrorEdge {
        radiusTL: ce.radiusTL; radiusTR: ce.radiusTR
        radiusBR: ce.radiusBR; radiusBL: ce.radiusBL
        depth: Theme.edgeMirrorDepth
        strength: ce.quiet ? Theme.edgePaintMid : Theme.edgeMirrorStrength
    }
    SmoothRect {
        anchors.fill: parent
        topLeftRadius: ce.radiusTL; topRightRadius: ce.radiusTR
        bottomRightRadius: ce.radiusBR; bottomLeftRadius: ce.radiusBL
        color: "transparent"
        border.width: Theme.lookOutlineW
        border.color: ce.hovered ? Theme.soften(Theme.lookSeam, Theme.edgeSeamHoverA) : Theme.edgeSeam
        Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
    }
}
