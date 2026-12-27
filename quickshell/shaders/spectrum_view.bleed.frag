#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — THE ANALYSER, drawn in one pass.        TRK-3718
//
// ── WHY A SHADER, WITH THE ARITHMETIC ────────────────────────────────────
// The references are a DENSE FIELD of thin columns — hundreds of 2–3 px
// lines across the full 1920 px bar — and the verdict on the delegate build
// was "to stiff" three times. BarSpectrum's own measured cost fit for
// Rectangle delegates is 5.8 + 0.254 × bars percentage points of a core at
// 46.88 fps: 64 delegates ≈ 22 pp (1.06× the living paint), and the 384
// columns the engine now sends extrapolate past a FULL CORE on the CPU.
// The same field drawn here costs the GPU one 1920×84 fill — the delegate
// build's own fill-rate test measured under one point for a 2× fill change,
// so the raster is effectively free — and the CPU exactly one 384×1
// texture upload per engine frame.
//
// The geometry lives here: display columns are cut in the fragment stage
// out of ONE quad, and the spectrum arrives as a texture whose LINEAR
// FILTER does band→column interpolation for nothing. The cava fallback's
// 12 bands land in the same texture and interpolate the same way, which
// closes TRK-3716 for good: twelve 160 px blocks cannot exist when the
// display never quantises to the feed.
//
// ── THE MOTION (owner: "i want that thing going crazy to the beat") ─────
//   · every column carries its own phase-jittered wobble, scaled by ITS
//     OWN level — silence is genuinely still (wobble is × level and the
//     whole field is × live), loud is alive everywhere;
//   · the KICK — Beat.kick, struck by the engine's PLL on the PREDICTED
//     beat — surges the field, each column by a different amount, so a hit
//     reads as the crowd jumping, not the floor rising;
//   · the DOWNBEAT launches a ripple that travels outward from centre and
//     dies in about a bar — the bar has a shape, not four identical hits;
//   · past each column's tip the light continues as an exponential halo,
//     so peaks BLOOM instead of ending at a pixel row.
//
// ── THE SHAPE: MIRRORED ABOUT THE CENTRE SPINE ──────────────────────────
// Rounds 1 and 2 both grew from the bottom and both were rejected. The
// references' strongest common shape is the waveform: columns growing BOTH
// WAYS off a centre spine ("the whole bar shooting up and down"). Twice
// the apparent motion for the same data, and the 84 px zone reads as full
// without any column parked against an edge.
//
// ── ROUND 4 · THE SEGMENTED METER AND THE FREQUENCY RAMP ── TRK-3778 ────
// Owner, 2026-09-06, five reference images plus: "this is how i want the
// visulizer to be with out the swirls behond it its suppose to flip over to
// this when music plays then backnormal when no music playing", and on how
// to read the images: "i was sending those ... just to give you a visual of
// what i was thinking ... just to go off". DIRECTION, not specification.
//
// Three things changed here and each is argued at its own site below:
//   1. THE CELL. The envelope is cut into LED segments (Theme.spectrumCellPx
//      / spectrumCellInk). Of the five references this is the only form that
//      spends no height on furniture, which is the whole constraint at 84 px.
//   2. THE RAMP. Body hue comes from the column's own place on the frequency
//      axis (Theme.spectrumRamp). Two arcs of his palette and one hard step,
//      so no column can land in the rejected periwinkle interval — measured,
//      not asserted (scripts/measure-spectrum-ramp.py).
//   3. THE REFLECTION. The lower half is dimmed and faded from the seam, and
//      the seam itself carries a floor glow, so the mirror reads as light on
//      a floor rather than as a second meter pointing down.
//
// ── WHAT SURVIVES OF TRK-3717'S RULING, AND WHAT DOES NOT ───────────────
// "the one that worked can you make it that pal color and do the tips magna"
// (2026-09-02). SUPERSEDED at the body: one pale glacier field cannot carry
// a spectrum spread, and every new reference has one. KEPT at the tip, in
// its role rather than its geometry: `cTip` is still magma[5] and it is now
// the PEAK-HOLD MARKER — the single cell that says this band just reached.
// The approved pale glacier is still what the top of the ramp is made of.
// The resting state is FLAT ("graph have to start flat"): a quiet column
// collapses into the spine, never a stub. This file never names a colour.
//
// ── THE RIBBONS · BUILT, SHIPPED, AND REJECTED ─ REJECTION 4 ────────
//                                              TRK-3741, removed TRK-3809
// A stack of five flowing neon curves used to be composited UNDER the field
// here, off references 8 and 9. The argument was good and it is kept because
// the argument is still true: a field of vertical columns cannot answer
// "flow waves ups and downs there to stiff", because a column has no
// horizontal dimension to flow along. The ribbons were the horizontal
// dimension.
//
// The owner saw them running, 2026-09-06:
//
//   "also the music visulizer there like lines riuning through the
//    bootom/middle of it and the record get rid of"
//
// ⚠ THE MEASUREMENT THAT MISSED THEM, AND WHY ──────────────────────
// TRK-3778's proof measured this face by COLUMN MINIMUM and reported a
// p10–p90 spread of 0.00 across all 1920 columns, concluding "a wash cannot
// be flat". That was wrong twice over and both mistakes are worth keeping:
//
//   1. It was taken with the field SILENT. Every ribbon term is × live.
//   2. A column-minimum metric is BLIND TO HORIZONTAL STRUCTURE BY
//      CONSTRUCTION — collapsing each column to one number turns a
//      full-width band into a uniform offset. The one shape it cannot see
//      is the one that was there.
//
// scripts/measure-bar-rows.py measures along ROWS instead, and is the
// companion metric this file now has.
//
// ⚠ AND WHAT THE STREAKS ACTUALLY WERE, WHICH IS NOT WHAT IT LOOKS LIKE ─
// The ribbons did not read as five lines. Their CORE is a thin filament,
// but each one also carried `bloom = exp(-dpx / (wpx * 3.2))` — an
// exponential with NO CUTOFF, decay constant 4.5–9.6 px — and the five of
// them rest spread across ±0.36 of the item height. Five unbounded
// exponentials 12 px apart do not sum to five lines; they sum to a
// CONTINUOUS WASH over the whole zone. On top of that each ribbon's alpha
// had a hard floor, `(0.45 + 0.55*dk) * (0.35 + 0.65*env)`, which is never
// below 0.157 while anything is playing — so the wash could not go away on
// a quiet passage either. And because the lines UNDULATE in y across x, no
// single scanline carries one everywhere, which is why even the row-floor
// metric sees a smooth hump rather than lines.
//
// Measured on his live bar, 2026-09-06, with the same track playing:
// scanlines lifted above 2× the bar's own edge floor, 56 of 84 with the
// ribbons on, 29 of 84 with the ceiling alone set to zero. Two thirds of
// the bar's height was a soft glow that belonged to nothing.
//
// The lesson, not the code, is what is worth keeping: A SOFT FALLOFF WITH
// NO CUTOFF IS A FULL-SURFACE ELEMENT. Every term in this shader that
// decays exponentially is one of these, and the only reason the spine's
// `floorGlow` is not the same defect is that it is now clamped (see below).
//
// Rebuild with shell/shaders/build.sh.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 size;    // x,y = item px · z = time s · w = live fade 0..1
    vec4 music;   // x = kick · y = pulse · z = downbeat ripple age s · w = energy
    vec4 cfg;     // x = display columns · y = centre y frac · z = gap frac · w = halo drive
    vec4 tipCfg;  // x = tip frac · y = tip jitter · z = tip min px · w = wobble drive
    vec4 cBodyA;  // Theme.spectrumBody[0] — pale glacier, the halo's cool end
    vec4 cBodyB;  // Theme.spectrumBody[1] — near-white glacier, the hot cap
    vec4 cTip;    // Theme.spectrumTip    — magma[5]: THE PEAK MARKERS
    vec4 cSpine;  // glacier[4] — hairline only, NEVER a fill; this is a hairline
    vec4 segCfg;  // x = LED pitch px · y = ink frac of pitch · z = reflect gain · w = peak decay guard
    // THE FREQUENCY RAMP · Theme.spectrumRamp, ten stops, positions below.
    // Ten uniforms and not a lookup texture ON PURPOSE: a 1-D ramp texture
    // is LINEARLY FILTERED, and a filtered texel straddling the hard step
    // is exactly the one periwinkle column the whole design exists to
    // avoid. Uniforms + clamped mixes reproduce the ramp EXACTLY, which is
    // what makes scripts/measure-spectrum-ramp.py a real check on what the
    // GPU draws rather than a check on a parallel model of it.
    vec4 cR0; vec4 cR1; vec4 cR2; vec4 cR3; vec4 cR4;
    vec4 cR5; vec4 cR6; vec4 cR7; vec4 cR8; vec4 cR9;
    vec4 rU0;     // stop positions 0..3
    vec4 rU1;     // stop positions 4..7
    vec4 rU2;     // x,y = stop positions 8,9 · z,w spare
    vec4 viz;     // x = VISUALIZER STRENGTH (bar_viz_strength); y = height reach from Visualizer size (bar_viz_size); 1.0 = as it was
    float specN;  // columns in the spectrum: 384 from the engine, 12 from the fallback
    mat4 sp0; mat4 sp1; mat4 sp2; mat4 sp3; mat4 sp4; mat4 sp5; mat4 sp6; mat4 sp7;   // the levels, three bytes to a float
    mat4 sp8; mat4 sp9; mat4 spA; mat4 spB; mat4 spC; mat4 spD; mat4 spE; mat4 spF;   // the peak holds, the same way
};

