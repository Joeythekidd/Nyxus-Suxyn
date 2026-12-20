import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland

// ── the Swell ────────────────────────────────────────────────────────
SeptPane {
    id: card
    required property var root
    required property var clock
    required property var gemCap
    property alias search: stSearch.search
    // WIP-252: the window stays mapped forever; the CARD is what goes
    // away. Item-level visibility inside a live window is ordinary QML —
    // no scene-graph teardown, no posted-event race. The linger keeps it
    // visible through the sink animation so the fade completes on screen.
    // Build phase 2026-11-28: this card is CLASSIC only now; Daily is `dcard`, below.
    visible: root.contentShown && !root.daily
    anchors { left: parent.left; bottom: parent.bottom }
    anchors.bottomMargin: Theme.bloomPad
    width: root.swellWidth
    height: root.swellHeight
    clip: true
    elevation: 2
    // TRK-3651 — widgets have no outer bloom; a 20 px ramp here was the
    // extra "layer" on Start that the chips never drew.
    bloomAtRest: false
    // The start menu is glass, at the bar's density. It was
    // `glassFillStrong` (0.66) — a black slab with a rim, which is exactly
    // what the owner photographed and rejected. `surfaceMid` is the bar's
    // own body; the GlassEdge's Glaze below supplies the depth the bar
    // gets from its gradient. Theme.qml § THE MATERIAL FORMULA.
    fill: Theme.panelMid   // TRK-1812
    // ── ALL FOUR CORNERS, ONE RADIUS (WIP-335) ──────────────────────────
    // Owner, 2026-08-11, looking at the live menu: "the corners around the
    // edges of the start menu, they look like there sharp and then round
    // both — we need to fix that."
    //
    // It was `r0` on three corners and `r3` on the top-right only, on the
    // reasoning that top-right is "the only corner that faces open space".
    // That reasoning describes a panel welded into the screen corner, and
    // this is not one: the swell floats clear of the right half of the
    // display and stands off the bar, so its bottom-right and top-left sit
    // over wallpaper too. One square corner beside one round one is what
    // reads as unfinished — the eye sees the mix, not the logic.
    //
    // The reference language the owner set for this build is a fully
    // rounded floating card, and the rest of the shell already follows it
    // (Pane, tiles, pills, toasts, flyouts). This is the last surface that
    // did not. All three layers below — body, GlassEdge rim and the
    // ReactiveEdge border — carry the same four values, or the rim traces
    // a different outline than the body it is meant to edge.
    radiusTL: Theme.r3
    radiusTR: Theme.r3
    radiusBR: Theme.r3
    radiusBL: Theme.r3

    // TRK-3082: Start is Overlay over windows. Same sky crop as the
    // chips so the glass mixes plum the way they do. z -1 is behind
    // Pane's fill shader. Owner 20:18 left this file alone because the
    // stack already matched; the mix still needs the sky underneath.
    SkyBehind {
        z: -1
        anchors.fill: parent
        live: false                // Direction A floor mode "token": no sky crop.
        visible: false             // The COMPONENT is untouched - the bar and
                                   // widget lanes still use it. This one surface
                                   // just no longer uses it as its floor.
        paneScreenX: Theme.s7 + card.x
        paneScreenY: (root.screen ? root.screen.height : 800)
                     - (Theme.chromeH - Theme.bloomPad + root.barGap)
                     - root.implicitHeight + card.y
        screenW: root.screen ? root.screen.width : 1280
        screenH: root.screen ? root.screen.height : 800
        radius: Theme.r3
    }

    // Direction A, floor mode "token" (owner-approved option a): an opaque
    // ground of Theme.elevated at Theme.floorAlpha, NO sky crop. This is what
    // stops the wallpaper brushing through the panel. z:-1 puts it under every
    // painted layer. Widgets keep the no-floor canon; floating surfaces do not.
    // Daily's own card (`dcard`, below) takes the same floor from StartSlab.
    SurfaceFloor { cornerRadius: Theme.r3 }

    // The rise is a TRANSFORM, not a `y` binding. `y` participates in
    // the window's implicit size, so animating it makes the surface
    // resize the window that sizes the surface — Qt calls that a binding
    // loop and re-evaluates it every frame for nothing.
    transform: Translate {
        y: Bus.launcherOpen ? 0 : root.swellHeight
        Behavior on y {
            NumberAnimation {
                id: openAnim
                duration: Bus.launcherOpen ? Theme.durRise : Theme.durSink
                easing.type: Easing.Bezier
                easing.bezierCurve: Bus.launcherOpen ? Theme.curveRise : Theme.curveSink
            }
        }
    }
    opacity: Bus.launcherOpen ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

    // GlassEdge / MirrorEdge / the glacier[4] seam sit AFTER the living
    // paint, same as SidePanel: the paint is the body, the edge is the
    // pane. Swell ground is the next child — under the paint (WIP-265).

    // ── the living paint (see Bar.qml for the contract) ──────────────
    // THE WHOLE CARD, and it answers your hand anywhere on it.
    //
    // 2026-08-09, the owner, looking at the open menu on the live screen:
    //   "you can kind of faintly see the liquid swirls — I want to be able
    //    to see them like I do on the bottom bar, but make it so anywhere
    //    you move your mouse in the start menu the swirls activate, not
    //    just the bottom of the start menu."
    //
    // That supersedes the base-only paint this block used to hold, and the
    // reasoning it carried ("a page of labels does not want a light show
    // behind it"). It was not wrong about the risk — it was wrong about
    // where legibility comes from. A 96 px strip at opacity 0.26 under a
    // 0.52→0.80 veil is not a quiet light, it is an invisible one: the
    // owner could not see the build's own signature on its most-opened
    // surface. Legibility is now bought where HORIZON says to buy it —
    // locally, under the type, from the cards' own bodies and the
    // masthead's veil — instead of by dimming the paint to nothing.
    //
    // Brightness is the BAR's, exactly, because "like the bottom bar" is a
    // measurement and not a mood: opacity 0.85, exposure 1.45, bloom 0.80,
    // introStrength 0.55. See Bar.qml § brightness for why these three
    // move together — dye saturation, not gain, is what kills filaments.
    //
    // ── the Swell body, MOVED UNDER THE PAINT (WIP-265) ──────────
    // Identical change and identical reasoning to SidePanel.qml — see
    // the block above its swirl Loader. `GlassEdge` draws ABOVE this
    // Loader, so WIP-259's `body: 1` was darkening the living paint
    // rather than the window behind the card, which is both why the
    // Start Menu's paint went flat AND why a terminal was still legible
    // straight across the app grid. Density comes from
    // `Theme § THE SWELL GROUND`, denser than WIP-259's over-the-paint
    // numbers because underneath it is the only thing doing the job.
    SeptCutRect {
        anchors.fill: parent
        radius: Theme.r3
        gradTop:  Theme.swellGroundTop
        gradMid:  Theme.swellGroundMid
        gradFoot: Theme.swellGroundFoot
    }

    // ⚠ Loaded ON DEMAND — a ShaderEffectSource in a never-exposed
    // window segfaults the scene graph (see Flyout.qml).
    Loader {
        id: cardSwirl
        anchors.fill: parent
        // Owner 2026-09-10: Start was too plain vs the bar and the
        // widget chips. The 08-20 ISO lock (`active: false`) is lifted.
        // Gate on the pref AND on contentShown so the 30-layer
        // ShaderEffectSource chain tears down on close — a live solver
        // in a never-unmapped window (WIP-252) is the segfault this
        // Loader exists to prevent. contentShown holds through the
        // sink linger, then drops; the window itself stays mapped.
        active: Prefs.swirlEnabled && root.contentShown && !root.daily
        sourceComponent: Swirl {
            id: cardPaint
            intensity: Prefs.swirlIntensity
            // The card's own corner. Only the TR faces open space; the
            // other three sit flush to the screen edges, and the solver's
            // vignette has already faded the paint to nothing there, so
            // one radius for all four costs nothing visible.
            cornerRadius: Theme.r3
            // Fed from the Wake below, not from its own HoverHandler: the
            // paint must answer the pointer over the whole page including
            // the parts the tiles and the app list cover, and a handler
            // inside the Swirl would sit UNDER them and never see it.
            // interactive TRUE, and this is what fixes the paint
            // vanishing on its own. Swirl's `_stimulus` is
            // `interactive && hover.hovered`, so with it false the field
            // was awake ONLY for lingerMs (12 s) after the last feedAt().
            // Open the menu, rest your hand, and twelve seconds later the
            // paint had decayed to nothing -- which is exactly what the
            // owner kept reporting: "working now", then "swirls are gone
            // again in the start menu". It was never the drift the second
            // time; it was the linger running out.
            // The Swirl fills the card exactly here (unlike the bar, whose
            // paint band is smaller than its chrome zone -- the reason
            // Bar.qml passes false), so its own HoverHandler covers the
            // right area. HoverHandler is passive and does not block, so
            // every tile, row and field keeps its own hover. The Wake
            // below still feeds position; both write the same _pxCur, so
            // there is no double dye -- one stroke per frame either way.
            interactive: true
            playIntroOnLoad: true
            alwaysAlive: true
            batterySaver: false
            restOpacity: 1.0
            maxStepHz: Theme.qualityCfg.bar_hz          // 72 on the full tier
            // Exact bar recipe (BarSeam.qml). impulseRadius is a fraction
            // of THIS item's height, so the bar's 0.10 is ~17 px on a
            // 168 px strip and ~58 px on Start — that is why the first
            // port looked huge. Scale to the bar's paint height so a
            // strand is the same number of pixels here as on the bar.
            paintMode: Theme.lookMagma
                ? "paint"
                : Prefs.swirlMode
            ramp: PaintMood.ramp
            introStrength: 0.55
            // TRK-4146 — this was a flat `0.85`, inherited from BarSeam
            // where the swirl IS the subject: a 168 px strip with nothing
            // on top of it. Start is not that. Here it is a backdrop with
            // twenty tiles and twenty labels over it, and at 0.85 the dye
            // stopped being atmosphere and became weather -- the owner's
            // screenshot has a tan plume lying across the app grid with
            // "Gen Studio", "Media" and "Video" reading through it. A
            // backdrop that you have to read around is not a backdrop.
            // MAGMA takes the bigger cut because its dye is opaque where
            // the glacier ramp is a dark wash that never fought the text.
            opacity: Theme.lookMagma ? 0.34 : 0.72
            exposure: 0.92
            // Same TRK — 1.22 through the ember ramp's thin middle came
            // out khaki, not ember. The mid-stops are the least-used rungs
            // of the ladder, so the plume lands in the one region the
            // palette never tuned. Pushing saturation pulls it back to
            // fire; the real repair is the ramp's middle, not this knob.
            saturation: Theme.lookMagma ? 1.45 : 1.0
            sheen: Theme.lookMagma ? 0.35 : 0.18
            injectGain: Theme.lookMagma ? 0.70 : 0.38
            sweepLo: 0
            sweepHi: 1.0
            sweepGamma: Theme.lookMagma ? 1.35 : 1.0
            impulseRadius: (Theme.lookMagma ? 0.10 : 0.15)
                           * Theme.paintH / Math.max(height, Theme.paintH)
            curlAmp: Theme.lookMagma ? 0.64 : 1.55
            force: 5600
            decayRate: 0.36
            ambientAmp: 0.86
            ambientVortex: 0.90
            ambientCurrentX: 0.042
            ambientCurrentY: 0.032
            ambientEvenSweep: true
            // TRK-4146 — ambient dye is what builds the standing plume
            // between pointer strokes; trimmed under MAGMA so the cloud
            // thins instead of pooling over the grid.
            ambientDye: Theme.lookMagma ? 0.30 : 0.48
            velocityDecay: 0.12
            pointerForceMul: 1.21
            simShort: 96
            bloom: Theme.lookMagma ? 0.80 : 0.45
            audioBass: Beat.bass
            audioMid: Beat.mid
            audioHigh: Beat.high
            audioPulse: Beat.pulse
            audioKick: Beat.kick
            audioDrive: 4.5
            audioDyeKick: 1.6
            musicActive: Beat.hot
        }
    }

    // ── the Wake · the paint answers your hand anywhere on the page ──
    // The bar's Wake (Bar.qml § the Wake), lifted onto the Swell. Same
    // contract: only feed on REAL movement, because `pointChanged` also
    // fires for velocity decay and for frame callbacks, and feeding a
    // stationary pointer 60 times a second holds the solver awake forever
    // for nothing.
    //
    // A HoverHandler and not a MouseArea, and it lives on the Swell rather
    // than over the content: a HoverHandler is passive, so every tile,
    // row, scrollbar and the stSearch.search field keep their clicks and their own
    // hover states. This only watches.
    property real _wakeX: -1
    property real _wakeY: -1
    // An untyped handle on the loaded Swirl, and the type matters.
    // Loader.item is declared QObject, so a direct feedAt() through it
    // trips the linter's missing-property check — the same warning class
    // as the undefined binding that shipped the unusable 2026.08.07 ISO.
    // The obvious silencer, a cast to Swirl, resolved to NULL at runtime
    // and killed the Wake outright (WIP-216). A var is untyped, so member
    // lookup is dynamic: nothing to warn about, and nothing to null.
    // A `var`, deliberately, and NOT `cardSwirl.item as Swirl`.
    // The cast was the previous attempt at silencing qmllint and it
    // returned null at runtime, which killed the Wake outright: the paint
    // still loaded and still ran its intro, but nothing fed it, so a few
    // seconds after opening the menu the field decayed and the owner
    // reported 'start menu still has no swirls'. It was not the drift
    // that time; it was this line.
    // `var` is untyped, so member lookup is dynamic — qmllint raises no
    // missing-property warning on it, and the call cannot be nulled by a
    // cast that does not resolve.
    property var paint: cardSwirl.item
    HoverHandler {
        id: cardWake
        onHoveredChanged: if (!hovered) { card._wakeX = -1; card._wakeY = -1; }
        onPointChanged: {
            if (!hovered || !Prefs.swirlEnabled || !card.paint)
                return;
            var px = point.position.x;
            var py = point.position.y;
            if (Math.abs(px - card._wakeX) < 1.0 && Math.abs(py - card._wakeY) < 1.0)
                return;
            card._wakeX = px;
            card._wakeY = py;
            // Straight through, both axes. The bar has to compress y into
            // 0.14–0.46 because half its paint item hangs off the bottom of
            // the screen; this one fills its card exactly, so the pointer's
            // position IS the stroke's position and the paint gathers under
            // your hand wherever it is.
            card.paint.feedAt(px / Math.max(card.width, 1),
                              py / Math.max(card.height, 1));
        }
    }

    // The glass sits ON the paint: Lip / Sheen / Glaze from the one
    // component the bar and the widget chips use. body 0 — density is
    // the swellGround under the swirl, not a second darkener over it
    // (WIP-259 / WIP-265). wash 0 — TRK-3056, no extra crown strip.
    SeptGlassEdge {
        rich: false   // richglass-1212: this host paints its own state or art under the edge
        anchors.fill: parent
        radiusTL: Theme.r3
        radiusTR: Theme.r3
        radiusBR: Theme.r3
        radiusBL: Theme.r3
        body: 0
        wash: 0
        edging: 0.85
    }

    ReactiveEdge {
        livingEdgeEnabled: false   // owner 2026-09-07: not the Start menu
        haloAtRest: false
        radiusTL: Theme.r3
        radiusTR: Theme.r3
        radiusBR: Theme.r3
        radiusBL: Theme.r3
    }

    SeptMirrorEdge {
        radiusTL: Theme.r3; radiusTR: Theme.r3
        radiusBR: Theme.r3; radiusBL: Theme.r3
        depth: 10
        strength: 0.58
    }

    // 1 px glacier[4] — WidgetChip / SetSlab seam. CutRect so a chamfer
    // cannot leave a rounded spur on a cut card.
    SeptCutRect {
        anchors.fill: parent
        radius: Theme.r3
        color: "transparent"
        borderWidth: Theme.lookOutlineW
        borderColor: Theme.soften(Theme.seamInk, 0.45)
    }

    // Colour may move; legibility may not (accent.json _swirl rule 5).
    //
    // The veil that used to live here was 96 px tall and ran to 0.80 —
    // it existed to bury a paint that was already invisible. What the
    // page actually needs is the opposite shape: nothing across the body,
    // where the paint is the subject and the cards carry their own fills,
    // and a soft gather at the very base where the app-list rows are
    // unboxed type sitting directly on the paint.
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 132
        visible: Prefs.swirlEnabled
        // Same corner discipline as the card: r3 on all four corners,
        // and nothing clips to it, so a square gather would stand proud
        // of the rounded rim at both bottom corners.
        bottomLeftRadius: Theme.r3
        bottomRightRadius: Theme.r3
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.shelfNone }
            GradientStop { position: 0.55; color: Theme.soften(Theme.void_, 0.22) }
            GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.46) }
        }
    }

    // ══ THE GLASS MATERIAL (WIP-787) ═════════════════════════════════
    // Owner 2026-08-19: the thing that MOVES around the EDGES when Start
    // opens. Component `GlassMaterial`; on-switch `focused`. Already here
    // — keep. Not GlassEdge (static lip), not MirrorEdge (static fall),
    // not ReactiveEdge (music/CPU colour, still at rest), not the card
    // Swirl (fills the face). Reuse recipe: GlassMaterial.qml § USE.
    // Position is the wiring: after those four, so the rim sits ON the
    // paint and UNDER the content (WIP-265).
    GlassMaterial {
        anchors.fill: parent
        // The Start Menu holds the Hyprland focus grab whenever it is open,
        // so open IS focused for this surface. Its unfocused state is a real
        // state and not a theoretical one — it is what the card wears while
        // it sinks — and the decouple is what plays during that.
        focused: Bus.launcherOpen
        // The SAME drift offset the card's own Swirl uses (0.0), so the
        // filament is the colour of the paint it is lying on rather than a
        // second, disagreeing colour. `driftCenter` wraps, so this reads the
        // shell-wide drift at this surface's own place in it.
        driftOffset: 0.0
        // GLOBAL LAYOUT COORDINATES, per `field.coordinate_space`. The
        // window is anchored bottom-left behind the bar's exclusive zone, so
        // the card's origin is x 0 and y the screen's height less the bar,
        // the bloom pad and the card itself. Approximate to within the bloom
        // pad, which at a field scale of ~380 px is far below the marbling's
        // own feature size — but it is an approximation and not a measured
        // origin, and it is written down as one.
        paneScreenX: 0
        paneScreenY: (root.screen ? root.screen.height : 800)
                     - Theme.chromeH - root.barGap - Theme.bloomPad - root.swellHeight
        screenW: root.screen ? root.screen.width : 1280
        screenH: root.screen ? root.screen.height : 800
        radiusTL: Theme.r3
        radiusTR: Theme.r3
        radiusBR: Theme.r3
        radiusBL: Theme.r3
    }


    // ══ CLASSIC · the Atrium (launcherStyle "classic") ═══════════════
    ColumnLayout {
        visible: !root.daily
        anchors.fill: parent
        // TRK-2910: the ONE frame — s6 vertical, s7 horizontal — the same
        // one Daily, the settings hub and every SetPage heading use. This
        // was s9 (32) at the sides against Daily's s6 in the same card and
        // s7 top and bottom: **1040 − 64 = 976 of content, now 1040 − 40 =
        // 1000 (+24), and 760 − 40 = 720 tall, now 728 (+8)**. The +24
        // lands in the app column below, which now fills.
        anchors.leftMargin: Theme.s7
        anchors.rightMargin: Theme.s7
        anchors.topMargin: Theme.s6
        anchors.bottomMargin: Theme.s6
        spacing: Theme.s6

        // >> Masthead: start/StMasthead.qml
        StMasthead { id: stMasthead; root: card.root }

        // >> SearchBar: start/StSearchBar.qml
        StSearchBar { id: stSearch; root: card.root }

        // ══ body · apps on the left, the machine on the right ════════
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s8

            // >> Apps: start/StApps.qml
            StApps { id: stApps; root: card.root; stSearch: stSearch }

            // >> Machine: start/StMachine.qml
            StMachine { id: stMachine; root: card.root; clock: card.clock; gemCap: card.gemCap; card: card }
        }
    }
}
