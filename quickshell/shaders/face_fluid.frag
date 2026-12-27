// Nyxus Suxyn — CRYO fluid vessel (widget themes, 2026-11-20).
// One shader for every Cryo Bank vessel: a rounded glass body (SDF), fluid
// filled to `level` with a living wave surface, two swirl glows inside the
// fluid, rising bubbles, a meniscus line, the glass rim and a highlight.
// Vertical (fills upward) or horizontal (fills rightward, a capsule).
// Only `flow.y` (time) changes per frame; everything else changes when a
// value does.
//
// T-0088 (PRP-0170), two things, and no new uniform for either:
//   · EDGES IN SCREEN PIXELS. The glass outline, the fluid's surface and the
//     rim were softened over one LAYOUT pixel. On a 4K panel at scale 2 that
//     is two screen pixels, which is what a soft vessel is. `px` below is how
//     much of a layout pixel one screen pixel covers (1 at scale 1, 0.5 at
//     scale 2), read from the derivative of the coordinate, so each of those
//     three edges is one SCREEN pixel wide at any scale and under any zoom.
//     At scale 1 `px` is 1 and every expression is the one it was. Widths
//     that are design (the meniscus line, the bubble rings, the highlight)
//     stay in layout pixels: a line keeps its weight, only its edge sharpens.
//   · DITHER AT THE EXIT, the same `ign` / `ditherTri` as swirl_view.frag:
//     one 8-bit level of triangular noise, fixed to the screen pixel, the
//     same on all three channels, never larger than the light it is added to
//     or than the room left above it. The deep-to-surface ramp and the two
//     glows are slow ramps of dark colour, which is where a step shows. A
//     clear pixel stays exactly clear and the early return below is untouched.
#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geom;      // w, h, corner radius, horizontal (0/1)
    vec4 flow;      // level 0..1, time s, seed, wave amplitude px
    vec4 colTop;    // surface / meniscus
    vec4 colMid;
    vec4 colDeep;
    vec4 colSwirlA;
    vec4 colSwirlB;
    vec4 colBg;     // empty vessel
    vec4 colGlass;  // rim
    vec4 extra;     // bubbles (0..8), highlight alpha, rim width, unused
};

float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
vec4 over(vec4 b, vec4 f) {
    float a = f.a + b.a * (1.0 - f.a);
    vec3 c = (f.rgb * f.a + b.rgb * b.a * (1.0 - f.a)) / max(a, 1e-4);
    return vec4(c, a);
}
float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}
vec3 ditherTri(vec3 pm) {
    float u = ign(gl_FragCoord.xy) * 2.0 - 1.0;
    float t = sign(u) * (1.0 - sqrt(1.0 - abs(u)));
    return max(pm + (t / 255.0) * min(vec3(1.0), min(pm, 1.0 - pm) * 255.0), 0.0);
}

