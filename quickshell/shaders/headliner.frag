#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence: see LICENSE
// Nyxus Suxyn — STARLIGHT HEADLINER. The Rolls-Royce fibre ceiling, as points.
//
// The owner's commission, 2026-08-17, verbatim and in his own priority order —
// and the order is a SPECIFICATION, not a preference. Where two of these fight,
// the earlier one wins:
//
//   1. NO BLOOM, NO DIFFRACTION SPIKES. "The current starfield has both, which
//      is a camera look. Points are sub-pixel-hard."
//   2. SPARSE AND IRREGULAR. "Scattered points with a lot of dark between them,
//      not a dense field."
//   3. GROUND IS VOID — "truly black in the gaps, not near-black."
//   4. HIGH PEAK BRIGHTNESS, SMALL AREA. "Fewer stars, each near-white."
//
// ── WHY THIS IS A NEW FILE AND NOT AN EDIT TO starlight.frag ─────────────────
// `starlight.frag` is the OPPOSITE shader and says so in its own header: "a
// tight gaussian CORE + a wider dim HALO windowed to its cell, faint capped
// diffraction spikes … a one-texel chromatic fringe at the spike tips, and a
// rare burst." Every one of those is property 1 inverted. It is not a shader
// with the bloom turned up; bloom and spikes are what it is FOR. So this is a
// second, much smaller surface, and `starlight.frag` is left byte-identical —
// the owner may still want the photographic sky, and `sky_mode` keeps all
// three reachable.
//
// ── HOW EACH PROPERTY IS SATISFIED BY CONSTRUCTION, NOT BY TUNING ───────────
// This is the part that matters, because "no bloom" achieved by lowering a
// bloom constant is one edit away from bloom.
//
//   1. There is NO gaussian, NO exp(), NO blur tap and NO spike term anywhere
//      below. A point is `step()` on a radius: full brightness inside, exactly
//      0.0 outside. Its centre is SNAPPED TO A PIXEL CENTRE, so at the
//      reference gauge a point is exactly one device pixel and every one of
//      its eight neighbours is exactly 0.0 — not 10, not 4-pixels-of-ring.
//      Snapping is also what makes the hardness stable: an unsnapped
//      sub-pixel disc dims and brightens with where it happens to fall
//      between two pixel centres, which is a shimmer nobody asked for.
//   2. THREE independent lattices at incommensurate cell sizes (47 / 71 / 109
//      reference px), each ROTATED by its own angle before it is diced, each
//      thinned by its own occupancy hash, with the survivor jittered inside
//      its cell. Rotation is what stops the composite reading as a grid: three
//      aligned lattices are a moiré, three rotated ones are a scatter.
//      Occupancy is well under 1 in every layer, which is where "a lot of
//      dark between them" comes from — the dark is the DEFAULT, not a gap
//      left over between things.
//   3. The ground is not painted at all. `col` starts at vec3(0.0) and only
//      points ever add to it, so a pixel with no point in it leaves this
//      shader as exactly 0/0/0. There is no base, no vignette, no seam fade
//      and no dither. `_tokens.edges.ground` (#020506) is DELIBERATELY NOT
//      used here and the report says why: it measures luminance 4 on the
//      0-255 ruler, and the owner's acceptance target for this surface is
//      that the gaps measure 0.
//   4. Brightness is the only thing that varies between points; the RADIUS
//      never does. Small area is property 4's own words, so a brighter fibre
//      is brighter, not bigger — which is also the difference between a fibre
//      tip and a photograph of one.
//
// ── THE TWINKLE ─────────────────────────────────────────────────────────────
// Per point, from the point's OWN cell hash: its own phase and its own rate.
// No global time term multiplies the field, so there is nothing that can read
// as a synchronised pulse — "a global pulse reads as a flicker, not a
// headliner." Two sines at an irrational ratio (1.618) rather than one,
// because `starlight.frag`'s header already recorded the lesson that "a sine
// reads as clockwork within seconds"; two incommensurate sines never repeat.
// It is deliberately NOT value noise: noise costs four hashes and two mixes
// per octave for a signal the eye cannot tell from this one at these rates.
//
// AND IT IS FREE. Ablated on the 3060 at 2560x1600 over 200 timed draws: with
// both sines replaced by constants the pass measures 0.2038 ms, against
// 0.2038 ms with them — identical to four decimal places. That is not luck,
// it is the early-out: the sines sit BELOW `if (hit <= 0.0) return 0.0;`, so
// they run only for the ~0.02% of fragments that are actually inside a point.
// The twinkle costs nothing because almost nothing twinkles.
//
// Cost: there is no field to solve, so there is nothing to step and nothing
// to store. One draw call, one pass, no textures, no feedback buffers.
// Measured at 2560x1600 on the owner's 3060, the same instrument and the same
// surfaceless-EGL route as `_swirl_tiers._measured`: 0.2038 ms per frame, of
// which 0.0645 ms (32%) is the constant-colour write floor that any
// full-screen pass pays. `Swirl.qml`'s DISPLAY pass alone is 0.213 ms at the
// same size, and it sits on top of a ten-pass solve costing a further
// 0.258 ms per step across ~31 draws. Full breakdown in the brief.
//
// ── uRes.z IS NOT DECORATION ─────────────────────────────────────────────────
// The lattice is laid out in REFERENCE pixels (1080 tall) and the point radius
// is in DEVICE pixels. That is the resolution-free contract: a bigger screen
// spreads the same number of fibres further apart instead of multiplying them,
// and each one stays a hard point rather than growing a soft blob. A ceiling
// does not gain fibres when you sit closer to it.
//
// ── T-0053 · 4K OPTICS · 2026-12-21 ─────────────────────────────────────────
// The owner's field is kept: the five strata below are the same cells, the
// same occupancy, the same centres, the same brightness and the same twinkle.
// Three things are added, and each one is measured in the ticket, not claimed.
//
//   A. A ROUND POINT WHERE THE PANEL HAS THE PIXELS. At gauge 1 (1080p, 1200p,
//      1600p) a point is one whole device pixel and it still is: the same
//      step() on the same radius, so on those screens every point of the five
//      strata is the pixel it always was. At gauge 2 and up (4K) it drew pixel
//      blocks, counted on the shipped build at 3840x2400: 695 five-pixel
//      crosses, 530 three-by-three squares, 74 thirteen-pixel diamonds, and
//      the two middle sizes (1.00 and 1.16) came out identical. A block that
//      size is what reads as a blob on a big screen. There the point is now
//      the DISC it was always described as: diameter = gauge x its stratum's
//      size, the edge resolved over exactly one pixel of coverage. Coverage is
//      not glow. Nothing is lit beyond half a pixel outside the disc, there is
//      still no gaussian, no exp(), no blur tap and no spike, and the centre
//      is still snapped to a pixel centre, so the disc is symmetric and does
//      not shimmer. Each stratum now really has its own size at 4K.
//
//   B. A FAR FIELD. Two more strata behind the five, both DIM and both fine:
//      dust (pitch 13, half the gauge: one device pixel at 1080p and at 4K)
//      and knots (pitch 23). Neither is spread evenly. Each cell asks a slow
//      three-wave field where it sits on the screen, so the dust gathers into
//      broad drifts and thins to nothing, and the knots survive only on the
//      crests, as small loose clusters. That is property 2 kept, not spent:
//      the large scale is now irregular too, and the dark is still the
//      default. Dim is the depth cue here (brightness skewed LOW, the opposite
//      of the five), and the far field twinkles at half depth, so near reads
//      alive and far reads still. They are points like the others: the ground
//      between them is still exactly 0.0.
//
//   C. DISPERSION ON THE TWO NEAREST STRATA. Real starlight does not dim as
//      one colour: red and blue cross the air a moment apart. The nearest two
//      strata take the same two sines for red a little early and for blue a
//      little late (0.12 rad). Green is the commissioned expression, untouched
//      (measured: identical on every point's centre). The swing is bounded
//      by construction: red against blue moves by at most
//      twinkleDepth x sin(0.12) = 5.4% at depth 0.45, which takes #edf1ff from
//      a slightly icier white to neutral white and never past it. No yellow,
//      no cream, and no colour at all when the depth is 0.
//
// `uLook.w` IS THE UNDO. 0 (what every host sends today) is the field with A,
// B and C. 1 is the field exactly as it shipped before this ticket: five
// strata, the step() point at every gauge, one colour. It is a uniform the
// shader already had, so a host or a still press can ask for either without a
// second shader.
//
// WHAT THIS DOES NOT DO, and why: it does not dither. Dither belongs where a
// gradient is quantised, and this shader has no gradient; its ground is 0.0
// by the owner's property 3 and noise there would break exactly that. The
// plum gradient under the stars is drawn by plumkey.frag over the glass
// slab, which is where its banding has to be answered.
//
// COST, stated as far as it was measured: two more lattices, each stopped at
// its occupancy test for most fragments, and no hash-based noise (the drift is
// three sines per surviving cell). The 3060 figures above are the five-strata
// figures and were NOT re-taken for this change.
//
// Tune in the WebGL harness, then rebuild: bash shell/shaders/build.sh
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    vec4 uRes;    // x,y surface size in DEVICE px · z point gauge in px · w shooting stars: 0 none, else one event's seed (T-0126)
    vec4 uLook;   // x twinkleDepth · y density · z master · w 0 = 4K optics (T-0053), 1 = the field as first shipped
