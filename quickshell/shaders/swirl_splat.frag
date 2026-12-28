#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2017 Pavel Dobryakov (WebGL-Fluid-Simulation), MIT licence: see LICENSE
// Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence: see LICENSE
// Nyxus Suxyn — swirl sim, SPLAT pass (stimulus in).
//
// Port of design/swirl-live.html FRAG.splat plus the JS that drives it:
// `_stroke` (line-subdivided so a fast swipe paints a continuous ribbon),
// `_dollop` (a click), `_mapSweep` (the signature colour ramp) and the ambient
// dye pulse.
//
// The reference issues one DRAW CALL per sub-splat — a 12-segment stroke is 12
// velocity blits and ~18 dye blits, all of them `target + gaussian*colour`.
// Addition is associative, so summing the same gaussians inside one fragment
// shader is not an approximation, it is the identical result in one pass. That
// is the only structural liberty this port takes with the splat stage, and it
// is why the stroke subdivision could be ported literally instead of being
// replaced by a 4-slot impulse ring.
//
// One instance of this shader runs on velocity (mode 0), one on dye (mode 1).
// Six stroke slots: 0 = pointer, 1–3 = ambient stirrers, 4–5 = intro emitters.
//
// ── NYX_OPEN_TOP · a second build of this same file ──────────────────────
// Everything between `#ifdef NYX_OPEN_TOP` and its `#endif` is compiled ONLY
// into the `.open.frag.qsb` variant (shaders/build.sh passes the macro). The
// plain `.frag.qsb` is built from this file with the macro unset, so the
// preprocessor hands the compiler the same tokens it always did and every
// surface that has not asked for an open top loads the same shader it loaded
// before this change existed. That is deliberately stronger than "a uniform
// defaulting to zero": a runtime branch that is never taken still changes
// how a driver contracts the arithmetic around it, by one bit, and a fluid
// solver turns one bit into a different field within a few seconds
// (measured, 2026-11-27: bit-identical for 1 step, 1 half-float ulp apart on
// step 2, unrelated by step 30).
//
// ── T-0086 · THE STIMULUS, MADE SAFE AND CLEAN (2026-12-21, both builds) ─
// Every stroke keeps the reference's shape, size and strength. What changes
// is what happens at the edges of the arithmetic, so the note above about
// the plain build compiling "the same tokens" is history, not this file:
//
//   · THE FEEDBACK IS CHECKED IN THE PLAIN BUILD TOO. Velocity and dye both
//     re-enter the solver through this pass. The open build has reset a
//     non-finite texel to empty since 2026-11-30 (the note in main() tells
//     why); the plain build, which every other surface loads, did not.
//   · A STROKE CANNOT DIVIDE BY ZERO. A radius of 0 with any strength was
//     0/0 at the stroke's own centre. `gauss` floors the radius, and the
//     floor is one texel of the buffer being written, which is also where a
//     gaussian stops being drawable: narrower than that it lands between
//     texels on one frame and on one on the next.
//   · FAR FROM A STROKE THE PAINT IS EXACTLY NOTHING. A gaussian never
//     reaches zero, so every stroke used to add a few subnormal half-float
//     steps to every texel of the bar on every step (swirl_view.frag's note
//     on the red wash is the same numbers seen from the other end). Past 12
//     of its own widths, where it is under 6e-6, it is now faded to a true
//     0 by 16. Nothing that could be seen is touched.
//   · THE LOOPS ARE BOUNDED BY WHAT SWIRL.QML SENDS (32 sub-splats), so a
//     slot that held garbage cannot become a loop of millions.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float mode;          // 0 = velocity, 1 = dye
    float aspect;        // item width / height
    float time;          // seconds

    vec4 sweep;          // x lo · y hi · z gamma

    vec4 sA0;            // stroke endpoints: x0, y0, x1, y1  (0..1 UV)
    vec4 sA1;
    vec4 sA2;
    vec4 sA3;
    vec4 sA4;
    vec4 sA5;

    vec4 sB0;            // x subdivisions n (0 = slot idle) · y radius
    vec4 sB1;            // z,w velocity amplitude (force*forceMul/sqrt(n))
    vec4 sB2;
    vec4 sB3;
    vec4 sB4;
    vec4 sB5;

    vec4 sC0;            // x dye strength ds · y colour-jitter seed
    vec4 sC1;
    vec4 sC2;
    vec4 sC3;
    vec4 sC4;
    vec4 sC5;

    vec4 dolA;           // click dollop: x, y, strength (0 = idle), seed
    vec4 dolB;           // x radius · y,z direction · w dye gain
    vec4 pls;            // ambient dye pulse: x, y, gain (0 = idle), radius

    // ── the ramp stops, now UNIFORMS (WIP-619, 2026-08-15) ──────────────
    // The seven stops used to be consts below. The owner ruled the bar keeps
    // ONE identity — the swirls — with selectable COLOR LAYERS, so the stops
    // arrive from Swirl.qml, which defaults them from Theme.paintRamp. The
    // LIGHTNESS LADDER is the law and it is the layer author's to keep:
    // BRIGHT / dark / dark / dark / mid / bright / BRIGHT — swirls come from
    // alternating lightness, not more hues (see the ramp history above).
    vec4 r0; vec4 r1; vec4 r2; vec4 r3; vec4 r4; vec4 r5; vec4 r6;
