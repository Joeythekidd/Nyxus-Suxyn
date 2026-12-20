import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland

// Inline chip = WidgetChip's face (Widgets.qml): panelMid + swellGround
// + GlassEdge body 0 / wash 0 + glacier[4] 1 px seam. No extra crown.
// Density is the swell, never GlassEdge.body (WIP-259).
SeptPane {
    id: gchip
    elevation: 1
    bloomAtRest: false
    radius: Theme.r2
    fill: Theme.mxBleed ? "transparent" : Theme.panelMid
    rim: Theme.mxBleed ? 0 : Theme.septE1Rim      // 12-11 black from the glass: no rim, the pool below is the chip
    crown: Theme.mxBleed ? 0 : 0.42
    property real edging: 0.70
    readonly property real seamA: gchip.focusLevel > 0.3 ? 0.85 : 0.45

    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SeptCutRect {
            radius: gchip.radius
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        } }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SeptGlassEdge {
            radiusTL: gchip.radius; radiusTR: gchip.radius
            radiusBR: gchip.radius; radiusBL: gchip.radius
            body: 0
            wash: 0
            edging: gchip.edging
        } }
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; z: -1; kind: "tile"; radius: gchip.radius; hover: gchip.focusLevel > 0.3; feather: Theme.mbRow; wear: false }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SeptCutRect {
            radius: gchip.radius
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.seamInk, gchip.seamA)
            Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
        } }
}
