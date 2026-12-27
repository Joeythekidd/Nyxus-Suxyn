pragma ComponentBehavior: Bound
// THE GLASS UNDER THIS SLAB (2026-11-28, owner: "bring back the detail: the five-layer glass
// depth, the edge lighting"). The five layers are drawn by PaneFine, CutRectFine, GlassEdgeFine and
// MirrorEdgeFine: the approved renders' own glass files (dithered ramps and colour pools, analytic
// anti-aliased edges). Until now this slab stood on the shared Pane / CutRect / GlassEdge /
// MirrorEdge, which do NOT carry that work (it was built on 2026-11-27 and never shipped; those
// files and their shaders are also loaded by the bar and the lock screen, which this build may not
// touch). Measured on the clock widget over the same wallpaper: 0.31 % from the approved render
// with the Fine files; visible rings of light in the colour pools without them. Every redesigned
// surface stands on this slab, so every one of them now has the approved glass. See CutRectFine.qml.

// Nyxus Suxyn — THE CANONICAL FLOATING SLAB (redesign build phase, 2026-11-28).
//
// This is SetSlab.qml with the CANONICAL WIDGET MATERIAL as parameters
// (REDESIGN/MATERIAL_REFERENCE.md, LAYOUT_GRAMMAR.md 1b/1c): edge glaze 1.0 /
// edging 0.85 / bleed 1.0, mirror depth 10 strength 0.46, a floor that is a
// switch (`floorOn`) at ONE alpha (`floorAlpha` 0.90), plus one `floorData`
// slot between floor and paint. It is the approved mockup's StartSlab.qml,
// ported as-is; the only change is that the swell ramp reads
// Theme.swellGround* directly (the mockup read it through a preview-only
// override whose default IS that ramp).
//
// WHY A SECOND FILE AND NOT AN EDIT TO SetSlab.qml: Lock.qml and Bar.qml
// instantiate SetSlab, and the lock screen and the bar are outside this
// redesign and must never be touched. Changing SetSlab's edge/mirror values
// would restyle both. So the canonical material lands here, the Start card
// builds on it, and each later floating surface moves onto it in its own
// pass. When every in-scope user has moved, the two files can be reconciled
// - with the owner's OK, since that step does touch a file the lock loads.
//
// ── the original SetSlab header follows, unchanged ─────────────────────────
// Nyxus Suxyn — THE SETTINGS SLAB. One material, and it is OPAQUE. TRK-3310.
//
// ══ why this file exists ═══════════════════════════════════════════════════
// Owner, 2026-08-28, looking at the merged Settings redesign on TTY1: *"it
// gets real see through especially on top of other things"*, and, sending a
// full-size capture of his own desktop widgets, *"this is how it all should
// look"*.
//
// Both sentences are about one defect and this component is the fix. Before
// it, four files each rolled their own card face — the Settings window body,
// `SetCard`, the utility hub's slabs and the notifications flyout's — and
// every one of them was built on ALPHA. A translucent card is invisible as a
// defect on a black wallpaper, which is the only place the desktop widgets
// are ever seen, and obvious the moment a Settings window is dragged over a
// terminal. MEASURED on his own capture
// (`nyxus-mockups-2026-08-27/CURRENT-settings-too-transparent.png`): terminal
// text and the desktop clock read straight THROUGH the window body.
//
// ══ THE RECIPE IS STILL TWO LAYERS. THAT IS THE POINT ══════════════════════
// The obvious fix is wrong and the app lane has already proved it on the GTK
// side: replacing the stack with ONE flat fill of the composited result
// cannot blend, so every edge, glaze and swell in the material dies with it.
// So this keeps the widgets' exact stack and puts an OPAQUE FLOOR under it:
//
//   0 · `Theme.keepElevated`  #071318   an opaque Rectangle. NEW. This is the
//                                   whole fix — nothing behind the slab can
//                                   reach the eye, whatever is behind it.
//   1 · `Theme.panelMid`  α 0.34    Start's paint (`Launcher.qml` Pane
//                                   `id: card`), unchanged.
//   2 · `swellGround`     0.84 / 0.89 / 0.93   the ramp, unchanged.
//   3 · `GlassEdge`       body: 0   turning `body` on is the documented
//                                   "dark box on the wallpaper" failure
//                                   (WIP-259) and it stays off.
//   4 · `glacier[4]`      #4f7fa6   a 1 px seam, the rung's allowed role.
//
// ══ THE ARITHMETIC, so the claim is not a hope ═════════════════════════════
// `elevated` #071318 is (0.0275, 0.0745, 0.0941). Compositing 1 over 0:
//
//   panelMid  0.34·(0.010,0.026,0.034) + 0.66·elevated
//             = (0.02155, 0.05801, 0.07367)
//
// then the swell over that:
//
//   crown  0.84·(0.006,0.014,0.020) + 0.16·(above) = (0.0085,0.0210,0.0286)
//                                                  → #020507
//   foot   0.93·(0.004,0.008,0.014) + 0.07·(above) = (0.0052,0.0115,0.0182)
//                                                  → #010305
//
// and the owner's reference capture
// (`REFERENCE-this-is-how-it-should-look.png`) measures the widget card
// interior at **#020306 … #030e14** and its meter groove at **#04090a**.
// Same colour as before the fix — and now 0% transmittance where the old
// stack passed 0.66 × 0.16 ≈ **10.6%** of whatever was behind it.
//
// BEFORE / AFTER, for the property the claim names (backdrop transmittance
// through a Settings surface, at the crown):  **10.6% → 0.0%**.
//
// ══ what this is NOT ═══════════════════════════════════════════════════════
// Not a new token. `Theme.keepElevated`, `Theme.panelMid` and the three
// `swellGround` stops are exactly the values already in `Theme.qml`; nothing
// here invents a colour, lightens `elevated`, or introduces a second hue.
//
// ══ ONE WINDOW (TRK-3260) ══════════════════════════════════════════════════
// This is a plain `Item`. It declares no `Window`, no `PanelWindow` and no
// `FloatingWindow`, and every use of it is a child of the Settings window's
// own surface. The v1 redesign crashed the owner's shell five times with
// `QQuickItem: Cannot use same item on different windows at the same time`
// because its side panels were layer surfaces — separate windows — sharing
// items with the Settings window. Nothing in this file or its consumers can
// re-make that: there is only ever one window in play.
import QtQuick

