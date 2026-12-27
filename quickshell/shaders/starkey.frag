#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// 12-11 (the owner: "the glass cards ... that exact layers of glass ... then put my stars on top"):
// the star field paints true black between its points; this keys that black out so the stars can sit
// ON TOP of the layered glass. Premultiplied: alpha = the brightest channel, colour unchanged, so a
// star over glass is exactly the star and the gaps are fully clear.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; };
layout(binding = 1) uniform sampler2D source;
void main() {
    vec4 c = texture(source, qt_TexCoord0);
    float a = max(c.r, max(c.g, c.b));
    fragColor = vec4(c.rgb, a) * qt_Opacity;
}
