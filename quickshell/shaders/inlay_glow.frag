#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// The paint seen THROUGH a glass tile: the seam's real Swirl, blurred a little and bent toward the rim,
// added as light. Premultiplied, alpha 0 = pure added light. Used by InlayTile.qml.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 uSize;
    vec4 uRect;      // tile in paint-texture uv: x, y, w, h
    vec3 uTone;
    float uStrength;
    float uRadius;
    float uHot;
};
layout(binding = 1) uniform sampler2D uPaint;
float sdRound(vec2 p, vec2 h, float r) { vec2 q = abs(p) - h + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * uSize;
    float d = sdRound(p, uSize * 0.5, uRadius);
    float mask = smoothstep(0.6, -0.6, d);
    float edge = clamp(1.0 + d / 7.0, 0.0, 1.0);          // 0 deep inside .. 1 at the rim
    vec2 dir = normalize(p + 1e-4);
    vec2 uv = uRect.xy + (qt_TexCoord0 - dir * edge * edge * 0.10) * uRect.zw;   // lens: the rim bends the paint inward
    vec3 c = texture(uPaint, uv, 2.2).rgb * 0.45 + texture(uPaint, uv + vec2(0.0, uRect.w * 0.12), 3.2).rgb * 0.55;
    float lum = dot(c, vec3(0.30, 0.59, 0.11));
    c = mix(vec3(lum), c, 1.25);
    float rise = 0.55 + 0.9 * qt_TexCoord0.y;               // brighter toward the floor, like light welling up
    vec3 glow = c * uStrength * rise * (0.7 + 0.9 * edge * edge) + uTone * 0.05 * uHot * (1.0 - edge);
    fragColor = vec4(glow * mask, 0.0) * qt_Opacity;
}