Item {
    id: slab

    property int cornerRadius: Theme.r2
    // one-glass-builder-1212: a panel that is square where it meets a screen edge (pull-down, task view) names its
    // free corners here. Each defaults to cornerRadius, so every existing user draws exactly what it drew.
    property int radiusTL: cornerRadius
    property int radiusTR: cornerRadius
    property int radiusBR: cornerRadius
    property int radiusBL: cornerRadius
    // A panel whose SQUARE side is on screen (task view: flush with the bottom edge) draws its floor and swell as plain
    // per-corner rectangles, so no rounded corner is cut out of a square one. false everywhere else: nothing changes.
    property bool plainCorners: false
    // The elevation the Pane rim is drawn at. 1 is a card inside a surface;
    // 2 is the surface itself.
    property int level: 1
    // Hover lifts the SAME rim rather than adding an outline — `Pane.qml`
    // §4.4, "never a blue outline".
    property bool lifted: false
    // one-glass-builder-1212: how far the rim is lit. Follows `lifted` (0.45) as it always did; a surface with a stronger
    // "this one is active" state (the window bars) names its own level.
    property real focusLevel: lifted ? 0.45 : 0
    // A slab that is the window's own body wants no seam of its own; a card
    // sitting on that body does.
    property bool seam: true

    // ── THE FLOOR'S RUNG · TRK-3745 ──────────────────────────────────────
    // Owner, 2026-09-06, on his own screenshots: *"i dont want it looking like
    // one solid colors it needs deffition"*, and *"create the look in those
    // places with different layers and shaders to get different looks like how
    // i did with the widgets but keep the widget look the main"*.
    //
    // THE DEFECT THIS PARAMETER FIXES, MEASURED. `docs/DESIGN_DEPTH_2026-09-06`
    // rule 1 says a raised surface must be visibly raised, and the build ships
    // three rungs for it: void #020506, surface #040b0e, elevated #071318.
    // Settings was using TWO of them. Its window body's floor was `elevated`
    // and every `SetCard`'s floor is also `elevated`, so a card and the panel
    // it sits on differed by **ΔRGB (0,0,0)** — the eye has nothing to
    // separate them with and reads one sheet with lines drawn on it, which is
    // exactly the diagnosis he made of Monitor.
    //
    // ⚠ THIS IS A PARAMETER ON THE ONE MATERIAL, NOT A SECOND MATERIAL. The
    // stack above is untouched: same Pane, same swell, same GlassEdge, same
    // MirrorEdge, same seam. Only the rung the whole thing composites against
    // moves. Hand-rolling a second card face is the failure this component was
    // created to end (four files each with their own recipe, WIP-259's dark
    // card on a dark card, TRK-3275's duplicated `.card`), and varying a dial
    // is the documented alternative — the bar does exactly this with
    // `GlassEdge`'s glaze/edging/bleed.
    //
    // ⚠ IT IS NOT DERIVED FROM `level`, DELIBERATELY. `level` is the Pane rim's
    // elevation and Settings' hub tiles animate it on hover
    // (`level: hovered ? 2 : 1`). Binding the floor to it would DARKEN a tile
    // as the pointer arrives, which is backwards, so the two are separate
    // knobs and a caller says which it means.
    //
    // Default `Theme.keepElevated` — a card. A surface that CONTAINS cards passes
    // `Theme.keepSurface`, and the window under both stays `Theme.keepVoid_`.
    //
    // BEFORE / AFTER for the property the claim names (the value step between a
    // Settings card and the panel it sits on):  **ΔRGB (0,0,0) → (3,8,10)**.
    property color ground: Theme.keepElevated
    // CANONICAL WIDGET MATERIAL (REDESIGN/MATERIAL_REFERENCE.md): edge/mirror = Widgets.qml:812-838. floorOn: floating surfaces true, desktop-level false.
    property bool floorOn: false
    // FLOOR OPACITY: ONE VALUE, ONE PLACE (same text as SetSlab). Every floating surface inherits this; none may set its own.
    // 0.90 chosen by MEASUREMENT (owner 2026-11-28; shots/FxFloorAlpha-*.png): contrast stays >= 8.8:1 at every alpha, so GHOSTING decides:
    // +0.7 counts over solid at 0.90 (not visible), +2.3 at 0.80 (visible). Escalation if ghosting is reported in daily use: 0.95.
    // Never fix ghosting by darkening one surface. Widgets set floorOn:false, which makes it irrelevant to them. LAYOUT_GRAMMAR.md 1c.
    property real floorAlpha: 0.98      // THIS slab's own ground. Floating surfaces
                                       // (Start, flyout, menus, toasts, OSDs, dialogs,
                                       // power menu) override with Theme.floorAlpha
                                       // 0.95 - owner 2026-11-28: the 0.95 floor is for
                                       // floating surfaces ONLY. Widgets stay floorless
                                       // and Settings keeps its own ground.
    property real edgeGlaze: 1.0
    property real edgeEdging: 0.85
    property real edgeBleed: 1.0
    // T-0182 (the owner, 12-23, with a picture of the glass planet: "the glass is suppose to look like this"): the planet is this
    // glass without the plum body, so the body is drawn only with glass_rich; glass_tone keeps the switches and tracks.
    property bool rich: Theme.glassRich
    // readable-dark-1212: how far its plum pools reach (SeptGlassEdge.richGain). corners-1218: a card's default is
    // Theme.glassCornerGain (it was 1.0); a large panel still passes its own (Theme.rdGlassGain).
    property real richGain: Theme.glassCornerGain
    property real mirrorDepth: 10
    property real mirrorStrength: 0.46
    // one-surface-1212: the Pane's bloom at rest, passed through. false (as it always was here) for every floating surface;
    // the desktop widget card, which now stands on this slab instead of its own copy of these layers, passes true (its
    // Sept card always had it). No value in the recipe changed: every existing user draws exactly what it drew.
    property bool bloomAtRest: false

    property alias floorData: floorSlot.data
    default property alias content: inner.data

    // ── 0 · THE OPAQUE FLOOR ────────────────────────────────────────────
    // `Theme.keepElevated` carries no alpha. Everything above it is the widgets'
    // own translucent stack, blending against this instead of against the
    // terminal behind the window.
    // ⚠ CutRect, NOT Rectangle, and the reason is the chamfer. This floor is
    // OPAQUE and sits UNDER the Pane, so if it stayed a rounded Rectangle
    // while the Pane cut its corners, the floor would show through the
    // triangle the cut removes — an opaque notch at every corner of every
    // card. At cut 0 it draws exactly what the Rectangle drew (measured to
    // ZERO differing pixels, scripts/verify-cutrect.py).
    Rectangle {
        visible: slab.floorOn && slab.plainCorners
        anchors.fill: parent
        topLeftRadius: slab.radiusTL; topRightRadius: slab.radiusTR
        bottomRightRadius: slab.radiusBR; bottomLeftRadius: slab.radiusBL
        color: Qt.rgba(slab.ground.r, slab.ground.g, slab.ground.b, slab.floorAlpha)
    }
    CutRectFine {
        visible: slab.floorOn && !slab.plainCorners
        anchors.fill: parent
        radius: slab.cornerRadius
        // `slab.ground`, defaulting to Theme.keepElevated — see its declaration.
        // Still one rung of the shipped ladder, still carrying no alpha, so
        // the 10.6% → 0.0% transmittance result above is unchanged whichever
        // rung a caller names.
        color: Qt.rgba(slab.ground.r, slab.ground.g, slab.ground.b, slab.floorAlpha)
    }

    // PREVIEW-ONLY EXTENSION (not in live SetSlab): a slot BETWEEN the floor and the paint,
    // so a surface can put the sky crop where Launcher.qml puts it (under Pane, z -1) while
    // still getting the other four layers from the one component.
    Item { id: floorSlot; anchors.fill: parent }

    // ── 1 · Start's paint ───────────────────────────────────────────────
    SeptPane {
        id: ground
        bloomAtRest: slab.bloomAtRest   // default false: Sept Launcher/flyout rule (TRK-3651): no outer glow at rest; the corners of a clipped window must not carry bloom
        anchors.fill: parent
        elevation: slab.level
        radius: slab.cornerRadius
        radiusTL: slab.radiusTL; radiusTR: slab.radiusTR
        radiusBR: slab.radiusBR; radiusBL: slab.radiusBL
        fill: Theme.panelMid
        focusLevel: slab.focusLevel
        Behavior on focusLevel { NumberAnimation { duration: Theme.durQuick } }

        // ── 2 · the widgets' swell, unchanged ───────────────────────────
        // ⚠ The swell is the layer that MOST needs cutting, because it is
        // ABOVE the Pane: a rounded gradient here paints straight over the
        // cut corner, so the chamfer would not merely be missed, it would be
        // erased on every card in the build.
        Rectangle {
            visible: slab.plainCorners
            anchors.fill: parent
            topLeftRadius: slab.radiusTL; topRightRadius: slab.radiusTR
            bottomRightRadius: slab.radiusBR; bottomLeftRadius: slab.radiusBL
            gradient: Gradient {
                GradientStop { position: 0.00; color: Theme.swellGroundTop }
                GradientStop { position: 0.50; color: Theme.swellGroundMid }
                GradientStop { position: 1.00; color: Theme.swellGroundFoot }
            }
        }
        SeptCutRect {
            visible: !slab.plainCorners
            anchors.fill: parent
            radius: slab.cornerRadius
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }

        // ── 3 · the edge ────────────────────────────────────────────────
        // `body: 0`. A GlassEdge body stacked on a surface that already has
        // one reads as a dark card on a dark card, and that failure is in
        // this build's history once already (WIP-259).
        SeptGlassEdge {
            anchors.fill: parent
            radiusTL: slab.radiusTL; radiusTR: slab.radiusTR
            radiusBR: slab.radiusBR; radiusBL: slab.radiusBL
            body: 0
            wash: 0
            glaze: slab.edgeGlaze
            edging: slab.edgeEdging
            bleed: slab.edgeBleed
            rich: slab.rich
            richGain: slab.richGain
            Behavior on glaze { NumberAnimation { duration: Theme.durQuick } }
            Behavior on edging { NumberAnimation { duration: Theme.durQuick } }
        }

        SeptMirrorEdge {
            radiusTL: slab.radiusTL; radiusTR: slab.radiusTR
            radiusBR: slab.radiusBR; radiusBL: slab.radiusBL
            depth: slab.mirrorDepth
            strength: slab.mirrorStrength
            Behavior on strength { NumberAnimation { duration: Theme.durQuick } }
        }
    }

    // ── 4 · the seam ────────────────────────────────────────────────────
    // 1 px, glacier[4] — the rung whose own token says hairlines only, never
    // a fill. The reference capture measures a widget card's left edge at
    // #0b0d0f…#14191c, which is this rung at low alpha over the ground.
    // ⚠ The seam is the CARD'S OUTLINE — the one line the eye follows around
    // the corner — so a rounded hairline over a cut card is the "dark spur"
    // failure DESIGN_LANGUAGE_NYXUS_GLASS rule 3 names, drawn in the most
    // visible place available. CutRect strokes it inset by half the width, so
    // at cut 0 it lands on the same pixels the Rectangle border did (7
    // differing px on the straight runs, measured).
    CutRectFine {
        anchors.fill: parent
        visible: slab.seam
        radius: slab.cornerRadius
        color: "transparent"
        poolPick: Theme.glassSeamPick
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(Theme.rose ? Theme.keepUiSeam : Theme.lookSeam,   // 12-10 the owner: bar/Start/flyout edges match the widget cards (graphite, not glacier blue)
                                  slab.lifted ? 0.85
                                  : (Theme.lookMagma ? 0.62 : 0.45))
        Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
    }

    Item { id: inner; anchors.fill: parent }
}
