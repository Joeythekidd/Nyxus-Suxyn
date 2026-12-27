// MbGlass.qml - BLACK FROM THE GLASS kit: the BLACK GLASS a pool is made of (MbPool draws one when Theme.mbGlass).
// A body of thick dark glass, not a coat of paint: a curved lip at the rim where the glass is deepest, the side wall
// seen through it, a lifted face and a deeper core where the reading sits - all of it a level between the owner's two
// named blacks (Onyx #050407, Jet #0E0C11): no pixel over Jet or under Onyx, and no rim, bevel, line, sheen or glow.
// Outside the body the black falls off as the pool's feather, in the colour of the body's own rim, and the body's
// edge itself gives way to it over Theme.mbGlassMelt px, so the pool melts into the plum glass. Opaque: nothing
// behind it is sampled (no second blur). Static: no clock, nothing per frame.
//
// The body construction (lip, absorption, thickness, reading veil, recess) is COPIED from KCALB, the owner's black-glass
// system: commit 7c86b93 (2026-11-26), shell/looks/kcalb/KGlass.qml + shaders/kpanel.frag; copied 2026-12-11. KCALB
// stays its own system: nothing here links to it. What was dropped and changed is listed in shaders/mbglass.frag.
//
//   sink      0 = a body (Jet: a tile, a control) ... 1 = a recess (Onyx: a reading bed, a dish, a pool under the
//             pointer or on a choice)
//   inset     px the body draws in by (a pressed control settles 1 px)
//   bodyA / featherA / blurB / spreadS   the pool's opacity and its feather (the CSS box-shadow numbers)
//   wearLevel 0-3 (Theme.mbWear), `reading` = worn only from its rim outward, `seed` = its own pattern
//   grain     the Image holding textures/mbwear-noise.png
import QtQuick

Item {
    id: g
    property real radius: 14
    property real sink: 0
    property real inset: 0
    property real bodyA: 1
    property real featherA: 0.9
    property real blurB: 14
    property real spreadS: 6
    property int wearLevel: 0
    property bool reading: false
    property int seed: 1
    property Item grain: null
    readonly property int pad: Theme.mbWearPad

    ShaderEffect {
        x: -g.pad; y: -g.pad; width: g.width + 2 * g.pad; height: g.height + 2 * g.pad
        visible: (g.bodyA > 0.004 || g.featherA > 0.004) && g.width > 0 && g.height > 0
        fragmentShader: Qt.resolvedUrl("shaders/mbglass.frag.qsb")
        property var grain: g.grain
        property real pad: g.pad
        property real radius: g.radius
        property real sink: g.sink
        property real inset: g.inset
        property real bodyA: g.bodyA
        property real featherA: g.featherA
        property real blurB: g.blurB
        property real spreadS: g.spreadS
        property real lipPx: Theme.mbGlassLip
        property real thickPx: Theme.mbGlassThick
        property real veil: Theme.mbGlassVeil
        property real recFace: Theme.mbGlassRecess
        property real meltPx: Theme.mbGlassMelt
        property real e0: Theme.mbWearEdge[g.wearLevel]
        property real base: g.reading ? 0 : Theme.mbWearBase[g.wearLevel]
        property real cut: Theme.mbWearCut[g.wearLevel]
        property real depth: Theme.mbWearDepth[g.wearLevel]
        property real rim: g.reading ? 1 : 0
        property vector2d size: Qt.vector2d(width, height)
        property vector2d seed: Qt.vector2d((g.seed * 37) % 256, (g.seed * 101 + 59) % 256)
        property vector2d shift: Theme.mbGlassShift
        property color jet: Theme.mbGlassFace
        property color floorC: Theme.mbGlassFloor
    }
}
