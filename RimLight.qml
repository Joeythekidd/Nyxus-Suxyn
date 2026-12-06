// RimLight.qml - the ROSE plate light (decision #97; PORT.md section 2). One item draws the whole lit plate in ONE
// shader pass (shaders/rimlight.frag): ink body, 1 px rim, the light that rises, the Charging line and the spill.
// Put it as the FIRST child of a control (anchors.fill) and bind `hot`, `on`, `pressed`.
//
//   rest   rim at Theme.rimRest, no light                      (Petal)
//   hover  rim 1, lit = Theme.litHover (a breath at the foot)
//   on     rim 1, lit = 1 (the light comes up from underneath) (Bloom); on + hover brightness 1.10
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
    property bool heat: false                   // the power key: the copper ramp (copper = heat and power only)
    property bool small: false                  // chips, tabs, check boxes, the today disc
    property bool body: true                    // false = light only, the caller keeps its own face
    property bool well: false                   // the body is a carved well (switch track, check box)
    property bool ignite: true                  // the light climbs once from the foot when it turns on
    property real spill: 1                      // the spill's strength (0 = none)
    property real rimRest: heat ? 0.62 : Theme.rimRest
    property real litHover: heat ? 0.55 : Theme.litHover
    property real rimFloor: 0                   // a rim that never drops below this (the switch .56, the check box .66)
    property color inkTop: well ? Theme.wellTop : Theme.inkTop
    property color inkFoot: well ? Theme.wellFoot : Theme.inkFoot
    readonly property int margin: Math.round(spill > 0 ? 16 : 2)   // room for the spill; the item never clips

    readonly property bool _hov: rl.hot && !rl.still
    property real rimV: (rl.on || rl._hov) ? 1 : 0
    property real litOn: rl.on ? 1 : 0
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
    Behavior on gainV { NumberAnimation { duration: rl.pressed ? Theme.durInstant : Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
    NumberAnimation { id: igniteAnim; target: rl; property: "ign"; from: 1; to: 0; duration: Theme.durSettle
        easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveRise }
    onOnChanged: {
        if (rl.on && rl._ready && rl.ignite && Theme.durSettle > 0) igniteAnim.restart();
        else if (!rl.on) { igniteAnim.stop(); rl.ign = 0; }
    }
    Component.onCompleted: rl._ready = true

    ShaderEffect {
        x: -rl.margin; y: -rl.margin
        width: Math.round(rl.width) + 2 * rl.margin; height: Math.round(rl.height) + 2 * rl.margin   // whole pixels: the rim stays 1 px
        property vector2d size: Qt.vector2d(width, height)
        property real margin: rl.margin
        property real radius: Math.min(rl.radius, Math.min(rl.width, rl.height) / 2)
        property real rim: rl.rimV
        property real lit: Math.max(rl.litOn, rl.litHov)
        property real rimRest: Math.max(rl.rimRest, rl.rimFloor)
        property real body: rl.body ? 1 : 0
        property real small: rl.small ? 1 : 0
        property real spill: rl.spill
        property real gain: rl.gainV
        property real ign: rl.ign
        property real well: rl.well ? 1 : 0
        property color c0: rl.heat ? Theme.roseHeatDeep : Theme.roseCobalt
        property color c1: rl.heat ? Theme.roseHeatMid : Theme.roseIndigo
        property color c2: rl.heat ? Theme.copper : Theme.roseViolet
        property color c3: rl.heat ? Theme.roseHeatHi : Theme.roseMagenta
        property color c4: rl.heat ? Theme.copperGlow : Theme.rosePink
        property color inkTop: rl.inkTop
        property color inkFoot: rl.inkFoot
        fragmentShader: Qt.resolvedUrl("shaders/rimlight.frag.qsb")
    }
}
