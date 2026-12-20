#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// icontint.frag - recolour a monochrome (symbolic) icon: output = tint * source alpha. Tint alpha carried in the colour.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;      // premultiplied by Qt
};
layout(binding = 1) uniform sampler2D src;
void main() {
    float a = texture(src, qt_TexCoord0).a;
    fragColor = tint * a * qt_Opacity;
}
