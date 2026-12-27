#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Rim light for a glass tile: a bright thin edge that runs COOL (top/left) to WARM (bottom/right), a soft inner
// glow under it, and a small specular on the top-left corner. Additive (alpha 0). Used by InlayTile.qml.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 uSize;
    vec3 uCool;
    vec3 uWarm;
    float uRadius;
    float uHot;
};
float sdRound(vec2 p, vec2 h, float r) { vec2 q = abs(p) - h + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = (uv - 0.5) * uSize;
    float d = sdRound(p, uSize * 0.5, uRadius);
    float inside = smoothstep(0.5, -0.5, d);
    float t = smoothstep(0.05, 0.95, uv.y * 0.72 + uv.x * 0.28);
    vec3 col = mix(uCool, uWarm, t);
    float rim = exp(-pow(max(-d - 0.6, 0.0) / 1.15, 2.0));          // the lit edge, ~1.5 px
    float inner = exp(max(d, -40.0) / 5.5) * 0.30;                   // glow bleeding inward
    float outer = exp(-max(d, 0.0) / 2.5) * 0.35 * step(0.0, d);     // a hair of bloom just outside
    float spec = exp(-length((uv - vec2(0.2, 0.14)) * uSize) / 5.0) * 0.55;
    float k = (rim * (0.95 + 0.5 * uHot) + inner * (1.0 + 0.8 * uHot)) * inside + outer;
    vec3 c = col * k + vec3(1.0, 0.95, 1.0) * spec * inside * 0.6;
    fragColor = vec4(c, 0.0) * qt_Opacity;
}