#ifdef NYX_ROUND_MASK
    vec4 uMask;   // the host's pane inside this item, 0..1: x y, then 1/w 1/h
#endif
};
#ifdef NYX_ROUND_MASK
layout(binding = 1) uniform sampler2D mask;   // the host's rounded rect (SkyBehind.qml)
#endif

// ─────────────────────────── PORTABLE BODY BELOW ───────────────────────────
// Everything above this line is the Qt flavour of GLSL (the #version, the
// std140 block, the layout qualifiers). Everything below is ordinary GLSL and
// is copied BYTE FOR BYTE by scripts/render-starlight-headliner.py, which
// swaps the header for a desktop-GL or WebGL2 one. That is why the still, the
// measurements, the live canvas in the brief and the desktop are all the same
// shader: only one of them is written by hand. The 2D headliner already lost a
// version to two copies of the same maths drifting apart (the cell-units bug
// in starlight.frag's header) — mechanical transformation is the fix.

// NEAR-WHITE, and it is a real token, not prose. accent.json _palette_fixed
// `text` = #edf1ff — the brightest published stop in this palette. "Invent no
// hex" is a standing rule here because five colours have shipped on this
// project while existing only in a sentence.
const vec3 FIBRE = vec3(0.929412, 0.945098, 1.0);   // #edf1ff

// The reference height the lattice is measured in.
const float REF_H = 1080.0;

