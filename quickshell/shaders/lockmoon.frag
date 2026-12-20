#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — THE MOON, as it actually is tonight.
//
// Owner ask, 2026-08-23/24: a moon in the lock screen's sky, "very very
// detailed ... down to the craters", carrying the real phase — "crescent or
// half ... exactly how it is in that exact night" — and, when it happens, the
// big orange one low in the sky.
//
// ── THE PHASE IS NOT A SHAPE ─────────────────────────────────────────────
// Nothing here draws a crescent. This lights a real sphere, wearing NASA's LRO
// albedo map and its LDEM elevation, from the direction the sun actually is
// relative to the Moon at this minute. Crescent, half, gibbous and full are
// what that LOOKS like — they are consequences, not cases. Which is why the
// terminator is ragged: it falls across real crater rims, catching the high
// ground and leaving the floors black, exactly as it does through binoculars.
// A drawn crescent cannot do that, and a drawn crescent is what every other
// desktop moon is.
//
// ── THE LIGHT IS LUNAR, NOT LAMBERTIAN ───────────────────────────────────
// A full moon looks like a flat disc, not a shaded ball. That is real: the
// regolith back-scatters, so the Moon does not darken toward its limb the way
// a diffuse sphere does. Lambert alone renders a full moon as a sphere with a
// dark rim and it reads instantly as wrong. This uses a Lommel-Seeliger term,
// mu0 / (mu0 + mu), which is the standard lunar photometric function and gets
// the flat disc for free.
//
// ── EARTHSHINE ───────────────────────────────────────────────────────────
// The dark limb of a thin crescent is faintly visible — "the old moon in the
// new moon's arms" — because the Earth is a bright light in the Moon's sky.
// It is brightest when the Moon is thinnest, so it rides (1 - illuminated).
//
// ── 2026-12-02 REWORK (lock-moon-1202) ───────────────────────────────────
// Textures are now NASA's CGI Moon Kit at 4096x2048 (colour, and a normal map
// DERIVED from LOLA elevation — see textures/NOTICE-moon.txt), mip-mapped so
// the disc is filtered, not point-sampled, at any size. The relief is read as
// slopes straight from the normal map (no four height taps). The lighting is
// Lommel-Seeliger with a phase falloff and a small opposition surge, the limb
// is analytically anti-aliased, and a very faint scattered halo replaces the
// old hard edge. Output is gamma-encoded from linear light.
//
// ── AND THE ORANGE ONE ───────────────────────────────────────────────────
// The huge orange moon is not a special event to be guessed at. It is
// atmospheric extinction: low in the sky you are looking through many times
// more air, which scatters the blue out and dims the whole disc. Airmass is a
// function of ALTITUDE, and altitude is something we know exactly for this
// person at this moment — so the reddening is computed, not faked, and it
// happens on precisely the nights it happens outside. `uTint` and the dimming
// in `uGeom.w` carry it in from LockMoon.qml.
//
// ⛔ Draws on a timer, never per frame. See LockMoon.qml.
//

layout(location = 0) in  vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    vec4  uRes;      // xy = item size px       zw = moon centre px
    vec4  uGeom;     // x = radius px  y = relief gain  z = earthshine  w = brightness
    vec4  uSun;      // xyz = unit vector to the sun, in view space   w = unused
    vec4  uTint;     // rgb = extinction tint            a = halo strength
};

layout(binding = 1) uniform sampler2D moonTex;    // LRO colour, 4096x2048, mip-mapped
layout(binding = 2) uniform sampler2D moonNrm;    // RG = east/north slope (companded), from LOLA

const float PI = 3.14159265359;

vec3 toLinear(vec3 c){ return pow(c, vec3(2.2)); }
vec3 toSrgb(vec3 c){ return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2)); }