#ifdef NYX_OPEN_TOP
    // ── THE TANK INSIDE A TALLER DOMAIN (the open top, 2026-11-27) ───────
    // x domain height / tank height · y that minus 1 · z,w unused here.
    //
    // Why this exists rather than simply making the item taller: every
    // stroke in this file is written in units of the item — endpoints in
    // 0..1, the gaussian's radius in units of its HEIGHT, `aspect` its
    // width over its height. Bar.qml's note on the last attempt at a top
    // fade says what resizing therefore does: it "would re-grid the
    // simulation and rescale every strand … the seam would not extend; it
    // would become a different field." So nothing is rescaled. The old
    // rectangle is kept as the TANK, the extra rows above it are open air,
    // and each fragment is carried back into tank coordinates before any
    // stroke is evaluated. Same endpoints, same radius, same aspect, same
    // pixels — and a gaussian near the rim now simply continues past it
    // instead of being cut by the edge of the buffer.
    vec4 tank;
    // x how quickly laid dye brings a texel up to source temperature (0 =
    // OFF, alpha stays the 1.0 the reference writes)
    // y THE BED: pale dye fed into the whole tank this step (0 = none)
    // z where the bed's feed stops, in tank heights from the rim (negative =
    //   above it) · w how far that limit wanders along the bar, same units. Heat is the second scalar every smoke
    // solver carries beside density (Fedkiw, Stam & Jensen 2001): fresh
    // paint is warm, warm paint lifts, and it cools on its own clock in the
    // advection pass. It rides the dye buffer's alpha, which nothing reads.
    vec4 heat;
    // rgb THE BED'S COLOUR. Dark, in a bar that is all fog: swirls are only
    // ever seen as one thing folding through another, and a bank of one
    // even fog has nothing for the pale strokes to fold through (owner,
    // 2026-11-28: "the swirls look too tiny or flat almost like there
    // isn't any … real swirls all around"). The body is the dark; what the
    // stirrers lay is the light that curls in it. w spare.
    vec4 bed;
#endif
};
layout(binding = 1) uniform sampler2D uTarget;

