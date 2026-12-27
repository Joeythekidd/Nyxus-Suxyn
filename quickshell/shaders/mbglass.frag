#version 440
// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Portions Copyright (c) 2014 David Hoskins (hash functions), MIT licence: see LICENSE
// mbglass.frag - BLACK GLASS: one pool as a body of thick dark glass (MbGlass.qml, drawn by MbPool).
//
// The BODY is copied from KCALB (the owner's black-glass system), commit 7c86b93 (2026-11-26),
// shell/looks/kcalb/shaders/kpanel.frag (last changed 59cc59e) - copied 2026-12-11, KCALB itself untouched:
//   * the thick curved LIP at the rim and the Beer-Lambert absorption along the path through it (path ~ 1 / cos of
//     the lip normal) with its `mix(1, .55, smoothstep(.6, 1, lip))`: the glass is darkest where the view crosses
//     the most of it
//   * the THICKNESS: the slab's rear face, inset by the glass thickness and shifted a little by the view; the side
//     wall seen between the rear face and the front edge is darker (x .58)
//   * the reading veil: the middle, where the content sits, is deeper than the face round it
//   * a recess (KCALB kind 1) has no rear wall and is the body x .4
//   * the 1/255 dither that keeps so dark a ramp from banding
// DROPPED from KCALB, on the owner's rulings of 12-11: the bevel, the arris, the rear arris line and the inlay (they read
// as light grey edges); the light the thick wall gathers just inside the rim (a lighter band at the rim = a rim
// light); the polished rim, the studio reflections, the top-edge line and the sheen (shine); the sand, the beads and
// the glints; the ruby; the pointer light; the world seen through the glass (the black is opaque: nothing behind it
// is sampled, so there is no second blur); every clock. STATIC: there is no time uniform.
// CHANGED:
//   * the glass is made of the owner's two named blacks and nothing else: colour = mix(ONYX, JET, level), level 0..1.
//     A body's face is Jet and its depth (the rim, the side wall, the core) only goes down toward Onyx. A recess's
//     core is Onyx itself, where a reading sits, and its wall rises .4 of the way to Jet. No pixel is over Jet or
//     under Onyx. KCALB's warm absorption tint is not used.
//   * the rear face's edge is soft (KCALB's is a hard step, which would read as an inner outline)
//   * the lip rises linearly over min(lip px, 0.45 x the half-size), not squared over 0.32: a slower rise, so the
//     body comes up out of its dark rim softly instead of at a line
//   * the shape is the pool's own rounded rectangle (a dish is a true circle), not KCALB's superellipse
//   * outside the body the black falls off as the pool's feather does (a CSS box-shadow of blur B, spread S) in the
//     colour of the body's own rim, and the body's edge itself gives way to that feather over `meltPx` instead of
//     at a 1 px step: the pool melts into the plum glass with no edge
//   * WORN (theme_wear): the same seeded mask as shaders/mbwear.frag thins the whole surface, body and feather alike
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;        // the margin round the body (px)
    float radius;     // corner radius (px)
    float sink;       // 0 = a body (Jet), 1 = a recess (Onyx): a reading bed, a dish, a pool under the pointer
    float inset;      // px the body draws in by (pressed: 1)
    float bodyA;      // the body's opacity
    float featherA;   // the feather's opacity
    float blurB;      // the feather: CSS blur
    float spreadS;    // the feather: CSS spread
    float lipPx;      // KCALB bedLip (16)
    float thickPx;    // KCALB glass thickness (13)
    float veil;       // a body's core against its face
    float recFace;    // a recess's wall against Jet (KCALB .4)
    float meltPx;     // px over which the body's edge gives way to its feather
    float e0;         // wear: where the edge wear starts (0..1 of the way out)
    float base;       // wear: what every part may take
    float cut;        // wear: where the grain is cut
    float depth;      // wear: how much of the black a worn patch gives up (0 = no wear)
    float rim;        // wear: 1 = a reading pool, worn only from its last 4 px outward
    vec2 size;        // the item (body + 2 x pad), px
    vec2 seed;        // wear: this pool's offset into the grain
    vec2 shift;       // the rear face's shift (px)
    vec4 jet;
    vec4 floorC;      // the deepest black: Onyx
};
layout(binding = 1) uniform sampler2D grain;