void main(){
    vec2  frag = qt_TexCoord0 * uRes.xy;
    float rad  = uGeom.x;
    vec2  p    = vec2(frag.x - uRes.z, uRes.w - frag.y) / rad;   // +y up
    float dist = length(p);
    float rc   = min(dist, 0.9995);       // sample inside the disc everywhere: uniform control flow
    float z    = sqrt(1.0 - rc * rc);
    vec3  n    = vec3(p * (rc / max(dist, 1e-5)), z);   // near side faces us; texture centre IS the near side
    float lat  = asin(clamp(n.y, -1.0, 1.0));
    float lon  = atan(n.x, n.z);
    vec2  uv   = vec2(lon / (2.0 * PI) + 0.5, 0.5 - lat / PI);

    vec3  alb  = toLinear(texture(moonTex, uv).rgb);
    float lum  = dot(alb, vec3(0.299, 0.587, 0.114));
    alb = mix(vec3(lum), alb, 1.15);                       // the map is a touch pale
    // the real regolith spans a wider albedo range than the aesthetic map
    alb *= mix(0.62, 1.20, smoothstep(0.10, 0.62, lum));

    // ── relief: slopes -> a perturbed normal ─────────────────────────────
    vec2  sl = texture(moonNrm, uv).rg * 2.0 - 1.0;
    sl = sign(sl) * sl * sl * 0.8 * uGeom.y;               // undo the companding (K = 0.8)
    vec3  east  = vec3(cos(lon), 0.0, -sin(lon));
    vec3  north = vec3(-n.y * sin(lon), n.z * cos(lon) + n.x * sin(lon), -n.y * cos(lon));
    vec3  nrm   = normalize(n - east * sl.x - north * sl.y);

    vec3  S    = uSun.xyz;
    float mu0g = dot(n, S);                                // smooth sphere: where the terminator is
    float mu0  = dot(nrm, S);                              // with relief: how each slope is lit
    float mu   = max(dot(nrm, vec3(0.0, 0.0, 1.0)), 0.03);

    // Lommel-Seeliger: radiance ~ mu0 / (mu0 + mu). A full moon (S = view) is
    // then flat, a quarter moon darkens toward the terminator, and nothing is
    // a Lambert ball.
    float lit = max(mu0, 0.0);
    float ls  = lit / (lit + mu);
    // heights shade a little beyond the sphere's terminator, but never lit far past it
    ls *= smoothstep(-0.045, 0.05, mu0g);

    float g    = acos(clamp(uSun.z, -1.0, 1.0));           // phase angle, 0 = full
    float surge = 1.0 + 0.32 * exp(-g / 0.11);             // opposition surge, a few degrees wide
    float phase = exp(-0.25 * g);                          // the real phase curve, softened for the screen

    vec3  col = alb * ls * 2.0 * phase * surge;

    // earthshine on the unlit side (strongest on a thin crescent), cool-tinted
    float dark = 1.0 - smoothstep(0.0, 0.06, ls);
    col += alb * uGeom.z * dark * vec3(0.62, 0.72, 0.95);

    // extinction + dimming (low, orange moon), then exposure and encode
    // The eye adapts to a dim, reddened moon, so it still reads as a bright
    // orange disc rather than a dark brown one: compensate most of the loss.
    float peak = max(uTint.r * uGeom.w, 0.02);
    col *= uTint.rgb * uGeom.w * 0.95 * pow(1.0 / peak, 0.72);
    col = 1.0 - exp(-col * 1.5);                           // soft shoulder, no hard clip
    col = toSrgb(col);

    float cover = clamp((1.0 - dist) * rad + 0.5, 0.0, 1.0);   // analytic one-pixel limb
    // a whisper of scattered light outside the limb: not a ring, just air
    float halo = uTint.a * exp(-max(dist - 1.0, 0.0) * 9.0) * step(1.0, dist);
    vec3  hcol = uTint.rgb * vec3(0.92, 0.95, 1.0) * halo * uGeom.w;

    vec4 outc = vec4(col * cover + hcol, max(cover, halo));
    fragColor = outc * qt_Opacity;
}