// ── the signature sweep, byte-identical to swirl-live.html's SWEEP ────────
// ── THE RAMP, EXTENDED AT THE ROSE END (2026-08-08) ─────────────────────────
// The owner asked for the bar's swirl to be rose. The naive change is to slice
// off the teal with sweepLo -- and it produces mud, for a reason worth writing
// down because the border hit the identical wall:
//
//   S0 teal is the ONLY bright stop in the original five. S1 azure, S2 indigo
//   and S3 violet sit within a few percent of each other in lightness, and S4
//   plum is only mid. Cut the teal and every remaining stop is dark, so the
//   fluid's ribbons have no lightness to separate them and the whole band
//   integrates to its own mean -- grey. That is exactly the failure
//   nyxus-cometfire.conf documents for col.active_border, and its rule applies
//   here unchanged: SWIRLS COME FROM ALTERNATING LIGHTNESS, NOT MORE HUES.
//
// So the ramp is not replaced, it is EXTENDED: two bright rose stops on the far
// end, taken from the border's proven family, so a rose slice has the same
// dark->bright travel the teal end has always had. Seven stops, six segments.
//
// The teal end is untouched on purpose -- Launcher.qml slices it deliberately
// ("this end of the screen is the teal end") and Spill/Frame/PowerMenu ride the
// full range. Extending rather than replacing is what lets the bar go rose
// without repainting every other surface.
//
// CONSUMER WARNING: sweepLo/sweepHi are fractions of the WHOLE ramp, so adding
// segments rescales them. Any existing slice must be re-derived: a value of
// 0.62 over four segments is position 2.48, which over six segments is
// 2.48/6 = 0.413, NOT 0.62. Launcher.qml is corrected in the same commit.
// The historical Nyx Rose values, kept here as the reference the layers are
// measured against (they are now the DEFAULTS in Swirl.qml, not consts):
//   #0aa2d6 teal BRIGHT · #064f95 azure dark · #1e03ad indigo dark ·
//   #521e72 violet dark · #891955 plum mid · #d765a2 rose bright ·
//   #ffb3d9 pale BRIGHT
vec3 sweepColor(float t) {
    t = clamp(t, 0.0, 1.0) * 6.0;
    if (t < 1.0) return mix(r0.rgb, r1.rgb, t);
    if (t < 2.0) return mix(r1.rgb, r2.rgb, t - 1.0);
    if (t < 3.0) return mix(r2.rgb, r3.rgb, t - 2.0);
    if (t < 4.0) return mix(r3.rgb, r4.rgb, t - 3.0);
    if (t < 5.0) return mix(r4.rgb, r5.rgb, t - 4.0);
    return mix(r5.rgb, r6.rgb, t - 4.0 - 1.0);
}

// swirl-live.html `_mapSweep`: gamma-shaped position through the panel's slice
// of the sweep, a slow global drift, and a small per-splat jitter so
// neighbouring sub-splats differ and the flow folds them together.
vec3 mapSweep(float x, float jitter) {
    float xg = pow(max(clamp(x, 0.0, 1.0), 1e-6), sweep.z);   // (pow(0, 0) has no value)
    float drift = 0.03 * sin(time * 0.13 + x * 3.0);
    return sweepColor(sweep.x + (sweep.y - sweep.x) * xg + drift + jitter * 0.025);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    return fract(p * (p + p));
}

// FRAG.splat, unchanged: a gaussian in aspect-corrected UV space. Note the
// reference divides by `radius`, not radius² — splatRadius 0.060 is therefore
// a σ of ~0.17 of the panel height, not 0.06.
// `gTexel`: one texel of the buffer being written, squared, in the units a
// radius is in (set once in main()). T-0086: the radius's floor and the far
// field's true zero, both argued in the header.
float gTexel = 1e-6;
float gauss(vec2 uv, vec2 point, float radius) {
    vec2 p = uv - point;
    p.x *= aspect;
    float x = dot(p, p) / max(radius, gTexel);
    return exp(-x) * (1.0 - smoothstep(12.0, 16.0, x));
}

// swirl-live.html `_stroke`, with n / radius / amplitude precomputed in QML so
// the arithmetic is the reference's own.
bool gHere = false;  // did a stroke put anything on this texel (T-0327)?
vec3 stroke(vec2 uv, vec4 A, vec4 B, vec4 C) {
    vec3 acc = vec3(0.0);
    float n = B.x;
    if (n < 0.5) return acc;
    float radius = B.y;
    float ds = C.x;
    if (mode > 0.5 && ds <= 0.002) return acc;   // reference gates dye on this

    int N = min(int(n), 32);                     // Swirl.qml `_strokeSlot` sends 1..32
    for (int i = 1; i <= N; i++) {
        float t = float(i) / n;
        vec2 pi = mix(A.xy, A.zw, t);
        float g = gauss(uv, pi, radius);
        // T-0327: past 16 the gaussian is exactly 0, and the bright core (a fifth as wide) with it, so nothing below
        // adds anything. That is most of the picture on every step, and the ramp lookup (a pow and a sin) ran there too.
        if (g <= 0.0) continue;
        gHere = true;
        if (mode < 0.5) {
            acc += g * vec3(B.zw, 0.0);
        } else {
            float jit = hash11(C.y + float(i) * 7.13) - 0.5;
            vec3 col = mapSweep(pi.x, jit);
            acc += g * col * ds;
            // hot core → toward white, at 20% of the stroke radius
            if (i - (i / 2) * 2 == 0 || N == 1) {
                acc += gauss(uv, pi, radius * 0.20) * (col * 0.5 + 0.5) * (ds * 0.22);
            }
        }
    }
    return acc;
}