float hash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }

// The ramp, as a chain of CLAMPED mixes. Each term is fully 0 below its own
// segment and fully 1 above it, so the chain is exactly piecewise-linear
// between the stops — not an eased approximation of it. `s0` is the width
// guard: a zero-width segment (the hard step is 0.0002 wide) must not
// divide by zero, and must not be widened to avoid doing so.
float _seg(float u, float a, float b) {
    return clamp((u - a) / max(b - a, 1e-6), 0.0, 1.0);
}
vec3 rampAt(float u) {
    vec3 c = cR0.rgb;
    c = mix(c, cR1.rgb, _seg(u, rU0.x, rU0.y));
    c = mix(c, cR2.rgb, _seg(u, rU0.y, rU0.z));
    c = mix(c, cR3.rgb, _seg(u, rU0.z, rU0.w));
    c = mix(c, cR4.rgb, _seg(u, rU0.w, rU1.x));
    c = mix(c, cR5.rgb, _seg(u, rU1.x, rU1.y));
    c = mix(c, cR6.rgb, _seg(u, rU1.y, rU1.z));
    c = mix(c, cR7.rgb, _seg(u, rU1.z, rU1.w));
    c = mix(c, cR8.rgb, _seg(u, rU1.w, rU2.x));
    c = mix(c, cR9.rgb, _seg(u, rU2.x, rU2.y));
    return c;
}

