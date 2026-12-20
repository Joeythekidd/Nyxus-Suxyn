pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE ANALYSER. The back face of the bar.
//                                        TRK-3697 / TRK-3713 / TRK-3718
//
// ══ THE RECORD · THREE ROUNDS, THREE REJECTIONS, ALL KEPT ═══════════════
// Round 1 (64 columns, 30 px pitch, glass rungs): "thats not correct the
// bars are to big way to big i wanted thin like the ones i seen". Round 2
// (384 flat delegates): "music grapgh need to move more and flow waves ups
// and downs there to stiff" — answered three times inside one session (the
// smoothstep→gamma→smoothstep reversal is recorded in the ledger and in
// docs/proof/barspectrum-0901/); the colour went rainbow on his
// instruction and came back off it on his instruction ("the one that
// worked can you make it that pal color and do the tips magna" — the
// rainbow is GONE, not hidden behind a setting; a token naming a
// superseded ruling is how a gate turns into a lock, AGENTS.md `13vd`).
// And after all of it, 2026-09-02: "it was working out at all looked like
// shit and it took way to long for what i got ... i want alot of motion
// so i want that thing going crazy to the beat".
//
// ══ ROUND 3 · WHAT CHANGED AND WHY IT IS A SHADER NOW ═══════════════════
// The delegate build's own measured cost fit — 5.8 + 0.254 × bars pp of a
// core at 46.88 fps — prices the 384-column field the engine now sends at
// roughly a FULL CORE of QML binding work. That is unshippable next to a
// living paint that costs ~20 pp, and it is also why round 2 could not
// afford any motion beyond the data itself. So the field is drawn by ONE
// ShaderEffect (shaders/spectrum_view.frag): columns are cut per-fragment
// out of one quad, the spectrum crosses as a 384×1 texture whose linear
// filter does band→column interpolation for nothing, and the CPU's whole
// per-frame job is one ImageData upload. The motion — per-column wobble,
// the PLL kick surge, the downbeat ripple, the tip halo — costs fragment
// ALU, which the delegate build's own fill-rate test showed is not the
// binding constraint on this surface (a 2× fill change moved it under one
// point).
//
// The shape is MIRRORED off a centre spine — the references' strongest
// common shape ("the whole bar shooting up and down"), twice the apparent
// motion for the same data. Rest is FLAT ("graph have to start flat"): no
// floor, no stubs — a quiet column collapses into the 1 px spine, and
// silence upstream is an EMPTY array, so stillness is still the absence of
// a code path, not one.
//
// ══ ROUND 4 · AN OPAQUE FACE, A SEGMENTED FIELD, A SPECTRUM ═ TRK-3778 ══
// Owner, 2026-09-06, with five new references: "this is how i want the
// visulizer to be with out the swirls behond it its suppose to flip over to
// this when music plays then backnormal when no music playing" — and, on
// how to read the images, "i was sending those ... just to give you a visual
// of what i was thinking ... just to go off". They are DIRECTION.
//
// Four things, each argued at its own site below:
//   · THE GROUND — an opaque `void_` face, so no living paint reads through
//     it. This is the ruling, and the block below records the misreading it
//     corrects (a previous round moved this plate DOWN a z level to make
//     MORE swirl visible, on the same sentence read backwards).
//   · THE CELL — the envelope is cut into LED segments. It is the one
//     reference form that spends no height on furniture, which is the
//     binding constraint at `chromeH` 84.
//   · THE RAMP — body hue by frequency, `Theme.spectrumRamp`. Two arcs of
//     his own palette, one hard step, zero periwinkle columns (measured).
//   · THE PEAK HOLD — the one piece of STATE a fragment shader cannot own,
//     carried in a second row of the texture the CPU already writes, and
//     the surviving role of the magma tip ruling.
//
// ══ ROUND 5 · TWO REJECTIONS ON ONE SCREENSHOT ═══ TRK-3809 / TRK-3810 ══
// He saw round 4 running and answered it in one sentence, 2026-09-06:
//
//   "also the music visulizer there like lines riuning through the
//    bootom/middle of it and the record get rid of"
//
// REJECTION 4 · THE RIBBONS (TRK-3741, removed TRK-3809). The "lines
// running through the bottom/middle" were the five flowing neon curves
// composited under the field. What is worth keeping is not the code but
// WHY THE MEASUREMENT SAID THEY WERE NOT THERE: TRK-3778's proof measured
// this face by COLUMN MINIMUM, with the field SILENT, and reported a
// p10–p90 spread of 0.00 — from which it concluded "a wash cannot be flat".
// Every ribbon term is × live, so the silent measurement could not see
// them; and a column-minimum metric is BLIND TO HORIZONTAL STRUCTURE BY
// CONSTRUCTION, so even a loud one could not. The full argument, and what
// the streaks actually turned out to be, is in the shader's own header —
// short version: a soft falloff with NO CUTOFF is a full-surface element,
// and five of them summed to a continuous wash over two thirds of the
// bar's height. scripts/measure-bar-rows.py is the metric that can see it.
//
// REJECTION 4b · THE RECORD (TRK-3741, deleted TRK-3810). Built as a
// tempo-locked turntable at the left, approved from a still the morning it
// shipped, rejected the same evening once he watched it move, briefly
// reprieved as a right-hand DJ scratcher, then deleted outright — "and get
// rid of the record sorry". Nothing of the scratcher ever reached his
// machine. The full arc and the rule it produced (on this surface nothing
// is approved until he has seen it MOVING on his own screen — a still is
// not evidence here) are at § THE RECORD below, where the code used to be.
//
// ══ WHAT THIS FILE STILL IS NOT ═════════════════════════════════════════
//  · NOT a Swirl and it does not touch one — `Swirl`/`SwirlChip` stay
//    frozen. Its one shader is its own, in its own file.
//  · It spawns NO process and holds NO per-column animators. The one
//    FrameAnimation runs only while the graph is up (or fading) and stops
//    dead on silence; the note glyphs are a fixed pool, not a particle
//    system, and the scratcher's platter is integrated on that same tick
//    rather than by an animator of its own. Its only inputs are `Beat.spectrum` and the beat singleton's
//    own struck values (`kick`, `pulse`, `downbeat`), which arrive on
//    frames the ONE long-lived nyxus-beat-engine was already sending.
//  · THE NOTES are the one thing here that is drawn rather than measured —
//    the owner asked for them by reference ("the omnes with the music
//    notes inside of them"). They are honest about WHEN (spawned only by
//    the PLL's struck kick, magma on the downbeat) and WHERE (launched
//    from a band chosen in proportion to its own level), and they are
//    capped at 26 on screen, two per 110 ms strike — one sixteenth note
//    at his library's measured tempo — so they read as punctuation, not
//    weather. TRK-3811 raised that from 6 and 260 ms on his instruction.
import Quickshell
import QtQuick
import "LyricPhrase.js" as LyricPhrase

