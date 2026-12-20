#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// photos_vignette.frag - the editor's vignette, drawn over the CROPPED picture as black with an alpha
// (alpha-over black = the picture times 1 - a). viewer-io.py _vignette() makes the saved file with the same
// formula: r = |2 (uv - 0.5)|  (1 at the middle of each edge), a = amount * 0.85 * smoothstep(0.5, 1.5, r).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float amount;
};
void main() {
    float r = length((qt_TexCoord0 - 0.5) * 2.0);
    float a = amount * 0.85 * smoothstep(0.5, 1.5, r);
    fragColor = vec4(0.0, 0.0, 0.0, a) * qt_Opacity;
}