// The level shaping, lifted out of main() because the PEAK-HOLD row has to
// travel through exactly the same curve as the level or the marker would
// sit at a height the column can never reach. Floor first (the bottom 0.14
// of the range is texture, not music), then the measured smoothstep, then
// the gamma that spends the mirror's doubled height on RANGE.
float shape(float v) {
    v = max(0.0, v - 0.14) / 0.86;
    v = v * v * (3.0 - 2.0 * v);
    return pow(v, 1.85);
}

// Column i (0..383) of the levels (row 0) or the peak holds (row 1), 0..1 in steps of 1/255. Written by BarSpectrum._upload.
float specAt(int i, int row) {
    int k = i / 3, m = k / 16 + row * 8, j = k - (k / 16) * 16;
    mat4 q = m < 8 ? (m < 4 ? (m < 2 ? (m == 0 ? sp0 : sp1) : (m == 2 ? sp2 : sp3))
                            : (m < 6 ? (m == 4 ? sp4 : sp5) : (m == 6 ? sp6 : sp7)))
                   : (m < 12 ? (m < 10 ? (m == 8 ? sp8 : sp9) : (m == 10 ? spA : spB))
                             : (m < 14 ? (m == 12 ? spC : spD) : (m == 14 ? spE : spF)));
    int v = int(q[j - (j / 4) * 4][j / 4]);   // whole already, up to 2^24; adding 0.5 would round the odd ones up
    return float((v >> (16 - 8 * (i - k * 3))) & 255) / 255.0;
}
// One row at x, linear between columns (what a linear-filtered texture of the same bytes returns, weights in 1/256).
float specRow(float x, int row) {
    float p = x * specN - 0.5;
    float i = floor(p);
    float w = floor((p - i) * 256.0 + 0.5) / 256.0;
    int n1 = int(specN) - 1, a = int(i);
    return mix(specAt(clamp(a, 0, n1), row), specAt(clamp(a + 1, 0, n1), row), w);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float t    = size.z;
    float kick = music.x;
    float live = size.w;

    float NC  = max(cfg.x, 8.0);
    float col = floor(uv.x * NC);
    float cc  = (col + 0.5) / NC;

    // The level: one specRow read, linear between bands → columns.
    // ROW 0 of a 2-row texture is the level, ROW 1 is the CPU-decayed peak
    // hold. Texel centres of a 2-row texture are v = 0.25 and v = 0.75, so
    // sampling exactly there returns each row unmixed under linear
    // filtering — which is why the peak row does not bleed into the level.
    float lv = specRow(cc, 0);
    float pk = specRow(cc, 1);
    // Smoothstep shaping — the measured winner (+29.4% frame travel,
    // +39.3% neighbour contrast against identity, for +2.8% height) —
    // then a gamma ON TOP. The smoothstep measurement was made on a
    // bottom-anchored 64 px field; MIRRORING doubles every pixel of
    // height, and the first capture came back a white wall — every column
    // near full reach. The gamma spends that doubling on RANGE. 1.45
    // shipped first; the owner's verdict on it live ("what i wanted was …
    // them peaking out … match my theme black") moved it to 1.85: the
    // mids sit low in the black and only the real hits stand up, which is
    // what makes a peak a PEAK instead of a taller neighbour.
    // A floor comes off FIRST (TRK-3722): the bottom 0.14 of the range is
    // texture, not music, and drawing it is what filled the bar wall to
    // wall. Below the floor a column is simply black bar — the peaks then
    // stand in whatever area of the spectrum the track is actually
    // working, which is the owner's "in different areas, peaking out".
    lv = shape(lv);
    pk = shape(pk);

    float h = hash1(col);

    // The surge: PLL-struck. TRK-3722 calmed the per-column spread
    // (0.34 → 0.14): the owner asked for cleaner and smoother, and the
    // wide spread read as chaos — the field still jumps on the beat, it
    // just jumps as a field.
    lv *= 1.0 + kick * (0.16 + 0.14 * h);

    // The wobble: × level and × live, so stillness stays a property of the
    // data, never a code path (round 2's structural rule, kept).
    lv += tipCfg.w * (1.0 + 1.4 * kick) * lv
          * sin(t * (2.6 + 4.4 * h) + h * 39.0);

    // The downbeat ripple, outward from centre, dead in ~a bar. Halved
    // with the rest of the chaos terms (TRK-3722) — an accent, not a wave
    // machine.
    float d = abs(uv.x - 0.5);
    lv += 0.06 * exp(-music.z * 4.0) * cos(d * 30.0 - music.z * 22.0)
          * (0.35 + 0.65 * lv);

    // Visualizer size (viz.y): a SOFT height gain — lifts quiet and mid levels toward the top without
    // slamming loud ones into a flat wall (1 maps to 1). viz.y <= 1 (or unset) = the look as it was.
    lv = clamp(lv, 0.0, 1.0);
    float g = max(viz.y, 1.0);
    lv = lv * g / (1.0 + (g - 1.0) * lv);
    lv = lv * live;
    pk = clamp(max(pk, lv), 0.0, 1.0) * live;

    // ── geometry · a SEGMENTED LED METER, mirrored off the centre spine ─
    //                                                          TRK-3778
    // NO resting floor: a quiet column collapses to the spine ("graph have
    // to start flat" — the 2 px stub row was overruled live, 2026-09-02).
    //
    // ⚠ THE CELL IS WHY THIS FORM WAS CHOSEN AND IT IS AN ARGUMENT ABOUT
    // HEIGHT, NOT TASTE. Of the five references the owner sent, three spend
    // vertical room this surface does not have: the 31-band plinth needs a
    // legible Hz label row (~11 px) plus a perspective slab (~20 px) out of
    // 84, leaving bars 62 px WIDE at 31 bands across 1920 — the exact "way
    // to big" of round 1; the dot matrix needs ≥8 rows of dots plus its own
    // floor, which lands at ~3 px dots inside a plate that FlipPlate is
    // ALREADY applying a perspective matrix to. The segmented meter spends
    // NO height on furniture: it is the same envelope, cut into cells.
    //
    // A cell is lit or not lit — its CENTRE against the envelope, never a
    // partial fill — because a half-lit cell is what makes an LED meter
    // look like a bar chart with lines drawn on it. That crispness is also
    // what the reference's glow is FOR: the bloom below is the soft part.
    float cy = cfg.y;
    float dy = abs(uv.y - cy) / max(cy, 1.0 - cy);   // 0 spine → 1 edge
    float bh = 0.92 * lv;                             // envelope half-height
    float bp = 0.92 * pk;                             // peak-hold half-height

    float fx  = fract(uv.x * NC);
    float g0  = cfg.z;
    float body = smoothstep(g0, g0 + 0.12, fx)
               * smoothstep(g0, g0 + 0.12, 1.0 - fx);

    // Everything cell-related is in PIXELS, so the cell keeps its physical
    // size if the bar height ever moves. `denom` converts the normalised
    // `dy`/`bh` axis back to pixels and is the only bridge between them.
    float denom  = max(cy, 1.0 - cy) * size.y;
    float dyPx   = dy * denom;
    float bhPx   = bh * denom;
    float bpPx   = bp * denom;
    float pitch  = max(segCfg.x, 2.0);
    // ── TRK-4212 · CONTINUOUS MODE ─────────────────────────────────────
    // A pitch of 0 means "do not segment" — draw each column as one solid
    // stroke instead of a stack of LED cells. Owner, 2026-09-16, sent a
    // soundwave reference (dense mirrored hairlines, no blocks): "like this
    // actualt not those blocks oe whatwever". The blocks were TRK-4209's
    // reading of the PREVIOUS reference and he has now ruled against them.
    //
    // The whole field is kept and only the quantisation is lifted: `cellC`
    // becomes the true pixel distance rather than its cell centre, so the
    // envelope edge lands where the waveform actually ends, and `segK` — the
    // dark seam between cells — goes to 1 so nothing is cut horizontally.
    float solid  = step(segCfg.x, 0.5);
    float cellI  = floor(dyPx / pitch);
    float cellC  = mix((cellI + 0.5) * pitch, dyPx, solid);
    float cf     = fract(dyPx / pitch);
    float ink    = clamp(segCfg.y, 0.2, 1.0);
    // The dark seam between cells. Soft by ~0.09 of a pitch (≈0.5 px at 6),
    // which is antialiasing, not a gradient.
    float segK   = mix(smoothstep(-0.02, 0.09, cf)
                 * (1.0 - smoothstep(ink - 0.09, ink, cf)), 1.0, solid);
    // Lit iff the cell centre is inside the envelope. Half-pixel soft edge.
    float inBar  = 1.0 - smoothstep(bhPx - 0.5, bhPx + 0.5, cellC);

    // The REFLECTION. Below the spine the same field is dimmer and fades
    // with distance from the seam — references 18, 19 and 20 all show the
    // lower half as a reflection off a floor rather than as a second meter,
    // and it is what stops the mirrored shape reading as a graph.
    float below  = step(cy, uv.y);
    float refl   = mix(1.0,
                       segCfg.z * (1.0 - 0.45 * clamp(dy, 0.0, 1.0)),
                       below);

    // ── colour · THE FREQUENCY RAMP, plus a hot cap and a magma peak ────
    //                                                          TRK-3778
    // The body's hue now comes from WHERE the column sits on the frequency
    // axis, off Theme.spectrumRamp — ten palette stops, two arcs and one
    // deliberate hard step so nothing lands in periwinkle. See the token's
    // own block in Theme.qml for the measurement that fixes the stops.
    //
    // ⚠ THIS SUPERSEDES THE 2026-09-02 "pal color / tips magna" RULING AT
    // THE BODY AND KEEPS IT AT THE TIP, and both halves of that are
    // deliberate. Superseded: the field was ONE pale glacier and every one
    // of the owner's five new references spreads colour across frequency.
    // Kept: `cTip` is still magma[5] and it still marks what MATTERS — it
    // is now the PEAK-HOLD marker, the one thing on this surface that says
    // "this band just did something". A per-column ember tip could not
    // survive the ramp (it would drop orange into the cyan end and read as
    // a fault), but the ROLE survives intact, which is the part of the
    // ruling that was ever load-bearing.
    vec3 bodyCol = rampAt(cc);

    // THE HOT CAP: the topmost lit cell of a column burns toward white.
    // This is the old tip's job — "the reach of the hit" — done as HEAT
    // rather than as hue, so it works identically at both ends of the ramp
    // (a mix toward white is a tint, never a cross-wheel mix; rule 8 is
    // about hue and this changes none). Jittered per column off the same
    // hash as before, so no two neighbours cap identically.
    float capCell = floor(max(bhPx, 0.0) / pitch);
    float isCap   = step(abs(cellI - capCell), 0.5) * step(0.004, bh)
                  * (1.0 - solid);   // TRK-4212: a waveform has no cap cell
    // ── TRK-4209c · THE CAP STOPPED BLEACHING THE FIELD ─────────────────
    // Magnified a live capture rather than trusting the earlier guess: the
    // white dashes tracing the envelope are THIS, the hot cap, not the peak
    // markers. cBodyB is a near-white cream, and at 0.42 + up to 0.35 more
    // of jitter the top cell of every column was landing between 42% and
    // 77% of the way to white. Since a quiet column IS mostly its top cell,
    // most of the visible field was effectively white and the hue arc from
    // TRK-4205 could not be seen at all - which is exactly what the owner
    // was looking at when he said the visualiser was hard to see.
    // 0.16 + 0.14 keeps the cap READING AS THE HOT END of its own column
    // without turning it into a grey dash.
    float capJ    = 0.16 + tipCfg.y * 0.14 * h;
    vec3 colr = mix(bodyCol, mix(bodyCol, cBodyB.rgb, capJ), isCap);

    // THE PEAK MARKER: one cell, magma, floating at the level this band
    // reached and falling back on the CPU's decay. Drawn only ABOVE the
    // current cap — a marker sitting on the column is a marker saying
    // nothing. Reference 18's magenta caps over cyan bars are this idiom;
    // here it is the build's own accent doing it, which also keeps magma
    // on a surface the ramp would otherwise have taken it off entirely.
    float pkCell = floor(max(bpPx, 0.0) / pitch);
    float isPk   = step(abs(cellI - pkCell), 0.5)
                 * step(capCell + 0.5, pkCell)
                 * step(0.004, bp)
                 * (1.0 - solid);   // TRK-4212: no floating marker on a wave
    // ── TRK-4207 · THE PEAK MARKER CARRIES ITS OWN FREQUENCY'S HUE ──────
    // Owner sent five neon-visualiser references and asked for "distinct
    // visual zones" rather than "a uniform reddish-orange".
    //
    // TRK-4205 widened the ramp to a real hue arc, and the BASS end read
    // correctly as plum immediately. The mid and high field did NOT: it
    // came back grey-white. Measured rather than assumed — a capture of the
    // live bar was magnified and the white specks are these PEAK MARKERS,
    // not the column bodies. At low band energy the body is only a cell or
    // two tall, so the marker is most of what is on screen, and the marker
    // was `mix(cTip, white, 0.22)` — ONE colour, the same at every
    // frequency. The hue arc was being painted over by its own peak row.
    //
    // The marker now brightens the LOCAL ramp colour instead of replacing
    // it, so it still reads as "this band just did something" — the job
    // TRK-3778 gave it — while the field keeps its colour all the way
    // across. cTip is retained as a warm bias so the marker stays a
    // distinct object against the body rather than merely a brighter
    // version of it.
    // TRK-4209b: 0.42 -> 0.12. Measured on a live capture at the owner's own
    // 10% sink: at 0.42 the marker row was the brightest thing on the bar and
    // read GREY-WHITE, so the hue arc TRK-4205 installed was being painted
    // over by its own peaks and the field looked washed out rather than neon.
    // At 0.12 the marker is still the brightest cell in its column - it keeps
    // the job TRK-3778 gave it - but it now carries that band's own colour.
    // TRK-4209d: no white in the marker AT ALL. Measured after 4209b/c the
    // field was still only 43% saturated pixels, and the remaining desaturated
    // run was this row. The marker is now the band's own colour pushed toward
    // cTip (magma[5]) and lifted in value - brighter than its column, and
    // still the accent it was designed to be, but never grey.
    vec3 pkCol = min(vec3(1.0), mix(bodyCol, cTip.rgb, 0.55) * 1.35);
    colr = mix(colr, pkCol, isPk);

    // Presence is EARNED by level ("them peaking out"), the cell seam cuts
    // the segments, and the reflection dims the lower half. The resting
    // floor is 0.30 rather than 0.22 because this face now has its own
    // OPAQUE ground under it (BarSpectrum § THE GROUND) instead of the
    // wallpaper — there is nothing left to lose a dim column into.
    //
    // ── TRK-4202 · 0.30 → 0.46, THE THIRD AND LAST LEGIBILITY TERM ──────
    // Owner: "the music visulizer needs to be updated its hard to see we
    // need to be able to see it perfect and clearly as well".
    //
    // The other two terms were colour (Theme.spectrumRamp's bottom four
    // stops sat at 1.02–2.74 contrast against the bar's own ground) and
    // geometry (a column was 34% ink by area). This is BRIGHTNESS, and it
    // is the one that governs the QUIET cells specifically: `lv` is the
    // column's level, so a loud column was already arriving at alpha 1.0
    // and never had a problem. A quiet one arrived at 0.30 — and measured
    // on his live bar, the cells that actually occupy the field sit at
    // mean luminance ~0.10, which is where "hard to see" physically lives.
    //
    // The pair still sums to 1.0, so THE LOUD END IS UNCHANGED: a
    // full-scale column is exactly as bright as it has always been, and
    // the change is a compression of the dynamic range from 0.30–1.00 to
    // 0.46–1.00 rather than a gain. That matters, because a gain would
    // have clipped the peaks and flattened the very "them peaking out"
    // property this term exists to produce.
    //
    // ⚠ THIS DOES NOT REINTRODUCE STUBS. The floor applies only where
    // `inBar` or `isPk` is already 1 — i.e. to cells the envelope has
    // ALREADY decided are lit. A silent column still has no lit cell to
    // apply it to and still collapses into the 1 px spine, which is the
    // "no floor, no stubs" ruling in the file header and is untouched.
    float a = body * segK * max(inBar, isPk) * (0.46 + 0.54 * lv) * refl;
    // BLEED (sw-bar-1211): white fades UP each column, faint at its base to solid at the top; the crest cell is solid white
    float fu = mix(0.14, 1.0, pow(clamp(dyPx / max(bhPx, 1.0), 0.0, 1.0), 1.15));
    a *= mix(1.0, fu, inBar * (1.0 - isPk));
    a = max(a, isCap * body * segK * refl);

    // ── the halo · light continuing past the tip ───────────────────────
    // Tight (-20) and mostly glacier — the warm halo follows only the
    // ember columns. At -9 it filled the gaps and read as an orange wash,
    // the exact defect TRK-3478 spent a night removing from this bar.
    float over = max(0.0, dy - bh);
    // ── TRK-4211 · THE BEAT MOVES THE WAVE, IT DOES NOT FLASH THE LAMP ──
    // Was `1.0 + 2.2 * kick` — the halo TRIPLED in brightness on every kick.
    // Measured on the live bar, that is where "on off ... really quick" was
    // actually coming from: sampling the meter's own band 14 times showed it
    // jumping from 2.2% lit to 39% and straight back, while the column
    // HEIGHTS barely moved. The field was not dancing, it was being strobed
    // by a lamp wired to the kick drum.
    //
    // 2.2 -> 0.5 keeps a real accent on the downbeat — the glow still swells
    // by half again, which reads clearly — but the beat is now carried by
    // the wave's SHAPE, which is what the owner's soundwave reference shows
    // and what he asked for: to "see it as it goes to the beat".
    float halo = exp(-over * 20.0) * lv * cfg.w * (1.0 + 0.5 * kick)
               * (0.55 + 0.45 * body) * step(0.004, bh) * refl;
    // The halo is the COLUMN'S OWN colour lifted toward the pale, so the
    // bloom belongs to the band that made it. It deliberately ignores the
    // cell seam: the segments are the instrument, the glow is the light
    // coming off it, and light does not have gaps in it.
    vec3 haloCol = mix(bodyCol, cBodyB.rgb, 0.45);
    colr = colr * a + haloCol * halo;
    a += halo;

    // ── the spine · the flat line the field rests on ────────────────────
    // glacier[4] in its one legal role, breathing faintly with the pulse.
    // The FLOOR the reflection comes off. References 18 and 20 both put
    // their brightest light exactly on the seam — that is the line the
    // lower half is reflecting in, and without it the mirror reads as a
    // second meter pointing down. Two terms: the 1 px hairline itself, and
    // a wide soft glow that carries the loud end of the field.
    float spinePx = abs(uv.y - cy) * size.y;

    // ══ THE AXIS GATE · TRK-3816 ═══════════════════════════════════════
    // Owner, 2026-09-07, unprompted: "there like a line that goes from one
    // side all the way to the other side directly in the middle of it what
    // is that". ⚠ HE ASKED WHAT IT WAS, WHICH IS THE TELL — a structural
    // element a user has to ask about is reading as an artefact, not as
    // design.
    //
    // It was the spine, and it was drawn EXACTLY as written: every term
    // above depends on `spinePx`, `music.y` and `live`, and NOT ONE OF THEM
    // DEPENDS ON THE COLUMN'S OWN LEVEL. So it painted at full strength
    // across all 1920 columns whether or not a column had any signal, and
    // the single pixels joined into an unbroken rule. Measured on his live
    // bar with music playing, before this gate: the lit fraction at the
    // spine row was 0.986 and the longest unbroken run 1691 px, 0.881 of
    // the width — and IDENTICAL ON ALL SIX FRAMES, which is the proof that
    // it was not tracking the music at all (scripts/measure-spine.py).
    //
    // ⚠ AND IT IS NOT THE TRK-3809 WASH COMING BACK. That was the ribbons'
    // unbounded bloom summing across ±0.36 of the height, and it is gone.
    // This is a single hard 1 px line at one y from an unrelated cause.
    //
    // ══ WHY GATING IT COMPLETES "no floor, no stubs" RATHER THAN BREAKING IT
    // The file header says a quiet column "collapses into the 1 px spine",
    // and that ruling was about not drawing STUBS standing above the axis.
    // But a 1 px line under every silent column IS a floor — a floor lying
    // down instead of standing up, drawn the full width of the bar. Letting
    // a silent column reach actual zero is the same ruling carried to its
    // end, not a reversal of it.
    //
    // What the spine is FOR survives intact: it is the floor the reflection
    // comes off, the thing that stops the mirrored lower half reading as a
    // second meter pointing down. That job only exists where there is a
    // field to mirror. Where there is nothing to mirror there is no axis to
    // draw.
    //
    // ⚠ THE NEIGHBOUR TAPS ARE WHAT STOP IT BECOMING A DASHED LINE, and a
    // dashed rule would be worse than a solid one — it would read as a
    // fault rather than as an artefact. Gating strictly per column would
    // break the spine wherever one quiet band sat between two loud ones. So
    // the gate reads the PEAK-HOLD row (which the CPU already decays over
    // ~0.9 s, giving temporal smoothing for free and no new state) at this
    // column and at ±2.5 columns, and takes the max: single-column gaps are
    // bridged, and only genuinely dead stretches of the spectrum go dark.
    // Two extra texture fetches, on a surface whose fill-rate test moved
    // under one point for a 2x change.
    float pkL = specRow(clamp(cc - 1.5 / NC, 0.0, 1.0), 1);
    float pkR = specRow(clamp(cc + 1.5 / NC, 0.0, 1.0), 1);
    // ⚠ THE FIRST CUT OF THIS GATE DID NOTHING, AND THE NUMBER IS WHY IT IS
    // WRITTEN DOWN. It read the peak-hold row alone through
    // `smoothstep(0.0, 0.04, …)`, on the reasoning that the axis should be
    // present wherever a band is doing ANYTHING. But the peak row is CPU-
    // decayed over ~0.9 s, so on a dense track essentially every band clears
    // 0.04 at some point inside that window: the gate evaluated to ~1
    // everywhere and the rule stayed. Measured on his live bar before and
    // after, lit fraction at the spine row 0.913 → 0.913, median excess over
    // the ground 69.0 → 70.2. A gate that runs and changes nothing.
    //
    // So it leans on the INSTANTANEOUS level and uses the peak only as a
    // smoother, at 55%, to stop a column blinking between frames. The knee
    // is a real threshold rather than a floor-guard: a band must be audibly
    // doing something to earn an axis under it.
    float axisRaw = max(lv, 0.55 * max(pk, shape(max(pkL, pkR)) * live));
    float axis = smoothstep(0.03, 0.28, axisRaw);

    float spine = (1.0 - smoothstep(0.5, 1.6, spinePx))
                * (0.34 + 0.30 * music.y) * 0.6 * live * axis;
    // ⚠ THE GLOW IS CUT OFF, AND THAT IS THE POINT ───────── TRK-3809
    // This was `exp(-spinePx / 7.0)` and nothing else: an exponential with
    // no cutoff, which is the same shape as the ribbon bloom removed above
    // and therefore the same class of defect — a soft falloff with no end
    // is a FULL-SURFACE element, however faint any one row of it is. It
    // lifted the whole middle of the face rather than lighting the spine.
    // Now: a tighter decay (4.5 px, so the visible glow is half as tall)
    // multiplied by a smoothstep that reaches EXACTLY zero at 14 px. Past
    // 14 px of the spine this term contributes literally nothing, which is
    // a property that can be asserted rather than a number that is small.
    float floorGlow = exp(-spinePx / 4.5)
                    * (1.0 - smoothstep(9.0, 14.0, spinePx))
                    * (0.10 + 0.26 * music.w)
                    // TRK-4211: was `0.5 + 0.5 * kick` — the spine halved and
                    // doubled on every beat, the same strobe as the halo.
                    * (0.82 + 0.18 * kick) * live * axis;   // TRK-3816
    colr += cSpine.rgb * spine + mix(bodyCol, cBodyB.rgb, 0.3) * floorGlow;
    a += spine + floorGlow;

    // ── TRK-4209 · THE NEON WAVEFORM IS RETIRED. THE METER COMES BACK ───
    // TRK-4208 built a single glowing curve here on the owner's reference
    // and his brief ("make it clean and sharp like that"). It was built to
    // the ask. On 2026-09-16 he superseded it, looking at his own bar:
    // "i wanted a different visulizer i dont think this one goes with what
    // ive got going on" — then sent a reference of a SEGMENTED LED
    // EQUALIZER, stacked blocks over their own reflection, and said "like
    // this i guess just make sure it fits the theme with the look and all".
    //
    // THE IMPORTANT PART: that is the meter this file already draws. The
    // whole TRK-3778 cell field — `cellI`, `segK`, the ink fraction, the
    // peak-hold marker, the reflection gain — was never removed. TRK-4208
    // multiplied it by 0.18 and painted the curve on top of it, so what he
    // has been looking at is his own LED meter at a fifth of its alpha,
    // underneath a bright continuous line that traced the envelope and hid
    // the segmentation. Nothing new has to be invented to satisfy the new
    // reference; the damping and the curve simply come off.
    //
    // So this deletes the curve rather than re-weighting it. A curve at any
    // weight is the thing he said does not fit, and leaving a faint one
    // would reintroduce exactly the continuous wash the TRK-3809 note
    // fifty lines up spent a whole investigation removing.
    //
    // The plumbing TRK-4208 was careful to preserve is still untouched by
    // this change too: same `spec` texture, same `live`, same `kick` off
    // Beat's PLL. Only the final composite moved.
    //
    // ⚠ `colr` and `a` now stand at full strength, which is what they were
    // built and measured for at TRK-4202/TRK-3778 — the gap and ink ratios
    // that put a column at 64% ink were solved against an UNDAMPED field.
    // Those measurements only describe the surface again now.

    // VISUALIZER STRENGTH: the same picture, seen more. Premultiplied colour and coverage scale together;
    // the colour keeps its hue when it would overflow (rescaled, never clipped per channel).
    colr *= viz.x;
    float vm = max(colr.r, max(colr.g, colr.b));
    if (vm > 1.0) colr /= vm;
    a = min(a * viz.x, 1.0);
    colr = min(colr, vec3(a));
    a = clamp(a, 0.0, 1.0);
    fragColor = vec4(colr, a) * qt_Opacity;
}
