// Nyxus Suxyn - BarFiveLayer: the real five-layer stack ADDED to the bar (preview, 2026-12-06, owner 2 AM:
// "my bottom bar isn't real 5 layers like the rest of my stuff... I just want to see what the real 5 layers
// would look like on the bottom bar", "as long as the bar doesn't lose how I built it").
//
// ADDITIVE ONLY. Nothing of the bar is removed or replaced: GlassBody (his body + gloss), the Swirl paint, the tiles,
// Bar.qml's GlassEdge all stay exactly as built. This adds the layers the bar was missing, from the same components
// and tokens the flyout / Start (StartSlab) use, no material value copied:
//   front: false  (UNDER his body)  0 floor  Theme.elevated, thinning to nothing at the top
//                                   1 paint  Pane fill Theme.panelMid
//                                   2 swell  Theme.swellGroundTop/Mid/Foot
//   front: true   (OVER the paint) 3 edge   GlassEdge, the widgets' glaze/edging/bleed dials (topEdge 0)
//                                  4 seam   1 px Theme.edgeSeam hairline (+ GlassEdge bleed pools = outer glow)
// Switch: setting `bar_five_layer` = "on" (default "off" = the bar as it was). Undo = set it back to "off".
import QtQuick

Item {
    id: fl
    property bool front: false
    property int dissolvePx: Math.round(fl.height * 0.45)

    Item {
        visible: !fl.front
        anchors.fill: parent
        layer.enabled: visible && fl.dissolvePx > 0
        layer.effect: EdgeDissolve { fadePx: fl.dissolvePx }
        CutRect {
            anchors.fill: parent
            radius: Theme.r0
            gradTop:  Theme.soften(Theme.elevated, 0.0)
            gradMid:  Theme.soften(Theme.elevated, Theme.floorAlpha * 0.5)
            gradFoot: Theme.soften(Theme.elevated, 1.0)
        }
        Pane {
            anchors.fill: parent
            elevation: 0
            fill: Theme.panelMid
            radius: Theme.r0
            crown: 0
            CutRect {
                anchors.fill: parent
                radius: Theme.r0
                gradTop:  Theme.swellGroundTop
                gradMid:  Theme.swellGroundMid
                gradFoot: Theme.swellGroundFoot
            }
        }
    }

    GlassEdge {
        visible: fl.front
        anchors.fill: parent
        body: 0
        wash: 0
        topEdge: 0
        glaze: Theme.edgeGlaze
        edging: Theme.edgeEdging
        bleed: Theme.edgeBleed
    }
    CutRect {
        visible: fl.front
        anchors.fill: parent
        radius: Theme.r0
        color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.edgeSeam
    }
}
