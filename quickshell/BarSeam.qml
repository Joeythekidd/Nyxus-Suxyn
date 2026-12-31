// Nyxus Suxyn — the bar's living paint, on its OWN layer.
//
// TRK-3085 · Owner 00:44: keep the glass (stars through the Shelf) AND
// see swirls. Same Qt surface cannot do both here: additive paint on
// `nyxus-bar` is discarded, opaque paint covers the stars.
//
// This window is Bottom, click-through, no exclusive zone. Declared
// AFTER Headliner in shell.qml so it sits UNDER the Top bar. The glass
// Shelf is still the bar. Not the Spill (owner: no swirls above the bar
// on the wallpaper).
//
// Owner 00:48: treat the tank as a black void. Widget chips already
// prove the compositor will keep additive dye when it sits on an
// opaque plate in the SAME window; a fully-transparent seam is
// discarded the same way the Line was on `nyxus-bar`. Hue-less black,
// not `Theme.keepVoid_` (00:13: that read as a coloured plate on the bar).
// The void covers Headliner in this 84 px strip so the dye has a dark
// to be bright against. Stars on the desktop stay; the glass is still
// the Top bar.
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import Quickshell.Io
import Quickshell.Hyprland
import "FogMusic.js" as FM
import "AwayRule.js" as Rule

