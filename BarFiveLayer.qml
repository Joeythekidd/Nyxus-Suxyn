// Nyxus Suxyn - BarFiveLayer: the bar body as the SAME five-layer glass the desktop widgets wear (round 2, 2026-12-06).
// Composition copied value for value from Clock.qml:297-395 / WidgetGlass.qml (the classic chip, zRole 1), stretched
// across the bar, cornerless (the bar is flush to the screen edges):
//   floor+paint  Pane          elevation 1, fill Theme.panelMid, crown/bloom at the Pane defaults
//   swell        CutRect       Theme.swellGroundTop/Mid/Foot  (alpha .84/.89/.93: the widgets' own floor)
//   edge         GlassEdge     body 0, wash 0, edging 0.85, glaze/bleed/topEdge at the widgets' defaults (1.0)
//   rim          MirrorEdge    depth 10, strength 0.46
//   seam         1 px          Theme.soften(Theme.lookSeam, 0.45)  (glacier seam; the edge bleed pools are the outer glow)
// front: false = Pane + swell (UNDER the living paint, which is drawn over them as it always was);
// front: true  = edge, rim, seam (OVER the paint: the front face of the glass).
// Used only when `bar_five_layer` = "on" (BarSeam.qml); then GlassBody's opaque plum body, veil and gloss stand down so
// these layers are what you see. "off" (default) = the bar exactly as it was; nothing here is loaded.
import QtQuick

Item {
    id: fl
    property bool front: false

    Pane {
        visible: !fl.front
        anchors.fill: parent
        elevation: 1
        fill: Theme.panelMid
        radius: Theme.r0
        CutRect {
            anchors.fill: parent
            radius: Theme.r0
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
    }

    GlassEdge {
        visible: fl.front
        anchors.fill: parent
        body: 0
        wash: 0
        edging: 0.85
    }
    MirrorEdge {
        visible: fl.front
        depth: 10
        strength: 0.46
    }
    CutRect {
        visible: fl.front
        anchors.fill: parent
        radius: Theme.r0
        color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(Theme.lookSeam, Theme.lookMagma ? 0.62 : 0.45)
    }
}
