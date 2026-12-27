// CutRectFine — the APPROVED glass, as the approved renders drew it (redesign build phase, 2026-11-28).
//
// The approved pictures (.preview-home/shots) were rendered with the banding fix of 2026-11-27
// (scratch polish-1127/p27-dither: the slow dark ramps and the colour pools are dithered, edges
// anti-aliased), which is NOT in the live CutRect.qml: that file and its shaders are also loaded by
// the bar and the lock screen, which this build may not touch. The widget column's verifier
// failed the live glass against the approved one on exactly that (rings of light where the
// approved glass is smooth). So this is a private copy of the approved render's own file
// (.preview-home/shell/CutRect.qml) with its own shaders under shaders/fine/, used only by SlabFine.
// The shared CutRect.qml and the shared shaders are untouched. If the banding fix is ever adopted
// system-wide, these *Fine files can go and SlabFine can point at the shared ones again.

// Nyxus Suxyn — a fill that can be CUT.
//
// ── the defect this exists for ──────────────────────────────────────────
// The chamfer (Prefs.panelChamfer) reaches corner SHAPE through four shaders,
// so anything drawn by Pane / GlassEdge / MirrorEdge follows it. But a card in
// this build is not one surface — SetSlab.qml stacks THREE layers at one
// radius: an opaque `Rectangle` floor, a `Pane` in the middle, and a gradient
// `Rectangle` swell on top. Only the middle one can cut.
//
// The swell is ABOVE the Pane, so a rounded gradient would paint straight over
// the cut corner and hide it; the opaque floor is BELOW, so it would poke out
// into the triangle the cut removes. The result is not "a card that missed the
// chamfer" — it is a visibly broken corner, on every surface built from that
// recipe: every SetCard, the Settings window body, the utility hub, the
// notifications flyout, the Rooms map card, the LOCK SCREEN'S LOGIN CARD, and
// all six desktop widgets. This is the component that closes that gap.
//
// It is deliberately NOT a general shape library. It draws exactly what the
// layered-card recipe needs and nothing else.
//
// ── why one code path, and not "Rectangle when round, Shape when cut" ──
// A branch would mean the default look was drawn by different code from the
// cut look, so the shipped rendering would be untested every time the chamfer
// was worked on. Instead the Shape draws BOTH: arcs at cut 0, straight lines
// above it. That makes the default path the one that is exercised constantly.
//
// ⚠ The safety that buys is only worth anything if cut 0 really is today's
// look, so that is MEASURED, not asserted: `scripts/verify-cutrect.py` renders
// this at cut 0 beside a plain `Rectangle` with the same radius and requires
// them to agree. Run it after touching this file.
//
// ── the gradient is deliberately three fixed stops ──────────────────────
// Not a general gradient API: this build has exactly one gradient of this
// kind, the swell (Theme.swellGroundTop / Mid / Foot), vertical, three stops.
// Exposing `Gradient` generically would mean converting QtQuick's `Gradient`
// into a `ShapeGradient` at runtime, which is dynamic object creation for no
// benefit. A fourth stop means editing this file, on purpose.
import QtQuick

