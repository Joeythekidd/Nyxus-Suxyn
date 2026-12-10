// RimLight.qml - the ROSE plate light (decision #97; PORT.md section 2). One item draws the whole lit plate in ONE
// shader pass (shaders/rimlight.frag): ink body, 1 px rim, the light that rises, the Charging line and the spill.
// Put it as the FIRST child of a control (anchors.fill) and bind `hot`, `on`, `pressed`.
//
//   rest   rim at Theme.rimRest, no light                      (Petal)
//   hover  rim 1, lit = Theme.litHover (a breath at the foot)
//   on     rim 1, lit = 1 (the light comes up from underneath) (Bloom); on + hover brightness 1.10; the upper edge is
//          burnt copper (`crown`, decision #99: copper is the mark of what is on, as it was before ROSE)
//   press  brightness .90 (the caller sinks the control 1 px, content included)
//
// NOTHING RUNS PER FRAME: three numbers animate for 120 to 640 ms when the state changes (Behaviors only, the
// Theme's durations and curves) and then the item is static. No Timer, no continuous animation.
import QtQuick

Item {
    id: rl
    property real radius: Theme.rPlate          // Theme.rIn inside widget cards, Theme.rPlate in the flyout, height / 2 round
    property bool on: false
    property bool hot: false
    property bool pressed: false
    property bool still: false                  // shows its rim but does not answer the pointer
    property bool heat: false                   // the power key: the whole plate on the copper ramp
    property bool small: false                  // chips, tabs, check boxes, the today disc
    property bool playKey: false                // the round play key's own profile (the light fills the disc)
    property bool body: true                    // false = light only, the caller keeps its own face
    property bool well: false                   // the body is a carved well (switch track, check box)
    property bool ignite: true                  // the light climbs once from the foot when it turns on
    property real spill: 1                      // the spill's strength (0 = none)
    property real rimRest: heat ? 0.62 : Theme.rimRest
    property real litHover: heat ? 0.55 : Theme.litHover
    property real onLit: 1                      // how much of the light a thing that is ON takes (a chosen list row: .50)
    property real crown: 1                      // the copper weave on the upper edge while ON (0 = none)
    property real cutTL: 0                      // the etched plate (SetEtch): 45 degree cuts, whole px; set radius: 0 with them
    property real cutBR: 0
    property real radiusL: -1                   // the left corners when they differ from `radius`
    property real rimFloor: 0                   // a rim that never drops below this (the switch .56, the check box .66)
    property color inkTop: well ? Theme.wellTop : Theme.inkTop
    property color inkFoot: well ? Theme.wellFoot : Theme.inkFoot
    readonly property int margin: Math.round(spill > 0 ? 16 : 2)   // room for the spill; the item never clips

    readonly property bool _hov: rl.hot && !rl.still
    property real rimV: (rl.on || rl._hov) ? 1 : 0
    property real litOn: rl.on ? rl.onLit : 0
    property real crownV: rl.on && !rl.heat ? rl.crown : 0
    property real litHov: rl._hov ? rl.litHover : 0
    property real gainV: rl.pressed && !rl.still ? 0.90 : (rl.on && rl._hov ? 1.10 : 1)
    property real ign: 0
    property bool _ready: false
    Behavior on rimV { NumberAnimation { duration: Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
    Behavior on litHov { NumberAnimation { duration: Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
    Behavior on litOn {
        NumberAnimation {
            duration: rl.on ? Theme.durRise : Theme.durBase          // up fast, down calmly
            easing.type: Easing.BezierSpline; easing.bezierCurve: rl.on ? Theme.curveRise : Theme.curveMove
        }
    }
    Behavior on crownV {
        NumberAnimation {
            duration: rl.on ? Theme.durRise : Theme.durBase          // with the light
            easing.type: Easing.BezierSpline; easing.bezierCurve: rl.on ? Theme.curveRise : Theme.curveMove
        }
    }
    Behavior on gainV { NumberAnimation { duration: rl.pressed ? Theme.durInstant : Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
    NumberAnimation { id: igniteAnim; target: rl; property: "ign"; from: 1; to: 0; duration: Theme.durSettle
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveRise }
    onOnChanged: {
        if (rl.on && rl._ready && rl.ignite && Theme.durSettle > 0) igniteAnim.restart();
        else if (!rl.on) { igniteAnim.stop(); rl.ign = 0; }
    }
    Component.onCompleted: rl._ready = true

    // Midnight Ink: under rose the plate is the mock's matte tile (.chip / .btn.second); the shader below stays for
    // the non-rose look, `heat` (real-warning colour), the play key, the etched cuts and unequal corners
    readonly property bool _matte: Theme.rose && !rl.heat && !rl.playKey && rl.cutTL <= 0 && rl.cutBR <= 0 && rl.radiusL < 0
    readonly property real _r: Math.min(rl.radius, Math.min(rl.width, rl.height) / 2)
    Item {
        id: mt
        visible: rl._matte
        anchors.fill: parent
        opacity: rl.pressed && !rl.still ? 0.9 : 1
        transform: Translate { y: rl.pressed && !rl.still && !rl.well ? 1 : 0 }
        // the well (switch track, check box): the recessed look; ON lights it with the ice tile
        MatteWell { visible: rl.well && rl.body; anchors.fill: parent; radius: rl._r; grain: false; strong: true; ringed: rl._hov && !rl.on }
        // a raised tile
        Rectangle { visible: !rl.well && rl.body; x: 0; y: 1; width: parent.width; height: parent.height; radius: rl._r; color: Theme.chipMiDrop; opacity: 0.6 }
        Rectangle {
            visible: rl.body && !rl.well
            anchors.fill: parent; radius: rl._r; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0; color: rl.on ? Theme.chipMiOnTop : (rl._hov ? Theme.matteControlHover : Theme.chipMiGroundTop) }
                GradientStop { position: 1; color: rl.on ? Theme.chipMiOnFoot : Theme.chipMiGroundFoot } }
        }
        // ON on a well / light-only: the ice fill
        Rectangle {
            visible: rl.on && (rl.well || !rl.body)
            anchors.fill: parent; radius: rl._r; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.chipMiOnTop }
                GradientStop { position: 1; color: Theme.chipMiOnFoot } }
        }
        // 12-09 (Joseph: "rich, jewel-like"): the light rises from underneath - a copper bloom on the floor of a
        // plate that is ON (a breath of it on hover), under the champagne ring and the pearl top sheen
        Rectangle {
            visible: rl.body && (rl.on || rl._hov)
            anchors.fill: parent; radius: rl._r; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(Theme.weaveGlow.r, Theme.weaveGlow.g, Theme.weaveGlow.b, 0) }
                GradientStop { position: 0.48; color: Qt.rgba(Theme.weaveGlow.r, Theme.weaveGlow.g, Theme.weaveGlow.b, 0) }
                GradientStop { position: 1.0; color: Qt.rgba(Theme.weaveGlow.r, Theme.weaveGlow.g, Theme.weaveGlow.b, rl.on ? 0.34 * rl.onLit : 0.07) } }
        }
        // the sheen (1 px lit top line) and the ring
        Rectangle { visible: rl.body && !rl.well || rl.on; x: Math.max(2, rl._r * 0.7); y: 1; width: Math.max(0, parent.width - 2 * x); height: 1
            color: rl.on ? Theme.chipMiOnArc : (rl._hov ? Theme.chipMiHotArc : Theme.chipMiSheen) }
        // polish-1207 C1: the plate's ring is analytic (SmoothRect: one device pixel of AA, geometry snapped to
        // whole device pixels) instead of Qt's triangle-strip Rectangle stroke, which steps and dots around a
        // rounded corner. This is the most-instantiated edge in the system — every chip, tile, button and
        // flyout key wears it — so it is where the stepping was most visible.
        SmoothRect {
            visible: (rl.body && !rl.well) || rl.on
            anchors.fill: parent; radius: rl._r; color: "transparent"
            border.width: 1; border.color: rl.on ? Theme.chipMiOnRing : (rl._hov ? Theme.chipMiHotRing : Theme.chipMiRing)
        }
    }

    ShaderEffect {
        visible: !rl._matte
        x: -rl.margin; y: -rl.margin
        width: Math.round(rl.width) + 2 * rl.margin; height: Math.round(rl.height) + 2 * rl.margin   // whole pixels: the rim stays 1 px
        property vector2d size: Qt.vector2d(width, height)
        property real margin: rl.margin
        property real radius: Math.min(rl.radius, Math.min(rl.width, rl.height) / 2)
        property real rim: rl.rimV
        property real lit: Math.max(rl.litOn, rl.litHov)
        property real rimRest: Math.max(rl.rimRest, rl.rimFloor)
        property real body: rl.body ? 1 : 0
        property real small: rl.playKey ? 2 : rl.small ? 1 : 0
        property real spill: rl.spill
        property real gain: rl.gainV
        property real ign: rl.ign
        property real well: rl.well ? 1 : 0
        property color c0: rl.heat ? Theme.roseHeatDeep : Theme.roseCobalt
        property color c1: rl.heat ? Theme.roseHeatMid : Theme.roseIndigo
        property color c2: rl.heat ? (Theme.orchidAccent ? "#4A464E" : Theme.weave) : Theme.roseViolet   // 12-10: rims stay pearl, orchid is for states
        property color c3: rl.heat ? Theme.roseHeatHi : Theme.roseMagenta
        property color c4: rl.heat ? (Theme.orchidAccent ? "#EDE3D1" : Theme.weaveGlow) : Theme.rosePink
        property color inkTop: rl.inkTop
        property color inkFoot: rl.inkFoot
        property real crown: rl.crownV
        property real cutTL: rl.cutTL
        property real cutBR: rl.cutBR
        property real radiusL: rl.radiusL < 0 ? -1 : Math.min(rl.radiusL, Math.min(rl.width, rl.height) / 2)
        property color w0: Theme.orchidAccent ? "#4A464E" : Theme.weave
        property color w1: Theme.orchidAccent ? "#EDE3D1" : Theme.weaveGlow
        fragmentShader: Qt.resolvedUrl("shaders/rimlight.frag.qsb")
    }
}
