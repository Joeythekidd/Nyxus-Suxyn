#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Lights a glyph: its alpha, coloured cool-to-warm from top to bottom, a touch over-bright so it reads as emitting.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec3 uCool;
    vec3 uWarm;
    float uGain;
};
layout(binding = 1) uniform sampler2D source;
void main() {
    float a = texture(source, qt_TexCoord0).a;
    float t = smoothstep(0.18, 0.88, qt_TexCoord0.y);
    vec3 c = mix(uCool, uWarm, t) * uGain;
    c = mix(c, vec3(1.0), 0.30 + 0.25 * (1.0 - t));
    fragColor = vec4(c * a, a) * qt_Opacity;
}
