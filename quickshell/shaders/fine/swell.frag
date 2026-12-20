#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — the swell fill of CutRect, drawn by a shader so it can be dithered.
//
// WHY THIS EXISTS (p27-dither): the card ground is a very slow dark gradient
// (about 0.075 -> 0.043 of full scale over a 600 px card, i.e. 8 levels in 600
// px). An 8-bit screen can only show whole levels, so that ramp lands as
// 8 flat bands, each ~75 px tall, with a visible step between them. The old fill
// was a QtQuick.Shapes gradient: it can only hand the GPU one colour per pixel,
// already rounded. This shader computes the same ramp in float and adds a static
// +-1 level triangular noise BEFORE the screen rounds it, so the step turns into
// a few pixels of fine mixture. Mean colour is unchanged (the noise averages 0).
//
// It draws the same shape CutRect's Shape drew: a rounded rectangle (cut == 0)
// or a chamfered one (cut > 0), inset by `inset` px, anti-aliased over 1 px, with
// the same three vertical stops. Output is premultiplied, like the Shape's.
//
// Rebuild: /usr/lib/qt6/bin/qsb --glsl "300 es,330" -o swell.frag.qsb swell.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2  size;     // item size, px
    float inset;    // px, half the seam width
    float radius;   // px, round corner (used when cut == 0)
    float cutPx;    // px, chamfer (0 = round)
    float midPos;   // where the middle stop sits, 0..1
    float dither;   // noise amplitude in 8-bit levels (0 = off)
    vec4  bias;     // rgb, 8-bit levels taken off to match the old Shape's rounding (see main)
    vec4  colTop;      // premultiplied rgba (Qt premultiplies a QML color before a ShaderEffect sees it)
    vec4  colMid;
    vec4  colFoot;
    vec4  colStroke;  // premultiplied seam colour
    float strokeW;    // seam width in px (0 = none); centred on the path, which is inset by strokeW/2
    float solid;      // 1 = flat colour: no dither, no bias
    // ---- pool depth tint (2026-12-06): the swell thins and the seam takes the pool colour where bleed.frag's pools A/B sit ----
    float poolReach;  // multiplies bleed.frag's pool radii (1.0 = unchanged); must equal bleed.frag geom.w
    float poolThin;   // swell alpha over the pools (0 = off); body keeps its own alpha
    float seamPick;   // 0..1: how far the seam takes the pool colour (0 = off)
    float seamPickA;  // seam alpha at full pick-up
    vec4  poolPlum;   // rgb, pool A colour
    vec4  poolTeal;   // rgb, pool B colour
};


void main() {
    vec2 px = qt_TexCoord0 * size;
    vec2 h  = size * 0.5 - vec2(inset);      // half extent of the drawn shape
    vec2 p  = px - size * 0.5;
    float d;
    if (cutPx > 0.0) {
        // chamfered box: box SDF intersected with the four 45 degree cuts
        vec2 a = abs(p);
        float box = max(a.x - h.x, a.y - h.y);
        float cc  = (a.x + a.y - (h.x + h.y - cutPx)) * 0.70710678;
        d = max(box, cc);
    } else {
        float r = min(radius, min(h.x, h.y));
        vec2 q = abs(p) - h + r;
        d = min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - r;
    }
    float cover = clamp(0.5 - d, 0.0, 1.0);

    // the same two pools as bleed.frag (centres and radii as a fraction of the item), at poolReach
    vec2 uv = qt_TexCoord0;
    float rch = poolReach > 0.0 ? poolReach : 1.0;
    float tA = 1.0 - smoothstep(0.0, 1.0, length((uv - vec2(0.17, 0.11)) / (vec2(0.62, 0.48) * rch)));
    float tB = 1.0 - smoothstep(0.0, 1.0, length((uv - vec2(0.83, 0.74)) / (vec2(0.44, 0.58) * rch)));

    // three vertical stops, interpolated premultiplied (what the gradient table did)
    float t = clamp((px.y - inset) / max(size.y - 2.0 * inset, 1.0), 0.0, 1.0);
    vec4 pt = colTop;
    vec4 pm = colMid;
    vec4 pf = colFoot;
    vec4 c = (t < midPos) ? mix(pt, pm, t / max(midPos, 1e-4))
                          : mix(pm, pf, (t - midPos) / max(1.0 - midPos, 1e-4));
    // thin the ground over the pools only: premultiplied, so scaling c scales alpha and colour together
    if (poolThin > 0.0 && solid < 0.5)
        c *= mix(1.0, min(1.0, poolThin / max(c.a, 1e-4)), max(tA, tB));
    c *= cover;

    if (dither > 0.0 && solid < 0.5) {
        // static triangular noise -1..1; never pushes a channel below 0
        uvec2 v = uvec2(gl_FragCoord.xy) * 1664525u + 1013904223u;   // PCG-style hash: white noise, no lattice
        v.x += v.y * 1664525u; v.y += v.x * 1664525u; v ^= v >> 16u;
        v.x += v.y * 1664525u; v.y += v.x * 1664525u; v ^= v >> 16u;
        float n = (float(v.x >> 8u) + float(v.y >> 8u)) / 16777216.0 - 1.0;
        c.rgb += n * dither * (1.0 / 255.0) * min(c.rgb * 255.0, vec3(1.0));
    }
    // The Shape this replaces came out a little darker than the exact ramp on the MAGMA ground (measured
    // in the headless software renderer: R,G 0.7 level, B 0.2; none on ICE). `bias` takes that off so the
    // card keeps its old mean brightness. 0 = the exact ramp.
    if (solid < 0.5)
        c.rgb = max(c.rgb - (bias.rgb / 255.0) * min(c.rgb * 255.0, vec3(1.0)), vec3(0.0));
    // The seam: a ring centred on the path, exactly strokeW device pixels wide when the card sits on whole
    // pixels, anti-aliased by the same distance the fill uses (so the two can never disagree at a corner).
    if (strokeW > 0.0) {
        float ring = clamp(0.5 * strokeW + 0.5 - abs(d), 0.0, 1.0);
        vec4 sc = colStroke;
        if (seamPick > 0.0) {
            float w = clamp(tA + tB, 0.0, 1.0) * seamPick;
            vec3 tint = (poolPlum.rgb * tA + poolTeal.rgb * tB) / max(tA + tB, 1e-4);
            vec3 base = sc.a > 1e-4 ? sc.rgb / sc.a : tint;
            float a1 = mix(sc.a, max(sc.a, seamPickA), w);
            sc = vec4(mix(base, tint, w) * a1, a1);
        }
        vec4 s = sc * ring;
        c = s + c * (1.0 - s.a);
    }
    fragColor = c * qt_Opacity;
}
