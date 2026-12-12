// Nyxus Suxyn — the LAYERED GLASS under a themed widget face (widgets-merge,
// 2026-11-22). The same pieces, with the same arguments, the classic chip
// draws in Widgets.qml: Pane material, swell ground, GlassEdge, MirrorEdge,
// seam outline. Nothing about the glass is tuned here; this only lets a themed
// face (whose own Pane is `bare`) sit on it. Also used by the face lab.
import QtQuick

Item {
    id: g
    property bool hovered: false
    property int zRole: 0
    property bool quiet: false

    SeptPane {
        anchors.fill: parent
        elevation: g.zRole
        fill: Theme.panelMid
        radius: Theme.r2
        focusLevel: g.hovered ? 0.45 : 0
    }
    SeptCutRect {
        anchors.fill: parent
        radius: Theme.r2
        gradTop:  Theme.swellGroundTop
        gradMid:  Theme.swellGroundMid
        gradFoot: Theme.swellGroundFoot
    }
    SeptGlassEdge {
        anchors.fill: parent
        radiusTL: Theme.r2; radiusTR: Theme.r2
        radiusBR: Theme.r2; radiusBL: Theme.r2
        body: 0
        wash: 0
        edging: g.quiet ? 0.70 : g.zRole === 0 ? 0.70 : 0.85
    }
    SeptMirrorEdge {
        radiusTL: Theme.r2; radiusTR: Theme.r2
        radiusBR: Theme.r2; radiusBL: Theme.r2
        depth: 10
        strength: g.quiet ? 0.34
                : g.zRole === 0 ? 0.34
                : g.zRole === 1 ? 0.46 : 0.58
    }
    SeptCutRect {
        anchors.fill: parent
        radius: Theme.r2
        color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(Theme.lookSeam,
                                  g.hovered ? 0.85
                                  : (Theme.lookMagma ? 0.62 : 0.45))
        Behavior on borderColor {
            ColorAnimation { duration: Theme.durQuick }
        }
    }
}