void main() {
    vec2 sz = geom.xy;
    vec2 p = qt_TexCoord0 * sz;
    float r = min(geom.z, min(sz.x, sz.y) * 0.5);
    float d = sdRoundBox(p - sz * 0.5, sz * 0.5 - 0.5, r);
    // layout pixels under one screen pixel (before the early return: a derivative has to be taken on every path)
    vec2 fw = fwidth(p);
    float px = clamp(max(fw.x, fw.y), 0.125, 4.0);
    float inside = clamp(0.5 - d / px, 0.0, 1.0);
    if (inside <= 0.0) { fragColor = vec4(0.0); return; }

    bool horiz = geom.w > 0.5;
    float lvl = clamp(flow.x, 0.0, 1.0);
    float t = flow.y, seed = flow.z, amp = flow.w;
    float has = step(0.0005, lvl);

    float surf, dist, g;
    if (!horiz) {
        surf = (1.0 - lvl) * sz.y + sin(p.x * 0.22 + t * 2.1 + seed) * amp
             + sin(p.x * 0.09 - t * 1.3 + seed) * amp * 0.55;
        dist = p.y - surf;
        g = clamp((p.y - surf) / max(1.0, sz.y - surf), 0.0, 1.0);
    } else {
        surf = lvl * sz.x + sin(p.y * 0.4 + t * 2.4 + seed) * amp;
        dist = surf - p.x;
        g = clamp((surf - p.x) / max(1.0, surf), 0.0, 1.0);
    }
    vec4 fc = g < 0.3 ? mix(colTop, colMid, g / 0.3) : mix(colMid, colDeep, (g - 0.3) / 0.7);

    // swirl glows riding inside the fluid
    for (int i = 0; i < 2; i++) {
        float fi = float(i);
        vec2 c;
        float rr;
        if (!horiz) {
            c = vec2(sz.x * 0.5 + sin(t * 0.5 + fi * 2.1 + seed) * sz.x * 0.4,
                     sz.y - (0.3 + 0.4 * fi) * max(10.0, sz.y - surf)
                     + cos(t * 0.4 + fi + seed * 0.7) * 6.0);
            rr = max(sz.x, 20.0) * 0.6;
        } else {
            c = vec2(max(4.0, surf) * (0.5 + 0.4 * sin(t * 0.4 + seed + fi * 2.0)), sz.y * 0.5);
            rr = sz.y * 2.0;
        }
        float k = clamp(1.0 - length(p - c) / rr, 0.0, 1.0);
        vec4 sc = i == 0 ? colSwirlA : colSwirlB;
        fc.rgb = mix(fc.rgb, sc.rgb, k * sc.a);
    }

    // bubbles
    float numBubbles = extra.x;
    float bub = 0.0;
    for (int i = 0; i < 8; i++) {
        float fi = float(i);
        if (fi >= numBubbles) break;
        vec2 bc;
        float br;
        if (!horiz) {
            float spanB = max(8.0, sz.y - surf);
            bc = vec2(4.0 + mod(fi * 11.0, max(4.0, sz.x - 8.0)) + sin(t * 3.0 + fi) * 1.5,
                      sz.y - 3.0 - mod(t * (12.0 + fi * 3.0) + fi * 29.0, spanB));
            br = 1.0 + mod(fi, 2.0) * 0.6;
        } else {
            float spanB = max(6.0, surf);
            bc = vec2(4.0 + mod(t * (10.0 + fi * 4.0) + fi * 37.0, spanB),
                      3.0 + mod(fi * 7.0, max(2.0, sz.y - 6.0)));
            br = 1.1;
        }
        float e = abs(length(p - bc) - br);
        bub = max(bub, 1.0 - smoothstep(0.25, 0.8, e));
    }

    float fl = clamp(dist / px + 0.5, 0.0, 1.0) * has;
    vec4 col = colBg;
    vec4 fluid = fc;
    fluid.rgb = mix(fluid.rgb, colTop.rgb, bub * 0.7 * clamp(dist, 0.0, 1.0));
    col = over(col, vec4(fluid.rgb, fluid.a * fl));
    float men = (1.0 - smoothstep(0.0, 1.1, abs(dist))) * has;
    col = over(col, vec4(colTop.rgb, 0.95 * men));

    // highlight stripe on the glass
    float hl = 0.0;
    if (!horiz) {
        float hx = min(5.0, sz.x * 0.2);
        hl = step(hx, p.x) * step(p.x, hx + 2.0) * step(r * 0.8, p.y) * step(p.y, sz.y - r);
        hl *= mix(1.0, 0.1, p.y / sz.y);
    } else {
        hl = step(2.0, p.y) * step(p.y, 3.5) * step(sz.y * 0.5, p.x) * step(p.x, sz.x - sz.y * 0.5);
    }
    col = over(col, vec4(1.0, 1.0, 1.0, hl * extra.y));

    // glass rim
    float rw = max(0.5, extra.z);
    float rim = 1.0 - smoothstep(rw * 0.5, rw * 0.5 + 0.8 * px, abs(d + rw * 0.5));
    col = over(col, vec4(colGlass.rgb, colGlass.a * rim));

    float a = col.a * inside * qt_Opacity;
    fragColor = vec4(ditherTri(col.rgb * a), a);
}