float sdRB(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + r; return min(max(q.x, q.y), 0.) + length(max(q, 0.)) - r; }
float h21(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
// erfc, Abramowitz-Stegun 7.1.26 (|error| < 1.5e-7)
float erfc_(float x) {
    float a = abs(x), t = 1. / (1. + .3275911 * a);
    float y = (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - .284496736) * t + .254829592) * t * exp(-a * a);
    return x >= 0. ? y : 2. - y;
}
// interleaved gradient noise (T-0086): even from pixel to pixel where h21 is white, so half a level of it
// is a texture too fine to see instead of a grain
float ign(vec2 p) { return fract(52.9829189 * fract(dot(p, vec2(.06711056, .00583715)))); }
// the KCALB lip: the level left by the absorption through it (1 = the open face, lip 0; the rim, lip 1, is the darkest)
float lipLevel(float lip) {
    return exp(-.59 * (sqrt(1. + lip * lip * 2.9) - 1.) * 2.2) * mix(1., .55, smoothstep(.6, 1., lip));
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 C = size * .5;
    vec2 HB = max(size * .5 - vec2(pad + inset), vec2(.5));
    float m = min(HB.x, HB.y);
    float R = min(radius, m);
    float d = sdRB(p - C, HB, R);
    float inner = max(-d, 0.);

    // the level between Onyx (0) and Jet (1)
    float LIP = max(min(lipPx, m * .45), 1.);
    float lv = lipLevel(1. - clamp(inner / LIP, 0., 1.));
    // a body: the side wall between the front edge and the rear face is darker; the face is Jet; the middle is the
    // deeper core (it grows with the pool: a small tile is a soft Jet body, a wide bed has a deep middle)
    float TH = min(thickPx, m * .35);
    float dr = sdRB(p - C - shift * min(1., m / 30.), max(HB - vec2(TH), vec2(1.)), max(R - TH, (m - TH) * .6));
    float soft = max(1.5, TH * .38);
    float wall = smoothstep(-soft, soft, dr);
    // (the core is measured in a rounder box, so it is a soft pool with no mitred corners)
    float innerC = max(-sdRB(p - C, HB, max(R, m * .85)), 0.);
    float core = smoothstep(m * .40, m * .92, innerC) * smoothstep(14., 56., m);
    float body = lv * mix(1., .58, wall) * mix(1., veil, core);
    // a recess: no rear wall; its wall rises a little out of the dark rim and falls to the Onyx core
    float rec = recFace * lv * (1. - smoothstep(m * .10, m * .70, innerC));
    float level = clamp(mix(body, rec, sink), 0., 1.);
    float rimLevel = lipLevel(1.) * mix(.58, recFace, sink);                  // the level at the very edge: the feather's colour

    // outside: the feather (CSS box-shadow: sigma = blur / 2); the body's own edge melts into it
    float k = 1. / max(.7071 * blurB, .001);
    float aOut = featherA * .5 * erfc_((d - spreadS) * k);
    float aEdge = featherA * .5 * erfc_(-spreadS * k);
    float dd = max(d, 0.) / max(meltPx, .5);
    float a = d <= 0. ? max(bodyA, aOut) : aOut + max(bodyA - aEdge, 0.) * exp(-dd * dd);
    vec2 q = min(p, size - p);
    a *= smoothstep(0., 5., min(q.x, q.y));                                   // nothing is cut at the item's own border
    float lvl = d <= 0. ? level : rimLevel;

    vec3 lo = min(floorC.rgb, jet.rgb);
    vec3 col = mix(floorC.rgb, jet.rgb, lvl);
    // the dither (static), none on the flat Onyx core so an ink of Onyx laid on it cannot be told from it
    col += (h21(gl_FragCoord.xy) - .5) / 255. * smoothstep(0., .06, lvl);
    col = clamp(col, lo, jet.rgb);

    // worn: one mask over the body and its feather (shaders/mbwear.frag)
    if (depth > 0.) {
        float rho = length((qt_TexCoord0 - .5) * 2.);
        float edge = clamp((rho - e0) / max(.001, 1. - e0), 0., 1.);
        vec2 px = p - vec2(pad);
        vec2 over = max(-px, px - (size - vec2(2. * pad)));
        float rimEdge = clamp((max(over.x, over.y) + 4.) / (.6 * pad + 4.), 0., 1.);
        edge = mix(edge, rimEdge, rim);
        float n = texture(grain, fract((p + seed) / 256.)).r;
        a *= 1. - depth * clamp(clamp(4. * n - cut, 0., 1.) * (edge + base), 0., 1.);
    }
    vec4 o = vec4(col * a, a) * qt_Opacity;
    // T-0086 (2026-12-21) · THE FEATHER, WITHOUT STEPS. The body above is
    // written exactly as it was (its own dither, its own two laws). Outside
    // it the feather is one long error-function ramp of ALPHA, and in 8 bits
    // that is 255 levels spread over its whole reach: over a light ground
    // the last third of it lands in contour lines, the wider the monitor the
    // wider each one. Half a level of interleaved-gradient noise, fixed to
    // the pixel, carries the ramp across them. It is half a level and
    // uniform so that an alpha which IS a level stays that level, it is
    // never larger than the alpha it is added to or the room above it (where
    // there is no feather there is still nothing), and it comes in over the first two pixels
    // outside the edge so the edge itself is not touched. The colour stays
    // `col`: the glass gets no lighter and no darker for it, on average or
    // at any pixel by more than half a level.
    if (d > 0.) {
        float w = smoothstep(0., 2., d) / 255.;
        float t = (ign(gl_FragCoord.xy) - .5) * .996;
        float a2 = clamp(o.a + t * w * min(1., min(o.a, 1. - o.a) * 255.), 0., 1.);
        vec3 pm = col * a2;
        float t2 = (ign(gl_FragCoord.yx + vec2(47., 17.)) - .5) * .996;
        o = vec4(max(pm + t2 * w * min(vec3(1.), pm * 255.), 0.), a2);
    }
    fragColor = o;
}