// swirl-live.html `_dollop`
vec3 dollop(vec2 uv) {
    vec3 acc = vec3(0.0);
    float S = dolA.z;
    if (S <= 0.001) return acc;
    float R = dolB.x;
    float x = dolA.x, y = dolA.y;

    if (mode < 0.5) {
        // the caller's own direction, so `dropAt` can throw the paint
        acc += gauss(uv, vec2(x, y), R) * vec3(dolB.yz * 5200.0 * S, 0.0);
    } else {
        vec3 col = mapSweep(x, hash11(dolA.w) - 0.5);
        acc += gauss(uv, vec2(x, y), R * 2.6) * col * 0.7 * dolB.w;
        acc += gauss(uv, vec2(x, y), R * 0.35) * vec3(0.45, 0.47, 0.5) * dolB.w;
    }

    for (int i = 0; i < 9; i++) {
        float fi = float(i);
        float a = (fi / 9.0) * 6.28318531 + hash11(dolA.w + fi) * 0.5;
        if (mode < 0.5) {
            float k = 1100.0 + hash11(dolA.w + fi + 31.0) * 800.0;
            acc += gauss(uv, vec2(x, y), R * 1.9) * vec3(cos(a) * k * S, sin(a) * k * S, 0.0);
        } else {
            vec3 cc = mapSweep(x + (fi / 9.0 - 0.5) * 0.3, hash11(dolA.w + fi + 7.0) - 0.5);
            acc += gauss(uv, vec2(x + cos(a) * 0.02, y + sin(a) * 0.08), R * 0.9)
                 * cc * 0.3 * dolB.w;
        }
    }
    return acc;
}

// swirl-live.html `_ambient`'s rare dye pulse, so the paint never fully dies
vec3 pulse(vec2 uv) {
    if (mode < 0.5 || pls.z <= 0.001) return vec3(0.0);
    vec3 col = mapSweep(pls.x, 0.0);
    return gauss(uv, pls.xy, pls.w * 1.6) * col * 0.35 * pls.z
         + gauss(uv, pls.xy, pls.w * 0.3) * vec3(0.12, 0.13, 0.14) * pls.z;
}

#ifdef NYX_OPEN_TOP
// The scalar amount of dye laid this step, with no colour in it: the same
// gaussians `stroke`, `dollop` and `pulse` just summed, weighted by strength
// alone. It is what the heat channel is fed. Written beside them rather than
// threaded through them so that the three functions above stay, token for
// token, what the plain build compiles.
float laidStroke(vec2 uv, vec4 A, vec4 B, vec4 C) {
    float n = B.x;
    if (n < 0.5 || C.x <= 0.002) return 0.0;
    float acc = 0.0;
    int N = min(int(n), 32);
    for (int i = 1; i <= N; i++)
        acc += gauss(uv, mix(A.xy, A.zw, float(i) / n), B.y);
    return acc * C.x;
}
float laid(vec2 uv) {
    // T-0327: main() has walked the strokes already. Where none reached and there is no dollop or pulse, every term is 0.
    if (!gHere && dolA.z <= 0.001 && pls.z <= 0.001) return 0.0;
    float a = laidStroke(uv, sA0, sB0, sC0) + laidStroke(uv, sA1, sB1, sC1)
            + laidStroke(uv, sA2, sB2, sC2) + laidStroke(uv, sA3, sB3, sC3)
            + laidStroke(uv, sA4, sB4, sC4) + laidStroke(uv, sA5, sB5, sC5);
    if (dolA.z > 0.001) a += gauss(uv, dolA.xy, dolB.x * 2.6) * 0.7 * dolB.w;
    if (pls.z > 0.001)  a += gauss(uv, pls.xy, pls.w * 1.6) * 0.35 * pls.z;
    return a;
}
#endif

