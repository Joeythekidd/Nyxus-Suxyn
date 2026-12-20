#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// 12-10 THE ONE LIGHT (the owner: "one light source for the whole system"): every glass surface is lit from the
// top-left. Its top-left edges catch a pearl highlight (plus a faint glow just inside), its bottom-right edges
// fall into plum, and when a surface appears one soft diagonal sheen crosses it once. Additive light only,
// drawn on top of the glass stack and under the content. Same rounded-rect + chamfer SDF as bleed.frag.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geom;     // x,y = item px size · z = strength · w = sheen position along the diagonal (-0.4 .. 1.4; < -0.3 = none)
    vec4 radii;    // px: top-left, top-right, bottom-right, bottom-left
    vec4 chamfer;  // x = corner cut px · y = mute the 16 px grey glow (0 = as before, 1 = none; rich plum glass)
    vec4 colLit;   // the light (pearl)
    vec4 colShade; // the far side (plum)
};
float sdRoundRect(vec2 p, vec2 half_, vec4 r, float c) {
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
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 half_ = geom.xy * 0.5;
    vec2 p = uv * geom.xy - half_;
    float d = sdRoundRect(p, half_, radii, max(chamfer.x, 0.0));
    float inside = 1.0 - smoothstep(-0.5, 0.5, d);
    // which way this part of the edge faces: +1 toward the light (top-left), -1 away from it
    vec2 n = p / max(half_, vec2(1.0));
    float face = dot(normalize(n + vec2(1e-4)), vec2(-0.70710678));
    float lit = smoothstep(0.05, 0.95, face);
    float shade = smoothstep(0.05, 0.95, -face);
    float ring = (1.0 - smoothstep(0.0, 1.3, abs(d + 0.9))) * inside;   // a 1.3 px line just inside the edge
    float band = (1.0 - smoothstep(0.0, 16.0, -d)) * inside;            // 16 px of glow inside the lit edge
    float s = geom.z;
    float aLit = (ring * 0.18 + band * 0.020 * (1.0 - clamp(chamfer.y, 0.0, 1.0))) * lit * s;   // 12-10: halved - the owner: edges "too light for this system"
    float aShade = ring * 0.26 * shade * s;
    // the sheen: a soft band across the diagonal, travelling with geom.w
    float u = (uv.x + uv.y) * 0.5;
    float sw = (geom.w > -0.3) ? exp(-pow((u - geom.w) / 0.07, 2.0)) * 0.075 * inside : 0.0;
    vec3 rgb = colLit.rgb * (aLit + sw) + colShade.rgb * aShade;
    float a = clamp(aLit + sw + aShade, 0.0, 1.0);
    fragColor = vec4(rgb, a) * qt_Opacity;
}
