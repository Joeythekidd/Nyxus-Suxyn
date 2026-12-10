pragma ComponentBehavior: Bound
// MatteWell.qml - the RECESSED material (Phase A, Joseph brief 3; visual reference: the "Midnight Ink" page, .well / .field).
// matteWell fill + a fine monochrome grain (Theme.matteGrainA, 2 to 3 %) + an inner shadow from the TOP (matteShadowInner)
// + a matteHairline edge. No outline, no glow. A well never moves. Grain and shadow are clipped to the rounded shape.
// `focused` = the thin ice ring (keyboard / typing focus only; the caller decides). `ringed` = a quiet ice-dim edge (an active pane).
// Put content inside (default slot) or put the well behind with anchors.fill. Use for content areas, inputs, grouped lists.
import QtQuick
import QtQuick.Effects

Item {
    id: w
    property real radius: Theme.rPlate
    property bool focused: false
    property bool ringed: false
    property bool grain: true
    // polish-1207 P1: a CONTROL-sized well (a switch track, a check box, a radio, a field, a seg track) wears the
    // mock's heavier `--hairStrong` edge; the big wells that hold data keep `--hair`. Default stays the big-well line
    // so every existing caller is unchanged.
    property bool strong: false
    default property alias content: inner.data

    // 12-09 (Joseph: "rich, in depth, like inside the dials"): the well is a LENS now, the same recipe as the Vitals
    // dial centres he picked - deep at the top, lifting toward the floor, lit from below by a warm champagne pool,
    // a shade tucked under the top edge and one pearl catch-light along the bottom lip. `lit: false` = the old flat fill.
    property bool lit: true
    property bool glass: Theme.glassWells          // 12-10: clear glass instead of the opaque matte fill
    Rectangle {                                    // the fill: velvet depth, top to floor (glass: see-through, light to deep)
        anchors.fill: parent
        radius: w.radius
        color: w.glass ? "transparent" : Theme.matteWell
        antialiasing: true
        gradient: w.glass ? glassFill : (w.lit ? lensFill : null)
        Gradient {
            id: glassFill
            GradientStop { position: 0.0; color: Theme.glassWellTop }
            GradientStop { position: 0.5; color: Theme.glassWellMid }
            GradientStop { position: 1.0; color: Theme.glassWellFoot }
        }
        Gradient {
            id: lensFill
            GradientStop { position: 0.0; color: Theme.matteWellDeep }
            GradientStop { position: 0.55; color: Theme.matteWell }
            GradientStop { position: 1.0; color: Qt.tint(Theme.matteWell, Qt.rgba(Theme.accentIce.r, Theme.accentIce.g, Theme.accentIce.b, 0.045)) }
        }
    }
    Item {                                         // grain + inner top shadow, clipped to the rounded shape
        id: tex
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: mask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
        Image {
            visible: w.grain && !w.glass
            anchors.fill: parent
            source: Qt.resolvedUrl("textures/matte-grain.png")
            fillMode: Image.Tile; smooth: false; cache: true
            opacity: Theme.matteGrainA
        }
        Rectangle {                                // glass: the glaze, a soft sheen over the upper half of the dome
            visible: w.glass
            x: 0; y: 0; width: parent.width; height: parent.height * 0.48
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.glassWellGlaze }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
            }
        }
        Rectangle {                                // glass: the lit top edge, brightest at the centre
            visible: w.glass && w.width > 2 * w.radius
            x: w.radius * 0.6; y: 1; width: Math.max(0, parent.width - 1.2 * w.radius); height: 1
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 0.5; color: Theme.glassWellEdgeLit }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) } }
        }
        Rectangle {                                // glass: the dark lip along the foot = the glass's thickness
            visible: w.glass && w.height >= 14
            x: 0; y: parent.height - 2; width: parent.width; height: 2
            color: Theme.glassWellLip
        }
        Rectangle {                                // the warm pool: lit from below, fading up through the lower half
            visible: w.lit && !w.glass
            x: 0; y: parent.height * 0.42; width: parent.width; height: parent.height * 0.58
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(Theme.accentIce.r, Theme.accentIce.g, Theme.accentIce.b, 0) }
                GradientStop { position: 1.0; color: Qt.rgba(Theme.accentIce.r, Theme.accentIce.g, Theme.accentIce.b, 0.075) }
            }
        }
        Rectangle {                                // the catch-light on the bottom lip, brightest at the centre
            visible: w.lit && w.height >= 14
            x: w.radius; y: parent.height - 1; width: Math.max(0, parent.width - 2 * w.radius); height: 1
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(Theme.roseBlush.r, Theme.roseBlush.g, Theme.roseBlush.b, 0) }
                GradientStop { position: 0.5; color: Qt.rgba(Theme.roseBlush.r, Theme.roseBlush.g, Theme.roseBlush.b, 0.16) }
                GradientStop { position: 1.0; color: Qt.rgba(Theme.roseBlush.r, Theme.roseBlush.g, Theme.roseBlush.b, 0) } }
        }
        Rectangle {                                // inset 0 2px 5px: a short fall from the top edge (deeper when lit)
            visible: !w.glass
            x: 0; y: 0; width: parent.width; height: w.lit ? 9 : 6
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.matteShadowInner }
                GradientStop { position: 0.35; color: Qt.rgba(Theme.matteShadowInner.r, Theme.matteShadowInner.g, Theme.matteShadowInner.b, Theme.matteShadowInner.a * 0.45) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
            }
        }
    }
    Rectangle {                                    // the mask shape for the layer above
        id: mask
        anchors.fill: parent; radius: w.radius
        layer.enabled: true; visible: false
    }
    // ── THE EDGE (polish-1207 C1) ───────────────────────────────────────────────────────────────────────────
    // It was THREE stacked full-size `Rectangle`s with a radius and a 1 px border — rest hairline, ringed,
    // focused — two of which sat at opacity 0 nearly always. That cost three scene-graph nodes per well AND
    // drew the line with Qt's Rectangle stroke, which `SmoothRect.qml` documents as the wrong tool: "Qt strokes
    // a Rectangle border as a triangle strip; a 1 px rule on a rounded corner steps and dots." At 900 % the
    // hairline visibly thinned and thickened around every arc.
    // Now: ONE SmoothRect — an analytic signed-distance edge with exactly one DEVICE pixel of anti-aliasing and
    // its geometry snapped to whole device pixels — whose stroke COLOUR crossfades between the three states.
    // Crisper and one node instead of three.
    readonly property color _edgeRest: w.glass ? Theme.glassWellRim : (w.strong ? Theme.matteHairStrong : Theme.matteHairline)
    readonly property color _edgeWant: w.focused ? Qt.rgba(Theme.platinum.r, Theme.platinum.g, Theme.platinum.b, 0.62)
                                     : w.ringed  ? Qt.rgba(Theme.platinum.r, Theme.platinum.g, Theme.platinum.b, 0.36)
                                                 : w._edgeRest
    property color edgeInk: w._edgeWant
    Behavior on edgeInk { ColorAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    SmoothRect {
        anchors.fill: parent
        radius: w.radius
        color: "transparent"
        border.width: 1
        border.color: w.edgeInk
    }
    // the focus halo, and only while focused (a Loader, so an unfocused well carries no node for it at all)
    Loader {
        anchors.fill: parent; anchors.margins: -3
        active: w.focused
        sourceComponent: SmoothRect {
            radius: w.radius + 3
            color: "transparent"
            border.width: 3
            border.color: Qt.rgba(Theme.platinum.r, Theme.platinum.g, Theme.platinum.b, 0.10)
        }
    }
    Item { id: inner; anchors.fill: parent }
}
