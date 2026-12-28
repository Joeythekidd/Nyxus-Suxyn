// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// PlanetSky.qml - the GLASS PLANET on the sky (owner 2026-12-23: "yup thats the sphere").
//
// One ball of the shell's own glass with the old black swirls moving slowly inside it. Nothing is drawn here:
//   the glass   StartSlab, set as BarFiveLayer sets it for the bar (rich: false, floorOn: false), with cornerRadius =
//               half its width, so the card is a disc. Its seam is off (T-0194, below): a seam is an outline.
//   the swirls  Swirl.qml in "shadow-bar" (the bar's black shadow paint of 2026-09-06, BarSeam.qml's occluder
//               branch), as the slab's CONTENT, the way BarSeam puts the bar's paint in BarFiveLayer's dock. The slab
//               measures 99% opaque, so paint under its layers would not be seen at all.
//   the edge    shaders/planet_limb.frag, the ball's one layer effect (T-0194): glass and swirls together go to
//               nothing towards the edge, the way a ball turns away from the eye.
// It is an Item, not a window: the sky's own window (Headliner.qml) holds it above its HeadlinerSky, which is not
// touched. Headliner.qml loads it only while the setting `sky_planet` is true; the setting is off unless set.
//
// WHAT DIFFERS FROM THE BAR OF 09-06, and why (measured in a sealed render against the plain disc, levels of 255):
//   shadowFlowLine 38 -> 7     the flow line is a BAND (half-width 0.22 in T). On a bar 28 px high it is a line; on a
//                              ball 730 px across it lies over the glass as grey cloud (+38 over large areas).
//   shadowGlow 18 -> 3         the even glow the paint blocks. 0 is not "none": 0 selects the coloured paint.
//   shadowHaloFloor 0.12 -> 0.02
//   shadowFilament 30 -> 16, shadowFilamentW 0.08 -> 0.05     the fine pale edge that now carries the swirls. THE ONE
//                              NUMBER TO TURN for "more" or "less" is `filament`.
//   timeScale, idleStepHz, injectGain, ambientCurrentX        the pace, below.
//
// T-0194 (the owner, 12-24, looking at it on his desktop): "swirls are going way to fast" and "i dont like that i can
// see an outline around the whole things we shouldnt see that".
//
// THE PACE. Measured on a sealed 1920x1200 render of the ball as it was (timeScale 0.5, 60 steps a second): half of
// the swirls' picture was a different picture 0.04 s later. The bar's numbers are tuned for a strip 28 px high; on
// a ball 730 px across the same flow is a boil. Three things, together:
//   flowSpeed 0.5 -> 0.015     the Swirl's clock (`timeScale`): the same flow, shown slower.
//   restHz 20                  the Swirl's resting rate (`idleStepHz`): 20 solver steps a second, not 60. Every
//                              step smears the paint a little, so a slow flow stepped 60 times a second turns to
//                              haze before it has moved (seen at clock 0.025: the filaments were gone). At 20 the
//                              paint still moves under a pixel a step. It is also a third of the solver's work.
//   perStep                    the Swirl adds its push and its paint once a STEP and takes them away by the SECOND
//                              of its own clock. Slowing the clock alone therefore fills the ball with paint and
//                              leaves the push as strong as it was. Both are given here in the measure of the
//                              slower step.
// Together the ball's own time runs at one fiftieth of what it did: half of the picture now holds for about 2 s
// once the flow is full grown (8 s in its first minutes). Measured with it, the shell's graphics-card time with
// the planet on: 14.6% before, 9.5% now (the sky alone is 3.5%).
//
// THE OPENING. At that pace the Swirl's opening strokes (3.8 s of its clock) would take over six minutes, and under
// Reduce motion, where the Swirl stops for good after 2.5 s, the ball would stay empty. So the opening runs at the
// pace of 12-23, as it always did, with the ball not yet shown (`show` 0 in the edge pass: nothing is written);
// 11 s after the sky appears the ball comes in over 2.6 s, formed and calm. If the Swirl stops before its opening
// is over, the ball is shown as it then stands, which is what Reduce motion always showed.
//
// THE EDGE. The card ended on a line: seam and rim light at 53 on the last pixel, the glass at 13 inside it, the
// sky at 0 outside. The seam is off and the whole card fades over the outer eighth of its radius (`limb`). Measured
// on the same render: no ring of the ball is more than one level from its neighbour (it was 33), and the last ring
// is 0. See the shader for the curve and for why it leaves through a dither.
//
// REST (the sky's rule, Headliner.qml): the host passes `active` = its window is exposed and no window covers it.
// Off, or with the screen locked or the user away (PowerState "rest"), the Swirl is put on `hold`: it keeps its last
// frame and no solver step runs. On battery or in the power-saver profile the Swirl's own `batterySaver` rule stops
// its ambient motion (it is on here, as it is by default). `stallGate` stops it when the output stops presenting
// frames (a blanked or powered-off screen). Under Reduce motion the Swirl settles once and rests.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: planet

    // the host's word that the sky can be seen (Headliner.qml: windowExposed && !coveredByViewport && !coveredByWindows)
    property bool active: true
    property bool batterySaver: true
    property string qualityTier: "auto"

    // where the ball stands: its centre as a share of the item, its radius as a share of the HEIGHT only, so it is
    // round on every screen (1920x1200: r 366; 1920x1080: r 329)
    property real centreX: 0.56
    property real centreY: 0.49
    property real radius: 0.305
    // the strength of the swirls' fine pale edge, 8-bit levels: the dial for "more" or "less"
    property real filament: 16
    // THE PACE, once the ball is shown: the Swirl's clock against the bar's (Swirl.timeScale) ...
    property real flowSpeed: 0.015
    // ... and its solver steps a second (Swirl.idleStepHz; a slower tier keeps its own, lower rate)
    property int restHz: 20
    // the pace of 12-23, kept for the opening only (the ball is not shown while it runs)
    readonly property real openingSpeed: 0.5
    // How long the opening lasts, in the Swirl's own seconds: its wait (0.4) and its opening strokes (3.4), and
    // the 2 s of quiet the Swirl asks for after its last opening drop (at 3.3) before it takes its resting rate.
    // So the calm pace and the resting rate begin together, on the step the ball is shown.
    readonly property real openingFor: 5.5
    // how far in the ball's edge fades (shaders/planet_limb.frag `limb`); 0 = the card's own hard edge
    property real limb: 0.5

    readonly property bool opening: paint.time < planet.openingFor
    readonly property real pace: planet.opening ? planet.openingSpeed : planet.flowSpeed
    // The Swirl's push and paint for ONE step, as a share of what a step of the opening gets. The clock's share is
    // pace / openingSpeed. At the resting rate a step is 1/30 s long at most (Swirl.qml: dt = min(elapsed, 1/30)),
    // and the Swirl itself multiplies both by (its full rate / restHz); restHz / 30 is what is left to say here.
    readonly property bool restRate: !planet.opening && paint.maxStepHz > planet.restHz
    readonly property real perStep: (planet.pace / planet.openingSpeed) * (planet.restRate ? planet.restHz / 30 : 1)
    // shown once the opening has run, or as soon as the Swirl stops before that (Reduce motion, a frozen tier)
    readonly property bool shown: !planet.opening || (paint.time > 0 && !paint.running)

    readonly property int ballRadius: Math.max(8, Math.round(planet.radius * planet.height))
    readonly property bool resting: !planet.active || PowerState.level === "rest"
    readonly property bool running: paint.running

    StartSlab {
        id: ball
        x: Math.round(planet.centreX * planet.width - planet.ballRadius)
        y: Math.round(planet.centreY * planet.height - planet.ballRadius)
        width: 2 * planet.ballRadius
        height: width
        rich: false
        cornerRadius: width / 2
        seam: false
        floorOn: false

        // the ball's last write: no edge, and nothing at all until the swirls are formed (shaders/planet_limb.frag)
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            property real limb: planet.limb
            property real show: planet.shown ? 1 : 0
            Behavior on show { NumberAnimation { duration: 2600; easing.type: Easing.InOutSine } }
            fragmentShader: Qt.resolvedUrl("shaders/planet_limb.frag.qsb")
        }

        Swirl {
            id: paint
            anchors.fill: parent
            cornerRadius: ball.width / 2
            opaque: false
            clip: false
            alwaysAlive: true
            hold: planet.resting
            stallGate: true
            batterySaver: planet.batterySaver
            qualityTier: planet.qualityTier
            timeScale: planet.pace
            idleStepHz: planet.opening ? 0 : planet.restHz

            // ── for the ball ──
            shadowGlow: 3
            shadowHaloFloor: 0.02
            shadowFlowLine: 7
            shadowFilament: planet.filament
            shadowFilamentW: 0.05

            // ── the bar's black swirls, BarSeam.qml of 2026-09-06 (occluder branch), value for value; beat factor 1 ──
            paintMode: "shadow-bar"
            liquidStrength: 0
            ramp: PaintMood.ramp
            sweepLo: 0
            sweepHi: 1.0
            sweepGamma: 1.0
            impulseRadius: 0.15
            opacity: 1.0
            exposure: 1.30
            saturation: 1.45
            sheen: 0.12
            dissolveH: 0
            injectGain: 1.75 * planet.perStep
            ambientVortex: 0.72
            ambientCurrentX: 0.055 * planet.perStep
            ambientCurrentY: 0.0
            ambientEvenSweep: true
            ambientDye: 0.48
            force: 5600
            ambientAmp: 0.86
            pointerForceMul: 1.21
            curlAmp: 1.55
            velocityDecay: 0.12
            decayRate: 0.36
            shadowNorm: 1.55
            shadowFilamentT: 0.30
            contourTintAmount: 0
        }
    }
}
