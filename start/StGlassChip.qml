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
Pane {
    id: gchip
    elevation: 1
    bloomAtRest: false
    radius: Theme.r2
    fill: Theme.panelMid
    property real edging: 0.70
    readonly property real seamA: gchip.focusLevel > 0.3 ? 0.85 : 0.45

    CutRect {
        anchors.fill: parent
        radius: gchip.radius
        gradTop:  Theme.swellGroundTop
        gradMid:  Theme.swellGroundMid
        gradFoot: Theme.swellGroundFoot
    }
    GlassEdge {
        anchors.fill: parent
        radiusTL: gchip.radius; radiusTR: gchip.radius
        radiusBR: gchip.radius; radiusBL: gchip.radius
        body: 0
        wash: 0
        edging: Theme.edgeG(gchip.edging)
    }
    CutRect {
        anchors.fill: parent
        radius: gchip.radius
        color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(Theme.lookSeam, Theme.seamA(gchip.seamA))
        Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
    }
}
