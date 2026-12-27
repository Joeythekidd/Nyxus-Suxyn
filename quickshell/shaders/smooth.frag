#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// smooth.frag - analytic rounded-rect fill + inside border, 4 independent radii, ONE device pixel of AA
// (fwidth), so edges on whole device pixels stay razor sharp and arcs get true coverage. Ported from the approved preview, unchanged.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 radii;      // tl tr br bl (item px)
    float strokeW;   // item px
    vec4 fillCol;
    vec4 strokeCol;
};
void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float r = p.x < 0.0 ? (p.y < 0.0 ? radii.x : radii.w) : (p.y < 0.0 ? radii.y : radii.z);
    r = min(r, 0.5 * min(size.x, size.y));
    vec2 q = abs(p) - 0.5 * size + r;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;   // <0 inside
    float w = max(fwidth(d), 1e-4);
    float outer = clamp(0.5 - d / w, 0.0, 1.0);
    float inner = strokeW > 0.0 ? clamp(0.5 - (d + strokeW) / w, 0.0, 1.0) : outer;
    // ShaderEffect colour properties arrive PREMULTIPLIED by Qt: weight them by coverage only.
    float sC = outer - inner;
    vec4 st = strokeCol * sC;
    vec4 fl = fillCol * inner;
    fragColor = (st + fl * (1.0 - st.a)) * qt_Opacity;
}