Item {
    id: cut

    // Corner radius when NOT chamfered — the same token the host passes its
    // Pane, so the layers of one card cannot disagree about their corner.
    property int radius: Theme.r2

    // The cut, in px along each edge. Defaults to the live setting; a host can
    // override it, and 0 means the rounded look.
    property int chamfer: Prefs.panelChamfer

    // Solid fill. Ignored when `gradTop` is opaque.
    property color color: "transparent"

    // The swell. Leave gradTop transparent to use the solid `color` instead.
    property color gradTop:  "transparent"
    property color gradMid:  "transparent"
    property color gradFoot: "transparent"
    // Where the middle stop sits. 0.5 is the swell; the Settings tile's hover
    // wash puts its knee at 0.75 and then holds the same colour to the foot,
    // which is how a TWO-stop gradient is expressed here without adding a
    // second gradient API. Default leaves every existing caller unmoved.
    property real gradMidPos: 0.5
    readonly property bool _grad: gradTop.a > 0
    // Pool depth tint (see swell.frag): swell alpha over the pools, and how far the seam takes the pool colour. 0 = off.
    property real poolThin: 0
    property real poolPick: 0

    // The seam. A card's 1 px outline is its own layer in this build, and it
    // is a Rectangle too — so it needs cutting for exactly the same reason the
    // fills do: a rounded hairline tracing a cut corner is the "dark spur"
    // failure DESIGN_LANGUAGE_NYXUS_GLASS rule 3 warns about, drawn in the one
    // place the eye is guaranteed to look.
    property int   borderWidth: 0
    property color borderColor: "transparent"
    readonly property bool _stroked: borderWidth > 0 && borderColor.a > 0

    // ⚠ Qt draws a Rectangle's border INSIDE its bounds; a Shape's stroke
    // STRADDLES the path. Insetting by half the width makes the two land in
    // the same place — without it every seam would sit half a pixel proud of
    // the card it outlines, which on a 1 px hairline is half the hairline.
    readonly property real _i: _stroked ? borderWidth / 2 : 0

    // Both are clamped to half the smaller side: past that a "corner" has
    // eaten the whole edge and the shape stops being a rectangle at all. The
    // shaders clamp the same way, which is what keeps a Pane and this in step
    // on a small surface.
    readonly property real _half: Math.min(width - 2 * _i, height - 2 * _i) / 2
    readonly property real _r: Math.max(0, Math.min(radius, _half))
    readonly property real _c: Math.max(0, Math.min(chamfer, _half))
    readonly property bool _isCut: _c > 0

    // The corner inset actually drawn — the cut when chamfered, else the arc.
    readonly property real _k: _isCut ? _c : _r

    // ── the swell, dithered (p27-dither) ────────────────────────────────
    // The gradient is a ShaderEffect, not the Shape's fillGradient: an 8-bit
    // screen turns this slow dark ramp into flat bands with visible steps, and
    // only a shader can add the +-1 level noise that breaks the steps up before
    // the screen rounds the colour. Same shape (round or chamfered, inset by
    // half the seam), same three stops, same 1 px edge. Prefs.ditherLevel = 0
    // draws the same pixels with no noise; QML never reaches the Shape's gradient.
    ShaderEffect {
        anchors.fill: parent
        visible: cut._grad || cut.color.a > 0 || cut._stroked
        blending: true
        fragmentShader: Qt.resolvedUrl("shaders/fine/swell.frag.qsb")
        property vector2d size: Qt.vector2d(width, height)
        property real inset: cut._i
        property real radius: cut._r
        property real cutPx: cut._isCut ? cut._c : 0
        property real midPos: cut.gradMidPos
        property real dither: 1.0
        property vector4d bias: (Theme.lookMagma ? Qt.vector4d(0.7, 0.7, 0.2, 0) : Qt.vector4d(0, 0, 0, 0))
        property color colTop:  cut._grad ? cut.gradTop  : cut.color
        property color colMid:  cut._grad ? cut.gradMid  : cut.color
        property color colFoot: cut._grad ? cut.gradFoot : cut.color
        property color colStroke: cut._stroked ? cut.borderColor : "transparent"
        property real strokeW: cut._stroked ? cut.borderWidth : 0
        property real solid: cut._grad ? 0 : 1
        property real poolReach: Theme.glassPoolReach
        property real poolThin: cut.poolThin
        property real seamPick: cut.poolPick
        property real seamPickA: Theme.glassSeamPickA
        property vector4d poolPlum: Qt.vector4d(Theme.glassPoolA.x, Theme.glassPoolA.y, Theme.glassPoolA.z, 1)
        property vector4d poolTeal: Qt.vector4d(Theme.glassPoolB.x, Theme.glassPoolB.y, Theme.glassPoolB.z, 1)
    }
}
