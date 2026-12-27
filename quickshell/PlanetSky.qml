// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// PlanetSky.qml - the GLASS PLANET on the sky (owner 2026-12-23: "yup thats the sphere").
//
// One ball of the shell's own glass with the old black swirls moving slowly inside it. Nothing is drawn here:
//   the glass   StartSlab, set as BarFiveLayer sets it for the bar (rich: false, seam: true, floorOn: false), with
//               cornerRadius = half its width, so the card is a disc. All five glass layers, in their order.
//   the swirls  Swirl.qml in "shadow-bar" (the bar's black shadow paint of 2026-09-06, BarSeam.qml's occluder
//               branch), as the slab's CONTENT, the way BarSeam puts the bar's paint in BarFiveLayer's dock. The slab
//               measures 99% opaque, so paint under its layers would not be seen at all.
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
//   timeScale 1.0 -> 0.5       the owner: "slowly swirls".
// With these the ball stands +7 (median) and +12 (brightest pixel) over the plain disc.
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
    // flow speed against the bar's (Swirl.timeScale)
    property real flowSpeed: 0.5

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
        seam: true
        floorOn: false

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
            timeScale: planet.flowSpeed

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
            injectGain: 1.75
            ambientVortex: 0.72
            ambientCurrentX: 0.055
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