float h11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float h21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// ONE LATTICE. `fc` is the fragment's device-pixel centre; `ca`/`sa` rotate it
// into this lattice's own frame; `invCS` is 1/(cell x scale) and `cellScale` is
// cell x scale, i.e. the cell pitch already converted to device px; `occ` is
// the occupancy and `seed` the lattice's identity.
//
// THE RECIPROCALS ARE PRE-DIVIDED IN main(), and that is a measured decision,
// not tidiness. Ablated at 2560x1600 on the 3060: two per-pixel divides per
// lattice and a full h22() jitter hash cost 0.072 ms of a 0.255 ms pass — 28%,
// the single largest term after the write floor, for a value that is only ever
// used to decide where inside a cell one point sits. Three divides moved into
// main() and the jitter re-derived from the occupancy hash that has ALREADY
// been paid for; the field is statistically the same and the arithmetic is
// most of the way to free.
//
// Only the cell the fragment is IN is examined — one cell, not a 3x3 ring —
// because the jitter keeps every centre at least 10% of a cell inside its own
// walls while the point itself is ~1 device px across. A footprint that cannot
// cross a cell wall cannot need its neighbours read, and that is the other
// half of why this costs what it costs.
// ── TRK-3490 · STRATA · owner 2026-08-30 ────────────────────────────────
// "make it more intense with the stars ... 3D in depth so looking at it will
// look as real as possible."
//
// `gaugeMul` is the depth cue, and it is the one this shader did not already
// have. Brightness varies per fibre (`bri`, below) and twinkle varies per
// fibre, but every point was the SAME SIZE, and size is what the eye reads as
// distance in a field of otherwise identical lights. Finer pitches now carry
// smaller points and coarser pitches larger ones, so the lattices stop being
// three interchangeable scatters and become near, middle and far.
//
// The hard point is untouched: still 1.0 inside and exactly 0.0 out, no
// gaussian, no halo, no spikes. That ruling is what makes this a fibre-optic
// headliner rather than a generic starfield, and adding glow to buy depth
// would trade the thing's identity for an effect.
//
// ── T-0053 · THE POINT, IN ONE PLACE ──────────────────────────────────────
// `e` is the fragment's offset from the point's snapped centre and `d` the
// point's diameter in device px (never under 1). `hard` is 1.0 at gauge 1 and
// in the shipped field (`uLook.w` = 1): the commissioned step(), the same
// expression on the same radius, so one pixel is one pixel and its eight
// neighbours are exactly 0.0. Otherwise the point is the disc of diameter `d`
// with one pixel of coverage at its edge: 1.0 at the centre for every d >= 1,
// 0.0 from half a pixel outside the disc. A disc of d = 1 is one pixel by
// this rule too, which is why the dust needs no case of its own. The sqrt is
// paid only by a fragment that is inside the footprint.
float pointHit(vec2 e, float d, float hard) {
    float dd = dot(e, e);
    if (hard > 0.5) {
        float r = d - 0.5;
        return step(dd, r * r);
    }
    float edge = 0.5 * d + 0.5;
    if (dd >= edge * edge) return 0.0;
    return min(edge - sqrt(dd), 1.0);
}

// `chroma` is the dispersion in radians (0.0 for the three far strata and in
// the shipped field): see C in the header. Returns the point's light per
// channel; green is always the commissioned value.
vec3 lattice(vec2 fc, float ca, float sa, float invCS, float cellScale,
             float occ, float seed, float gauge, float t, float twinkleDepth,
             float gaugeMul, float hard, float chroma) {
    // fragment position in this lattice's own frame, diced into cells
    vec2 pr = vec2(ca * fc.x - sa * fc.y, sa * fc.x + ca * fc.y);
    vec2 gi = floor(pr * invCS);

    // does this cell carry a fibre at all?
    float occHash = h21(gi + seed);
    if (occHash >= occ) return vec3(0.0);

    // where in the cell? 0.10..0.90 of the cell keeps the centre clear of the
    // walls at every cell size used here. The two multipliers are large and
    // mutually prime enough that x and y decorrelate across the ~500 cells a
    // lattice actually has; `occHash` is already in hand, so this is two
    // multiplies and a fract instead of a second hash.
    vec2 j = fract(vec2(occHash * 137.13, occHash * 289.71));
    vec2 cr = (gi + 0.10 + 0.80 * j) * cellScale;
    // back out of the rotation, then SNAP to a pixel centre — see the header.
    vec2 cd = floor(vec2(ca * cr.x + sa * cr.y, -sa * cr.x + ca * cr.y)) + 0.5;

    // Hard point. No gaussian, no halo, no spikes: 1.0 inside, exactly 0.0
    // out. Compared as a SQUARED distance because the radius is a constant
    // the caller already has — measured 0.2140 -> 0.2038 ms at 2560x1600, a
    // 5% saving for a sqrt whose value is never used for anything but this
    // comparison.
    // T-0053: the same radius and the same step() wherever `hard` is set; the
    // disc with a resolved edge at gauge 2 and up. See pointHit().
    vec2 e = fc - cd;
    float hit = pointHit(e, max(gauge * gaugeMul, 1.0), hard);
    if (hit <= 0.0) return vec3(0.0);

    // ── PER-FIBRE IDENTITY, AND WHY IT IS THREE HASHES AND NOT ONE CHAIN ────
    // Everything below this line runs only for a fragment that is actually
    // INSIDE a point — about 0.02% of them — so it is free, which is what the
    // ablation measured: replacing both sines with constants moved the pass
    // by 0.001 ms. That is the budget in which to buy independence.
    //
    // The first cut chained h11() off one float for all three. Over 100
    // frames its max pairwise correlation was exactly +1.0000, which looked
    // like a hash-resolution collision, so it was changed to three
    // independent 2D hashes of the CELL INDEX.
    //
    // ⚠ AND THE NUMBER BARELY MOVED: +1.0000 -> +0.9998 max, +0.0011 ->
    // +0.0015 mean. Recorded that way ON PURPOSE rather than quietly kept as
    // an improvement, because "a fix must measure the thing it claims to
    // improve, before and after" and this one did not improve it. What the
    // run actually taught is that PAIRWISE CORRELATION IS THE WRONG METRIC:
    // over a 4 s window any population of sinusoids drawn from one frequency
    // family throws up near-parallel pairs, so p99 sits near +0.93 whatever
    // the hashing does. The metric that answers the owner's real concern —
    // "a global pulse reads as a flicker" — is the standard deviation of the
    // FIELD MEAN over time: measured 1.066 against 1.077 expected of 890
    // independent points, where a global pulse would put it at ~32. The
    // change is kept because deriving three values from three hashes of the
    // cell is better founded than chaining them off one scalar, not because
    // it moved a number.
    float id = h21(gi * 7.31 + seed + 1.7);
    // skewed high: property 4 is "each near-white", so the population sits in
    // the top third of the range and the floor is a depth cue, not a tier.
    float bri = 0.62 + 0.38 * (1.0 - id * id);

    // period 1.16 s .. 3.93 s. Slow enough to read as breathing rather than
    // flicker, fast enough that a point visibly moves inside one second —
    // which is what "sub-second variation per point" asks for.
    float rate = 1.60 + 3.80 * h21(gi * 1.93 + seed + 4.1);
    float phase = 6.28318 * h21(gi * 3.77 + seed + 8.7);
    float a = 0.5 + 0.5 * sin(t * rate + phase);
    float b = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3);
    float tw = 1.0 - twinkleDepth * (0.65 * a + 0.35 * b);

    // T-0053 C: green is `bri * tw`, the line this function always returned.
    // Red and blue are the same two sines a little early and a little late,
    // and only where the caller asks (the two nearest strata). Still below
    // the `hit` early-out, so it is paid by the fragments inside a point only.
    vec3 light = vec3(bri * tw);
    if (chroma > 0.0) {
        float ar = 0.5 + 0.5 * sin(t * rate + phase - chroma);
        float br = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3 - chroma);
        float ab = 0.5 + 0.5 * sin(t * rate + phase + chroma);
        float bb = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3 + chroma);
        light.r = bri * (1.0 - twinkleDepth * (0.65 * ar + 0.35 * br));
        light.b = bri * (1.0 - twinkleDepth * (0.65 * ab + 0.35 * bb));
    }
    return light * hit;
}