void main() {
#ifndef NYX_OPEN_TOP
    vec2 uv = qt_TexCoord0;
#else
    // `duv` is where this fragment sits in the buffer (the DOMAIN); `uv` is
    // where that is in the TANK, the space every stroke is written in. With
    // no headroom `tank` is (1, 0) and the two are equal.
    vec2 duv = qt_TexCoord0;
    vec2 uv = vec2(duv.x, duv.y * tank.x - tank.y);
#endif
    // one texel of this pass's own target, in the tank's height (a radius's unit)
    float gPx = max(fwidth(uv.y), 1e-5);
    gTexel = gPx * gPx;
    vec3 acc = vec3(0.0);
    acc += stroke(uv, sA0, sB0, sC0);
    acc += stroke(uv, sA1, sB1, sC1);
    acc += stroke(uv, sA2, sB2, sC2);
    acc += stroke(uv, sA3, sB3, sC3);
    acc += stroke(uv, sA4, sB4, sC4);
    acc += stroke(uv, sA5, sB5, sC5);
    acc += dollop(uv);
    acc += pulse(uv);
#ifndef NYX_OPEN_TOP
    // T-0086: the non-finite guard the open build has carried since 2026-11-30
    // (its note is below), here for every surface on the plain build.
    vec3 was = texture(uTarget, uv).xyz;
    if (any(isnan(was)) || any(isinf(was)) || any(greaterThan(abs(was), vec3(30000.0))))
        was = vec3(0.0);
    fragColor = vec4(was + acc, 1.0);
#else
    // ── THE BED · owner 2026-11-28 ───────────────────────────────────────
    // "like if the whole bottom bar was only those swirls … all the way
    // across they stay full and swirling without seeing anything behind it
    // to act as the bottom bar."
    //
    // The stirrers lay paint where they pass, and half of what they lay is
    // the ramp's dark stops, so a bar drawn from their paint alone has thin
    // stretches and empty spells — fine over a plate, not when the paint IS
    // the bar. So the tank is fed: a little pale dye everywhere below the
    // rim, every step, which the solver's own decay balances into a steady
    // body of fog. It is real dye in the real field: the stirrers fold it,
    // the eddies throw it over the rim, weight brings it back. Nothing is
    // painted in afterwards.
    //
    // The feed's upper limit wanders along the bar on slow noise. A limit
    // that was a level line would be the ceiling again, drawn in supply
    // instead of in walls.
    if (mode > 0.5 && heat.y > 0.0) {
        float bx = uv.x * aspect * 0.9, bt = time * 0.06;
        float bi = floor(bx + bt), bf = fract(bx + bt);
        bf = bf * bf * (3.0 - 2.0 * bf);
        float wob = mix(hash11(bi * 1.37 + 3.1), hash11((bi + 1.0) * 1.37 + 3.1), bf) - 0.5;
        float top = heat.z + heat.w * wob;
        // (a ramp twice as tall as it was: fed over a tenth of the tank the
        // bed had a level top, and whenever the roll above it was pushed
        // aside that top showed as a straight line along the bar — the "bar
        // behind it" the owner asked to be rid of)
        acc += bed.rgb * (heat.y * smoothstep(top, top + 0.22, uv.y));
    }
    vec4 prev = texture(uTarget, duv);
    // bar-live-fix 2026-11-30 · NON-FINITE GUARD (open top only). The solver's feedback textures
    // are never cleared when they are created, and `_primed` counts animation ticks, not frames the
    // GPU rendered - so on some starts the chain reads a buffer nothing ever wrote. On the MSI's
    // NVIDIA that memory can hold NaN/Inf, and one NaN spreads through advection and the pressure
    // solve and stays for the life of the process: the bar drew NO paint at all on 5 of 7 shell
    // starts (solver stepping, view compiled, a forced bed changed not one pixel). Every field
    // re-enters through here each step, so a non-finite (or half-float garbage) texel is reset to
    // empty instead.
    if (any(isnan(prev)) || any(isinf(prev)) || any(greaterThan(abs(prev), vec4(30000.0))))
        prev = vec4(0.0);
    // Alpha is the reference's 1.0 unless this is the dye pass of a host
    // that asked for heat.
    //
    // ⚠ HEAT IS SET, NOT SUMMED. The first cut added `laid * heat.x` the way
    // the dye is added, and a stirrer passing the same texel 72 times a
    // second ran it to 10 and beyond; buoyancy on that is a jet, and it
    // flushed the whole bar with clear air through its own open top
    // (measured: dye peak 8.4 against the shipped 1.3, bar empty at 20 s).
    // A source has a TEMPERATURE: paint arrives at 1.0 however much of it
    // arrives, so heat relaxes toward 1 by the amount laid and can never
    // pass it.
    float a = 1.0;
    if (mode > 0.5 && heat.x > 0.0) a = prev.a + (1.0 - prev.a) * clamp(laid(uv) * heat.x, 0.0, 1.0);
    fragColor = vec4(prev.xyz + acc, a);
#endif
}
