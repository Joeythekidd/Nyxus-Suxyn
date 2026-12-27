pragma ComponentBehavior: Bound
// MatteWell.qml - the RECESSED material (Phase A, the owner brief 3; visual reference: the "Midnight Ink" page, .well / .field).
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

    // 12-09 (the owner: "rich, in depth, like inside the dials"): the well is a LENS now, the same recipe as the Vitals
    // dial centres he picked - deep at the top, lifting toward the floor, lit from below by a warm champagne pool,
    // a shade tucked under the top edge and one pearl catch-light along the bottom lip. `lit: false` = the old flat fill.
    property bool lit: true
    property bool glass: Theme.glassWells          // 12-10: clear glass instead of the opaque matte fill
    // 12-11 THE THREE BLACKS (three-blacks-1211): which black this surface is. "deep" (the default: fields, grooves,
    // tracks, data beds), "body" (a card / tile sitting on the glass) or "raised" (a touchable plate).
    property string role: "deep"
    // the kit: how much of the rest hairline shows (1 = all). A surface under a CrystalCover hands its edge to the
    // crystal's lit rim and keeps only a breath of its own (Theme.tbEdgeUnderCrystal).
    property real edgeGain: 1
    // 12-11 THEME MASTER (opt-in; default false = every existing caller unchanged): draw this surface as the Mx kit's
    // material for its role instead - "deep" = MxWell (sunken), "body" = MxTile (top-lit, rimmed, shadowed),
    // "raised" = MxRaised (a lit top line, a small shadow). `ringed` = under the pointer, `focused` / `mxOn` = the ONE
    // light on its edge. None of the layers below exist while it is on (no mask layer, no grain).
    property bool mx: false
    property bool mxOn: false
    readonly property bool tb: Theme.threeBlacks
    readonly property bool _deep: w.role !== "body" && w.role !== "raised"
    // settings-freeze-1212: the flat well (two drop shadows, the fill, a masked layer of nine rules, the edge: 45 objects) is built
    // only where it is drawn. Under the Mx kit it stood hidden behind the MxWell, in every row of every page.
    Loader {
        anchors.fill: parent
        active: !w.mx
        sourceComponent: Item {
            id: flat
            // three blacks, RAISED: it casts a soft, short shadow onto what it sits on (light top-left: down and a touch right);
            // Deep and Body cast none
            Rectangle { property bool castShadow: true; visible: w.tb && w.role === "raised"; x: 1; y: 2; width: w.width; height: w.height; radius: w.radius + 1
                antialiasing: true; color: "transparent"; border.width: 2; border.color: Theme.tbDropSoft }
            Rectangle { property bool castShadow: true; visible: w.tb && w.role === "raised"; x: 0; y: 1; width: w.width; height: w.height; radius: w.radius
                antialiasing: true; color: Theme.tbDrop }
            Rectangle {                                    // the fill: velvet depth, top to floor (glass: see-through, light to deep)
                anchors.fill: parent
                radius: w.radius
                color: w.glass ? "transparent" : Theme.matteWell
                antialiasing: true
                gradient: w.tb ? tbFill : w.glass ? glassFill : (w.lit ? lensFill : null)
                Gradient {
                    id: tbFill
                    GradientStop { position: 0.0; color: w.role === "raised" ? (w.ringed ? Theme.keepTbRaisedHotTop : Theme.keepTbRaisedTop) : w.role === "body" ? Theme.keepTbBodyTop : Theme.keepTbDeepTop }
                    GradientStop { position: 1.0; color: w.role === "raised" ? (w.ringed ? Theme.keepTbRaisedHotFoot : Theme.keepTbRaisedFoot) : w.role === "body" ? Theme.keepTbBodyFoot : Theme.keepTbDeepFoot }
                }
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
                    GradientStop { position: 1.0; color: Qt.tint(Theme.matteWell, Qt.rgba(Theme.keepAccentIce.r, Theme.keepAccentIce.g, Theme.keepAccentIce.b, 0.045)) }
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
                    visible: w.glass && !w.tb
                    x: 0; y: 0; width: parent.width; height: parent.height * 0.48
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.glassWellGlaze }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
                    }
                }
                Rectangle {                                // glass: the lit top edge, brightest at the centre
                    visible: w.glass && !w.tb && w.width > 2 * w.radius
                    x: w.radius * 0.6; y: 1; width: Math.max(0, parent.width - 1.2 * w.radius); height: 1
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                        GradientStop { position: 0.5; color: Theme.glassWellEdgeLit }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) } }
                }
                Rectangle {                                // glass: the dark lip along the foot = the glass's thickness
                    visible: w.glass && !w.tb && w.height >= 14
                    x: 0; y: parent.height - 2; width: parent.width; height: 2
                    color: Theme.glassWellLip
                }
                Rectangle {                                // the warm pool: lit from below, fading up through the lower half
                    visible: w.lit && !w.glass && !w.tb
                    x: 0; y: parent.height * 0.42; width: parent.width; height: parent.height * 0.58
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(Theme.keepAccentIce.r, Theme.keepAccentIce.g, Theme.keepAccentIce.b, 0) }
                        GradientStop { position: 1.0; color: Qt.rgba(Theme.keepAccentIce.r, Theme.keepAccentIce.g, Theme.keepAccentIce.b, 0.075) }
                    }
                }
                Rectangle {                                // the catch-light on the bottom lip, brightest at the centre
                    visible: w.lit && !w.tb && w.height >= 14
                    x: w.radius; y: parent.height - 1; width: Math.max(0, parent.width - 2 * w.radius); height: 1
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(Theme.keepRoseBlush.r, Theme.keepRoseBlush.g, Theme.keepRoseBlush.b, 0) }
                        GradientStop { position: 0.5; color: Qt.rgba(Theme.keepRoseBlush.r, Theme.keepRoseBlush.g, Theme.keepRoseBlush.b, 0.16) }
                        GradientStop { position: 1.0; color: Qt.rgba(Theme.keepRoseBlush.r, Theme.keepRoseBlush.g, Theme.keepRoseBlush.b, 0) } }
                }
                Rectangle {                                // inset 0 2px 5px: a short fall from the top edge (deeper when lit)
                    visible: !w.glass && !w.tb
                    x: 0; y: 0; width: parent.width; height: w.lit ? 9 : 6
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.matteShadowInner }
                        GradientStop { position: 0.35; color: Qt.rgba(Theme.matteShadowInner.r, Theme.matteShadowInner.g, Theme.matteShadowInner.b, Theme.matteShadowInner.a * 0.45) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
                    }
                }
                // three blacks, DEEP = inset: a 1 px inner shadow under the top edge, a short fall below it, a faint lit lip at the foot
                Rectangle {
                    visible: w.tb && w._deep
                    x: 0; y: 0; width: parent.width; height: 1
                    color: Theme.tbShade
                }
                Rectangle {
                    visible: w.tb && w._deep
                    x: 0; y: 1; width: parent.width; height: Math.min(4, parent.height / 3)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, Theme.tbShade.a * 0.45) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
                    }
                }
                Rectangle {
                    visible: w.tb && w._deep && w.height >= 10 && w.width > 2 * w.radius
                    x: w.radius; y: parent.height - 1; width: Math.max(0, parent.width - 2 * w.radius); height: 1
                    color: Theme.keepTbDeepLip
                }
                // three blacks, BODY / RAISED: the 1 px top highlight (lit from above; Body quieter); RAISED adds a 1 px foot shade
                Rectangle {
                    visible: w.tb && !w._deep && w.width > 2 * w.radius
                    x: w.radius; y: 1; width: Math.max(0, parent.width - 2 * w.radius); height: 1
                    color: w.ringed ? Theme.keepTbSheenHot : Theme.keepTbSheen
                    opacity: w.role === "body" ? 0.6 : 1
                }
                Rectangle {
                    visible: w.tb && w.role === "raised" && w.width > 2 * w.radius
                    x: w.radius; y: parent.height - 2; width: Math.max(0, parent.width - 2 * w.radius); height: 1
                    color: Theme.tbFootShade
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
            readonly property color _edgeRest: w.tb ? (w.role === "raised" ? Theme.keepTbEdgeRaised : w.role === "body" ? Theme.keepTbEdgeBody : Theme.keepTbEdgeDeep)
                                             : w.glass ? Theme.glassWellRim : (w.strong ? Theme.keepMatteHairStrong : Theme.keepMatteHairline)
            // three blacks: focus = the cream rim (light, not colour); hover = the graphite hairline brightens
            readonly property color _edgeWant: w.focused ? (w.tb ? Theme.keepTbOnRimHot : Qt.rgba(Theme.keepPlatinum.r, Theme.keepPlatinum.g, Theme.keepPlatinum.b, 0.62))
                                             : w.ringed  ? (w.tb ? Theme.keepTbEdgeHot : Qt.rgba(Theme.keepPlatinum.r, Theme.keepPlatinum.g, Theme.keepPlatinum.b, 0.36))
                                                         : flat._edgeRest
            property color edgeInk: w.edgeGain === 1 || w.focused ? flat._edgeWant : Qt.rgba(flat._edgeWant.r, flat._edgeWant.g, flat._edgeWant.b, flat._edgeWant.a * w.edgeGain)
            Behavior on edgeInk { ColorAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
            SmoothRect {
                anchors.fill: parent
                radius: w.radius
                color: "transparent"
                border.width: 1
                border.color: flat.edgeInk
            }
            // the focus halo, and only while focused (a Loader, so an unfocused well carries no node for it at all)
            Loader {
                anchors.fill: parent; anchors.margins: -3
                active: w.focused
                sourceComponent: SmoothRect {
                    radius: w.radius + 3
                    color: "transparent"
                    border.width: 3
                    border.color: w.tb ? Theme.keepTbOnGlow : Qt.rgba(Theme.keepPlatinum.r, Theme.keepPlatinum.g, Theme.keepPlatinum.b, 0.10)
                }
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: w.mx
        sourceComponent: w.role === "body" ? mxBody : (w.role === "raised" ? mxRaised : mxDeep)
    }
    Component { id: mxDeep; MxWell { radius: w.radius; focused: w.focused || w.mxOn } }
    Component { id: mxBody; MxTile { radius: w.radius; hot: w.ringed; lit: w.focused || w.mxOn; shadow: w.width >= 24 && w.height >= 24 } }
    Component { id: mxRaised; MxRaised { radius: w.radius; hot: w.ringed; on: w.focused || w.mxOn; shadow: w.width >= 24 && w.height >= 24 } }
    // `seedSlot`: MbPool seeds a pool's wear from each item's place among its siblings; `inner` was the ninth item here
    Item { id: inner; readonly property int seedSlot: 8; anchors.fill: parent }
}