// ── T-0053 B · THE FAR FIELD ──────────────────────────────────────────────
// One stratum of it: the same lattice idea (rotated, diced, thinned, jittered,
// snapped, a point and nothing else), with two differences.
//
// 1. THE OCCUPANCY IS NOT THE SAME EVERYWHERE. A cell that passes the plain
//    test then asks `drift` where it sits. The answer is taken at the CELL's
//    middle, in reference units from the middle of the screen, so every
//    fragment of a cell gets the same answer (a cell cannot be half kept) and
//    the drifts are the same picture at 1080p and at 4K. `drift` is three slow
//    sines at headings that do not line up: no hash, no texture, and smooth by
//    construction. `knot` = 0 keeps the square of it, a broad drift that falls
//    to almost nothing in the troughs; `knot` = 1 keeps only the crests, which
//    is what makes small loose clusters instead of an even sprinkle.
// 2. DIM IS THE DEPTH CUE. Brightness runs `lo`..`hi` and is skewed LOW (the
//    five near strata are skewed high), and the twinkle is at half depth.
//
// The jitter has its own two hashes here, and that is not waste: a survivor's
// occupancy hash is confined to the small range that let it survive, so the
// trick lattice() uses (jitter from the occupancy hash) would push every
// point toward one side of its cell. They are paid by surviving cells only.
float farField(vec2 fc, float ca, float sa, float invCS, float cellScale,
               float occ, float seed, float gauge, float t, float twinkleDepth,
               float gaugeMul, float hard, vec2 mid, float invH,
               vec4 wa, vec4 wb, vec3 wp, float knot, float lo, float hi) {
    vec2 pr = vec2(ca * fc.x - sa * fc.y, sa * fc.x + ca * fc.y);
    vec2 gi = floor(pr * invCS);

    float occHash = h21(gi + seed);
    if (occHash >= occ) return 0.0;

    // this cell's middle, out of the rotation, in screen heights from the middle
    vec2 cc = (gi + 0.5) * cellScale;
    vec2 q = (vec2(ca * cc.x + sa * cc.y, -sa * cc.x + ca * cc.y) - mid) * invH;
    float drift = 0.5 + 0.20 * sin(dot(q, wa.xy) + wp.x)
                      + 0.17 * sin(dot(q, wa.zw) + wp.y)
                      + 0.13 * sin(dot(q, wb.xy) + wp.z);
    drift = clamp(drift, 0.0, 1.0);
    float keep = mix(drift * drift, smoothstep(0.62, 0.86, drift), knot);
    if (occHash >= occ * keep) return 0.0;

    vec2 j = vec2(h21(gi * 2.71 + seed + 11.3), h21(gi * 5.13 + seed + 23.9));
    vec2 cr = (gi + 0.10 + 0.80 * j) * cellScale;
    vec2 cd = floor(vec2(ca * cr.x + sa * cr.y, -sa * cr.x + ca * cr.y)) + 0.5;

    float hit = pointHit(fc - cd, max(gauge * gaugeMul, 1.0), hard);
    if (hit <= 0.0) return 0.0;

    float id = h21(gi * 7.31 + seed + 1.7);
    float bri = lo + (hi - lo) * id * id;
    float rate = 1.60 + 3.80 * h21(gi * 1.93 + seed + 4.1);
    float phase = 6.28318 * h21(gi * 3.77 + seed + 8.7);
    float a = 0.5 + 0.5 * sin(t * rate + phase);
    float b = 0.5 + 0.5 * sin(t * rate * 1.618034 + phase * 2.3);
    return bri * (1.0 - 0.5 * twinkleDepth * (0.65 * a + 0.35 * b)) * hit;
}