Item {
    id: root
    // true while the living-fog bar draws the lyrics itself (BarSeam: airBar && fog inlay && swirls)
    // ...and only while the fog is actually on show (music mode fades it out: then these phrases are the line)
    readonly property bool fogOwnsLyrics: Prefs.barSwirlAir === "bar" && Prefs.barFogInlay && Prefs.swirlEnabled
                                          && BarGeo.fogShown

    // ── TRK-4206 · THE JITTER, FOUND AND HELD ──────────────────────────────
    // Owner, standing complaint: the bar visualiser "flashes on and off really
    // quick, like a jitter" the whole time music plays.
    //
    // Two things had already been ruled out by earlier work and are NOT the
    // cause: Beat.hot and the old route gate were both sampled stable-true
    // across 30 consecutive frames, and Beat.qml's _engineFrame() sp-absent /
    // sp-empty / sp-valued handling was read line by line and is correct. So
    // the gate was never "the engine says nothing is playing".
    //
    // What was never checked is the OTHER half of the same boolean. `live` was
    //     Beat.hot && root.levels.length > 0
    // and `levels` was Beat.spectrum STRAIGHT THROUGH. A single engine tick
    // that arrives with an empty array therefore takes `live` false, which
    // takes `liveT` to 0 through the Behavior, which sets `visible: false` on
    // the ShaderEffect — the ENTIRE field, not one column, blinks out and then
    // fades back. One empty tick blanks the instrument.
    //
    // MEASURED, on this machine, with music playing (Da Rockwilder): 24 frames
    // captured 120 ms apart over the open span x=600..1100, counting lit
    // pixels. The count swung 781 -> 4411, a 5.6x range, with 8 of the 24
    // frames sitting under a quarter of peak. That is the jitter, in numbers.
    //
    // THE HOLD. An empty tick is now not allowed to blank anything. A frame
    // with data is kept; a frame without data DECAYS the kept one by 0.90 per
    // tick instead of replacing it with nothing. The field therefore falls off
    // smoothly across a handful of ticks rather than snapping to black, and a
    // one-tick dropout is invisible.
    //
    // ⚠ THIS DOES NOT FAKE PLAYBACK. The decay only ever runs DOWN, and the
    // small floor is allowed only for 900 ms after real spectrum data. When
    // data stops, `_held` empties and `live` goes false. The hold cannot keep
    // a dead spectrum alive on screen.
    property var _held: []
    property real _agc: 0.0
    // T-0045: the followed AVERAGE of the raw bands, and the most of the scale the average may take once the gain
    // is on it. 0.40 of full scale draws at about a third of the upper half (see _spCurve and the shader's shape).
    property real _crowd: 0.0
    readonly property real _crowdMax: 0.40
    // The gain for a followed peak and a followed average. Up to 6x for a quiet stream (TRK-4209), under 1 for a
    // loud one, and never so much that the average passes _crowdMax. Near-silence is left alone, as before.
    function _gainFor(peak, crowd) {
        if (peak <= 0.02)
            return 1.0;
        let g = Math.min(6.0, 0.88 / peak);
        if (crowd * g > root._crowdMax)
            g = root._crowdMax / crowd;
        return g;
    }
    property var levels: root._held
    // ── TRK-4209 · IT MUST WORK AT HIS LISTENING VOLUME ────────────────────
    // Owner: "stop pushing my music that high like that ... you will blow my
    // speakers doing it like that". Taken literally and permanently: the
    // sink is never touched again, and the analyser is made to work at the
    // level he actually listens at instead of needing a loud one.
    //
    // MEASURED, and it is the root of both complaints. His sink sits at 10%
    // / -60 dB. Beat.hot is
    //     engineOk ? (haveAudioCandidate && _engineHot)
    //              : (haveAudioCandidate && (energy > 0.035 || pulse > 0.10))
    // and the engine carries its own noise floor, so at -60 dB the signal is
    // UNDER that floor and `hot` reads false while music is plainly playing.
    // `live` was keyed to `hot`, `liveT` follows `live` through a Behavior,
    // and `size.w` (the shader's `live`) is that fade — so EVERY term in the
    // fragment shader that is multiplied by `live` evaluates to zero. The
    // instrument switches itself off at normal listening volume.
    //
    // Proven, not inferred: with the ribbon's colour forced to pure green
    // and the field captured, the only green pixels on the whole 1920 px bar
    // were the 23 px battery icon — the curve was not drawn at all. Raising
    // the sink made the envelope appear. That is the same mechanism behind
    // the standing "flashes on and off really quick, like a jitter" report:
    // near the floor, `hot` chatters across its threshold and takes the
    // entire field with it each time.
    //
    // THE GATE IS DATA, NOT A ROUTE NAME. `Beat.haveAudioCandidate` is only
    // the tap's "there is a sink/MPRIS candidate worth monitoring" bit; item
    // 13 proved a paused player can keep that true with no playback. So the
    // shader is live only while `_held` contains spectrum data. Empty ticks
    // get a short measured-data hold to hide one-frame dropouts, then decay
    // to an empty array if no real spectrum returns.
    property bool live: root._held.length > 0 && !Prefs.reducedMotion   // M-9: a frozen visualizer is noise, so none
    property double _lastSpectrumMs: 0

    Connections {
        target: Beat
        function onSpectrumChanged() {
            const s = Beat.spectrum;
            if (s && s.length > 0) {
                root._lastSpectrumMs = Date.now();
                // ── TRK-4209 · AUTO-GAIN ────────────────────────────────
                // The same -60 dB problem one layer up: even once the field
                // is allowed to draw, a quiet stream's bands are numerically
                // tiny, so the envelope hugs the spine and the curve has no
                // shape. The display is therefore normalised against a
                // tracked peak — fast attack so a hit lands immediately,
                // slow release so the field does not breathe between beats.
                //
                // The gain is CAPPED at 6x on purpose. Uncapped, silence
                // between tracks would be amplified until noise filled the
                // bar; the cap plus the 0.02 floor below means near-silence
                // is left alone and passes through at unity.
                //
                // ── T-0045 · THE WALL (Owner, 2026-12-18 11:38 PM) ───────
                // "that cant be how we ship a system like this": one minute
                // after a low field, every column stood at the bar's ceiling
                // from edge to edge, through the clock and every icon.
                // Two things in the lines below let that happen:
                //   1. The gain only ever went UP. `g <= 1.001` passed the
                //      frame through untouched, so a loud master (bands at or
                //      near 1.0) was drawn at full scale.
                //   2. It followed the LOUDEST band only. On a drop most
                //      bands are near the loudest one, and "the loudest sits
                //      at 0.88" then puts all of them near 0.88.
                // So the gain now also holds the field's AVERAGE under
                // `_crowdMax`. A track with a few bands standing out is not
                // touched (its average is low); a wall of sound is brought
                // down as one field, so the hits still stand above it. The
                // average is followed quickly on the way up (the drop is
                // tamed within about three updates) and slowly on the way
                // down, like the peak, so the field does not pump.
                let mx = 0, sum = 0;
                for (let i = 0; i < s.length; ++i) {
                    if (s[i] > mx) mx = s[i];
                    sum += s[i];
                }
                const mean = sum / s.length;
                root._agc = mx > root._agc ? mx
                                           : (root._agc * 0.992 + mx * 0.008);
                root._crowd = mean > root._crowd ? root._crowd + (mean - root._crowd) * 0.5
                                                 : (root._crowd * 0.985 + mean * 0.015);
                const g = root._gainFor(root._agc, root._crowd);
                if (Math.abs(g - 1.0) <= 0.001) { root._held = s; return; }
                const n = new Array(s.length);
                for (let i = 0; i < s.length; ++i)
                    n[i] = Math.min(1.0, s[i] * g);
                root._held = n;
                return;
            }
            const h = root._held;
            if (!h || h.length === 0)
                return;
            // TRK-4210: this is the jitter. the owner described it as the meter
            // flashing "on and off really quick, like a jitter" the whole time
            // music plays, and it survived every earlier theory - Beat.hot and
            // the old route gate were both measured stable, and the sp-absent /
            // sp-empty / sp-valued handling in Beat.qml is correct. None of
            // those were the fault. THIS was: on an empty tick the old code
            // decayed every band and then, once they all fell under 0.002,
            // assigned `_held = []`. An empty array means levels is empty,
            // which means `live` is false, which means the shader's live
            // uniform is zero, which zeroes every term that depends on it -
            // so the entire field blinked out and then snapped back the
            // instant real data returned. At his listening level (10% sink,
            // -60 dB) empty ticks are common, so it blinked constantly.
            //
            // Two changes. The decay is gentler (0.90), and immediately after
            // real spectrum data the bands rest on a small floor instead of
            // being cleared, so the curve settles to a thin resting line -
            // which is what the neon references he sent do when a track is
            // quiet - rather than disappearing. That floor is tied to recent
            // data, not to the tap's route candidate, because a paused player
            // can keep the route open with no playback.
            const holdingRecentData = Date.now() - root._lastSpectrumMs < 900;
            const floor = holdingRecentData ? 0.012 : 0.0;
            const d = new Array(h.length);
            let any = false;
            for (let i = 0; i < h.length; ++i) {
                const v = Math.max(h[i] * 0.90, floor);
                d[i] = v;
                if (v > 0.002) any = true;
            }
            root._held = any ? d : [];
        }
    }

    // Kept for the Bar.qml call site; the mirrored envelope fills the item
    // and this now only steers the spine's resting position.
    property int peakH: Math.round(root.height * 0.76)
    readonly property var _win: Window.window
    readonly property real _screenW: _win && _win.screen ? _win.screen.width : Screen.width
    readonly property real _screenH: _win && _win.screen ? _win.screen.height : Screen.height
    readonly property real _screenScaleX: root._screenW > 0 ? root._screenW / 1920 : 1
    readonly property real _screenScaleY: root._screenH > 0 ? root._screenH / 1200 : 1
    readonly property real _screenScale: Math.max(0.80, Math.min(1.35,
        Math.min(root._screenScaleX, root._screenScaleY)))
    readonly property int _edgePad: Math.max(10, Math.round(12 * root._screenScale))
    readonly property int _wordGap: Math.max(8, Math.round(10 * root._screenScale))
    readonly property real centreFrac: Math.max(0.63, Math.min(0.68,
        0.655 + (1.0 - root._screenScaleY) * 0.025))
    // ── TRK-4209 · COLUMN PITCH, SOLVED OFF THE OWNER'S REFERENCE ──────
    // Was `max(4, 5 * scale)` — ~384 columns across 1920, which is a HAIRLINE
    // field. That was the right density for TRK-4208's neon curve, where the
    // meter was damped to 0.18 and only had to read as fine texture inside a
    // glowing line. The 2026-09-16 reference is a SEGMENTED LED EQUALIZER —
    // chunky stacked blocks — and hairlines cannot make a block.
    //
    // Measured off that reference image rather than eyeballed: its block ink
    // is 9.5 x 3.0 px (aspect 3.17:1), horizontal pitch 10.5 px, vertical
    // cell pitch 4.0 px — a PITCH ASPECT of 2.62:1. Our vertical cell pitch
    // is `Theme.spectrumCellPx` = 6, so the matching horizontal pitch is
    // 6 x 2.62 = 15.7, taken as 16. That puts a block at ~14.7 x 4.8 px of
    // ink, aspect 3.06:1, against the reference's 3.17:1.
    //
    // THE COLUMN COUNT DELIBERATELY DOES NOT MATCH THE REFERENCE and cannot:
    // that image is 229x96 (2.4:1) with 22 columns, this bar is 1920x84
    // (23:1). Holding both the block proportion and the column count is
    // geometrically impossible on a strip nine times wider. The BLOCK is
    // what carries the look he pointed at, so the block aspect is what is
    // preserved and the count (~120 at 1920) follows from our own width.
    // ── TRK-4212 · BACK TO HAIRLINES, FOR THE SOUNDWAVE ────────────────
    // TRK-4209 took this to 16 px to build chunky LED blocks off the
    // 2026-09-16 LED reference. Later the same night the owner sent a
    // SOUNDWAVE instead — dense thin mirrored strokes, the shape a waveform
    // editor draws — and ruled: "like this actualt not those blocks oe
    // whatwever". Blocks are out.
    //
    // Measured off the new reference: it is 421 px wide carrying ~150
    // strokes, a pitch of ~2.8 px, each stroke roughly half ink and half
    // gap. Holding that STROKE DENSITY at our width would want a pitch near
    // 3, but our strip is 1920 px and 640 columns is far more than the
    // engine's band count can feed, so the pitch is set at 5 (~384 columns)
    // — the same hairline field this file carried before the block
    // experiment, and the densest that still resolves one stroke per column.
    readonly property real _columnPitch: Math.max(4, 5 * Prefs.barVizSize * root._screenScaleX)   // Visualizer size widens the strokes

    // Fade the whole instrument in/out with the flip rather than popping.
    property real liveT: root.live ? 1 : 0
    Behavior on liveT {
        NumberAnimation {
            duration: Theme.durBase
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveMove
        }
    }

    // The spine sits below centre: the envelope's upper half gets the extra
    // pixels so a full-transient spike reaches for the horizon, and the
    // lower half lands at the seam earlier — the reflection is the shorter
    // of the two, as reflections are.
    //
    // ⚠ 0.54 -> 0.655, AND HE PICKED IT FROM PICTURES ─────── TRK-3828 ──
    // Owner, 2026-09-07: "slightly move the whole mirrior feature down a
    // about a quarter more ways and let me see what that looks like i think
    // that will look better". "A quarter more" is not a number and he said
    // so himself — the useful reading is a quarter of the room that is left
    // below the axis, 0.54 + 0.25 * (1 - 0.54) = 0.655, and four positions
    // were built and photographed on his own bar rather than argued about:
    // `docs/proof/bar-mirror-0907/06-axis-four-positions.png`.
    //
    // ⚠ THIS IS NOT ONLY THE REFLECTION'S AXIS, which is why it was
    // captured rather than reasoned. It is the shader's mirror line
    // (`cfg.y`), the ground gradient's middle stop, AND the y the notes and
    // the lyric phrases launch from. Moving it down moves the words down
    // with it — checked at all four positions, and 0.70 is where a phrase's
    // own reflection starts running off the bottom edge of an 84 px bar.
    // 0.655 has room; it is also the last position where the returned half
    // of the field still reads as a field rather than as a strip.
    // ── the clock · one FrameAnimation, alive only while the graph is ───
    property real time: 0
    property real _downAt: -100
    // ── AN EVEN CADENCE, NOT THE PANEL (aw-swirl-lag 2026-12-01) ──
    // This was a FrameAnimation adding frameTime on EVERY frame, so with music up the whole bar window
    // redrew at the panel's rate: 165 times a second on the Alienware, for a picture whose data changes
    // ~47 times a second (Beat.spectrum) and whose slowest motion is a ~1 Hz wobble. The clock is now a
    // 13 ms Timer on the animation clock: every 3rd frame at 165 Hz (55/s), every 2nd at 144 and 120,
    // every frame at 60, always even. `time` advances by REAL elapsed time, so every motion keeps its
    // speed. The beat inputs and the spectrum texture are taken ON the tick (`kickS`... and `_texDirty`),
    // so nothing else in this item asks the window for a frame between ticks; the lyric phrases and
    // notes are evaluated from the same clock (see the note delegate), not from per-frame animations.
    property double _tickAt: 0
    property real kickS: 0
    property real pulseS: 0
    property real energyS: 0
    property bool _texDirty: false
    Timer {
        id: clock
        interval: root._flipping ? Math.max(26, Theme.qualityCfg.viz_ms) : Theme.qualityCfg.viz_ms   // 26 / 13 on the full tier
        repeat: true
        running: root.liveT > 0.004
        onRunningChanged: if (running) root._tickAt = Date.now()
        onTriggered: {
            root._flipping = false;
            root._tick();
        }
    }
    // ── ONE FRAME PER FLIP (Q-002, 2026-12-12) ──
    // While the two feeds take turns every flip is drawn at once (~92 a second), and the 13 ms clock beside them
    // asked for ~55 more frames that only moved the wobble: together the bar window presented at the panel's 165.
    // Now a flip IS a tick, so the motion rides on frames that are drawn anyway, and the timer only fills in when
    // no flip came for 26 ms. Every flip is still shown. ⚠ Do not cap this to one feed's rate: ~47 and ~45 a second
    // sampled on one clock shows only the one, then only the other, about twice a second.
    property bool _flipping: false
    function _tick() {
        const now = Date.now();
        root.time += Math.min(0.1, Math.max(0, (now - root._tickAt) / 1000));
        root._tickAt = now;
        if (root.kickS !== Beat.kick) root.kickS = Beat.kick;
        if (root.pulseS !== Beat.pulse) root.pulseS = Beat.pulse;
        if (root.energyS !== Beat.energy) root.energyS = Beat.energy;
        if (root._texDirty) { root._texDirty = false; root._upload(); }
    }
    Connections {
        target: Beat
        function onDownbeatChanged() {
            if (Beat.downbeat)
                root._downAt = root.time;
        }
    }

    // ── the spectrum upload · the CPU's whole per-frame job ─────────────
    // levels + peaks → 2 × 384 bytes, three to a float, in sixteen mat4 uniforms (`sp0`..`spF` on the effect below).
    // Q-002, 2026-12-12: until then a 384×2 Canvas was painted with 768 one-pixel fillRects per update and read as a
    // texture (0.9 ms of CPU each, measured; this is 0.2). The bytes are the same ones those pixels held, and the
    // shader's specRow() blends between columns with the weights the sampler used, so the picture is the same.
    // ⚠ If a texture ever comes back here: a live ShaderEffectSource makes Qt present every update twice, a Canvas
    // hands its own texture over UNFILTERED, and `putImageData` paints nothing in this Canvas.

    // ── THE PEAK HOLD · one extra row, and it is the CPU's only new job ──
    //                                                          TRK-3778
    // Reference 18's signature is the bright cap floating above each bar and
    // falling back — a peak-hold marker, which every hardware meter has and
    // no fragment shader can have on its own, because a peak is STATE and a
    // fragment shader is pure. It cannot be faked from the level: a marker
    // derived from the current frame is just a taller drawing of the column.
    //
    // So the state lives here, in the one array the CPU already touches, and
    // travels in a SECOND ROW of the same texture. Cost: one extra fillRect
    // per band per paint, on a canvas that is already being painted — no
    // second upload, no second sampler, no timer.
    //
    // DECAY: multiplicative per level update, plus a small linear term so a
    // marker actually reaches zero rather than asymptoting at a visible
    // height. The engine sends ~47 updates/s, so 0.965^n puts a full-scale
    // marker back on the floor in about 0.9 s — slow enough to read as a
    // held peak, fast enough that it is never stale by the next chorus.
    property var _peaks: []
    readonly property real _pkDecay: 0.965
    readonly property real _pkFloor: 0.004

    // ══ THE ATTACK RAMP ════════════════════════════════════ TRK-4126 ══
    //
    // Owner, 2026-09-14: "the music visulizer seems like its different like
    // its jitters quickly or something i dont know but something changed".
    //
    // ── what actually changed, and it was not this file ──────────────────
    // Nothing here. `nyxus-beat-engine` applies a release ramp
    // (SP_RELEASE 0.62, lowered from 0.72 on the owner's own "less damping"
    // ruling) and NO ATTACK RAMP AT ALL — a rising column is written
    // straight in, `np.where(v > sp, v, ...)`. Instant attack was correct
    // while SP_DRIFT carried movement across the field and smoothed the eye's
    // impression for free. TRK-3715 then set SP_DRIFT to 0.0, correctly, so
    // that columns would "hit at different times with the sounds" — and that
    // removed the only thing damping a single-frame spike. What is left is
    // 64 independent columns, each free to jump full-scale and back inside
    // two frames. That is the jitter, and it arrived as a side effect of a
    // change that was right about the thing it was aimed at.
    //
    // ⚠ THE FIX IS NOT MORE RELEASE AND IT IS NOT COUPLING. Raising
    // SP_RELEASE damps the FALL, which is the part he likes ("liquid"), and
    // re-enabling drift re-breaks "hit at different times" — the exact
    // complaint TRK-3715 exists to answer. The missing term is the RISE, and
    // a rise ramp is per-column, so it costs nothing in independence: a kick
    // on the left and a hi-hat on the right still fire at their own instants.
    //
    // 0.55 reaches 55% of a new peak on the first update and ~93% by the
    // third. At the engine's 46.9 updates/s that is a 43 ms rise — inside
    // the ~60 ms the eye integrates as "instant", so a hit still reads as a
    // hit, while a lone spike that is gone next frame never gets to full
    // height and stops strobing.
    //
    // It lives HERE and not in the engine on purpose: this is a DISPLAY
    // property. `levels` stays raw for the note-picker below, which wants
    // the transient it is choosing a glyph from.
    readonly property real _spAttack: 0.55

    // ── TRK-4209 · THE RELEASE. "it flash to quick when its going to the
    //    beat" ────────────────────────────────────────────────────────────
    // The line below used to read `: v` — a FALL was passed straight
    // through, unsmoothed, on the reasoning that "the engine's release is
    // the fall". That reasoning held while the surface was TRK-4208's neon
    // curve, where a continuous line falling instantly still draws a
    // continuous line. It does not hold for a SEGMENTED meter: when the
    // level drops straight to the floor, every lit cell in the column
    // extinguishes on the same frame, so a beat reads as the field blinking
    // rather than as blocks falling. That is the owner's report on
    // 2026-09-16, looking at the new LED field: "it flash to quick when its
    // going to the beat if that makes sense".
    //
    // Every hardware meter he sent a picture of solves this the same way,
    // and it is the oldest convention in the instrument: FAST ATTACK, SLOW
    // RELEASE. The attack stays at 0.55 (~43 ms, already inside the eye's
    // integration window, so a hit still lands as a hit). The release is a
    // lerp at 0.14, which at the engine's 46.9 updates/s takes a full column
    // down to a tenth in ~330 ms — slow enough to SEE the blocks descend,
    // fast enough that the field still tracks the song rather than smearing.
    //
    // TRK-4211: 0.14 -> 0.075. Measured on the live bar after 4209 shipped:
    // the meter's own reflection band spiked to 54% lit and was back to 3.6%
    // - the static baseline - within one 150 ms sample, then sat dead for
    // EIGHT consecutive samples (~1.2 s) before the next hit. That is the
    // owner's 2026-09-16 report exactly: "i want the visulizer the stay up
    // more well it goes to the beat ... instead going like on off or whatever
    // really quick like it does now". 0.075 takes a column to a tenth in
    // ~630 ms, so the blocks visibly DESCEND between hits instead of
    // vanishing between two frames.
    readonly property real _spRelease: 0.075

    // ── TRK-4211 · THE METER IS LOGARITHMIC NOW ────────────────────────
    // The release above shapes the FALL, but it cannot fix a column that
    // had no height to begin with, and measurement said that was the other
    // half of "on off really quick": between beats the field sat at 3.6%
    // lit, which is the bar's static furniture and nothing else. The
    // columns were not falling too fast so much as arriving at zero.
    //
    // The cause is that `levels` is LINEAR AMPLITUDE and the display drew
    // it raw. Hearing is not linear - it is roughly logarithmic - so the
    // quiet-but-present body of a track, which is most of what is playing
    // most of the time, lands in the bottom few percent of a linear scale
    // and cannot fill even one LED cell. Only the transient clears the
    // first cell, which is precisely why the field read as a strobe: the
    // ONLY thing tall enough to see was the hit.
    //
    // ⚠ THIS IS WHY EVERY REFERENCE HE SENT LOOKS ALIVE. Hardware meters
    // are dB-scaled without exception; that is what makes their blocks sit
    // up and move rather than blink. 0.62 is a perceptual compression, not
    // a gain: it lifts 0.10 to 0.24 and 0.30 to 0.47 while leaving the loud
    // end almost untouched (0.88 -> 0.92), so "them peaking out" survives
    // intact and nothing clips.
    //
    // It does NOT reintroduce stubs. TRK-4210's resting floor is 0.012,
    // which curves to 0.06 - still under a cell - so a silent column keeps
    // collapsing into the spine exactly as the file header requires. And it
    // is applied HERE, to the display copy only: `levels` stays raw for the
    // note-picker, same rule as _spAttack and _spRelease.
    readonly property real _spCurve: 0.62
    // ── T-0045 · THE CEILING ───────────────────────────────────────────
    // The gain above stops the WALL. This stops a single column from being
    // drawn flat against the top of the bar: above `_spKnee` a column is
    // eased towards `_spCeil` and can never pass it. In the shader's own
    // terms (shape, then the size gain at the shipped 1.8) a column at the
    // ceiling stands at about two thirds of the upper half, and the kick
    // surge takes it to about nine tenths, so the loudest hit still has air
    // above it. It is a knee, not a clip: louder is still taller, so the tops
    // keep their shape. Display copy only, like _spAttack and _spCurve.
    readonly property real _spKnee: 0.60
    readonly property real _spCeil: 0.735
    function _ceil(v) {
        if (v <= root._spKnee)
            return v;
        const room = root._spCeil - root._spKnee;
        return root._spKnee + room * (1 - Math.exp(-(v - root._spKnee) / room));
    }
    property var _disp: []

    // With music up, `levels` alternates between the engine's 384 columns and the fallback's 12, ~80 times a second.
    // A changed width is uploaded at once, the same width on the clock's tick.
    property bool _wide: false
    property int _specN: 1           // columns in the upload the shader holds
    property int _srcN: 1            // columns in the feed that upload was made from (12 or 384)

    // ── T-0045 · THE DUCK: THE FIELD STEPS DOWN UNDER A CONTROL ────────
    // Owner's second screenshot: the columns stood through "11:38 PM", the
    // date and every icon. `keepOut` (the bar's own zone list, see § THE
    // KEEP-OUT below) used to steer the lyric words only; the columns never
    // read it. Now a column under a control is held under a LOW ceiling
    // (`_duckCeil`, eased in from `_duckKnee`), and the limit is let go over
    // `_duckRamp` px OUTSIDE the control, so there is no step in the field.
    // It is a ceiling, not a dimmer: a low field (his first screenshot, the
    // one he was content with) passes under a control exactly as it was, and
    // only a column that would have stood up through a control is brought
    // down. In the shader's terms the ceiling draws at about 9 px at rest and
    // 13 px on the hardest kick, against 36 and 47 in the open: behind the
    // lower third of a tile, under the clock's digits.
    // The controls are not dimmed and nothing moves: only the instrument
    // gives way (the rule at § THE KEEP-OUT).
    //
    // It is applied HERE, to the bytes that are uploaded, because the column
    // an x belongs to is only known here (the shader reads column = x * N).
    // `levels`, `_disp` and `_peaks` stay whole for the note picker.
    // While a duck is on, the upload is always 384 columns wide: the 12-wide
    // feed is spread with the weights the shader would have used, so a 100 px
    // clock can be stepped round (one of its columns is 160 px).
    readonly property real _duckKnee: 0.38
    readonly property real _duckCeil: 0.47
    readonly property int _duckRamp: Math.round(36 * root._screenScale)
    property var _duck: []           // per uploaded column: 0 under a control .. 1 in the open; [] = nothing to keep clear of
    property string _duckKey: ""     // what `_duck` was built from
    // cuts: [[x0, x1], ...] in this item's x. One value for each of n columns across `width`.
    function _duckMask(cuts, width, n, ramp) {
        const m = new Array(n);
        for (let j = 0; j < n; j++) {
            const x = (j + 0.5) / n * width;
            let near = 1e9;          // px to the nearest control, 0 inside one
            for (let i = 0; i < cuts.length; i++) {
                const d = x < cuts[i][0] ? cuts[i][0] - x
                                         : (x > cuts[i][1] ? x - cuts[i][1] : 0);
                if (d < near) near = d;
            }
            const t = ramp > 0 ? Math.min(1, near / ramp) : (near > 0 ? 1 : 0);
            m[j] = t * t * (3 - 2 * t);
        }
        return m;
    }
    // A level under a control's ceiling (t = 0), free (t = 1), or between.
    function _ducked(v, t) {
        if (t >= 1 || v <= root._duckKnee)
            return v;
        const room = root._duckCeil - root._duckKnee;
        const low = root._duckKnee + room * (1 - Math.exp(-(v - root._duckKnee) / room));
        return low + (v - low) * t;
    }
    // Rebuilt only when the zones, the width or this item's place change (asked on each upload, so a zone that
    // settles late or moves mid-song is picked up on the next one). The spans are scene x; the plate turns about
    // its middle row, so that row's scene x is exact at any angle of the flip.
    function _duckSync() {
        const ox = root.mapToItem(null, 0, root.height / 2).x;
        const ks = root.keepOut || [];
        let key = root.width + "|" + ox + "|" + root._duckRamp;
        for (let i = 0; i < ks.length; i++)
            key += "|" + (ks[i] ? ks[i][0] + "," + ks[i][1] : "");
        if (key === root._duckKey)
            return;
        root._duckKey = key;
        const cuts = [];
        for (let i = 0; i < ks.length; i++) {
            const k = ks[i];
            if (k && k.length >= 2 && k[1] > k[0])
                cuts.push([k[0] - ox, k[1] - ox]);
        }
        root._duck = cuts.length > 0 && root.width > 0
                   ? root._duckMask(cuts, root.width, 384, root._duckRamp) : [];
    }
    function _upload() {
        const n = Math.min(384, root.levels.length);
        root._duckSync();
        const dk = root._duck;
        const up = dk.length > 0 && n > 0 ? 384 : n;
        // `_ducked`, written out in the loop below: 768 calls an upload cost 0.16 ms more than the sums do (measured)
        const kn = root._duckKnee, room = root._duckCeil - kn;
        for (let row = 0; row < 2; row++) {
            const a = row === 0 ? root._disp : root._peaks;
            for (let i = 0, m = row * 8; i < Math.max(1, up); m++) {
                const f = [];
                for (let k = 0; k < 16; k++) {
                    let v = 0;
                    for (let e = i + 3; i < e; i++) {
                        let c = 0;
                        if (i < up) {
                            if (up === n) {
                                c = a[i];
                            } else {     // a narrow feed under a duck: spread it, as the shader's specRow would
                                const q = (i + 0.5) / up * n - 0.5;
                                const q0 = Math.floor(q);
                                const lo = a[Math.max(0, Math.min(n - 1, q0))];
                                const hi = a[Math.max(0, Math.min(n - 1, q0 + 1))];
                                c = lo + (hi - lo) * (q - q0);
                            }
                            if (c > kn && dk.length > 0 && dk[i] < 1) {
                                const low = kn + room * (1 - Math.exp(-(c - kn) / room));
                                c = low + (c - low) * dk[i];
                            }
                        }
                        v = v * 256 + Math.round(Math.min(1, Math.max(0, c)) * 255);
                    }
                    f.push(v);
                }
                fx[root._spNames[m]] = Qt.matrix4x4(f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7],
                                                    f[8], f[9], f[10], f[11], f[12], f[13], f[14], f[15]);
            }
        }
        root._specN = Math.max(1, up);
        root._srcN = Math.max(1, n);
    }
    readonly property var _spNames: ["sp0", "sp1", "sp2", "sp3", "sp4", "sp5", "sp6", "sp7",
                                     "sp8", "sp9", "spA", "spB", "spC", "spD", "spE", "spF"]
    // Every SECOND wire frame (23.4 Hz level updates). The wire is already
    // half the analysis rate for the same reason (TRK-3697's measured
    // 41→22 pp); the eye's sense of rate comes from the shader's own 60 fps
    // wobble and kick, which never miss a frame — the LEVELS moving at
    // 23 Hz under them is the same compromise every desktop visualiser
    // ships, and it halves the raster again.
    property int _paintGate: 0
    onLevelsChanged: {
        // The peaks decay on EVERY update even though the canvas repaints on
        // every second one: the decay is the state, the paint is the display,
        // and halving the display rate must not halve the fall time.
        const n = root.levels.length;
        let pk = root._peaks;
        if (pk.length !== n) {
            pk = new Array(n);
            for (let i = 0; i < n; i++)
                pk[i] = 0;
        }
        // The rise ramp. One pass, in the loop that was already walking
        // every column, so the damping is free. A FALL is passed straight
        // through — the engine's release is the fall and it is the part the
        // owner asked to keep liquid.
        let ds = root._disp;
        if (ds.length !== n) {
            ds = new Array(n);
            for (let i = 0; i < n; i++)
                ds[i] = 0;
        }
        const a = root._spAttack;
        const rl = root._spRelease;
        const cv = root._spCurve;
        for (let i = 0; i < n; i++) {
            const v = root._ceil(Math.pow(root.levels[i], cv));
            ds[i] = v > ds[i] ? ds[i] + (v - ds[i]) * a
                              : ds[i] + (v - ds[i]) * rl;
            const d = pk[i] * root._pkDecay - root._pkFloor;
            pk[i] = v > d ? v : (d > 0 ? d : 0);
        }
        root._disp = ds;
        root._peaks = pk;
        const wide = n >= 64, w = Math.max(1, n);
        const turned = wide !== root._wide || w !== root._srcN;
        root._wide = wide;
        if (turned) {
            root._upload();
            if (clock.running) { root._flipping = true; root._tick(); clock.restart(); }
        }
        // uploaded on the clock's next tick (every other spectrum, as before)
        if (n === 0 || (root._paintGate++ & 1) === 0) {
            if (clock.running) root._texDirty = true;
            else root._upload();
        }
    }

    // Tokens cross to the GPU as vec4s, the same shape GlassEdge uses.
    function _v4(c) {
        const q = Qt.color(c);
        return Qt.vector4d(q.r, q.g, q.b, q.a);
    }


    // ══ THE GROUND · IT IS THE BAR'S OWN MATERIAL ══════════ TRK-3814 ══
    // ⚠ THIS IS THE THIRD POSITION ON ONE AXIS AND ALL THREE ARE HIS. The
    // axis is narrow enough that it has been misread twice, so the arc is
    // written out rather than summarised:
    //
    //   1. The analyser sat at zChrome over everything: "theres a music
    //      graph that shows up and take over the bottom bar".
    //   2. It was dropped to zPaint so the living paint composited through:
    //      "the swirls are still behind the graph ... WITH OUT THE SWIRLS
    //      BEHOND IT". He meant they were SHOWING and he did not want them.
    //   3. TRK-3778 answered (2) with a FULLY OPAQUE `void_` slab. That does
    //      remove the swirls — and removes the bar with them:
    //      "the back gtround is just pure black behind it instead of the
    //       backgrounf".
    //
    // Read together those three are one consistent request that no single
    // one of them states: NOT the living paint, NOT dead black, THE BAR.
    // Its glass, its ladder, its backdrop — the thing the resting bar is
    // made of, minus the animation running on it.
    //
    // ══ SO THE GROUND IS THE SHELF, AND IT IS THE SAME TOKENS ═══════════
    // Bar.qml § the Shelf draws `shelfTop → shelfMid → shelfDeep` at 0.15 /
    // 0.20 / 0.34 — Theme's one MATERIAL FORMULA, the same ladder every
    // glass surface in this build is cut from. This is that gradient, at
    // those stops, from those tokens. Not a colour picked to look like the
    // bar: the bar's own three tokens, so when the formula moves this moves
    // with it and cannot drift into a fourth material (`13pu`'s whole
    // subject).
    //
    // ⚠ AND IT IS TRANSLUCENT AGAIN ON PURPOSE. Opacity was never what
    // satisfied ruling (2) — standing the SWIRL down is (Bar.qml § TRK-3814),
    // and that is a separate item with a separate switch. Keeping the slab
    // as well would be belt-and-braces that costs the exact thing he just
    // asked for back. The face now shows what the resting bar shows: the
    // wallpaper, through this build's glass, with no paint moving on it.
    //
    // ⚠ WHAT THIS GIVES UP, STATED PLAINLY. An opaque face could be proven
    // clean by counting swirl-hued pixels on it (the TRK-3778 gate). A
    // translucent one cannot: it is CORRECT for the wallpaper to read
    // through it. The property that replaces it is upstream and stronger —
    // the Swirl item is not rendering at all past 90°, which is a `visible`
    // binding rather than a pixel census, and a thing that is not drawn
    // cannot leak. Any future gate here must assert THAT, not a hue count.
    // ══ ⚠ HOW BRIGHT, AND A RETRACTION ══════════════════════════════════
    // AN EARLIER CUT OF THIS COMMENT CARRIED THREE MEASURED-SOUNDING
    // NUMBERS AND ALL THREE WERE JUNK. It reported that swapping the opaque
    // slab for the Shelf's own tokens moved the face's mean row floor from
    // 16.4 to 16.5 out of 255, and concluded from that the Shelf "is not
    // what makes the bar look like the bar — most of that light is the
    // SWIRL". Every one of those captures was taken while the shell was
    // SILENTLY REJECTING the reload: a duplicate `visible` in Bar.qml made
    // the whole configuration unloadable, `qs ipc call nyxus reload`
    // answered "reloading" and then failed, and the running shell kept the
    // previous config in memory. So three "before/after" runs all
    // photographed the SAME unchanged face, and the differences between
    // them were noise being read as signal.
    //
    // The retraction is left in rather than the numbers quietly replaced,
    // because the shape of the mistake is the useful part: A DEPLOY THAT
    // REPORTS SUCCESS IS NOT A DEPLOY THAT TOOK. `~/.cache/nyxus/shell.log`
    // is the authority ("Configuration Loaded" vs "Failed to load
    // configuration") and it is one ssh away. It is the same class as the
    // .qsb trap recorded in the shader's header, twice in one session.
    //
    // ══ WHAT IT ACTUALLY MEASURES, ON A CONFIG THAT LOADED ══════════════
    // Mean 10th-percentile row luminance, columns 600–900 of his live bar,
    // y 4..80 (docs/proof/musicgraph-fix-0906/cmp-ground.py):
    //
    //   resting bar, the thing being matched .................. 35.1
    //   this ground, translucent Shelf + lift ................. 36.6
    //   this ground, FLATTENED opaque (what ships) ............ 35.6
    //   the opaque void_ slab he rejected ..................... 16.4
    //
    // So the material ladder DOES get there — it lands within half a unit
    // of the resting bar — and the earlier claim that it could not was an
    // artefact of the failed reload.
    //
    // ⚠ AND THE TRANSLUCENT ONE HAD TO GO, WHICH IS THE REAL CONSTRAINT.
    // At 36.6 it matched the bar exactly and let the BarSeam swirl read
    // straight through it — visibly, in the capture — which is the one
    // thing he has ruled on twice. Opacity is what keeps the paint out; the
    // LADDER is what stops the result being a hole. The two previous rounds
    // each picked one and lost the other. `_t()` below composes the lifted
    // material and then flattens it onto `void_`, so this ground is fully
    // opaque AND measures 35.6 against the bar's 35.1.
    //
    // `lift` is the one number between the Shelf as-is and the bar's own
    // brightness. It lifts toward `glacier[1]`, a palette rung, so nothing
    // off the ramp is invented (rule 8; periwinkle stays out, TRK-1750).
    property real lift: 1.0
    Rectangle {
        id: ground
        anchors.fill: parent
        // The lift is strongest at the SEAM and dies at the top edge,
        // because that is the resting bar's own shape — its floor runs
        // 9 → 57 → 117 → 34 from top to bottom. A flat lift would brighten
        // the top of the face, where the resting bar has almost nothing, and
        // that reads as fog rather than as glass.
        readonly property color _up: Theme.paintLayers.glacier[1]
        // ⚠ FLATTENED ONTO `void_` AND RETURNED FULLY OPAQUE, and that is
        // the whole synthesis. A TRANSLUCENT ground was deployed first and
        // measured on his live bar at a mean row floor of 36.6 against the
        // resting bar's 35.1 — it matched the material exactly, and it let
        // the BarSeam swirl read straight through it, which is the one
        // thing he has ruled on twice ("WITH OUT THE SWIRLS BEHOND IT").
        // Opacity is what keeps the paint out; the LADDER is what stops the
        // result being a black hole. Doing both means composing the bar's
        // own lifted material and then flattening it, rather than choosing
        // between them — which is what the previous two rounds each did.
        // ⚠ THIS RETURNED alpha 1.0 — AN OPAQUE FLOOR. Owner 2026-09-07:
        // "what if we made the background of the bar see through or pure
        // glass so its the background then with the music visulizer".
        //
        // The bar was never see-through. `barFloor` is false and the glass
        // above is translucent, but THIS gradient flattened its tint onto
        // Theme.keepVoid_ and returned a solid colour, so it painted over the sky
        // the bar had gone to the trouble of drawing behind it (SkyBehind).
        // That is why the ground measured #0c2336 while the wallpaper 40px
        // higher measured pure #000000, and why dropping the glass and the
        // swirl barely moved it — they were underneath this.
        //
        // Now it keeps the tint but hands back an ALPHA, so the sky reads
        // through and the bar is the edge, the light and the spectrum. The
        // ceiling is deliberately well under 1: `amt` reaches 0.72 at the
        // centre, and the point is that it is glass there too.
        function _t(base, amt) {
            const c = Qt.tint(base, Qt.rgba(ground._up.r, ground._up.g,
                                            ground._up.b, amt * root.lift));
            if (Theme.mxBleed)      // black from the glass: the ground is Onyx, never teal
                return Qt.rgba(0.0196, 0.0157, 0.0275, Math.min(0.13, 0.04 + amt * 0.10));
            return Qt.rgba(c.r, c.g, c.b, Math.min(0.13, 0.04 + amt * 0.10));
        }
        gradient: Gradient {
            GradientStop { position: 0.00; color: ground._t(Theme.shelfTop, 0.18) }
            GradientStop { position: 0.42; color: ground._t(Theme.shelfMid, 0.42) }
            GradientStop { position: root.centreFrac; color: ground._t(Theme.shelfDeep, 0.72) }
            GradientStop { position: 1.00; color: ground._t(Theme.shelfDeep, 0.26) }
        }
    }

    // ── the border pulse · "a border pulse on the real beat" ────────────
    // The top edge of the panel, and it is the ONLY edge that gets one: the
    // bar's bottom is the screen edge and its sides are the screen sides, so
    // a full border would be three lines nobody can see and one they can.
    // Driven by `Beat.kick`, which is the PLL's STRUCK beat — the predicted
    // one, not an amplitude threshold — so it lands on the beat the tracker
    // believes in rather than on whatever was loudest 40 ms ago. Colour is
    // ⚠ TWO STACKED RECTANGLES, NOT ONE COLOUR LERPED BY THE KICK. Lerping
    // glacier[0] (H 191) toward magma[5] (H 16) is a 175° cross-wheel mix —
    // the literal mud case in DESIGN_DEPTH_2026-09-06 § 8 — and "it only
    // passes through the middle for 120 ms" is an excuse, not an exemption.
    // Cross-FADING two legal colours composites them instead of averaging
    // them: the intermediate frames are glacier with magma laid over it,
    // which is what a hot edge actually looks like, and no frame contains a
    // derived hue at all.
    Item {
        id: rim
        // ⚠ OFF, owner 2026-09-07: "theres still a line on the top edge i see
        // it pulsating to the mussiv". He asked for the top of the bar to fade
        // into the desktop, and this is a 2px line drawn along exactly that
        // edge — a black scrim underneath cannot hide something painted above
        // it in the same layer, so it is switched off at the source instead of
        // covered.
        //
        // NOT DELETED. The border pulse is a real feature and its reasoning is
        // documented above (two stacked rectangles rather than a cross-wheel
        // lerp, driven by the PLL's struck beat). `visible: true` brings it
        // straight back if he ever wants the edge to answer the beat again.
        visible: false
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 2
        Rectangle {
            anchors.fill: parent
            color: Theme.spectrumRamp[9]        // glacier[0], the resting edge
            opacity: root.liveT * 0.05
        }
        Rectangle {
            anchors.fill: parent
            color: Theme.spectrumTip            // magma[5], the struck beat
            opacity: root.liveT * 0.16 * Math.min(1, root.kickS)
        }
    }

    // ══ THE RECORD · BUILT, APPROVED, REJECTED, DELETED ═ REJECTION 4 ═══
    //                                      TRK-3741, deleted TRK-3810
    // There is no record here any more, and there is not going to be one.
    // What stood here was a vinyl disc at the LEFT of the face, drawn behind
    // the field, turning one revolution per bar off the tracked tempo. The
    // full arc, in one day, because the arc IS the lesson:
    //
    //   built  — off his own reference image, a record with notes streaming
    //            off it, tempo-locked so it was honest rather than decorative
    //   liked  — "well the record is in the bar i never had that before"
    //   cut    — "also the music visulizer there like lines riuning through
    //            the bootom/middle of it and the record get rid of"
    //   moved  — a minute later: "or with the record on the right side we
    //            could make it some it could be like a dj scrather or
    //            whatever just for fun". A right-hand scratcher was designed
    //            and started against this.
    //   gone   — "and get rid of the record sorry". Last word, and it wins.
    //            The scratcher was withdrawn before it shipped; nothing of it
    //            reached his machine.
    //
    // ⚠ THE LESSON, WHICH IS NOT "HE CHANGED HIS MIND". Every one of those
    // verdicts was consistent with the one before it. He approved the record
    // FROM A DESCRIPTION AND A STILL, and rejected it the moment he watched
    // it MOVE at 84 px. That is the trap this file keeps getting caught in:
    // an ornament that is charming in a screenshot and wrong in motion at
    // this size, because at 84 px a rotating disc is a small grey circle
    // that wobbles, and the eye reads it as something faintly wrong with the
    // bar rather than as a record. Rounds 1 and 2 died the same way. The
    // rule that comes out of it, and it is worth more than the code that was
    // deleted: ON THIS SURFACE, NOTHING IS APPROVED UNTIL HE HAS SEEN IT
    // MOVING ON HIS OWN SCREEN. A still capture is not evidence here.
    //
    // ⚠ AND THE NOTES NEVER CAME OFF IT. The old header claimed the notes
    // "stream off" the disc — the reference image does, but the code never
    // did: every note has always launched from a band's own x anywhere in
    // the field. So deleting the record costs the notes nothing and they
    // needed no new emitter. The prose was describing the reference rather
    // than the build, which is the ordinary way a comment becomes false.

    // ── the field ───────────────────────────────────────────────────────
    ShaderEffect {
        id: fx
        anchors.fill: parent
        visible: root.liveT > 0.004
        fragmentShader: Qt.resolvedUrl(Theme.mxBleed ? "shaders/spectrum_view.bleed.frag.qsb" : "shaders/spectrum_view.frag.qsb")

        // the spectrum itself: `_upload` writes these (three bytes to a float; 0-7 = levels, 8-F = peaks)
        property real specN: root._specN
        property matrix4x4 sp0
        property matrix4x4 sp1
        property matrix4x4 sp2
        property matrix4x4 sp3
        property matrix4x4 sp4
        property matrix4x4 sp5
        property matrix4x4 sp6
        property matrix4x4 sp7
        property matrix4x4 sp8
        property matrix4x4 sp9
        property matrix4x4 spA
        property matrix4x4 spB
        property matrix4x4 spC
        property matrix4x4 spD
        property matrix4x4 spE
        property matrix4x4 spF

        property vector4d size: Qt.vector4d(fx.width, fx.height,
                                            root.time, root.liveT)
        property vector4d music: Qt.vector4d(root.kickS, root.pulseS,
                                             root.time - root._downAt,
                                             root.energyS)
        // 2–3 px of ink with a ~2 px gap — the references' density. The
        // ratio is the constant, so the look survives any screen width.
        //
        // ── TRK-4202 · THE GAP NARROWED, 0.26 → 0.18 ────────────────────
        // Owner: "the music visulizer needs to be updated its hard to see we
        // need to be able to see it perfect and clearly as well".
        //
        // Colour was the first half of that (Theme.spectrumRamp, where the
        // bottom four stops sat at 1.02–2.74 contrast against the bar's own
        // ground). This is the second half, and it is GEOMETRY, not hue.
        //
        // Measured from the shader rather than guessed: `body` lights the
        // column only between `cfg.z` and `1 - cfg.z` of each pitch, so at
        // 0.26 a column was 48% ink and 52% air. The cell ramp above it
        // (`spectrumCellInk`) lit 70% of each 6 px cell. The actual lit
        // fraction of a column's area was therefore 0.48 × 0.70 = 34% — the
        // other two thirds of every bar was the bar showing through. That is
        // why they read as dashes rather than as a meter.
        //
        // 0.18 takes the column to 64% ink. With the ink lift alongside it
        // the cell goes to 0.64 × 0.80 = 51%, half again as much light for
        // the same columns, the same pitch and the same amplitude.
        //
        // ⚠ NOT ZERO, AND NOT CLOSE TO IT. The gap is what makes this a
        // segmented meter instead of a bar chart, and TRK-3778 chose the
        // segmented form deliberately because it is the one reference shape
        // that survives an 84 px bar. 0.18 still leaves a full ~1.8 px of
        // air between columns at this pitch — the seam is narrower, not
        // gone.
        property vector4d cfg: Qt.vector4d(
            Math.max(64, Math.round(fx.width / root._columnPitch)),
            root.centreFrac,
            0.34,     // gap half-width, as a fraction of one column pitch
                      // TRK-4212: 0.08 -> 0.34. The block look wanted columns
                      // almost touching; the soundwave reference is ~half ink
                      // and half gap, so each stroke reads as its own line.
            0.10)     // halo drive — how far light continues past a tip
        // TipFrac × 0.55: the token was measured on a bottom-anchored
        // field; the mirror doubles every tip, so the magma share doubles
        // with it unless the fraction halves. This keeps the measured
        // "under a third of the lit area" property on the new geometry.
        property vector4d tipCfg: Qt.vector4d(
            Theme.spectrumTipFrac * 0.55,
            Theme.spectrumTipJitter,
            Theme.spectrumTipMinH,
            0.05)     // wobble drive — calmed for TRK-3722's "smoother"

        property vector4d cBodyA: root._v4(Theme.spectrumBody[0])
        property vector4d cBodyB: root._v4(Theme.spectrumBody[1])
        property vector4d cTip: root._v4(Theme.spectrumTip)
        property vector4d cSpine: root._v4(Theme.mxBleed ? Theme.sbWhite : Theme.lookMagma ? Theme.lookSeam : "#3E4249")   // 12-10: the spine hairline joins the theme (mauve-platinum, was glacier blue lookSeam); bar edges keep lookSeam

        // ── the LED cell and the reflection · TRK-3778 ──────────────────
        //   x  PITCH    px between cell centres — 6 gives 7 cells above the
        //               spine and 6 below at chromeH 84
        //   y  INK      lit fraction of the pitch; 1 - ink is the dark seam
        //   z  REFLECT  the lower half's gain. Not 0.5: a mathematically
        //               exact mirror reads as a second meter, and every
        //               reference's reflection is materially dimmer than
        //               what casts it
        //   w  spare
        // TRK-4212: x is 0, not Theme.spectrumCellPx. Zero is the sentinel
        // the shader reads as CONTINUOUS — no LED cells, each column drawn as
        // one solid stroke. The theme token is deliberately left at its own
        // value so the segmented meter can be restored by putting it back.
        property vector4d segCfg: Qt.vector4d(0,
                                              Theme.spectrumCellInk,
                                              Theme.spectrumReflect, 0)

        // ── THE FREQUENCY RAMP · ten stops, COMPUTED ONCE ──────────────
        // ⚠ EACH OF THESE IS A BINDING ON A `readonly` THEME ARRAY, so it
        // is evaluated once at load and never again — the same discipline
        // the `_greys` table above exists to enforce. A per-frame colour
        // derivation on this surface is 384 QColor allocations 47 times a
        // second; that trap is documented three screens up and this is the
        // second place it could have been walked into.
        property vector4d cR0: root._v4(Theme.spectrumRamp[0])
        property vector4d cR1: root._v4(Theme.spectrumRamp[1])
        property vector4d cR2: root._v4(Theme.spectrumRamp[2])
        property vector4d cR3: root._v4(Theme.spectrumRamp[3])
        property vector4d cR4: root._v4(Theme.spectrumRamp[4])
        property vector4d cR5: root._v4(Theme.spectrumRamp[5])
        property vector4d cR6: root._v4(Theme.spectrumRamp[6])
        property vector4d cR7: root._v4(Theme.spectrumRamp[7])
        property vector4d cR8: root._v4(Theme.spectrumRamp[8])
        property vector4d cR9: root._v4(Theme.spectrumRamp[9])
        property vector4d rU0: Qt.vector4d(Theme.spectrumRampU[0],
                                           Theme.spectrumRampU[1],
                                           Theme.spectrumRampU[2],
                                           Theme.spectrumRampU[3])
        property vector4d rU1: Qt.vector4d(Theme.spectrumRampU[4],
                                           Theme.spectrumRampU[5],
                                           Theme.spectrumRampU[6],
                                           Theme.spectrumRampU[7])
        property vector4d rU2: Qt.vector4d(Theme.spectrumRampU[8],
                                           Theme.spectrumRampU[9], 0, 0)
        // Settings > Appearance > Visualizer strength (bar_viz_strength, 0.5..2.0; 1.0 is the look before 2026-12-02)
        property vector4d viz: Qt.vector4d(Prefs.barVizStrength, 1.0 + 0.6 * (Prefs.barVizSize - 1.0), 0, 0)   // y = height reach (soft gain)

    }

    // ── the notes · "the ones with the music notes inside of them" ──────
    //                                      TRK-3741, made denser TRK-3811
    // A note launches off the PLL's struck kick, rises through the field and
    // dies inside the zone. Glacier for the beats, magma for the downbeats —
    // the same two families as the field, in the same roles.
    //
    // ══ MORE OF THEM · WHAT THE NUMBER IS AND WHY IT IS THAT NUMBER ═════
    // Owner, 2026-09-06: "add more musicnotes … i like them but is there
    // anything better or cooler … and there needs to be more".
    //
    // ⚠ FIRST, THE THING WORTH KNOWING: THE NOTES NEVER CAME OFF THE RECORD.
    // The old header for the disc said the notes "stream off it", and the
    // reference image does show exactly that, but the code never did: every
    // note has always been launched from THE LOUDEST BAND'S OWN x, anywhere
    // in the field. So moving the record to the right corner and turning it
    // into a scratcher (TRK-3810) costs the notes nothing and they needed no
    // new emitter. The prose was describing the reference, not the build —
    // which is the ordinary way a comment becomes false.
    //
    // THREE NUMBERS CHANGED, AND ONLY THREE:
    //   POOL   6 → 14. The pool is the ceiling on how many can be in the air
    //          at once; a note lives 1150 ms and the refractory below admits
    //          one every 110 ms, so the steady-state population on a
    //          four-on-the-floor track is ~10 and 14 is headroom, not a
    //          target. Raising the pool alone would have changed nothing —
    //          the old build never came close to filling six.
    //   GATE   Beat.kick 0.8 → 0.62. This is the change that actually adds
    //          notes: at 0.8 only the hardest transients qualified, so a
    //          track with a soft kick produced almost none. 0.62 still
    //          rejects the noise floor (the PLL's struck kick sits near 1.0
    //          on a real beat and decays) but admits the off-beats.
    //   REFR   260 ms → 110 ms. At 136.6 BPM a beat is 439 ms and a
    //          sixteenth is 110 ms, so this is exactly one sixteenth: the
    //          fastest subdivision anything in this music lands on, and
    //          therefore the point past which more notes would be showing
    //          events the track does not have.
    //
    // ⚠ WHY NOT MORE THAN THIS. He asked for "more", not "a blizzard", and
    // the taste ceiling here is lower than the cost ceiling: the notes are
    // punctuation over an instrument, and punctuation that arrives faster
    // than the beat stops reading as punctuation. Measured cost is in the
    // ledger; the reason to stop is not the cost.
    //
    // ══ AND THEY SPREAD ACROSS THE BAR NOW ══════════════════════════════
    // Every note used to launch from the single loudest band, so a track
    // with a dominant kick drum put every note in the same two inches of
    // bass. `_spawnNote` now picks from among the loud bands weighted by
    // level, which puts them where the music is WITHOUT stacking them — the
    // owner's "throughout" is a distribution, not a count.
    readonly property var _glyphs: ["♪", "♫", "♩", "♬", "𝄞", "♭"]
    readonly property int _notePool: 26
    // ⚠ TWO PER STRIKE, NOT A FASTER STRIKE ─────────────────── TRK-3811
    // He asked for more a second time, having closed the alternatives
    // question himself ("add more music notes since we didnt find nay thing
    // else"). The obvious lever is the refractory, and it is the wrong one:
    // 110 ms IS one sixteenth note at the 136.6 BPM measured on his own
    // library, so anything shorter emits notes faster than the music has
    // events and the field stops agreeing with what is being played. The
    // notes would arrive on a grid of their own.
    // So the STRIKE stays on the sixteenth and each strike sends TWO,
    // drawn from two independent weighted picks — different bands,
    // therefore different places along the bar. Density doubles, the timing
    // is still the track's.
    property int _noteIdx: 0
    property double _noteAtMs: 0

    // ⚠ THE NOTES ARE NEVER HELD BACK FOR A WORD, and the retired mechanism
    // is worth one line so nobody re-adds it. A `notesHold` flag used to
    // stop the emitter while a lyric was on screen, on the theory that the
    // two compete for the same 84 px. On this owner's music words arrive
    // several times a second, so that flag would have been true almost
    // continuously — silently deleting the notes he has twice asked to see
    // MORE of, for as long as a song had lyrics. The word wins on size,
    // weight and outline instead. See § THE WORD.

    Connections {
        target: Beat
        function onKickChanged() {
            if (!root.live || Beat.kick < 0.62)
                return;
            const now = Date.now();
            if (now - root._noteAtMs < 110)
                return;
            root._noteAtMs = now;
            root._spawnNote(Beat.downbeat);
            root._spawnNote(Beat.downbeat);
        }
    }

    function _spawnNote(down) {
        const n = root.levels.length;
        if (n === 0 || root.width <= 0)
            return;
        // WEIGHTED PICK, not argmax. One pass sums the levels above a floor,
        // a second walks to a random point in that sum — so a band is chosen
        // in proportion to how loud it is, and the bass end stops being the
        // only place a note can appear. The floor is the same 0.14 the
        // shader takes off before it draws anything (§ shape()), so the
        // notes and the field agree on what counts as silence; without it
        // the sum is dominated by 384 bands of nothing.
        let tot = 0;
        for (let i = 0; i < n; i++) {
            const v = root.levels[i] - 0.14;
            if (v > 0)
                tot += v;
        }
        let bi = 0, bv = 0;
        if (tot <= 0) {
            for (let i = 0; i < n; i++) {
                if (root.levels[i] > bv) { bv = root.levels[i]; bi = i; }
            }
        } else {
            let want = Math.random() * tot, acc = 0;
            for (let i = 0; i < n; i++) {
                const v = root.levels[i] - 0.14;
                if (v <= 0)
                    continue;
                acc += v;
                if (acc >= want) { bi = i; bv = root.levels[i]; break; }
            }
        }
        const slot = root._noteIdx % root._notePool;
        root._noteIdx++;
        const cx = ((bi + 0.5) / n) * root.width
                   + (Math.random() - 0.5) * root.width * 0.04;
        // A SIGNAL, not notePool.itemAt(slot).fly(...): itemAt() types as a
        // bare QQuickItem, so the member call is a missing-property warning
        // to qmllint — the exact class audit item 1 counts, and the one
        // whitelisted instance (Swirl's `.out`) is documented as a
        // never-again. Each delegate filters the signal on its own index.
        root.noteFly(slot,
                     Math.max(root._edgePad,
                              Math.min(root.width - root._edgePad, cx)),
                     root._glyphs[Math.floor(Math.random() * root._glyphs.length)],
                     down ? Theme.spectrumTip : (Theme.mxBleed ? Theme.sbWhite : Theme.rose ? Theme.spectrumBody[1] : Theme.paintLayers.glacier[5]),   // 12-10 the owner: notes cream, not the lavender glacier[5]
                     down ? 20 : 14 + Math.round(6 * bv),
                     (Math.random() - 0.5) * 26,
                     false);
    }
    // `word` is the only branch in the delegate: same pop, same fade, but
    // a word holds still and is not rotated, because it has to be READ.
    signal noteFly(int slot, real px, string glyph, color tint, int sz, real drift, bool word)

    // ══ THE KEEP-OUT · THE BAR HAS CONTROLS ON IT ════════════ TRK-3817 ══
    // Owner, 2026-09-07, once the lyrics were on his own screen:
    //
    //   "i see it now"        (the word landing on the clock)
    //   "and where the apps are byt the sigil"
    //   "and the right side tray icons"
    //
    // A NOTE landing on the clock is decoration brushing past a readout and
    // nobody minds. A WORD on the clock is TEXT OVER TEXT and it destroys
    // both — the capture that opened this row has "flocks" and "1:40 AM"
    // sharing the same pixels, and neither can be read.
    //
    // ⚠ THIS IS THE SAME CLASS AS TRK-3813, WHICH THIS LANE ALSO CAUSED.
    // There the instrument covered Start and the bar kept every pixel and
    // lost every control. Here the instrument covers a readout. The rule
    // both of them are instances of: THE BAR'S FUNCTIONAL ELEMENTS OUTRANK
    // THE INSTRUMENT, always, and an instrument that has to be given room
    // is given it by moving, not by dimming what it landed on.
    //
    // ⚠ THE ZONE LIST IS NOT WRITTEN HERE. `keepOut` is handed in by
    // Bar.qml, computed from THE SAME ITEMS `openZoneMenu` hit-tests
    // through `inZone()`. Two reasons, and the second is the recorded
    // failure class in this repository: the zones MOVE (the Meridian is a
    // clock at rest and a two-line NOW PLAYING notice while music is up —
    // which is exactly when lyrics exist — the tray collapses to zero width
    // when nothing is registered, and the dock grows with every open
    // window), and a second hardcoded copy of the bar's layout is a copy
    // that drifts from the first. A pixel range measured off a screenshot
    // would have been wrong before this file was saved.
    //
    // ⚠ WHAT IS DELIBERATELY NOT IN IT. The three Rails — `implicitWidth: 1`
    // when vertical (Rail.qml) — are chrome and are excluded on purpose: a
    // phrase crossing a one-pixel divider loses nothing, while including
    // them would CUT each free span in two and there are only two wide
    // spans on the whole bar. The dock's hover `caption` is excluded for a
    // different reason: it exists only while his pointer is on an icon, and
    // a keep-out that appears under the pointer would make the lyrics jump
    // whenever he moves the mouse. Everything else on the plate is in.
    //
    // ⚠ A SPAN IS IN SCENE x, NOT IN THIS ITEM'S x, and that is deliberate.
    // BarSpectrum fills the bar's width so the two coincide TODAY, and
    // "they coincide today" is how the next layout change becomes a silent
    // defect. Scene coordinates also break what would otherwise be a
    // binding loop: Bar.qml's list would have to map INTO this item, while
    // this item's `keepOut` binds to that list. Neither end mentions the
    // other now — Bar.qml maps out to the scene, `_freeSpans` maps in.
    property var keepOut: []

    // ⚠ THE GEOMETRY IS IN `LyricPhrase.js`, NOT HERE, so verify-profile
    // gate 14g1 can EXECUTE it — over the bar's real zone widths — and
    // assert that a placed phrase intersects no keep-out span. A gate that
    // greps for `keepOut` proves nothing.
    function _freeSpans() {
        const pad = root._edgePad;
        const cuts = [];
        for (let i = 0; i < root.keepOut.length; i++) {
            const k = root.keepOut[i];
            if (!k || k.length < 2)
                continue;
            // Scene x in, this item's x out. See the note on `keepOut`.
            cuts.push([root.mapFromItem(null, k[0], 0).x,
                       root.mapFromItem(null, k[1], 0).x]);
        }
        return LyricPhrase.freeSpans(cuts, root.width, pad, root._wordGap);
    }

    // The clearance a phrase keeps from a control it is standing next to.
    // Zero would be legal and would still read as crowding.
    // The widest run of free bar there is, in px. The phrase shrinks to fit
    // this rather than being clipped or running under a control.
    function _widestFree() {
        const f = root._freeSpans();
        return f.length > 0 ? f[0][1] - f[0][0] : Math.max(0, root.width - 24);
    }

    // Where a phrase `w` px wide goes, given the position the spread wanted.
    function _placeWord(cx, w) {
        return LyricPhrase.place(root._freeSpans(), cx, w);
    }

    // ══ THE WORD · IT IS A NOTE THAT SAYS SOMETHING ══════════ TRK-3815 ══
    // Owner, 2026-09-07, pointing at his own running bar:
    //
    //   "do you see how the music note pop up and fade away thats how i
    //    wanted the lyrics that same way"
    //
    // That is not "similar to the notes". It IS the notes, with words in
    // them — so this rides `noteFly` and the same delegate pool rather than
    // being a second pop-and-fade system on the same 84 px. A first cut of
    // this was a separate Text with its own animation graph and it is
    // deleted: TRK-3275/3371 is this build's recorded cost for one effect
    // implemented twice and the copies drifting apart, and two independent
    // fade curves on one bar is exactly that shape.
    //
    // ══ THE ONE REAL DIFFERENCE, AND THE POOL ENFORCES IT ═══════════════
    // Notes are decorative and independent: one can be dropped, doubled or
    // land anywhere and nothing is lost. WORDS ARE A SEQUENCE WITH MEANING.
    // If two overlap, or one is still fading when the next pops, the line
    // cannot be read.
    //
    // So words get ONE RESERVED SLOT — the last in the pool, which the note
    // emitter's `% _notePool` can never reach. That single constraint buys
    // both properties at once: only one word can be on screen because there
    // is only one slot to be on, and each word's lifetime is bounded by the
    // gap to the next because the next word RESTARTS the same delegate and
    // cancels it. The sequence's own timing becomes the animation's timing,
    // with no duration to tune and no second clock to drift against.
    //
    // ══ IT IS A PHRASE NOW, AND THE ONE SLOT STILL HOLDS ═════ TRK-3817 ══
    // Owner, 2026-09-07: "more words at once in a sence instead of one or
    // two then it looks like it goes by to fast", and "the words needs to
    // stay a little longer so the eye ca[n] catch it and read it ... not
    // even a second probaly".
    //
    // ⚠ THE DWELL WAS NOT BOUGHT WITH A LONGER ANIMATION. It could not be:
    // the paragraph above is the reason — a unit's life ends when the next
    // one arrives, so raising a duration would have either overlapped two
    // phrases in one slot or pushed the display behind the music. The unit
    // got BIGGER instead. MediaSource groups four words into one phrase and
    // the dwell goes 240 ms → 857 ms median on his own test track WITH NO
    // ADDED LAG, because nothing about the timing moved. The numbers and
    // the reasoning are in MediaSource.qml § THE PHRASE.
    //
    // ⚠ WHAT THE ONE-SLOT DESIGN COST WHEN THE UNIT GREW, AND HOW IT IS
    // PAID. One slot still guarantees the two things it was bought for —
    // never two phrases at once, and the sequence's timing IS the
    // animation's. What it never guaranteed is that the unit FITS. A word
    // is ~60 px; a 24-character phrase at 26 px is ~330 px, and there are
    // exactly two free runs on this bar wide enough to hold one. So the
    // placement is no longer a hash into 10%–90% of the width: the phrase
    // is measured, shrunk if the widest free run is narrower than it is,
    // and dropped into a run that FITS. § THE KEEP-OUT owns that geometry.
    // The spread survives as the PREFERENCE, not the answer — the hash
    // still says where the phrase would like to be and the free spans
    // decide where it can be, so the line still walks the bar instead of
    // parking in one gap.
    //
    // ⚠ AND THE NOTES ARE NOT SUPPRESSED. An earlier cut held them back
    // while a word was up, on legibility grounds. That was wrong for this
    // owner: words arrive several times a second on the rap he listens to,
    // so holding the notes would have silently deleted the feature he has
    // twice asked to see MORE of, for as long as a song had lyrics.
    // Legibility is bought with size, weight and an outline instead — the
    // word is simply the loudest thing on the surface.
    // ══ WHY THERE ARE TWO WORD SLOTS AND NOT ONE ════════════ TRK-3825 ══
    // Owner, 2026-09-07, with the phrasing already approved
    // ("word in the music visionizer are perfect now thank you"):
    //
    //   "remeber there suppose to fade away somewhat slowly they dont
    //    fasde away"
    //
    // ⚠ THE FADE WAS ALWAYS WRITTEN AND ALMOST NEVER RAN, and the reason is
    // the one-slot design directly above. `flight.restart()` on the arriving
    // phrase CANCELS the outgoing phrase's opacity animation and drives the
    // same delegate's opacity from 0 again — so mid-line every phrase is
    // REPLACED, not faded. The 2090 ms tail only ever played at the END of a
    // line, where no next phrase came to cut it. That is exactly what he can
    // see: the notes have 26 delegates and nothing ever steals one back, so
    // a note ALWAYS finishes its fade. He is comparing a fade that runs
    // against a fade that is cancelled.
    //
    // ⚠ THE FIX MAY NOT COST THE DWELL. He complained two rounds ago that
    // the line "goes by to fast", and the dwell he now calls perfect is the
    // whole gap between phrases. So the fade is NOT carved out of that gap.
    // The phrase keeps every millisecond of its readable life and the fade
    // is spent AFTER it, overlapping the next phrase's 110 ms entrance —
    // which needs a second delegate, because the arriving phrase is already
    // using the first one.
    //
    // ⚠ AND IT MAY NOT REINTRODUCE OVERLAP, which is what the single slot
    // was bought for. Two slots do not mean two phrases: only ONE is ever
    // legible. The outgoing one is released the instant the next arrives and
    // is on a fast-falling curve (§ `ghost`) — about half its opacity by
    // ~110 ms and a third by ~170 ms — so it is unmistakably ghosting
    // away while the incoming phrase is still popping in. It never competes
    // for the eye, and it is never the thing being read.
    //
    // ⚠ TWO IS ENOUGH AT HIS SPEED, and that is arithmetic rather than
    // hope. A slot is only reclaimed every SECOND phrase, so a ghost gets
    // twice the inter-phrase gap to finish in. Measured on his own test
    // track (MediaSource § THE PHRASE) the phrase gap is median 857 ms and
    // p10 574 ms, so the ghost has 1714 ms / 1148 ms against a 560 ms fade.
    // Even a pathological 280 ms gap leaves 560 ms — exactly enough. A
    // third slot would buy nothing and would put a second stale phrase on
    // the bar.
    readonly property int _wordSlot: root._notePool
    readonly property int _wordSlotB: root._notePool + 1
    property int _wordTick: 0

    // Hand a delegate's phrase over to its fade. Emitted for the slot the
    // PREVIOUS phrase is on, immediately before the new one flies.
    signal noteRelease(int slot)

    Connections {
        target: MediaSource
        // ⚠ DRIVEN OFF `lyricSeq`, NOT THE STRING. Comparing text cannot
        // see a repeat, and "no no no" has to fire three times. That is the
        // whole reason the other lane exposed a counter.
        function onLyricSeqChanged() {
            // ONE lyric line on the bar (owner 2026-12-01: \"two different lyrics going on at once\"): when
            // the living-fog bar is on, FogMusic.qml (BarSeam) owns the lyrics in the fog, so the
            // spectrum phrases stand down; they come back with the classic bar.
            if (!root.live || !Prefs.lyricsOnline || root.fogOwnsLyrics)
                return;
            const w = MediaSource.lyricText;
            if (w === "")
                return;
            // ══ LEFT TO RIGHT, AND WHY IT IS NOT A "DIRECTION" ═ TRK-3833 ══
            // Owner, 2026-09-07: "the lyrics start right and go left they
            // should go left to right just an fyi".
            //
            // ⚠ A PHRASE DOES NOT TRAVEL. It is emitted with `drift: 0` and
            // holds still while it is read (see the emit below) — so there
            // was no direction to reverse, and reversing a drift would have
            // been a fix to a mechanism that is not running. What he is
            // reading as direction is the ORDER OF PLACEMENTS: successive
            // phrases used to land at a HASH of the sequence number, which
            // is spread but unordered, so the line jumps around the bar and
            // an eye that reads left-to-right sees the jumps that go
            // backwards. Ordering the placements is what answers him.
            //
            // So the wanted centre now MARCHES: each phrase lands one step
            // right of the last and wraps to the left edge. Still keyed to
            // `lyricSeq` rather than to a counter, which preserves the
            // property the hash was bought for — the value is a pure
            // function of the phrase's own sequence number, so a phrase
            // cannot jitter during its own life.
            //
            // ⚠ FOUR STEPS, NOT A SMOOTH SWEEP, AND THE STEP SIZE IS THE
            // WHOLE CONSTRAINT. Consecutive phrases overlap in time — the
            // outgoing one is still fading (§ `ghost`, 560 ms) while the
            // incoming pops in. A small step would put the newcomer
            // directly on top of the ghost, which is EXACTLY the defect
            // `03-rejected-outquad-overlap.png` records and the reserved
            // slots were bought to prevent. Four steps put consecutive
            // phrases 0.267 x width apart = 512 px at 1920, wider than the
            // widest phrase measured on his bar (369 px), so the ghost and
            // its successor never share a column.
            //
            // ⚠ THE KEEP-OUT IS UNAFFECTED and is not re-derived here: this
            // is only the WANTED centre. The delegate still measures the
            // phrase and `_placeWord` still snaps it into a free run, so a
            // phrase entering at the left meets the sigil and the app icons
            // and is pushed off them by the same mechanism that pushed it
            // off the tray. Nothing about dwell, phrase length, size, the
            // fade or the spans moved.
            const _steps = 4;
            const h = (MediaSource.lyricSeq % _steps) / (_steps - 1);
            // Alternate the two word slots so the outgoing phrase can
            // finish its fade on the delegate it is already on, instead of
            // being overwritten by the arriving one. See § WHY THERE ARE
            // TWO WORD SLOTS.
            const slot = (root._wordTick % 2 === 0) ? root._wordSlot
                                                    : root._wordSlotB;
            const prev = (slot === root._wordSlot) ? root._wordSlotB
                                                   : root._wordSlot;
            root._wordTick++;
            root.noteRelease(prev);
            root.noteFly(slot,
                         (0.10 + 0.80 * h) * root.width,
                         w,
                         Theme.spectrumBody[1],
                         // 30 → 26. A single word at 30 px never came near a
                         // free run's width; four words do, and every pixel
                         // of size is ~13 px of phrase. 26 keeps the phrase
                         // the loudest thing on the surface (§ THE WORD's
                         // legibility argument is size + weight + outline)
                         // while fitting a 24-character line into the
                         // narrower of the two runs without shrinking.
                         26,
                         0,          // no drift: a phrase being read holds still
                         true);
        }
    }

    Repeater {
        id: notePool
        // +2: the last TWO slots are the WORD's, and the note emitter's
        // `% _notePool` can never reach either. One holds the phrase being
        // read, the other the one fading out behind it. See § THE WORD and
        // § WHY THERE ARE TWO WORD SLOTS.
        model: root._notePool + 2
        delegate: Text {
            renderType: Theme.textCrisp
            id: note
            required property int index
            property bool isWord: false
            // flight (y OutCubic, x InOutSine), glow (in 110 ms linear, out InQuad) and the release fade
            // (OutCubic, 560 ms): the same curves and durations the per-frame animations had, read off the
            // analyser's clock so a phrase only changes on its ticks
            property real _t0: -1
            property real _r0: -1
            property real _rOp: 0
            readonly property real _fDur: note.isWord ? 2.2 : 1.15
            readonly property real _gDur: note.isWord ? 2.09 : 1.04
            readonly property real _peak: note.isWord ? 1.0 : 0.92
            readonly property real _fp: note._t0 < 0 ? 1 : Math.max(0, Math.min(1, (root.time - note._t0) / note._fDur))
            x: note.x0 + (note.x1 - note.x0) * (-(Math.cos(Math.PI * note._fp) - 1) / 2)
            y: note.y0 + (note.y1 - note.y0) * (1 - Math.pow(1 - note._fp, 3))
            opacity: {
                if (note._t0 < 0) return 0;
                if (note._r0 >= 0) {
                    const q = Math.max(0, Math.min(1, (root.time - note._r0) / 0.56));
                    return note._rOp * Math.pow(1 - q, 3);
                }
                const a = root.time - note._t0;
                if (a < 0.11) return note._peak * Math.max(0, a / 0.11);
                const q = Math.min(1, (a - 0.11) / note._gDur);
                return note._peak * (1 - q * q);
            }
            visible: opacity > 0.01 && root.liveT > 0.004
            // a note that has faded out goes back to rest (Q-002, 2026-12-12): at rest the bindings above never read the
            // clock. Left in flight, all 28 slots worked out an invisible note on every tick, for as long as music played.
            onOpacityChanged: if (note.opacity <= 0 && note._t0 >= 0) Qt.callLater(note._land)
            function _land() {
                if (note._t0 < 0 || note.opacity > 0 || root.time - note._t0 < 0.11) return;   // 0.11: a new flight also starts at 0
                note._t0 = -1; note._r0 = -1;
            }
            font.family: Theme.fUi
            font.pixelSize: Theme.typePx(16)
            // ⚠ OUTLINE FOR A WORD, RAISED FOR A NOTE, and it is the one
            // legibility decision that matters. A raised glyph reads fine
            // because a glyph is a shape; a WORD sits across a lit LED field
            // and needs its own edge everywhere, not a shadow on one side.
            // An outline hugs each letter, so the cells still show through
            // the gaps between them and nothing is boxed.
            style: note.isWord ? Text.Outline : Text.Raised
            font.bold: note.isWord
            styleColor: Theme.soften(Theme.keepVoid_, 0.55)

            property real x0: 0
            property real x1: 0
            property real y0: 0
            property real y1: 0

            // ══ THE WORD'S REFLECTION ═════════════════════ TRK-3828 ══
            // Owner, 2026-09-07, after the rest of the bar got its mirror:
            // "is there anyway to also do a reflection when the lyrics pop
            // up on the musoc bar or no?"
            //
            // ⚠ THAT IS A QUESTION, AND IT WAS ANSWERED BY MEASUREMENT, not
            // by doing as told. A phrase on this bar is the one element that
            // exists to be READ, and its legibility comes from an outline
            // hugging each letter (§ THE WORD). A mirrored copy directly
            // beneath meets that outline from below, which is the one place
            // a reflection can cost something real. It is shipped because
            // the capture says it does not — see the row's proof — and if it
            // had, the honest answer to his question was "no, and here is
            // the frame that shows why".
            //
            // ⚠ NOTHING ABOUT THE PHRASE MOVED. He ruled the words perfect
            // two rounds ago; phrasing, dwell, the TRK-3825 fade, the
            // placement hash and the keep-out spans are untouched. This
            // hangs off the delegate and reads it.
            //
            // ⚠ NO `strength`, DELIBERATELY. This is a CHILD of the `Text`,
            // so the delegate's own opacity already multiplies it — the
            // reflection pops in and fades out with the phrase for free, on
            // the one animation graph, and passing `strength: note.opacity`
            // would apply that fade a second time and leave the mirror
            // invisible for most of a phrase's life.
            //
            // Words keep a copy under the phrase (TRK-3828). Notes only
            // bounce off the SPECTRUM FLOOR — the lower half below the
            // centre spine, the same mirrored band the dock stands on.
            // Child y is `spine - note.y` so the fall stays ON the spine
            // as the glyph flies up; once the note has left the floor
            // there is nothing to reflect.
            readonly property real spineY: root.height * root.centreFrac
            readonly property real aboveFloor: note.spineY - (note.y + note.height)
            readonly property bool onFloor: !note.isWord
                                            && note.opacity > 0.01
                                            && note.aboveFloor < 12
            Reflection {
                visible: note.isWord || note.onFloor
                y: note.isWord ? note.height : (note.spineY - note.y)
                anchors.horizontalCenter: parent.horizontalCenter
                width: note.width
                height: note.isWord ? note.height
                                    : Math.min(note.height,
                                               Math.max(8, root.height - note.spineY))
                clip: !note.isWord
                Text {
                    renderType: Theme.textCrisp
                    anchors.fill: parent
                    textFormat: Text.PlainText
                    text: note.text
                    font: note.font
                    elide: note.elide
                    color: note.color
                    style: note.style
                    styleColor: note.styleColor
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Connections {
                target: root
                function onNoteFly(slot, px, glyph, tint, sz, drift, word) {
                    if (slot !== note.index)
                        return;
                    note._t0 = -1; note._r0 = -1;
                    note.isWord = word;
                    note.text = glyph;
                    note.color = tint;
                    note.font.pixelSize = sz;
                    if (word) {
                        // ⚠ SHRINK BEFORE PLACING, AND MEASURE BOTH TIMES.
                        // `implicitWidth` is only valid once text and size
                        // are set, which is why this is here and not in the
                        // emitter. If the widest free run cannot hold the
                        // phrase, the SIZE gives way — never the keep-out,
                        // and never the phrase by being clipped. 15 px is
                        // the floor: below it the outline stops separating
                        // the letters from the lit field behind them and
                        // the phrase is unreadable anyway, at which point
                        // the honest outcome is a phrase overhanging its
                        // run rather than a smear.
                        const room = root._widestFree();
                        note.elide = Text.ElideNone;
                        note.width = note.implicitWidth;
                        if (note.implicitWidth > room && room > 0) {
                            const shrunk = Math.max(
                                15, Math.floor(sz * room / note.implicitWidth));
                            if (shrunk < sz)
                                note.font.pixelSize = shrunk;
                            note.width = note.implicitWidth;
                        }
                        // Still wider than the widest free run at the 15 px floor (seen on the Alienware: a long
                        // line ran across the tray): the phrase takes the run's width and ends in an ellipsis.
                        // It never stands on a control (owner 2026-12-01).
                        if (room > 0 && note.implicitWidth > room) {
                            note.width = Math.floor(room);
                            note.elide = Text.ElideRight;
                        }
                        note.x0 = root._placeWord(px, note.width);
                    } else {
                        note.elide = Text.ElideNone;
                        note.width = note.implicitWidth;
                        note.x0 = px;
                    }
                    note.x1 = note.x0 + drift;
                    note.y0 = root.height * root.centreFrac
                              - note.font.pixelSize * 0.6;
                    // A word rises a fraction as far as a note: it is twice
                    // the size and has to stay legible for its whole life,
                    // where a note is punctuation and may leave the zone.
                    note.y1 = word ? note.y0 - root.height * 0.16
                                   : root.height * 0.06;
                    note.rotation = word ? 0 : (Math.random() - 0.5) * 24;
                    note._t0 = root.time;
                }
                // The outgoing phrase's hand-off. The delegate keeps its
                // `flight` running — it goes on drifting upward while it
                // dims, because a phrase that freezes and then dims reads as
                // a bug, and a phrase that keeps moving reads as leaving.
                function onNoteRelease(slot) {
                    if (slot !== note.index || note.opacity <= 0.01)
                        return;
                    note._rOp = note.opacity;
                    note._r0 = root.time;
                }
            }

            // (flight / glow / ghost are evaluated from root.time above)
        }
    }
}
