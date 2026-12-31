// Nyxus Suxyn — the reactive panel swirl (AUDIT-PLAN item 5's living light).
//
// Liquid paint that lives INSIDE a panel, not a wallpaper. This is now a
// STRUCTURAL port of design/swirl-live.html rather than a re-derivation of it:
// the same Navier–Stokes chain the reference runs, pass for pass, constant for
// constant.
//
//   splat → curl → vorticity → divergence → clear → pressure ×22
//         → gradient subtract → advect velocity → advect dye → display
//
// The previous port replaced all of that with an analytic divergence-free
// curl-noise flow and one dye texture (the old accent.json _swirl._port rule,
// "do NOT port the pressure solver"). That decision is what made the panel read
// as broad smooth bands where the reference has filaments, spirals and dark
// voids between them — a stream-function flow has no vorticity confinement and
// nothing for the dye to pile up against, and no amount of constant-tuning
// recovers it. The old shader's own comments admit as much. So the solver is
// ported.
//
// It fits Qt Quick because a chain of ShaderEffectSource layers is updated in
// scene-graph order INSIDE one frame, with no lag — verified with an 8-deep
// copy chain carrying a per-frame counter, which arrived at the tail in the
// same frame it was written. Every layer here is therefore declared in
// dependency order, and the three feedback edges (velocity, dye, pressure) work
// by reading a layer earlier in that order than it is written.
//
// Behaviour contract (the idle-cost story) is unchanged:
//   · pointer strokes paint ribbons; hue = sweep position + per-splat jitter
//   · music (bind the Beat singleton) pumps the flow and drops paint on beats
//   · with no stimulus it settles, and after `lingerMs` the FrameAnimation
//     stops and every layer goes non-live — the sim is OFF, zero GPU
//   · hidden panels (visible: false) never run
//
// Drop it as the first child of a glass panel, under the content:
//
//     Swirl {
//         anchors.fill: parent
//         cornerRadius: Theme.radius
//         audioBass: Beat.bass; audioMid: Beat.mid
//         audioHigh: Beat.high; audioPulse: Beat.pulse
//         musicActive: Beat.hot
//     }
//
// design/swirl-live.html is the reference this file is judged against. Numbers
// marked "reference:" are its numbers and are not to be re-tuned here — change
// them there first. qsb shaders rebuild with shell/shaders/build.sh.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    // ── look ─────────────────────────────────────────────────────────
    property real cornerRadius: 18
    property real sweepLo: 0.0          // slice of the signature sweep this
    property real sweepHi: 1.0          // panel paints with (bar uses all)
    property real sweepGamma: 1.35      // reference: sweepGamma 1.35
    // Stroke width. The reference's `splatRadius` divides d² directly, so it is
    // an area, not a length; this knob is its square root so that the values
    // the panels already pass (0.20–0.30) keep meaning roughly what they meant.
    // 0.245² = 0.060 = the reference taskbar exactly.
    property real impulseRadius: 0.245
    property real exposure: 2.05        // reference: display exposure 2.05
    property real bloom: 1.0
    property real saturation: 1.22      // reference: display saturation 1.22
    property real sheen: 0.35           // reference: display spec 0.35
    // Reference-exact output: `uBase + c`, opaque, no rounded mask. Only for
    // side-by-side comparison against design/swirl-live.html — the shell wants
    // the premultiplied add-light path.
    property bool opaque: false

    // ── motion. reference constants; the knobs scale them ────────────
    property real ambientAmp: 0.42      // reference: ambient.force 0.42

    // ── the color layer (WIP-619, owner ruling 2026-08-14) ───────────────
    // Seven ramp stops, defaulted from the shell-wide layer so every surface
    // follows a Settings change at once. A surface may still override for a
    // deliberate reason, but "the bar is rose and the flyout is glacier" is
    // not a state the product ships. Theme.paintRamp is the single source.
    //
    // ── WIP-700, the living paint says something about the machine ───────
    // Defaulted through `PaintMood` rather than straight off Theme. That
    // singleton hands back `Theme.paintRamp` UNCHANGED whenever the
    // behaviour is off, the reading is unknown, or the machine is idle — the
    // same array, not a re-derived copy — so this line is a no-op in every
    // one of those cases and the paint's normal appearance is literally the
    // normal appearance. Under load it leans the layer up to 30% toward the
    // ember anchor, slowly; `PaintMood.qml`'s header carries the laws and
    // the arithmetic. A tenant may still override `ramp:` for a deliberate
    // reason and thereby opt out of the whole behaviour.
    property var ramp: PaintMood.ramp

    // ── motion mode (WIP-621, the owner's spec verbatim) ─────────────────
    // "i personally like how my bottom bar does it by itself … but others
    // may not, so make that their own decision."  ambient = the field stirs
    // and re-dyes itself (the shipped default, and his setting);
    // interactive = still until the pointer or a beat feeds it — the intro
    // still plays on open, because opening a surface IS interaction. Off is
    // the master switch (swirl_enabled), not a third value here.
    readonly property bool _motionAmbient: Prefs.swirlMotion !== "interactive"

    // ── the material (WIP-880, owner pick 2026-08-18) ────────────────────
    // "black shadow to me is the closest to what i already have in the look
    // but with it being black … if it were dark a little better … plus i
    // have to see it live on my bar to really see what it looks like."
    //
    // Specimen A of the thirteen-treatment variety pass: the swirl goes pure
    // black and a faint even glow behind it is BLOCKED by the paint, so the
    // structure is read entirely as absence. `swirl_view.frag`'s header owns
    // the mechanism and the one substitution it makes.
    //
    // THE LADDER IS THE DELIVERABLE, not any single number. He asked for
    // "a little darker" than what he was shown, and that is a judgement only
    // his own bar can settle — so the step he was shown stays reachable as
    // the anchor and three darker rungs sit under it. Glow is in 8-bit
    // levels, the study's own unit.
    //
    // ⚠ THE RUNGS ARE NOT THE STUDY'S NUMBERS, AND THAT IS DELIBERATE. The
    // shader substitutes the dye field's MEAN for the study's MEDIAN (its
    // header argues why). A right-skewed field's mean sits above its median,
    // so the shipped pass under-occludes and errs BRIGHT — measured at
    // **1.17×** on a distribution fitted to the study's own three reported
    // bar quantiles (median 0.0079, p90 0.0138, p99 0.0746). A shipped glow
    // of 18 would therefore read like the study's 21, which is the wrong
    // direction from "a little darker". Every rung below is the study glow
    // divided by that 1.17.
    //
    // Predicted bar-height mean 8-bit, from the study's OWN three measured
    // rows (glow 10 → 6.0, 18 → 8.6, 28 → 11.8 over its modelled bed; those
    // three are linear to a max residual of 0.015 levels, at
    // mean = 2.787 + 0.3221 × study glow):
    //
    //   shadow-darkest    glow  6   ≈ study  7.0   predicted mean 5.05
    //   shadow-dim        glow  9   ≈ study 10.5   predicted mean 6.18
    //                                  — the study's own "dim glow" row
    //                                    measured 6.0 and its verdict was BLACK
    //   shadow            glow 12   ≈ study 14.1   predicted mean 7.31  ← start here
    //   shadow-rendered   glow 15   ≈ study 17.6   predicted mean 8.45
    //                                  — the specimen he chose measured 8.6
    //
    // Predictions, and labelled as such: they chain a fit of three measured
    // rows to a bias factor measured on a field FITTED to three quantiles of
    // a field whose generator was deleted. What IS measured on this machine's
    // GPU is that the rungs are linear in glow to within 8-bit quantisation
    // and that none of it depends on the dye's absolute level.
    //
    // Unknown strings — including "paint" — resolve to 0, which is the
    // shipped paint, byte for byte, in the shader. A typo cannot break the
    // bar; it can only leave it as it was.
    // ── the tenant pin (BARSWIRL, owner order 2026-08-29) ────────────────
    // "the bottom bar's swirls must be BLACK — just black." One surface is
    // ordered onto one rung while every other Swirl keeps following the
    // user's setting, so the mode is resolved through a property that
    // DEFAULTS to the pref binding. A tenant that never sets `paintMode`
    // is byte-for-byte the old behaviour — the binding below is the same
    // `Prefs.swirlMode` read that used to sit inside `_shadowGlow`.
    // BarSeam.qml (the bar's visible paint) pins "shadow", the WIP-880
    // ladder's anchor rung, which is the treatment the owner picked on
    // 08-18 as "black shadow ... but with it being black". Unknown strings
    // still resolve to 0 = the shipped paint, so a typo cannot break a bar.
    property string paintMode: Prefs.swirlMode
    // ── TRK-3478 · the glow, as a DIAL rather than a rung ────────────────
    // -1 (the default) means "use the ladder below", so every surface that
    // does not set this is byte-identical. The bar sets it, because the glow
    // is the one term that lifts the bar's RESTING GROUND above the widgets'
    // — the owner's 08-30 complaint, "the background or the layers don't look
    // like that of the widgets" — and the ladder's rungs are the Settings
    // vocabulary, not a place to put one surface's calibration.
    property real shadowGlow: -1
    readonly property real _shadowGlow: shadowGlow >= 0 ? shadowGlow
        : paintMode === "shadow"          ? 12
        : paintMode === "shadow-dim"      ?  9
        : paintMode === "shadow-darkest"  ?  6
        : paintMode === "shadow-rendered" ? 15
        // TRK-3466 (owner 08-29, live iteration: "add a slightly
        // stronger glow"): a BAR-ONLY rung, one step past the ladder's
        // top, between the WIP-880 study's glow-18 and glow-28 rows.
        // Never a Prefs.swirl_mode value — only BarSeam's pin reaches
        // it, so Settings and every other surface are untouched.
        : paintMode === "shadow-bar"      ? 27
        : 0
    // The study held `occ` at 0.85 across all three of its glow rows, so the
    // ladder above varies exactly one thing and this does not move with it.
    property real shadowOcclusion: 0.85
    // The study's own normaliser constant, unchanged: thickness is
    // `clamp(h / (2.2 × h̄), 0, 1.5)`. Only h̄ differs from the study — it
    // reads the dye's MEAN out of the mip chain rather than a per-geometry
    // median a shader cannot compute. `swirl_view.frag`'s header argues that
    // substitution and states which way it errs.
    property real shadowNorm: 2.2
    // TRK-3466 — the flowing glow-line inside shadow paint, 8-bit levels.
    // 0 = off (shipped); only BarSeam sets it.
    property real shadowFlowLine: 0
    // ── TRK-3476 · the SECOND contour · owner 2026-08-30 ─────────────────
    // A second isoline of the same advected thickness field `shadowFlowLine`
    // rides, so a stroke shows two nested edges across its fold instead of
    // one outline. `swirl_view.frag`'s own note argues why a contour — and
    // not more force, curl or dye — is what makes an occluder read as
    // swirling: the solver's spirals are already there and the display was
    // integrating them away.
    //
    // 0 = OFF and that is the default, so every surface except the one that
    // asks for it renders exactly as it did. Strength is in 8-bit levels,
    // the same unit as `shadowFlowLine` and the WIP-880 study.
    property real shadowFilament: 0
    // Where the second contour sits, in the same T the occluder reads
    // (0 = bare ground, 1.5 = the thickest paint the clamp allows). The
    // primary line is fixed at 0.6, so this wants to be clearly off it or
    // the two merge into one broad band.
    property real shadowFilamentT: 0.30
    // Its half-width in T. Narrower than the primary's 0.22 on purpose —
    // this is the line, that is the band.
    property real shadowFilamentW: 0.12
    // ── TRK-3478 · the halo floor ────────────────────────────────────────
    // How much of the glow sits on ground with NO paint on it. TRK-3475
    // pinned this at 0.88 to stop the ground flipping with the music; the
    // cost is an even wash the widgets do not carry, which is the owner's
    // 08-30 "the background doesn't look like the widgets". Now that the two
    // contours carry the swirl's visibility on their own, the floor can come
    // down without the strokes going with it. 0 = keep 0.88, so every
    // surface that does not set it is unchanged.
    property real shadowHaloFloor: 0
    // ── TRK-3481 · LIQUID GLASS · owner 2026-08-30 ───────────────────────
    // "what if we made like a liquid glass as the swirls instead ... using
    // the glass materials instead?"
    //
    // Every treatment before this is additive light ON the material, which is
    // why the bar could never equal a widget — it was the widget material
    // PLUS something. This one modulates the material itself: thickness
    // drives ALPHA (premultiplied source-over, so alpha is what darkens), and
    // at zero thickness the pass writes (0,0,0,0) — the glass, untouched.
    // The background match becomes algebra rather than tuning.
    //
    // 0 = OFF and that is the default, so no other surface moves. Setting it
    // takes priority over `paintMode`'s shadow branch.
    property real liquidStrength: 0
    // How much of the material's OWN colour thick glass pools. Not a dye.
    property real liquidPooling: 0.06
    // The light caught where the sheet folds — a caustic, not a rim.
    property real liquidCaustic: 0.5
    // Where a stroke starts. T is thickness relative to the field MEAN, so
    // ~1.0 is the resting ambient haze; only above that is a sheet.
    property real liquidThreshold: 0.95
    // The colour thick glass carries. NOT a dye and NOT `Theme.plum`: the
    // first cut used plum (#ae206c) and the bar grew a hot pink filigree,
    // because a saturated hue multiplied into an ADDITIVE term is a dye by
    // any other name. Real glass going thicker gets DARKER (that is the
    // alpha term) and catches a COOL specular at the fold — the same ice the
    // GlassEdge sheen already uses. So this is glacier, and it is spent
    // almost entirely on the caustic.
    property color liquidPoolColor: Theme.keepLookHot
    // ── TRK-3488 · refraction ────────────────────────────────────────────
    // The item the sheet bends — for the bar, `SkyBehind`: the real
    // HeadlinerSky rendered screen-aligned INSIDE this window so it can be
    // sampled. null = off; `bg` then falls back to the dye buffer so the
    // sampler is never unbound.
    property var refractSource: null
    property real refractAmount: 0
    property real refractDispersion: 0.45
    property real refractVScale: 1.0

    // WIP-338 — how much DYE the ambient stirrers lay down as they move. This
    // was effectively 0 (see _ambientStep), which is why the paint went
    // invisible at rest: the field was being stirred and never fed. Deliberately
    // an order below an interaction splat — this is the resting glow the card
    // keeps, not a stroke. Turn it to 0 to get the old behaviour back.
    property real ambientDye: 0.14
    // ── TRK-3484 · EVEN SWEEP · owner 2026-08-30 ─────────────────────────
    // The stirrers ride `Math.sin`, whose SPEED goes to zero at its turning
    // points. They therefore linger at the two ends of their travel and race
    // through the middle — and since dye is laid per unit TIME (WIP-648's
    // law), the field ends up pooled at both ends of the bar with a starved
    // centre. On a 22.9:1 strip that is unmistakable: the owner's 2026-08-30
    // screenshot shows two isolated patches at the ends and an empty middle.
    //
    // A triangle wave has CONSTANT speed, so the same three stirrers lay dye
    // uniformly across the width. false keeps the sine exactly, so every
    // other surface is unchanged — and on a squarer host the dwell is far
    // less visible, which is why this was never noticed anywhere else.
    property bool ambientEvenSweep: false
    // ── TRK-3493 · VORTEX INJECTION · owner 2026-08-31 ───────────────────
    // "is there a different motion it can do by itself?"
    //
    // The stirrers push dye ALONG their own travel, which makes ribbons that
    // happen to curl at the ends. Pushing PERPENDICULAR to travel instead
    // shears the fluid across the stroke, and shear is what actually rolls up
    // into a vortex — the solver's vorticity confinement then keeps the eddy
    // tight once it forms. Same stirrers, same dye, one rotated vector, and
    // the field stops drifting and starts spinning.
    //
    // 0 = the shipped along-path push, so every other surface is unchanged.
    // 1 = fully perpendicular. Between is a spiral, which is what a real
    // stirred fluid does: it is dragged AND sheared at once.
    property real ambientVortex: 0
    // ── the current ──────────────────────────────────────────────────────
    // A slow persistent drift added to every ambient push. Without one, dye
    // pools wherever the stirrers happen to spend time and the middle of a
    // wide surface starves — which is exactly what the owner photographed on
    // the bar. A current carries material through the whole field instead.
    // x,y in UV per unit of the stirrer's own strength; 0,0 = off.
    property real ambientCurrentX: 0
    property real ambientCurrentY: 0
    // ── TRK-3494 · DRIVE IT TO THE MUSIC · owner 2026-08-31 ──────────────
    // "i wanna drive it a lot harder so you can actually see it to the music."
    //
    // The shipped boost is `1 + 0.7*bass + 0.5*pulse` — a nudge, which is why
    // the field barely acknowledges a track. This scales the AC part of that,
    // so 1.0 is byte-identical to the shipped behaviour and every other
    // surface stays where it is, while the bar can be driven far harder.
    //
    // ⚠ Deliberately scales only the music-dependent term. The resting field
    // is untouched, so when the audio stops — bass, pulse and kick all decay
    // to 0 — the surface returns to exactly the calm it had before, with no
    // state to reset and no transition to write.
    property real audioDrive: 1.0
    // A beat also has to be SEEN, not just felt as speed. On a kick the
    // stirrers lay extra dye, so a transient puffs new material into the
    // field rather than merely pushing what is already there faster.
    property real audioDyeKick: 0
    property real audioKick: 0
    // ── TRK-3495 · A SPECTRUM MADE OF LIQUID · owner 2026-08-31 ──────────
    // "do per band spectrum ... i don't want lines, i want it to look like
    // waves or whatever ... something bad ass, not plain and basic."
    //
    // So this is not a graph drawn over the surface. The BANDS DRIVE THE
    // FLUID: each entry owns a slice of the width, and a stirrer passing
    // through that slice is pushed and fed in proportion to that band's
    // energy. Bass boils one end, air shimmers the other, and everything
    // between is the solver's own turbulence responding per frequency.
    //
    // The result is a spectrum you can only get this way — it churns, it
    // overshoots, it carries momentum between bands, and it never looks like
    // a bar chart because there are no bars anywhere in it.
    //
    // Empty (the default) = no spectrum term at all, so every other surface
    // is untouched.
    property var audioSpectrum: []
    property real spectrumDrive: 0
    // ── TRK-3497 · colour on the contours, only while music plays ────────
    // The swirl is a black occluder with near-white filigree, so a beat can
    // only ever make it BRIGHTER — never different. Hue is the strongest
    // signal of the three, and it is the one this treatment has never used.
    // Only the CONTOURS take the tint: colouring the base glow as well would
    // wash the whole bar, where colouring the filigree makes the lines
    // themselves burn while the ground stays the material's own dark.
    // 0 = the shipped monochrome swirl, so silence is byte-identical.
    property color contourColor: Theme.keepLookHot
    property real contourTintAmount: 0
    // T-0185: a colour of its own for the second contour (`shadowFilament`), so the two contours can be two colours in
    // threads of their own. 0 = the second contour takes `contourColor` with the first, as before.
    property color contourColor2: Theme.keepLookHot
    property real contourTint2Amount: 0

    // Band energy at a normalised x, linearly interpolated so the slices
    // blend into one another rather than stepping — stepping is what would
    // make it read as bars.
    function _bandAt(x) {
        const n = audioSpectrum.length;
        if (n === 0 || spectrumDrive <= 0) return 0;
        if (n === 1) return audioSpectrum[0];
        const t = Math.max(0, Math.min(0.9999, x)) * (n - 1);
        const i = Math.floor(t), f = t - i;
        const a = audioSpectrum[i] || 0;
        const b = audioSpectrum[Math.min(n - 1, i + 1)] || 0;
        return a * (1 - f) + b * f;
    }
    property real curlAmp: 1.0          // × 50 = reference: curl 50 (bar)
    property real decayRate: 0.34       // reference: densityDissipation 0.34
    property real velocityDecay: 0.16   // reference: velocityDissipation 0.16
    property real force: 5200           // reference: force 5200
    // TRK-3474 — the pointer's own strength dial. `force` is shared by the
    // hand and the ambient stirrers, so a tenant tuning its drift slower
    // (the bar's 4300) also weakened the owner's strokes — his hand "feels
    // laggy". 1.0 is byte-neutral for every existing surface; a tenant sets
    // this to give the hand back its push without touching the drift.
    property real pointerForceMul: 1.0
    property real pressureScale: 0.8    // reference: pressure 0.8
    property int  pressureIterations: 22// reference: pressureIterations 22
    property real injectGain: 1.0
    property real intensity: 1.0        // user dial (Settings → Appearance →
                                        // Living paint); scales every deposit
    property real introStrength: 1.0    // big panels want a softer opening
    property string introMode: "bar"    // reference: 'bar' | 'loop'
    // Seconds after ignite() before `_introStep` deposits (t < 0 is a
    // blank). The live-html bar intro wants 0.4. Chips set 0: that wait
    // is why some buttons came up sharp (intro already finished off-
    // screen) and others faded in blurred (you watched t<0 then a 1.3 s
    // loop). Bar.qml does not set this — default stays 0.4.
    property real introDelay: 0.4
    property bool interactive: false
    property bool playIntroOnLoad: true
    property int  lingerMs: 12000       // reference: sleepMs 12000
    // What is left on screen once the sim has gone to sleep. The buffers keep
    // their last frame and nothing is being stepped, so this is a free static
    // image — see the long note on the display layer's `opacity` below.
    property real restOpacity: 0.62
    // The reference steps on requestAnimationFrame, i.e. 60 Hz. This build's
    // panel is 144 Hz, and a FrameAnimation follows the panel — so the ported
    // solver was stepping its 30 passes 2.4× more often than the thing it is a
    // port OF. That buys nothing (advection and vorticity are both dt-scaled,
    // so the field is the same) and costs 2.4× the CPU, which is most of the
    // idle-cost regression. Step at the reference's rate and let the display
    // pass run at panel rate off the frozen dye. 0 = follow the panel.
    // Defaulted from the quality ladder (`_tierCfg`, far below). At the default
    // tier this is 60 — exactly the value it has always carried — so the ladder
    // changes no surface until something selects another rung, and a tenant
    // that assigns this explicitly still wins.
    // ⚠ 0 means UNCAPPED here, not frozen. The floor tier freezes through
    // `_frozen`; zeroing this would mean the opposite of what it looks like.
    property int  maxStepHz: root._tierCfg !== undefined ? root._tierCfg.step_hz : 60

    // ── simulation resolution. reference: simShort/simCap, dyeShort/dyeCap ──
    // simShort/simCap are NOT tier levers. The measured per-pass breakdown puts
    // the whole sim-resolution chain at ~0.001 ms a link (22 pressure
    // iterations are 0.024 ms together) while the two DYE passes plus the
    // mipmap are 0.207 ms of the bar's 0.405 ms step — so the dye resolution is
    // where a tier can buy anything, and the pressure solve stays whole.
    property int simShort: 96
    property int simCap: 1024
    property int dyeShort: root._tierCfg !== undefined ? root._tierCfg.dye_short : 224
    property int dyeCap: root._tierCfg !== undefined ? root._tierCfg.dye_cap : 2304

    // ── NATIVE DYE DENSITY (T-0088) ──────────────────────────────────
    // The two numbers above are the dye grid the paint was TUNED on: a panel
    // 1920 device pixels wide, where the bar's dye is 2304 texels across 1920
    // pixels. `_fit` works from the item's ASPECT alone, so that grid was the
    // same grid on every panel. On a 4K one (3840 device pixels across, as a
    // scale-2 layout or as a 3840-wide one) the same 2304 texels were stretched
    // 1.67x, and no rebuild filter can draw pigment the dye never held.
    //
    // So the DYE grid grows with the panel, by ONE factor on both sides
    // (`_dyeUp`, below). Only the dye: the velocity / pressure grid is fitted
    // exactly as before, so the solver steps what it always stepped, and the
    // field is the same field drawn finer. The factor has five limits:
    //   · never under the tuned grid: it is at least 1, and on a panel up to
    //     1920 device pixels wide it IS 1, so every surface there computes the
    //     grid it always computed, to the texel;
    //   · never past one dye texel per device pixel: more than that is thrown
    //     away by the display pass, so it is never allocated (a chip already
    //     holds more than one, 1.4 to 4 on the sizes measured, and stays as it is);
    //   · never past the panel's own share (device width / 1920): a full-screen
    //     wall keeps the softness it was tuned with, at any size;
    //   · never past `dyeNativeMax` times the tuned grid (1 = the tuned grid on
    //     every panel, which is this file before this section);
    //   · never past `dyeTexelBudget` texels in all. A texel is 8 bytes and
    //     there are two dye buffers, one with a mip chain: 2.5 Mi texels is at
    //     most about 47 MB, and the 4K bar with its air takes 2.27 M of them.
    // A lower tier keeps its share: `medium` (cap 1536 of 2304) aims at two
    // thirds of native, as it is two thirds of `full` on a 1920 panel.
    property real dyeNativeMax: 2.0
    property int dyeTexelBudget: 2621440

    // ── music (bind from Beat; all 0..1) ─────────────────────────────
    property real audioBass: 0
    property real audioMid: 0
    property real audioHigh: 0
    property real audioPulse: 0
    property bool musicActive: false

    // ── the top-edge dissolve ────────────────────────────────────────
    // Height, IN PIXELS, of a band at the TOP of this item over which the
    // material ramps out to nothing. 0 is off and is the shipped edge.
    //
    // In pixels rather than as a fraction on purpose: the caller is placing
    // this against a screen edge and thinks in pixels, and the shader wants
    // a fraction of the item — doing that conversion here is the only place
    // that knows both numbers. `height` is the FULL item height, half of
    // which may be off-screen, which is exactly why a caller should not be
    // asked to work the fraction out itself.
    //
    // ⚠ This does NOT change the field. It scales the display pass's output
    // in a band; the solver, the grid, the splats and the dye are untouched.
    // A host wanting more field must MOVE this item, never resize it — the
    // sim grid is fitted from the aspect (see `_fit`), so a resize re-grids
    // the simulation and the seam becomes a different field.
    property real dissolveH: 0
    readonly property real _dissolveFrac:
        height > 0 ? Math.max(0, dissolveH) / height : 0

    // ═════════════════════════════════════════════════════════════════════
    //  THE OPEN TOP · owner 2026-11-27
    //
    //  "what i want is it to in a sense look like there no top edge and when
    //  the swirls swirls they also swirl freely above and slowly fade away as
    //  something like that or fog ect would in real like … right now there
    //  trapped … i want it to seem like there swirl without the look of it
    //  hitting the top celiing instead slowly fade away … it has to look
    //  natural and stay the same as how its built now."
    //
    //  EVERYTHING IN THIS SECTION DEFAULTS TO OFF, and a host that sets none
    //  of it does not merely take untaken branches: it loads the same four
    //  compiled shaders it loaded before this section existed (`_sfx` below).
    //
    //  WHY THE PAINT LOOKED TRAPPED. Not a look — a boundary. The solver has
    //  a wall on all four sides of the item (swirl_divergence.frag mirrors
    //  the normal velocity at each edge), the item's top edge is the bar's
    //  top edge, and so the fluid is turned sideways along it. The display
    //  pass then dims the paint to 18% across the top 26 px, which hides the
    //  wall and is the dark band along the top of the bar. Both earlier
    //  attempts at this (`dissolveH` above, 08-28; Bar.qml's reach, 09-07)
    //  faded the PICTURE. The fluid still hit a wall, so it still looked
    //  like a fluid hitting a wall, behind a gradient.
    //
    //  WHAT THIS DOES INSTEAD.
    //   1. THE TANK KEEPS ITS SHAPE; AIR IS ADDED ABOVE IT. `headroom` px.
    //      The item grows by that much, but the rectangle it used to be —
    //      the TANK — is what the grid fit, the aspect, every stroke and
    //      every radius are still measured from, so the bar's own field is
    //      the field it was. (Bar.qml's standing objection to resizing —
    //      "the seam would not extend; it would become a different field" —
    //      is answered by carrying each fragment back into tank coordinates
    //      in swirl_splat.frag rather than by not growing.)
    //   2. THE LID IS MOVED, NOT REMOVED. It sits at the top of the headroom
    //      and the air under it absorbs, so nothing ever reaches it. A true
    //      open pressure boundary was built first and measured: with this
    //      solver's 22 Jacobi sweeps the whole column falls through the
    //      floor. swirl_advect.frag keeps the numbers.
    //   3. WEIGHT REPLACES THE WALL. Fog is heavier than air. `weight` is a
    //      downward force on paint in proportion to how much paint there
    //      is, ramped in over `liftFrom`..`liftTo` px above the rim. Clear
    //      air passes freely; an eddy with momentum overshoots, slows, and
    //      falls back. That is the entire difference between a ceiling and
    //      a surface.
    //   4. IT THINS AS IT RISES, AND THE AIR UP THERE IS STILL. `airThin`,
    //      `airDrag`. In the field, not in the picture.
    //   5. FRESH PAINT IS WARM. `heatGain` / `heatLoss` / `lift`: the second
    //      scalar every smoke solver carries. It is what makes a wisp climb,
    //      stall and hang instead of merely being thrown.
    //   6. A DRAUGHT. `wind`: slow divergence-free noise above the rim, so
    //      the top of the fog rolls instead of lying flat.
    //
    //  MEASURED (tools/t-mass.mjs, 3 seeds x 108 s, bar settings): mean dye
    //  in the visible bar 0.488 with the lid on, 0.506 with it moved; in the
    //  top quarter of the bar 0.3884 against 0.3890. The bar is as full as
    //  it was. What rises is surplus, not the bar draining.
    // ═════════════════════════════════════════════════════════════════════
    // Px of open air above the tank. THE HOST ADDS THIS TO `height` and
    // leaves the item's bottom where it was; it must not otherwise resize.
    property real headroom: 0
    // 0 = the shipped top edge. 1 = the space above the rim is open air:
    // the altitude terms in the solver run and the display lets the paint
    // through the rim instead of dimming it into it.
    property real openTop: 0
    // Px above the rim by which the fog is gone. The envelope in the display
    // pass closes over the top 30% of this; keep it under `headroom` by at
    // least `spongePx`.
    property real fogReach: 110
    // Dye is lost this many times faster at the top of the reach than at the
    // rim, on a ramp of (height / reach) ^ airThinShape.
    property real airThin: 0
    property real airThinShape: 1.0
    // The same for velocity. Shape under 1: the air is still from just above
    // the rim (see swirl_advect.frag for the fog bank this prevents).
    property real airDrag: 0
    property real airDragShape: 0.5
    // The absorbing layer under the far lid: strength (1/s) for dye and for
    // velocity, and its depth in px.
    property real spongeDye: 0
    property real spongeVel: 0
    property real spongePx: 0
    // Heat. Gain = how quickly laid dye brings a texel to source temperature
    // (0 = no heat channel); loss = its own cooling rate, 1/s.
    property real heatGain: 0
    property real heatLoss: 0
    // THE BED (owner 2026-11-28: "the whole bottom bar was only those swirls
    // … all the way across they stay full and swirling without seeing
    // anything behind it"). Pale dye fed into the whole tank, dye units per
    // second; the solver's own decay balances it into a steady body of fog
    // that the stirrers fold and the eddies throw over the rim. 0 = none.
    // `fogBedTop` is where the feed stops, in tank heights from the rim.
    // swirl_splat.frag carries the argument.
    property real fogBed: 0
    property real fogBedTop: -0.02
    property real fogBedWobble: 0.08    // how far that limit wanders along the bar
    // 1 = the fog keeps its full strength into the bar's two ends and foot
    // (the corner dimming is a plate's treatment; a bar that IS the fog has
    // no plate there to be the bar instead). Fog renderer only.
    property real fogEnds: 0
    // The bed's colour. Dark, where the bar is all fog: swirls only show as
    // one thing folding through another (swirl_splat.frag).
    property color fogBedColor: "#d8c4d2"
    // ── MAKING THE SWIRLS SHOW IN SOLID FOG · owner 2026-11-28 ───────────
    // "the swirls look too tiny or flat almost like there isn't any i want
    // them to look like they did when i moved my mouse over them … real
    // swirls all around." Three things, each off at 0:
    //   ambientRoam  two more hands, stirring in slow circles as they drift
    //                along the bar — what his pointer was doing, kept up
    //                when he is not there (`_roamStep`)
    //   fogBody      thicker-than-around reads lighter, thinner darker
    //   fogFolds     the fog banded along its own levels, so every spiral
    //                the solver winds becomes lines (`fogFoldGain` = how
    //                strongly); and fogBillow, relief at the scale of the
    //                big forms. swirl_view.frag argues all three.
    property real ambientRoam: 0
    property real fogBody: 0
    property real fogFolds: 0
    property real fogFoldGain: 1.0
    property real fogBillow: 0
    property var _roam: null
    // Slots 4 and 5 are the intro's while it plays and nobody's afterwards.
    function _roamStep() {
        if (!(ambientRoam > 0) || _introAt >= 0) return;
        if (_roam === null)
            _roam = [0, 1].map(i => ({ ph: Math.random() * 6.28, sw: Math.random() * 6.28,
                                       dir: i ? -1 : 1, has: false, px: 0, py: 0 }));
        const ts = time, A = _asp;
        for (let i = 0; i < 2; i++) {
            const r = _roam[i];
            const cx = 0.5 + 0.44 * (2 / Math.PI) * Math.asin(Math.sin((i ? 0.047 : 0.036) * ts * 6.28 + r.sw));
            const a = r.dir * (i ? 4.4 : 3.6) * ts + r.ph;
            const ry = 0.15 + 0.04 * Math.sin(0.31 * ts + r.ph);
            const x = cx + (ry / A) * 1.25 * Math.cos(a), y = 0.30 + ry * Math.sin(a);
            if (r.has)
                _strokeSlot(4 + i, r.px, r.py, x, y, x - r.px, y - r.py,
                            { strength: 0.55 * ambientRoam * _rateMul, dyeMul: _dyeMul,
                              forceMul: 0.9 * pointerForceMul * ambientRoam });
            r.px = x; r.py = y; r.has = true;
        }
    }
    // ── LIGHTNING · owner 2026-11-28 ─────────────────────────────────────
    // "when the music plays we could do like how lighting looking behind
    // clouds at night but to the beat of the music … the clouds light up
    // bright and with outlines of them."
    //
    // `strike(nx, strength)` puts a flash BEHIND the fog at nx (0..1). The
    // host calls it on a beat; nothing here listens to audio. Two can burn
    // at once and a third takes the older one's place. A flash is a hard
    // strike, a gap, a weaker re-strike and an afterglow — one pulse reads
    // as a lamp. swirl_view.frag draws it and argues the look.
    //
    // It is light, not dye and not force (the WIP-648 law: a beat is an
    // event, and events lay no paint), so a hundred strikes leave the field
    // exactly as it was and silence is the fog with no flash in it.
    property color boltColor: Theme.keepLookPeak
    property real boltGain: 1.6
    property real boltReach: 190        // px; each flash draws its own up to ~2x this
    property var _bolts: [null, null]
    // ── THINGS INSIDE THE FOG · owner 2026-11-28 ─────────────────────────
    // "can that actual song notes lyrics itself come through the actual
    // swirls not layed ontop of it? … as if say i was walking through it
    // myself." `inlaySource` is any Item in this window, the size of this
    // one; it is taken as a texture (and hidden) and the fog is drawn with
    // it standing inside: swirl_view.frag § SOMETHING STANDING IN THE FOG.
    //   inlayDepth  0 = on the surface (the same picture as laying it on
    //               top) · ~0.3 = wisps cross it · past 0.5 it sinks into
    //               the body, 1 = gone. Animate it to bring a thing out of
    //               the fog and send it back.
    //   inlayGlow   how much its own light spills onto the fog round it
    //   inlaySoft   how far the fog in front blurs it (mip levels)
    //
    // ⚠ The source is DATA, not a picture: each thing's colour says how deep
    // it is (red, 0 surface … 1 lost) and which of the three lights below it
    // is (green = inlayWarm, blue = inlayCool, neither = inlayColor); its
    // opacity is how much of it there is. FogMusic.qml is the one that
    // writes it. `inlayDepth` is then the depth of a thing that says 0.
    property Item inlaySource: null
    property real inlayAmount: 1.0
    property real inlayDepth: 0.14
    property real inlayGlow: 1.3
    property real inlaySoft: 3.0
    // where a lyric line runs from and to, 0…1 of this item's width: its
    // letters form and leave one after another along it
    property real inlayLineX0: 0.03
    // ── THE LYRIC'S RIBBON (swirl_view.frag § ribbonLight) ───────────────
    // A sheaf of glowing strands along the lyric line, from `inlayLineX0` to
    // `inlayLineX1`. One per layer of `inlaySource`; each follows the stage
    // of the line in that layer (−1 = no line). `ribbonGain` 0 = none.
    property real ribbonStage0: -1
    property real ribbonStage1: -1
    property real ribbonY: 0.5              // the line's centre, 0…1 of this item's height
    property real ribbonGain: 0
    property real ribbonHalf: 15            // px the strands wander either side of the centre
    property color ribbonFrom: "#5fe0d2"
    property color ribbonTo: "#ff4638"
    // px the host has raised this item above its usual seat (BarSeam.barLift):
    // the screen's bottom edge is that much lower in the tank
    property real footLift: 0
    property real inlayLineX1: 0.45
    // everything in the source at least this deep: 1 = the fog has all of
    // it. Ease it to bring the whole view out of the fog and to let the fog
    // take it back (this IS "lyrics off").
    property real inlayErode: 0
    // Sheets of the same fog sliding past in front (0 = none), and how fast
    // each of the two goes, in item widths per second.
    // 0…1: the glow at the foot lights the billows from below (their
    // undersides catch it) instead of lifting the whole bank evenly
    property real fogUnderlight: 0
    // ── HEAPED CLOUD (swirl_view.frag § HEAPED CLOUD) ────────────────────
    // 1 = the fog is drawn as three layers of rounded puffs built on the
    // fluid, lit from low and to the left by `fogGlow`; 0 = the fluid as it is.
    property real fogCloud: 0
    property real fogCloudPx: 380           // the near layer's puff tile, px
    property real fogCloudBulge: 1.5        // how far the heaps raise and lower a layer's top
    property real fogCloudMist: 0.85        // the mist of `fogGlow` along the foot
    property color fogCloudBody: "#35143e"  // the cloud's own colour, in shade
    property real fogCloudHaze: 0.6         // how far the back layers sink into `fogAmb`
    property color fogCloudCool: "#123f48"  // a second, cool cloud that mixes with the first …
    property real fogCloudCoolMix: 0        // … this much (0 = none; the music palette raises it)
    Image { id: puffImg; source: Qt.resolvedUrl("textures/cloud-puff.png"); visible: false; smooth: true; mipmap: true }
    ShaderEffectSource {
        id: puffBuf
        sourceItem: puffImg
        hideSource: true; live: false; smooth: true; mipmap: true
        wrapMode: ShaderEffectSource.Repeat
        textureSize: Qt.size(512, 512)
        visible: false; width: 1; height: 1
    }
    property real fogSheets: 0
    property real fogSheetSpeedA: 0.011
    property real fogSheetSpeedB: 0.024
    // ── THE FOG GOES QUIET BEHIND THE CONTROLS ───────────────────────────
    // `calmSource`: an Item in this window, the size of this one, whose RED
    // says where a control stands (soft-edged shapes; 1 = fully calm). The
    // fog there is read out of focus, flat and a shade darker, and lightning
    // behind it is held back (swirl_view.frag § BEHIND A CONTROL). `calmGain`
    // 0 = off. The host draws the islands themselves; this is only the fog's
    // manners behind them.
    property Item calmSource: null
    property real calmGain: 1.0
    ShaderEffectSource {
        id: calmBuf
        sourceItem: root.calmSource
        // mip-mapped: the fog reads it a few levels down, which is what gives
        // the quiet its soft edge without a blur pass
        hideSource: true; live: true; smooth: true; mipmap: true
        wrapMode: ShaderEffectSource.ClampToEdge
        visible: false; width: 1; height: 1
    }
    property real inlayClear: 0         // how much the fog DARKENS round a thing. 0: "never darker" (owner)
    property color inlayColor: "#eef6ff"
    property color inlayWarm: "#ff9a4d"
    property color inlayCool: "#bfe6ff"
    ShaderEffectSource {
        id: inlayBuf
        sourceItem: root.inlaySource
        hideSource: true; live: true; mipmap: true; smooth: true
        wrapMode: ShaderEffectSource.ClampToEdge
        visible: false; width: 1; height: 1
    }
    // Each strike carries its own colour (`color` omitted = `boltColor`), so
    // two burning at once are two lights and a host can colour the beat.
    property color _boltC0: boltColor
    property color _boltC1: boltColor
    function strike(nx, strength, color) {
        if (fog <= 0) return;
        const b = _bolts;
        const i = (!b[0] || (b[1] && b[0].t0 <= b[1].t0)) ? 0 : 1;
        if (i === 0) _boltC0 = color === undefined ? boltColor : color;
        else _boltC1 = color === undefined ? boltColor : color;
        b[i] = { x: nx, y: 0.10 + 0.25 * Math.random(), t0: time,
                 // how bright: a small hit is still a flash, only a small one
                 s: 0.5 + 0.5 * (strength === undefined ? 1 : strength),
                 // "Bigger hits light more of the cloud" (owner direction §3)
                 r: boltReach * (0.45 + 2.0 * Math.pow(strength === undefined ? 1 : strength, 2)) * (0.8 + 0.4 * Math.random()),
                 again: 0.06 + 0.07 * Math.random() };
        _bolts = b;
        _boltLive = true;      // a strike puts the solver back on its full rate at once
    }
    function _boltStep() {
        let live = false;
        for (let i = 0; i < 2; i++) {
            const b = _bolts[i];
            let v = Qt.vector4d(0, 0, 0, 1);
            if (b) {
                const t = time - b.t0;
                if (t >= 0 && t <= 1.6) {
                    const a = b.again;
                    const k = Math.exp(-t / 0.05) + (t > a ? 0.7 * Math.exp(-(t - a) / 0.07) : 0)
                            + (t > 2.2 * a ? 0.4 * Math.exp(-(t - 2.2 * a) / 0.24) : 0);
                    v = Qt.vector4d(b.x, b.y, b.s * k * boltGain, b.r);
                    live = true;
                } else {
                    _bolts[i] = null;
                }
            }
            // straight into the display pass (see PER-STEP UNIFORMS)
            if (i === 0) view.bolt0 = v; else view.bolt1 = v;
        }
        return live;
    }
    // Buoyancy, cells/s² per unit heat, and weight, cells/s² per unit of dye
    // luminance; both ramped in from `liftFrom` to `liftTo` px above the rim
    // (negative = inside the bar) and zero below that, so the tank's own
    // motion is given nothing new to fight.
    property real lift: 0
    property real weight: 0
    property real liftFrom: 0
    property real liftTo: 40
    // The draught: strength (cells/s²), eddy size (px), drift speed.
    property real wind: 0
    property real windPx: 190
    property real windSpeed: 0.08
    // SHARP ADVECTION for the dye, 0..1 (MacCormack; swirl_advect.frag).
    // Costs no pass and — measured on the 780M — no time.
    property real advectSharp: 0
    // How much density has evaporated by the top of the reach (dye units),
    // on a ramp of (height / reach) ^ fogEvapShape, and how far the field is
    // softened by then (mip levels). These two are what make the fade slow
    // and its edge ragged; swirl_view.frag argues both.
    property real fogEvap: 0
    property real fogEvapShape: 1.0
    property real fogSoften: 0

    // ═════════════════════════════════════════════════════════════════════
    //  LIVING FOG · owner 2026-11-27, same evening
    //
    //  "can you by any means make the swirls even more real and alive then
    //  what they are now more in depth more detail more everything in a
    //  sense as if it were real clouds or fog swirling right in front of you"
    //
    //  `fog` = 0 is OFF and the display draws the shipped paint / shadow /
    //  liquid treatments. Above 0 the SAME solved field is drawn by a volume
    //  renderer instead of a paint renderer — Beer–Lambert opacity, relief
    //  modelled by a key light at two scales, cone-traced self-shadow,
    //  two-octave multiple scattering, a lit thin edge, occluded ambient,
    //  the seam's own glow, detail carried by the flow, and a second layer
    //  behind the first made of the half of the tank that hangs below the
    //  screen. swirl_view.frag's `fogColor()` carries each mechanism and its
    //  source. It does not need the open top and the open top does not need
    //  it: the fog renderer may be put on a closed panel.
    //
    //  ⚠ CALIBRATED AGAINST THE PAINT, NOT BY EYE. Fog density follows the
    //  dye's LUMINANCE (`fogDark` 0) with a contrast on it (`fogContrast`),
    //  so the fog stands where the paint is bright today and the dark two
    //  thirds of the ramp stay dark. The first cut measured dye by its
    //  channel max and veiled the whole plate at twice the paint's mean.
    // ═════════════════════════════════════════════════════════════════════
    property real fog: 0
    property real fogSigma: 3.6         // density -> optical depth
    property real fogContrast: 1.8      // contrast on the density (1 = linear)
    property real fogDark: 0            // 0 = density by luminance · 1 = by channel max
    property real fogKeyGain: 2.4
    property real fogAmbGain: 1.3
    property real fogShadow: 1.0        // self-shadow strength
    property real fogRelief: 0.9        // how strongly the forms are modelled
    property real fogGrain: 1.0         // …and the fine relief on them
    property real fogEdge: 1.2          // the lit thin edge
    property real fogVeil: 0.25         // the thin haze around the wisps
    property real fogTint: 0.35         // how much of the dye's HUE the fog keeps
    property real fogLadder: 0.85       // how much of the dye's LIGHTNESS
    property real fogDetail: 0.16       // flow-carried erosion, dye units
    property real fogDetailPx: 46       // its scale
    property real fogCarry: 0.9         // seconds it rides the flow before renewing
    property real fogFar: 0.3           // the layer behind (0 = none)
    // The three lights. Defaulted from Theme so the fog wears the look and
    // this file invents no hue: the key is the layer's peak, the ambient is
    // the chrome's own shade (violet on ICE, the deep ember on MAGMA), and
    // the seam's glow is the layer's pale.
    property color fogKey: Theme.keepLookPeak
    property color fogAmb: Theme.lookMagma ? Theme.plumDeep : "#521e72"
    property color fogGlow: Theme.keepLookPale
    property real fogGlowGain: 0.5
    // ── GLOW SHAPE (owner 2026-11-28: "flat, and like something semi-
    // transparent is laid over the fog") ────────────────────────────────
    // The glow used to be painted by HEIGHT alone — an even vertical wash
    // over the whole bar that never went dark. These shape it by the fog's
    // own density instead, so masses light from inside and the air between
    // them goes black. `fogGlowShape: 0` is exactly the old wash.
    property real fogGlowShape: 0       // 0 = the old height-only wash, 1 = full
    property real fogGlowFootPx: 0      // px along the foot that stay lit regardless
    property real fogGlowGamma: 1.0     // >1 opens the darks further
    // Taper the alpha over height and damp the fine relief as the fog thins, so the
    // top fades into the desktop instead of ending in a lacy crust. 0 = as before.
    property real fogSoftTop: 0
    // Rainbow smoke (refs 51-57): hue sweeps along the bar, luminance untouched.
    property real fogRainbow: 0        // 0 = off
    property real fogRainbowSpan: 1.0  // turns of the wheel across the bar
    property real fogRainbowShift: 0   // where the wheel starts
    property real fogRainbowLean: 0.10 // how much the hue also leans with height
    property real fogGlowPx: 70         // height over which the seam's glow halves
    // The direction TO the key light: x, y in the plane of the screen (y is
    // down), z toward the eye. Up and to the left, a little toward you.
    property real fogLightX: -0.45
    property real fogLightY: -1.0
    property real fogLightZ: 0.6

    // ── which build of the four variant shaders this host loads ──────────
    // splat, vorticity, advect and view each exist twice: `x.frag.qsb`,
    // built from the source with NYX_OPEN_TOP unset — the same tokens that
    // file always compiled from — and `x.open.frag.qsb`, built with it set.
    // A host that asks for none of the above gets the first, i.e. exactly
    // what it had. Deliberately not a uniform: see swirl_view.frag's note on
    // what one untaken branch does to a fluid.
    readonly property bool _open: headroom > 0 || openTop > 0 || fog > 0
                                  || advectSharp > 0
    readonly property string _sfx: _open ? ".open" : ""
    // The TANK: the item minus its headroom. With no headroom this is the
    // item, and every expression below that used `height` reads the same
    // number it read before.
    readonly property real _tankH: Math.max(height - Math.max(0, headroom), 1)
    readonly property real _k: height > 0 ? Math.max(height, 1) / _tankH : 1
    readonly property vector4d _tank: Qt.vector4d(_k, _k - 1, _tankH,
                                                  openTop > 0 ? 1 : 0)

    // ── clock ────────────────────────────────────────────────────────
    property real time: 0
    property real dt: 1 / 60

    // ── derived ──────────────────────────────────────────────────────
    // TRK-2937: never 0, never negative, never non-finite. `_fit` turns this
    // into the width and height of eleven ShaderEffect items. Qt drops a
    // ShaderEffect's scene-graph node when either side is <= 0; when the node
    // comes back it is a NEW node and only uniforms that have CHANGED are
    // re-sent, so `mode` on the dye splat stays at the zero the buffer was
    // born with ("velocity") and the pass writes velocity where dye should
    // be — a field with no colour. A zero was reachable from ordinary
    // layout: width-first items sit at `width: 0` with a real height for a
    // frame (ratio 0; `_fit` divides by it → Infinity → NaN → `property int`
    // stores 0), and a 44×19 switch track inside a 1 px inset also passes
    // through width −2 (a negative aspect). 1 only while degenerate: the
    // moment both sides are real this is the ratio it always was, so no
    // laid-out surface (the 2304 px bar included) computes a different grid.
    // (`_tankH`, not `height`: the open top adds air above the tank and the
    // tank is what the field is fitted to. With no headroom `_tankH` IS
    // `Math.max(height, 1)`, the expression this line had.)
    readonly property real _asp: (width > 0 && height > 0)
                                 ? width / _tankH
                                 : 1
    readonly property real _splatRadius: impulseRadius * impulseRadius
    readonly property real _curl: 50.0 * curlAmp
    readonly property real _dyeMul: injectGain * intensity

    // swirl-live.html `_resize`'s fit(): the short side is fixed, the long side
    // follows the aspect, and the whole thing scales down under `cap`. dpr
    // cancels out of the aspect so logical pixels give the same answer.
    //
    // The guard on the way out is not redundant with the guard on `_asp`.
    // It makes "no ShaderEffect ever has a zero side" a property of the
    // function rather than of its caller, so a later lever on `shortSide`
    // or `cap` cannot reopen TRK-2937. `Math.max(8, NaN)` is NaN, and a
    // NaN in a `property int` is 0 — the value that costs the surface its
    // paint — so the finite test comes first and 8 is the floor for both.
    function _fit(shortSide, cap, wantW) {
        const a = (isFinite(_asp) && _asp > 0) ? _asp : 1;
        let rw, rh;
        if (a >= 1) { rh = shortSide; rw = shortSide * a; }
        else        { rw = shortSide; rh = shortSide / a; }
        const s = Math.min(1, cap / Math.max(rw, rh));
        const v = Math.round((wantW ? rw : rh) * s);
        return isFinite(v) ? Math.max(8, v) : 8;
    }
    // Rows for the whole domain: the tank's own count, scaled by how much
    // taller the item is than its tank, so a texel is the size it was and a
    // headroom of 0 returns `n` untouched (`_fit` already floors at 8).
    function _rows(n) { return Math.max(8, Math.round(n * _k)); }
    readonly property int _simW: _fit(simShort, simCap, true)
    readonly property int _simH: _rows(_fit(simShort, simCap, false))
    // T-0088 · how far the dye grid may grow over its tuned size (see NATIVE
    // DYE DENSITY above). PURE: it reads nothing but its arguments, so
    // tests/test_fable_4k_swirl_engine.py runs this very text.
    //   w0, h0    the tuned dye grid of the tank, texels
    //   rows0     the tuned row count of the whole item (tank + headroom)
    //   pxW, pxH  the tank in DEVICE pixels
    //   share     this panel's device width over the 1920 the grid was tuned on
    //   tier      this tier's share of the full tier's dye (1 on full and high)
    //   most      the host's ceiling (`dyeNativeMax`)
    //   budget    the texel ceiling (`dyeTexelBudget`)
    // Anything degenerate or not a number answers 1, the tuned grid: the same
    // rule as `_asp` and `_fit` (TRK-2937), so this cannot hand a ShaderEffect a
    // side it did not have before.
    function _dyeScale(w0, h0, rows0, pxW, pxH, share, tier, most, budget) {
        if (!(w0 > 0) || !(h0 > 0) || !(rows0 > 0) || !(pxW > 0) || !(pxH > 0)) return 1;
        const native = tier * Math.max(pxW / w0, pxH / h0);
        const room = Math.sqrt(budget / (w0 * rows0));
        const u = Math.min(most, share, native, room);
        return (isFinite(u) && u > 1) ? u : 1;
    }
    // The panel the paint is shown on, and its device pixels per layout pixel.
    // `dyeScreen` is the host's own window's screen; left null it is the
    // desktop screen, the one Theme.dpr is read from (the shell runs one ratio
    // per machine). A host on a panel with another ratio hands its screen over
    // ONCE, from its top-level window, as Theme.dprFor asks.
    // Never the attached screen object: tearing down an item that holds one
    // walks every connection on the QScreen (settings-freeze-1212, held by
    // scripts/check-freeze.py), and Start cards and Settings pages build and
    // drop swirls freely. With no screen at all the width is 0, the share is
    // 0, and `_dyeScale` answers 1: the tuned grid.
    property var dyeScreen: null
    readonly property var _panel: dyeScreen ? dyeScreen : Prefs.deskScreen
    readonly property real _dpr: Theme.dprFor(_panel)
    readonly property real _panelPx: (_panel && _panel.width > 0) ? _panel.width * _dpr : 0
    readonly property real _dyeUp: {
        // degenerate for a frame (the same test as `_asp`): the tuned grid. `_tankH` is floored at 1 and would
        // otherwise read as one real pixel of height.
        if (!(width > 0) || !(height > 0)) return 1;
        const w0 = _fit(dyeShort, dyeCap, true), h0 = _fit(dyeShort, dyeCap, false);
        const full = Theme.swirlTiers["full"];
        const tier = (full !== undefined && full.dye_cap > 0) ? Math.min(1, dyeCap / full.dye_cap) : 1;
        return _dyeScale(w0, h0, _rows(h0), width * _dpr, _tankH * _dpr,
                         _panelPx / 1920, tier, dyeNativeMax, dyeTexelBudget);
    }
    // At `_dyeUp` 1 both lines are the lines they replace: `_fit` returns a
    // whole number of at least 8, and rounding that times 1 is that number.
    readonly property int _dyeW: Math.max(8, Math.round(_fit(dyeShort, dyeCap, true) * _dyeUp))
    readonly property int _dyeH: _rows(Math.max(8, Math.round(_fit(dyeShort, dyeCap, false) * _dyeUp)))
    readonly property vector4d _texel: Qt.vector4d(1 / _simW, 1 / _simH, 0, 0)

    // ── splat slots. 0 = pointer · 1–3 = ambient stirrers · 4–5 = intro ──
    // sA = x0,y0,x1,y1 · sB = n,radius,velX,velY · sC = dyeStrength,seed
    //
    // ── PER-STEP UNIFORMS ARE WRITTEN, NOT BOUND (bar-fog-perf 2026-12-01) ──
    // These used to be root properties that both splat passes BOUND to
    // (`property vector4d sA1: root.sA1` ×2), with `time`, `dt` and the
    // bolts the same way. Measured on the test machine in the full-shell fence: those
    // bindings were ~11% of one core on the GUI thread for the bar alone —
    // re-evaluating a QML binding into a ShaderEffect costs far more than the
    // write it ends in. The values are now written straight into the passes
    // by the step (`_setSlot`, `_pushClock`, `_boltStep`): the same numbers
    // reach the same uniforms in the same frame, and every value that is
    // static per host is still an ordinary binding below.

    // ── wake policy ──────────────────────────────────────────────────
    // THE WINDOW GATE (WIP-245). `visible` on an ITEM does not follow the
    // WINDOW: when the Launcher sinks, its PanelWindow unmaps while every
    // item inside it stays `visible: true`. The FrameAnimation below is
    // driven by the global animation timer, not the window's render loop —
    // the old note here claiming "it stops with the window" was written
    // for a one-window app and is false in this shell — so with the 3.4 s
    // intro still live at close, the sim kept mutating uniforms and
    // marking items dirty in an unexposed window. That is
    // QQuickItemPrivate::addToDirtyList(), the exact WIP-230 segfault,
    // and it fired twice more (20:24, 20:26) from THIS component after
    // WIP-230 gated only the Launcher's reflections. Everything that
    // steps the sim derives from `running`, so the window's real
    // visibility gates it here, once, for every host of this component.
    // …and WIP-245's first cut still crashed ON OPEN (owner repro ×2,
    // 21:41–21:42, same addToDirtyList under a posted event): QWindow's
    // `visible` flips true at show(), a beat BEFORE the compositor has
    // mapped the layer surface — Wayland mapping needs a configure
    // round-trip — so gating on `visible` alone let the sim tick inside a
    // window whose scene graph was still being brought up. The gate is
    // now two-stage: window visible, THEN a settle delay before the sim
    // may run. 250 ms is invisible behind the menu's rise animation and
    // comfortably past the map/configure handshake.
    readonly property var _win: Window.window
    readonly property bool _winVisible: _win !== null && _win.visible
    property bool windowExposed: false
    on_WinVisibleChanged: {
        if (_winVisible) settle.restart();
        else { settle.stop(); windowExposed = false; }
    }
    Timer {
        id: settle
        interval: 250
        onTriggered: root.windowExposed = true
    }
    // ── never sleeps (WIP-265) ───────────────────────────────────────
    // Opt-in, default OFF, so every panel keeps the sleep behaviour that
    // WIP-14 measured at 0.1–0.2 % idle. Exactly one surface sets it.
    //
    // The bar needed it because of an interaction between two correct
    // decisions. Its Swirl is `interactive: false` — deliberately, because
    // the pointer zone is the whole 72 px chrome while the paint band is
    // the bottom 28 — and `_stimulus` is therefore PERMANENTLY false. That
    // leaves `linger.running` as the only term that can keep `running`
    // true, and the linger is a 12 s one-shot. So the horizon painted for
    // twelve seconds after load and then stopped for good, holding a frame
    // whose dye had already dissipated. That is the whole of "the swirls
    // aren't there": not the palette, not the ground, not the wallpaper.
    //
    // It is also why the report kept coming back after each "fix" — every
    // check, mine included, was a screenshot taken seconds after a hot
    // reload, which is inside `playIntroOnLoad`'s ignition. Measured at
    // rest (75 s, wallpaper off, black bar) the field was gone in every
    // configuration. Bar.qml's own note said the seam "has to be ALIVE
    // with no hand near it" and raised `ambientAmp` to buy it — but the
    // stirrers run off `_ambientStep`, which only ticks while the sim is
    // running, so there was nothing for them to hold up.
    property bool alwaysAlive: false

    readonly property bool _stimulus: (interactive && hover.hovered)
                                      || _introAt >= 0
                                      || musicActive
    on_StimulusChanged: _stimulus ? linger.stop() : linger.restart()
    // ── ON BATTERY, THE PAINT STOPS DRIFTING (WIP-339) ──────────────────────
    // Measured on the owner's machine, 2026-08-11 — the first real numbers this
    // project has had for the living paint, and PLAN-5 has been asking for them
    // since August:
    //
    //     Start menu closed   52.9% of one core     ← sustained, all the time
    //     Start menu open    123.5% of one core
    //
    // The ~70% the menu adds is transient: its Loader is destroyed on close and
    // the solver settles after `lingerMs` anyway. The ~53% floor is NOT — that
    // is the wallpaper and the bar seam, running whether or not anyone is
    // looking. Half a core, continuously, is a real bite out of an unplugged
    // afternoon.
    //
    // So: `alwaysAlive` is honoured on mains and IGNORED on battery. Touch it
    // and it still lights up — `_stimulus` and the 12 s linger are untouched on
    // either power source — but nothing drifts on its own while unplugged, and
    // the wallpaper (which has no hover to give it stimulus) simply comes to
    // rest. Costs nothing visually while plugged in, which is when the machine
    // is actually being looked at.
    //
    // `batterySaver: false` opts a tenant out. Do not reach for it lightly;
    // the point of this is that it is on by default.
    //
    // P1-T4: the power-saver PROFILE counts too, plugged in or not (Sys.ambientSaving
    // is "unplugged, or power-saver chosen"). On mains with balanced or performance
    // nothing here changes.
    property bool batterySaver: true
    readonly property bool _saving: batterySaver && Sys.ambientSaving

    // ── THE QUALITY LADDER (WIP-768) ────────────────────────────────────────
    // Measured on the owner's 3060 before any boundary was drawn, because a
    // boundary from a structural estimate is wrong in the way nobody notices
    // until weak hardware hits it. What the measurements changed:
    //
    //   · The SOLVER, not the display pass, is the cost. One step is 0.405 ms
    //     on the bar against 0.008 ms for its display pass, and it is per
    //     INSTANCE — this component is instantiated 8 times in this shell and
    //     8 concurrent solvers measured 3.16 ms/step, dead linear. The bar is
    //     the most expensive of them, because its extreme aspect drives the
    //     long edge of every buffer into simCap/dyeCap; it is also the one
    //     surface that sets `alwaysAlive`.
    //   · The dominant passes are the DYE-resolution ones — splat dye
    //     0.149 ms, mipmap 0.054 ms — not the 22-deep Jacobi chain, which is
    //     0.001 ms per link. So dye resolution degrades the material and the
    //     pressure solve does not.
    //   · Dropping vorticity confinement saves 9% and destroys the ramp
    //     travel. It is not a tier lever. See accent.json `_levers_rejected`.
    //
    // This EXTENDS the two gates above rather than replacing them: `_saving`
    // keeps its existing meaning and keeps switching `alwaysAlive` off, and
    // the ladder simply reads it as one more reason to step down. A tenant
    // that pins `qualityTier` opts out of the automatic choice only — the
    // battery rule for `alwaysAlive` is untouched either way.
    property string qualityTier: "auto"
    readonly property string _tier: {
        if (qualityTier !== "auto") return qualityTier;
        const order = Theme.swirlTierOrder;
        const base = order.indexOf(Theme.swirlTierDefault);
        if (base < 0) return "full";
        const step = (_saving ? Theme.swirlTierBatteryStepDown : 0)
                     + Sys.swirlGpuStep;
        return order[Math.max(0, Math.min(order.length - 1, base + step))];
    }
    readonly property var _tierCfg: Theme.swirlTiers[_tier] !== undefined
                                    ? Theme.swirlTiers[_tier]
                                    : Theme.swirlTiers[Theme.swirlTierDefault]

    // ── the floor: solve once, freeze, sample forever ───────────────────────
    // NOT a static gradient. A gradient loses the filaments and the lightness
    // ladder, and accent.json records four failed cloud-noise attempts before
    // ridged filaments worked — so a gradient is those failures with a nicer
    // palette. A frozen solve is the material with motion removed, which is
    // what COMPLETION_SPEC §3.6 and NYXUS_GLASS §1.9 require of reduced
    // motion: a still frame, not a paused animation mid-motion.
    //
    // It works by letting the intro play once and then never running again.
    // Everything that holds the picture afterwards already exists: the
    // buffers keep their last content when `live` goes false, and the display
    // layer settles to `restOpacity` instead of blinking out. So this costs
    // one added conjunct on `running` and no new machinery.
    // M-9: Reduce motion is the same freeze, asked for by the user instead of by the tier. The field plays
    // its intro / settles for a moment, then every clock stops and the last frame is held (the buffers keep
    // their content when `live` goes false). Off = `_rm` is false and nothing here changes.
    readonly property bool _rm: Prefs.reducedMotion
    readonly property bool _frozen: _rm || (_tierCfg !== undefined && _tierCfg.freeze === true)
    property bool _floorSpent: false
    on_IntroAtChanged: if (_frozen && _introAt < 0) _floorSpent = true
    on_RmChanged: _floorSpent = false      // on: settle once more, then rest. off: run again.
    Timer {
        // reduce motion on: no intro may be coming (a chip never ignites), so settle for 2.5 s of solving, then rest
        interval: 2500
        repeat: true
        running: root._rm && !root._floorSpent && root.running
        onTriggered: root._floorSpent = true
    }

    // ── NOBODY CAN SEE IT, SO NOTHING RUNS (bar-fog-perf 2026-12-01) ────────
    // `hold`: the host knows the surface is out of sight (the bar: screen locked,
    // a true-fullscreen window over it). The field keeps its last frame, exactly
    // as it does when the linger runs out, and the next step after `hold` lifts
    // carries on from it.
    property bool hold: false
    // `stallGate` (opt-in): the window has stopped presenting frames — a blanked
    // or powered-off output, a VT switch, a compositor that has stopped sending
    // this surface frame callbacks because nothing of it is visible. Counted, not
    // guessed: if the window presented no frame across 16 solver steps the sim
    // stops, and a probe asks the window for one frame every 400 ms. The first
    // frame it presents again lifts the gate. Off by default: no other host
    // listens to its window at all.
    property bool stallGate: false
    property bool _stalled: false
    property var _sw: ({ n: 0, seen: 0, at: 0 })
    Connections {
        target: root.stallGate ? root._win : null
        function onFrameSwapped() {
            root._sw.n++;
            if (root._stalled) root._stalled = false;
            if (root._seamBad && ++root._seamOk >= root._seamNeed) { root._seamOk = 0; root._seamBad = false; }
        }
    }
    // Not while `hold` is up (Q-002b): a held field asks for no frames at all, and the probe comes back by
    // itself if the gate is still stalled when the hold lifts.
    Timer {
        interval: 400; repeat: true
        running: root._stalled && !root.hold
        onTriggered: root._askFrame()
    }
    // One frame of our window, asked for so that it CAN be answered (T-0330): a window that is not taking update
    // requests (the resting path below) ignores update(), so it is opened first.
    function _askFrame() {
        _restOpen();
        if (_win) _win.update();
    }
    function _stallCheck() {
        if (!stallGate) return;
        const s = _sw;
        if (_stepCount - s.at < 16) return;
        if (s.n === s.seen) {
            // T-0330: at rest the steps are counted in ANOTHER window (the clock pixel), so they go on while ours
            // shows nothing. That is not an output that went dark (the clock window is on the same output and is
            // getting its frames), so the solver is not stopped for it: the window goes back to counting its own
            // frames. There a window that shows nothing makes no step and costs nothing, and its next frame carries on
            // by itself. The latch below is for the timer clock only, which steps whether frames come or not.
            if (_restOn) _seamMissed();
            else _stalled = true;
        } else if (_seamMisses > 0 && _restOn && ++_restClean >= 256) {
            _seamMisses = 0; _restClean = 0;     // about a minute of rest with every step shown: trusted again in full
        }
        s.seen = s.n; s.at = _stepCount;
    }
    // Our window showed none of the last 16 steps while it rested. Off the resting path until it has shown
    // `_seamNeed` frames of its own; twice as many after each miss (8 .. 16384), so a window that only fails at rest
    // ends up not resting, and never as a field that stands still.
    property bool _seamBad: false
    property int _seamOk: 0
    property int _seamMisses: 0
    property int _restClean: 0
    readonly property int _seamNeed: 8 << Math.min(Math.max(_seamMisses - 1, 0), 11)
    function _seamMissed() {
        _seamOk = 0; _restClean = 0;
        if (_seamMisses < 12) _seamMisses++;
        _seamBad = true;                         // _restOn falls: the window takes updates again and is asked for a frame
    }

    // ── A STALL NEVER LASTS BY ITSELF (T-0330, PRP-0576; the owner: "the smoke and swirls never pause") ─────────────
    // Seen live on 2026-12-28: both bars' smoke stood still for good with `_stalled` up, no hold, the outputs on. The
    // gate above was lifted by ONE thing only, a frame of this window, and nothing made sure that frame could come.
    // So the gate is watched by the clock on the wall, which needs neither a frame nor a step. While the smoke is
    // meant to move (`_wants`) and this window has shown no frame:
    //   after 3 s      a fresh start: the window takes updates again whatever the resting path left behind, the gate
    //                  is lifted, the resting path is left until frames have come back, and a frame is asked for
    //   3 s after that the same again, and if the clock window HAS shown a frame meanwhile (the output is on, the
    //                  compositor is serving it, only this window is dead) the host is asked to build its window anew
    //                  (`stallRebuild`)
    //   then           again after 6, 12, 24 .. 300 s, by the wall clock, so it can never turn into a loop; the gaps
    //                  start short again once frames have come for 30 s
    // An output that is really off shows no clock frame either: nothing is rebuilt, and the tries cost one update()
    // call each. A healthy window pays one comparison a second.
    // ONE frame proves nothing, of either window: a window that was idle draws one frame when it is asked, served or
    // not, and only the compositor's answer to that frame lets it draw the next. So "showing frames" is two or more
    // since the last look for our window, and three in a row, each asked for by the one before, for the clock window.
    signal stallRebuild()
    property int stallRetries: 0         // counted for `qs ipc call barseam state`
    property int stallRebuilds: 0
    property int _wdSeen: -1             // our frames at the last look
    property int _wdQuiet: 0             // looks in a row without a new one (one a second)
    property int _wdFlow: 0              // looks in a row with one, since the last try
    property int _wdTries: 0
    property double _wdNextMs: 0         // no try before this
    property int _wdClk: 0               // clock-window frames seen while ours showed none
    readonly property bool clockWanted: stallGate && _wdQuiet >= 2     // the host opens the clock window for the question
    Connections {
        target: root.clockWanted ? root._clkWin : null
        function onFrameSwapped() { if (++root._wdClk < 3 && root._clkWin) root._clkWin.update(); }
    }
    Timer {
        interval: 1000; repeat: true
        running: root.stallGate && root._wants
        onRunningChanged: { root._wdSeen = -1; root._wdQuiet = 0; root._wdFlow = 0; root._wdClk = 0; }
        onTriggered: root._stallWatch()
    }
    function _stallWatch() {
        const n = _sw.n, now = Date.now();
        const shown = n - _wdSeen;
        _wdSeen = n;
        if (shown >= 2) {                        // our window is showing frames
            _wdClk = 0;
            if (_wdQuiet !== 0) _wdQuiet = 0;
            // the gaps start short again, and so does the wait that is still running: left as it was (up to 5 minutes
            // ahead) the next stall would not be looked at before it had run out
            if (_wdTries > 0 && ++_wdFlow >= 30) { _wdTries = 0; _wdFlow = 0; _wdNextMs = 0; }
            return;
        }
        _wdFlow = 0;
        _wdQuiet++;
        if (_wdQuiet < 2) return;
        const outputOn = _wdClk >= 3;            // the clock window's answer to the last look's question
        _wdClk = 0;
        if (_clkWin && _clkWin.visible) _clkWin.update();        // is the output on? the clock window answers if it is
        if (_wdQuiet < 3 || now < _wdNextMs) return;
        _wdNextMs = now + Math.min(300, 3 * Math.pow(2, _wdTries)) * 1000 - 200;
        _wdTries++;
        stallRetries++;
        _stallRetry();
        if (_wdTries >= 2 && outputOn) { stallRebuilds++; stallRebuild(); }
    }
    function _stallRetry() {
        _seamOk = 0;
        _seamBad = true;                         // not resting until this window has shown frames of its own again
        _sw.seen = _sw.n; _sw.at = _stepCount;   // the timer clock gets a full 16 steps before the gate looks again
        if (_stalled) _stalled = false;
        _askFrame();
    }

    // ── THE RESTING RATE (bar-fog-perf 2026-12-01) ─────────────────────────
    // `idleStepHz` > 0: with nothing happening — no music, no pointer or event in
    // the last 2 s, no intro, no lightning, the host not `busy` — the solver
    // steps at this rate instead of `maxStepHz`. Anything happening puts it back
    // on `maxStepHz` on the very next frame. 0 (the default) = always
    // `maxStepHz`: every host that does not set it is unchanged.
    //
    // Measured on the test machine: the bar's whole cost — the solver chain, the display
    // pass, the window's frames, the tiles that sample it — follows the rate the
    // field is shown at, almost linearly. Dye and the steady current are laid per
    // STEP, so on a slower step each ambient stroke carries `maxStepHz /
    // idleStepHz` times both (`_rateMul`) and the field gets the same paint and the
    // same push per second; the push from a stirrer's own travel is laid per unit
    // of DISTANCE and needs nothing. Advection, decay, curl, lift, weight and the
    // bed are all dt-scaled already.
    property int idleStepHz: 0
    property bool busy: false
    property real _lastPoke: -1e9
    readonly property bool _idleRate: idleStepHz > 0 && maxStepHz > 0 && idleStepHz < maxStepHz
                                      && !busy && !musicActive && _introAt < 0
                                      && !_boltLive && !(interactive && hover.hovered)
    property bool _boltLive: false
    readonly property real _rateMul: _idleRateNow ? maxStepHz / idleStepHz : 1
    property bool _idleRateNow: false   // _idleRate, re-checked against the poke clock each step

    // `_wants`: the field is meant to be moving now. `running` is that and the stall gate; the gate's own watch
    // (T-0330) reads `_wants`, because it has to keep looking while the gate is up.
    readonly property bool _wants: visible && windowExposed
                                   && width > 8 && height > 8
                                   && !hold
                                   && !(_frozen && _floorSpent)
                                   && ((alwaysAlive && !_saving)
                                       || _stimulus || linger.running)
    readonly property bool running: _wants && !_stalled

    Timer { id: linger; interval: root.lingerMs; repeat: false }

    // ── WIP-700 · the mapped-surface census PaintMood's timer hangs off ──
    // `running` is already this shell's honest "the solver is stepping in a
    // mapped, exposed window" predicate — it is what the WIP-245 segfault
    // taught this file to compute, and it is also false on battery
    // (`_saving`) and after the linger expires. PaintMood's 30 s load read
    // runs only while at least one Swirl is in that state, so an unmapped
    // shell reads nothing and a parked one costs nothing.
    //
    // Balanced by construction: `_moodHeld` makes attach/detach idempotent,
    // so a burst of `running` changes cannot inflate the count, and
    // `Component.onDestruction` releases the claim when a Loader tears a
    // panel down — which `onRunningChanged` alone would NOT do, because a
    // destroyed item's bindings do not fire on the way out.
    property bool _moodHeld: false
    function _moodSync(): void {
        const want = root.running;
        if (want === root._moodHeld) return;
        root._moodHeld = want;
        if (want) PaintMood.attach(); else PaintMood.detach();
    }
    onRunningChanged: root._moodSync()
    Component.onDestruction: {
        if (root._moodHeld) { root._moodHeld = false; PaintMood.detach(); }
        root._restRelease();                 // never leave the window deaf (T-0327)
    }

    // ── internal state ───────────────────────────────────────────────
    property real _introAt: -1          // seconds; -1 = not playing
    property real _lastPaint: -1e9
    property real _nextPulse: 0
    // One-shot splats (a click, an ambient dye pulse) are QUEUED here and
    // published by the frame clock, then retired one frame later. Publishing
    // them the moment they are requested double-draws them: a request that
    // arrives during onTriggered is already visible to that frame's render, and
    // a "clear it next frame" flag cannot tell that case apart from a request
    // that arrived between two frames.
    property var _dolPending: null
    property var _plsPending: null
    property bool _dolLive: false
    property bool _plsLive: false
    property real _pxCur: 0
    property real _pyCur: 0
    property bool _pHave: false
    property real _pxLast: 0
    property real _pyLast: 0
    property bool _pLast: false
    property var _stir: []
    property var _emitters: []
    property var _dollops: []
    // Frame budget for maxStepHz. `_stepNow` is what every layer's `live` reads:
    // on a skipped frame nothing in the chain re-renders and each buffer simply
    // holds the field from the last step.
    property real _acc: 0
    property bool _stepNow: false

    function ignite() {                 // replay the intro (launcher open, etc.)
        // On the floor tier each open earns ONE fresh solve and then freezes
        // again, so a surface that is opened twice does not come back holding
        // a field from a previous session.
        if (_frozen) _floorSpent = false;
        _introAt = time + introDelay;   // bar default 0.4; chips set 0
        _buildIntro();
        _pLast = false;
    }

    // Feed a stroke point in normalised (0..1) coordinates — for scripted
    // choreography and for test rigs that bypass compositor input.
    //
    // Feeding also WAKES the sim. The bar (HORIZON's Wake and Tell) drives the
    // paint from outside with `interactive: false`, because the reach of the
    // pointer response is the whole 72 px chrome zone while the paint itself
    // is only drawn in the bottom 28 — so the Swirl's own HoverHandler is the
    // wrong shape for it.
    function feedAt(nx, ny) {
        if (!_stimulus && !linger.running) linger.restart();
        _lastPoke = time;
        _pxCur = nx; _pyCur = ny; _pHave = true;
    }

    // Drop a splat at a point, with no motion history — for EVENTS rather
    // than strokes (HORIZON's "Tell": an app launching, focus moving, a
    // notification arriving). This is swirl-live.html's `_dollop`, which the
    // reference fires on pointerdown.
    function dropAt(nx, ny, strength, dirX, dirY) {
        if (!_stimulus && !linger.running) linger.restart();
        _lastPoke = time;
        const s = strength === undefined ? 0.9 : strength;
        _dolPending = { x: nx, y: ny, s: s, dx: dirX || 0, dy: dirY || 0 };
        _lastPaint = time;
    }

    Component.onCompleted: {
        _buildStirrers();
        if (playIntroOnLoad) ignite();
        if (_winVisible) settle.restart();   // WIP-249: arm the expose gate
        _moodSync();                         // WIP-700: claim only if running
    }

    // Re-enabling from Settings (or any hide→show) replays the intro, so
    // flipping the toggle answers immediately instead of staying dark until
    // the next hover or beat.
    onVisibleChanged: if (visible && playIntroOnLoad) ignite()

    // reference: WX/WY tables, random phases, three stirrers on the bar
    function _buildStirrers() {
        const WX = [0.110, 0.073, 0.051], WY = [0.083, 0.127, 0.061];
        const out = [];
        for (let i = 0; i < 3; i++)
            out.push({ wx: WX[i % 3], wy: WY[i % 3],
                       phi: Math.random() * 6.28, psi: Math.random() * 6.28,
                       env: Math.random() * 6.28, has: false, px: 0, py: 0 });
        _stir = out;
        _nextPulse = 1.6 + Math.random() * 2.4;
    }

    // reference `intro: 'bar'` — two crossing ribbons weaving the sweep, then a
    // fast lace pass — and `intro: 'loop'` for the small shapes.
    function _buildIntro() {
        const io = function (u) { return u < 0.5 ? 2 * u * u : 1 - Math.pow(-2 * u + 2, 2) / 2; };
        if (introMode === "loop") {
            const ph = Math.random() * 6.28;
            // 1.3 s of one weak emitter is the "starts slower and blurred"
            // chip. Three dollops on the first frames plus a short loop so
            // the field is filaments immediately, then the same rest look.
            _introT = 0.40;
            _emitters = [{ slot: 4, t0: 0, t1: 1, has: false, px: 0, py: 0,
                           f: function (e) { return { x: 0.5 + 0.30 * Math.cos(io(e) * 6.283 + ph),
                                                      y: 0.5 + 0.34 * Math.sin(io(e) * 6.283 + ph) }; } }];
            _dollops = [
                { t: 0.00, x: 0.32, y: 0.42, done: false },
                { t: 0.06, x: 0.64, y: 0.58, done: false },
                { t: 0.14, x: 0.48, y: 0.36, done: false }
            ];
        } else {
            _introT = 3.4;
            _emitters = [
                { slot: 4, t0: 0.00, t1: 0.55, has: false, px: 0, py: 0,
                  f: function (e) { return { x: 0.04 + 0.92 * io(e), y: 0.5 + 0.30 * Math.sin(e * 6.5) }; } },
                { slot: 5, t0: 0.06, t1: 0.62, has: false, px: 0, py: 0,
                  f: function (e) { return { x: 0.96 - 0.92 * io(e), y: 0.5 - 0.28 * Math.sin(e * 7.0 + 0.8) }; } },
                { slot: 4, t0: 0.58, t1: 1.00, has: false, px: 0, py: 0,
                  f: function (e) { return { x: 0.04 + 0.92 * e,
                                             y: 0.5 + 0.20 * Math.sin(e * 11.0) * (1.0 - 0.4 * e) }; } }
            ];
            _dollops = [ { t: 0.42, x: 0.22, y: 0.50, done: false },
                         { t: 0.62, x: 0.52, y: 0.45, done: false },
                         { t: 0.86, x: 0.78, y: 0.55, done: false } ];
        }
    }
    property real _introT: 3.4

    // ── slot plumbing ────────────────────────────────────────────────
    // Straight into both splat passes (see PER-STEP UNIFORMS above). A slot
    // that is already clear is not written again, so an idle pointer or a
    // finished intro costs nothing per step.
    property var _slotLive: [false, false, false, false, false, false]
    function _setSlot(i, A, B, C) {
        const v = velSplat, d = dyeSplat;
        if (i === 0)      { v.sA0 = A; v.sB0 = B; v.sC0 = C; d.sA0 = A; d.sB0 = B; d.sC0 = C; }
        else if (i === 1) { v.sA1 = A; v.sB1 = B; v.sC1 = C; d.sA1 = A; d.sB1 = B; d.sC1 = C; }
        else if (i === 2) { v.sA2 = A; v.sB2 = B; v.sC2 = C; d.sA2 = A; d.sB2 = B; d.sC2 = C; }
        else if (i === 3) { v.sA3 = A; v.sB3 = B; v.sC3 = C; d.sA3 = A; d.sB3 = B; d.sC3 = C; }
        else if (i === 4) { v.sA4 = A; v.sB4 = B; v.sC4 = C; d.sA4 = A; d.sB4 = B; d.sC4 = C; }
        else              { v.sA5 = A; v.sB5 = B; v.sC5 = C; d.sA5 = A; d.sB5 = B; d.sC5 = C; }
        _slotLive[i] = true;
    }
    readonly property vector4d _zero: Qt.vector4d(0, 0, 0, 0)
    function _clearSlot(i) {
        if (!_slotLive[i]) return;
        _setSlot(i, _zero, _zero, _zero);
        _slotLive[i] = false;
    }
    // The per-step clock, into every pass that reads it.
    function _pushClock() {
        const t = time, d = dt;
        velSplat.time = t;
        dyeSplat.time = t;
        dyeSplat.heat = Qt.vector4d(heatGain, fogBed * d, fogBedTop, fogBedWobble);
        vortFx.time = _open ? t : 0;
        vortFx.dt = d;
        velAdvFx.dt = d;
        dyeAdvFx.dt = d;
        view.time = t;
    }
    // ── THE OPEN-TOP CHAIN STEPS BY SCHEDULE, NOT BY `live` (bar-fog-perf) ──
    // The plain build flips `live` on every layer below true on a step frame
    // and false on the next one. Both flips mark every layer's item dirty, so
    // the window re-rendered on EVERY frame, step or not: measured in the
    // fence, the bar's window drew ~150 frames a second to show 72 steps.
    //
    // An open-top host leaves `live` false and, on a step, marks every pass
    // dirty itself (texel.z carries a step counter; no shader reads z) and
    // asks each layer for exactly one update. That is the same thing a `live`
    // flip did — QSGRhiLayer::setLive marks the texture dirty, then a live
    // layer grabs once per frame — so each step still runs the whole chain
    // once, in the same pull order, and nothing runs between steps: the
    // window draws only when there is a new step to show. Only `.open` hosts
    // take this path because the plain clear pass has no texel to carry the
    // counter, and plain hosts must load byte-identical shaders.
    property int _stepCount: 0
    property var _chainFx: []
    property var _chainBufs: []

    // ── A GUEST IN THE FLUID (T-0352: Nyx's eyes in the bar's smoke, NyxBarEyes.qml) ──
    // A host may give the solver ONE guest: two passes of its own that stand inside the step.
    //   · `guestVelOut`, while set, stands where the velocity splat's buffer stood (curl and vorticity read it), and
    //   · `guestDyeOut`, while set, stands where the dye splat's buffer stood (the dye advection reads it),
    // so whatever the guest writes there is in the fluid BEFORE it is advected, and is carried, folded and thinned by
    // this same step like everything else in it. The guest reads the two splat buffers through `guestVelIn` and
    // `guestDyeIn`, and the dye that is on screen through `guestDyeShown`. `guestStep(dt)` is sent once per solver
    // step before the passes go out (dt in real seconds, before `timeScale`: a voice does not slow down with the
    // smoke), and on the open-top schedule the guest's two buffers are sent with the solver's own. `guestGone()` is
    // the guest telling its host that it changes nothing any more and can be taken down.
    //
    // WITH NO GUEST (the default, and every surface but the bar while she speaks) both are null: the three reads
    // below are the buffers they always were, nothing is created, no pass is added, no signal is sent and no uniform
    // is written. `guestDyeShown` falls back to the cleared texture exactly as the solver's own feedback reads do
    // (§ 0b), so a guest cannot keep the window pinned after it has gone.
    property ShaderEffectSource guestVelOut: null
    property ShaderEffectSource guestDyeOut: null
    readonly property Item guestVelIn: velSplatBuf
    readonly property Item guestDyeIn: dyeSplatBuf
    readonly property Item guestDyeShown: _primed ? dyeBuf : zeroBuf
    signal guestStep(real dt)
    signal guestGone()
    function _buildChain() {
        const fx = [curlFx, vortFx, divFx, pClearFx];
        const bufs = [velSplatBuf, curlBuf, vortBuf, divBuf, pClearBuf];
        for (let i = 0; i < pChain.count; i++) {
            const l = pChain.itemAt(i);
            if (!l) return false;
            fx.push(l.fx); bufs.push(l.out);
        }
        fx.push(gradFx, velAdvFx, dyeAdvFx);
        bufs.push(gradBuf, velBuf, dyeSplatBuf, dyeBuf);
        _chainFx = fx; _chainBufs = bufs;
        return true;
    }
    function _kickChain() {
        if (_chainBufs.length !== pChain.count + 9 && !_buildChain()) return;
        const tx = Qt.vector4d(1 / _simW, 1 / _simH, _stepCount & 1023, 0);
        const fx = _chainFx, bufs = _chainBufs;
        for (let i = 0; i < fx.length; i++) fx[i].texel = tx;
        for (let j = 0; j < bufs.length; j++) bufs[j].scheduleUpdate();
        if (guestVelOut) guestVelOut.scheduleUpdate();
        if (guestDyeOut) guestDyeOut.scheduleUpdate();
    }
    // Leaving the open top (Settings → off) hands texel back to the binding.
    on_OpenChanged: {
        // entering: the plain build's `live` flag must not be left up from its last step
        if (_open) { _stepNow = false; return; }
        if (_chainFx.length) {
            for (let i = 0; i < _chainFx.length; i++) _chainFx[i].texel = Qt.binding(() => root._texel);
            _chainFx = []; _chainBufs = [];
        }
    }

    // swirl-live.html `_stroke`, verbatim. The reference turns this into n
    // draw calls; shaders/swirl_splat.frag sums the same n gaussians in one
    // pass, which is the identical result because splats are additive.
    function _strokeSlot(slot, x0, y0, x1, y1, dx, dy, opt) {
        const strength = opt.strength !== undefined ? opt.strength : 1;
        const forceMul = opt.forceMul !== undefined ? opt.forceMul : 1;
        const dyeMul   = opt.dyeMul   !== undefined ? opt.dyeMul   : 1;
        const radius   = _splatRadius * (opt.radiusMul || 1);
        const A = _asp;

        const distH = Math.hypot((x1 - x0) * (A >= 1 ? A : 1),
                                 (y1 - y0) * (A < 1 ? 1 / A : 1));
        if (distH > 1.6) { _clearSlot(slot); return; }   // teleport guard
        const step = 0.42 * Math.sqrt(radius);
        const n = Math.max(1, Math.min(32, Math.ceil(distH / step)));

        let fx = dx, fy = dy;
        if (A < 1) fx *= A; else fy /= A;                // per-pixel-equal
        const vs = force * forceMul / Math.pow(n, 0.5);
        const ds = 0.75 * strength * dyeMul / Math.pow(n, 0.3);

        _setSlot(slot,
                 Qt.vector4d(x0, y0, x1, y1),
                 Qt.vector4d(n, radius, fx * vs, fy * vs),
                 Qt.vector4d(ds, Math.random() * 97.0, 0, 0));
        if (ds > 0.002) _lastPaint = time;
    }

    // ── the clock. One FrameAnimation, not a Timer: it hands us the real
    // frame delta. It does NOT stop with the window on its own — it runs
    // off the global animation timer, which is why `running` carries the
    // window gate above (WIP-245). Everything a frame splats is decided
    // here, so the uniforms the render then reads are exactly one frame's
    // worth of stimulus. ─────────────────────────────────────────────
    FrameAnimation {
        id: frames
        running: root.running && !root._vs
        onRunningChanged: if (!running) { root._acc = 0; root._stepNow = false; }
        onTriggered: {
            const ft = frameTime > 0 ? frameTime : 1 / 60;
            root._acc += ft;
            // the resting rate (idleStepHz) only while nothing has happened for 2 s
            const idle = root._idleRate && root.time - root._lastPoke > 2.0;
            const hz = idle ? root.idleStepHz : root.maxStepHz;
            if (hz > 0) {
                // Step when the accumulator is within half a frame of the
                // budget, so 144 Hz alternates 2 and 3 frames per step (≈58 Hz)
                // instead of always waiting 3 (48 Hz).
                if (root._acc < 1 / hz - ft * 0.5) {
                    // plain build only: an open-top host never sets it
                    if (root._stepNow) root._stepNow = false;
                    return;
                }
            }
            // reference: dt = min(elapsed, 1/30)
            const dt = Math.min(root._acc, 1 / 30);
            root._acc = 0;
            root._doStep(dt, idle);
        }
    }

    // ── ONE SOLVER STEP (shared by both clocks) ─────────────────────────
    // Exactly the body the FrameAnimation always ran on a step frame; only
    // where `dt` comes from differs between the two clocks.
    function _doStep(dt, idle) {
        if (!root._open) root._stepNow = true;
        if (root._primeSteps < 2) root._primeSteps++;
        root._stepCount++;
        if (root._idleRateNow !== idle) root._idleRateNow = idle;
        root._stallCheck();
        root.dt = dt * root.timeScale;       // timeScale: the host's speed dial (1 = as designed)
        root.time += root.dt;
        root._pushClock();

        // publish, then retire, the one-shot splats
        if (root._dolPending) {
            const d = root._dolPending;
            const A = Qt.vector4d(d.x, d.y, d.s, Math.random() * 97.0);
            const B = Qt.vector4d(root._splatRadius, d.dx, d.dy, root._dyeMul * d.s);
            velSplat.dolA = A; velSplat.dolB = B; dyeSplat.dolA = A; dyeSplat.dolB = B;
            root._dolPending = null;
            root._dolLive = true;
        } else if (root._dolLive) {
            velSplat.dolA = root._zero; dyeSplat.dolA = root._zero;
            root._dolLive = false;
        }
        if (root._plsPending) {
            const p = root._plsPending;
            const P = Qt.vector4d(p.x, p.y, root._dyeMul, root._splatRadius);
            velSplat.pls = P; dyeSplat.pls = P;
            root._plsPending = null;
            root._plsLive = true;
        } else if (root._plsLive) {
            velSplat.pls = root._zero; dyeSplat.pls = root._zero;
            root._plsLive = false;
        }

        root._pointerStep();
        root._ambientStep();
        root._introStep();
        root._roamStep();
        root._boltLive = (root._bolts[0] || root._bolts[1]) ? root._boltStep() : false;
        if (root.guestDyeOut) root.guestStep(dt);
        if (root._open) root._kickChain();
    }

    // ── THE VSYNC CADENCE (aw-swirl-lag, owner 2026-12-01: "the swirls look like they're lagging") ──
    // With more than one window on screen Qt advances animations from a timer of int(1000 / refresh) ms
    // (6 ms at 144 and 165 Hz), not from the panel, so the FrameAnimation above stepped the solver ~83
    // times a second on a clock that slides against the panel's frames: some steps were shown for one
    // frame, some for two, some for three. That uneven cadence is the lag the eye sees, and every one of
    // those ~166 ticks a second ran its JS. A host that opts in (`vsyncCadence`, the bar) is stepped by
    // its window's PRESENTED frames instead: one step every N frames, N = max(1, round(panel Hz / rate)),
    // so every step is on screen for exactly N frames (165 -> 2 = 82.5 Hz, 144 -> 2 = 72, 120 -> 2 = 60,
    // 60 -> 1). The panel rate is measured from the swaps themselves (median frame interval), so it
    // follows the real output. dt is N frame periods of real time (real elapsed time if frames stall),
    // so the flow moves at the same speed per second as before. Between steps a swap does no work beyond
    // a counter (and asks for the next frame if nothing else has).
    property bool vsyncCadence: false
    // Flow speed. Scales the simulated time per step (advection, drift and the shader clock together), so
    // 0.6 is the same picture moving at 60 % of the speed. Step cadence and deposits are unchanged.
    property real timeScale: 1.0
    readonly property bool _vs: vsyncCadence && maxStepHz > 0 && _win !== null
    readonly property bool _vsRun: _vs && running
    // T-0057: ONE of the two clocks is stepping the solver. Every buffer of the plain build reads this (with `_stepNow`) for
    // its `live`. They used to read `frames.running` alone, and under the vsync cadence the FrameAnimation never runs: on a
    // host that is plain AND vsync (the bar with `bar_swirl_air` off, the default until T-0211) no buffer ever went live, so the
    // solver counted its steps and the field on screen never moved. An open-top host is not touched: it keeps `_stepNow`
    // false and refreshes its buffers by schedule (_kickChain).
    readonly property bool _clockOn: frames.running || _vsRun
    property int _vsN: 2                 // frames per step (2 until the panel has been measured)
    property real _vsPeriod: 0           // measured frame period, s
    property int _vsCount: 0
    property double _vsLastMs: 0
    property double _vsStepMs: 0
    property int _vsSortTick: 0
    property var _vsIv: []               // recent frame intervals, ms
    property var _vsTally: new Array(50).fill(0)   // how many of them are 0, 1 .. 49 ms
    on_VsRunChanged: {
        root._vsCount = 0; root._vsLastMs = 0; root._vsStepMs = Date.now();
        if (root._vsRun) { if (root._win) root._win.update(); }
        else if (!root._open) root._stepNow = false;
    }
    Connections {
        target: root._vsRun ? root._win : null
        function onFrameSwapped() { if (!root._restOn) root._vsFrame(); }
    }
    function _vsFrame() {
        const now = Date.now();
        if (_vsLastMs > 0) {
            const iv = now - _vsLastMs;
            if (iv > 0 && iv < 50) {
                const a = _vsIv, c = _vsTally; a.push(iv); c[iv]++; if (a.length > 24) c[a.shift()]--;
                if (a.length >= 12 && (_vsCount === 0 || (a.length === 24 && ++_vsSortTick % 12 === 0))) {   // perf2 12-06: re-sort every 12th frame, not every frame (165 slice+sorts a second)
                    // the middle one, read off the tally (Q-002: the sort it replaces made ~4300 script calls a second)
                    let mid = 0, upTo = c[0];
                    while (upTo <= (a.length >> 1)) upTo += c[++mid];
                    const per = mid / 1000;
                    if (Math.abs(per - _vsPeriod) > 0.0004) _vsPeriod = per;
                }
            }
        }
        _vsLastMs = now;
        const idle = _idleRate && time - _lastPoke > 2.0;
        const hz = idle ? idleStepHz : maxStepHz;
        const fps = _vsPeriod > 0 ? 1 / _vsPeriod : 0;
        const n = fps > 0 ? Math.max(1, Math.round(fps / hz)) : 2;
        if (n !== _vsN) _vsN = n;
        _vsCount++;
        if (_vsCount < n) {
            if (!_open && _stepNow) _stepNow = false;
            if (_restOn) _clkWin.update();
            else if (_win) _win.update();     // keep the frame clock running when nothing else asks
            return;
        }
        _vsCount = 0;
        const real = (now - _vsStepMs) / 1000;
        _vsStepMs = now;
        const ideal = _vsPeriod > 0 ? n * _vsPeriod : real;
        // even motion: N frame periods; after a stall (a frame took far longer) the real time, as before
        const dt = Math.min(real > 1.5 * ideal ? real : ideal, 1 / 30);
        _doStep(dt, idle);
        if (_restOn) { _restStep = true; _restOpen(); _clkWin.update(); }
    }

    // ── NO FRAMES BETWEEN THE STEPS AT REST (T-0327) ────────────────────────────────────────────────────────
    // On a 144 Hz panel the field steps 72 times a second, and the window drew 144 frames to show them. The frame
    // between two steps is the same picture again, and it cost a full redraw of the window (measured on Intel: 0.75 ms
    // of GPU, against 4.1 ms for a step). `_win.update()` above is not the only thing that asks for it: every layer that
    // is updated makes Qt queue an update() for the frame after (QSGLayer::updateRequested ->
    // ShaderEffectSource::update), so the `timer` cadence drew them too. The one thing that stops it is the window not
    // taking update requests until the next step (`updatesEnabled`, the Quickshell window's property).
    //
    // THE STEPS DO NOT CHANGE: same number, same dt, each still on screen for exactly N panel frames. But a window that
    // draws every Nth frame cannot count the panel's frames, and a QML timer cannot stand in for them (tried: it comes
    // 2 to 5 ms early or late, and a panel frame is 7). So they are counted in another window: `clockItem` sits in a
    // window of one clear pixel (BarSeam), which is drawn on every panel frame while this one rests.
    //
    // Opt-in, for an open-top host on the vsync cadence. `atRest` is the host saying that nothing else in its window
    // moves. Whenever any of it is not so (N = 1 on a 60 Hz panel, a clock window that gets no frames) the window counts
    // its own frames, as before.
    property var updatesWindow: null
    property Item clockItem: null
    property bool atRest: false
    readonly property var _clkWin: clockItem ? clockItem.Window.window : null
    // `_restWant`: everything the resting path asks for except a clock window that is known to be drawn.
    readonly property bool _restWant: _vsRun && _open && atRest && _vsN >= 2 && !_seamBad
                                      && updatesWindow !== null && _clkWin !== null && _clkWin.visible
    readonly property bool _restOn: _restWant && !_clkBad
    // The clock window is not known to be getting frames: count our own. T-0330: that is where it starts, and it
    // is trusted with the steps only after it has ANSWERED (three frames in a row are asked of it while our own frames
    // go on stepping the solver). It used to be trusted first and found out after: with a clock window that is never
    // drawn the steps stopped for up to a second at every try, one try every 6 s.
    property bool _clkBad: true
    property int _clkAsked: 0            // questions since it was last trusted
    property int _clkAns: 0              // its frames while it is not trusted
    // A NEW clock window (the host has built its windows anew, or opened the clock window again) is a window that
    // has not answered yet, whatever the one before it did: it starts untrusted like the first one.
    on_ClkWinChanged: { _clkAns = 0; _clkAsked = 0; _clkBad = true; }
    on_RestWantChanged: if (_restWant && _clkBad) { _clkAns = 0; _clkWin.update(); }
    Connections {
        target: (root._restWant && root._clkBad) ? root._clkWin : null
        function onFrameSwapped() { if (++root._clkAns < 3 && root._clkWin) root._clkWin.update(); }
    }
    property int _clkN: 0                // its frames
    property int _clkSeen: 0
    property bool _restStep: false       // the next frame of our window shows a new step
    property bool _restHeld: false       // our window is not taking updates now
    on_RestOnChanged: {
        _clkSeen = -1;
        if (_restOn) { _clkWin.update(); return; }
        // Back to our own frames. The window takes updates again, and the first frame is asked for here (T-0330): with
        // no hold to lift (`_restHeld` false) nothing else asks, and our frames are the only clock from here on.
        _restStep = false;
        _restOpen();
        if (_vsRun && _win) _win.update();
    }
    Connections {
        target: root._restOn ? root._clkWin : null
        function onFrameSwapped() { root._clkN++; root._vsFrame(); }
    }
    Connections {
        // A frame of our window starts. Held from here and not from when it has been shown: the request for the frame
        // after it comes while it renders.
        target: root._restOn ? root._win : null
        function onAfterAnimating() {
            if (!root._restStep) return;
            root._restStep = false;
            root._restHeld = true;
            root.updatesWindow.updatesEnabled = false;
        }
    }
    function _restRelease() {
        if (!_restHeld) return;
        _restHeld = false;
        if (updatesWindow) updatesWindow.updatesEnabled = true;    // Quickshell asks the window for a frame itself
    }
    // The same, by what the WINDOW says and not by our own note of it (T-0330): whatever left it not taking updates,
    // it takes them from here.
    function _restOpen() {
        _restHeld = false;
        const w = updatesWindow;
        if (w && w.updatesEnabled === false) w.updatesEnabled = true;
    }
    // Only the resting path may close the window to updates, and only between two of its steps. Closed at any other
    // time it would stay closed (update() is ignored, so no frame comes to open it): opened again within a quarter
    // second. Never runs in a shell that is well.
    readonly property bool _deaf: updatesWindow !== null && updatesWindow.updatesEnabled === false
    Timer {
        interval: 250; repeat: true
        running: root._deaf && !root._restOn
        onTriggered: root._askFrame()
    }
    Timer {     // the clock window must be getting frames; if not, back to our own, and ask it again after a while
        interval: (root._clkBad && root._clkAsked > 1) ? 5000 : 500; repeat: true
        running: root._restOn || (root._clkBad && root._restWant)
        onTriggered: {
            if (root._clkBad) {
                if (root._clkAns >= 3) { root._clkAsked = 0; root._clkBad = false; return; }
                root._clkAns = 0;
                root._clkAsked++;
                root._clkWin.update();
                return;
            }
            if (root._clkN === root._clkSeen) { root._clkAns = 0; root._clkAsked = 0; root._clkBad = true; }
            root._clkSeen = root._clkN;
        }
    }

    // ── pointer → strokes ────────────────────────────────────────────
    HoverHandler {
        id: hover
        enabled: root.interactive
        onPointChanged: {
            if (!hovered) return;
            root._pxCur = point.position.x / Math.max(root.width, 1);
            // tank coordinates, like every other stroke (0 = the rim)
            root._pyCur = (point.position.y - Math.max(0, root.headroom)) / root._tankH;
            root._pHave = true;
        }
        onHoveredChanged: if (!hovered) root._pLast = false
    }

    // The reference sampled its pointer once per event and splatted
    // immediately; Qt delivers points at device rate (100+ Hz) into a 60 Hz
    // render, so the motion since the last frame is integrated into one stroke.
    // Its dx/dy are the raw UV delta — NOT a velocity — because that is what
    // `_stroke` is handed in swirl-live.html's pointermove handler.
    function _pointerStep() {
        if (!_pHave) { _clearSlot(0); return; }
        if (!_pLast) { _pxLast = _pxCur; _pyLast = _pyCur; _pLast = true; _clearSlot(0); return; }
        const dx = _pxCur - _pxLast, dy = _pyCur - _pyLast;
        if (Math.abs(dx) + Math.abs(dy) > 0) {
            const speed = Math.hypot(dx * _asp, dy);
            _strokeSlot(0, _pxLast, _pyLast, _pxCur, _pyCur, dx, dy,
                        { strength: Math.min(1.3, 0.5 + speed * 5.0), dyeMul: _dyeMul,
                          forceMul: pointerForceMul });   // TRK-3474
        } else {
            _clearSlot(0);
        }
        _pxLast = _pxCur; _pyLast = _pyCur;
    }

    // swirl-live.html `_ambient`: invisible ghost pointers on slow Lissajous
    // paths, pure velocity so the paint keeps folding, plus a rare faint dye
    // pulse so it never fully dies. Music rides on top of the same stirrers.
    function _ambientStep() {
        // Motion mode gate (WIP-621): in interactive mode the field has no
        // life of its own — no stirrers, no replenishment pulse. The slots
        // are cleared so a mode flip mid-session cannot leave a stroke live.
        if (!_motionAmbient) {
            for (let i = 0; i < _stir.length; i++) _clearSlot(1 + i);
            return;
        }
        const ts = time;
        const damp = (ts - _lastPaint < 0.6) ? 0.35 : 1.0;   // pointer is the hero
        // TRK-3494 — the AC term is what the music moves; `audioDrive` scales
        // it and nothing else, so silence returns the field to its resting
        // behaviour exactly.
        const ac = 0.7 * audioBass + 0.5 * audioPulse + 0.9 * audioKick;
        const boost = 1.0 + ac * audioDrive;
        for (let i = 0; i < _stir.length; i++) {
            const s = _stir[i];
            const env = 0.3 + 0.7 * (0.5 + 0.5 * Math.sin(0.09 * ts + s.env));
            // TRK-3484 — (2/pi)*asin(sin(t)) is the triangle wave: same
            // period and range as the sine, constant speed instead of
            // dwelling at the turnarounds.
            const thx = s.wx * ts * 6.28 + s.phi;
            const sweepX = ambientEvenSweep
                ? (2 / Math.PI) * Math.asin(Math.sin(thx))
                : Math.sin(thx);
            const x = 0.5 + 0.46 * sweepX;
            const y = 0.5 + 0.32 * Math.sin(s.wy * ts * 6.28 + s.psi);
            if (s.has) {
                // ── AMBIENT MUST CARRY DYE (WIP-338) ────────────────────────
                // Owner, 2026-08-11: "the swirls aren't present either."
                //
                // This called _strokeSlot with `strength: 0, dyeMul: 0`, and
                // _strokeSlot computes its dye as
                //     ds = 0.75 * strength * dyeMul / n^0.3
                // so the ambient stirrers moved VELOCITY and added no colour at
                // all. The only dye in the resting field came from the single
                // random pulse every 2.2-5.8s, which then dissipated — so once
                // the intro faded there was nothing left to advect and the
                // paint went invisible. `ambientAmp` was buying motion in an
                // empty field.
                //
                // WIP-266 identified this and filed it unfixed. It is the same
                // fault behind the bar seam going empty 12s after login.
                //
                // The fix is a small CONTINUOUS replenishment, not a bright
                // one: enough that the field always has something to carry,
                // low enough that it never reads as a wash. It rides the
                // stirrer's own envelope, so it breathes with the motion that
                // is already there rather than adding a second rhythm, and it
                // scales with `intensity` through _dyeMul like every other
                // injector — turning the paint down still turns this down.
                // TRK-3493 — the injected velocity. `vx,vy` is the stroke's
                // own travel; rotating it 90 degrees (-dy, dx) shears instead
                // of drags, and the mix between them is a spiral. The current
                // is added afterwards so it biases every push the same way
                // rather than being rotated with them.
                const vx0 = x - s.px, vy0 = y - s.py;
                const vxr = -vy0, vyr = vx0;
                // The current is added once per STEP (the push from the stirrer's own travel is
                // per unit of distance), so at the resting rate it carries `_rateMul` (1 otherwise):
                // the same push per second. bar-fog-perf measured it: without this the fog at 48 Hz
                // moved ~20% less, because on the bar the current is ~15x the stirrer's own push.
                const vx = (vx0 * (1.0 - ambientVortex) + vxr * ambientVortex)
                         + ambientCurrentX * _rateMul;
                const vy = (vy0 * (1.0 - ambientVortex) + vyr * ambientVortex)
                         + ambientCurrentY * _rateMul;
                _strokeSlot(1 + i, s.px, s.py, x, y, vx, vy,
                            // × _rateMul: the same dye per SECOND at the resting rate (1 otherwise)
                            { strength: ambientDye * env * _rateMul,
                              dyeMul: _dyeMul,
                              radiusMul: 1.15,
                              // TRK-3495 — the spectrum term. Sampled at the
                              // stirrer's CURRENT x, so a stirrer crossing the
                              // bar is driven by each band in turn as it
                              // passes through that band's slice.
                              forceMul: ambientAmp * env * damp * boost
                                        * (1.0 + spectrumDrive * _bandAt(x)) });
            } else {
                _clearSlot(1 + i);
            }
            s.px = x; s.py = y; s.has = true;
        }
        // reference: nextPulse = now + 2200 + random*3600. Beats bring it forward.
        if (musicActive && audioPulse > 0.5 && ts > _nextPulse - 1.4) _nextPulse = ts;
        if (_stir.length > 0 && ts > _nextPulse) {
            _nextPulse = ts + 2.2 + Math.random() * 3.6;
            const s = _stir[Math.floor(Math.random() * _stir.length)];
            if (s.has) _plsPending = { x: s.px, y: s.py };
        }
    }

    // swirl-live.html `_intro`
    function _introStep() {
        if (_introAt < 0) { _clearSlot(4); _clearSlot(5); return; }
        const t = (time - _introAt) / _introT;
        if (t < 0) { _clearSlot(4); _clearSlot(5); return; }
        if (t >= 1) { _introAt = -1; _clearSlot(4); _clearSlot(5); return; }
        _clearSlot(4); _clearSlot(5);
        for (let i = 0; i < _emitters.length; i++) {
            const em = _emitters[i];
            if (t < em.t0 || t > em.t1) continue;
            const e = (t - em.t0) / (em.t1 - em.t0);
            const p = em.f(e);
            if (em.has)
                _strokeSlot(em.slot, em.px, em.py, p.x, p.y, p.x - em.px, p.y - em.py,
                            { strength: introStrength, radiusMul: 0.75, dyeMul: _dyeMul });
            em.px = p.x; em.py = p.y; em.has = true;
        }
        for (let j = 0; j < _dollops.length; j++) {
            const d = _dollops[j];
            if (!d.done && t >= d.t) { d.done = true; dropAt(d.x, d.y, introStrength); }
        }
    }

    // ═════════════════════════════════════════════════════════════════
    //  The pass chain. DECLARATION ORDER IS THE EXECUTION ORDER — Qt
    //  updates ShaderEffectSource layers during scene-graph preprocess,
    //  in child order, before the frame is drawn. Moving any block below
    //  changes the simulation.
    //
    //  Every layer is RGBA16F. That is load-bearing: velocity here reaches
    //  the thousands and pressure/divergence go negative, so an 8-bit
    //  target does not merely band, it destroys the field. Qt only offers
    //  RGBA16F/RGBA32F/RGBA8, so the reference's RG16F and R16F targets
    //  become RGBA16F with the extra channels unused.
    // ═════════════════════════════════════════════════════════════════

    // 0 ── PRIMING (feedback buffers start as GPU garbage).
    // Three passes read a buffer that is only written LATER in the chain —
    // velBuf (step 1), the pressure tail (step 5) and dyeBuf (step 9) — so on
    // the very first step they sample a texture that has never been rendered.
    // A fresh RGBA16F texture is not zeroed: it holds whatever the GPU
    // allocator last kept there, and recycled memory (the Start menu's Loader
    // builds and frees this whole chain on every open) can decode as half
    // floats that are NaN/Inf. One NaN in the feedback loop is permanent —
    // advect and splat carry it forward every frame — and the display pass
    // then draws nothing at all: the Start menu opened with no paint while
    // `running` was true and the clock was ticking. The bar never rebuilds
    // its Swirl, which is why only the Loader-hosted panels went dark, and
    // only after a few opens. Until the first step has written every
    // feedback buffer, those reads come from a cleared texture instead.
    property int _primeSteps: 0
    readonly property bool _primed: _primeSteps >= 2

    // 0b ── UNPRIME WHEN THE WINDOW GOES (Q-010d: the unplug crash).
    // The four feedback reads above are reference CYCLES as far as Qt is
    // concerned: a ShaderEffect pins the window of every texture it reads
    // (refWindow), and a ShaderEffectSource pins its sourceItem's — so
    // velSplat → velBuf → velAdvFx → … → velSplatBuf → velSplat holds itself.
    // When the window is torn down (a screen unplugged, a delete-on-hide
    // popup closed) Qt's derefWindow walk can't drop a cycle to zero: every
    // item in it keeps a raw pointer to the QQuickWindow after that window
    // is freed. Quickshell deletes the window before the items, and the late
    // derefWindow then writes into freed memory — heap corruption that crashed
    // qs on unplug with a different stack every time.
    // `_win` changes to null while the window is still alive (it is part of
    // that very walk), so dropping the prime here re-points all four reads at
    // zeroBuf and the cycles unwind cleanly, inside the window's lifetime.
    // It is also correct on its own terms: a new window means new, unwritten
    // layer textures, which is exactly what priming is for.
    on_WinChanged: if (_win === null) _primeSteps = 0
    // T-0088: a new dye scale AFTER the field has been written (the panel's scale or mode was changed, or the host
    // handed over another screen) is two new, unwritten dye textures, which is the case priming is for; and what was
    // painted went with the old ones, so a surface that paints itself on load paints itself again (a frozen or a
    // sleeping field has no later step that would). Before the first step there is nothing to do, which is also
    // the one time this fires on a panel up to 1920 device pixels wide: while the item is built, as the scale
    // takes its first value. There it is 1 from then on.
    on_DyeUpChanged: {
        if (_primeSteps === 0) return;
        _primeSteps = 0;
        if (playIntroOnLoad) ignite();
    }
    Item { id: zeroSrc; width: 4; height: 4 }
    ShaderEffectSource {
        id: zeroBuf
        sourceItem: zeroSrc; hideSource: true; live: !root._primed
        smooth: false; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(4, 4)
        format: ShaderEffectSource.RGBA16F
    }

    // 1 ── splat into velocity (reads last frame's velocity)
    ShaderEffect {
        id: velSplat
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_splat" + root._sfx + ".frag.qsb")
        property variant uTarget: root._primed ? velBuf : zeroBuf
        property real mode: 0
        // NYX_OPEN_TOP build only (the plain build has no such uniforms)
        property vector4d tank: root._tank
        property vector4d heat: Qt.vector4d(root.heatGain, 0, 0, 0)
        property vector4d bed: Qt.vector4d(0, 0, 0, 0)
        property real aspect: root._asp
        property real time: 0                 // written by _pushClock
        property vector4d sweep: Qt.vector4d(root.sweepLo, root.sweepHi, root.sweepGamma, 0)
        property color r0: root.ramp[0]
        property color r1: root.ramp[1]
        property color r2: root.ramp[2]
        property color r3: root.ramp[3]
        property color r4: root.ramp[4]
        property color r5: root.ramp[5]
        property color r6: root.ramp[6]
        // written by the step (_setSlot / onTriggered), never bound
        property vector4d sA0: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA1: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA2: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA3: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA4: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA5: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB0: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB1: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB2: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB3: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB4: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB5: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC0: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC1: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC2: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC3: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC4: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC5: Qt.vector4d(0, 0, 0, 0)
        property vector4d dolA: Qt.vector4d(0, 0, 0, 0)
        property vector4d dolB: Qt.vector4d(0, 0, 0, 0)
        property vector4d pls: Qt.vector4d(0, 0, 0, 0)
    }
    ShaderEffectSource {
        id: velSplatBuf
        sourceItem: velSplat; hideSource: true; live: root._clockOn && root._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 2 ── curl
    ShaderEffect {
        id: curlFx
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_curl.frag.qsb")
        property variant uVelocity: root.guestVelOut ? root.guestVelOut : velSplatBuf
        property vector4d texel: root._texel
    }
    ShaderEffectSource {
        id: curlBuf
        sourceItem: curlFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: false; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 3 ── vorticity confinement
    ShaderEffect {
        id: vortFx
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_vorticity" + root._sfx + ".frag.qsb")
        property variant uVelocity: root.guestVelOut ? root.guestVelOut : velSplatBuf
        property variant uCurl: curlBuf
        property real curl: root._curl
        property real dt: 1 / 60              // written by _pushClock
        property vector4d texel: root._texel
        // NYX_OPEN_TOP build only. `uDye` is LAST step's dye — dyeBuf is
        // written at step 10, after this reads it, the same feedback edge
        // the splat passes use. `time` and `uDye` are parked on constants
        // for a host on the plain build so that nothing here marks this
        // item dirty or names a buffer it has no use for.
        property vector4d tank: root._tank
        property vector4d lift: Qt.vector4d(root.lift, root.weight, root.liftFrom, root.liftTo)
        property vector4d wind: Qt.vector4d(root.wind, root.windPx, root.windSpeed, root.width)
        property real time: 0                 // written by _pushClock (0 on the plain build)
        property variant uDye: (root._open && root._primed) ? dyeBuf : zeroBuf
    }
    ShaderEffectSource {
        id: vortBuf
        sourceItem: vortFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 4 ── divergence
    ShaderEffect {
        id: divFx
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_divergence.frag.qsb")
        property variant uVelocity: vortBuf
        property vector4d texel: root._texel
    }
    ShaderEffectSource {
        id: divBuf
        sourceItem: divFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: false; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 5 ── warm-start the pressure solve from 0.8 × last frame's answer.
    //      pTail is written at step 6 below, i.e. AFTER this reads it.
    ShaderEffect {
        id: pClearFx
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_clear" + root._sfx + ".frag.qsb")   // .open: non-finite guard
        property variant uTexture: (root._primed && root._pTail) ? root._pTail.out : divBuf
        property real value: root.pressureScale
        // .open build: carries the step counter (_kickChain); the plain build has no such uniform
        property vector4d texel: root._texel
    }
    ShaderEffectSource {
        id: pClearBuf
        sourceItem: pClearFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: false; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 6 ── the Jacobi chain. 22 iterations, up to FOUR per layer (4+4+4+4+4+2 = 6 links, was 22).
    // IDLE COST (Q-002): swirl_pressure2/4.frag do 2/4 iterations in one layer and give the same bits as that many
    // single links: they redo the neighbours' iterations and round each as the RGBA16F layer between two links did
    // (proved texel for texel: tests/swirl_pressure_bits.py). A layer pass is mostly CPU, and the bar's fog steps
    // ~82 times a second, so this is ~1300 fewer passes a second for the same solve.
    // GPU COST (T-0327): the `.gather` build of the same two files reads the field four texels at a time and is about
    // half the price for the same bits (tests/test_bar_smoke_gpu_t0327.py, on Intel, AMD and NVIDIA). It is GLSL 4.00,
    // so only a desktop OpenGL 4 context gets it; anything else keeps the files that run everywhere.
    readonly property bool _gl4: GraphicsInfo.api === GraphicsInfo.OpenGL
                                 && GraphicsInfo.renderableType === GraphicsInfo.SurfaceFormatOpenGL
                                 && GraphicsInfo.majorVersion >= 4
    readonly property var _pPlan: {
        const plan = [];
        for (let left = Math.max(0, pressureIterations); left > 0; left -= plan[plan.length - 1])
            plan.push(left >= 4 ? 4 : left >= 2 ? 2 : 1);
        return plan;
    }
    Repeater {
        id: pChain
        model: root._pPlan.length
        // P1-T4: how many links have arrived. `itemAt()` is a plain call, not something a binding is told about, and
        // inside a page that loads asynchronously (a Settings page) a link is built BEFORE the one ahead of it has
        // been handed to this Repeater. Read once, `itemAt(index - 1)` was null there: five of the six links were
        // left unwired (and each logged a TypeError), so the pressure solve never ran. Counting arrivals makes the
        // links look again. In a tree built in one go (the bar) every link finds its neighbour first time, as before.
        property int made: 0
        onItemAdded: pChain.made++
        delegate: Item {
            id: link
            required property int index
            readonly property int iterations: root._pPlan[link.index] || 1
            readonly property ShaderEffectSource out: pBuf
            readonly property ShaderEffect fx: pFx
            ShaderEffect {
                id: pFx
                width: root._simW; height: root._simH
                blending: false
                fragmentShader: Qt.resolvedUrl(
                    link.iterations === 4 ? (root._gl4 ? "shaders/swirl_pressure4.gather.frag.qsb" : "shaders/swirl_pressure4.frag.qsb")
                  : link.iterations === 2 ? (root._gl4 ? "shaders/swirl_pressure2.gather.frag.qsb" : "shaders/swirl_pressure2.frag.qsb")
                                          : "shaders/swirl_pressure.frag.qsb")
                readonly property Item _prev: pChain.made > 0 && link.index > 0 ? pChain.itemAt(link.index - 1) : null
                property variant uPressure: _prev ? _prev.out : pClearBuf
                property variant uDivergence: divBuf
                property vector4d texel: root._texel
            }
            ShaderEffectSource {
                id: pBuf
                sourceItem: pFx; hideSource: true; live: root._clockOn && root._stepNow
                smooth: false; wrapMode: ShaderEffectSource.ClampToEdge
                textureSize: Qt.size(root._simW, root._simH)
                format: ShaderEffectSource.RGBA16F
            }
        }
    }
    readonly property var _pTail: pChain.made > 0 && pChain.count > 0 ? pChain.itemAt(pChain.count - 1) : null

    // 7 ── gradient subtract (the projection)
    ShaderEffect {
        id: gradFx
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_gradient.frag.qsb")
        property variant uPressure: root._pTail ? root._pTail.out : pClearBuf
        property variant uVelocity: vortBuf
        property vector4d texel: root._texel
    }
    ShaderEffectSource {
        id: gradBuf
        sourceItem: gradFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 8 ── advect velocity through itself. velBuf closes the loop back to 1.
    ShaderEffect {
        id: velAdvFx
        width: root._simW; height: root._simH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_advect" + root._sfx + ".frag.qsb")
        property variant uVelocity: gradBuf
        property variant uSource: gradBuf
        property real dt: 1 / 60              // written by _pushClock
        property real dissipation: root.velocityDecay
        property vector4d texel: root._texel
        // NYX_OPEN_TOP build only
        property vector4d tank: root._tank
        property vector4d air: Qt.vector4d(root.airDrag, root.fogReach, root.spongeVel, root.spongePx)
        property vector4d flow: Qt.vector4d(root.airDragShape, 0, 0, 0)
        property vector4d src: Qt.vector4d(1 / root._simW, 1 / root._simH, root._simW, root._simH)
    }
    ShaderEffectSource {
        id: velBuf
        sourceItem: velAdvFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._simW, root._simH)
        format: ShaderEffectSource.RGBA16F
    }

    // 9 ── splat into dye (reads last frame's dye)
    ShaderEffect {
        id: dyeSplat
        width: root._dyeW; height: root._dyeH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_splat" + root._sfx + ".frag.qsb")
        property variant uTarget: root._primed ? dyeBuf : zeroBuf
        property real mode: 1
        // NYX_OPEN_TOP build only (the plain build has no such uniforms)
        property vector4d tank: root._tank
        property vector4d heat: Qt.vector4d(0, 0, 0, 0)   // written by _pushClock (carries dt)
        property vector4d bed: Qt.vector4d(root.fogBedColor.r, root.fogBedColor.g, root.fogBedColor.b, 0)
        property real aspect: root._asp
        property real time: 0                 // written by _pushClock
        property vector4d sweep: Qt.vector4d(root.sweepLo, root.sweepHi, root.sweepGamma, 0)
        property color r0: root.ramp[0]
        property color r1: root.ramp[1]
        property color r2: root.ramp[2]
        property color r3: root.ramp[3]
        property color r4: root.ramp[4]
        property color r5: root.ramp[5]
        property color r6: root.ramp[6]
        // written by the step (_setSlot / onTriggered), never bound
        property vector4d sA0: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA1: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA2: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA3: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA4: Qt.vector4d(0, 0, 0, 0)
        property vector4d sA5: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB0: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB1: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB2: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB3: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB4: Qt.vector4d(0, 0, 0, 0)
        property vector4d sB5: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC0: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC1: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC2: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC3: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC4: Qt.vector4d(0, 0, 0, 0)
        property vector4d sC5: Qt.vector4d(0, 0, 0, 0)
        property vector4d dolA: Qt.vector4d(0, 0, 0, 0)
        property vector4d dolB: Qt.vector4d(0, 0, 0, 0)
        property vector4d pls: Qt.vector4d(0, 0, 0, 0)
    }
    ShaderEffectSource {
        id: dyeSplatBuf
        sourceItem: dyeSplat; hideSource: true; live: root._clockOn && root._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._dyeW, root._dyeH)
        format: ShaderEffectSource.RGBA16F
    }

    // 10 ── advect dye through the new velocity. mipmap because the display
    //       pass bloom is three textureLod taps.
    ShaderEffect {
        id: dyeAdvFx
        width: root._dyeW; height: root._dyeH
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/swirl_advect" + root._sfx + ".frag.qsb")
        property variant uVelocity: velBuf
        property variant uSource: root.guestDyeOut ? root.guestDyeOut : dyeSplatBuf
        property real dt: 1 / 60              // written by _pushClock
        property real dissipation: root.decayRate
        // ⚠ the VELOCITY texel, not the dye's — see shaders/swirl_advect.frag
        property vector4d texel: root._texel
        // NYX_OPEN_TOP build only
        property vector4d tank: root._tank
        property vector4d air: Qt.vector4d(root.airThin, root.fogReach, root.spongeDye, root.spongePx)
        property vector4d flow: Qt.vector4d(root.airThinShape, root.heatLoss, root.advectSharp, 0)
        property vector4d src: Qt.vector4d(1 / root._dyeW, 1 / root._dyeH, root._dyeW, root._dyeH)
    }
    ShaderEffectSource {
        id: dyeBuf
        sourceItem: dyeAdvFx; hideSource: true; live: root._clockOn && root._stepNow
        smooth: true; mipmap: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(root._dyeW, root._dyeH)
        format: ShaderEffectSource.RGBA16F
    }

    // 11 ── dye → light, masked to the panel radius
    ShaderEffect {
        id: view
        anchors.fill: parent

        // ── going to sleep is a FADE, not a cut ──────────────────────
        // This was `visible: root.running || linger.running`, a boolean, so
        // the instant the 12 s linger expired the whole field blinked out of
        // existence in one frame. The owner's words, watching it: "when it
        // stops it stops and disappears right away … I want it to feel real
        // when it's disappearing."
        //
        // The sim itself still stops dead at the same moment — `frames` is
        // driven off `root.running` and every buffer holds its last content
        // when it is not `live` — so this costs no solver passes at all. It
        // is the last computed frame dimming out over a second and a half.
        //
        // Asymmetric on purpose, the same rule as Theme's durations: waking
        // is information arriving and must be immediate, sleeping is the
        // system getting out of your way and should take its time.
        // ── …but it does NOT fade to nothing ─────────────────────────
        // This was `? 1 : 0`, and the owner's report was simply "the swirls
        // aren't there now when I try and test". They were not: 12 s after the
        // last stimulus the field went to zero opacity and the horizon was a
        // hairline over black. The most distinctive thing in the build was
        // invisible for all but a few seconds at a time, and only ever while
        // your hand was already on it.
        //
        // It now settles to `restOpacity` instead. This costs NOTHING: the
        // simulation still stops dead at the same instant — `frames` is
        // stopped and every layer's `live` is false — and the buffers hold
        // their last content, so what remains on screen is a static texture
        // the scene graph is already compositing. Zero solver passes, zero
        // scheduled frames, WIP-14's 0.1–0.2 % idle is unaffected, and the
        // seam is always alive to look at.
        //
        // ⚠ One line of agent B's file, changed on the owner's direct report.
        // Nothing about the solver, the tuning or the look is touched — this
        // is only what happens to the LAST FRAME once the sim has stopped.
        opacity: (root.running || linger.running) ? 1 : root.restOpacity
        visible: opacity > 0.004
        Behavior on opacity {
            // Disabled while the window is unmapped (WIP-245): a 1.5 s
            // NumberAnimation ticking opacity on an item in an unexposed
            // window is the same dirty-list walk the window gate exists
            // to stop — the fade is for eyes, and there are none.
            enabled: root.windowExposed
            NumberAnimation {
                duration: view.opacity < 0.5 ? 220 : 1500
                easing.type: Easing.InOutQuad
            }
        }

        fragmentShader: Qt.resolvedUrl("shaders/swirl_view" + root._sfx + ".frag.qsb")

        property variant dye: root._primed ? dyeBuf : zeroBuf
        // ── NYX_OPEN_TOP build only ─────────────────────────────────────
        // All static per host except `tank`/`fog*` when a host animates
        // them, which none does: like `dissolve` below, they never mark
        // this item dirty on their own. `vel` is the solved velocity, for
        // the fog's flow-carried detail.
        property vector4d tank: Qt.vector4d(root._k, root._k - 1, root._tankH,
                                            Math.max(0, Math.min(1, root.openTop)))
        property vector4d fogA: Qt.vector4d(root.fog, root.fogSigma, root.fogEvap, root.fogReach)
        property vector4d fogB: Qt.vector4d(root.fogSoften, root.fogKeyGain, root.fogAmbGain, root.fogShadow)
        property vector4d fogC: Qt.vector4d(root.fogDetail, root.fogDetailPx, root.fogCarry, root.fogFar)
        property vector4d fogD: Qt.vector4d(root.fogRelief, root.fogEdge, root.fogVeil, root.fogDark)
        property vector4d fogKey: Qt.vector4d(root.fogKey.r, root.fogKey.g, root.fogKey.b, root.fogLadder)
        property vector4d fogAmb: Qt.vector4d(root.fogAmb.r, root.fogAmb.g, root.fogAmb.b, root.fogTint)
        property vector4d fogGlow: Qt.vector4d(root.fogGlow.r * root.fogGlowGain,
                                               root.fogGlow.g * root.fogGlowGain,
                                               root.fogGlow.b * root.fogGlowGain, root.fogGlowPx)
        property vector4d fogLight: Qt.vector4d(root.fogLightX, root.fogLightY, root.fogLightZ, root.fogEvapShape)
        property vector4d simTx: Qt.vector4d(1 / root._simW, 1 / root._simH, root.fogContrast, root.fogGrain)
        property vector4d bolt0: Qt.vector4d(0, 0, 0, 1)   // written by _boltStep
        property vector4d bolt1: Qt.vector4d(0, 0, 0, 1)
        property vector4d boltCol: Qt.vector4d(root._boltC0.r, root._boltC0.g, root._boltC0.b, root.fogBody)
        property vector4d boltCol1: Qt.vector4d(root._boltC1.r, root._boltC1.g, root._boltC1.b, 0)
        property variant inlay: root.inlaySource ? inlayBuf : zeroBuf
        property vector4d inlayCfg: Qt.vector4d(root.inlaySource ? root.inlayAmount : 0, root.inlayDepth,
                                                root.inlayGlow, root.inlaySoft)
        property vector4d inlayC0: Qt.vector4d(root.inlayColor.r, root.inlayColor.g, root.inlayColor.b, root.inlayClear)
        property vector4d inlayC1: Qt.vector4d(root.inlayWarm.r, root.inlayWarm.g, root.inlayWarm.b, root.inlayErode)
        property vector4d fogP: Qt.vector4d(root.fogSheets, root.fogSheetSpeedA, root.fogSheetSpeedB,
                                            root.calmSource ? root.calmGain : 0)
        property variant calm: root.calmSource ? calmBuf : zeroBuf
        property vector4d inlayC2: Qt.vector4d(root.inlayCool.r, root.inlayCool.g, root.inlayCool.b, 0)
        property vector4d inlayBox: Qt.vector4d(root.inlayLineX0, root.inlayLineX1, root.footLift / Math.max(1, root._tankH), 0)
        property vector4d fogQ: Qt.vector4d(root.fogCloud, root.fogCloudPx, root.fogCloudBulge, root.fogCloudMist)
        property vector4d fogQ2: Qt.vector4d(root.fogCloudBody.r, root.fogCloudBody.g, root.fogCloudBody.b, root.fogCloudHaze)
        property vector4d fogQ3: Qt.vector4d(root.fogCloudCool.r, root.fogCloudCool.g, root.fogCloudCool.b, root.fogCloudCoolMix)
        property vector4d fogR: Qt.vector4d(root.fogGlowShape, root.fogGlowFootPx, root.fogGlowGamma, root.fogSoftTop)
        property vector4d fogBow: Qt.vector4d(root.fogRainbow, root.fogRainbowSpan, root.fogRainbowShift, root.fogRainbowLean)
        property vector4d ribbon: Qt.vector4d(root.ribbonStage0, root.ribbonStage1, root.ribbonY, root.inlaySource ? root.ribbonGain : 0)
        property vector4d ribbonC0: Qt.vector4d(root.ribbonFrom.r, root.ribbonFrom.g, root.ribbonFrom.b, root.ribbonHalf)
        property vector4d ribbonC1: Qt.vector4d(root.ribbonTo.r, root.ribbonTo.g, root.ribbonTo.b, 0)
        property variant puff: (root._open && root.fogCloud > 0) ? puffBuf : zeroBuf
        property vector4d fogE: Qt.vector4d(root.fogFolds, root.fogFoldGain, root.fogBillow, root.fogUnderlight)
        property variant vel: (root._open && root._primed) ? velBuf : zeroBuf
        property real time: 0                 // written by _pushClock
        property real cornerRadius: root.cornerRadius
        property vector4d size: Qt.vector4d(root.width, root.height,
                                            1 / root._dyeW, 1 / root._dyeH)
        // ── WIP-700 · the scan swell ────────────────────────────────────
        // `look.y` is bloom. A finished Hemera scan lifts it by up to 40%
        // over ~2.2 s and lets it back down over ~4.8 s, once, and then the
        // animation is over — `PaintMood.pulse` returns to a hard 0 and this
        // expression is numerically the picture it was before.
        //
        // The DISPLAY pass and not the splat pass, deliberately. WIP-648's
        // law is that dye is injected per unit TIME, never per event, and a
        // scan finishing is an event; laying a dollop for it would be the
        // exact shape that flooded the collide playground. Bloom is a
        // property of how the dye already in the field is SHOWN, so a swell
        // costs no deposit, cannot accumulate, and is bounded by the field
        // that is there — a hundred scans in a row would look like one.
        //
        // Gated on `windowExposed` for the same reason its `audio` sibling
        // below is: an animating uniform marks this item dirty, and doing
        // that inside an unmapped window is the WIP-245 dirty-list walk.
        property real moodPulse: root.windowExposed ? PaintMood.pulse : 0
        property vector4d look: Qt.vector4d(root.exposure,
                                            root.bloom * (1 + view.moodPulse * 0.40),
                                            root.saturation, root.sheen)
        // ── the last ungated uniform on this pass (WIP-245 shape) ───
        // Its three siblings are already safe: `time` only ever advances
        // inside the gated FrameAnimation, and `look`/`size`/`cornerRadius`
        // are static. This one is not — every host wires it straight to
        // Beat (Spill.qml:103-106, Bar.qml), so it re-evaluated at cava's
        // frame rate and marked `view` dirty whether or not the window was
        // on screen. `view` is `visible: opacity > 0.004` and restOpacity
        // is 0.62, so it is a live, VISIBLE item inside an unmapped
        // window — the dirty-list walk this gate exists to stop.
        //
        // The reachable trigger is the Spill: its PanelWindow is
        // `visible: Prefs.swirlEnabled` and its Swirl is NOT behind a
        // Loader, so switching swirls off in Settings while music plays
        // left this binding churning in a window the compositor had
        // dropped. The four Loader-wrapped hosts were never exposed to
        // it — their item is destroyed, which is stronger than any gate.
        //
        // Gated on `windowExposed`, NOT on `running`: `running` also falls
        // when the 12 s linger expires, and the field is meant to keep
        // breathing on its last frame while the sim sleeps. So this
        // changes nothing whatsoever while the window is mapped —
        // including the bar's `alwaysAlive` seam, whose window never
        // unmaps by design and whose gate is armed once at startup.
        //
        // Zero is the resting value, not a stand-in: the shader reads
        // `bloomG = look.y * (1 + 0.45*audio.x + 0.60*audio.w)`, so an
        // all-zero vector is numerically the no-music picture.
        //
        // perf-diag 12-06: ALSO zero while the host says the surface is out of sight (`hold`: the bar's
        // fog while the visualiser has taken over, locked, fullscreen) or the item is not visible at all.
        // Nothing can be seen there, and this binding was rebuilding its vector4d on every one of the
        // beat engine's ~94 frames/s, four times per frame per swirl, for a picture that is not drawn.
        // A visible, un-held swirl takes exactly the same path as before.
        property vector4d audio: (root.windowExposed && root.visible && !root.hold)
            ? Qt.vector4d(root.audioBass, root.audioMid,
                          root.audioHigh, root.audioPulse)
            : Qt.vector4d(0, 0, 0, 0)
        // reference: BASE = [0.014, 0.018, 0.048]
        property vector4d base: Qt.vector4d(0.014, 0.018, 0.048, root.opaque ? 1 : 0)
        // WIP-880 — x = 0 is the shipped paint and the shader's own default;
        // the compiled GLSL for that path is line-for-line what it was before
        // this uniform existed (`qsb --dump` diff, both 330 and 300 es).
        // Live with no restart: Prefs watches settings.json, this binding
        // re-evaluates, and a uniform change is one dirty frame.
        property vector4d shadow: Qt.vector4d(root._shadowGlow,
                                              root.shadowOcclusion,
                                              root.shadowNorm,
                                              root.shadowFlowLine)
        // x = 0 is the shipped hard edge. Static per host, so this costs
        // nothing per frame; it is not gated on `windowExposed` because it
        // never animates and so never marks `view` dirty (contrast `audio`
        // above, which does).
        property vector4d dissolve: Qt.vector4d(root._dissolveFrac, root.fogEnds, 0, 0)
        // TRK-3476 — x = 0 is OFF and is the default on every surface, so
        // the compiled path for everybody who does not ask is what it was.
        // Static per host like `dissolve`, so it never marks `view` dirty.
        property vector4d liquid: Qt.vector4d(root.liquidStrength,
                                              root.liquidPooling,
                                              root.liquidCaustic,
                                              root.liquidThreshold)
        property variant bg: root.refractSource !== null ? root.refractSource
                                                        : dyeBuf
        property vector4d refractCfg: Qt.vector4d(root.refractAmount,
                                                  root.refractDispersion,
                                                  root.refractVScale, 0)
        property vector4d contourTint: Qt.vector4d(root.contourColor.r,
                                                   root.contourColor.g,
                                                   root.contourColor.b,
                                                   root.contourTintAmount)
        property vector4d contourTint2: Qt.vector4d(root.contourColor2.r,
                                                    root.contourColor2.g,
                                                    root.contourColor2.b,
                                                    root.contourTint2Amount)
        property vector4d liquidPool: Qt.vector4d(root.liquidPoolColor.r,
                                                  root.liquidPoolColor.g,
                                                  root.liquidPoolColor.b, 0)
        property vector4d filament: Qt.vector4d(root.shadowFilament,
                                                root.shadowFilamentT,
                                                root.shadowFilamentW,
                                                root.shadowHaloFloor)
    }
}