// ── T-0126 · SHOOTING STARS ───────────────────────────────────────────────
// The three colours a star may wear: on the collar of a close head, at the tip
// of its needle and at the cool end of its wake. Each is a published stop of
// accent.json `_palette_fixed`; white is FIBRE, as it is for every point above.
// T-0190 (the 2.0 look: black, the wine, white; no icy blue and no pink): the cold one is the palette's own
// white now and the plum one is the mark's wine. The gold is warm light and stays. The names are kept.
const vec3 M_ICE  = vec3(0.929412, 0.945098, 1.0);        // #edf1ff  text
const vec3 M_GOLD = vec3(0.847059, 0.643137, 0.392157);   // #d8a464  gold_glow
const vec3 M_PLUM = vec3(0.682353, 0.125490, 0.423529);   // #ae206c  plum

// Seconds. Every light of an event is exactly 0.0 from here on; the longest
// case adds up to 6.57 s (see shootingStars()).
const float EVENT_END = 7.0;

// One number of an event. `k` is which star of it (0 the first, 1 the one
// that follows), `i` which of that star's numbers.
float mh(float seed, float k, float i) { return h21(vec2(seed + 19.19 * k, 5.3 + 7.7 * i + 41.3 * k)); }

// far · mid · close
float pick3(float cls, float a, float b, float c) { return cls < 0.5 ? a : (cls < 1.5 ? b : c); }

// How hard a star burns at `u` of its path: lit over the first 8%, then out
// by the end. Exactly 0.0 at 0 and from 1 on.
float burn(float u) {
    float up = clamp(u / 0.08, 0.0, 1.0);
    float dn = clamp((u - 0.58) / 0.42, 0.0, 1.0);
    return up * (1.0 - dn * dn);
}

// ── THE WAKE: DIAMOND DUST, BY THE RULES A DIAMOND SPARKLES BY ─────────────
// The brief (T-0126): a wake that shines the way a diamond does, hundreds of
// stones set tight together, by the real optics of a diamond's sparkle.
// A cut stone does three things in a moving light. Each is modelled here; none
// is a timer made to look like it.
//
//   BRILLIANCE     A facet is a mirror. It returns the light to the eye only
//                  when its normal lies on the half-vector between the light
//                  and the eye (the law of reflection): dark, white for an
//                  instant, dark. The light is the star's head, the eye looks
//                  straight at the screen, each stone has a normal of its own.
//   SCINTILLATION  The flashes come from motion. Each stone spins about an
//                  axis of its own at a rate of its own, and the head moves, so
//                  its facets and the half-vector sweep past each other. There
//                  is no flicker clock: a stone lying so that none of its
//                  facets comes round to the light never flashes.
//   FIRE           Diamond bends blue more than red (index 2.407 at 687 nm,
//                  2.451 at 431 nm), so the colours of one flash leave the
//                  stone at slightly different angles. Red is given the flash
//                  DISP radians of spin early and blue DISP late: a flash
//                  opens red, is white while the three overlap, closes blue.
//                  DISP is chosen by eye, not derived from the two indices.
//
// It is an approximation for one pass at frame rate: the crown's facets as
// mirrors, one bounce, no ray through the stone.
const float DISP = 0.085;

// ONE RING OF A CROWN. `n` facets set evenly round the stone's axis, each tilted
// from it by the angle whose cosine and sine are `ca` and `sa`. `th` is how far
// the stone has spun past the half-vector, `cb` and `sb` the cosine and sine of
// the angle between the stone's axis and the half-vector. Of the `n` facets only
// the one nearest the half-vector can flash, and the mod() picks it. Returns the
// cosine between that facet's normal and the half-vector, per channel.
vec3 ring(float ca, float sa, float n, float th, float cb, float sb) {
    float w = 6.28318 / n;
    return ca * cb + sa * sb * cos(mod(th + 0.5 * w, w) - 0.5 * w + vec3(-DISP, 0.0, DISP));
}

// A STONE's flash, per channel, 0..1. `gi` is what the stone is hashed from,
// `age` seconds since the wake reached it, `hv` the unit half-vector between
// the head and the eye at the stone.
//
// The stone is the crown of a round brilliant, the 33 facets that face the eye:
// the table, 8 stars at 21 degrees, 8 mains at 34.5 and 16 upper halves at 42,
// the angles of the standard cut. It has an axis of its own (through the table,
// anywhere within 81 degrees of the eye) and spins about it at a rate of its
// own, so facet after facet comes round to the light. Whichever facet lies
// nearest the half-vector decides the flash: its cosine to the 128th, by
// squaring, which is about 6 degrees to half. Three tenths of every flash is
// returned white whatever the channel (the brilliance); the rest keeps the
// colour the dispersion gave it (the fire).
vec3 glint(vec2 gi, float sd, float age, vec3 hv) {
    float za = 0.15 + 0.85 * h21(gi + sd + 5.5);
    float ra = sqrt(1.0 - za * za);
    float aa = 6.28318 * h21(gi * 1.37 + sd + 3.3);
    vec3 e1 = vec3(-sin(aa), cos(aa), 0.0);
    vec3 ax = vec3(ra * e1.y, -ra * e1.x, za);
    float cb = dot(ax, hv);
    float sb = sqrt(max(1.0 - cb * cb, 0.0));
    float th = age * (4.0 + 22.0 * h21(gi * 1.93 + sd + 4.1)) + 6.28318 * h21(gi * 2.71 + sd + 11.3)
               - atan(dot(hv, cross(ax, e1)), dot(hv, e1));
    vec3 d = max(vec3(cb), ring(0.93358, 0.35837, 8.0, th + 0.392699, cb, sb));
    d = max(d, ring(0.82413, 0.56641, 8.0, th, cb, sb));
    d = max(d, ring(0.74314, 0.66913, 16.0, th + 0.196350, cb, sb));
    d = max(d, 0.0);
    d *= d; d *= d; d *= d; d *= d; d *= d; d *= d; d *= d;
    return mix(d, vec3(max(d.r, max(d.g, d.b))), 0.30);
}

