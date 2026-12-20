#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2017 Pavel Dobryakov (WebGL-Fluid-Simulation), MIT licence: see LICENSE
// Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence: see LICENSE
// Nyxus Suxyn — swirl sim, VORTICITY CONFINEMENT pass.
//
// Verbatim port of design/swirl-live.html FRAG.vorticity. This is the pass
// that makes the paint curl into spirals and filaments instead of drifting as
// smooth bands — the single biggest reason the earlier analytic-flow port read
// as "too smooth" against the reference.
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
// This is the one pass in the chain that adds a FORCE to the velocity
// (confinement is a body force), so it is where the two forces an open top
// needs are added.
//
//   · BUOYANCY, the textbook smoke pair (Fedkiw, Stam & Jensen 2001):
//
//         f = ( −α · density  +  β · heat ) · up
//
//     Fresh paint is warm and lifts; it cools in a second or two (heat has
//     its own loss rate in the advection pass) and what is left has weight
//     and settles back. That is what makes it FOG and not steam: a wisp
//     climbs, stalls, hangs, and curls back down, instead of streaming
//     upward for as long as it is visible. It is also what bounds the
//     height with no ceiling anywhere — the layer has a soft top because
//     cooled fog is heavier than the air above it.
//
//     Ramped in across the rim (`lift.zw`, px), and zero deep in the tank,
//     so the bar's own motion — the stirrers, the drift, everything the
//     owner signed off — is not given a new updraft to fight.
//
//   · A DRAUGHT. Air above a surface is never still. A slow divergence-free
//     noise field (the curl of a drifting scalar potential, so it stirs
//     rather than compresses) leans on the fog above the rim only, at a
//     scale of a few hundred px. Without it a plume that leaves the bar
//     rises straight and reads as a column; with it it wanders.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float curl;          // reference: 50 (bar), 30–32 (small panels)
    float dt;
    vec4 texel;          // xy = velocity texel size
#ifdef NYX_OPEN_TOP
    // x domain height / tank height · y that minus 1 · z tank height px
    // w OPEN TOP (0 = neither force below is applied). How the top is
    // opened — and why it is not a pressure boundary — is argued in
    // swirl_advect.frag.
    vec4 tank;
    // x lift per unit heat, cells/s² · y weight per unit density, cells/s²
    // z,w the altitude band (px relative to the rim, negative = inside the
    //     bar) across which both ramp in
    vec4 lift;
    // x draught strength, cells/s² · y eddy size, px · z drift speed
    // w the item's width in px (to put the noise in square pixels)
    vec4 wind;
    float time;
#endif
};
layout(binding = 1) uniform sampler2D uVelocity;
layout(binding = 2) uniform sampler2D uCurl;
#ifdef NYX_OPEN_TOP
// Last step's dye: rgb = density, a = heat. Read one frame late through the
// same feedback edge the splat pass uses; Swirl.qml hands the cleared buffer
// until the field is primed.
layout(binding = 3) uniform sampler2D uDye;

float h21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
               mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
// Two sheets sliding past each other, so the pattern evolves instead of
// merely translating.
float potential(vec2 p, float t) {
    return vnoise(p + vec2(t, t * 0.37)) + 0.6 * vnoise(p * 1.9 - vec2(t * 0.71, -t * 0.53) + 17.0);
}
#endif

void main() {
    vec2 uv = qt_TexCoord0;
    float L = texture(uCurl, uv - vec2(texel.x, 0.0)).x;
    float R = texture(uCurl, uv + vec2(texel.x, 0.0)).x;
    float T = texture(uCurl, uv + vec2(0.0, texel.y)).x;
    float B = texture(uCurl, uv - vec2(0.0, texel.y)).x;
    float C = texture(uCurl, uv).x;

    vec2 force = 0.5 * vec2(abs(T) - abs(B), abs(R) - abs(L));
    force /= length(force) + 0.0001;
    force *= curl * C;
    force.y *= -1.0;

    vec2 velocity = texture(uVelocity, uv).xy + force * dt;
#ifdef NYX_OPEN_TOP
    if (tank.w > 0.0) {
        // px above the bar's rim (negative inside the tank). Up is −y.
        float alt = -(uv.y * tank.x - tank.y) * tank.z;
        float w = smoothstep(lift.z, lift.w, alt);
        if (w > 0.0) {
            vec4 d = textureLod(uDye, uv, 1.5);
            float dens = dot(d.rgb, vec3(0.299, 0.587, 0.114));
            velocity.y -= (lift.x * d.a - lift.y * dens) * w * dt;
        }
        if (wind.x > 0.0) {
            float wa = smoothstep(0.0, 36.0, alt);
            if (wa > 0.0) {
                vec2 p = vec2(uv.x * wind.w, uv.y * tank.x * tank.z) / max(wind.y, 1.0);
                float t = time * wind.z;
                const float e = 0.35;
                float px1 = potential(p + vec2(e, 0.0), t), px0 = potential(p - vec2(e, 0.0), t);
                float py1 = potential(p + vec2(0.0, e), t), py0 = potential(p - vec2(0.0, e), t);
                velocity += vec2(py1 - py0, -(px1 - px0)) * (wind.x * wa * dt / (2.0 * e));
            }
        }
    }
#endif
    fragColor = vec4(clamp(velocity, -1000.0, 1000.0), 0.0, 1.0);
}
