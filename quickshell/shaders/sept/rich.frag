#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// richglass-1212 - THE RICH PLUM. the owner 12-12 picked this tone by eye on a full-screen sheet of the widget glass:
// the SAME glass with its neutral grey veil taken out. The grey was the cool glaze, the neutral floor and the pearl
// glow at the top-left; over a whole surface they washed the plum out. This pass lays true black over the body and
// puts the glass's OWN plum back where its pools already sat (top-left and foot; the centres and radii are
// bleed.frag's). There is no teal pool. Richer means less grey, never brighter: the peak is rgb(16.5, 4.4, 15.3).
// The black fades out over the last 3 px, so the rim, crown and lip underneath still draw exactly as before.
// Rebuild: /usr/lib/qt6/bin/qsb --glsl "300 es,330" -o rich.frag.qsb rich.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geom;    // x,y = item px size, z = strength
    vec4 radii;   // px: top-left, top-right, bottom-right, bottom-left
    vec4 chamfer; // x = corner cut px
    vec4 plum;    // rgb at full strength, a = how opaque the black body is
};
float sdRoundRect(vec2 p, vec2 half_, vec4 r, float c) {
    // pick the radius for the quadrant this fragment is in
    float rx = (p.x > 0.0) ? ((p.y > 0.0) ? r.z : r.y)
                           : ((p.y > 0.0) ? r.w : r.x);
    float cut = (rx > 0.0) ? clamp(c, 0.0, min(half_.x, half_.y)) : 0.0;
    rx = (cut > 0.0) ? 0.0 : rx;
    vec2 q = abs(p) - half_ + rx;
    float d = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - rx;
    if (cut > 0.0) {
        vec2 w = abs(p);
        d = max(d, (w.x + w.y - half_.x - half_.y + cut) * 0.70710678);
    }
    return d;
}
float pool(vec2 uv, vec2 c, vec2 rad) { return 1.0 - smoothstep(0.0, 1.0, length((uv - c) / rad)); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 half_ = geom.xy * 0.5;
    vec2 px = uv * geom.xy;
    float d = sdRoundRect(px - half_, half_, radii, max(chamfer.x, 0.0));
    float mask = smoothstep(1.2, 3.6, -d);
    // the dark plum tone the owner called "perfect" (12-12 1:10 AM): the glass's own two pools over true black, nothing else
    float t = pool(uv, vec2(0.17, 0.11), vec2(0.62, 0.48)) + 0.62 * pool(uv, vec2(0.52, 0.97), vec2(0.72, 0.38));
    t = clamp(t * geom.z, 0.0, 1.0);
    vec2 sd = vec2(hash(geom.xy * 0.013), hash(geom.yx * 0.021)) * 97.0;   // the worn veil's seed (glass_worn only)
    if (chamfer.z > 0.5) {
        // glass_worn: the ORIGINAL glass is drawn underneath; this pass is only the black glass over it.
        // 12-12 ~2:25 AM (the owner: the blotches "almost look camouflage"): no large shapes. Real wear: the black has
        // thinned where the glass's own light and plum pools sit (top-left, the foot), the edges and corners are rubbed
        // through, and the wear itself is a fine grit (a few px), not patches.
        float pools = clamp(pool(uv, vec2(0.17, 0.11), vec2(0.90, 0.70)) + 0.60 * pool(uv, vec2(0.52, 0.97), vec2(0.95, 0.45)), 0.0, 1.0);
        float dEdge = min(min(px.x, geom.x - px.x), min(px.y, geom.y - px.y));          // px from the nearest edge
        vec2 g = px + sd * 13.0;
        float grit = 0.50 * vnoise(g / 2.5) + 0.30 * vnoise(g / 7.0) + 0.20 * vnoise(g / 19.0);   // fine, no blotch scale
        float rub = (1.0 - smoothstep(2.0, 16.0, dEdge)) * (0.55 + 0.45 * vnoise(g / 6.0)); // rubbed edges, ragged
        float thin = clamp(pools * (0.35 + 0.65 * grit) * 0.78 + rub * 0.55, 0.0, 0.82);
        fragColor = vec4(0.0, 0.0, 0.0, 0.95 * (1.0 - thin)) * mask * qt_Opacity;
        return;
    }
    // this dark there are only ~16 steps from plum to black: one level of noise keeps them from showing as bands
    float n = (hash(floor(px)) + hash(floor(px) + 17.0) - 1.0) * 0.5 / 255.0;
    vec3 c = t > 0.0 ? max(plum.rgb * t + n, vec3(0.0)) : vec3(0.0);
    fragColor = vec4(c, plum.a) * mask * qt_Opacity;
}