// The half-vector at a stone `along` px behind the head and `across` px off the
// path, with the head `up` px above the wake.
vec3 halfway(float along, float across, float up) {
    return normalize(normalize(vec3(along, -across, up)) + vec3(0.0, 0.0, 1.0));
}

// THE DUST. EVERY DEVICE PIXEL OF THE WAKE IS A STONE of its own: one pixel in
// size by construction, and no gap between it and the next (a jeweller's pave).
// `a` is the pixel's place along the path and `x` across it, in device px.
//
// The ribbon has a shape and the shape has no scatter in it. It is a point at
// the head, because the wake reaches a pixel off the axis a moment after the
// head has passed (`spread`, device px a second). Its half-width is W, closing
// to nothing as that part of the wake ages (1 - q * q), so the tail is a point
// too. Across it the light is a dome, full on the axis and 0.0 at the edge.
// A stone is dark or it is flashing: the steady share it gives is 0.04 to 0.08
// of the light, enough to keep the ribbon whole and no more. There is no glow
// under the stones. Along it the light falls with age, and it
// is exactly 0.0 from `life` seconds after the head passed.
vec3 dust(vec2 fc, float a, float x, float len, float aH, float W, float life, float spread,
          float tm, float dur, float peak, float gauge, vec3 tint, float sd) {
    if (a <= 0.0 || a >= len) return vec3(0.0);
    float age0 = tm - dur * a / len;
    if (age0 <= 0.0 || age0 >= life) return vec3(0.0);
    float q = age0 / life;
    float lat = 1.0 - abs(x) / (W * (1.0 - q * q));
    if (lat <= 0.0) return vec3(0.0);
    float age = age0 - abs(x) / spread;
    if (age <= 0.0) return vec3(0.0);

    vec2 gi = floor(fc);
    vec3 g = glint(gi, sd, age, halfway(aH - a, x, 8.0 * gauge));
    g = max(g, vec3(0.9 * clamp(1.0 - age / 0.040, 0.0, 1.0))); // the head itself going by: 40 ms of white
    vec3 body = mix(FIBRE, tint, 0.6 * q) * (0.04 + 0.04 * h21(gi * 7.31 + sd + 1.7));
    return (body + FIBRE * (1.45 * g)) * (lat * (2.0 - lat) * burn(a / len) * peak * (1.0 - q));
}

// THE BRILLIANTS: the larger stones set in the dust. The path's own frame is
// diced into cells of `cs`, as lattice() dices the screen: a cell holds one or
// none, jittered, snapped to a pixel centre, a point and nothing else. Where
// the panel has the pixels the point is a disc of 0.8 of the gauge, which at 4K
// is a lit pixel with four dim neighbours. They follow the same optics and stay
// inside the ribbon's shape.
vec3 brilliants(vec2 fc, vec2 p0, vec2 dir, vec2 nrm, float len, float bow, float a, float x, float aH,
                float cs, float W, float dpt, float hard, float occ, float life, float spread,
                float tm, float dur, float peak, float gauge, float sd) {
    vec2 gi = floor(vec2(a / cs, x / cs + 0.5));
    if (h21(gi + sd) >= occ) return vec3(0.0);
    vec2 j = vec2(h21(gi * 2.71 + sd + 11.3), h21(gi * 5.13 + sd + 23.9));
    float sa = (gi.x + 0.25 + 0.50 * j.x) * cs;
    if (sa <= 0.0 || sa >= len) return vec3(0.0);
    float sx = (gi.y - 0.25 + 0.50 * j.y) * cs;
    float age0 = tm - dur * sa / len;
    if (age0 <= 0.0 || age0 >= life) return vec3(0.0);
    float q = age0 / life;
    float lat = 1.0 - abs(sx) / (W * (1.0 - q * q));
    if (lat <= 0.0) return vec3(0.0);
    float age = age0 - abs(sx) / spread;
    if (age <= 0.0) return vec3(0.0);

    vec2 cd = floor(p0 + dir * sa + nrm * (sx + bow * sa * (1.0 - sa / len))) + 0.5;
    float hit = pointHit(fc - cd, dpt, hard);
    if (hit <= 0.0) return vec3(0.0);
    vec3 g = glint(gi, sd, age, halfway(aH - sa, sx, 8.0 * gauge));
    return FIBRE * (0.15 + 3.0 * g) * (hit * lat * (2.0 - lat) * burn(sa / len) * peak * (1.0 - q));
}

