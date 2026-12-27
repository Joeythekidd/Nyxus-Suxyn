#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2017 Pavel Dobryakov (WebGL-Fluid-Simulation), MIT licence: see LICENSE
// Nyxus Suxyn — swirl sim, ADVECTION pass (semi-Lagrangian backtrace).
//
// Verbatim port of design/swirl-live.html FRAG.advection.
//
// ⚠ `texel` is the VELOCITY texel size for BOTH the velocity and the dye
// advection. That is not a copy/paste slip, it is the reference: `_step` sets
// `P.advection.u.texelSize` once from `v.texelX/texelY` and then re-binds only
// uVelocity / uSource / dissipation for the dye pass (swirl-live.html lines
// 752–763). Dye therefore travels further per unit velocity than its own
// resolution would imply, and undoing that quirk visibly slows the paint.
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
// ── THE OPEN TOP · owner 2026-11-27 ──────────────────────────────────────
// "look like there's no top edge … swirl freely above and slowly fade away
// as fog would in real life … without the look of it hitting the top
// ceiling."
//
// ⚠ HOW THE TOP IS OPENED, AND THE VERSION THAT WAS BUILT AND THROWN OUT.
// The textbook open boundary is a pressure condition: ambient pressure
// outside the top row instead of a mirrored one, so the projection lets
// flow through. It was built that way first (swirl_divergence / _pressure /
// _gradient each carried it) and it does not survive this solver. Measured,
// 30 s in, bar settings, 1024x180 grid: the horizontally-averaged vertical
// velocity was +730 cells/s in EVERY row from top to bottom — the whole
// column falling through the floor at ~1360 px/s — against -3 to -9 with
// the lid on. The pressure solve here is 22 Jacobi sweeps from a 0.8x warm
// start, by design; a sweep carries information one cell, so the bottom
// wall's "nothing passes" never reaches a top 180 rows away, and with the
// top open nothing else forbids that one mode. The bar was flushed with
// clear air in a fraction of a second. Converging the solve would cost
// hundreds of sweeps and change the paint everywhere else in the bargain.
//
// So the lid is not removed. It is MOVED — a tank's height above the rim,
// well out of sight — and the last stretch under it is made absorbing. That
// is how open air is modelled wherever a solver has to stay stable (a
// sponge layer): to the fog near the rim, a wall it can never reach or feel
// is no wall. Those three passes are therefore untouched, and what open air
// needs is all here:
//
//   · FOG THINS AS IT RISES. Not a display fade — the field itself. Dye
//     above the rim loses mass faster the higher it is, the way fog does
//     as it mixes into clean air. Because this multiplies a RATE, a thick
//     plume outlasts a thin wisp and reaches higher, so the top of the fog
//     is shaped by the fluid and never by a horizontal line.
//   · THE AIR UP THERE IS STILL. Velocity above the rim is damped the same
//     way, so an eddy that leaves the bar slows and hangs instead of
//     coasting to the lid on the solver's very low friction.
//   · NOTHING REACHES THE LID. A short sponge directly under it absorbs
//     whatever is left of either. It sits above the height at which the
//     fog is already gone, so it is never seen.
//
// And one thing that has nothing to do with the edge but belongs to the
// same request ("more in depth, more detail"): SHARP advection, below.
//
// ── T-0086 · BOTH BUILDS CHANGE HERE, ON PURPOSE (2026-12-21) ────────────
// Owner: the paint is to stay "razor sharp" and "silkier" instead of going
// to a soft grey a couple of seconds after it is laid. Until now only a host
// on the open build that set `flow.z` had the sharp scheme; every other
// surface advected its dye with the single bilinear backtrace, which blurs
// a little on every step. So the note above about the plain build compiling
// "the same tokens it always did" is true of history and no longer of this
// file: the plain build now runs the same MacCormack step for its DYE.
//
//   · THE DYE PASS IS TOLD FROM THE VELOCITY PASS BY ITS BUFFERS. The plain
//     block has no uniform that says which pass this is, and none may be
//     added (Swirl.qml is locked, the block's layout is its ABI). But the
//     velocity pass reads ONE buffer as both `uVelocity` and `uSource`, and
//     the dye pass reads the velocity grid and the finer dye grid. Two sizes
//     = dye. A host whose two grids are the same size simply keeps the
//     backtrace it had.
//   · VELOCITY KEEPS THE FIRST-ORDER BACKTRACE in both builds. Its blur is
//     the solver's own viscosity; taking it out changes how the fluid moves,
//     which nobody asked for.
//   · NOTHING NON-FINITE LEAVES THIS PASS. One NaN in a feedback buffer is
//     for ever (swirl_splat.frag tells the story). A texel that comes out
//     NaN or Inf is written as empty instead, in both builds.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dt;
    float dissipation;   // reference: 0.16 velocity, 0.34 dye
    vec4 texel;          // xy = VELOCITY texel size (see note above)