PanelWindow {
    id: seam

    // -- TOP-EDGE DISSOLVE · owner 2026-11-29/30 (mock/bar-layered) ---------
    // The floor gradient already thins out of the wallpaper; the glass Pane and the Swirl paint still cut
    // HARD at chromeH, and that straight line is the edge the owner kept seeing. Both are now cut by one
    // eased mask: clear at the rim, solid from `edgeDissolve` px down, so the bar thins into the desktop
    // and the living swirl fades up through it. Eased, not linear (a ramp has a visible start; a visible
    // start is a line). Setting `bar_dissolve` (px, 0 = off, default 34).
    readonly property int edgeDissolve: Math.max(0, Math.min(60, parseInt(SettingsStore.stringValue("bar_dissolve", "34"))))

    anchors { left: true; right: true; bottom: true }
    // ── THE OPEN TOP · owner 2026-11-27 ──────────────────────────────────
    // "look like there's no top edge … swirl freely above and slowly fade
    // away as fog would in real life."
    //
    // THIS REVERSES TRK-3085's "no swirls above the bar on the wallpaper"
    // AND TRK-3396's "⛔ tried and rejected", and it is his own request that
    // does it, so both are answered here rather than quietly overruled.
    //
    //   · The Spill (shell.qml, removed 08-05) was a SECOND solver in a
    //     second window, fed the bar's input but not its fluid — "it cannot
    //     share the bar's dye texture". So what stood above the bar was a
    //     different field, at half resolution, and it read as a milky slab
    //     with a cut-off edge. This is not that. It is ONE field in ONE
    //     window: the paint above the rim is the paint that was below it a
    //     moment ago, and a filament crossing the edge is one filament.
    //   · TRK-3396's dissolve "faded into black, inside a bar whose top edge
    //     is still a hard line", and its own note said what it needed: "the
    //     BAND to extend past the bar's top edge so there is something to
    //     fade into". This window now extends past it, by `airH`, and what
    //     is up there is transparent — the fog is over the wallpaper.
    //
    // WHAT GROWS AND WHAT DOES NOT. The window and the Swirl grow upward by
    // `airH`. The bar does not: every layer of its material below is pinned
    // to the bottom `chromeH`, the exclusive zone lives on `nyxus-bar` and
    // is untouched, and this surface is still Bottom-layer with an empty
    // input mask — so the fog is BEHIND every window, cannot be clicked,
    // and a window that reaches down to the bar simply covers it.
    //
    // `bar_swirl_air` (Prefs.barSwirlAir) picks it:
    //   "off"   the bar as 1.0 shipped it: `airH` 0, the plain shaders
    //   "open"  the same paint, with the top open
    //   "fog"   the open top drawn by the living-fog renderer
    //   "bar"   THE BAR IS THE FOG (owner 2026-11-28, on seeing "fog":
    //           "like if the whole bottom bar was only those swirls with
    //           them still swirls … all the way across they stay full and
    //           swirling without seeing anything behind it to act as the
    //           bottom bar … without my bar behind it"). The tank is fed so
    //           it is full from end to end, the fog is drawn solid, its ends
    //           are not dimmed, and the plate fades out behind it.
    // Anything else is "off". The default is "open" (T-0211; it was "off"). With `bar_five_layer` on, also the default,
    // the card cuts the paint at the bar's edge, so nothing is drawn in the air above it (BarFiveLayer.qml).
    readonly property string airStyle: Prefs.barSwirlAir
    readonly property bool airBar: airStyle === "bar"
    // The paint's opacity when the music is NOT up (the long note at the paint's `opacity` says why each value).
    // Named once so the tiles fade WITH the paint: they see it through a texture, which carries none of the
    // paint item's own opacity (shell-idle-cost / aw-swirl-lag 2026-12-01).
    readonly property real paintRest: seam.airBar ? 1.0
        : (Theme.lookMagma ? 0.85
           : (seam.occluder ? 1.00
              : (seam.airOpen && !seam.airFog ? 0.40 : 0.45)))
    readonly property bool airOpen: airStyle === "open" || airStyle === "fog" || airBar
    readonly property bool airFog: airStyle === "fog" || airBar
    // "bar" wears the bar's own plum by default ("can you match the bars
    // plum colors"): the dye is Theme's pale-wine ramp and the shade is the
    // chrome's violet, both already in the palette. `bar_fog_tone: glacier`
    // keeps the pale-ice dye instead. MAGMA is always ember.
    //   0 fog · 1 bar, plum · 2 bar, glacier · 3 bar, magma · 4 fog, magma
    // `bar_fog_tone: alien` (default) = the plum fog painted in the Nyxus-Alien content palette:
    // plum #AA50D0 body, lavender #E69BF0 light, teal #20BBED underglow. Same renderer as plum (kind 1).
    // 12-10 the owner (notes "still orchid", no teal): the alien fog keeps its plum body #8a46b0; its key light is pearl (was
    // lavender #E69BF0, which lit the notes orchid) and its underglow/ambient dark plum (were teal #20BBED / #1B3A44).
    readonly property bool alienTone: Prefs.barFogTone === "alien"
    readonly property int fogKind: airBar ? (Theme.lookMagma ? 3 : (Prefs.barFogTone === "glacier" ? 2 : 1))
                                          : (Theme.lookMagma ? 4 : 0)
    // 126 px. The fog is tuned to be gone by 110 (`fogReach`) and the last
    // 30 under the lid absorb. Cost follows this number almost exactly —
    // measured on the Radeon 780M, per solver step: 1.60 ms today, 2.30 at
    // 84, 2.75 at 126, 3.38 at 168 — which is why it is not simply "a lot".
    readonly property int airH: airOpen && Prefs.swirlEnabled ? 126 : 0   // paint off: no air, just the glass bar
    // ── "bar": THE WHOLE BODY STANDS 26 px HIGHER ────────────────────────
    // Owner, on the first fog bar: "see you can still see my bar behind
    // it". He could, though the plate was already faded: the fog was solid
    // up to the tank's rim and thinner above it, and the tank's rim was the
    // bar's old top edge — so the bar's outline was still there, drawn in
    // fog. A change along the line where the bar used to end IS the bar.
    //
    // So in "bar" the tank is TRANSLATED up by `barLift` (moved, never
    // resized — Bar.qml's own rule for this item, and for its reason: the
    // field is fitted to the tank's shape). Its rim, and the rolling top
    // the swirl throws up from it, now sit that far above the old edge,
    // and the old edge is inside solid fog with nothing changing along it.
    readonly property int barLift: airBar && !fluidFog && Prefs.swirlEnabled ? 38 : 0   // fluid: the tank sits where the normal bar has it, so the glass stays the bar
    // THE FOG IS THE SWIRL FLUID (owner 2026-11-28 final direction, re-confirmed 2026-11-30): in "bar"
    // the fog keeps the Fog-bar design (no plate, edgeless top, inlay, lightning, alien tone, GlassBody
    // under it) but is SHADED like Living fog - the fluid's own density field, lit and filamented -
    // instead of the 11-28 section-B settings that flattened it into a washed, uniform bed
    // (handover/FOGBAR-vs-LIVINGFOG.md). `bar_fog_body: cloud` brings the section-B look back in one word.
    readonly property bool fluidFog: airBar && SettingsStore.stringValue("bar_fog_body", "fluid") !== "cloud"
    // Owner 2026-11-30 on the live screen: "you can't see the bar - this is just swirls ... INSIDE the bar
    // but with NO CEILING, so they flow up naturally and fade away". The fluid fills the tank whatever the
    // feed, so the bar is kept by GLASS, not by starving the fluid: the body is drawn a second time OVER
    // the paint at this opacity (glassVeil below). The swirls are then inside the glass - tinted and
    // deepened by it - and what rises out of the open top passes the body's own transparent top fade, so
    // there is no edge line. 0 = the swirls in front of the glass (the earlier look).
    readonly property real fluidVeil: Math.max(0, Math.min(1, parseFloat(SettingsStore.stringValue("bar_fog_veil", "0.6"))))
    // ── THE EDGE MELTS · owner 2026-11-28, looking at the open top ───────
    // "thats perfect how it rolls upwards like its real without hitting a
    // celing but i still see the line from the bar itself so is theres a way
    // to get rid of that so we only see the swirls itself so keep the bootom
    // full of swirls and have it swil as it is now"
    //
    // The line he means is not the paint's — that one is gone. It is the top
    // of the bar's own PLATE: the opaque card below ends in a straight edge,
    // and fog is translucent, so the edge reads through every wisp that
    // crosses it. Nothing done to the fluid can remove a line the fluid is
    // not drawing.
    //
    // So the plate fades out toward its top, over `edgeMelt` px, and reaches
    // nothing at the rim. Below that it is the card it was, at full
    // strength, which is what keeps the foot of the bar a bar and the icons
    // on a ground. The swirl is not touched by this at all: same field, same
    // settings — it is only what stands BEHIND it that lets go.
    //
    // ⚠ THIS IS THE ONE CHANGE HERE THAT EDITS THE LAYERED LOOK, and it is
    // his instruction that does it. It is therefore its own setting
    // (`bar_edge_melt`, px), it is 0 = the plate exactly as it was by
    // default, and it only takes effect while the top is open — a melted
    // plate under a swirl that still stops at the rim would just be a bar
    // with a missing top.
    //
    // A mask on the Pane's own layer, not a second set of gradients: the
    // five layers inside it (fill, ground, GlassEdge's bleed and lip, seam)
    // fade TOGETHER as one material, where fading each by hand would let
    // them part company on the way out. The floor Rectangle above already
    // runs clear at its top (its 09-07 gradient), so it needs nothing.
    readonly property int edgeMelt: (airOpen && !airBar)
        ? Math.max(0, Math.min(Theme.chromeH, Prefs.barEdgeMelt)) : 0
    implicitHeight: Theme.chromeH + seam.airH + seam.barLift
    // ── the widget column's cards, as a hole in the fog (BarGeo.col*, published by Widgets.qml) ──
    // In the paint item's own px: left/right of the cards, their bottom edge, and a soft fade.
    readonly property bool colHole: airOpen && BarGeo.colOn && BarGeo.colScreen === seam.screen
    readonly property real colHoleFade: 28
    readonly property vector4d colHoleRect: {
        const r = seam.width - BarGeo.colRight, l = r - BarGeo.colW;
        // paint.x/y are relative to the paint's PARENT: the window normally, the five-layer card's dock when bar_five_layer is on
        // (the dock sits at fiveLoader.x/y in the window), so the window-px hole is shifted back by that offset.
        const ox = fiveLoader.item ? fiveLoader.x : 0, oy = fiveLoader.item ? fiveLoader.y : 0;
        return Qt.vector4d(l - (paint.x + ox), r - (paint.x + ox), (seam.height - BarGeo.colBottom) - (paint.y + oy), seam.colHoleFade);
    }
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"

    // ── WHEN NOBODY CAN SEE THE BAR, THE FOG STOPS (bar-fog-perf 2026-12-01) ──
    // The bar's fog never sleeps (`alwaysAlive`), so it has to be told when it is out of sight:
    //   locked      the session lock is up (shell.qml passes Lock's own `locked`)
    //   fullscreen  a TRUE-fullscreen window (Hyprland mode 2, not maximise = mode 1, which keeps
    //               the bar) is the active window on this monitor: it covers Bottom and Top layers
    //   stalled     the window stopped presenting frames (blanked output, VT switch, no frame
    //               callbacks): Swirl.stallGate, which counts frames instead of guessing
    // While any holds, the solver, the display pass and every layer that samples it are idle and
    // the last frame stays; it carries on from there the moment the bar can be seen again.
    property bool locked: false
    readonly property var _hlMonitor: Hyprland.monitorFor(seam.screen)
    readonly property var _topIpc: {
        const t = Hyprland.activeToplevel;
        return (t && t.lastIpcObject) ? t.lastIpcObject : null;
    }
    readonly property bool fullscreenOver: !!(seam._topIpc && seam._hlMonitor
                                              && seam._topIpc.monitor === seam._hlMonitor.id
                                              && (seam._topIpc.fullscreen & 2) !== 0)
    Timer { id: fsRefresh; interval: 40; repeat: false; onTriggered: Hyprland.refreshToplevels() }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            if (n === "fullscreen" || n === "openwindow" || n === "closewindow"
                || n === "activewindowv2" || n === "workspacev2" || n === "monitorfocus")
                fsRefresh.restart();
        }
    }
    // music mode (owner pick 2026-12-01, option 2): while the analyser is up the paint fades out in every style;
    // once it is fully out the solver stops stepping (no work for a fog nobody sees) and the moment the music
    // goes down it runs again, so the fade back in is the living fog, not a frozen frame.
    readonly property bool musicFaded: Bus.barMusicUp && paint.opacity <= 0.001
    // away (Q-002b, owner decision #28): after 5 min with no keyboard/mouse input and no audible music
    // (AwayWatch.away) the fog holds still on the frame it is showing: no fade, no blank, no jump (restOpacity is 1, so a held paint keeps full opacity). Nothing
    // steps, no frame is asked for, no layer re-renders. Any input or music starting lifts it in the same
    // turn and the solver carries on from that frame with its own clock (sim time does not advance while
    // held, so the stirrers and the dye pick up exactly where they stopped). Switch: bar_fog_away_pause.
    readonly property bool fogHeld: Rule.fogHeld(seam.locked, seam.fullscreenOver, seam.musicFaded,
                                                 Prefs.barFogAwayPause, AwayWatch.away)
    readonly property var _noSpectrum: []
    // TRK-4214: shell.log's BarSeam loops pointed at the shell.qml delegate
    // lines because this component wrote `onHdmiScreen` from `seam.screen`
    // during creation while `visible` was bound to that same flag. Eligibility
    // is now owned by shell.qml's Variants model, before this PanelWindow
    // exists, so this window never writes an input to its own visible binding.
    //
    // T-0330 (PRP-0576): the one time this window is taken down is when it is DEAD. The paint's stall watch
    // (Swirl § A STALL NEVER LASTS BY ITSELF) has seen no frame of it for seconds, has opened it to updates and asked
    // again, and the clock pixel on the same output is still being drawn. Then the surface is given up and made anew:
    // off for 80 ms, on again. A new surface is a new window to the compositor and to Qt, with nothing left of
    // whatever stopped the old one. The paint keeps its solver; it paints itself in again as it does after a lock.
    // The watch spaces its calls (6 s, 12 s .. 5 min, by the wall clock), and a call during the 80 ms is dropped.
    property bool _reviving: false
    property int revived: 0
    function revive() {
        if (seam._reviving) return;
        seam._reviving = true;
        seam.revived++;
        console.warn("BarSeam: the smoke's window showed no frame while its output was on; building it anew (" + seam.revived + ")");
        reviveTimer.restart();
    }
    Timer { id: reviveTimer; interval: 80; repeat: false; onTriggered: seam._reviving = false }
    visible: !seam._reviving
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "nyxus-bar-seam"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    // TRK-3485 — true restores the opaque floor, i.e. the pre-08-30 bar.
    // See the block above the floor Rectangle for why it came off and for
    // the one invariant that keeps it safe (Bar.qml's exclusive zone).
    // ⚠ ON, 2026-09-07, at the WIDGETS' colour rather than Theme.keepElevated.
    // The bar was still letting the wallpaper's own bottom edge through — the
    // planet and its glow sit at the foot of his login image — which is what
    // produced a plum line across the last few rows that survived turning the
    // swirl fully off. A floor is the one thing that cannot be argued with.
    property bool barFloor: true
    // ICE widget body #0d060d. MAGMA matches Theme.keepVoid_ (#0a0404), not leftover plum.
    readonly property color floorBody: Theme.lookMagma ? Theme.keepVoid_ : "#0d060d"
    // TRK-3487 probe — the seam's OWN glass. The Shelf above already draws
    // the bar's glass; this is a second copy, and at panelMid 0.34 over
    // swellGround 0.89 it blocks ~93% on its own.
    // ⚠ TURNED ON, 2026-09-07. With this false the glass Pane below -- the
    // bar's card, its fill and its ground gradient -- IS NOT DRAWN AT ALL,
    // and the bar's entire background was the occluder Swirl painting at full
    // opacity. That is why the owner kept saying "you can see the swirls":
    // the swirls were not showing THROUGH the background, they WERE the
    // background.
    property bool seamGlass: true
    // The bar's own glass body lives HERE, in this window, under the paint and the tiles (GlassBody.qml).
    // `bar_body` = legacy restores the old floor + Pane (and Bar.qml's shelf) in one word.
    property int openFade: 170       // px of eased fade from the window top down (open-top only)
    readonly property bool ownBody: SettingsStore.stringValue("bar_body", "own") !== "legacy"
    // TRK-3488 — the in-window sky the sheet refracts.
    property bool skyLive: true

    // ── TRK-3703 · THE POWER MENU IS THE REFERENCE NOW · owner 2026-09-01 ──
    //
    // "the power menu swirls i really like those alot" ... "keep them and can
    // we make the bottom that same way."
    //
    // THIS REVERSES THE DIRECTION THIS FILE HAS BEEN TUNED IN SINCE 08-18.
    // Every ruling below — WIP-880's black shadow, BARSWIRL's "just black",
    // TRK-3466's glow ladder, TRK-3476's second contour, TRK-3478's halo
    // floor — was made under an earlier ruling that the BAR was right and
    // everything else had to match it ("the swirls need to match the ones on
    // the bottom bars"). He has now looked at both surfaces on a real install
    // and ruled the other way round. None of that work was wrong; the target
    // moved.
    //
    // THE DIFFERENCE IS ONE BRANCH IN ONE SHADER, and it is worth naming
    // precisely because two earlier attempts at "make these match" went to
    // the RAMP and could not have worked. `BarSeam` passes
    // `ramp: PaintMood.ramp` and `PowerMenu`'s Swirl sets no ramp, so it
    // inherits `PaintMood.ramp` from `Swirl.qml`'s own default — THE SAME
    // ARRAY, not a copy. The colour source has been identical the whole
    // time. What differs is which branch of `swirl_view.frag` the display
    // pass returns from:
    //
    //   occluder = true    shadow.x > 0 -> the OCCLUDER branch. The paint is
    //                      pure black and is read by what it HIDES of a faint
    //                      neutral glow, wearing two thin lit contours.
    //                      Alpha 0, so it is pure ADDED light over the glass.
    //   occluder = false   shadow.x == 0 -> the COLOUR branch. Dye luminance
    //                      out through bloom, a wet sheen, a filmic shoulder
    //                      and a saturation lift. Alpha up to 0.88, so the
    //                      paint COVERS rather than adds.
    //
    // ⚠ THAT ALPHA IS NOT A DETAIL. The occluder branch cannot hide the
    // starfield because it never writes alpha; the colour branch can, and
    // does. Whatever else this switch changes, it changes how much of
    // `SkyBehind` survives inside the 84 px strip, and that is measured in
    // docs/proof/barpaint-0901 rather than assumed.
    //
    // ONE SWITCH, and it is `false`. Setting it back to `true` restores the
    // entire 08-18..08-31 occluder treatment exactly — every rung, contour
    // and floor below is kept and still carries its reasoning, because this
    // surface has now been reversed twice and the next reversal should cost
    // one word.
    // TRK-3704b · TRUE, and it is the owner's ruling after seeing both on his
    // own screen. FALSE ports the power menu's colour treatment onto the bar,
    // which is what he asked for — "keep them and can we make the bottom that
    // same way" — and it does not survive the change of canvas.
    //
    // WHY, measured on his 1920x1200 install rather than reasoned: the power
    // menu's swirl is a small centred panel on matte black; the bar is a
    // 1920 px strip over a wallpaper. The same paint that reads as structured
    // colour across 300 px spreads into a desaturated grey fog across two
    // thousand. Contrast and liveness both PASSED — ground 22.11, tray 6.36:1,
    // detail 2.0876, motion 13.404 — and the picture was still wrong. Nobody
    // checked whether it still read as swirls, which is the same failure the
    // spectrum's linear-axis defect had: the numbers were fine and the image
    // was not.
    //
    // Flipping this to false restores the port in one line, and the whole
    // measured comparison is in docs/proof/barpaint-0901/.
    //
    // ── TRK-4177 · THE START MENU IS THE REFERENCE NOW · owner request ────
    //
    // "make the swirls match across surfaces — the Start menu swirls are the
    // look I want, put those same swirls on the bottom bar and the logout
    // page." The target has moved a THIRD time: 08-18 said the bar was right,
    // TRK-3703/3704b said the power menu was, and now it is the Start card.
    //
    // Start (`Launcher.qml` cardPaint) runs the COLOUR branch — its paintMode
    // is `Theme.lookMagma ? "paint" : Prefs.swirlMode`, never "shadow-bar" —
    // so matching it means this surface has to leave the occluder branch too.
    // That is `occluder: false`, and it is the SAME one word TRK-3704b left
    // armed for the next reversal.
    //
    // ⚠ THIS OVERRIDES TRK-3704b, AND ITS WARNING STILL STANDS UNMEASURED.
    // That ruling rejected exactly this flip because the colour branch spread
    // into "desaturated grey fog" across the 1920 px strip while every metric
    // passed — a canvas-size defect the numbers could not see. Nothing below
    // was re-measured on hardware for this change; the pre-calibrated colour
    // column (the `seam.occluder ? … : …` false side of every constant) is
    // kept exactly as it shipped. Whether the wide strip now reads as swirls
    // or as grey fog is the ONE thing that cannot be proven without his GPU,
    // and it is the first thing to eyeball on the next boot. If it fogs, the
    // revert is one word back to `true` and the whole occluder treatment
    // returns intact. Note this only moves ICE: MAGMA already took the colour
    // branch above (`Theme.lookMagma ? "paint"`), so that look is unchanged.
    property bool occluder: false
    // T-0327: is the smoke the only thing moving in this window? Tiles under the pointer, the Start button, the bar's
    // turn, music, lyrics and the paint's own fade all animate on the panel's frames, so while one of them can move, and
    // for a second after, every frame is drawn as before.
    readonly property bool barMoves: BarGeo.hover >= 0 || BarGeo.sigilLit || BarGeo.reveal < 1 || BarGeo.flipAngle > 0
        || Beat.hot || Bus.barMusicUp || fogMusic.busy || seam.musicMix > 0 || paint.opacity !== seam.paintRest
    property bool barStill: false
    onBarMovesChanged: if (seam.barMoves) { stillTimer.stop(); seam.barStill = false; } else stillTimer.restart()
    Timer { id: stillTimer; interval: 1000; running: true; onTriggered: seam.barStill = !seam.barMoves }
    // The panel's frames, counted in a window of one clear pixel in the bar's corner while this window draws the steps only.
    // It takes no input and is not opened on a panel where every frame is a step (60 Hz). Nothing draws it unless the paint
    // asks, so it costs nothing while the bar moves, is held or is off. On the Top layer: a change on the Bottom one tells
    // Hyprland to blur its cached background again.
    // qmllint disable uncreatable-type
    PanelWindow {
        // qmllint enable uncreatable-type
        id: frameClock
        screen: seam.screen
        // T-0330: also while the paint's stall watch asks whether the output is on (`clockWanted`), on any panel and
        // with any setting: the air off or the timer cadence must not keep the watch from its answer (without it a
        // dead window is never built anew)
        visible: seam.visible && Prefs.swirlEnabled
                 && ((seam.airOpen && paint._vs && paint._vsPeriod > 0 && paint._vsN >= 2) || paint.clockWanted)
        anchors { left: true; bottom: true }
        implicitWidth: 1; implicitHeight: 1
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "nyxus-bar-clock"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {}
        Item { id: clockPixel; anchors.fill: parent }
    }
    // T-0185 (the owner, 2026-12-24: "mostly black then with the other two colors added", "more black with little of ther
    // other two colors"): under theme_bleed the smoke is shown BLACK, with one thin contour in the Control Board's wine and
    // one in the layered glass's plum (Theme.sbThread*, where the why is written). The display's black-shadow branch does
    // it; the solver, the dye and the movement are the same. `false` = the grey smoke with its plum thread, as before.
    readonly property bool threads: Theme.mxBleed && !Theme.lookMagma

    // ── the tank (BARSWIRL, owner order 2026-08-29) ──────────────────
    // The tank was one flat black fill — exactly the "one composited rgba"
    // the material law forbids (a flat fill cannot blend and reads as a
    // sticker). The owner's order: the swirls carry "the exact real
    // material" — the canonical five-layer widget glass (SetSlab.qml's
    // stack, TRK-3372). So the plate under the paint is now that stack,
    // value for value:
    //
    //   0 · Theme.keepElevated #071318   the opaque floor. Keeps 00:48's "the
    //       tank covers Headliner in this strip" — nothing behind the bar
    //       reaches the eye — while replacing hue-less black with the
    //       material's own floor.
    //   1 · Pane fill Theme.panelMid (α 0.34) — Start's paint.
    //   2 · swellGround 0.84 / 0.89 / 0.93 — the widgets' swell.
    //   3 · GlassEdge body: 0 — WIP-259's line. `topEdge: 0` because this
    //       window's top edge IS the bar's top edge, and the 08-18 owner
    //       ruling (Bar.qml § the bevel comes off the top edge) says that
    //       edge announces nothing. GlassEdge.qml names the bar as the one
    //       caller that sets 0. Glaze/bleed at SetSlab's resting values.
    //   4 · glacier[4] 1 px seam, the rung's allowed role. Left/right/
    //       bottom sit on screen edges; the top run is the seam the
    //       widgets wear.
    //
    // Cornerless (Theme.r0 = 0) on purpose: the bar is "full width, flush,
    // cornerless" (HORIZON §1) and rounding the tank would put desktop
    // pixels in the corners of the chrome. The corner treatment the owner
    // pointed at arrives through GlassEdge's bleed pools and the swirl
    // display pass's own corner-bleed, the same way the bar's glass above
    // gets it. Not SetSlab itself: that component has no `topEdge` knob
    // and its Pane rim is a card's, not chrome's — the recipe is
    // transcribed at the bar's own edge rulings instead.
    // ── TRK-3485 · THE FLOOR COMES OFF · owner 2026-08-30 ────────────────
    // "the glass isn't see-through, or look like what I thought it would
    // look like."
    //
    // He is right, and the cause is this Rectangle. Glass with a solid wall
    // behind it is not glass, it is a tinted sheet: there is nothing to see
    // THROUGH, so none of the cues that say "glass" can occur at all. Every
    // treatment tried on this bar has been fighting that, including the
    // refraction of TRK-3482, which failed for exactly this reason — it had
    // only the bar's own smooth gradient to bend.
    //
    // THE WIDGETS DO NOT HAVE THIS FLOOR. TRK-3372 ruled it out for
    // `WidgetChip` explicitly: windows always cover widgets, so the only
    // thing behind a Bottom-layer surface is the desktop ground, and the
    // starfield showing through at ~10.6% transmittance is a FEATURE the
    // floor would cost. So the bar carrying an opaque floor is a way it
    // DIFFERS from the widgets, not a way it matches them — which is what he
    // has been pointing at all day.
    //
    // The 00:48 ruling that put it here — "the tank covers Headliner in this
    // strip so the dye has a dark to be bright against" — was correct FOR THE
    // ADDITIVE TREATMENT: that paint was light added on top and needed a dark
    // ground to read against. TRK-3481 replaced it with a treatment that
    // MODULATES the material rather than adding to it, so the requirement
    // this floor existed to serve no longer exists.
    //
    // ⚠ SAFE BECAUSE OF THE EXCLUSIVE ZONE, and only because of it. `Bar.qml`
    // sets `exclusiveZone: Theme.chromeH` with `ExclusionMode.Normal`, so no
    // window can ever occupy this 84 px strip. What lies behind the seam is
    // therefore the Headliner sky and never window content — TRK-3310's
    // transmittance defect cannot occur here, for the same reason it cannot
    // occur on a widget. IF THAT EXCLUSIVE ZONE IS EVER REMOVED, THIS FLOOR
    // MUST COME BACK.
    //
    // `barFloor: true` restores the old bar in one word.
    Rectangle {
        // Pinned to the bar's own height, as are the three layers below —
        // this was `anchors.fill: parent` while the window WAS the bar.
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        // In "bar" there is no plate at all: the fog is the bar, and the
        // owner's word for anything still showing under it was "my bar
        // behind it". (Icons, Start, clock and tray are on `nyxus-bar`,
        // above, and never needed this plate to exist.)
        visible: seam.barFloor && !seam.airBar && !seam.ownBody
        // ── THE FADE ────────────────────────────────────────────────────
        // Owner 2026-09-07: "can we make the top of the bar seem like it
        // fades away so its dark but gets lighter ... until it fades into the
        // bckgrouns".
        //
        // So the floor is no longer a slab. It is the widget's own measured
        // body colour (#0d060d — NOT Theme.keepElevated #071318, the blue-teal
        // that started this whole thread) carried from fully transparent at
        // the top edge to fully opaque at the foot. The bar stops having a
        // top edge at all: it thickens out of the wallpaper.
        //
        // The curve is deliberately weighted late — nothing until 18%, still
        // only half-there at 55% — because a linear fade on an 84px strip
        // reads as a grey wash rather than as something emerging.
        gradient: Gradient {
            GradientStop { position: 0.00; color: Theme.soften(seam.floorBody, 0) }
            GradientStop { position: 0.28; color: Theme.soften(seam.floorBody, 0.02) }
            GradientStop { position: 0.58; color: Theme.soften(seam.floorBody, 0.40) }
            GradientStop { position: 0.82; color: Theme.soften(seam.floorBody, 0.88) }
            GradientStop { position: 1.00; color: Theme.soften(seam.floorBody, 1.0) }
        }
    }

    // ── TRK-3488 · THE SKY, IN THE WINDOW, SO IT CAN BE BENT ─────────────
    // TRK-3487 made the bar see-through, but a shader can only sample
    // textures in its OWN window. The Headliner is a different compositor
    // surface, so transparency lets the compositor blend the sky in and never
    // hands it to us — and you cannot bend what you cannot read.
    //
    // `SkyBehind` is the build's own answer, already worn by Clock, Launcher,
    // SidePanel, MediaCrest and the widget chips: the REAL `HeadlinerSky`,
    // instantiated at screen size with a negative offset so its lattice lines
    // up with the desktop, then clipped. The same renderer — this is not a
    // picture of the sky, it IS the sky, so the stars inside the bar are
    // continuous with the stars above it.
    //
    // ⚠ COST: a screen-size sky, always on. WIP-245 warns a per-surface sky
    // is not free, which is why every other caller gates it on `live`; the
    // bar never closes. `skyLive: false` returns to the plain
    // compositor-blended sky with no refraction.
    // ⚠ Needs `sky_mode: headliner` — Voyage and 2D Starlight have no Item
    // form and fall back to a black floor, leaving nothing to refract.
    SkyBehind {
        id: skyBack
        z: -1
        // Not in "bar": there the fog is the whole bar and NOTHING of the old
        // one may stand behind it (owner, round 3: "you can still see my bar
        // behind it"). This sky is a rectangle the size of the bar; wherever
        // the fog's top dipped below the bar's old edge — every kick, with
        // music — its straight top showed through as a line. With it gone,
        // what is behind a thin place is simply the desktop.
        visible: !seam.airBar
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        live: seam.skyLive
        paneScreenX: 0
        // ⚠ SAMPLED FROM WHERE THE BAR ACTUALLY IS, and the experiment that
        // proved it has to be is worth keeping: pointing this at the widgets'
        // band (y420) to "read the same as the widgets" made the bar BRIGHTER,
        // because y420 is exactly where the Milky Way crosses the wallpaper.
        //
        // The widgets are not dark because of WHERE they sit. They are dark
        // because they paint a dark card over the sky. A see-through bar shows
        // whatever sky is behind it and can never match a card, wherever it
        // samples from. So the sky goes back under the bar, and the MATCH is
        // made by the fill below instead.
        paneScreenY: seam.screen ? seam.screen.height - Theme.chromeH : 996
        screenW: seam.screen ? seam.screen.width : 1920
        screenH: seam.screen ? seam.screen.height : 1080
        radius: 0
    }

    ShaderEffectSource {
        id: skyTex
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        sourceItem: skyBack
        live: true
        hideSource: false
        visible: false
        recursive: false
    }
    // What the Pane is cut by while the edge is melted: clear at the rim,
    // solid from `edgeMelt` px down. Eased, not linear — a straight ramp has
    // a visible start, and a visible start is a line.
    Item {
        id: meltMask
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        visible: false
        layer.enabled: seam.edgeMelt > 0
        Rectangle {
            id: meltR
            anchors.fill: parent
            readonly property real m: Math.max(0.02, seam.edgeMelt / Theme.chromeH)
            gradient: Gradient {
                GradientStop { position: 0.00; color: Qt.rgba(1, 1, 1, 0.00) }
                GradientStop { position: 0.25 * meltR.m; color: Qt.rgba(1, 1, 1, 0.06) }
                GradientStop { position: 0.55 * meltR.m; color: Qt.rgba(1, 1, 1, 0.32) }
                GradientStop { position: 0.80 * meltR.m; color: Qt.rgba(1, 1, 1, 0.74) }
                GradientStop { position: Math.min(1.0, meltR.m); color: Qt.rgba(1, 1, 1, 1.00) }
                GradientStop { position: 1.00; color: Qt.rgba(1, 1, 1, 1.00) }
            }
        }
    }
    Pane {
        visible: seam.seamGlass && !seam.airBar && !seam.ownBody
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        // open-top fog keeps its own melt mask; otherwise the live eased top-edge dissolve (mock/bar-layered)
        layer.enabled: seam.edgeMelt > 0 || seam.edgeDissolve > 0
        layer.effect: seam.edgeMelt > 0 ? meltFx : dissolveFx
        Component { id: meltFx; MultiEffect { maskEnabled: true; maskSource: meltMask } }
        Component { id: dissolveFx; EdgeDissolve { fadePx: seam.edgeDissolve } }
        elevation: 0
        // ⚠ LOCAL, NOT THE TOKEN. Theme.panelMid is read by the clock, the
        // launcher, the emoji picker, the context menu and the widget chips;
        // this surface wants to be thinner than all of them.
        fill: Qt.rgba(Theme.panelMid.r, Theme.panelMid.g, Theme.panelMid.b, 0.16)
        radius: Theme.r0
        crown: 0

        Rectangle {
            anchors.fill: parent
            // ── the bar becomes actual glass ────────────────────────────
            // Owner 2026-09-07: "what if we made the background of the bar
            // see through or pure glass so its the background then with the
            // music visulizer".
            //
            // THIS gradient was the bar's real ground, not `panelMid` -- it
            // ran at 0.84 / 0.89 / 0.93 alpha, which is not glass, it is a
            // painted floor with a slight tint. Dropped to 0.26 / 0.30 / 0.34
            // so the wallpaper is what you see, and the bar is the edge, the
            // spectrum and the light.
            //
            // ⚠ THE RISK IS READABILITY, and it is real. The clock, the tray
            // and the dock labels now sit on WHATEVER the wallpaper is. Over
            // his starfield (measured pure #000000 behind the bar) that is
            // fine. Over a bright wallpaper it would not be, and the honest
            // fix then is a per-cluster scrim behind the text rather than
            // putting this floor back.
            //
            // The swellGround* tokens are untouched -- they are shared with
            // Widgets, TaskView, UsbDock and Station.
            // ⚠ THE MATCH IS MADE HERE, and it is measured. A widget card's
            // body reads #0d060d on his screen — near-black, very slightly
            // warm, and NOT the blue-teal this gradient used to be. These are
            // that colour, at the opacity a card needs to stop the sky
            // reading through it as texture.
            //
            // The see-through experiment is what established this: at 0.26
            // the bar showed the sky's clouds and stars and looked nothing
            // like a widget; the owner saw the swirls through it. A card is
            // opaque enough to be a card.
            // ⚠ OPAQUE. This is the end of a long chain of measurements and
            // it is worth writing down, because "make it glass" and "make it
            // match the widgets" turned out to be OPPOSITE requests.
            //
            // A widget card reads #0d060d. It is translucent, but the sky
            // BEHIND a widget is pure black, so what you see is the card. The
            // bar sits at the bottom of the screen where the wallpaper has
            // the planet and the nebula in it, so any translucency there
            // shows cloud texture -- which the owner kept reading as "you can
            // see the swirls". At 0.88-0.95 there was still 5-12% of sky
            // coming through, and it measured +19 green / +22 blue against a
            // widget.
            //
            // So the bar is opaque at the widget's own colour. Same material,
            // same reading, and nothing of the sky comes through to betray
            // that it is standing somewhere brighter.
            gradient: Gradient {
                GradientStop {
                    position: 0.00
                    color: Theme.lookMagma
                           ? Qt.rgba(0.047, 0.016, 0.016, 1.0)
                           : Qt.rgba(0.047, 0.000, 0.024, 1.0)
                }
                GradientStop {
                    position: 0.50
                    color: Theme.lookMagma
                           ? Qt.rgba(0.043, 0.014, 0.014, 1.0)
                           : Qt.rgba(0.043, 0.000, 0.020, 1.0)
                }
                GradientStop {
                    position: 1.00
                    color: Theme.lookMagma
                           ? Qt.rgba(0.037, 0.012, 0.012, 1.0)
                           : Qt.rgba(0.037, 0.000, 0.016, 1.0)
                }
            }
        }

        GlassEdge {
            anchors.fill: parent
            body: 0
            wash: 0
            topEdge: 0
            // TRK-3475 (owner, 08-30: "match exactly how the widgets look —
            // remember it's built by layers"): the widgets' own dial values.
            // Widgets.qml/Launcher.qml leave both unset and take GlassEdge's
            // 1.0; the bar sat at SetSlab resting values and read as a
            // different material. Same move as TRK-3417 made for bleed.
            glaze: 1.0
            edging: 1.0
            // TRK-3417 — 1.0, the widgets' own value, not 0.55.
            // The bar is on the five layers now, so it already carried the
            // three bleed pools (rose #ae206c, teal #0aa2d6, plum #891654) —
            // the mechanism that makes widget glass read as glass rather than
            // flat tint, and the rose/plum the owner had already spotted in the
            // bar's corners. It was simply running at 55% of the widgets'
            // pooling, so the bar read as a quieter sibling of the material
            // instead of the same object. Owner ruling 2026-08-29: make it the
            // same. No new hue and no new token — the difference was a dial.
            // `Widgets.qml` and `Launcher.qml` both leave this unset, taking
            // GlassEdge's default 1.0; SetSlab keeps 0.55 deliberately, being a
            // card INSIDE a surface rather than a surface itself.
            bleed: 1.0
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            antialiasing: true
            border.width: 0
            border.color: Theme.soften(Theme.lookSeam, 0.45)
        }
    }

    // bar_five_layer (the owner approved 12-06, decision #93/#94): when "on" the bar body IS the widget card (BarFiveLayer = WidgetColumn Glass: StartSlab r2, seam, no floor); GlassBody base/veil/gloss are not drawn and the Swirl sits on the card as content
    readonly property bool fiveOn: SettingsStore.stringValue("bar_five_layer", "on") === "on"
    Loader {
        id: fiveLoader
        active: seam.fiveOn && seam.ownBody
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        sourceComponent: BarFiveLayer { }
    }
    GlassBody {
        id: glassBase
        visible: seam.ownBody && !seam.fiveOn
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
    }
    Swirl {
        id: paint
        // bar_five_layer on: the paint is content ON the widget card (above its five layers); off: where it always was
        parent: fiveLoader.item ? fiveLoader.item.dock : seam.contentItem
        opaque: false
        clip: false
        // open-top: the fog thins itself, so no dissolve layer over this (it would also cut a tall item at the window top)
        // open-top: the solver thins the fog with height, but its top still had a defined edge (rendered 2026-11-30),
        // so the same eased dissolve is laid over the TALL item: solid at the bar's body, nothing at the window top.
        // The widget column is a Bottom-layer window UNDER this one, so fog in the air would wash its bottom
        // cards: the fog is cleared (soft-edged) where the cards are and returns below their bottom edge.
        layer.enabled: seam.edgeDissolve > 0 || seam.colHole
        // T-0327: the item hangs `paintH / 2 - barLift` px off the bottom of the screen, and the layer shaded those rows
        // on every step (84 of 294). It holds the rows on the screen only; the solver's field is not touched. Only where
        // both heights are whole device pixels, so that each row lands on the texel it always landed on.
        readonly property real shownH: {
            const h = height - (Theme.paintH / 2 - seam.barLift), d = seam.devicePixelRatio;
            const whole = v => Math.abs(v * d - Math.round(v * d)) < 0.001;
            return h > 0 && whole(h) && whole(height) ? h : height;
        }
        readonly property real fadeTop: seam.edgeDissolve > 0 ? (seam.airOpen ? seam.openFade : seam.edgeDissolve) : 0
        layer.sourceRect: Qt.rect(0, 0, width, shownH)
        layer.effect: Item {
            id: shown
            property var source
            EdgeDissolve {
                width: shown.width; height: paint.shownH        // the item is given the paint's own size, the layer is this high
                source: shown.source
                fadePx: paint.fadeTop
                holeOn: seam.colHole
                hole: seam.colHoleRect
            }
        }
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        anchors.bottomMargin: -(Theme.paintH / 2 - seam.barLift)
        // The tank is `paintH`, as it has been since TRK-3396; `airH` is air
        // added ABOVE it and declared as such (`headroom`), so the field is
        // fitted to the tank and not to this number. At "off" both are 0
        // and this is `height: Theme.paintH`.
        height: Theme.paintH + seam.airH
        headroom: seam.airH
        // ── the open top (Swirl.qml § THE OPEN TOP carries the argument;
        //    these are the values the concept page was shown at) ──────────
        openTop: seam.airOpen ? 1 : 0
        fogReach: seam.airBar ? 140 : 110
        spongeDye: seam.airOpen ? 6 : 0
        spongeVel: seam.airOpen ? 6 : 0
        spongePx: 30
        // Fog thins from the rim on, in a straight ramp: 13x faster at the
        // top of the reach. The air above the rim is still.
        airThin: seam.airOpen ? 12 : 0
        airThinShape: 1.0
        airDrag: seam.airOpen ? 30 : 0
        airDragShape: 0.5
        // The surface floats ABOVE the rim on purpose — weight ramps in over
        // the first 40 px of air, not at the edge. Started at the rim it
        // parked the fog's top exactly along the bar's edge, which is a
        // soft ceiling in the one place a ceiling must not be.
        weight: seam.airOpen ? 220 : 0
        liftFrom: 0
        liftTo: 40
        heatGain: seam.airOpen ? 1.0 : 0
        heatLoss: 1.2
        lift: seam.fluidFog ? 150 : (seam.airOpen ? 110 : 0)
        wind: seam.airOpen ? 26 : 0
        windPx: 190
        windSpeed: 0.08
        advectSharp: seam.airOpen ? 1.0 : 0
        fogEvap: seam.airOpen ? 1.2 : 0
        // The power the evaporation threshold climbs by. At 1 (and worse, squared)
        // the fog holds full density for most of the climb and then stops dead —
        // a torn crust, which is a top edge by another name. Below 1 the threshold
        // rises fast off the rim, so the bank loses itself gradually the whole way
        // up and the last of it is wisps fading into the desktop.
        fogEvapShape: 1.0
        fogSoften: seam.airOpen ? 1.8 : 0
        // ── living fog. The look is Swirl.qml's defaults (ICE); MAGMA is
        //    smoke over embers, so it keeps more of the dye's own orange,
        //    less of its darkness, and takes most of its light from the
        //    seam below rather than from the key above. ───────────────────
        fog: seam.airFog ? 1 : 0
        //                  fog    bar·plum  bar·glacier  bar·magma  fog·magma
        fogTint:     [ 0.35,  0.35,     0.20,        0.35,      0.90 ][seam.fogKind]
        fogLadder:   [ 0.85,  0.85,     1.00,        0.85,      0.60 ][seam.fogKind]
        fogKeyGain:  seam.fluidFog ? 1.50 : [ 2.40,  seam.mixn(1.05, 0.88), 0.28,  seam.mixn(1.05, 0.88), 1.80 ][seam.fogKind]
        // music was lifting the whole bar: idle already matches ref 50 (mean 59 vs 55,
        // saturation .557 vs .561) while music measured 119 / .358. The lift is the
        // ambient and the glow rising together with musicMix.
        fogAmbGain:  seam.fluidFog ? 1.30 : [ 1.30,  seam.mixn(0.34, 0.30), 0.70,  seam.mixn(0.34, 0.30), 2.20 ][seam.fogKind]
        fogGlowGain: seam.fluidFog ? 0.50 : [ 0.50,  seam.alienTone ? 0.42 : seam.mixn(0.20, 0.21), 0.40,  seam.mixn(0.20, 0.21), 2.00 ][seam.fogKind]
        // The glow is shaped by the fog's own density, not by height (Swirl
        // §fogGlowShape). Only the fog bar asks for it; every other host keeps
        // the wash it has always had, so nothing else moves.
        fogGlowShape:  seam.airBar ? 1.0 : 0
        // …except along the foot, which stays lit whatever the density says:
        // the strip Start, the clock and the tray stand on (owner 2026-11-28:
        // "solid at the very bottom where the icons sit, real dark gaps and
        // depth between the masses above it").
        fogGlowFootPx: 0        // the base is dark plum, not a lit strip
        fogGlowGamma:  1.0
        // the lacy crust goes: the fog leans out of being over the whole upper
        // half instead of being cut at a level and lit filament by filament
        fogSoftTop:    seam.airBar ? 1.0 : 0
        // RAINBOW SMOKE (refs 51-57): idle stays plum; with music the hue sweeps
        // along the bar — magenta and red at one end, through orange and yellow,
        // to green, cyan and blue at the other. Only the hue changes: the billows,
        // the filaments and the lighting are still the fluid's.
        fogRainbow:      0          // the rainbow pass is parked; this is the ref-50 coral/teal build
        // Measured off 51: the hue runs 0.00 (red) across the left two thirds, only
        // reaching 0.15 (yellow), then sweeps 0.42 -> 0.62 (green, cyan, blue) in the
        // right third. That is a 0.62 span with a warm-biased ramp, not a full wheel.
        fogRainbowSpan:  0.62
        fogRainbowShift: 0.0
        fogRainbowLean:  0.0
        fogGlowPx:   [ 70,    70,       45,          70,        50   ][seam.fogKind]
        // ── "bar·plum" LIT LIKE HIS CLOUD REFERENCES · owner 2026-11-28 ──
        // "swirls more like this as well": heaped dark plum-violet cloud
        // over a bright rose mist, lit from BELOW. So: a rose light at the
        // foot that the billows' undersides catch (fogUnderlight), a dim
        // indigo-violet light from above for their tops, a deep indigo room,
        // softer and larger forms. The rose is kept to the FOOT (24 px): at
        // 50 the whole bar went pink under music and the words drowned in it.
        // A first step toward those pictures, not a match: the solver still
        // makes swirls, not cumulus.
        fogUnderlight: seam.fogKind === 1 && !seam.fluidFog ? 1.0 : 0
        // ── "bar·plum" IS HEAPED CLOUD · owner 2026-11-28 ────────────────
        // His verdict on the re-lit swirl: "a flat smeared pink band. I want
        // puffy, billowing cloud masses with visible depth … Main body should
        // be deep plum/aubergine and navy; the rose-pink glow should come
        // from INSIDE the lower fog only." So the fluid keeps the bank and
        // its motion, and its shape and light are swirl_view.frag § HEAPED
        // CLOUD: aubergine body, navy haze behind, rose low and to the left.
        // THE FOG IS THE SWIRL FLUID (owner 2026-11-28). The cumulus/puff
        // texture no longer supplies the colour; the solver's own density is
        // shaded as smoke, so the filaments and the curl are the real ones.
        fogCloud: 0
        // SOFT cloud (the heaped, cellular cut was rejected): plum-black sky,
        // dark plum masses, a magenta-pink glow low in the fog — his two
        // later reference pictures, measured.
        fogCloudPx: 380
        fogCloudBulge: 1.0
        // polish-1207 N (the owner 12-07, 6:11 AM screenshot): THIS is the pink. The bar's "visualiser" is the
        // lyric line and the rising notes standing IN the fog (FogMusic) — not the old spectrum bars — so the
        // colour you see during music is the fog's own CLOUD BODY. It was mix(violetBody #420f66, plumDeep
        // #630e3c): purple into wine. The note lights were already ice, which is why fixing them changed
        // nothing. Same lightness, ice hue, so the cloud keeps its depth and stops being magenta.
        fogCloudBody: Theme.mxBleed ? Theme.mbK1 : "#14323C"
        fogCloudCool: Theme.mxBleed ? Theme.mbK1 : Theme.iceTeal
        fogCloudCoolMix: seam.fogKind === 1 ? seam.musicMix : 0
        // ── "bar" WEARS THE LAYERED LOOK · owner 2026-11-28 ──────────────
        // "if we can try to match the layed look that gives off a plum ish
        // colors … i dont think we can measure it … because its created in
        // layers." It can be measured once it is on a screen. Off his own
        // capture of this bar: (43,14,32) at the top — H323, 11% lightness —
        // down through (23,8,19) to a VIOLET foot, (19,13,28), H270.
        // So the fog is lit the way the layers come out: a plum key from
        // above (plumGlow), a violet glow rising from the screen edge, a
        // plum-black room (plumHaze), and a body almost as dark as the
        // plate it replaces. This cut measures (48,18,42) at the top and
        // H296 at the foot. The first cut was three times lighter and pink.
        fogAmb: Theme.mxBleed ? Theme.sbOnyx : [ Theme.lookMagma ? Theme.plumDeep : Theme.violet, seam.alienTone ? "#1C1018" : seam.mixc(Theme.violetDeep, Theme.plumHaze), "#123a5e", seam.mixc(Theme.violetDeep, Theme.plumHaze), Theme.plumDeep ][seam.fogKind]
        // ── "bar": the fog is the bar ───────────────────────────────────
        // Solid, not see-through: the ITEM runs at 1.0 (below) and the light
        // is cut by the same factor instead, so the fog is as dark as the
        // bar it replaces — measured against today's bed, not judged by eye.
        // Density by half-way to the channel max and with no contrast on it,
        // because here the dark stops must be fog too.
        fogBed: seam.airBar && !seam.fluidFog ? 0.92 : 0      // a continuous base; clouds rise out of it
        // (raised with the exposure drop: at 0.72 exposure a thin bed simply is not
        // there any more, and the left of the bar emptied)
        // The body is the DARK stop of whichever ramp it wears; what the
        // stirrers lay through it is the light.
        fogBedColor: Theme.mxBleed ? "#0E0C11" : [ "#d8c4d2", seam.alienTone ? "#8a46b0" : Theme.paintPaleWine[3], "#274b7a", "#6b3320", "#d8c4d2" ][seam.fogKind]
        ambientRoam: seam.airBar ? (seam.fluidFog ? 0.45 : 1.0) : 0
        fogBody: seam.airBar && !seam.fluidFog ? (seam.fogKind === 1 ? 0.6 : 0.8) : 0
        fogFolds: seam.airBar && !seam.fluidFog ? (seam.fogKind === 2 ? 1.4 : 0.55) : 0   // soft depth inside, not flat ash
        fogFoldGain: 0.6
        fogBillow: seam.airBar && !seam.fluidFog ? (seam.fogKind === 1 ? 7.4 : 2.2) : 0
        fogRelief: seam.airBar && !seam.fluidFog ? (seam.fogKind === 1 ? 1.25 : 1.0) : 0.9
        // Colour belongs on the lit RIM, not in filled areas — the widgets put it on a
        // thin glacier edge and keep ~90% of their surface near-black.
        fogEdge: seam.airBar && !seam.fluidFog ? 3.6 : 1.2   // the bright thin edge, like the widget borders
        // Fed to the tank's rim and no higher, on purpose. Feeding it ABOVE
        // the rim was tried (to bury the bar's old edge, below) and it cost
        // the thing the owner called perfect: the top stopped being what
        // the swirl throws up and became the level the feed stops at —
        // flat and smooth. The old edge is buried by `barLift` instead.
        fogBedTop: -0.09
        fogBedWobble: 0.16
        fogEnds: seam.airBar ? 1 : 0
        fogSigma: seam.airBar ? (seam.fluidFog ? 2.0 : 6.2) : 3.6   // enough body to read at the lower exposure
        fogContrast: 1.8
        fogDark: 0               // density by LUMINANCE; channel-max veils the plate
        fogFar: 0.3
        fogGrain: seam.airBar && !seam.fluidFog ? 0.06 : 1.0   // no popcorn: the edge curls, it does not crust
        fogShadow: seam.airBar && !seam.fluidFog ? (seam.fogKind === 1 ? 1.0 : 0.8) : 1.0
        fogKey: Theme.mxBleed ? Theme.sbWhite : [ Theme.keepLookPeak, seam.alienTone ? "#E4E2E6" : seam.mixc(Theme.keepLookPale, Theme.keepIceCyan), Theme.keepLookPale, seam.mixc(Theme.keepLookPale, Theme.keepIceCyan), Theme.keepLookPeak ][seam.fogKind]
        // Lightning is blue-white whatever the fog is wearing — it is the
        // one light in here that is not the look's. MAGMA's is its hot cream.
        boltColor: Theme.mxBleed ? Theme.sbWhite : Theme.lookMagma ? Theme.keepLookPeak : "#e6e2ff"
        // 1.1 on the fog bar, down from the 1.6 it was first tried at: on fog
        // this dark a full-strength strike at 1.6 washed 45% of the bar under
        // 4.5:1 for one frame (measured, real QML). Lightning is meant to be
        // seen; it is not meant to take the clock with it.
        boltGain: seam.airBar ? 0.62 : 1.6
        inlaySource: seam.airBar && Prefs.barFogInlay ? seam.fogInlay : null
        inlayAmount: fogMusic.busy ? 1 : 0
        // The view arrives by rising out of the body of the fog when the
        // music starts and leaves by sinking back into it when it stops.
        // 0.07 while it is up: a held line is sharp and clear (owner
        // direction §1) with only the broad wisps crossing it (§4).
        // A held line sits a little way INTO the band, so the front wisps
        // and the two sheets cross it (owner: "placed inside the fog band
        // with front wisps drifting across it"), and nothing darkens the fog
        // round it ("it gets foggier, never darker").
        // Back to front: the line starts deep behind the cloud and pushes forward
        // through it as it brightens, is readable while it is sung with whole arms
        // of smoke still drifting across, then the front fog closes over it again.
        // (Rebalanced after the wisp went to the forms scale: the same numbers then
        // buried a held line completely.)
        inlayDepth: fogMusic.stage0 < 0 ? 0.20
                  : 0.15 + 0.55 * Math.pow(Math.abs(2 * fogMusic.stage0 - 1), 1.3)
        inlayClear: 0
        footLift: seam.barLift
        // each lyric line's ribbon of strands (master reference): teal where
        // it starts, red where it ends
        ribbonStage0: fogMusic.stage0
        ribbonStage1: fogMusic.stage1
        ribbonY: fogMusic.lineY
        // THE LINE THROUGH THE WORDS IS GONE. Not recoloured — off. It was the
        // lyric ribbon, a sheaf of strands running along the line, and at any
        // colour it read as a streak struck through the text.
        ribbonGain: 0
        // neon: a bright core with a soft halo round it, so the script reads
        // against the clouds (owner: "very readable")
        inlayGlow: seam.airBar ? 1.55 : 1.3  // enough to read the smoke by
        inlayLineX0: fogMusic.lyricX0 / Math.max(1, paint.width)
        inlayLineX1: fogMusic.lyricX1 / Math.max(1, paint.width)
        inlayErode: seam._viewGone
        // "Fog: 2–3 parallax layers drifting past at different speeds": the
        // body and two sheets in front of it.
        fogSheets: seam.airBar && seam.fogKind !== 1 ? 0.70 : 0
        calmSource: seam.islands.length > 0 ? calmMask : null
        // MAGMA's notes are its own two lights; ICE keeps the copper-orange
        // and pale ice the notes have today.
        // "tinted to the fog colour … no static big white text"; notes
        // "tinted to the palette (no orange)". One pale tint of the fog's
        // own hue for the line, and the look's two lights for the notes.
        //                 fog        bar·plum   bar·glacier  bar·magma  fog·magma
        inlayColor: Theme.mxBleed ? Theme.sbWhite : [ "#eef6ff", Theme.keepLookPeak, "#c8e8f8",   Theme.keepLookPeak, "#ffdcb8" ][seam.fogKind]
        // the two ends of the one gradient everything in the fog glows in
        // (swirl_view.frag § ITS LIGHT): low and high. In "bar·plum" they are
        // the treble clef's, warm orange-cream below and teal-mint above.
        inlayWarm: Theme.mxBleed ? Theme.sbWhite : [ "#BFEFF4", "#EDE3D1", "#EDE3D1",   Theme.keepIceCyan, "#ffb070" ][seam.fogKind]   // 12-10 notes: the theme cream (low) + off-white (high), same as the visualizer   // polish-1207: was #f29ccf pink
        inlayCool: Theme.mxBleed ? Theme.sbWhite : [ "#7FC4CC", "#F4F1EC", "#F4F1EC",   Theme.keepIceCyan, "#ffd8a8" ][seam.fogKind]   // 12-10 notes: pearl off-white high end   // polish-1207: the dimmer of the ice pair
        fogGlow: Theme.mxBleed ? Theme.sbWhite : [ Theme.keepLookPale, seam.alienTone ? "#3A1A37" : seam.mixc(Theme.plumGlow, Theme.plum), "#274b7a", seam.mixc(Theme.plumGlow, Theme.plum), Theme.keepLookPale ][seam.fogKind]
        // Owner 2026-09-10: swirls on the bar when music is not playing;
        // spectrum FlipPlate is the face when it is. `visible` stays on so
        // the solver keeps a field ready; opacity follows Bus.barMusicUp
        // (Bar.qml's hysteresis, not a second timer).
        visible: Prefs.swirlEnabled
        // ── TRK-3481 · LIQUID GLASS · owner 2026-08-30 ───────────────────
        // "what if we made like a liquid glass as the swirls instead ...
        // using the glass materials instead?"
        //
        // Routes the display pass through the liquid branch INSTEAD of
        // WIP-880's shadow branch (it returns first), so the bar's swirl
        // stops being light laid ON the glass and becomes the glass itself
        // moving. `paintMode` stays "shadow-bar": the liquid branch still
        // reads `shadow.z` for the thickness normaliser, and reverting is
        // then one line — drop this to 0 and the tuned shadow treatment is
        // exactly as it was.
        //
        // On bare ground the branch writes (0,0,0,0), so the bar's
        // background IS the widget material by construction, not by tuning.
        // ⚠ THIS IS ABSORPTION, and 0.85 is SMOKED glass — up to 92% of the
        // light stopped. Twice now that has wiped the starfield out of the
        // bar the moment coverage was opened up (measured max luminance
        // 170 -> 22 both times), because the sheet replaces the sky with an
        // ABSORBED copy of it.
        //
        // Clear glass barely absorbs. What makes it visible is that it BENDS
        // what is behind it and catches light at its folds — refraction and
        // caustics, not darkening. So absorption drops to a trace and the
        // effect is carried by the two terms that do not cost transmission.
        // ⚠ 0 = OFF, and the display falls through to WIP-880's shadow branch.
        //
        // The liquid framing solved the widget match — the background stopped
        // being light laid on glass and became the material itself — but it
        // has never once produced something that READS as swirls. The owner
        // reported it four times: a film over it, teal blotches, a pale cloudy
        // smudge, and finally jagged pixelated fragments. That last one is the
        // caustic aliasing: a fold highlight driven by a finite difference on
        // a coarse dye grid hardens every steep gradient into angular shards
        // when pushed hard enough to be visible.
        //
        // The treatment that DID look like swirls is the occluder with its two
        // contours (TRK-3466 flowline, TRK-3476 filament) — dark flowing forms
        // wearing bright filigree. That is what goes back, now over a bar that
        // is genuinely see-through rather than over an opaque plate.
        liquidStrength: 0
        // TRK-3488 — the tint comes down. At 0.38 it was a broad glacier
        // area-fill and the owner's photo showed what a flat colour over a
        // region reads as: smoke, not glass. Real glass barely tints; it
        // DISTORTS what is behind it. The refraction now carries the effect,
        // so this is only a trace of the material's own colour.
        // ⚠ AREA FILL IS ALWAYS SMOKE. This is a flat colour spread over a
        // region, and every time it has been raised to make the glass more
        // visible the owner has photographed the same pale cloudy smudge —
        // twice now, at 0.38 and again at 0.26. It is the wrong lever and it
        // will always be the wrong lever, because glass is not a tinted area.
        // A trace only; visibility belongs to the two terms below.
        liquidPooling: 0.05
        // The fold. THIN and bright, so it adds light along a line instead of
        // over an area — the difference between a glint and a haze.
        liquidCaustic: 3.6
        // Coverage. The sheet only exists above the ambient mean, so this is
        // what decides how much of the bar it occupies. 0.90 left it a wisp
        // at one end; 0.78 gives it real presence without becoming the wash
        // that read as smoke.
        // ── FILL THE BAR · owner 2026-08-31 ──────────────────────────────
        // "the liquid glass needs to fill the bar so you really can see it."
        //
        // This is the coverage gate: the sheet only exists where thickness
        // rises above the ambient mean, so a high value leaves it a wisp at
        // one end. 0.30 puts glass across essentially the whole strip.
        //
        // This is only safe because absorption is now a trace (0.16). At the
        // old 0.85 a full sheet stopped 92% of the light and wiped the
        // starfield out of the bar — measured twice, max luminance 170 -> 22.
        // Clear glass can fill the frame precisely because it does not stop
        // what is behind it; the stars now bend THROUGH the sheet instead of
        // being hidden by it, which is the whole idea.
        liquidThreshold: 0.30
        // TRK-3488 — the sheet bends the real starfield behind it, with the
        // wavelength separation real glass has.
        refractSource: skyTex
        // ⚠ 0.10 was far too low to see. The earlier finding that "refraction
        // does not read" (TRK-3482) was measured when there was NOTHING
        // structured behind the sheet — it was bending the bar's own smooth
        // gradient. Since TRK-3487 made the bar transmit and TRK-3488 put the
        // real sky in-window, it is bending STARS, which are point sources:
        // displacement of a point is instantly legible where displacement of
        // a gradient is invisible. Same dial, different subject, opposite
        // result.
        // ⚠ THIS IS IN UV, NOT PIXELS. 0.38 is 38% OF THE FRAME — the samples
        // land far from their column, clamp at the texture edge, and the bar
        // went dark: measured max luminance 170 -> 22, i.e. the stars
        // disappeared entirely. A few percent is the whole usable range here;
        // 0.035 is ~67 px of displacement at 1920, which is plenty to see a
        // point source swim.
        refractAmount: 0.105
        refractDispersion: 0.55
        refractVScale: Theme.paintH / Theme.chromeH
        // ⛔ REFRACTION — TRIED, MEASURED, AND REJECTED. 2026-08-30.
        //
        // The owner asked the natural next question: "since glass is clear
        // and see-through, you would see what's behind the liquid glass
        // through it" — and chose the bar's OWN material as the thing seen
        // through, so the bar would stay opaque chrome.
        //
        // It was built properly, not sketched: the five layers wrapped in a
        // `ShaderEffectSource` so the display pass could sample them, a `bg`
        // sampler at binding 2, and a displacement driven by the sheet's
        // surface slope (the thickness gradient — real refraction, the same
        // finite difference the caustic already takes). It compiled, loaded
        // and ran.
        //
        // IT DOES NOT READ, and the reason is physical rather than a tuning
        // failure. Refraction is only visible when there is STRUCTURE behind
        // to bend. This bar's own material is a smooth near-black gradient,
        // so a displaced copy of it is indistinguishable from the original.
        // Measured, nested, same method as everything else here:
        //
        //   liquid, no refraction    contrast 26.12   detail 5.050
        //   refraction 0.022         contrast 16.81   detail 1.159
        //   refraction 0.25 (10x)    contrast 16.74   detail 1.777
        //
        // Ten times the displacement moved contrast by 0.07 — that is the
        // signature of a mechanism with nothing to act on, not of a value set
        // too low. It also COSTS: it replaces the sheet with its bent copy,
        // which throws away the tint that was carrying the swirl, so the bar
        // went from a visible swirl to almost none.
        //
        // What would make it work is something structured behind the sheet —
        // the desktop and its starfield. That means removing the opaque floor
        // (`Theme.keepElevated`, above), which makes the bar see-through and
        // breaks both the 00:48 ruling and the widget match. The owner ruled
        // that out when he chose "refract the bar's own material".
        //
        // So the whole attempt was reverted rather than shipped default-off:
        // an unused sampler on every Swirl instance in the shell is a real
        // cost for a capability nothing can use here. The finding is the
        // thing worth keeping, and this is where it is kept.
        intensity: Prefs.swirlIntensity
        cornerRadius: Theme.r0
        interactive: false
        alwaysAlive: true
        batterySaver: false
        restOpacity: 1.0
        // bar-fog-perf: out of sight = idle (see WHEN NOBODY CAN SEE THE BAR above)
        hold: seam.fogHeld
        stallGate: true
        // T-0330: no frame of this window for seconds although its output is on -> a new window (see `revive` above)
        onStallRebuild: seam.revive()
        // bar-fog-perf: the OPTIONAL resting rate, OFF by default (0 = always 72 Hz = the approved motion).
        // Measured (3 seeds, lab): at 48 Hz the fog keeps its brightness, colour and detail but moves ~22%
        // less (flow speed p50 46 -> 20 px/s) and rises ~5 px less, even with dye + current scaled per
        // second and with the pressure solve at equal sweeps per second - the solver's look depends on its
        // step. It saves ~12% of a core more. Rule 27: no feature degraded for heat, so it stays off unless
        // the owner chooses it (`bar_fog_idle_hz`: 48). Music, a strike, the bar's pointer (Bus.paint),
        // the intro and the lyric view always put it back on 72 Hz at once.
        idleStepHz: Math.max(0, parseInt(SettingsStore.stringValue("bar_fog_idle_hz", "0")) || 0)
        busy: fogMusic.busy
        timeScale: Prefs.barFogSpeed
        // TRK-3473 (owner, 08-30, on the clean reverted base): "the swirls
        // need to move smoother… when I hover over it to activate". The sim
        // was stepping at the 60 Hz reference on a 144 Hz panel — motion
        // computed at well under half the drawn rate. 0 = follow the panel
        // (the property's own documented meaning; ⚠ not frozen). Bar
        // instance only; measured step cost ~0.4 ms, so panel-rate stepping
        // stays cheap. Every other surface keeps the tier's 60.
        // ⚠ TRK-3498 — WAS 0 (follow the panel, i.e. 144 Hz here). TRK-3473
        // set that to smooth hover motion, and it worked, but the shell was
        // measured at 73% of a core with this bar running: 144 solver steps a
        // second on a field whose forms turn over in seconds is most of that
        // cost for none of the look. 72 is still above the 60 Hz reference
        // the whole solver was tuned at, and above the rate the eye resolves
        // in a soft field, so the smoothness TRK-3473 bought is kept.
        maxStepHz: Theme.qualityCfg.bar_hz          // 72 on the full tier
        // aw-swirl-lag: step on the panel's own frames, every N = round(panel Hz / 72) (Swirl § THE VSYNC CADENCE)
        vsyncCadence: SettingsStore.stringValue("bar_fog_cadence", "vsync") !== "timer"
        // T-0327: no frames between two steps while the smoke is the only thing moving in this window (Swirl § NO FRAMES
        // BETWEEN THE STEPS AT REST). The steps themselves are the same.
        updatesWindow: seam
        clockItem: clockPixel
        atRest: seam.barStill
        onGuestGone: if (!seam.nyxSpeaking) seam.nyxHere = false     // T-0352 § NYX'S EYES: she has gone, unload her
        // ── BLACK (BARSWIRL, owner order 2026-08-29) ────────────────────
        // "just black." Pinned to WIP-880's shadow treatment — the swirl is
        // pure black, #000000, read entirely as an OCCLUDER of the faint
        // even glow the display pass lays over the tank (swirl_view.frag's
        // `shadow` branch; glow 12 8-bit levels, occ 0.85). No dye colour,
        // no specular, no bloom reaches the eye. The ramp below still feeds
        // the SOLVER (dye thickness drives the occlusion), so the motion is
        // untouched — not one solver knob moves. Only this instance pins;
        // every other Swirl surface keeps following Prefs.swirlMode.
        // TRK-3703 — gated. Off the pin, this follows `Prefs.swirlMode`
        // exactly as PowerMenu's Swirl does (it sets no `paintMode` at all),
        // so "the same way" is the same BEHAVIOUR and not merely the same
        // picture: both surfaces now answer to the one Settings key, and the
        // shipped default "paint" resolves the ladder to 0.
        // MAGMA: Start's colour branch (Launcher.qml cardPaint). ICE keeps
        // the occluder treatment the owner signed off for glacier.
        paintMode: Theme.lookMagma
            ? "paint"
            : (seam.occluder ? "shadow-bar" : Prefs.swirlMode)
        // ── TRK-3478 · owner 2026-08-30, looking at the deployed bar ─────
        // "the bottom bar, the background or the layers don't look like that
        // of the widgets."
        //
        // He is right, and the earlier answer (TRK-3476: "the glass matches,
        // the rest is the glow, your call") stopped one step short — it named
        // the cause and left it as a ruling to make instead of closing it.
        //
        // THE GLASS REALLY DOES MATCH. Measured with the paint fully off
        // (`Swirl.opacity` 0 — and note that zeroing the glow does NOT turn
        // the paint off, it drops through to the shader's COLOUR path, which
        // cost one bogus measurement before it was caught): the bar's glass
        // ground is 5.63 against a widget's 2.94, +2.69 levels, like for like
        // on the darkest fifth of both. Nothing in layers 0-4 needs to move.
        //
        // WHAT HE IS SEEING is this rung and the halo floor together, laying
        // an even wash on ground that has NO paint on it — ~20 levels at
        // mid-bar where a widget carries none. Measured, nested, same frame:
        //
        //   config                      bar grd   widget   GAP    detail
        //   swirl off (glass only)         5.63     2.94  +2.69   6.6227
        //   floor 0.88 · glow 27 (was)    20.03     2.93 +17.10   6.5466
        //   floor 0.12 · glow 27          11.40     2.93  +8.46   8.2117
        //   floor 0.12 · glow 18  ← set   10.20     2.94  +7.27   8.7701
        //   floor 0.06 · glow 27          15.73     2.94 +12.80   7.8332
        //
        // The gap falls 57% AND the swirl reads BETTER (detail +34%), because
        // the contrast between lit paint and bare ground is what makes a
        // stroke legible — the wash was flattening it, not helping it.
        //
        // ⚠ This is only safe because TRK-3476 landed first. The wash used to
        // BE the swirl's visibility: in shadow mode the paint is an occluder,
        // so with no wash there is nothing to occlude. The two contours
        // (`shadowFlowLine`, `shadowFilament`) are gated on T, so they light
        // the paint and leave bare ground alone — they carry the strokes now,
        // which is what lets the wash come down. Doing this before them would
        // have produced a bar with no visible swirl, which is precisely what
        // TRK-3466 was fighting when it stepped the glow 15→20→24→27.
        //
        // 18 rather than lower: the rung still has to light the occlusion, and
        // 0.06 measured WORSE than 0.12 on both axes (run-to-run field
        // variance is real here — these are live sims, not fixtures — so the
        // two ends were read as a trend, not to the second decimal).
        // ── TRK-3496 · THE BEAT HAS TO BE SEEN, NOT COMPUTED ─────────────
        // The field WAS reacting all along — measured at 81 ms spacing with
        // music playing, per-frame motion pulses 3.15 → 6.44 → 3.81 → 6.40,
        // a 2x swing on hits. The owner still could not see it, and he was
        // right not to: SPEED is a poor perceptual channel. A field moving
        // twice as fast for a fifth of a second looks much like a field
        // moving normally, especially when the thing moving is a dark
        // occluder with thin contours.
        //
        // BRIGHTNESS is not. Pulsing the glow and both contours on the kick
        // makes the swirl BLOOM on the beat, which the eye catches instantly.
        // The solver drive stays — it is what makes the forms churn — but the
        // visible signal now rides the display stage where it can be seen.
        // TRK-3703 — gated. -1 is `Swirl`'s own "use the ladder" sentinel,
        // and with `paintMode` below also falling through to a non-shadow
        // string the ladder resolves to 0, which is what puts the display on
        // the colour branch. Both halves have to agree or the rung wins.
        shadowGlow: seam.threads ? Theme.sbThreadGlow : seam.occluder ? 18 * (1.0 + 1.15 * (seam.fogHeld ? 0 : Beat.kick)) : -1
        liquidPoolColor: Theme.mxBleed ? Theme.sbWhite : Theme.keepLookHot
        ribbonFrom: Theme.mxBleed ? Theme.sbWhite : "#5fe0d2"
        ribbonTo: Theme.mxBleed ? Theme.sbWhite : "#ff4638"
        // T-0185: the dye and its ramp are T-0057's. What the owner sees of them under theme_bleed is `seam.threads` below.
        ramp: Theme.mxBleed ? Theme.sbMonoPlum(PaintMood.ramp) : Theme.rose ? Theme.paintRoseBar : PaintMood.ramp     // rose: the deep bar dye (Theme.paintRoseBar); else his live bar's own ramp
        sweepLo: 0
        sweepHi: 1.0
        // TRK-3703 — 1.35 is `Swirl`'s default and therefore what the power
        // menu runs, having never set it. It shapes where along the sweep the
        // dye lands, so it only means anything on the colour branch.
        sweepGamma: seam.occluder ? 1.0 : 1.35
        impulseRadius: Theme.lookMagma ? 0.10 : 0.15
        // TRK-3703 — the power menu runs 0.62 (TRK-3669, the value the owner
        // approved the same morning he said he liked its swirls) and it is the
        // ONE display knob that is not inert on either branch. 0.45 here: see
        // the measured table above the display stage — a permanent strip with
        // a tray on it cannot carry the panel's setting without costing 37% of
        // the tray's contrast.
        // ⚠ 0.45 -> 0.12. Owner 2026-09-07, after looking at the bar and a
        // widget side by side: "they dont look anything alike", and he chose
        // "match exactly — paint down to the widgets' level".
        //
        // MEASURED before the change: the bar's ground read #13263a where a
        // widget card reads #0c050c. Both surfaces already fill with
        // Theme.panelMid and the bar's opaque floor is off (barFloor: false),
        // so the glass was never the difference — this permanent paint was.
        //
        // The widgets carry the same solver through SwirlChip, but gated, so
        // a chip at rest is bare glass. This brings the bar to that.
        // Side effect the old comment predicted: the tray gets its contrast
        // back, since 0.45 was costing 37% of it.
        // ⚠ WAS: "THE OCCLUDER BRANCH IS THE LIVE ONE (`occluder: true`)".
        // No longer — TRK-4177 flipped `occluder` to false, so the COLOUR
        // branch is live and it is now the SECOND number (0.45) that this
        // surface actually draws at, not the first. The earlier note that
        // editing the second number "changed nothing" was true only while the
        // occluder branch was live; it is the operative value again. With
        // `seamGlass` now providing a real card, the paint no longer has to BE
        // the background, so it can be what it was always described as: the
        // living seam, not the floor.
        // "open" (today's paint, top open) runs at 0.40, not 0.45: with the
        // top band no longer dimmed there is paint where there was plate, and
        // at 0.45 the bed under the icons measured brighter than today's
        // (mean 45.6 against 40.5; white text 7.5:1 against 8.8:1 at the dim
        // end — real QML, the Shelf's veil on, 11 frames). 0.40 puts it back.
        // "fog" needs no such trim: it measured level with today at 0.45.
        // "bar" is always 1.0, music or not: it is the bar's body, and
        // standing it down for the analyser would leave no bar at all.
        // Music mode, owner pick 2026-12-01 (option 2): the analyser IS the bar while music plays, in every
        // style, "bar" included (it used to stay at 1.0 there, so swirls and analyser ran together - "they
        // aren't supposed to be"). The bar keeps its real body through it: GlassBody (`ownBody`) is under this,
        // never faded. The fade is the same Behavior both ways.
        opacity: Bus.barMusicUp ? 0 : seam.paintRest
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durCeremony
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveMove
            }
        }
        // ── TRK-3395 · THE DISPLAY STAGE, NOT THE RAMP · owner 2026-08-28 ──
        // "we need to make that colour more plum purple." Seven reference
        // images, measured: a plum-burgundy swatch, plum-purple powder paint,
        // two dark blue-purple photos, a poster, and two burgundy-plum stock
        // shots. They agree closely:
        //
        //     references     H 321   S 67%   L 15%
        //     rendered bar   H 315   S 48%   L 22%
        //
        // The RAMP IS ALREADY RIGHT — plumBody #891955 is H 328 S 69% L 32%,
        // plumHaze #2e051b is S 80% L 10%, both squarely in the reference
        // family. What arrives on screen is 19 saturation points weaker and
        // half again too light, so the error is entirely in the DISPLAY PASS.
        // Chasing it in the ramp (which is where several earlier passes went)
        // would have meant inventing ever more saturated hexes to survive a
        // stage that desaturates — treating the symptom at the wrong end.
        //
        // Four knobs, each on the term it owns:
        //   exposure   the tonemap gain. 3.15 was set for the old stops at
        //              38-49% saturation; the plum family carries far more
        //              chroma per unit dye, so the same gain pushes cores
        //              through the "hot cores toward white" stage and out the
        //              other side as pale magenta. This is the lightness fix.
        //   saturation the display's own chroma lift. Raised, because the
        //              stages above it (bloom, sheen, the core lift) all add
        //              broadband white, and white is what eats saturation.
        //   bloom      adds the paint's blurred self back on. Lovely on a
        //              bright field, and on a dark one it is mostly a haze
        //              that lifts the floor and washes the colour.
        //   sheen      a white specular highlight. Same argument: white.
        //
        // ⚠ MOTION KNOBS: the 08-28 "leave the motion alone" ruling was
        // SUPERSEDED BY THE OWNER LIVE on 08-29 ("i wanna see the swirls
        // more active by themselves but where it makes good looking swirls")
        // — TRK-3466. The bar now tunes ambientAmp/ambientDye/decayRate/
        // injectGain (more, longer-lived paint), curlAmp/velocityDecay/
        // impulseRadius (livelier, rounder motion) and force+ambientAmp
        // (scaled together for SLOW drift, the TRK-3074 rule) as INSTANCE
        // overrides; simShort stays trunk. Every other surface untouched.
        // ── TRK-3703 · THE DISPLAY STAGE, PORTED ────────────────
        // The power-menu column is what PowerMenu.qml actually runs: it sets
        // `exposure: 1.15` and leaves the other three at `Swirl.qml`'s
        // defaults, so those defaults ARE the treatment being copied.
        //
        //                   bar (occluder)   power menu   SHIPPED here
        //   exposure              1.30            1.15         1.15
        //   saturation            1.45            1.22         1.22   (default)
        //   sheen                 0.12            0.35         0.18
        //   bloom                 0.38            1.00         0.45
        //   opacity               1.00            0.62         0.45
        //
        // ⚠ The bar's four were set by TRK-3395 for a plum ramp on a stage
        // that then stopped being used at all — WIP-880 moved this surface to
        // the occluder branch, where `look` is never read. They have been
        // dead uniforms since 08-18 and are live again for the first time.
        //
        // ── WHY THE SHIPPED COLUMN IS NOT THE PORT COLUMN ────────────────
        // The verbatim port was BUILT AND MEASURED FIRST, and it fails on a
        // permanent full-width strip for a reason that cannot arise on a
        // centred panel shown for two seconds: THINGS HAVE TO STAY READABLE
        // ON TOP OF IT. Three runs, same nested harness, same caged HOME,
        // same two bed windows (docs/proof/barpaint-0901; `metric.py` carries
        // every definition):
        //
        //                        bed              legibility (WCAG, glyph
        //                                          decile vs bed decile)
        //   config        L* p10  ground  detail  motion   clock   tray   mark
        //   occluder       0.646    7.21  1.5603   0.021   16.41   6.48  13.45
        //   port verbatim  3.504   29.86  1.9228  10.546   13.98   4.09  13.17
        //   shipped        2.174   22.11  2.0876  13.404   16.30   6.36  13.31
        //
        // THE TRAY IS THE LINE. The verbatim port pools bright paint under
        // the right-hand glyph row — its local bed goes 4.66 -> 66.95 levels
        // — and drops tray contrast 6.48:1 -> 4.09:1, a 37% loss on the one
        // row of the bar that is nothing but small monochrome glyphs. That is
        // a defect and not a trade; the shipped column puts it back to
        // 6.36:1, within 2% of the occluder bar.
        //
        // AND IT IS NOT A COMPROMISE ON THE LOOK. The shipped column measures
        // BETTER than the verbatim port on both of the numbers that say the
        // paint is alive — contour content 2.088 against 1.923, and
        // frame-to-frame motion 13.40 against 10.55 — because the terms taken
        // down are the ones that add BROADBAND WHITE over an area (bloom's
        // blurred self, sheen's specular), and white is what flattens a
        // contour and eats a hue. `TRK-3395`'s own note said as much about
        // these two knobs; this is that note applied in the other direction.
        //
        // THE BLACK FLOOR, the number that has vetoed changes on this build:
        // L* p10 goes 0.646 -> 2.174. It rises, and that is stated plainly
        // rather than buried — the colour branch writes alpha where the
        // occluder branch wrote none, so paint that is visible at all must
        // lift the floor it sits on. 2.174 is 38% of the way back from the
        // verbatim port's 3.504, and every one of those L* values is far
        // under the 24 that got the sigil brightness lift refused. If he
        // wants it lower still, `opacity` is the lever and it costs motion
        // and detail roughly in proportion.
        // DARKER AND RICHER (owner, against ref 50: it measures mean 55 with a black
        // point of 0.9; ours measured 130 with a floor of 45). The fog is the whole
        // image now, so the plate's darkness is not doing any of the work.
        exposure: (Theme.mxBleed ? Theme.sbPaintGain : 1.0) * (seam.airBar && !seam.fluidFog ? (Theme.lookMagma ? 0.80 : 0.98)   // was 0.28 after the 'widget proportions' round: that is what hid the rise
                              : (Theme.lookMagma ? 0.92 : (seam.occluder ? 1.30 : (Theme.rose ? 0.95 : 1.15))))   // rose: magma's colour-keeping exposure; bleed: Theme.sbPaintGain (T-0057: it was 0.22, and the paint could not be seen)
        // ref 50 measures 0.561 mean saturation against our 0.334: coral that is coral
        // and teal that is teal, not pale mint.
        saturation: seam.airBar && !seam.fluidFog ? 1.10
                                : (Theme.lookMagma ? 1.22 : (seam.occluder ? 1.45 : (Theme.rose ? 1.32 : 1.22)))
        sheen: (Theme.mxBleed ? 0.0 : 1.0) * (seam.airBar && !seam.fluidFog ? 0.12 : (Theme.lookMagma ? 0.35 : (seam.occluder ? 0.12 : 0.18)))
        // ── TRK-3396 · THE TOP EDGE FADES · owner 2026-08-28 ────────────
        // "almost like this, I tried to get it better as fading and darker."
        // The screenshots show why: the paint stops at a HARD HORIZONTAL LINE
        // partway up the strip. That line is not a design, it is the top of
        // this item — the band is Theme.paintH (168 px) hung with half below
        // the screen, so what the eye reads as the paint's edge is really a
        // crop, and a crop is exactly what makes it look pasted on rather
        // than lit from below.
        //
        // `dissolveH` is the mechanism already built for this (it is what
        // Bar.qml uses for its own reach): a band at the TOP of the item over
        // which the display pass ramps out to nothing, cubic, reaching
        // exactly zero.
        //
        // ⛔ TRIED AND REJECTED, 2026-08-28. At 64 px, then 38 px, the owner
        // reported "my swirls don't go up to the top of the bar, it's like
        // they get cut off, or the top of the bar is darker". Measuring the
        // vertical profile off his screenshot showed exactly that: zero paint
        // above the ramp, then lightness climbing 7% -> 26% over ~24 px.
        //
        // The reasoning error is worth keeping. A dissolve fades the paint
        // into WHATEVER IS BEHIND IT, and this window's own background is an
        // opaque black plate (see the Rectangle above — it has to be, because
        // additive dye on a transparent seam is discarded by this
        // compositor). So the paint does not fade into the desktop; it fades
        // into black, inside a bar whose top edge is still a hard line. That
        // does not read as a horizon, it reads as a shadow across the top of
        // the bar — which is precisely what he described.
        //
        // A fade here needs the BAND to extend past the bar's top edge so
        // there is something to fade into, and that is the Spill, which he
        // ruled out on 00:44 ("no swirls above the bar on the wallpaper").
        // So: off. The paint runs full strength to the top of the bar.
        //
        // ⚠ It scales the display pass's OUTPUT only. The solver, the grid,
        // the splats and the dye are untouched, so this cannot change how the
        // swirls move — which matters, because the owner asked for the motion
        // left alone. And the band must never be RESIZED to get the same
        // effect: the sim grid is fitted from the aspect, so a resize
        // re-grids the simulation and makes it a different field.
        dissolveH: 0
        // TRK-3466 second half — owner 08-29 live: "can we add more of the
        // swirls themselves". MORE PAINT on the bar's existing overrides:
        // more dye born each ambient step, each stroke carries more, and
        // decay slowed toward the solver default so strokes linger and
        // overlap instead of dying as the next arrives. (First cut added
        // DUPLICATE properties beside paintMode and broke the whole config
        // load — "Property value set multiple times"; the caged
        // shell-load-check caught it, the live shell rode the old config.)
        // ROSE (the owner 12-06 ~5 PM "too white"): 1.75 was tuned for the PALE glacier dye; with saturated rose dye it over-fills the
        // tank until every channel tops out = a flat pale-grey bed (measured 88,88,96). Magma's colour-keeping amount instead.
        injectGain: Theme.lookMagma ? 0.70 : (Theme.rose ? 0.80 : 1.75)
        // TRK-3484 — the stirrers sweep at constant speed instead of
        // dwelling at their turning points. Sine dwell was pooling the field
        // at both ends of a 22.9:1 bar and starving the middle, which is what
        // the owner's 08-30 screenshot shows. Bar only.
        // ── TRK-3493 · owner 2026-08-31: "different motion ... like swirls" ──
        // 0.72 is mostly shear with a little drag left in — a spiral rather
        // than a pure rotation, which is what a stirred fluid actually does.
        // Pure 1.0 spins neatly and reads mechanical; leaving some along-path
        // push keeps the eddies wandering as they turn.
        // Owner 2026-09-11: idle motion is fine, make it a little different.
        // More shear so the field rolls instead of only sliding, plus a
        // faint vertical current so filaments climb and fall, not just
        // travel the strip.
        ambientVortex: 0.90
        // A slow current along the bar. The stirrers alone pool dye wherever
        // they linger and starve the middle of a 22.9:1 strip — the dark
        // centre in the owner's screenshots. This carries material through.
        ambientCurrentX: 0.042
        ambientCurrentY: 0.032
        ambientEvenSweep: true
        ambientDye: 0.48          // was 0.36
        // Owner 08-29, next breath: "and slower movement when they do" —
        // the TRK-3074 lesson applies: slower is force+ambientAmp scaled
        // TOGETHER (~0.65), never the step rate. Dye, curl and persistence
        // stay high, so the bar holds MANY swirls that DRIFT and wind
        // instead of darting.
        // (First slow-down cut went to 3400/0.52 and the swirls VANISHED —
        // below ~4000 the ambient pushes are too weak to inject visible
        // dye, so the tank drains empty. Slow has a floor.)
        // ── AND IT NEEDS TO MOVE · owner 2026-08-31 ─────────────────────
        // "it needs to move better as well." Scaled TOGETHER with ambientAmp,
        // which is the TRK-3074 rule — the two are one dial for travel speed,
        // and moving force alone changes how hard strokes ignite instead of
        // how fast the field flows. ~30% quicker than the 08-29 slow-drift
        // tuning, which was set for a treatment where the paint itself was
        // the visible thing; now that the STARS are what is moving through
        // the glass, the motion has to be legible in their displacement.
        force: 5600               // trunk 5200 — slower travel, still ignites
        ambientAmp: 0.86          // scaled with force — active but unhurried
        // TRK-3474 (owner, 08-30): "when I'm controlling the swirls it feels
        // laggy". The slow-drift force also weakened his hand. 5200/4300
        // restores the hand to exactly trunk strength; the drift keeps 4300.
        pointerForceMul: 1.21
        curlAmp: Theme.lookMagma ? 0.64 : 1.55
        velocityDecay: 0.12       // trunk 0.16 — motion carries further, so a
                                  // swirl completes its turn instead of dying
        decayRate: 0.36           // was 0.50 — strokes live ~40% longer
        shadowNorm: 1.55          // trunk 2.2 — young thin paint reads DARK
                                  // immediately instead of ghost-faint
        shadowFlowLine: seam.threads ? Theme.sbThreadPlumLv / (1.35 * seam.paintRest) : 38 * (1.0 + 1.45 * (seam.fogHeld ? 0 : Beat.kick))        // TRK-3466: the thin glow filament riding
                                  // the strokes' T~0.6 isoline; bar only
        // ── TRK-3476 · the SECOND contour · owner 2026-08-30 ────────────
        // "the swirl doesn't read as swirling enough — more visible motion
        // and turbulence, not just a static tint or wash."
        //
        // Measured first, then set. The bar's dye field IS moving — a
        // 14-frame stage capture at 0.45 s spacing has every frame pair
        // differing, up to 30% of the strip changing by more than 2 levels
        // — so the complaint is not that the sim is asleep. What it is: in
        // `shadow` mode the display maps thickness to darkness MONOTONICALLY,
        // and a monotonic map integrates a spiral and a smooth blob to the
        // same soft gradient. `shadowFlowLine`'s single isoline at T = 0.6
        // is the one term that shows structure, and one contour is one
        // outline. A second contour bands each stroke across its fold, which
        // is how folded paint reads as folded.
        //
        // ALL THREE VALUES ARE MEASURED, NOT PICKED. Seven configurations
        // were rendered through `scripts/capture-harness.sh` (nested — never
        // the owner's live session), 8 frames each, scored over two windows
        // of bar clear of the clock and the dock icons. `detail` is mean
        // |Laplacian|, i.e. contour content, which is what "reads as
        // swirling" actually means; `ground` is the resting floor, which
        // must NOT rise, because that is the bar-vs-widget match TRK-3475
        // settled the same night:
        //
        //   config         ground  contrast   detail          motion
        //   off            12.452    36.62   2.1542   +0.0%    4.833
        //   T .30 W .12    13.132    34.69   3.6966  +71.6%    5.541
        //   T .95 W .12    16.082    32.53   2.5202  +17.0%    4.603
        //   T .30 W .08    12.573    37.15   5.0225 +133.2%    8.377  ← set
        //   T .42 W .12    15.932    33.66   3.7290  +73.1%    5.120
        //   T .30 W .05    12.929    36.89   3.6343  +68.7%    6.286
        //   str 44 W .08   16.798    38.63   2.5474  +18.3%    8.388
        //
        // Three readings, each of which decided one value:
        //
        //   T = 0.30, the OUTER skirt, beats the core (0.95) four to one on
        //   structure at a fifth of the ground cost. The skirt is a stroke's
        //   leading edge, which is where the vorticity pass's spiral arms
        //   live; the core is the blob behind them.
        //
        //   W = 0.08 is an OPTIMUM, not a limit — 0.12 is wider and worse,
        //   0.05 is narrower and also worse. Too wide and the contour stops
        //   being a line and lights the thin haze (that is the +0.68 ground
        //   at W .12); too narrow and it falls between the dye grid's texels
        //   and breaks up. 0.08 is the width that stays a CONTINUOUS line at
        //   this dye resolution, and it is resolution-dependent for that
        //   reason — a future dye-tier change should re-run the sweep.
        //
        //   Strength 30 beats 44. Past ~30 levels the band saturates into a
        //   bright REGION instead of delineating one, so `detail` collapses
        //   (+18.3%) while the ground climbs +4.35 — the exact failure this
        //   change exists to avoid. 30 also keeps it subordinate to the
        //   primary line's 38, which is the intended reading: a band and a
        //   line, not two bands.
        //
        // Net at the set values: contour content +133%, frame-to-frame
        // motion +73% (4.833 -> 8.377), resting ground +0.12 of one 8-bit
        // level — inside noise, so the widget match is not spent to buy it.
        //
        // ⚠ Costs no texture fetch and no solver work: it reads the T the
        // occluder already computed. Four ALU ops and one compare per
        // fragment, so the swirl's frame cost is unchanged. Nothing about
        // WHEN the swirl runs moves — this is only how it looks while on.
        shadowFilament: seam.threads ? Theme.sbThreadWineLv / (1.35 * seam.paintRest) : 30 * (1.0 + 1.45 * (seam.fogHeld ? 0 : Beat.kick))   // Q-002: as audioKick below; a hidden fog's uniform still cost the window a frame per decay step
        shadowFilamentT: seam.threads ? Theme.sbThreadWineT : 0.30
        shadowFilamentW: seam.threads ? Theme.sbThreadWineW : 0.08
        // TRK-3478 — the wash on paint-free ground, down from TRK-3475's
        // 0.88. That 0.88 was set for a real defect (at 0.10 the ground
        // tracked the dye and flipped dull<->correct with the music) and the
        // defect has not gone away — what changed is that the contours now
        // carry the strokes, so the ground no longer has to be lit for the
        // swirl to be seen. 0.12 rather than 0.10 keeps a hair more floor
        // than the setting that flipped. WATCH FOR: if the ground breathes
        // with the music again, this is the line, and the fix is to raise it
        // toward 0.30 — not to put the glow back.
        shadowHaloFloor: 0.12
        bloom: (Theme.mxBleed ? 0.4 : 1.0) * (Theme.lookMagma ? 0.80 : (seam.occluder ? 0.38 : 0.45))
        introStrength: 0.55
        audioBass: seam.fogHeld ? 0 : Beat.bass   // perf2 12-06: not tracked while the fog is out of sight
        audioMid: seam.fogHeld ? 0 : Beat.mid   // perf2 12-06: not tracked while the fog is out of sight
        audioHigh: seam.fogHeld ? 0 : Beat.high   // perf2 12-06: not tracked while the fog is out of sight
        audioPulse: seam.fogHeld ? 0 : Beat.pulse   // perf2 12-06: not tracked while the fog is out of sight
        // ── TRK-3494 · owner 2026-08-31 ──────────────────────────────────
        // "drive it a lot harder so you can actually see it to the music."
        // The shipped boost was a nudge (1 + 0.7*bass + 0.5*pulse); 4.5x the
        // AC term makes a track unmistakable in the field's speed. Only the
        // music-dependent part is scaled, so when the audio stops the bar
        // returns to exactly its resting motion — there is no state to reset.
        audioKick: seam.fogHeld ? 0 : Beat.kick   // perf2 12-06: not tracked while the fog is out of sight
        // 4.5 was set for a swirl that stands down while music plays. The fog
        // bar does not stand down — it IS the bar — and at 4.5 each kick
        // threw the roll off the bed and showed its flat top. The lightning
        // carries the beat now; the fog only leans with it.
        audioDrive: seam.airBar && !seam.fluidFog ? 3.5 : 4.5 // music stirs the fluid again
        // And a beat has to be SEEN, not only felt: a kick lays extra dye, so
        // transients puff new material in rather than only pushing the
        // existing field faster.
        audioDyeKick: 1.6
        // ── TRK-3495 · the bar becomes a liquid spectrum ─────────────────
        // Five bands from the engine's own VIS_BANDS, laid left to right:
        // bass · low · mid · high · air. Each owns a slice of the width, and
        // the stirrers are driven by whichever slice they are crossing — so
        // the field churns per frequency instead of a graph being drawn over
        // it. No bars, no lines: the swirls themselves are the spectrum.
        //
        // When the music stops every band decays to 0, the term goes to 1.0,
        // and the bar returns to its resting motion with nothing to reset.
        // ⚠ MUST SURVIVE THE FALLBACK. `Beat` runs the engine when it can and
        // cava when it cannot, and cava has only bass/mid/high — `low` and
        // `air` are flat zero on that path. Measured live with music playing
        // and the shell on cava: bass third +50% motion, mid +6%, air -8%,
        // i.e. two of the five slices were dead and the right half of the bar
        // never moved. So the two missing bands are INTERPOLATED from their
        // neighbours rather than read directly; when the engine is delivering
        // they are the real thing, and when it is not the spectrum still
        // spans the whole width instead of collapsing to one end.
        // perf-diag 12-06: not rebuilt (an array literal per band change, ~470/s) while the fog is out of
        // sight (`fogHeld`: visualiser up, locked, fullscreen). It is only read by the fog's own shader.
        audioSpectrum: seam.fogHeld ? seam._noSpectrum
                     : [ Beat.bass,
                         Beat.low  > 0 ? Beat.low : (Beat.bass + Beat.mid) * 0.5,
                         Beat.mid,
                         Beat.high,
                         Beat.air  > 0 ? Beat.air : Beat.high * 0.85 ]
        // The cava path subtracts an adaptive floor, so its band values sit
        // far below the engine's absolute ones — the same drive produced a
        // 17x multiplier on paper and 12% in practice. 9.0 makes the spectrum
        // unmistakable on either path.
        spectrumDrive: 9.0
        // ── TRK-3497 · owner 2026-08-31 ──────────────────────────────────
        // "theres no color ... youd want color so you can really see it
        // moving ... add like glacier to it only when music plays though."
        //
        // Pale glacier on the filigree, always. The bar itself is unchanged
        // (occluder, glass, glow). Only the stroke colour moved off black.
        // glacier[5] is the pale ice; glacier[0] teal stays hover light.
        contourColor: seam.threads ? Theme.sbThreadPlum : Theme.mxBleed ? Theme.sbWhite : Theme.keepTokenAccentPrimary
        contourTintAmount: seam.threads ? 1.0 : 0.85
        contourColor2: Theme.sbThreadWine
        contourTint2Amount: seam.threads ? 1.0 : 0
        musicActive: Beat.hot
    }

    // ── LIGHTNING ON THE BEAT ────────────────────────────────────────────
    // A flash behind the fog on each kick, somewhere along the bar, while
    // music is playing and the bar is drawn as fog. `Beat.kick` is a level,
    // so a strike is its RISE through a threshold, and no two are closer
    // than 140 ms — a roll of kicks is a storm, not a strobe.
    readonly property bool lightning: airFog && Prefs.barFogLightning
    // ── THE COLOUR OF EACH STRIKE · owner 2026-11-28 ─────────────────────
    // "the flashes … outline the swirls all different but to the actual
    // beat of the music and how would it look with different colors
    // flashes." Every strike already differs in where it lands, how far it
    // reaches and how it re-strikes (Swirl.strike). This is its colour:
    //   moon  one pale light, as first built
    //   look  the look's own lights, one per beat of the bar while the
    //         tempo tracker has the song (downbeat = the pale one, then
    //         plum, violet, glacier); without a tempo, by how bright the
    //         sound is at that moment (bass plum → treble glacier)
    //   wide  round the whole wheel, a fifth of a turn each strike
    // ⚠ `look` by tempo/brightness is argued, not yet heard against real
    // music: the harness has no audio and never will.
    readonly property var boltLights: Theme.lookMagma
        ? [ Theme.keepLookPeak, Theme.keepLookHot, "#ffa500", "#ffd8a8" ]
        : [ "#e6e2ff", Theme.plumGlow, "#9a6bff", "#7fd8ff" ]
    property real _boltHue: Math.random()
    function strikeColor() {
        const how = Prefs.barFogBoltColors;
        if (how === "wide") {
            _boltHue = (_boltHue + 0.19 + 0.06 * Math.random()) % 1;
            return Qt.hsla(_boltHue, 0.9, 0.68, 1);
        }
        if (how !== "look") return paint.boltColor;
        if (Beat.locked) return boltLights[Beat.barPos & 3];
        const sum = Beat.bass + Beat.mid + Beat.high;
        const bright = sum > 0.001 ? (Beat.mid + 2 * Beat.high) / sum : 0;
        return boltLights[bright < 0.45 ? 1 : (bright < 0.9 ? 2 : 3)];
    }
    property real _strikeX: 0.5
    function strikeOnBeat(level) {
        _strikeX = FM.strikeX(_strikeX, Math.random(), Math.random());
        paint.strike(_strikeX, level, strikeColor());
    }
    // ── THE MUSIC VIEW, INSIDE THE FOG ───────────────────────────────────
    // Whatever Item is put here (same window, the size of `paint`) is drawn
    // standing in the fog bar rather than over it: Swirl.inlaySource.
    // ⚠ Nothing in the shell sets this yet. The notes, words and columns are
    // BarSpectrum's, and BarSpectrum lives in the Top-layer bar's window; a
    // texture cannot cross windows, so they have to be DRAWN here (an
    // instance in this window, its ground switched off) — handover/
    // needs-Bar.qml.md. Until then they are laid over the fog as today.
    property Item fogInlay: fogMusic
    // ── TWO PALETTES · owner 2026-11-28 ──────────────────────────────────
    // "Music mode uses that palette: fiery red/orange clouds mixed with
    // teal/blue-green clouds … Idle (no music) stays my calm plum/rose fog.
    // Transition smoothly between the two over a few seconds when music
    // starts and stops." `musicMix` is 0 idle … 1 music, eased over 3.2 s;
    // every colour of "bar·plum" that differs is mixed by it.
    property real musicMix: fogMusic.active ? 1 : 0
    Behavior on musicMix { NumberAnimation { duration: 3200; easing.type: Easing.InOutSine } }
    function mixn(a, b) { return a + (b - a) * musicMix; }
    function mixc(a, b) {
        const x = Qt.color(a), y = Qt.color(b), t = musicMix;
        return Qt.rgba(x.r + (y.r - x.r) * t, x.g + (y.g - x.g) * t, x.b + (y.b - x.b) * t, 1);
    }
    // The whole view told to go (music stopped): eased, and ONLY on the way
    // out. On the way in each thing arrives by its own stage; a Behavior
    // here held the first line of every song in its leaving stage.
    property real _viewGone: 1
    NumberAnimation { id: goneAnim; target: seam; property: "_viewGone"; to: 1; duration: 1400; easing.type: Easing.InOutQuad }
    Connections {
        target: fogMusic
        function onActiveChanged() { if (fogMusic.active) { goneAnim.stop(); seam._viewGone = 0; } else goneAnim.restart(); }
    }
    // ── THE CONTROLS' GLASS ISLANDS · owner 2026-11-28 ───────────────────
    // "NO tray capsule. Every icon (Start, each tray icon, clock) sits on
    // its OWN small five-layer glass island, spaced apart, crisp, with the
    // fog softened behind each one." The bar says where its controls are
    // (Bus.barIslands); each gets a FogIsland here, over the fog and under
    // the Top-layer bar that draws the control, and the Swirl is handed the
    // same shapes so the fog goes quiet behind them (Swirl.calmSource).
    // ⚠ Bar.qml does not publish them yet: handover/needs-Bar.qml.md § 8.
    readonly property var islands: seam.airBar ? Bus.barIslands : []
    Item {
        id: islandLayer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        Repeater {
            model: seam.islands
            FogIsland {
                x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
                opacity: modelData.o === undefined ? 1 : modelData.o
                lit: modelData.lit === undefined ? 0 : modelData.lit
            }
        }
    }
    Item {
        id: calmMask
        width: paint.width; height: paint.height
        Repeater {
            model: seam.islands
            Rectangle {
                x: modelData.x - 7; y: seam.airH + seam.barLift + modelData.y - 7
                width: modelData.w + 14; height: modelData.h + 14
                radius: Math.min(Theme.r2, Math.round(Math.min(modelData.w, modelData.h) * 0.32)) + 7
                color: Qt.rgba(modelData.o === undefined ? 1 : modelData.o, 0, 0, 1)
            }
        }
    }
    // One lyric line at a time and the rising notes (FogMusic.qml). In this
    // window, because a texture cannot cross windows; hidden, because the
    // Swirl takes it as `inlaySource` and draws the fog round it.
    FogMusic {
        id: fogMusic
        width: paint.width; height: paint.height * 2        // two layers: FogMusic § geometry
        barTop: seam.airH + seam.barLift
        barH: Theme.chromeH
        fontFamily: Theme.fUi       // LOCKED: owner's pick 2026-11-29 (Inter — the face the rest of the bar uses)
        linePx: 40                    // a sans carries more ink than the script did
        // the line starts clear of Start (which is always there) and stops short of the clock
        // owner 2026-12-01: the line ran UNDER the app icons. It now takes the widest stretch of the bar
        // that has no chrome in it (Bar.chromeFreeSpan -> BarGeo), 22 px clear at each end.
        lyricX0: BarGeo.freeX1 - BarGeo.freeX0 > 260 ? BarGeo.freeX0 + 22 : 0.105 * width
        lyricX1: BarGeo.freeX1 - BarGeo.freeX0 > 260 ? BarGeo.freeX1 - 22 : 0.455 * width
        // bar-fog-perf: and only while the fog is running - locked, true fullscreen or a blanked screen
        // stop it with the fog instead of animating lyrics nobody can see
        active: seam.airBar && Prefs.barFogInlay && Prefs.swirlEnabled && Beat.hot && paint.running && !Prefs.reducedMotion
        lines: MediaSource.lyricLines
        lyricsLoaded: MediaSource.lyricLoaded && Prefs.lyricsOnline
        title: MediaSource.title
        posBase: MediaSource._posBase
        posBaseMs: MediaSource._posBaseMs
        energy: seam.fogHeld ? 0 : Beat.energy   // perf2 12-06
        kick: seam.fogHeld ? 0 : Beat.kick
    }
    property double _lastStrike: 0
    property bool _kickUp: false
    property bool _pulseUp: false
    Connections {
        target: Beat
        enabled: seam.lightning
        function onKickChanged() {
            const up = Beat.kick > 0.55;
            if (up && !seam._kickUp && Beat.hot) {
                const now = Date.now();
                if (now - seam._lastStrike > 140) {
                    seam._lastStrike = now;
                    seam.strikeOnBeat(FM.strikeFromKick(Beat.kick, Beat.bass));
                }
            }
            seam._kickUp = up;
        }
        // A transient that is not a kick (a snare, a hit of cymbal) is a
        // flicker: small, so it lights a little of the cloud and not the bar.
        function onPulseChanged() {
            const up = Beat.pulse > 0.6;
            if (up && !seam._pulseUp && Beat.hot && Beat.kick < 0.3) {
                const now = Date.now();
                if (now - seam._lastStrike > 110) {
                    seam._lastStrike = now;
                    seam.strikeOnBeat(FM.strikeFromTransient(Beat.pulse, Beat.high));
                }
            }
            seam._pulseUp = up;
        }
    }

    GlassBody {
        id: glassVeil
        visible: seam.fluidFog && seam.ownBody && !seam.fiveOn && paint.visible && seam.fluidVeil > 0
        opacity: seam.fluidVeil * (fogMusic.busy ? 0.5 : 1.0)   // lyrics live in the fog: ease off while one shows
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
    }

    GlassBody {
        id: glassGloss
        gloss: true
        visible: seam.ownBody && !seam.fiveOn
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
    }

    // ── THE TILES SEE THE PAINT THROUGH ITS OWN LAYER (bar-fog-perf 2026-12-01) ──
    // BarInlay takes its own ShaderEffectSource on `paintItem`. Handed `paint`, that source rendered
    // the paint's whole subtree a second time every step — the fog view, ~45 texture taps a pixel over
    // 1920x294 — and because two renderers then shared the view's node, whichever one pulled the new
    // dye second asked the window for one more frame: the seam drew ~150 frames a second for 72 steps.
    // Measured in the fence: hiding the tiles alone took 8% of a core and 9% of the GPU off the bar.
    // So BarInlay is handed this instead: a copy of the paint's OWN layer texture (paint.layer is on
    // for the edge dissolve), the same pixels at the same size, drawn by a one-tap pass. The tiles see
    // exactly what they saw. If the layer is ever off, BarInlay gets `paint` itself, as before.
    Image { id: paintStub; visible: false }    // a texture provider for the moment the layer is off
    ShaderEffect {
        id: paintMirror
        x: paint.x; y: paint.y
        width: paint.width; height: paint.shownH             // what the layer holds
        visible: false
        property var source: paint.layer.enabled ? paint : paintStub
    }
    // The analyser (BarSpectrum), BELOW the tiles. It used to live in the Bar window, which is above this
    // one, so its lines painted over the launcher tiles and the Start sigil (owner 2026-12-02: "fix it
    // where the stuff is over it, not behind it"). Same plate, same size, same flip as before; the angle
    // and the keep-out come from Bar through BarGeo.
    BarUnderlay { }
    FlipPlate {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.chromeH
        angle: BarGeo.flipAngle
        face: 180

        BarSpectrum {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Theme.chromeH
            keepOut: BarGeo.keepOut
            peakH: Theme.chromeH - 8
        }
    }
    // The bar's tiles, in THIS window, above the paint they are lit by (owner 2026-11-30).
    BarInlay {
        id: inlay
        paintItem: paint.layer.enabled ? paintMirror : paint
        // the paint's own fade (music up: to 0 over durCeremony, and back), relative to its resting opacity, so
        // the paint seen through the tiles fades on the same curve as the paint on the bar
        paintFade: seam.paintRest > 0 ? Math.max(0, Math.min(1, paint.opacity / seam.paintRest)) : 1
    }
    // the bar's other window (BarSpectrum) hands the lyrics to the fog only while the fog is actually on show
    Binding { target: BarGeo; property: "fogShown"; value: Prefs.swirlEnabled && inlay.paintFade > 0.5 }

    property double _lastDrop: 0
    Connections {
        target: Bus
        function onPaint(nx) {
            const now = Date.now();
            if (now - seam._lastDrop < 80)
                return;
            seam._lastDrop = now;
            // USB 08-26: dropAt dy=-1.6 shot the seam up and down on
            // hover. Wake is a stroke, not a rocket — feed, don't dollop.
            paint.feedAt(nx, 0.32);
        }
    }

    // ── NYX'S EYES (T-0352) ─────────────────────────────────────────────────────────────────────────────────────
    // While Hey Nyxus speaks, her eyes are in this bar's smoke: made of it, lit by her voice, and taken away by it
    // when she stops (NyxBarEyes.qml says how). OFF unless `bar_nyx_eyes` is on (Prefs.barNyxEyes, default off; she
    // is for v2.2 and no part of 2.1.1).
    //
    // WHAT THIS FILE HOLDS OF HER WHILE SHE IS AWAY: the four values below and an inactive Loader. No item of hers,
    // no shader, no buffer, no timer; the Swirl has no guest and runs the passes it always ran. She is loaded by
    // `nyxSpeak("1")` or `nyxPreview(...)` and unloaded on the Swirl's `guestGone`, which she sends once none of her
    // passes changes anything any more. What is left of her in the dye by then is ordinary smoke.
    //
    // She needs the smoke: with the paint off, hidden behind the music view, or held (lock, a fullscreen window,
    // away) there is nothing to make her of, and the calls answer why.
    //
    // The calls are in the `barseam` handler at the foot of this file and in docs/dev/IPC.md.
    readonly property bool nyxOn: Prefs.barNyxEyes
    property bool nyxHere: false          // her file is loaded
    onNyxHereChanged: BarGeo.nyxHere = seam.nyxHere   // the bar keeps its smoke face up while she is in it (Bar.qml `_musicRaw`)
    property bool nyxSpeaking: false
    property real nyxLevel: 0             // her voice's loudness, 0..1 (nyxVoice)
    property real nyxPreviewSecs: 0       // a preview's length, and a count that starts one (or, at 0 seconds, ends it)
    property int nyxPreviewN: 0
    // Where she is: the middle of the bar's widest stretch that is free of chrome when the bar has told us one that
    // is wide enough for her, else about two thirds along. She is 237 px from wing tip to wing tip at the bar's size.
    readonly property real nyxSize: Theme.chromeH / 56
    readonly property real nyxX: (BarGeo.freeX1 - BarGeo.freeX0 >= 190 * nyxSize)
                                 ? (BarGeo.freeX0 + BarGeo.freeX1) / 2 : seam.width * 0.69
    function nyxWhyNot() {
        return !seam.nyxOn ? "off" : !Prefs.swirlEnabled ? "no-smoke" : Bus.barMusicUp ? "music" : seam.fogHeld ? "held"
             : !paint.running ? "asleep" : "";
    }
    function nyxSpeak(on) {
        const why = seam.nyxWhyNot();
        if (why === "off") return "off";
        if (!on) { seam.nyxSpeaking = false; seam.nyxPreviewSecs = 0; seam.nyxPreviewN++; return "ok"; }
        if (why !== "") return why;
        seam.nyxPreviewSecs = 0; seam.nyxPreviewN++;
        seam.nyxSpeaking = true; seam.nyxHere = true;
        return "ok";
    }
    function nyxVoice(level) {
        if (!seam.nyxOn) return "off";
        const v = Number(level);
        seam.nyxLevel = v > 0 ? Math.min(1, v) : 0;
        return "ok";
    }
    function nyxPreview(secs) {
        const why = seam.nyxWhyNot();
        if (why !== "") return why;
        const n = Math.max(1, Math.min(120, Number(secs) || 8));
        seam.nyxPreviewSecs = n; seam.nyxPreviewN++;
        seam.nyxHere = true;
        return "ok";
    }
    onNyxOnChanged: if (!seam.nyxOn) { seam.nyxSpeaking = false; seam.nyxLevel = 0; seam.nyxPreviewSecs = 0; seam.nyxHere = false; }
    Loader {
        id: nyxEyes
        parent: paint
        anchors.fill: parent
        active: seam.nyxOn && seam.nyxHere
        source: active ? Qt.resolvedUrl("NyxBarEyes.qml") : ""
    }
    // What she is told. Idle while she is away (`when`), and by name, since her file is loaded by its address.
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "cx"; value: seam.nyxX }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "cy"; value: paint.height - Theme.paintH + Theme.chromeH * 0.60 }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "size"; value: seam.nyxSize }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "speaking"; value: seam.nyxSpeaking }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "level"; value: seam.nyxLevel }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "previewSecs"; value: seam.nyxPreviewSecs }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "previewN"; value: seam.nyxPreviewN }
    Binding { target: nyxEyes.item; when: nyxEyes.item !== null; property: "swirl"; value: paint }

    // Live diagnosis of the bar paint (bar-live-fix 2026-11-30). The harness has no layer shell, so the
    // real window/solver values can only be read here: `qs ipc call barseam state` / `deep`.
    // `state` and `deep` are read-only on purpose: there is no setter for the paint (nothing in the shell writes paint
    // properties live). The `nyx…` calls below drive Nyx's eyes (§ NYX'S EYES) and touch nothing else.
    IpcHandler {
        target: "barseam"
        // ── Nyx's eyes in the bar's smoke (T-0352). Every call answers "ok", or the reason nothing was done:
        //    "off" (bar_nyx_eyes is off) · "no-smoke" (Living paint is off) · "music" (the music view covers the bar)
        //    · "held" (locked, a fullscreen window, or away) · "asleep" (the smoke is not running).
        // She is speaking ("1") or has stopped ("0"). On "1" she gathers out of the smoke; on "0" she lets go of it
        // and it takes her away. Send "1" before the first sound if you can: she takes about a second to gather.
        function nyxSpeak(on: string): string { return seam.nyxSpeak(on === "1" || on === "true" || on === "on"); }
        // Her voice's loudness now, 0..1 (text, e.g. "0.42"): the light in her follows it. 15 to 60 calls a second
        // while she speaks is right; it is smoothed here, so an uneven rate does not show. Ignored while she is away.
        function nyxVoice(level: string): string { return seam.nyxVoice(level); }
        // A look at her without Hey Nyxus: she speaks for `seconds` (1..120, default 8) in a cadence made here.
        function nyxPreview(seconds: string): string { return seam.nyxPreview(seconds); }
        // {"on":…,"here":…,"speaking":…,"level":…,"whyNot":…,"guest":…} and, while she is here, her own state.
        // `guest` false is the proof that the bar is running its own passes and nothing of hers.
        function nyxState(): string {
            const e = nyxEyes.item;
            const o = { on: seam.nyxOn, here: seam.nyxHere, speaking: seam.nyxSpeaking, level: seam.nyxLevel, whyNot: seam.nyxWhyNot(),
                        x: Math.round(seam.nyxX), size: seam.nyxSize,
                        guest: paint.guestVelOut !== null || paint.guestDyeOut !== null };
            if (e) {
                const her = {}, keys = ["form", "flow", "voice", "lids", "light", "leaving", "steps", "previewLeft"];
                for (let i = 0; i < keys.length; i++) her[keys[i]] = e[keys[i]];
                o.her = her;
            }
            return JSON.stringify(o);
        }
        function state(): string {
            const p = paint, w = seam;
            const o = {
                win: { w: w.width, h: w.height, visible: w.visible, airH: w.airH, barLift: w.barLift,
                       airStyle: w.airStyle, fogKind: w.fogKind, ownBody: w.ownBody,
                       edgeDissolve: w.edgeDissolve, openFade: w.openFade },
                paint: { x: p.x, y: p.y, w: p.width, h: p.height, visible: p.visible, opacity: p.opacity,
                         running: p.running, windowExposed: p.windowExposed, winVisible: p._winVisible,
                         tier: p._tier, frozen: p._frozen, saving: p._saving, stimulus: p._stimulus,
                         introAt: p._introAt, sfx: p._sfx, simW: p._simW, simH: p._simH,
                         dyeW: p._dyeW, dyeH: p._dyeH, layer: p.layer.enabled, alwaysAlive: p.alwaysAlive,
                         paintMode: p.paintMode, fog: p.fog, openTop: p.openTop, headroom: p.headroom,
                         fogBed: p.fogBed, intensity: p.intensity },
                glass: { visible: glassBase.visible, h: glassBase.height },
                hold: { held: w.fogHeld, why: Rule.heldWhy(w.locked, w.fullscreenOver, w.musicFaded,
                                                           Prefs.barFogAwayPause, AwayWatch.away),
                        awayPause: Prefs.barFogAwayPause, away: AwayWatch.away, steps: p._stepCount,
                        still: w.barStill, resting: p._restOn, clockFrames: p._clkN, clockBad: p._clkBad,
                        time: p.time, stalled: p._stalled,
                        // T-0330: the stall watch. seamFrames must climb while the smoke moves.
                        wants: p._wants, seamFrames: p._sw.n, seamBad: p._seamBad, seamMisses: p._seamMisses,
                        updates: w.updatesEnabled, quiet: p._wdQuiet, retries: p.stallRetries,
                        rebuilds: p.stallRebuilds, revived: w.revived },
                sys: { gpuClass: Sys.gpuClass, gpuStep: Sys.swirlGpuStep,
                       hasBattery: Sys.hasBattery, charging: Sys.batteryCharging }
            };
            return JSON.stringify(o);
        }
        // the solver clock and every item under the paint: what is drawn, what is live, shader status
        function deep(): string {
            const p = paint;
            const out = { time: p.time, prime: p._primeSteps, stepNow: p._stepNow, steps: p._stepCount, dt: p.dt, items: [] };
            function walk(it, depth, path) {
                if (!it || depth > 4) return;
                const kids = it.children || [];
                for (let i = 0; i < kids.length; i++) {
                    const c = kids[i];
                    const r = { p: path + "/" + i, t: String(c).split("(")[0], v: c.visible, o: Math.round(c.opacity * 100) / 100,
                                w: Math.round(c.width), h: Math.round(c.height) };
                    if (c.live !== undefined) r.live = c.live;
                    if (c.status !== undefined) r.st = c.status;
                    if (c.log !== undefined && String(c.log).length > 0) r.log = String(c.log).slice(0, 300);
                    if (c.textureSize !== undefined) r.ts = c.textureSize.width + "x" + c.textureSize.height;
                    if (c.layer && c.layer.enabled) r.layer = true;
                    out.items.push(r);
                    walk(c, depth + 1, r.p);
                }
            }
            walk(p, 0, "");
            return JSON.stringify(out);
        }
    }
}