// ONE SHOOTING STAR. `tm` is seconds since it lit (it is nothing before),
// `cls` its depth: 0 far, 1 mid, 2 close. Everything else about it comes from
// the event's seed: where the middle of its path is, its heading, how long the
// path is, how long the crossing takes, how much the path bows, its colour.
vec3 meteor(vec2 fc, vec2 res, float gauge, float hard, float seed, float k, float cls, float tm) {
    if (tm <= 0.0) return vec3(0.0);
    float len = res.y * mix(pick3(cls, 0.09, 0.20, 0.48), pick3(cls, 0.20, 0.40, 0.90), mh(seed, k, 2.0));
    // Slow enough to watch (Owner, on the first live build): a far one crosses in
    // 0.45 to 0.8 s, a mid one in 0.9 to 1.5 s, a close one in 1.6 to 2.6 s.
    float dur = mix(pick3(cls, 0.45, 0.90, 1.60), pick3(cls, 0.80, 1.50, 2.60), mh(seed, k, 3.0));
    // Heading, in radians below the horizontal: -15 to 80 degrees, to the left
    // or to the right. The one that follows takes the first one's number moved
    // on by a quarter to three quarters of the range, so it is never parallel.
    float hth = mh(seed, 0.0, 5.0);
    if (k > 0.5) hth = fract(hth + 0.25 + 0.50 * mh(seed, 1.0, 5.0));
    float th = mix(-0.26, 1.40, hth);
    vec2 dir = vec2((mh(seed, k, 4.0) < 0.5 ? -1.0 : 1.0) * cos(th), -sin(th));
    vec2 nrm = vec2(-dir.y, dir.x);
    vec2 p0 = vec2(res.x * (0.06 + 0.88 * mh(seed, k, 6.0)), res.y * (0.16 + 0.78 * mh(seed, k, 7.0))) - 0.5 * len * dir;
    float bow = 0.16 * (mh(seed, k, 8.0) - 0.5);          // the path's sagitta is bow / 4 of its length: 2% at most

    // The fragment in the path's frame, and out at once if it is not near it.
    vec2 d = fc - p0;
    float a = dot(d, dir);
    // The close one is NEAR: its ribbon is two and a half times the mid one's
    // width, its head, collar and needle larger, its stones brighter.
    float W = gauge * pick3(cls, 1.4, 3.6, 9.0);
    float pad = gauge * pick3(cls, 3.0, 3.0, 4.0) + 2.0;
    if (a < -pad || a > len + pad) return vec3(0.0);
    float x = dot(d, nrm) - bow * a * (1.0 - a / len);
    if (abs(x) > W + pad) return vec3(0.0);

    float peak = pick3(cls, 0.55, 0.92, 1.15);
    float ht = mh(seed, k, 9.0);
    vec3 tint = ht < 0.45 ? M_ICE : (ht < 0.80 ? M_GOLD : M_PLUM);
    vec3 light = vec3(0.0);

    float tau = tm / dur;
    if (tau < 1.0) {
        float E = burn(tau) * peak;
        float s = tau * len - a;                          // device px behind the head
        // The head: a disc with one pixel of coverage at its edge, as the
        // stars are. Over 1.0 at the heart, so it clips to white.
        float hd = max(gauge * pick3(cls, 0.5, 0.9, 2.2), 1.0);
        float dist = sqrt(s * s + x * x);
        float core = clamp(0.5 * hd + 0.5 - dist, 0.0, 1.0);
        light += FIBRE * (1.5 * E * core);
        // Close only: its colour, as a collar a few pixels wide round the head.
        if (cls > 1.5) {
            float c = clamp(1.0 - (dist - 0.5 * hd) / (2.5 * gauge + 1.0), 0.0, 1.0);
            light += tint * (0.65 * E * c * c * (1.0 - core));
        }
        // The needle behind the head: a line whose width runs down to nothing,
        // so its far end is under a pixel wide and dims by coverage alone.
        float ln = len * pick3(cls, 0.24, 0.09, 0.08) * clamp(tau * 5.0, 0.0, 1.0);
        if (s > 0.0 && s < ln) {
            float f = 1.0 - s / ln;
            float w = gauge * pick3(cls, 0.5, 0.7, 1.5) * f;
            light += mix(tint, FIBRE, f) * (clamp(0.5 * w + 0.5 - abs(x), 0.0, min(w, 1.0)) * f * E * 1.2);
        }
    }

    float life = pick3(cls, 1.20, 2.40, 3.20);            // seconds a part of the wake sparkles for
    float sd = 0.37 * seed + 211.0 * k;
    float aH = len * min(tau, 1.0);                       // where the head is, or where it went out
    float spread = 24.0 * gauge;                          // how fast the wake opens behind the head, device px a second
    light += dust(fc, a, x, len, aH, W, life, spread, tm, dur, peak, gauge, tint, sd);
    if (cls > 0.5)
        light += brilliants(fc, p0, dir, nrm, len, bow, a, x, aH, gauge * pick3(cls, 2.5, 2.5, 3.0), W,
                            max(gauge * pick3(cls, 0.8, 0.8, 1.2), 1.0), hard, pick3(cls, 0.0, 0.50, 0.66),
                            life, spread, tm, dur, peak, gauge, sd + 97.0);
    return light;
}

// AN EVENT: one shooting star, or one and a second a split second behind it at
// another heading and another depth. `t` is seconds since the event began.
// The longest it can run: 0.77 s before the second lights, 2.60 s for it to
// cross, 3.20 s for the wake behind it to go out.
vec3 shootingStars(vec2 fc, vec2 res, float gauge, float hard, float seed, float t) {
    if (t <= 0.0 || t >= EVENT_END) return vec3(0.0);
    float r0 = mh(seed, 0.0, 1.0);
    float c0 = r0 < 0.50 ? 0.0 : (r0 < 0.86 ? 1.0 : 2.0);
    vec3 m = meteor(fc, res, gauge, hard, seed, 0.0, c0, t);
    if (mh(seed, 0.0, 0.0) < 0.18) {
        float c1 = mod(c0 + (mh(seed, 1.0, 1.0) < 0.5 ? 1.0 : 2.0), 3.0);
        m += meteor(fc, res, gauge, hard, seed, 1.0, c1, t - 0.22 - 0.55 * mh(seed, 1.0, 0.0));
    }
    return m;
}