#ifdef NYX_OPEN_TOP
    // x domain height / tank height (1 = no headroom) · y that minus 1
    // z tank height in px · w OPEN TOP (0 = the altitude terms are skipped)
    vec4 tank;
    // x how many times faster dye is lost at the top of the reach than at
    //   the rim (0 = no thinning) · y the reach, px above the rim
    // z sponge strength, 1/s · w sponge depth, px under the far lid
    vec4 air;
    // x the SHAPE of the altitude ramp `air.x` rides: loss grows as
    //   (height / reach) ^ this. 2 for the dye — fog near the rim is left
    //   alone and thins progressively. Under 1 for velocity — the air is
    //   still from just above the rim, so what escapes hangs and dissolves
    //   instead of being carried along the top of the bar by the bar's own
    //   current (which otherwise uses the free air as its return path and
    //   stands a bank of fog over half the screen: measured, 2026-11-28).
    //   0 = 2.
    // y the heat channel's own loss rate, 1/s (0 = same as rgb)
    // z SHARP advection, 0..1 (0 = the reference's single backtrace)
    // w spare
    vec4 flow;
    vec4 src;            // xy = one texel of uSource · zw = its size
#endif
};
layout(binding = 1) uniform sampler2D uVelocity;
layout(binding = 2) uniform sampler2D uSource;

// ── SHARP ADVECTION (MacCormack; Selle et al. 2008) ──────────────────────
// A single bilinear backtrace is first-order: every step blurs the field a
// little, and after a few hundred steps a filament is a smudge. That
// numerical diffusion, not the solver, is why the paint reads soft. The
// standard correction is to measure the error the step makes and take half
// of it back out: advect forward, advect that result back, and the
// difference from where you started is twice the error.
//
//     phi^(n+1) = A(phi n)            the backtrace — `res`
//     phi^(n)   = A-1(phi^(n+1))      what that would return to this texel
//     phi(n+1)  = phi^(n+1) + 1/2 (phi n - phi^(n))
//
// Evaluated in this one pass by tracing forward and then back from there,
// so it needs no extra buffer and no extra layer in the chain. The limiter
// is the published one: the corrected value may not leave the range of the
// four texels the backtrace interpolated between, which is what keeps a
// second-order scheme from ringing and keeps it unconditionally stable.
// `one` is one texel of uSource and `count` how many it has each way.
vec4 sharpened(vec2 uv, vec2 vel, vec2 coord, vec4 res, vec2 one, vec2 count) {
    vec2 fwd = uv + dt * vel * texel.xy;
    vec2 ret = fwd - dt * texture(uVelocity, fwd).xy * texel.xy;
    vec4 hatN = texture(uSource, ret);
    vec4 corr = res + 0.5 * (texture(uSource, uv) - hatN);
    vec2 st = coord * count - 0.5;
    vec2 c0 = (floor(st) + 0.5) * one;
    vec2 c1 = c0 + one;
    vec4 a = texture(uSource, c0);
    vec4 b = texture(uSource, vec2(c1.x, c0.y));
    vec4 c = texture(uSource, vec2(c0.x, c1.y));
    vec4 d = texture(uSource, c1);
    return clamp(corr, min(min(a, b), min(c, d)), max(max(a, b), max(c, d)));
}
// Empty instead of NaN / Inf (see the T-0086 note in the header).
vec4 finite(vec4 v) {
    return (any(isnan(v)) || any(isinf(v))) ? vec4(0.0) : v;
}

#ifndef NYX_OPEN_TOP
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 vel = texture(uVelocity, uv).xy;
    vec2 coord = uv - dt * vel * texel.xy;
    vec4 res = texture(uSource, coord);
    // the dye pass: the source is a different (finer) grid than the velocity
    ivec2 sv = textureSize(uVelocity, 0), ss = textureSize(uSource, 0);
    if (sv != ss) {
        vec2 count = vec2(max(ss, ivec2(1)));
        res = sharpened(uv, vel, coord, res, 1.0 / count, count);
    }
    fragColor = finite(res / (1.0 + dissipation * dt));
}
#else
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 vel = texture(uVelocity, uv).xy;
    vec2 coord = uv - dt * vel * texel.xy;
    vec4 res = texture(uSource, coord);

    // SHARP advection for the host's dye (`flow.z`, 0..1): the MacCormack
    // step above, in whatever measure the host asks for.
    if (flow.z > 0.0)
        res = mix(res, sharpened(uv, vel, coord, res, src.xy, src.zw), clamp(flow.z, 0.0, 1.0));

    float diss = dissipation;
    float dissA = flow.y > 0.0 ? flow.y : dissipation;
    if (tank.w > 0.0) {
        // px above the bar's rim (negative inside the tank)
        float alt = -(uv.y * tank.x - tank.y) * tank.z;
        float r = clamp(alt / max(air.y, 1.0), 0.0, 1.0);
        diss *= 1.0 + air.x * (flow.x > 0.0 ? pow(r, flow.x) : r * r);
        // px below the far lid
        float under = uv.y * tank.x * tank.z;
        diss += air.z * (1.0 - smoothstep(0.0, max(air.w, 1.0), under));
    }
    fragColor = finite(vec4(res.rgb / (1.0 + diss * dt), res.a / (1.0 + dissA * dt)));
}
#endif