void main() {
    vec2 res = uRes.xy;
    vec2 fc = vec2(qt_TexCoord0.x, 1.0 - qt_TexCoord0.y) * res;
    float scale = res.y / REF_H;

    // The gauge in device px. floor(scale + 0.5) keeps a point one WHOLE pixel
    // at 1080p and 1600p and grows it only when the panel really has the
    // pixels to spare, so "small area" survives a 4K screen instead of being
    // a 1080p-only claim.
    float gauge = max(1.0, floor(scale + 0.5)) * max(0.25, uRes.z);

    float dens = clamp(uLook.y, 0.0, 2.0);
    float twd = clamp(uLook.x, 0.0, 1.0);
    // T-0126: below zero, `uRes.w` asks for the shooting stars as light alone
    // (see the end of main), so no stratum fires.
    if (uRes.w < 0.0) dens = 0.0;

    // THE GROUND IS NOT PAINTED. It is what is left when no lattice fires.
    //
    // Three lattices at 47 / 71 / 109 reference px. The pitches are pairwise
    // coprime-ish and the ROTATIONS are what matter: three aligned lattices
    // beat against each other into a visible moiré, three rotated ones read
    // as a scatter. Occupancy well under 1 in all three is where "a lot of
    // dark between them" comes from — the dark is the default state of a
    // cell, not a gap left between things.
    // TRK-3490 — FIVE strata, not three. Two more pitches (a fine far field
    // and a coarse near one) roughly double the population, and because each
    // now carries its own point size the field reads as depth rather than as
    // more of the same. Pitches stay pairwise coprime-ish and every rotation
    // is distinct, which is what keeps three-or-more lattices from beating
    // into a visible moire — the reason the original three were rotated at
    // all.
    float s0 = 31.0 * scale, s1 = 47.0 * scale, s2 = 71.0 * scale;
    float s3 = 109.0 * scale, s4 = 157.0 * scale;

    // T-0053. `shipped` is the undo (uLook.w = 1): five strata, the step()
    // point at every gauge, one colour. `hard` is that same step() point, and
    // it is also what gauge 1 gets, because one device pixel has no edge to
    // resolve. `chroma` is the dispersion of the two nearest strata.
    bool shipped = uLook.w >= 0.5;
    float hard = (shipped || gauge < 1.5) ? 1.0 : 0.0;
    float chroma = shipped ? 0.0 : 0.12;

    // The five commissioned strata: same cells, same order, same numbers. The
    // sum is per channel now, and its green is the float it always was.
    vec3 v = vec3(0.0);
    v += lattice(fc, 0.986286, 0.164990, 1.0 / s0, s0,
                 0.42 * dens, 907.0, gauge, uTime, twd, 0.74, hard, 0.0);
    v += lattice(fc, 1.000000, 0.000000, 1.0 / s1, s1,
                 0.50 * dens, 3.0, gauge, uTime, twd, 0.88, hard, 0.0);
    v += lattice(fc, 0.918313, 0.395856, 1.0 / s2, s2,
                 0.66 * dens, 61.0, gauge, uTime, twd, 1.00, hard, 0.0);
    v += lattice(fc, 0.611374, 0.791341, 1.0 / s3, s3,
                 0.82 * dens, 137.0, gauge, uTime, twd, 1.16, hard, chroma);
    v += lattice(fc, 0.325568, 0.945519, 1.0 / s4, s4,
                 0.90 * dens, 401.0, gauge, uTime, twd, 1.34, hard, chroma);

    // T-0053 B, the far field, added AFTER the five so that where it is dark
    // the sum above is untouched. Pitches 13 and 23 are coprime to each other
    // and to 31 / 47 / 71 / 109 / 157, and both rotations are new (52 and 104
    // degrees), for the reason the five are rotated at all. Occupancy is
    // capped under 1 whatever the density, so a crest can never fill every
    // cell and show the lattice.
    //   dust   half the gauge (one device px at 1080p AND at 4K), 0.07..0.24
    //   knots  0.62 of the gauge, 0.20..0.52, only on the crests of its drift
    if (!shipped) {
        float sd = 13.0 * scale, sk = 23.0 * scale;
        vec2 mid = 0.5 * res;
        float invH = 1.0 / res.y;
        v += vec3(farField(fc, 0.615661, 0.788011, 1.0 / sd, sd,
                           min(0.30 * dens, 0.62), 577.0, gauge, uTime, twd, 0.50, hard, mid, invH,
                           vec4(3.1, 1.9, -1.7, 4.3), vec4(5.9, -2.6, 0.0, 0.0), vec3(0.7, 2.9, 4.4),
                           0.0, 0.07, 0.24));
        v += vec3(farField(fc, -0.241922, 0.970296, 1.0 / sk, sk,
                           min(0.42 * dens, 0.62), 811.0, gauge, uTime, twd, 0.62, hard, mid, invH,
                           vec4(9.7, 5.3, -6.1, 11.9), vec4(14.3, -7.7, 0.0, 0.0), vec3(1.9, 5.1, 3.3),
                           1.0, 0.20, 0.52));
    }

    vec3 col = FIBRE * min(v, 1.0) * clamp(uLook.z, 0.0, 2.0);

    // T-0126. Only a host that sends a seed reaches this; at 0 the line above
    // is the whole picture, as it was.
    if (uRes.w != 0.0)
        col += shootingStars(fc, res, gauge, gauge < 1.5 ? 1.0 : 0.0, abs(uRes.w), uTime) * clamp(uLook.z, 0.0, 2.0);

    // Opaque. This surface IS the ground, so the void has to be this shader's
    // own black and not whatever happens to be underneath it — property 3 is
    // about what the eye receives, and a transparent "black" is a promise
    // about somebody else's pixels.
    fragColor = vec4(col * qt_Opacity, qt_Opacity);
    // T-0126: light alone covers nothing. Alpha 0 under premultiplied blending
    // adds this pass to the sky beneath it and leaves every other pixel alone.
    if (uRes.w < 0.0) fragColor.a = 0.0;
#ifdef NYX_ROUND_MASK
    // Built only into headliner.round.frag.qsb (shaders/build.sh). The plain build has no such line.
    // The mask's own alpha, so the corner's edge is smooth (the owner's choice, 12-18). The first version used
    // step(): every pixel the mask touched at all was kept whole, as the live layer it replaced had done, and
    // the corner had a hard stair-stepped edge. The colour is premultiplied, so one multiply fades both.
    fragColor *= texture(mask, (qt_TexCoord0 - uMask.xy) * uMask.zw).a;
#endif
}
